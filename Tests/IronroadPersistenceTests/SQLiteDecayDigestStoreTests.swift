import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("Weekly decay digest persistence")
struct SQLiteDecayDigestStoreTests {
    // March 18, 2024 keeps the within-year pause fixture away from annual
    // renewal. Noon, not midnight: every offset below is a whole number of
    // days or weeks added to this, so shifting the time-of-day (never the
    // date) keeps every one of them at noon local too — outside D4's
    // 22:00-06:00 quiet hours in the default Europe/London zone, across
    // both sides of a DST change — without changing which day anything in
    // this file lands on.
    private let origin = Date(timeIntervalSince1970: 86_400 * 19_800 + 12 * 3_600)
    private var now: Date { origin.addingTimeInterval(10 * 86_400) }

    @Test("Disabled emission never reads a corrupt forecast or writes a receipt")
    func disabled() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database)
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE derived_award SET scoring_version = 999")
        }
        #expect(try await SQLiteDecayDigestStore(database: database).evaluate(at: now, for: .owner) == .silent)
        #expect(try await count(database, "decay_digest_event") == 0)
    }

    @Test("Forecast matches canonical versioned replay without materializing XP or decay", arguments: ScoringVersion.registry.keys.sorted())
    func canonicalReadOnly(version: Int) async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database, scoringVersion: version)
        _ = try await SQLiteSkillDecayStore(database: database).evaluate(at: now, for: .owner)
        let before = try await snapshot(database)
        let result = try await SQLiteDecayDigestStore(database: database, enabled: true).evaluate(at: now, for: .owner)
        guard case .issued(let id, let deliveries) = result else { Issue.record("Expected decay forecast"); return }
        #expect(deliveries == 0)
        #expect(try await snapshot(database) == before)
        let payload = try #require(try await SQLiteGameEventStore(database: database).decayDigest(eventID: id, for: .owner))
        let expected = try await database.writer.read { db in
            let (entries, _) = try readProjectionStream(from: db, for: .owner, bodyMassResolver: { _, _, _ in nil })
            let current = try Projection.replay(stream: entries, versions: ScoringVersion.registry, evaluateDecayThrough: now)
            let future = try Projection.replay(stream: entries, versions: ScoringVersion.registry, evaluateDecayThrough: now.addingTimeInterval(172_800))
            return try DecayDigest.forecast(current: current.totals, future: future.totals)
        }
        #expect(payload.skills == expected)
        #expect(payload.forecastAt == now.addingTimeInterval(172_800))
    }

    @Test("Weekly boundary, restart, backward clock and concurrent evaluation issue at most once")
    func weeklyGate() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database)
        let projectedLevels = [10, 12, 17, 19].map { day in
            let xp = SkillDecay.projection(peakXP: 98_500, lastFedAt: origin,
                evaluatedAt: origin.addingTimeInterval(Double(day) * 86_400), rules: ScoringVersion.v1.decay.cardio)
            return LevelCurve.level(forXP: Int(xp.rounded(.down)))
        }
        #expect(projectedLevels == [49, 48, 47, 46])
        let store = SQLiteDecayDigestStore(database: database, enabled: true)
        async let first = store.evaluate(at: now, for: .owner)
        async let second = store.evaluate(at: now, for: .owner)
        let results = try await [first, second]
        #expect(results.filter { if case .issued = $0 { true } else { false } }.count == 1)
        #expect(results.contains(.tooSoon))
        let restarted = SQLiteDecayDigestStore(database: database, enabled: true)
        #expect(try await restarted.evaluate(at: now.addingTimeInterval(-100), for: .owner) == .tooSoon)
        #expect(try await restarted.evaluate(at: now.addingTimeInterval(604_799), for: .owner) == .tooSoon)
        guard case .issued = try await restarted.evaluate(at: now.addingTimeInterval(604_800), for: .owner) else {
            Issue.record("Exact seventh day should be eligible"); return
        }
        _ = try await restarted.evaluate(at: now.addingTimeInterval(365 * 86_400), for: .owner)
        #expect(try await count(database, "decay_digest_event") <= 3)
    }

    @Test("Open pauses suppress forecasts until their allowance ends", arguments: [false, true])
    func pauseBudget(legacy: Bool) async throws {
        let database = try IronroadDatabase.inMemory()
        if legacy {
            try await SQLiteSkillXPStore(database: database).append(workoutID: "legacy-pause", xpBySkill: [.endurance: 100_000], kind: .earned, occurredAt: origin, for: .owner)
        } else {
            try await seed(database)
        }
        _ = try await SQLiteDecayPauseStore(database: database).start(at: now, for: .owner)
        let store = SQLiteDecayDigestStore(database: database, enabled: true)
        #expect(try await store.evaluate(at: now, for: .owner) == .silent)
        #expect(try await store.evaluate(at: now.addingTimeInterval(26 * 86_400), for: .owner) == .silent)
        guard case .issued = try await store.evaluate(at: now.addingTimeInterval(27 * 86_400), for: .owner) else {
            Issue.record("The forecast must warn when its horizon crosses the open pause's 28-day budget"); return
        }
    }

    @Test("An open pause renews its allowance across New Year", arguments: [false, true])
    func pauseAnnualRenewal(legacy: Bool) async throws {
        let database = try IronroadDatabase.inMemory()
        let december9 = Date(timeIntervalSince1970: 86_400 * 19_700)
        let december19 = december9.addingTimeInterval(10 * 86_400)
        if legacy {
            try await SQLiteSkillXPStore(database: database).append(workoutID: "legacy-new-year", xpBySkill: [.endurance: 98_500], kind: .earned, occurredAt: december9, for: .owner)
        } else {
            try await seed(database, at: december9)
        }
        _ = try await SQLiteDecayPauseStore(database: database).start(at: december19, for: .owner)
        let january17 = december19.addingTimeInterval(29 * 86_400)
        let intervals = SkillDecay.effectiveIntervals([.init(start: december19, end: nil)], rules: .default, now: january17)
        #expect(SkillDecay.pausedSeconds(in: intervals, from: december19, to: january17) == 29 * 86_400)
        #expect(try await SQLiteDecayDigestStore(database: database, enabled: true).evaluate(at: january17, for: .owner) == .silent)
        #expect(try await count(database, "decay_digest_event") == 0)
    }

    @Test("Legacy forecast is read-only and agrees with the shared nightly evaluator")
    func legacyForecast() async throws {
        let database = try IronroadDatabase.inMemory()
        try await SQLiteSkillXPStore(database: database).append(workoutID: "legacy", xpBySkill: [.endurance: 100_000], kind: .earned, occurredAt: origin, for: .owner)
        let before = try await snapshot(database)
        guard case .issued(let id, _) = try await SQLiteDecayDigestStore(database: database, enabled: true).evaluate(at: now, for: .owner) else {
            Issue.record("Expected legacy forecast"); return
        }
        #expect(try await snapshot(database) == before)
        let digest = try #require(try await SQLiteGameEventStore(database: database).decayDigest(eventID: id, for: .owner))
        _ = try await SQLiteSkillDecayStore(database: database).evaluate(at: now.addingTimeInterval(172_800), for: .owner)
        let future = try #require(try await SQLiteSkillXPStore(database: database).totals(for: .owner).first { $0.skill == .endurance })
        #expect(abs(digest.skills[0].totalXPAfter - future.total) < 1e-6)
    }

    @Test("Digest inbox scopes reads, preserves first seen and filters before pagination")
    func inbox() async throws {
        let database = try IronroadDatabase.inMemory()
        // The notification helper supplies a legacy workout. Keep this inbox-only
        // fixture wholly legacy so it does not claim recoverable replay provenance.
        try await SQLiteSkillXPStore(database: database).append(workoutID: "inbox-legacy", xpBySkill: [.endurance: 100_000], kind: .earned, occurredAt: origin, for: .owner)
        guard case .issued(let id, _) = try await SQLiteDecayDigestStore(database: database, enabled: true).evaluate(at: now, for: .owner) else {
            Issue.record("Expected digest"); return
        }
        let workoutEventID = "evt_abcdef0123456789abcdef0123456789"
        try await NotificationPersistenceTestSupport.score(database: database, workoutID: "inbox-workout", eventID: workoutEventID,
            occurredAt: origin, committedAt: now)
        _ = try await NotificationPersistenceTestSupport.finalize(database: database, workoutID: "inbox-workout", finalizedAt: now.addingTimeInterval(1))
        let inbox = SQLiteGameEventStore(database: database)
        let newPage = try await inbox.unseen(limit: 1, for: .owner)
        #expect(newPage.unseenCount == 2 && newPage.hasMore)
        let oldPage = try await inbox.unseen(limit: 1, includeDecayDigests: false, for: .owner)
        #expect(oldPage.items.count == 1 && oldPage.unseenCount == 1 && !oldPage.hasMore)
        #expect(oldPage.items.first?.id == workoutEventID)
        let other = try UserID("other")
        #expect(try await inbox.decayDigest(eventID: id, for: other) == nil)
        #expect(try await inbox.markDecayDigestSeen(eventID: id, at: now, for: other) == nil)
        let seen = try await inbox.markDecayDigestSeen(eventID: id, at: now, for: .owner)
        #expect(try await inbox.markDecayDigestSeen(eventID: id, at: now.addingTimeInterval(10), for: .owner) == seen)
        #expect(try await inbox.unseen(limit: 1, for: .owner).unseenCount == 1)
    }

    @Test("Delivery gate and opt-out preserve inbox; later opt-out cancels only digest claims")
    func preferencesAndClaims() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database)
        // Stage 1 (`nt-source-neutral-outcomes`) opens and finishes this
        // seeded Health award's own result too; mark it seen, as a client
        // that already viewed it would, so the digest inbox count below
        // isolates the digest's own claim behaviour.
        let seededOutcome = try #require(try await HealthSessionTestSupport.outcome(database, workoutID: "derived-00000000-0000-4000-8000-000000000001"))
        _ = try await SQLiteGameEventStore(database: database).markSeen(eventID: seededOutcome.id, at: origin, for: .owner)
        try await register(database, user: .owner, installation: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
        try await register(database, user: try UserID("other"), installation: "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb")
        guard case .issued(_, let count) = try await SQLiteDecayDigestStore(database: database, enabled: true, deliveryCreationEnabled: true).evaluate(at: now, for: .owner) else {
            Issue.record("Expected digest"); return
        }
        #expect(count == 1)
        let outbox = SQLiteProgressionNotificationOutbox(database: database)
        let claims = try await outbox.claimDue(at: now, limit: 10, leaseTTL: 30)
        let claim = try #require(claims.first)
        #expect(claims.count == 1)
        // Pre-`nt-decay-warning-ux` this asserted the opposite: decision 23
        // kept the body anonymised to a count. D1/D2 reverse that — the
        // title already named the skill, and now the body's practice hint
        // does too ("Any effort that earns Endurance XP holds it."), so the
        // push never merely counts what's at risk.
        #expect(claim.presentation.body.lowercased().contains("endurance"))
        #expect(try await outbox.complete(claim, result: .retryable(reason: "temporary", retryAfter: nil), at: now, retryAt: now.addingTimeInterval(60)) == .applied)
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE notification_preference SET decay_warnings = 0 WHERE user_id = 'owner'")
        }
        #expect(try await outbox.claimDue(at: now.addingTimeInterval(60), limit: 10, leaseTTL: 30).isEmpty)
        #expect(try await SQLiteGameEventStore(database: database).unseen(limit: 10, for: .owner).unseenCount == 1)
        guard case .issued(_, let deliveries) = try await SQLiteDecayDigestStore(database: database, enabled: true, deliveryCreationEnabled: true).evaluate(at: now.addingTimeInterval(604_800), for: .owner) else {
            Issue.record("Inbox still records opted-out digest"); return
        }
        #expect(deliveries == 0)
    }

    @Test("Additive migration preserves existing rows, table definitions and foreign keys")
    func migrationPreservesExistingTables() throws {
        var configuration = Configuration()
        configuration.prepareDatabase { db in try db.execute(sql: "PRAGMA foreign_keys = ON") }
        let queue = try DatabaseQueue(configuration: configuration)
        let migrator = IronroadDatabase.migrator
        try migrator.migrate(queue, upTo: "v40-decay-pause")
        try queue.write { db in
            try db.execute(sql: "INSERT INTO xp_award (workout_id, kind, occurred_at, user_id) VALUES ('migration-workout', 'earned', 100, 'owner')")
            try db.execute(sql: "INSERT INTO workout_log (workout_id, user_id, title, ended_at) VALUES ('migration-workout', 'owner', 'Preserve me', 100)")
            try db.execute(sql: "INSERT INTO game_event (event_id, user_id, schema_version, source, source_workout_id, workout_id, workout_title, occurred_at, created_at, state) VALUES ('evt_0123456789abcdef0123456789abcdef', 'owner', 1, 'hevy', 'migration-workout', 'migration-workout', 'Preserve me', 100, 100, 'pending')")
            try db.execute(sql: "UPDATE game_event SET state = 'terminal', finalized_at = 100, energy_status = 'neutralUnavailable', multiplier_numerator = 1, multiplier_denominator = 1, total_xp = 0, total_level_before = 15, total_level_after = 15 WHERE event_id = 'evt_0123456789abcdef0123456789abcdef'")
            try db.execute(sql: "INSERT INTO event_receipt (event_id, user_id, created_at) VALUES ('evt_0123456789abcdef0123456789abcdef', 'owner', 100)")
        }
        let oldRows = try queue.read { db in
            try Dictionary(uniqueKeysWithValues: ["xp_award", "workout_log", "game_event", "event_receipt"].map {
                ($0, try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM \($0) ORDER BY rowid"))
            })
        }
        let before = try queue.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT name, rootpage, sql FROM sqlite_master WHERE type = 'table' ORDER BY name")
        }
        let preferences = try queue.read { db in try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM notification_preference") }
        // Pinned to v41, not full head: this test proves v41-decay-digest is
        // additive over what came before it. v42-health-outcome-source
        // rebuilds game_event by design (source-neutral-outcomes stage 1),
        // which changes that table's sql and rootpage on any later head —
        // an assertion this test was never making a claim about.
        try migrator.migrate(queue, upTo: "v41-decay-digest")
        try queue.read { db in
            for table in before {
                let name: String = table["name"]
                #expect(try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT name, rootpage, sql FROM sqlite_master WHERE name = ?", arguments: [name]) == [table])
            }
            #expect(try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM notification_preference") == preferences)
            for (table, rows) in oldRows {
                #expect(try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM \(table) ORDER BY rowid") == rows)
            }
            #expect(try Row.fetchAll(db, sql: "PRAGMA foreign_key_check").isEmpty)
            let parents = try String.fetchAll(db, sql: "SELECT DISTINCT \"table\" FROM pragma_foreign_key_list('decay_digest_push_delivery') ORDER BY \"table\"")
            #expect(parents == ["decay_digest_event", "device_push_registration"])
        }
    }

    @Test("A foreign pending Energy row cannot erase legacy digest totals")
    func legacyForeignEnergy() async throws {
        let database = try IronroadDatabase.inMemory()
        try await SQLiteSkillXPStore(database: database).append(workoutID: "shared-id", xpBySkill: [.endurance: 100_000], kind: .earned, occurredAt: origin, for: .owner)
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO workout_log (workout_id, user_id, title, started_at, ended_at) VALUES ('shared-id', 'other', 'Legacy', ?, ?)", arguments: [origin.timeIntervalSince1970, origin.timeIntervalSince1970])
            try db.execute(sql: "INSERT INTO recovery_energy_workout_debit (workout_id, user_id, started_at, occurred_at, title, cost, formula_version) VALUES ('shared-id', 'other', ?, ?, 'Legacy', 10, 1)", arguments: [origin.timeIntervalSince1970, origin.timeIntervalSince1970])
            try db.execute(sql: "INSERT INTO recovery_energy_xp_outcome (workout_id, user_id, challenge, status, deadline_at, multiplier_numerator, multiplier_denominator, formula_version, evidence_version, issued_energy_rules_version) VALUES ('shared-id', 'other', 'digest-scope', 'pending', ?, 1, 1, 1, 1, 1)", arguments: [origin.timeIntervalSince1970 + 3_600])
        }
        guard case .issued(let id, _) = try await SQLiteDecayDigestStore(database: database, enabled: true).evaluate(at: now, for: .owner) else {
            Issue.record("Foreign Energy must not suppress digest"); return
        }
        let payload = try #require(try await SQLiteGameEventStore(database: database).decayDigest(eventID: id, for: .owner))
        #expect(payload.skills[0].totalXPBefore > 80_000)
    }

    @Test("Fan-out failure rolls back the weekly receipt and allows a retry")
    func atomicRollback() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database)
        try await register(database, user: .owner, installation: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
        try await database.writer.write { db in
            try db.execute(sql: "CREATE TRIGGER fail_digest_delivery BEFORE INSERT ON decay_digest_push_delivery BEGIN SELECT RAISE(ABORT, 'test failure'); END")
        }
        let store = SQLiteDecayDigestStore(database: database, enabled: true, deliveryCreationEnabled: true)
        await #expect(throws: (any Error).self) { try await store.evaluate(at: now, for: .owner) }
        #expect(try await count(database, "decay_digest_event") == 0)
        #expect(try await count(database, "decay_digest_push_delivery") == 0)
        try await database.writer.write { db in try db.execute(sql: "DROP TRIGGER fail_digest_delivery") }
        guard case .issued = try await store.evaluate(at: now, for: .owner) else {
            Issue.record("Failed fan-out must not consume the weekly gate"); return
        }
    }

    @Test("Accepted delivery is idempotent and the disabled delivery gate creates no pushes")
    func completionAndDeliveryGate() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database)
        try await register(database, user: .owner, installation: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
        guard case .issued(_, let deliveries) = try await SQLiteDecayDigestStore(database: database, enabled: true).evaluate(at: now, for: .owner) else {
            Issue.record("Expected receipt"); return
        }
        #expect(deliveries == 0)
        let later = now.addingTimeInterval(604_800)
        _ = try await SQLiteDecayDigestStore(database: database, enabled: true, deliveryCreationEnabled: true).evaluate(at: later, for: .owner)
        let outbox = SQLiteProgressionNotificationOutbox(database: database)
        let claim = try #require(try await outbox.claimDue(at: later, limit: 1, leaseTTL: 30).first)
        #expect(try await outbox.complete(claim, result: .accepted, at: later, retryAt: nil) == .applied)
        #expect(try await outbox.complete(claim, result: .accepted, at: later, retryAt: nil) == .staleLease)
    }

    @Test("Two dropping skills yield one counted push with separate immutable detail rows")
    func distinctSkills() async throws {
        let database = try IronroadDatabase.inMemory()
        try await SQLiteSkillXPStore(database: database).append(workoutID: "two-skills", xpBySkill: [.endurance: 100_000, .conditioning: 100_000], kind: .earned, occurredAt: origin, for: .owner)
        try await register(database, user: .owner, installation: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
        guard case .issued(let id, let deliveries) = try await SQLiteDecayDigestStore(database: database, enabled: true, deliveryCreationEnabled: true).evaluate(at: now, for: .owner) else {
            Issue.record("Expected two-skill digest"); return
        }
        #expect(deliveries == 1)
        let payload = try #require(try await SQLiteGameEventStore(database: database).decayDigest(eventID: id, for: .owner))
        #expect(payload.skills.count == 2)
        #expect(payload.presentation.body == "Both are due to drop by Saturday unless you practise them.")
        #expect(payload.presentation.title == "Endurance and Conditioning are in atrophy")
        #expect(try await count(database, "decay_digest_push_delivery") == 1)
    }

    @Test("Disabled live forecasts do not inspect invalid inputs or mutate storage")
    func disabledLiveSnapshot() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database)
        try await database.writer.write { db in try db.execute(sql: "UPDATE derived_award SET scoring_version = 999") }
        let before = try await liveSnapshotRows(database)
        let result = try await SQLiteDecayDigestStore(database: database).skillsSnapshot(at: now, for: .owner)
        #expect(result == nil)
        #expect(try await liveSnapshotRows(database) == before)
    }

    @Test("Live forecast returns coherent canonical totals without materializing", arguments: ScoringVersion.registry.keys.sorted())
    func liveSnapshotVersions(version: Int) async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database, scoringVersion: version)
        let store = SQLiteDecayDigestStore(database: database, enabled: true)
        let before = try await liveSnapshotRows(database)
        let live = try #require(try await store.skillsSnapshot(at: now, for: .owner))
        #expect(try await liveSnapshotRows(database) == before)
        #expect(live.totals.map(\.skill) == Skill.allCases)
        #expect(live.forecast.generatedAt == now)
        #expect(live.forecast.forecastAt == now.addingTimeInterval(172_800))
        #expect(live.forecast.validUntil == now.addingTimeInterval(300))
        let expected = try await database.writer.read { db in
            let (entries, _) = try readProjectionStream(from: db, for: .owner, bodyMassResolver: { _, _, _ in nil })
            let current = try Projection.replay(stream: entries, versions: ScoringVersion.registry, evaluateDecayThrough: now)
            return Skill.allCases.compactMap { current.totals[$0] }
        }
        #expect(live.totals == expected)
        let endurance = try #require(live.totals.first { $0.skill == .endurance })
        let warning = try #require(live.forecast.skills.first)
        #expect(endurance.total < 98_500)
        #expect(warning.skill == .endurance && warning.totalXPBefore == endurance.total && warning.levelBefore == endurance.level)
        guard case .issued(let id, _) = try await store.evaluate(at: now, for: .owner) else { Issue.record("Expected weekly receipt"); return }
        let receipt = try #require(try await SQLiteGameEventStore(database: database).decayDigest(eventID: id, for: .owner))
        #expect(live.forecast.skills == receipt.skills)
        let afterReceipt = try await liveSnapshotRows(database)
        _ = try await store.skillsSnapshot(at: now, for: .owner)
        #expect(try await liveSnapshotRows(database) == afterReceipt)
    }

    @Test("A live read names the levels lost from the day the page went out, and only to the player who lost them")
    func levelFalls() async throws {
        let database = try IronroadDatabase.inMemory()
        let trained = LevelFall.announcedFrom.addingTimeInterval(-10 * 86_400), later = LevelFall.announcedFrom.addingTimeInterval(20 * 86_400)
        try await seed(database, at: trained)
        let before = try await liveSnapshotRows(database)
        let store = SQLiteDecayDigestStore(database: database, enabled: true)
        func level(_ date: Date) async throws -> Int {
            let live = try #require(try await store.skillsSnapshot(at: date, for: .owner))
            return try #require(live.totals.first { $0.skill == .endurance }).level
        }
        let held = try await level(LevelFall.announcedFrom), left = try await level(later)
        #expect(held > left)
        let read = try #require(try await store.skillsSnapshot(at: later, for: .owner))
        #expect(read.levelFalls.map(\.level) == Array(stride(from: held, to: left, by: -1)))
        #expect(read.levelFalls.allSatisfy { $0.skill == .endurance && $0.lastTrainedAt == trained && ($0.sessionsToWinBack ?? 0) > 0 })
        #expect(try await store.skillsSnapshot(at: LevelFall.announcedFrom, for: .owner)?.levelFalls.isEmpty == true)
        #expect(try await store.skillsSnapshot(at: later, for: UserID("other"))?.levelFalls.isEmpty == true)
        #expect(try await liveSnapshotRows(database) == before)
    }

    @Test("Power's best is the most it was at one time, not what bests reached on different days would come to", arguments: [false, true])
    func bestPower(legacy: Bool) async throws {
        let database = try IronroadDatabase.inMemory(), records = SQLiteSkillXPStore(database: database)
        if legacy {
            try await records.append(workoutID: "ride", xpBySkill: [.endurance: 98_500], kind: .earned, occurredAt: origin, for: .owner)
        } else { try await seed(database) }
        let store = SQLiteDecayDigestStore(database: database, enabled: true)
        func power(day: Double, for user: UserID = .owner) async throws -> [Int?] {
            let live = try #require(try await store.skillsSnapshot(at: origin.addingTimeInterval(day * 86_400), for: user))
            return [HeadlineNumbers.powerLevel(levelsBySkill: Dictionary(uniqueKeysWithValues: live.totals.map { ($0.skill, $0.level) })), live.bestsHeld?.power]
        }
        // Endurance 49, and 31 once it has faded for three months.
        #expect(try await power(day: 1) == [6, 6])
        #expect(try await power(day: 99) == [4, 6])
        #expect(try await power(day: 99, for: UserID("other")) == [1, 1])
        guard !legacy else { return }
        // Chest is 49 only after that. Both at 49 would be 11, and they never were.
        try await records.append(workoutID: "lamp", xpBySkill: [.chest: 98_500], kind: .granted,
                                 occurredAt: origin.addingTimeInterval(100 * 86_400), for: .owner)
        #expect(try await power(day: 101) == [9, 9])
        #expect(try await power(day: 300) == [8, 9])
        // All of Endurance's XP now comes to 50, and it never stood above 49.
        try await records.append(workoutID: "lamp-2", xpBySkill: [.endurance: 8_000], kind: .granted,
                                 occurredAt: origin.addingTimeInterval(301 * 86_400), for: .owner)
        let live = try #require(try await store.skillsSnapshot(at: origin.addingTimeInterval(302 * 86_400), for: .owner))
        let endurance = try #require(live.totals.first { $0.skill == .endurance })
        #expect(endurance.level < 49 && endurance.peakLevel == 50)
        #expect(live.bestsHeld?.level(of: endurance) == 49)
    }

    @Test("Standing grace date follows canonical pause and version without writes", arguments: ScoringVersion.registry.keys.sorted())
    func standingGrace(version: Int) async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database, scoringVersion: version)
        let pauseStart = origin.addingTimeInterval(86_400)
        _ = try await SQLiteDecayPauseStore(database: database).start(at: pauseStart, for: .owner)
        _ = try await SQLiteDecayPauseStore(database: database).end(at: pauseStart.addingTimeInterval(2 * 86_400), for: .owner)
        let before = try await liveSnapshotRows(database)
        let live = try #require(try await SQLiteDecayDigestStore(database: database, enabled: true).skillsSnapshot(at: now, for: .owner))
        let dates = try #require(live.decayStartsAt)
        let expected = SkillDecay.graceEndInstant(lastFedAt: origin,
            graceDays: try #require(ScoringVersion.registry[version]).decay.cardio.graceDays,
            pausedIntervals: [.init(start: pauseStart, end: pauseStart.addingTimeInterval(2 * 86_400))])
        #expect(dates[.endurance] == expected)
        #expect(dates[.chest] == nil)
        #expect(try await liveSnapshotRows(database) == before)
        let other = try #require(try await SQLiteDecayDigestStore(database: database, enabled: true).skillsSnapshot(at: now, for: UserID("other")))
        #expect(other.decayStartsAt?.isEmpty == true)
    }

    @Test("Legacy grants do not reset standing grace; open pauses stop at their effective allowance")
    func legacyStandingGrace() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteSkillXPStore(database: database)
        try await store.append(workoutID: "training", xpBySkill: [.chest: 1000], kind: .earned, occurredAt: origin, for: .owner)
        try await store.append(workoutID: "lamp", xpBySkill: [.chest: 1000], kind: .granted, occurredAt: now, for: .owner)
        let pauseStart = origin.addingTimeInterval(86_400)
        _ = try await SQLiteDecayPauseStore(database: database).start(at: pauseStart, for: .owner)
        let late = origin.addingTimeInterval(60 * 86_400)
        let before = try await liveSnapshotRows(database)
        let live = try #require(try await SQLiteDecayDigestStore(database: database, enabled: true).skillsSnapshot(at: late, for: .owner))
        let effective = SkillDecay.effectiveIntervals([.init(start: pauseStart, end: nil)], rules: .default, now: late)
        #expect(live.decayStartsAt?[.chest] == SkillDecay.graceEndInstant(lastFedAt: origin,
            graceDays: SkillDecay.Rules.default.group(for: .chest).graceDays, pausedIntervals: effective))
        #expect(try await liveSnapshotRows(database) == before)
    }

    @Test("Live forecasts clear after pause or fresh training, retaining the old receipt", arguments: [false, true])
    func liveSnapshotClears(legacy: Bool) async throws {
        let database = try IronroadDatabase.inMemory()
        if legacy {
            try await SQLiteSkillXPStore(database: database).append(workoutID: "live-legacy", xpBySkill: [.endurance: 98_500], kind: .earned, occurredAt: origin, for: .owner)
        } else { try await seed(database) }
        let store = SQLiteDecayDigestStore(database: database, enabled: true)
        let initial = try #require(try await store.skillsSnapshot(at: now, for: .owner))
        #expect(initial.forecast.skills.count == 1)
        let expectedTotal = SkillDecay.projection(peakXP: 98_500, lastFedAt: origin, evaluatedAt: now, rules: ScoringVersion.v1.decay.cardio)
        #expect(abs((initial.totals.first { $0.skill == .endurance }?.total ?? 0) - expectedTotal) < 1e-6)
        guard case .issued(let id, _) = try await store.evaluate(at: now, for: .owner) else { Issue.record("Expected receipt"); return }
        let inbox = SQLiteGameEventStore(database: database)
        let receipt = try await inbox.decayDigest(eventID: id, for: .owner)
        let pauses = SQLiteDecayPauseStore(database: database)
        _ = try await pauses.start(at: now, for: .owner)
        let pausedRows = try await liveSnapshotRows(database)
        let paused = try #require(try await store.skillsSnapshot(at: now, for: .owner))
        #expect(paused.forecast.skills.isEmpty)
        #expect(try await liveSnapshotRows(database) == pausedRows)
        _ = try await pauses.end(at: now, for: .owner)
        if legacy {
            try await SQLiteSkillXPStore(database: database).append(workoutID: "live-fresh", xpBySkill: [.endurance: 500], kind: .earned, occurredAt: now, for: .owner)
        } else {
            let request = DerivedAwardRequest(awardID: "derived-00000000-0000-4000-8000-000000000002", source: "healthkit.workout.endurance", skill: .endurance, xp: 500, occurredAt: now, formulaVersion: 1)
            _ = try await SQLiteDerivedAwardStore(database: database, pilotDropRoll: { 0.999 }).record(request, source: DerivedAwards.validate(request, now: now), receivedAt: now, scoringVersion: 1, for: .owner)
        }
        let trainedRows = try await liveSnapshotRows(database)
        let trained = try #require(try await store.skillsSnapshot(at: now, for: .owner))
        #expect(trained.forecast.skills.isEmpty)
        #expect(try await liveSnapshotRows(database) == trainedRows)
        #expect(try await inbox.decayDigest(eventID: id, for: .owner) == receipt)
    }

    @Test("Live snapshot totals and warnings belong only to the requested account")
    func liveSnapshotAccountScope() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database)
        let other = try UserID("other")
        try await SQLiteSkillXPStore(database: database).append(workoutID: "other-live", xpBySkill: [.endurance: 500], kind: .earned, occurredAt: now, for: other)
        let before = try await liveSnapshotRows(database)
        let store = SQLiteDecayDigestStore(database: database, enabled: true)
        let ownerSnapshot = try #require(try await store.skillsSnapshot(at: now, for: .owner))
        let otherSnapshot = try #require(try await store.skillsSnapshot(at: now, for: other))
        #expect(ownerSnapshot.forecast.skills.count == 1)
        #expect(otherSnapshot.forecast.skills.isEmpty)
        #expect(otherSnapshot.totals.first { $0.skill == .endurance }?.total == 500)
        #expect(try await liveSnapshotRows(database) == before)
    }

    private func liveSnapshotRows(_ database: IronroadDatabase) async throws -> [String: [SQLiteTestRowSnapshot]] {
        try await database.writer.read { db in
            try Dictionary(uniqueKeysWithValues: ["xp_event", "skill_decay_event", "muscle_memory_event", "projection_run", "derived_award", "game_event", "event_receipt", "decay_digest_event", "decay_digest_push_delivery", "push_delivery", "correction_event", "correction_push_delivery", "decay_pause"].map {
                ($0, try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM \($0) ORDER BY rowid"))
            })
        }
    }

    private func seed(_ database: IronroadDatabase, scoringVersion: Int = 1, at instant: Date? = nil) async throws {
        // This peak crosses levels both at days 10→12 (49→48) and 17→19
        // (47→46), so weekly-gate tests have a real warning on both dates.
        let at = instant ?? origin
        let request = DerivedAwardRequest(awardID: "derived-00000000-0000-4000-8000-000000000001", source: "healthkit.workout.endurance", skill: .endurance, xp: 98_500, occurredAt: at, formulaVersion: 1)
        _ = try await SQLiteDerivedAwardStore(database: database, pilotDropRoll: { 0.999 }).record(request, source: DerivedAwards.validate(request, now: at), receivedAt: at, scoringVersion: scoringVersion, for: .owner)
    }

    private func count(_ database: IronroadDatabase, _ table: String) async throws -> Int {
        try await database.writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table)") ?? 0 }
    }

    private func snapshot(_ database: IronroadDatabase) async throws -> [String: [SQLiteTestRowSnapshot]] {
        try await database.writer.read { db in
            try Dictionary(uniqueKeysWithValues: ["xp_event", "skill_decay_event", "muscle_memory_event", "projection_run", "derived_award", "game_event"].map {
                ($0, try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM \($0) ORDER BY rowid"))
            })
        }
    }

    private func register(_ database: IronroadDatabase, user: UserID, installation: String) async throws {
        _ = try await SQLiteDevicePushRegistrationStore(database: database).register(installationID: installation, platform: .ios, environment: .sandbox, token: PushToken(hexadecimal: user == .owner ? "01020304" : "05060708"), expectedRevision: nil, appVersion: "1", at: origin, for: user)
    }
}
