import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("Dated mass follows the full causal scoring suffix")
struct BodyMassCausalReplayTests {
    private let epoch = Date(timeIntervalSince1970: 1_800_000_000)
    private let user = try! UserID("mass-causal")
    private func at(_ day: Double) -> Date { epoch.addingTimeInterval(day * 86_400) }
    private func reading(_ id: Int, kg: Double, day: Double) -> BodyMassReadingRequest {
        .init(readingID: String(format: "mass-00000000-0000-0000-0000-%012d", id),
              kilograms: kg, measuredAt: at(day), source: .manual)
    }

    @Test("The composed weigh-in correction obeys the delivery and level-notification gates", arguments: [true, false], [true, false])
    func composedCorrectionDelivery(deliveryEnabled: Bool, levelNotifications: Bool) async throws {
        let db = try IronroadDatabase.inMemory()
        let now = at(43)
        let stores = SQLiteStoreSet(database: db, user: user, energyXPDeadlinePolicy: .default,
            workoutXPFinalizationPolicy: .immediateNeutral, now: { now },
            deliveryCreationEnabled: deliveryEnabled,
            projectionBodyMassResolver: { _, _, _ in 100 }, refreshExerciseTemplates: { [] })
        try await seedWorkouts(in: db, provider: stores.bodyMassProvider)
        try await db.writer.write { db in
            try db.execute(sql: "UPDATE notification_preference SET level_ups = ? WHERE user_id = ?",
                arguments: [levelNotifications, user.rawValue])
        }
        let registration = try await stores.devicePushRegistrations.register(
            installationID: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", platform: .ios, environment: .sandbox,
            token: PushToken(hexadecimal: "01020304"), expectedRevision: nil, appVersion: "1", at: now, for: user)
        guard case .updated = registration else { Issue.record("Expected an active registration"); return }
        let request = reading(1, kg: 50, day: 10)
        _ = try await stores.bodyMass.record(request, receivedAt: now, for: user)
        let corrections = try await stores.workoutOutcomes.unseen(limit: 20, for: user).items.compactMap { item -> CorrectionOutcomePayload? in
            guard case .correction(let correction) = item else { return nil }
            return correction
        }
        let correction = try #require(corrections.first)
        #expect(corrections.count == 1 && correction.cause == .weighIn)
        let due = try await stores.notificationOutbox.claimDue(at: now, limit: 20, leaseTTL: 30)
        #expect(due.map(\.eventID) == (deliveryEnabled && levelNotifications ? [correction.id] : []))
        _ = try await stores.bodyMass.record(request, receivedAt: now, for: user)
        try await db.writer.read { (db: Database) throws -> Void in
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM correction_event WHERE user_id = ?", arguments: [user.rawValue]) == 1)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM correction_push_delivery WHERE user_id = ?", arguments: [user.rawValue]) == (deliveryEnabled && levelNotifications ? 1 : 0))
        }
    }

    @Test("Composed nightly decay and replay use the same dated mass after the average window")
    func nightlyUsesSameDatedMass() async throws {
        let db = try IronroadDatabase.inMemory()
        let now = at(75) // beyond lifting's 21-day grace after the day-42 workout
        let stores = SQLiteStoreSet(database: db, user: user, energyXPDeadlinePolicy: .default,
            workoutXPFinalizationPolicy: .immediateNeutral, now: { now },
            projectionBodyMassResolver: { _, _, _ in 100 }, refreshExerciseTemplates: { [] })
        try await seedWorkouts(in: db, provider: stores.bodyMassProvider)
        _ = try await stores.bodyMass.record(reading(1, kg: 50, day: 10), receivedAt: at(43), for: user)
        _ = try await stores.skillDecay.evaluate(at: now, for: user)
        let afterNightly = try await stores.skillXP.totals(for: user)
        let nightRows = try await db.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM skill_decay_event WHERE user_id = ? ORDER BY skill, evaluated_day", arguments: [user.rawValue])
        }
        #expect(!nightRows.isEmpty)
        #expect(try await stores.bodyMass.state(at: now, for: user).averageKilograms == 50)
        _ = try await stores.projection.replay(fromDate: nil, reason: .devReplay, now: now, for: user)
        #expect(try await stores.skillXP.totals(for: user) == afterNightly)
        let replayRows = try await db.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM skill_decay_event WHERE user_id = ? ORDER BY skill, evaluated_day", arguments: [user.rawValue])
        }
        #expect(replayRows == nightRows)
    }

    @Test("A day-10 reading changes day-30 fallback and later P after a newer mass restores the load")
    func fullCausalSuffixAndPreservedReceipts() async throws {
        let db = try IronroadDatabase.inMemory()
        let provider = SQLiteBodyMassProvider(database: db, configured: { _, _, _ in 100 })
        let store = SQLiteBodyMassStore(database: db, provider: provider)
        try await seedWorkouts(in: db, provider: provider)
        _ = try await store.record(reading(2, kg: 100, day: 35), receivedAt: at(43), for: user)
        let before = try await snapshot(db)
        let originalReceipts = try await db.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM game_event WHERE user_id = ? ORDER BY event_id", arguments: [user.rawValue])
        }
        let result = try await store.record(reading(1, kg: 50, day: 10), receivedAt: at(43), for: user)
        guard case .recorded(let receipt) = result else { Issue.record("Reading should be new"); return }
        #expect(receipt.replayed)
        #expect(receipt.state.averageKilograms == 100)
        let after = try await snapshot(db)
        #expect(before != after)
        try await db.writer.read { db in
            let run = try #require(try Row.fetchOne(db, sql: "SELECT * FROM projection_run WHERE id = ?", arguments: [receipt.projectionRunID]))
            #expect(run["workouts_replayed"] as Int == 3)
            #expect(run["reason"] as String == "weigh_in")
            let sourceRows = try Row.fetchAll(db, sql: "SELECT input_json FROM workout_scoring_input WHERE user_id = ?", arguments: [user.rawValue])
            for row in sourceRows {
                let input = try JSONDecoder().decode(WorkoutScoringInput.self, from: Data((row["input_json"] as String).utf8))
                #expect(input.bodyMassAtIngestKilograms == 100) // historical audit is immutable
            }
        }
        let receiptsAfter = try await db.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM game_event WHERE user_id = ? ORDER BY event_id", arguments: [user.rawValue])
        }
        let originalIDs = Set(originalReceipts.map { $0["event_id"] as String })
        #expect(receiptsAfter.filter { originalIDs.contains($0["event_id"] as String) } == originalReceipts)
        let oldXP = Dictionary(uniqueKeysWithValues: before[0].map { (($0["workout_id"] as String), ($0["xp"] as Double)) })
        let newXP = Dictionary(uniqueKeysWithValues: after[0].map { (($0["workout_id"] as String), ($0["xp"] as Double)) })
        #expect(oldXP["mass-workout-0"] == newXP["mass-workout-0"])
        #expect(oldXP["mass-workout-12"] != newXP["mass-workout-12"])
        #expect(oldXP["mass-workout-30"] != newXP["mass-workout-30"])
        #expect(oldXP["mass-workout-42"] != newXP["mass-workout-42"])
        let providerAt30 = try await provider.bodyMass(on: at(30), for: user)
        #expect(providerAt30?.kilograms == 50)
        #expect(providerAt30?.measuredAt == at(10))
        #expect(try await provider.bodyMass(on: at(42), for: user)?.kilograms == 100)
        let auditCount = try await db.writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM projection_run") }
        _ = try await store.record(reading(1, kg: 50, day: 10), receivedAt: at(43), for: user)
        #expect(try await snapshot(db) == after)
        #expect(try await db.writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM projection_run") } == auditCount)
    }

    @Test("Readings arriving before or after workouts converge on exactly the same XP and bests")
    func arrivalOrderConverges() async throws {
        let early = try IronroadDatabase.inMemory()
        let late = try IronroadDatabase.inMemory()
        for (db, readingsFirst) in [(early, true), (late, false)] {
            let provider = SQLiteBodyMassProvider(database: db, configured: { _, _, _ in 100 })
            let store = SQLiteBodyMassStore(database: db, provider: provider)
            if readingsFirst {
                _ = try await store.record(reading(2, kg: 100, day: 35), receivedAt: at(43), for: user)
                _ = try await store.record(reading(1, kg: 50, day: 10), receivedAt: at(43), for: user)
            }
            try await seedWorkouts(in: db, provider: provider)
            if !readingsFirst {
                _ = try await store.record(reading(1, kg: 50, day: 10), receivedAt: at(43), for: user)
                _ = try await store.record(reading(2, kg: 100, day: 35), receivedAt: at(43), for: user)
            }
        }
        #expect(try await snapshot(early) == snapshot(late))
    }

    @Test("A reading after all workouts records a no-change audit despite unrelated unknown legacy adaptation")
    func afterHistoryReadingDoesNotAdaptUnchangedLegacyRows() async throws {
        let db = try IronroadDatabase.inMemory()
        let provider = SQLiteBodyMassProvider(database: db, configured: { _, _, _ in 100 })
        try await seedWorkouts(in: db, provider: provider)
        // Reproduce an upgraded pre-provenance history: the old source set
        // remains, but its effective historical bodyweight load is unknown.
        try await db.writer.write { db in
            try db.execute(sql: "DELETE FROM workout_scoring_input WHERE user_id = ? AND workout_id = 'mass-workout-12'",
                           arguments: [user.rawValue])
        }
        let before = try await snapshot(db)
        let store = SQLiteBodyMassStore(database: db, provider: provider)
        let result = try await store.record(reading(3, kg: 80, day: 43), receivedAt: at(43), for: user)
        guard case .recorded(let receipt) = result else { Issue.record("Expected a new reading"); return }
        #expect(!receipt.replayed)
        #expect(receipt.state.averageKilograms == 80)
        #expect(try await snapshot(db) == before)
        let count = try await db.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT workouts_replayed FROM projection_run WHERE id = ?", arguments: [receipt.projectionRunID])
        }
        #expect(count == 0)
    }

    @Test("Failure after a changed replay rolls back XP, bests, audit and reading together")
    func changedReplayRollsBack() async throws {
        struct Injected: Error {}
        let db = try IronroadDatabase.inMemory()
        let provider = SQLiteBodyMassProvider(database: db, configured: { _, _, _ in 100 })
        try await seedWorkouts(in: db, provider: provider)
        let before = try await snapshot(db)
        let auditsBefore = try await db.writer.read { db in try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM projection_run ORDER BY id") }
        let store = SQLiteBodyMassStore(database: db, provider: provider) { stage, _ in
            if stage == .replayed { throw Injected() }
        }
        await #expect(throws: Injected.self) {
            try await store.record(reading(1, kg: 50, day: 10), receivedAt: at(43), for: user)
        }
        #expect(try await snapshot(db) == before)
        try await db.writer.read { (db: Database) throws -> Void in
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM body_mass_reading") == 0)
        }
        let auditsAfter = try await db.writer.read { db in try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM projection_run ORDER BY id") }
        #expect(auditsAfter == auditsBefore)
    }

    /// Everyone but the owner. Their first reading also stands for what came
    /// before it, so an earlier one that turns up later changes all of that too.
    @Test("Without a configured mass, workouts from before the first reading follow whichever reading is first")
    func firstReadingReachesBack() async throws {
        let db = try IronroadDatabase.inMemory()
        let now = at(43)
        let stores = SQLiteStoreSet(database: db, user: user, energyXPDeadlinePolicy: .default,
            workoutXPFinalizationPolicy: .immediateNeutral, now: { now }, refreshExerciseTemplates: { [] })
        let mass = stores.bodyMassProvider
        #expect(try await mass.bodyMass(on: at(0), for: user) == nil)
        _ = try await stores.bodyMass.record(reading(1, kg: 100, day: 20), receivedAt: at(20), for: user)
        #expect(try await mass.bodyMass(on: at(0), for: user)?.kilograms == 100)
        try await seedWorkouts(in: db, provider: mass)
        let scored = try await snapshot(db)

        // Taken after the first workout, and now the first reading of all.
        _ = try await stores.bodyMass.record(reading(2, kg: 50, day: 10), receivedAt: now, for: user)
        #expect(try await mass.bodyMass(on: at(0), for: user)?.kilograms == 50)
        let corrected = try await snapshot(db)
        func first(_ rows: [[SQLiteTestRowSnapshot]]) -> [String] { rows[0].map { "\($0)" }.filter { $0.contains("mass-workout-0") } }
        #expect(!first(scored).isEmpty && first(scored) != first(corrected), "the workout before both readings was left as it was")
        _ = try await stores.projection.replay(fromDate: nil, reason: .devReplay, now: now, for: user)
        #expect(try await snapshot(db) == corrected)
    }

    private func seedWorkouts(in db: IronroadDatabase, provider: SQLiteBodyMassProvider) async throws {
        try await db.writer.write { db in
            try db.execute(sql: """
                INSERT INTO notification_preference
                (user_id, singleton_id, schema_version, workout_summaries, level_ups, loot_ready,
                 zero_xp_diagnostics, decay_warnings, bonus_events, revision, updated_at)
                VALUES (?, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0)
                """, arguments: [user.rawValue])
        }
        let templates = [
            HevyExerciseTemplate(id: "mass-bench", title: "Barbell Bench Press", type: "weight_reps",
                primaryMuscleGroup: .chest, secondaryMuscleGroups: [], isCustom: false),
            HevyExerciseTemplate(id: "mass-bodyweight", title: "Push Up", type: "reps_only",
                primaryMuscleGroup: .chest, secondaryMuscleGroups: [], isCustom: false)
        ]
        let cache = SQLiteExerciseTemplateCache(database: db, refresh: { templates })
        for day in [0.0, 12, 30, 42] {
            let date = at(day)
            let isBodyweight = day == 12 || day == 30
            var exercises: [HevyExercise] = [
                .init(title: isBodyweight ? "Push Up" : "Barbell Bench Press",
                      exerciseTemplateID: isBodyweight ? "mass-bodyweight" : "mass-bench",
                      sets: Array(repeating: .init(type: .normal, weightKg: isBodyweight ? nil : 60, reps: 10), count: 5))
            ]
            // Pure unassisted bodyweight preserves e1RM/mass and can keep
            // identical XP when load and rolling best scale together. The
            // fixed-load sets exercise a real S change; bodyweight sets
            // independently exercise the dated effective-load/best change.
            if day == 12 {
                exercises.append(.init(title: "Barbell Bench Press", exerciseTemplateID: "mass-bench",
                    sets: Array(repeating: .init(type: .normal, weightKg: 60, reps: 10), count: 5)))
            }
            let workout = HevyWorkout(id: "mass-workout-\(Int(day))",
                startTime: ISO8601DateFormatter().string(from: date.addingTimeInterval(-1_800)),
                endTime: ISO8601DateFormatter().string(from: date), exercises: exercises)
            let scores = SQLiteWorkoutScoreStore(database: db, bodyMassResolver: provider.resolver,
                workoutXPFinalizationPolicy: .immediateNeutral, now: { date }, user: user,
                pilotDropRoll: { 0.999 })
            let user = user
            let processor = ScoringWorkoutProcessor(fetchWorkout: { _ in workout }, templates: cache,
                scoreStore: scores, configuration: .init(bodyMassKilograms: 100),
                bodyMassKilogramsAt: { date in
                    try await provider.bodyMass(on: date, for: user)!.kilograms
                })
            try await processor.process(workoutID: workout.id!)
        }
    }

    private func snapshot(_ db: IronroadDatabase) async throws -> [[SQLiteTestRowSnapshot]] {
        let user = user
        return try await db.writer.read { db in
            [try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT workout_id, skill, xp, kind, occurred_at FROM xp_event WHERE user_id = ? ORDER BY workout_id, skill", arguments: [user.rawValue]),
             try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM rolling_best WHERE user_id = ? ORDER BY exercise_id", arguments: [user.rawValue]),
             try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT workout_id, exercise_index, set_index, skill, xp FROM workout_set_xp WHERE user_id = ? ORDER BY workout_id, exercise_index, set_index, skill", arguments: [user.rawValue]),
             try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT workout_id, base_xp_before_p, unmodified_base_xp FROM workout_base_award WHERE user_id = ? ORDER BY workout_id", arguments: [user.rawValue])]
        }
    }
}
