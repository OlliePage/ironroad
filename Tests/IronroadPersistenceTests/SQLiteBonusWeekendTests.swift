import Foundation
import GRDB
import Testing
import IronroadCore
import IronroadServer
@testable import IronroadPersistence

@Suite struct SQLiteBonusWeekendTests {
    @Test func disabledAndHistoricalSourcesStayNeutral() async throws {
        let database = try IronroadDatabase.inMemory()
        let now = Date(timeIntervalSince1970: 1_800_057_600)
        try await database.writer.write { db throws in
            #expect(try stampBonusWeekend(workoutID: "old", startedAt: nil, occurredAt: now, receivedAt: now, in: db, for: .owner) == nil)
        }
        let store = SQLiteBonusWeekendStore(database: database)
        try await store.configure(enabled: true, at: now, seed: 42)
        try await database.writer.write { db throws in
            #expect(try stampBonusWeekend(workoutID: "old", startedAt: nil, occurredAt: now, receivedAt: now, in: db, for: .owner) == nil)
            #expect(try stampBonusWeekend(workoutID: "backdated", startedAt: nil, occurredAt: now.addingTimeInterval(-1), receivedAt: now, in: db, for: .owner) == nil)
        }
    }
    @Test("A weekend a player had not joined for pays them nothing, and pays the owner")
    func weekendBeforeJoining() async throws {
        let database = try IronroadDatabase.inMemory()
        try await SQLiteBonusWeekendStore(database: database).configure(enabled: true, at: Date(timeIntervalSince1970: 1_767_225_600), seed: 42)
        let friend = try UserID("friend")
        try await database.writer.write { db throws in
            let start = Date(timeIntervalSince1970: try #require(
                try Double.fetchOne(db, sql: "SELECT MIN(starts_at) FROM bonus_weekend_schedule WHERE year = 2026")))
            let joined = start.addingTimeInterval(86_400)
            for (user, letter) in [(friend, "a"), (UserID.owner, "b")] {
                try db.execute(sql: "INSERT INTO account (user_id, local_tag, joined_at) VALUES (?, ?, ?)",
                               arguments: [user.rawValue, String(repeating: letter, count: 64), joined.timeIntervalSince1970])
            }
            func isPaid(_ hours: Double, _ user: UserID) throws -> Bool {
                try stampBonusWeekend(workoutID: "\(hours)", startedAt: nil, occurredAt: joined.addingTimeInterval(hours * 3600),
                                      receivedAt: joined.addingTimeInterval(7200), in: db, for: user) != nil
            }
            #expect(try !isPaid(-1, friend))
            #expect(try isPaid(1, friend))
            #expect(try isPaid(-1, .owner))
        }
    }

    @Test func derivedAwardFactorIsOriginalAndRebuildUsesItWithFlagOff() async throws {
        let database = try IronroadDatabase.inMemory()
        let start = Date(timeIntervalSince1970: 1_767_225_600) // 1 Jan 2026 UTC
        let store = SQLiteBonusWeekendStore(database: database)
        try await store.configure(enabled: true, at: start, seed: 42)
        let liveStart = try await database.writer.read { db throws in
            Date(timeIntervalSince1970: try #require(try Double.fetchOne(db, sql: "SELECT starts_at FROM bonus_weekend_schedule WHERE year = 2026 ORDER BY starts_at LIMIT 1")))
        }
        let source = DerivedAwardSources.source(id: "healthkit.workout.endurance")!
        let request = DerivedAwardRequest(awardID: "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", source: source.id,
            skill: .endurance, xp: 100, occurredAt: liveStart.addingTimeInterval(60), formulaVersion: 1)
        _ = try await SQLiteDerivedAwardStore(database: database, pilotDropRoll: { 0.999 }).record(request, source: source, receivedAt: request.occurredAt, for: .owner)
        let before = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        let earned = try #require(before.first { $0.skill == .endurance }).earned
        #expect(abs(earned - 100 * ScoringVersion.current.levelMultiplier(forLevel: 1) * 1.5) < 1e-8)
        try await store.configure(enabled: false, at: liveStart.addingTimeInterval(3 * 86400))
        try await database.writer.write { db throws in
            let (stream, _) = try readProjectionStream(from: db, for: .owner, bodyMassResolver: { _, _, _ in nil })
            let rebuilt = try Projection.replay(stream: stream, versions: ScoringVersion.registry, evaluateDecayThrough: request.occurredAt)
            #expect(abs(rebuilt.totals[.endurance]!.earned - earned) < 1e-8)
            #expect(try readBonusWeekend(workoutID: request.awardID, in: db, for: .owner)?.startsAt == liveStart)
        }
        #expect(try await store.live(at: request.occurredAt) == nil)
    }
    @Test func persistedScheduleAndLiveReadNeverRevealFutureWindows() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteBonusWeekendStore(database: database)
        let date = Date(timeIntervalSince1970: 1_767_225_600)
        try await store.configure(enabled: true, at: date, seed: 100)
        #expect(try await store.live(at: date) == nil)
        let starts = try await database.writer.read { db throws in try Double.fetchAll(db, sql: "SELECT starts_at FROM bonus_weekend_schedule WHERE year IN (2026, 2027) ORDER BY starts_at") }
        try await store.configure(enabled: true, at: date, seed: 999)
        let repeated = try await database.writer.read { db throws in try Double.fetchAll(db, sql: "SELECT starts_at FROM bonus_weekend_schedule WHERE year IN (2026, 2027) ORDER BY starts_at") }
        #expect(starts == repeated)
        for (a, b) in zip(starts, starts.dropFirst()) { #expect(b - a >= 28 * 86400) }
    }
    @Test func liftingCardioEnergyAndOriginalReceiptsKeepTheSameFactorAfterReplay() async throws {
        let normal = try IronroadDatabase.inMemory(), boosted = try IronroadDatabase.inMemory()
        let bonusStore = SQLiteBonusWeekendStore(database: boosted)
        try await bonusStore.configure(enabled: true, at: Date(timeIntervalSince1970: 1_767_225_600), seed: 42)
        let start = try await boosted.writer.read { db throws in
            Date(timeIntervalSince1970: try #require(try Double.fetchOne(db, sql: "SELECT MIN(starts_at) FROM bonus_weekend_schedule WHERE year = 2026")))
        }
        let end = start.addingTimeInterval(3600)
        let fixture = SQLiteEnergyCheckReplayTests()
        for database in [normal, boosted] { try await fixture.process(database, id: "weekend", at: end, sets: 3, cardio: true, cached: true) }
        let ordinary = try #require(try await SQLiteWorkoutHistoryStore(database: normal).workout(id: "weekend", for: .owner))
        let enhanced = try #require(try await SQLiteWorkoutHistoryStore(database: boosted).workout(id: "weekend", for: .owner))
        #expect(abs(enhanced.totalXP - ordinary.totalXP * 1.5) < 1e-8)
        #expect(enhanced.bonusWeekend?.startsAt == start)
        #expect(enhanced.activities?.first?.bonusWeekend?.startsAt == start)
        let original = try #require(try await SQLiteWorkoutHistoryStore(database: boosted).workout(id: "weekend", frozenOriginal: true, for: .owner))
        #expect(original.bonusWeekend?.startsAt == start)
        let rows = try await boosted.writer.read { db throws in
            try Double.fetchOne(db, sql: "SELECT SUM(xp) FROM workout_set_xp WHERE workout_id = 'weekend'") ?? 0
        }
        let ordinaryRows = try await normal.writer.read { db throws in
            try Double.fetchOne(db, sql: "SELECT SUM(xp) FROM workout_set_xp WHERE workout_id = 'weekend'") ?? 0
        }
        #expect(abs(rows - ordinaryRows * 1.5) < 1e-8)
        try await bonusStore.configure(enabled: false, at: end)
        try await boosted.writer.write { db throws in
            _ = try performReplay(anchor: nil, reason: .devReplay, now: end, in: db, for: .owner, bodyMassResolver: { _, _, _ in 80 })
        }
        let replayed = try #require(try await SQLiteWorkoutHistoryStore(database: boosted).workout(id: "weekend", for: .owner))
        #expect(abs(replayed.totalXP - enhanced.totalXP) < 1e-8)
        #expect(replayed.bonusWeekend == enhanced.bonusWeekend)
    }

    /// The phone shows the bonus for a session begun before the weekend ends, so
    /// one that finishes just after the end has to be paid it.
    @Test("A workout counts if it starts or ends inside the weekend", arguments: [
        (minutes: 15.0, fromWeekendsStart: true, counts: true),
        (minutes: 15, fromWeekendsStart: false, counts: true),
        (minutes: 30, fromWeekendsStart: false, counts: false),
        (minutes: -1, fromWeekendsStart: true, counts: false)
    ])
    func countsFromEitherEnd(minutes: Double, fromWeekendsStart: Bool, counts: Bool) async throws {
        let normal = try IronroadDatabase.inMemory(), boosted = try IronroadDatabase.inMemory()
        try await SQLiteBonusWeekendStore(database: boosted)
            .configure(enabled: true, at: Date(timeIntervalSince1970: 1_767_225_600), seed: 42)
        let weekend = try await boosted.writer.read { db throws in
            BonusWeekend(startsAt: Date(timeIntervalSince1970: try #require(
                try Double.fetchOne(db, sql: "SELECT MIN(starts_at) FROM bonus_weekend_schedule WHERE year = 2026"))))
        }
        // The fixture's workouts last half an hour.
        let end = (fromWeekendsStart ? weekend.startsAt : weekend.endsAt).addingTimeInterval(minutes * 60)
        for database in [normal, boosted] {
            try await SQLiteEnergyCheckReplayTests().process(database, id: "late", at: end, sets: 3, cardio: true)
        }
        let ordinary = try #require(try await SQLiteWorkoutHistoryStore(database: normal).workout(id: "late", for: .owner))
        let paid = try #require(try await SQLiteWorkoutHistoryStore(database: boosted).workout(id: "late", for: .owner))
        #expect(abs(paid.totalXP - ordinary.totalXP * (counts ? 1.5 : 1)) < 1e-8)
        #expect(paid.bonusWeekend == (counts ? weekend : nil))
        #expect(paid.activities?.first?.bonusWeekend == (counts ? weekend : nil))
    }
    @Test func startNoticeIsOnceOnlyAndUsesBonusPreferenceAndDurableOutbox() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteBonusWeekendStore(database: database, pushEnabled: true)
        try await store.configure(enabled: true, at: Date(timeIntervalSince1970: 1_767_225_600), seed: 42)
        let start = try await database.writer.read { db throws in
            Date(timeIntervalSince1970: try #require(try Double.fetchOne(db, sql: "SELECT MIN(starts_at) FROM bonus_weekend_schedule WHERE year = 2026")))
        }
        _ = try await SQLiteDevicePushRegistrationStore(database: database).register(
            installationID: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa", platform: .ios, environment: .sandbox,
            token: try PushToken(hexadecimal: "01020304"), expectedRevision: nil, appVersion: "0.1.0 (1)", at: start, for: .owner)
        try await store.recordStart(at: start.addingTimeInterval(-1), for: .owner)
        try await store.recordStart(at: start, for: .owner)
        try await store.recordStart(at: start.addingTimeInterval(1), for: .owner)
        let outbox = SQLiteProgressionNotificationOutbox(database: database)
        let claims = try await outbox.claimDue(at: start.addingTimeInterval(2), limit: 20, leaseTTL: 60)
        #expect(claims.count == 1)
        #expect(claims.first?.presentation.category == .bonusWeekend)
        #expect(claims.first?.presentation.route == .bonusWeekend)
        if let claim = claims.first {
            #expect(try await outbox.complete(claim, result: .accepted, at: start.addingTimeInterval(3), retryAt: nil) == .applied)
        }
        let count = try await database.writer.read { db throws in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM bonus_weekend_notice") }
        #expect(count == 1)
    }

    /// The phone's zone, not the Watch's, and London where no phone has said.
    @Test("The notification says when it ends where the player's phone is", arguments: [
        (nil, nil, "Europe/London"), ("America/New_York", nil, "America/New_York"),
        ("Asia/Kolkata", "America/New_York", "Asia/Kolkata"), (nil, "America/New_York", "Europe/London")
    ] as [(String?, String?, String)])
    func noticeIsInThePhonesTime(phone: String?, watch: String?, expected: String) async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteBonusWeekendStore(database: database, pushEnabled: true)
        try await store.configure(enabled: true, at: Date(timeIntervalSince1970: 1_767_225_600), seed: 42)
        let start = try await database.writer.read { db throws in
            Date(timeIntervalSince1970: try #require(try Double.fetchOne(db, sql: "SELECT MIN(starts_at) FROM bonus_weekend_schedule WHERE year = 2026")))
        }
        let devices = SQLiteDevicePushRegistrationStore(database: database)
        for (zone, platform, installation) in [(phone, PushPlatform.ios, "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"),
                                               (watch, .watchos, "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb")] {
            guard let zone else { continue }
            _ = try await devices.register(installationID: installation, platform: platform, environment: .sandbox,
                token: try PushToken(hexadecimal: platform == .ios ? "01020304" : "05060708"), expectedRevision: nil,
                appVersion: "0.1.0 (1)", at: start, for: .owner)
            _ = try await devices.updateTimeZone(installationID: installation, platform: platform,
                timeZoneIdentifier: zone, at: start.addingTimeInterval(platform == .ios ? 0 : 60), for: .owner)
        }
        try await store.recordStart(at: start.addingTimeInterval(120), for: .owner)

        let stored = try await database.writer.read { db throws in
            try #require(try String.fetchOne(db, sql: "SELECT presentation_json FROM bonus_weekend_notice"))
        }
        let notice = try APIJSONCoding.decode(WorkoutOutcomePresentationPayload.self, from: Data(stored.utf8))
        let end = BonusWeekend(startsAt: start).endDescription(in: try #require(TimeZone(identifier: expected)))
        #expect(notice.body == "Every workout earns half again until \(end).")
        #expect(!notice.body.contains("UTC"))
    }

    @Test func optOutAndPushOffNeverQueueABacklog() async throws {
        for pushEnabled in [true, false] {
            let database = try IronroadDatabase.inMemory()
            let store = SQLiteBonusWeekendStore(database: database, pushEnabled: pushEnabled)
            try await store.configure(enabled: true, at: Date(timeIntervalSince1970: 1_767_225_600), seed: 42)
            let start = try await database.writer.read { db throws in
                Date(timeIntervalSince1970: try #require(try Double.fetchOne(db, sql: "SELECT MIN(starts_at) FROM bonus_weekend_schedule WHERE year = 2026")))
            }
            _ = try await SQLiteDevicePushRegistrationStore(database: database).register(
                installationID: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa", platform: .ios, environment: .sandbox,
                token: try PushToken(hexadecimal: "01020304"), expectedRevision: nil, appVersion: "0.1.0 (1)", at: start, for: .owner)
            try await database.writer.write { db throws in
                try db.execute(sql: "UPDATE notification_preference SET bonus_events = ? WHERE user_id = 'owner'", arguments: [!pushEnabled])
            }
            try await store.recordStart(at: start, for: .owner)
            try await database.writer.write { db throws in
                try db.execute(sql: "UPDATE notification_preference SET bonus_events = 1 WHERE user_id = 'owner'")
            }
            let restarted = SQLiteBonusWeekendStore(database: database, pushEnabled: true)
            try await restarted.recordStart(at: start.addingTimeInterval(1), for: .owner)
            let counts = try await database.writer.read { db throws in
                (try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM bonus_weekend_notice"),
                 try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM bonus_weekend_push_delivery"))
            }
            #expect(counts.0 == 1 && counts.1 == 0)
        }
    }

}
