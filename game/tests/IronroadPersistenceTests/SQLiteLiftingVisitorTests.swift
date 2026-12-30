import Foundation
import GRDB
import HevyKit
import IronroadCore
@testable import IronroadServer
import Logging
import Testing

@testable import IronroadPersistence

/// `it-random-events-server`: the Drystone Waller and the Gatepost, drawn and
/// judged inside the Hevy score commit behind `LIFTING_VISITORS_ENABLED`.
@Suite("Lifting visitors in the score commit")
struct SQLiteLiftingVisitorTests {
    private static let origin = Date(timeIntervalSince1970: 1_788_270_000)
    /// Every gate open and nothing left to chance except the visitor's own
    /// template: arrival and cosmetic always, never a stretch.
    private static let certain = RandomEventRules(
        arrivalChancePercent: 100, stretchChancePercent: 0, cosmeticChancePercent: 100
    )

    private static func day(_ count: Double) -> Date {
        origin.addingTimeInterval(count * RandomEventRules.secondsPerDay)
    }

    // MARK: - Fixtures

    private struct TracedSet {
        let skill: Skill
        let weight: Double?
        let repetitions: Double?
        let holdSeconds: Double?
    }

    private static func lifts(_ skill: Skill, count: Int) -> [TracedSet] {
        Array(repeating: TracedSet(skill: skill, weight: 100, repetitions: 5, holdSeconds: nil), count: count)
    }

    private static func holds(count: Int, seconds: Double) -> [TracedSet] {
        Array(repeating: TracedSet(skill: .core, weight: nil, repetitions: nil, holdSeconds: seconds), count: count)
    }

    /// One exercise, every set scored and attributed to one skill, ending at
    /// `endedAt` after `minutes` minutes.
    private static func workout(_ id: String, _ sets: [TracedSet], endingAt endedAt: Date,
                                minutes: Double = 60) -> WorkoutDetailPayload {
        let startedAt = endedAt.addingTimeInterval(-minutes * 60)
        let payloads = sets.enumerated().map { index, set in
            WorkoutSetPayload(
                index: index, type: "normal", weightKilograms: set.weight, repetitions: set.repetitions,
                distanceMetres: nil, durationSeconds: set.holdSeconds, rpe: nil,
                attributions: [WorkoutXPAttributionPayload(skill: set.skill, xp: 50)],
                isScored: true, message: nil
            )
        }
        let totals = sets.reduce(into: [Skill: Double]()) { $0[$1.skill, default: 0] += 50 }
        return WorkoutDetailPayload(
            id: id, title: "Session", startedAt: startedAt, endedAt: endedAt,
            attributions: Skill.allCases.compactMap { skill in
                totals[skill].map { WorkoutXPAttributionPayload(skill: skill, xp: $0) }
            },
            // `isWeightAndReps: true` — every fixture here logs a real
            // weight_reps-style lift or an unweighted hold, matching the
            // exercise a real `weight_reps` Hevy template would give
            // (PR #168 review, 2026-09-24: `WorkoutExercisePayload` defaults
            // this to `false`, so a hand-built trace must say so explicitly
            // or `bestWeightKilograms` would never see a qualifying set).
            exercises: [WorkoutExercisePayload(
                index: 0, title: "Exercise", templateID: "template", sets: payloads,
                isWeightAndReps: true
            )],
            detailsAvailable: true, detailMessage: nil,
            recoveryEnergyDebit: RecoveryEnergyWorkoutDebit(
                workoutID: id, startedAt: startedAt, occurredAt: endedAt, title: "Session", cost: 20, formulaVersion: 1
            )
        )
    }

    private static func store(_ database: IronroadDatabase, at now: Date, enabled: Bool = true,
                              rules: RandomEventRules = certain, pushes: Bool = false,
                              eventID: String? = nil, bodyMassKilograms: Double? = nil) -> SQLiteWorkoutScoreStore {
        SQLiteWorkoutScoreStore(
            database: database, bodyMassResolver: { _, _, _ in bodyMassKilograms }, now: { now }, user: .owner,
            eventIDGenerator: { eventID ?? "evt_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased() },
            deliveryCreationEnabled: pushes, liftingVisitorsEnabled: enabled, randomEventRules: rules,
            pilotDropRoll: { 0.999 }
        )
    }

    /// Commits `workout` as the server would when it is delivered at `now`
    /// (by default the moment it ended). `bodyMassKilograms` is `nil` by
    /// default, the same as production reads it before a body mass is on
    /// file — `strength_goal` cannot be drawn without one (Ollie,
    /// 2026-09-24), so these fixtures only ever draw the Waller's other
    /// two templates unless a caller opts in.
    private static func commit(_ database: IronroadDatabase, _ workout: WorkoutDetailPayload, deliveredAt now: Date? = nil,
                               enabled: Bool = true, rules: RandomEventRules = certain, pushes: Bool = false,
                               bodyMassKilograms: Double? = nil) async throws {
        try await commit(store(database, at: now ?? workout.endedAt, enabled: enabled, rules: rules, pushes: pushes,
                               bodyMassKilograms: bodyMassKilograms), workout)
    }

    private static func commit(_ store: SQLiteWorkoutScoreStore, _ workout: WorkoutDetailPayload) async throws {
        let xp = workout.attributions.reduce(into: [Skill: Double]()) { totals, attribution in
            if let skill = Skill(rawValue: attribution.skill) { totals[skill] = attribution.xp }
        }
        _ = try await store.commit(
            workoutID: workout.id, xpBySkill: xp, kind: .earned, occurredAt: workout.endedAt,
            rollingBests: [:], workout: workout, recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
            equipmentDrops: [], petRolls: [:], sessionDrops: [], clueScrollRoll: nil
        )
    }

    private static func events(_ database: IronroadDatabase) async throws -> [SQLiteTestRowSnapshot] {
        try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM random_event ORDER BY id")
        }
    }

    private static func frozen(_ row: SQLiteTestRowSnapshot) throws -> RandomEventPayload {
        try APIJSONCoding.decode(RandomEventPayload.self, from: Data((row["payload_json"] as String).utf8))
    }

    private static func bag(_ database: IronroadDatabase) async throws -> [String: Int] {
        try await database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT item_id, quantity FROM bag_item WHERE user_id = 'owner'")
                .reduce(into: [:]) { $0[$1["item_id"] as String] = $1["quantity"] as Int }
        }
    }

    private static func count(_ database: IronroadDatabase, _ table: String) async throws -> Int {
        try await database.writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table)") ?? 0 }
    }

    /// Every row of every table, less what differs between two identical
    /// runs of master itself: the migration's wall-clock Kinetics start, each
    /// workout's random Energy challenge, and the key order of stored JSON.
    private static func everyRow(_ database: IronroadDatabase) async throws -> [String: [String]] {
        let volatile: Set<String> = ["kinetics_policy.enabled_at", "recovery_energy_xp_outcome.challenge"]
        return try await database.writer.read { db in
            let tables = try String.fetchAll(db, sql: """
                SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name
                """)
            return try Dictionary(uniqueKeysWithValues: tables.map { table in
                (table, try Row.fetchAll(db, sql: "SELECT * FROM \(table)").map { row in
                    row.map { column, value -> String in
                        if volatile.contains("\(table).\(column)") { return "\(column):*" }
                        if let text = String.fromDatabaseValue(value), text.hasPrefix("{"),
                           let object = try? JSONSerialization.jsonObject(with: Data(text.utf8)),
                           let sorted = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) {
                            return "\(column):" + String(decoding: sorted, as: UTF8.self)
                        }
                        return "\(column):\(value)"
                    }.joined(separator: " ")
                })
            })
        }
    }

    private static func register(_ database: IronroadDatabase) async throws {
        _ = try await SQLiteDevicePushRegistrationStore(database: database).register(
            installationID: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", platform: .ios, environment: .sandbox,
            token: PushToken(hexadecimal: "01020304"), expectedRevision: nil, appVersion: "1", at: origin, for: .owner
        )
    }

    private static func setBonusEvents(_ enabled: Bool, _ database: IronroadDatabase) async throws {
        let preferences = SQLiteNotificationPreferenceStore(database: database)
        let current = try await preferences.current(for: .owner)
        let set = current.preferences
        _ = try await preferences.replace(NotificationPreferenceSet(
            workoutSummaries: set.workoutSummaries, levelUps: set.levelUps, lootReady: set.lootReady,
            zeroXPDiagnostics: set.zeroXPDiagnostics, decayWarnings: set.decayWarnings, bonusEvents: enabled
        ), expectedRevision: current.revision, at: origin, for: .owner)
    }

    // MARK: - The flag

    @Test("With the flag off every table matches a store built without visitor settings")
    func flagOffChangesNothing() async throws {
        let untouched = try IronroadDatabase.inMemory()
        let gated = try IronroadDatabase.inMemory()
        for (index, when) in [Self.day(0), Self.day(6), Self.day(12)].enumerated() {
            let session = Self.workout("w\(index)", Self.lifts(.chest, count: 30), endingAt: when)
            let eventID = "evt_" + String(repeating: String(index), count: 32)
            try await Self.commit(SQLiteWorkoutScoreStore(database: untouched, now: { when }, user: .owner,
                eventIDGenerator: { eventID },
                pilotDropRoll: { 0.999 }), session)
            try await Self.commit(Self.store(gated, at: when, enabled: false, eventID: eventID), session)
        }
        let expected = try await Self.everyRow(untouched)
        let actual = try await Self.everyRow(gated)
        #expect(actual.keys.sorted() == expected.keys.sorted())
        for (table, rows) in expected { #expect(actual[table] == rows, "\(table)") }
        for table in ["random_event", "random_event_reward", "random_event_arrival_notice", "random_event_push_delivery"] {
            #expect(try await Self.count(gated, table) == 0)
        }
    }

    @Test("The event read exposes authoritative best progress, without adding attempts together")
    func boardProgressUsesBestWithinWindowAttempt() async throws {
        let database = try IronroadDatabase.inMemory()
        try await Self.commit(database, Self.workout("w0", Self.lifts(.chest, count: 30), endingAt: Self.day(0)))
        let arrived = try #require(try await Self.events(database).first)
        let frozenBytes: String = arrived["payload_json"]
        let visit = try Self.frozen(arrived)
        #expect(visit.templateID == .effortsOnSkill)
        try await Self.commit(database, Self.workout("partial", Self.lifts(.chest, count: 2), endingAt: Self.day(1)))
        func visibleProgress() async throws -> Int? {
            let shown = try await SQLiteRandomEventStore(database: database, liftingVisitorsEnabled: true)
                .events(at: Self.day(2), for: .owner)
            let object = try #require(JSONSerialization.jsonObject(with: APIJSONCoding.encode(shown.active)) as? [String: Any])
            return object["progress"] as? Int
        }
        #expect(try await visibleProgress() == 2)
        try await Self.commit(database, Self.workout("shorter", Self.lifts(.chest, count: 1), endingAt: Self.day(2)))
        #expect(try await visibleProgress() == 2)
        try await Self.commit(database, Self.workout("before-arrival", Self.lifts(.chest, count: 3), endingAt: Self.day(-1)))
        #expect(try await visibleProgress() == 2)
        #expect(try await Self.count(database, "random_event_reward") == 0)
        let after = try #require(try await Self.events(database).first)
        #expect(after["payload_json"] as String == frozenBytes)
        #expect(try await SQLiteRandomEventStore(database: database, liftingVisitorsEnabled: true)
            .events(at: Self.day(2), for: UserID("other")).active == nil)
    }

    @Test("A challenge not met is kept as failed with the best that was done, and one met late moves to met")
    func theTally() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteRandomEventStore(database: database, liftingVisitorsEnabled: true)
        func record(onDay days: Double) async throws -> RandomEventVisitorRecord? {
            try await store.events(at: Self.day(days), for: .owner).records?.first
        }
        try await Self.commit(database, Self.workout("w0", Self.lifts(.chest, count: 30), endingAt: Self.day(0)))
        let asked = try Self.frozen(try #require(try await Self.events(database).first)).params
        #expect(try await record(onDay: 13) == nil)
        let untouched = try #require(try await record(onDay: 15))
        #expect(untouched.failed == 1 && untouched.visits.first?.reached == 0)

        // Scored while the visitors were switched off: something was done, and nobody looked.
        try await Self.commit(database, Self.workout("unseen", Self.lifts(.chest, count: 1), endingAt: Self.day(1)), enabled: false)
        let unknown = try #require(try await record(onDay: 15))
        #expect(unknown.failed == 1 && unknown.visits.first?.reached == nil)

        for (day, count) in [(2.0, 2), (3.0, 1)] {
            try await Self.commit(database, Self.workout("day\(day)", Self.lifts(.chest, count: count), endingAt: Self.day(day)))
        }
        let failed = try #require(try await record(onDay: 15))
        #expect(failed.visitorID == .quarryman && failed.met == 0 && failed.failed == 1)
        let kept = try #require(failed.visits.first)
        #expect(!kept.isMet && kept.reached == 2 && kept.params == asked && kept.endedAt == Self.day(14))
        #expect(try await store.events(at: Self.day(15), for: .owner).departed.first?.progress == 2)

        try await Self.commit(database, Self.workout("late", Self.lifts(.chest, count: 30), endingAt: Self.day(13)),
                              deliveredAt: Self.day(16))
        let met = try #require(try await record(onDay: 16))
        #expect(met.met == 1 && met.failed == 0 && met.visits.first?.reached == 30)
        #expect(try await SQLiteRandomEventStore(database: database).events(at: Self.day(16), for: .owner).records == [])
    }

    // MARK: - Arrival

    @Test("A scored workout summons a lifting visitor: one live at a time, five days between arrivals")
    func arrivalGates() async throws {
        let database = try IronroadDatabase.inMemory()
        try await Self.commit(database, Self.workout("w0", Self.lifts(.chest, count: 30), endingAt: Self.day(0)))
        let first = try #require(try await Self.events(database).first)
        let visit = try Self.frozen(first)
        #expect(first["source_ref"] as String == "w0")
        #expect(visit.visitorID == .quarryman)
        #expect(visit.templateID == .effortsOnSkill)
        #expect(visit.params.skill == .chest)
        #expect(visit.arrivedAt == Self.day(0))
        #expect(visit.departsAt == Self.day(14))
        #expect(visit.reward.map(\.itemID).contains("quarryman_ring"))

        try await Self.commit(database, Self.workout("w1", Self.lifts(.chest, count: 1), endingAt: Self.day(1)))
        #expect(try await Self.events(database).count == 1)
        try await Self.commit(database, Self.workout("w2", Self.lifts(.chest, count: 30), endingAt: Self.day(2)))
        #expect(try await Self.events(database).first?.optional("completed_ref") == "w2")
        // Nothing live now, but the last arrival was only three days ago.
        try await Self.commit(database, Self.workout("w3", Self.lifts(.chest, count: 30), endingAt: Self.day(3)))
        #expect(try await Self.events(database).count == 1)
        try await Self.commit(database, Self.workout("w4", Self.lifts(.chest, count: 30), endingAt: Self.day(5)))
        let second = try await Self.events(database)
        #expect(second.count == 2)
        #expect(second.last?["source_ref"] as String? == "w4")
    }

    @Test("A live Roadwarden keeps the lifting visitors away, and a live lifting visitor keeps him away")
    func oneLiveVisitAcrossBothPaths() async throws {
        let source = try #require(DerivedAwardSources.source(id: "healthkit.workout.endurance"))
        func award(at date: Date) -> DerivedAwardRequest {
            DerivedAwardRequest(awardID: "derived-00000000-0000-4000-8000-000000000001",
                source: source.id, skill: .endurance, xp: 1_000, occurredAt: date, formulaVersion: 1)
        }
        func visitors(_ database: IronroadDatabase) async throws -> [RandomEventVisitorID] {
            try await Self.events(database).map { try Self.frozen($0).visitorID }
        }
        let roadFirst = try IronroadDatabase.inMemory()
        try await SQLiteRandomEventStore(database: roadFirst, enabled: true)
            .setCapability(.init(roadwardenHealth: true), at: Self.day(0), for: .owner)
        _ = try await SQLiteDerivedAwardStore(database: roadFirst, bodyMassResolver: { _, _, _ in 80 }, randomEventsEnabled: true,
            randomEventRules: Self.certain, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 },
            pilotDropRoll: { 0.999 })
            .record(award(at: Self.day(0)), source: source, receivedAt: Self.day(0), for: .owner)
        try await Self.processor(roadFirst, Self.hevy("w0", sets: 30, endingAt: Self.day(6)), at: Self.day(6))
            .process(workoutID: "w0")
        #expect(try await visitors(roadFirst) == [.roadwarden])

        let liftFirst = try IronroadDatabase.inMemory()
        try await SQLiteRandomEventStore(database: liftFirst, enabled: true)
            .setCapability(.init(roadwardenHealth: true), at: Self.day(0), for: .owner)
        try await Self.processor(liftFirst, Self.hevy("w0", sets: 30, endingAt: Self.day(0)), at: Self.day(0))
            .process(workoutID: "w0")
        _ = try await SQLiteDerivedAwardStore(database: liftFirst, bodyMassResolver: { _, _, _ in 80 }, randomEventsEnabled: true,
            randomEventRules: Self.certain, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 },
            pilotDropRoll: { 0.999 })
            .record(award(at: Self.day(6)), source: source, receivedAt: Self.day(6), for: .owner)
        #expect(try await visitors(liftFirst) == [.quarryman])
    }

    @Test("An imported workout older than the history window summons nobody")
    func oldWorkoutSummonsNobody() async throws {
        let database = try IronroadDatabase.inMemory()
        let old = Self.workout("old", Self.lifts(.chest, count: 30), endingAt: Self.day(0))
        try await Self.commit(database, old, deliveredAt: Self.day(91))
        #expect(try await Self.events(database).isEmpty)
    }

    // MARK: - Judging and reward

    @Test("The Drystone Waller is judged from the set trace and pays the lamp and his ring once")
    func quarrymanCompletesOnce() async throws {
        let database = try IronroadDatabase.inMemory()
        // The summoning sitting already meets any efforts target on the
        // ladder; it must still not complete the visit it summoned.
        try await Self.commit(database, Self.workout("w0", Self.lifts(.chest, count: 30), endingAt: Self.day(0)))
        let summoned = try #require(try await Self.events(database).first)
        #expect(summoned.optional("completed_at") as Double? == nil)
        let visit = try Self.frozen(summoned)
        #expect(visit.params.target > 1)

        try await Self.commit(database, Self.workout("w1", Self.lifts(.chest, count: visit.params.target - 1), endingAt: Self.day(1)))
        #expect(try await Self.events(database).first?.optional("completed_at") as Double? == nil)
        #expect(try await Self.bag(database).isEmpty)

        let completion = Self.day(2).addingTimeInterval(120)
        try await Self.commit(database, Self.workout("w2", Self.lifts(.chest, count: visit.params.target), endingAt: Self.day(2)),
                              deliveredAt: completion)
        let completed = try #require(try await Self.events(database).first)
        #expect(completed["completed_ref"] as String == "w2")
        #expect(completed["completed_at"] as Double == completion.timeIntervalSince1970)
        #expect(try await Self.bag(database) == [visit.lampGrade.itemID.rawValue: 1, "quarryman_ring": 1])
        let rewards = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM random_event_reward ORDER BY item_id")
        }
        #expect(rewards.count == 2)
        #expect(rewards.allSatisfy { $0["proof_award_id"] as String == "w2" })

        try await Self.commit(database, Self.workout("w3", Self.lifts(.chest, count: 30), endingAt: Self.day(3)))
        #expect(try await Self.bag(database) == [visit.lampGrade.itemID.rawValue: 1, "quarryman_ring": 1])
        #expect(try await Self.count(database, "random_event_reward") == 2)
    }

    @Test("A strength_goal challenge is judged from the set trace and completes on a real qualifying set")
    func quarrymanStrengthGoalCompletesFromASet() async throws {
        // Which of the Waller's three templates is drawn is the
        // generator's own business, not this test's, so this searches
        // rather than hard-codes a source ref — the first one (with a body
        // mass on file, unlike every other fixture here) that summons a
        // `strength_goal` challenge. PR #168 review, 2026-09-24: nothing
        // previously drove a strength_goal to completion end to end,
        // through the server's own store rather than the judge in
        // isolation, so reverting the trace-extraction wiring in
        // `RandomEventSession.from(workout:)` could pass every other test
        // here while no strength_goal could ever actually complete.
        var found: (id: String, visit: RandomEventPayload)?
        for index in 0..<200 {
            let id = "search\(index)"
            let database = try IronroadDatabase.inMemory()
            try await Self.commit(database, Self.workout(id, Self.lifts(.chest, count: 30), endingAt: Self.day(0)),
                                  bodyMassKilograms: 80)
            guard let row = try await Self.events(database).first, let visit = try? Self.frozen(row),
                  visit.templateID == .strengthGoal else { continue }
            found = (id, visit)
            break
        }
        let (searchID, visit) = try #require(found, "no source ref drew a strength_goal challenge in 200 tries")
        #expect(visit.params.skill == .chest)
        #expect(visit.params.reps > 0)

        let database = try IronroadDatabase.inMemory()
        try await Self.commit(database, Self.workout(searchID, Self.lifts(.chest, count: 30), endingAt: Self.day(0)),
                              bodyMassKilograms: 80)
        // Exactly the target weight for exactly the target reps, on the
        // named skill: the minimum a real set must be to qualify.
        let qualifying = TracedSet(skill: .chest, weight: Double(visit.params.target) / 10, repetitions: Double(visit.params.reps), holdSeconds: nil)
        // A heavier set with too few reps must not complete it on its own.
        let heavyButShort = TracedSet(skill: .chest, weight: Double(visit.params.target) / 10 * 2, repetitions: 1, holdSeconds: nil)
        try await Self.commit(database, Self.workout("w-short", [heavyButShort], endingAt: Self.day(1)),
                              bodyMassKilograms: 80)
        #expect(try await Self.events(database).first?.optional("completed_at") as Double? == nil)

        let completion = Self.day(2)
        try await Self.commit(database, Self.workout("w-complete", [qualifying], endingAt: completion), bodyMassKilograms: 80)
        let completed = try #require(try await Self.events(database).first)
        #expect(completed["completed_ref"] as String == "w-complete")
        #expect(try await Self.bag(database) == [visit.lampGrade.itemID.rawValue: 1, "quarryman_ring": 1])
    }

    @Test("Through the real processor, strength_goal is judged by the exercise's tagged primary skill, not any secondary skill the same set also scores XP for")
    func strengthGoalThroughRealProcessorUsesTaggedPrimaryOnly() async throws {
        // `HamstringsTemplate` scores every set for Hamstrings (primary),
        // Back and Glutes (secondary) at once. If `primarySkill` ever
        // stopped being threaded from `ScoringWorkoutProcessor` through to
        // `WorkoutExercisePayload`, the judge's own sole-skill fallback
        // could not recover it — three skills score, not one — so no
        // strength_goal challenge could ever complete here (PR #168 second
        // review, 2026-09-24). Two source refs are searched for: one whose
        // drawn challenge targets Hamstrings (the tagged primary) and one
        // whose drawn challenge targets Back or Glutes (a mere secondary).
        var onPrimary: (id: String, visit: RandomEventPayload)?
        var onSecondary: (id: String, visit: RandomEventPayload)?
        for index in 0..<400 {
            if onPrimary != nil, onSecondary != nil { break }
            let id = "search\(index)"
            let database = try IronroadDatabase.inMemory()
            try await Self.processor(database, Self.hevy(id, sets: 30, endingAt: Self.day(0)), at: Self.day(0),
                                     templates: HamstringsTemplate()).process(workoutID: id)
            guard let row = try await Self.events(database).first, let visit = try? Self.frozen(row),
                  visit.templateID == .strengthGoal, let skill = visit.params.skill else { continue }
            if skill == .hamstrings, onPrimary == nil {
                onPrimary = (id, visit)
            } else if [.back, .glutes].contains(skill), onSecondary == nil {
                onSecondary = (id, visit)
            }
        }
        let (primaryID, primaryVisit) = try #require(onPrimary, "no source ref drew a strength_goal on Hamstrings in 400 tries")
        let (secondaryID, secondaryVisit) = try #require(onSecondary, "no source ref drew a strength_goal on Back/Glutes in 400 tries")

        // A qualifying set completes a challenge drawn on the tagged primary.
        let primaryDB = try IronroadDatabase.inMemory()
        try await Self.processor(primaryDB, Self.hevy(primaryID, sets: 30, endingAt: Self.day(0)), at: Self.day(0),
                                 templates: HamstringsTemplate()).process(workoutID: primaryID)
        let qualifyingWeight = Double(primaryVisit.params.target) / 10
        try await Self.processor(primaryDB, Self.hevy("complete", sets: 1, endingAt: Self.day(1), weightKg: qualifyingWeight),
                                 at: Self.day(1), templates: HamstringsTemplate()).process(workoutID: "complete")
        #expect(try await Self.events(primaryDB).first?.optional("completed_ref") == "complete")
        #expect(try await Self.bag(primaryDB).isEmpty == false)

        // A heavy, clearly-qualifying set on the very same exercise never
        // completes a challenge drawn on a skill that is merely secondary:
        // the exercise's tagged primary is Hamstrings, never Back or Glutes.
        let secondaryDB = try IronroadDatabase.inMemory()
        try await Self.processor(secondaryDB, Self.hevy(secondaryID, sets: 30, endingAt: Self.day(0)), at: Self.day(0),
                                 templates: HamstringsTemplate()).process(workoutID: secondaryID)
        let heavyWeight = Double(secondaryVisit.params.target) / 10 * 4
        try await Self.processor(secondaryDB, Self.hevy("heavy", sets: 1, endingAt: Self.day(1), weightKg: heavyWeight),
                                 at: Self.day(1), templates: HamstringsTemplate()).process(workoutID: "heavy")
        #expect(try await Self.events(secondaryDB).first?.optional("completed_at") as Double? == nil)
    }

    @Test("The Gatepost is judged from held Core seconds or Core efforts")
    func ironbellyCompletesFromHolds() async throws {
        let database = try IronroadDatabase.inMemory()
        try await Self.commit(database, Self.workout("w0", Self.holds(count: 3, seconds: 45), endingAt: Self.day(0)))
        let visit = try Self.frozen(try #require(try await Self.events(database).first))
        #expect(visit.visitorID == .ironbelly)
        #expect([.effortsOnSkill, .coreHold].contains(visit.templateID))
        // Thirty holds of a minute satisfy either Core challenge at any level.
        try await Self.commit(database, Self.workout("w1", Self.holds(count: 30, seconds: 60), endingAt: Self.day(1)))
        #expect(try await Self.events(database).first?.optional("completed_ref") == "w1")
        #expect(try await Self.bag(database) == [visit.lampGrade.itemID.rawValue: 1, "ironbelly_sash": 1])
    }

    @Test("Only a sitting inside the visit completes it, including one delivered late")
    func judgingWindow() async throws {
        let database = try IronroadDatabase.inMemory()
        try await Self.commit(database, Self.workout("w0", Self.lifts(.chest, count: 30), endingAt: Self.day(0)))
        // Began before the visitor arrived, though it ended after.
        try await Self.commit(database, Self.workout("early", Self.lifts(.chest, count: 30),
                                                     endingAt: Self.day(0).addingTimeInterval(1_800)),
                              deliveredAt: Self.day(0).addingTimeInterval(3_600))
        // Ended after the visitor left; its own draw may summon a new one.
        try await Self.commit(database, Self.workout("after", Self.lifts(.chest, count: 30), endingAt: Self.day(14)))
        #expect(try await Self.events(database).first?.optional("completed_at") as Double? == nil)
        // Finished inside the visit, delivered after departure: it still counts.
        try await Self.commit(database, Self.workout("late", Self.lifts(.chest, count: 30), endingAt: Self.day(13)),
                              deliveredAt: Self.day(16))
        let rows = try await Self.events(database)
        #expect(rows.first?.optional("completed_ref") == "late")
        #expect(rows.dropFirst().allSatisfy { $0.optional("completed_at") as Double? == nil })
    }

    @Test("A farewell already said never hides a lifting visitor's reward that lands late")
    func aLateWorkoutClearsTheFarewell() async throws {
        let database = try IronroadDatabase.inMemory()
        try await Self.commit(database, Self.workout("w0", Self.lifts(.chest, count: 30), endingAt: Self.day(0)))
        let store = SQLiteRandomEventStore(database: database, liftingVisitorsEnabled: true)
        let visitor = try #require(try await store.events(at: Self.day(15), for: .owner).departed.first)
        #expect(try await store.markSeen(eventID: visitor.id, rewarded: false, at: Self.day(15), for: .owner).seenAt == Self.day(15))

        try await Self.commit(database, Self.workout("late", Self.lifts(.chest, count: 30), endingAt: Self.day(13)),
                              deliveredAt: Self.day(16))

        let completed = try #require(try await store.events(at: Self.day(16), for: .owner).completed.first { $0.id == visitor.id })
        #expect(completed.rewardWorkoutID == "late")
        #expect(completed.seenAt == nil)
    }

    @Test("A cosmetic owned by the time of completion is never paid twice, and the read reports it")
    func cosmeticOnce() async throws {
        let database = try IronroadDatabase.inMemory()
        try await Self.commit(database, Self.workout("w0", Self.lifts(.chest, count: 30), endingAt: Self.day(0)))
        let visit = try Self.frozen(try #require(try await Self.events(database).first))
        #expect(visit.reward.map(\.itemID).contains("quarryman_ring"))
        try await database.writer.write { db in
            try bagAdjust(db, item: "quarryman_ring", by: 1, at: Self.day(1), for: .owner)
        }
        try await Self.commit(database, Self.workout("w1", Self.lifts(.chest, count: 30), endingAt: Self.day(1)))
        #expect(try await Self.bag(database) == [visit.lampGrade.itemID.rawValue: 1, "quarryman_ring": 1])
        let read = try await SQLiteRandomEventStore(database: database, liftingVisitorsEnabled: true)
            .events(at: Self.day(1), for: .owner)
        let completed = try #require(read.completed.first)
        #expect(completed.cosmeticAlreadyOwned)
        #expect(completed.reward.map(\.itemID) == [visit.lampGrade.itemID.rawValue])
    }

    // MARK: - A visitor is never a condition of the workout

    @Test("A visit this build cannot read is skipped and logged, and the workout still scores")
    func unreadableVisitSkipsOnlyTheVisitors() async throws {
        let database = try IronroadDatabase.inMemory()
        try await Self.commit(database, Self.workout("w0", Self.lifts(.chest, count: 30), endingAt: Self.day(0)))
        let live = try Self.frozen(try #require(try await Self.events(database).first))
        // A later build's visitor, then a rollback: this build cannot decode it.
        try await database.writer.write { db in
            let json = try #require(try String.fetchOne(db, sql: "SELECT payload_json FROM random_event"))
            try db.execute(sql: """
                INSERT INTO random_event(user_id, source_ref, arrived_at, payload_json) VALUES ('owner', 'future', ?, ?)
                """, arguments: [Self.day(0.5).timeIntervalSince1970,
                                 json.replacingOccurrences(of: "\"quarryman\"", with: "\"lantern_keeper\"")])
        }
        let recorder = LogRecorder()
        let store = SQLiteWorkoutScoreStore(
            database: database, now: { Self.day(1) }, user: .owner,
            eventIDGenerator: { "evt_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased() },
            liftingVisitorsEnabled: true, randomEventRules: Self.certain,
            visitorLogger: Logger(label: "test.visitors") { _ in CapturingLogHandler(recorder: recorder) },
            pilotDropRoll: { 0.999 }
        )
        // Enough to complete the live Quarryman, whose visit is judged first.
        try await Self.commit(store, Self.workout("w1", Self.lifts(.chest, count: live.params.target), endingAt: Self.day(1)))

        let scored = try await database.writer.read { db in
            (try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM xp_award WHERE workout_id = 'w1'"),
             try Double.fetchOne(db, sql: "SELECT SUM(xp) FROM xp_event WHERE workout_id = 'w1'"),
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout_set WHERE workout_id = 'w1'"))
        }
        #expect(scored.0 == 1)
        #expect((scored.1 ?? 0) > 0)
        #expect(scored.2 == live.params.target)
        // The judge's completion and grant were undone with the rest of the visitor work.
        #expect(try await Self.events(database).map { $0.optional("completed_at") as Double? } == [nil, nil])
        #expect(try await Self.bag(database).isEmpty)
        #expect(try await Self.count(database, "random_event_reward") == 0)
        let entries = recorder.entries.filter { $0.level == .error }
        #expect(entries.count == 1)
        #expect(entries.first?.level == .error)
        #expect(entries.first?.text.contains("workoutID: w1") == true)
        #expect(entries.first?.text.contains("lantern_keeper") == false)
    }

    // MARK: - GET /events

    @Test("GET /events shows a live lifting visitor only while the flag is on")
    func eventsVisibility() async throws {
        let database = try IronroadDatabase.inMemory()
        try await Self.commit(database, Self.workout("w0", Self.lifts(.chest, count: 30), endingAt: Self.day(0)))
        let shown = try await SQLiteRandomEventStore(database: database, liftingVisitorsEnabled: true)
            .events(at: Self.day(1), for: .owner)
        #expect(shown.active?.visitorID == .quarryman)
        #expect(shown.active?.cosmeticAlreadyOwned == false)
        // The Roadwarden's Health gate is a separate switch and stays shut.
        #expect(shown.enabled == false)
        #expect(shown.liftingEnabled)
        let hidden = try await SQLiteRandomEventStore(database: database, enabled: true)
            .events(at: Self.day(1), for: .owner)
        #expect(hidden.active == nil)
        #expect(try await SQLiteRandomEventStore(database: database, liftingVisitorsEnabled: true)
            .events(at: Self.day(14), for: .owner).active == nil)
    }

    // MARK: - Arrival push

    @Test("An arrival queues one notice and a push per enabled device that the outbox delivers")
    func arrivalPush() async throws {
        let database = try IronroadDatabase.inMemory()
        try await Self.register(database)
        try await Self.commit(database, Self.workout("w0", Self.lifts(.chest, count: 30), endingAt: Self.day(0)), pushes: true)
        let notice = try #require(try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchOne(db, sql: "SELECT * FROM random_event_arrival_notice")
        })
        #expect(try await Self.count(database, "random_event_push_delivery") == 1)
        let outbox = SQLiteProgressionNotificationOutbox(database: database)
        let allClaims = try await outbox.claimDue(at: Self.day(0), limit: 10, leaseTTL: 30)
        let claims = allClaims.filter { $0.presentation.category == .visitorArrival }
        let claim = try #require(claims.first)
        #expect(claims.count == 1)
        #expect(claim.eventID == notice["event_id"] as String)
        #expect(claim.presentation.category == .visitorArrival)
        #expect(claim.presentation.categoryIdentifier == .visitorArrival)
        #expect(claim.presentation.title == "The Drystone Waller")
        #expect(claim.presentation.body == RandomEventVisitors.visitor(for: .quarryman).arrivalLine)
        #expect(claim.expiresAt.timeIntervalSince(claim.terminalAt) == 86_400)
        #expect(try await outbox.complete(claim, result: .accepted, at: Self.day(0), retryAt: nil) == .applied)
        #expect(try await outbox.claimDue(at: Self.day(0).addingTimeInterval(60), limit: 10, leaseTTL: 30)
            .filter { $0.presentation.category == .visitorArrival }.isEmpty)
    }

    @Test("No push without push delivery or the Bonus events preference, and a later opt-out cancels it")
    func arrivalPushGates() async throws {
        let silent = try IronroadDatabase.inMemory()
        try await Self.register(silent)
        try await Self.commit(silent, Self.workout("w0", Self.lifts(.chest, count: 30), endingAt: Self.day(0)), pushes: false)
        #expect(try await Self.count(silent, "random_event_arrival_notice") == 1)
        #expect(try await Self.count(silent, "random_event_push_delivery") == 0)

        let optedOut = try IronroadDatabase.inMemory()
        try await Self.register(optedOut)
        try await Self.setBonusEvents(false, optedOut)
        try await Self.commit(optedOut, Self.workout("w0", Self.lifts(.chest, count: 30), endingAt: Self.day(0)), pushes: true)
        #expect(try await Self.count(optedOut, "random_event_push_delivery") == 0)

        let later = try IronroadDatabase.inMemory()
        try await Self.register(later)
        try await Self.commit(later, Self.workout("w0", Self.lifts(.chest, count: 30), endingAt: Self.day(0)), pushes: true)
        try await Self.setBonusEvents(false, later)
        let outbox = SQLiteProgressionNotificationOutbox(database: later)
        #expect(try await outbox.claimDue(at: Self.day(0), limit: 10, leaseTTL: 30)
            .filter { $0.presentation.category == .visitorArrival }.isEmpty)
        let state = try await later.writer.read { db in
            try String.fetchOne(db, sql: "SELECT failure_reason FROM random_event_push_delivery")
        }
        #expect(state == "preference_disabled")
    }

    // MARK: - The production path and replay

    private static func hevy(_ id: String, sets: Int, endingAt endedAt: Date, weightKg: Double = 80) -> HevyWorkout {
        let formatter = ISO8601DateFormatter()
        return HevyWorkout(
            id: id, title: "Lifting", startTime: formatter.string(from: endedAt.addingTimeInterval(-1_800)),
            endTime: formatter.string(from: endedAt), exercises: [
                HevyExercise(title: "Press", exerciseTemplateID: "exercise", sets: (0..<sets).map { _ in
                    HevySet(type: .normal, weightKg: weightKg, reps: 8, durationSeconds: nil)
                })
            ]
        )
    }

    private static func processor(_ database: IronroadDatabase, _ workout: HevyWorkout, at now: Date,
                                  enabled: Bool = true, eventID: String? = nil,
                                  templates: ExerciseTemplateProviding = ChestTemplate()) -> ScoringWorkoutProcessor {
        ScoringWorkoutProcessor(
            fetchWorkout: { _ in workout },
            templates: templates,
            scoreStore: SQLiteWorkoutScoreStore(
                database: database, bodyMassResolver: { _, _, _ in 80 }, workoutXPFinalizationPolicy: .immediateNeutral,
                now: { now }, user: .owner,
                eventIDGenerator: { eventID ?? "evt_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased() },
                liftingVisitorsEnabled: enabled, randomEventRules: certain,
                pilotDropRoll: { 0.999 }
            ),
            configuration: BodyweightConfiguration(bodyMassKilograms: 80), dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }
        )
    }

    private static func visitorWorld(_ database: IronroadDatabase) async throws -> [String: [String]] {
        try await database.writer.read { db in
            try Dictionary(uniqueKeysWithValues: ["random_event", "random_event_reward", "random_event_arrival_notice",
                                                  "random_event_push_delivery", "bag_item"].map {
                ($0, try Row.fetchAll(db, sql: "SELECT * FROM \($0) ORDER BY rowid").map(\.description))
            })
        }
    }

    @Test("On the production path, the flag off leaves every table as a store without visitor settings does")
    func productionFlagOffChangesNothing() async throws {
        let untouched = try IronroadDatabase.inMemory()
        let gated = try IronroadDatabase.inMemory()
        for (index, when) in [Self.day(0), Self.day(6)].enumerated() {
            let id = "w\(index)"
            let eventID = "evt_" + String(repeating: String(index), count: 32)
            try await ScoringWorkoutProcessor(
                fetchWorkout: { _ in Self.hevy(id, sets: 30, endingAt: when) }, templates: ChestTemplate(),
                scoreStore: SQLiteWorkoutScoreStore(database: untouched, bodyMassResolver: { _, _, _ in 80 },
                    workoutXPFinalizationPolicy: .immediateNeutral, now: { when }, user: .owner, eventIDGenerator: { eventID },
                    pilotDropRoll: { 0.999 }),
                configuration: BodyweightConfiguration(bodyMassKilograms: 80), dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }
            ).process(workoutID: id)
            try await Self.processor(gated, Self.hevy(id, sets: 30, endingAt: when), at: when, enabled: false, eventID: eventID)
                .process(workoutID: id)
        }
        let expected = try await Self.everyRow(untouched)
        let actual = try await Self.everyRow(gated)
        #expect(actual.keys.sorted() == expected.keys.sorted())
        for (table, rows) in expected { #expect(actual[table] == rows, "\(table)") }
        #expect(try await Self.count(gated, "random_event") == 0)
    }

    @Test("Hevy edits never re-roll, re-judge or re-pay a visit")
    func editsLeaveVisitsAlone() async throws {
        let database = try IronroadDatabase.inMemory()
        try await Self.processor(database, Self.hevy("w0", sets: 30, endingAt: Self.day(0)), at: Self.day(0))
            .process(workoutID: "w0")
        #expect(try await Self.count(database, "random_event") == 1)
        let visit = try Self.frozen(try #require(try await Self.events(database).first))
        // Light enough that a single set never satisfies whichever template
        // was drawn (a strength goal reads weight and reps; an efforts count
        // reads neither, so this is harmless there too).
        let insufficientWeightKg = max(5, Double(visit.params.target) / 10 / 2)
        try await Self.processor(database, Self.hevy("w1", sets: 1, endingAt: Self.day(1), weightKg: insufficientWeightKg), at: Self.day(1))
            .process(workoutID: "w1")
        // An edit that would now satisfy the visitor (thirty sets at the
        // default, qualifying weight) is not a new sitting.
        _ = try await Self.processor(database, Self.hevy("w1", sets: 30, endingAt: Self.day(1)), at: Self.day(1))
            .reingest(workoutID: "w1", causeKey: "w1-more", at: Self.day(1).addingTimeInterval(60))
        #expect(try await Self.events(database).first?.optional("completed_at") as Double? == nil)
        #expect(try await Self.bag(database).isEmpty)

        try await Self.processor(database, Self.hevy("w2", sets: 30, endingAt: Self.day(2)), at: Self.day(2))
            .process(workoutID: "w2")
        let paid = try await Self.visitorWorld(database)
        #expect(try await Self.events(database).first?.optional("completed_ref") == "w2")
        #expect(paid["random_event_reward"]?.isEmpty == false)
        for (id, when) in [("w2", Self.day(2)), ("w0", Self.day(0))] {
            _ = try await Self.processor(database, Self.hevy(id, sets: 1, endingAt: when), at: Self.day(3))
                .reingest(workoutID: id, causeKey: "\(id)-fewer", at: Self.day(3))
        }
        #expect(try await Self.visitorWorld(database) == paid)
    }
}

private struct ChestTemplate: ExerciseTemplateProviding {
    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        ["exercise": HevyExerciseTemplate(id: "exercise", title: "Press", type: "weight_reps",
                                          primaryMuscleGroup: .chest, secondaryMuscleGroups: [], isCustom: false)]
            .filter { ids.contains($0.key) }
    }
}

/// Romanian-deadlift-shaped: hamstrings-primary with lower-back and glutes
/// secondary, so every set's XP is split across three skills. `ChestTemplate`
/// above has no secondary muscle, so it cannot tell a correctly-tagged
/// `primarySkill` apart from the judge's own sole-skill fallback — PR #168
/// second review, 2026-09-24, found no processor-backed test that could.
private struct HamstringsTemplate: ExerciseTemplateProviding {
    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        ["exercise": HevyExerciseTemplate(id: "exercise", title: "Romanian Deadlift", type: "weight_reps",
                                          primaryMuscleGroup: .hamstrings,
                                          secondaryMuscleGroups: [.lowerBack, .glutes], isCustom: false)]
            .filter { ids.contains($0.key) }
    }
}

private final class LogRecorder: @unchecked Sendable {
    struct Entry: Sendable {
        let level: Logger.Level
        let text: String
    }

    private let lock = NSLock()
    private var recorded: [Entry] = []

    var entries: [Entry] { lock.withLock { recorded } }

    func record(_ entry: Entry) { lock.withLock { recorded.append(entry) } }
}

private struct CapturingLogHandler: LogHandler {
    let recorder: LogRecorder
    var metadata: Logger.Metadata = [:]
    var logLevel: Logger.Level = .trace

    subscript(metadataKey key: String) -> Logger.Metadata.Value? {
        get { metadata[key] }
        set { metadata[key] = newValue }
    }

    func log(level: Logger.Level, message: Logger.Message, metadata: Logger.Metadata?,
             source: String, file: String, function: String, line: UInt) {
        let fields = (metadata ?? [:]).sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }
        recorder.record(.init(level: level, text: ([message.description] + fields).joined(separator: " ")))
    }
}

// MARK: - The Blacksmith's Wager

extension SQLiteLiftingVisitorTests {
    /// Record the exact phone submission before the score commit, as in the
    /// ingestion route. The same title on two routines must never bind them.
    @discardableResult
    private static func smithLift(_ database: IronroadDatabase, on dayNumber: Double, routine: String = "push-a",
                                  reps: Int = 8, enabled: Bool = true, deliveredAt: Date? = nil,
                                  rules: RandomEventRules = certain) async throws -> String {
        let end = day(dayNumber)
        let set = LoggedSet(kind: "normal", weightKilograms: 50, repetitions: reps)
        let lift = LoggedWorkoutSubmission(schemaVersion: 1, id: UUID().uuidString.lowercased(), routineID: routine,
            title: "Push A", startedAt: end.addingTimeInterval(-3600), endedAt: end, keepBoth: false,
            exercises: ["Bench", "Incline", "Fly"].map {
                .init(templateID: $0, title: $0, supersetID: nil, sets: [set, set])
            })
        let recorded = try await SQLiteLoggedWorkoutStore(database: database).record(lift,
            body: APIJSONCoding.encode(lift), receivedAt: deliveredAt ?? end, for: .owner)
        #expect(recorded == .recorded)
        let id = LoggedWorkouts.workoutID(for: lift.id)
        let trace = TracedSet(skill: .chest, weight: 50, repetitions: Double(reps), holdSeconds: nil)
        let sample = workout(id, [trace, trace], endingAt: end)
        let detail = WorkoutDetailPayload(id: id, title: lift.title, startedAt: lift.startedAt, endedAt: end,
            attributions: [.init(skill: .chest, xp: 300)],
            exercises: lift.exercises.enumerated().map { index, lift in
                WorkoutExercisePayload(index: index, title: lift.title, templateID: lift.templateID,
                                       sets: sample.exercises[0].sets, isWeightAndReps: true)
            }, detailsAvailable: true, detailMessage: nil, recoveryEnergyDebit: RecoveryEnergyWorkoutDebit(
                workoutID: id, startedAt: lift.startedAt, occurredAt: end, title: lift.title, cost: 20, formulaVersion: 1))
        try await commit(database, detail, deliveredAt: deliveredAt, enabled: enabled, rules: rules)
        return id
    }

    /// "draw0" and "draw7" both roll a smith for the owner's stream.
    private static func smithBoard(_ database: IronroadDatabase, capable: Bool = true) async throws -> SQLiteRandomEventStore {
        let board = SQLiteRandomEventStore(database: database, liftingVisitorsEnabled: true)
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO account (user_id, local_tag, joined_at) VALUES (?, ?, 1)",
                           arguments: [UserID.owner.rawValue, String(repeating: "a", count: 64)])
        }
        for day in [-21.0, -14, -7] {
            try await smithLift(database, on: day, enabled: false)
        }
        if capable {
            try await board.setCapability(.init([:], smithWager: true), at: day(-1), for: .owner)
        }
        try await commit(database, workout("draw0", lifts(.chest, count: 6), endingAt: day(0)))
        return board
    }

    @Test("Smith shares a lifting draw, escrows only once and honours frozen terms on the next matching workout")
    func smithWagerWin() async throws {
        let database = try IronroadDatabase.inMemory()
        let board = try await Self.smithBoard(database)
        let visits = try await board.events(at: Self.day(0), for: .owner)
        let offer = try #require(visits.smithWager)
        #expect(visits.smithEnabled == true && visits.active == nil)
        #expect(offer.state == .offered && offer.routineID == "push-a")
        #expect(offer.expiresAt == Self.day(7))
        #expect(try await Self.bag(database)[offer.silver.productID] == 1)
        let decision = SmithWagerDecision(id: offer.id, accept: true)
        let other = try UserID("other")
        await #expect(throws: RandomEventStoreError.notFound) {
            try await board.decideSmithWager(decision, at: Self.day(1), for: other)
        }
        let accepted = try await board.decideSmithWager(decision, at: Self.day(1), for: .owner)
        #expect(accepted.state == .accepted && accepted.expiresAt == Self.day(8))
        #expect(try await board.decideSmithWager(decision, at: Self.day(2), for: .owner) == accepted)
        #expect(try await Self.bag(database)[offer.silver.productID] == 0)
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE smith_gear SET bonus_percent = 101 WHERE product_id = ?", arguments: [offer.gold.productID])
        }
        try await Self.smithLift(database, on: 6, routine: "another-id", reps: 10)
        #expect(try await Self.events(database).isEmpty)
        #expect(try await board.events(at: Self.day(6), for: .owner).smithWager == accepted)
        let winning = try await Self.smithLift(database, on: 7, reps: 9, deliveredAt: Self.day(9))
        let won = try #require(try await board.events(at: Self.day(9), for: .owner).smithWager)
        #expect(won.state == .won && won.matched == 3 && won.workoutID == winning)
        let owned = try await database.writer.read { db in try smithGear(productID: offer.gold.productID, in: db, for: .owner) }
        #expect(owned == offer.gold)
        #expect(try await Self.bag(database)[offer.gold.productID] == 1)
        let log = try await SQLiteItemLogStore(database: database).itemLog(for: .owner).groups.flatMap(\.entries)
        #expect(log.first { $0.id == offer.gold.productID }?.timesFound == 1)
        #expect(log.first { $0.id == offer.silver.productID }?.timesFound == 1)
    }

    @Test("The first attempt spends the stake, and a better second workout cannot reverse a loss")
    func smithWagerLoss() async throws {
        let database = try IronroadDatabase.inMemory()
        let board = try await Self.smithBoard(database)
        let offer = try #require(try await board.events(at: Self.day(0), for: .owner).smithWager)
        let decision = SmithWagerDecision(id: offer.id, accept: true)
        _ = try await board.decideSmithWager(decision, at: Self.day(1), for: .owner)
        let first = try await Self.smithLift(database, on: 2)
        try await Self.smithLift(database, on: 4, reps: 10)
        let result = try #require(try await board.events(at: Self.day(4), for: .owner).smithWager)
        #expect(result.state == .lost && result.matched == 0 && result.workoutID == first)
        let bag = try await Self.bag(database)
        #expect(bag[offer.gold.productID] == nil && bag[offer.silver.productID] == 0)
    }

    @Test("Declining keeps silver, the cooldown holds, and the week's deadline excludes a late finish")
    func smithWagerExpiry() async throws {
        let database = try IronroadDatabase.inMemory()
        let board = try await Self.smithBoard(database)
        let offer = try #require(try await board.events(at: Self.day(0), for: .owner).smithWager)
        _ = try await board.decideSmithWager(.init(id: offer.id, accept: false), at: Self.day(1), for: .owner)
        try await Self.commit(database, Self.workout("draw12", Self.lifts(.chest, count: 6), endingAt: Self.day(2)))
        #expect(try await board.events(at: Self.day(2), for: .owner).smithWager?.state == .declined)
        #expect(try await Self.events(database).isEmpty)
        try await Self.commit(database, Self.workout("draw7", Self.lifts(.chest, count: 6), endingAt: Self.day(6)))
        let next = try #require(try await board.events(at: Self.day(6), for: .owner).smithWager)
        #expect(next.id != offer.id && next.state == .offered)
        #expect(try await Self.bag(database)[offer.silver.productID] == 1)
        _ = try await board.decideSmithWager(.init(id: next.id, accept: true), at: Self.day(7), for: .owner)
        #expect(try await board.events(at: Self.day(14), for: .owner).smithWager?.state == .expired)
        try await Self.smithLift(database, on: 14, reps: 10, rules: .init(arrivalChancePercent: 0))
        #expect(try await Self.bag(database)[offer.silver.productID] == 0)
        #expect(try await Self.bag(database)[offer.gold.productID] == nil)
    }

    @Test("The smith waits for a farewell receipt without blocking a late workout result")
    func smithWagerFarewell() async throws {
        let database = try IronroadDatabase.inMemory()
        let board = try await Self.smithBoard(database)
        let offer = try #require(try await board.events(at: Self.day(0), for: .owner).smithWager)
        let request = SmithFarewellRequest(id: offer.id)
        _ = try await board.decideSmithWager(.init(id: offer.id, accept: true), at: Self.day(1), for: .owner)
        await #expect(throws: RandomEventStoreError.conflict) {
            try await board.markSmithFarewell(request, at: Self.day(7), for: .owner)
        }
        try await Self.commit(database, Self.workout("draw7", Self.lifts(.chest, count: 6), endingAt: Self.day(9)))
        let expired = try #require(try await board.events(at: Self.day(9), for: .owner).smithWager)
        #expect(expired.id == offer.id && expired.state == .expired)
        let other = try UserID("other")
        await #expect(throws: RandomEventStoreError.notFound) {
            try await board.markSmithFarewell(request, at: Self.day(9), for: other)
        }
        #expect(try await board.markSmithFarewell(request, at: Self.day(9), for: .owner) == request)
        let secondPhone = SQLiteRandomEventStore(database: database, liftingVisitorsEnabled: true)
        #expect(try await secondPhone.events(at: Self.day(10), for: .owner).smithWager == nil)
        try await Self.smithLift(database, on: 7, reps: 9, deliveredAt: Self.day(10))
        #expect(try await board.markSmithFarewell(request, at: Self.day(10), for: .owner) == request)
        #expect(try await secondPhone.events(at: Self.day(10), for: .owner).smithWager?.state == .won)
    }

    @Test("A phone without wager support keeps its original visitor draw")
    func smithWagerCapability() async throws {
        let database = try IronroadDatabase.inMemory()
        let board = try await Self.smithBoard(database, capable: false)
        let visits = try await board.events(at: Self.day(0), for: .owner)
        #expect(visits.smithEnabled == false && visits.smithWager == nil && visits.active != nil)
        #expect(try await Self.bag(database)[SmithArmour.silver.productID] == nil)
    }
}
