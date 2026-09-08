import IronroadCore
import IronroadServer
import Foundation
import GRDB
import HevyKit
import Testing

@testable import IronroadPersistence

@Suite("SQLiteStoreSet")
struct SQLiteStoreSetTests {
    private static let instant = Date(timeIntervalSince1970: 1_800_000_000)

    private static let benchTemplate = HevyExerciseTemplate(
        id: "bench-template",
        title: "Barbell Bench Press",
        type: "weight_reps",
        primaryMuscleGroup: .chest,
        secondaryMuscleGroups: [.triceps, .shoulders],
        isCustom: false
    )

    private static let benchWorkout = HevyWorkout(
        id: "realistic-bench-workout",
        startTime: "2026-09-01T10:00:00Z",
        endTime: "2026-09-01T10:45:00Z",
        exercises: [
            HevyExercise(
                title: "Barbell Bench Press",
                exerciseTemplateID: "bench-template",
                sets: [
                    HevySet(type: .warmup, weightKg: 60, reps: 10),
                    HevySet(type: .normal, weightKg: 100, reps: 5),
                    HevySet(type: .normal, weightKg: 95, reps: 7),
                    HevySet(type: .failure, weightKg: 90, reps: 9)
                ]
            )
        ]
    )

    @Test("Every slot is the SQLite implementation")
    func everySlotIsTheSQLiteImplementation() throws {
        let database = try IronroadDatabase.inMemory()
        let set = SQLiteStoreSet(
            database: database,
            user: .owner,
            energyXPDeadlinePolicy: .default,
            refreshExerciseTemplates: { [] }
        )
        let stores = set.stores

        #expect(stores.ingestLedger is SQLiteIngestLedger)
        #expect(stores.skillXP is SQLiteSkillXPStore)
        #expect(stores.workoutScores is SQLiteWorkoutScoreStore)
        #expect(stores.exerciseTemplates is SQLiteExerciseTemplateCache)
        #expect(stores.workoutHistory is SQLiteWorkoutHistoryStore)
        #expect(stores.skillLedger is SQLiteSkillLedgerStore)
        #expect(stores.equipment is SQLiteEquipmentStore)
        #expect(stores.workoutEnergyDebits is SQLiteRecoveryEnergyWorkoutDebitStore)
        #expect(stores.workoutEnergyXP is SQLiteRecoveryEnergyXPStore)
        #expect(stores.workoutEnergyXPTimeouts is SQLiteRecoveryEnergyXPStore)
        #expect(stores.fights is SQLiteFightStore)
        #expect(stores.bag is SQLiteFightStore)
        #expect(stores.collectionLog is SQLiteCollectionLogStore)
        #expect(set.stores.strengthStandards is SQLiteStrengthStandardsStore)
    }

    @Test("The store graph stamps the selected workout XP policy and server deadline", arguments: WorkoutXPFinalizationPolicy.allCases)
    func workoutPolicyReachesTheScoreTransaction(policy: WorkoutXPFinalizationPolicy) async throws {
        let database = try IronroadDatabase.inMemory()
        let set = SQLiteStoreSet(
            database: database, user: .owner, energyXPDeadlinePolicy: .default,
            workoutXPFinalizationPolicy: policy, now: { Self.instant },
            refreshExerciseTemplates: { [Self.benchTemplate] }
        )
        try await ScoringWorkoutProcessor(
            fetchWorkout: { _ in Self.benchWorkout }, templates: set.exerciseTemplates,
            scoreStore: set.workoutScores, configuration: BodyweightConfiguration(bodyMassKilograms: 80)
        ).process(workoutID: "realistic-bench-workout")
        try await database.writer.read { db in
            let row = try #require(try Row.fetchOne(db, sql: "SELECT finalization_policy, deadline_at FROM recovery_energy_xp_outcome"))
            #expect(row["finalization_policy"] as String == policy.rawValue)
            let deadline = policy == .immediateNeutral ? Self.instant
                : Self.instant.addingTimeInterval(WorkoutEnergyXPDeadlinePolicy.default.gracePeriodSeconds)
            #expect(row["deadline_at"] as Double == deadline.timeIntervalSince1970)
        }
    }

    @Test("With no bodyMass argument, strength standards report no body mass known rather than a fabricated zero")
    func unconfiguredBodyMassIsUnknownRatherThanZero() async throws {
        let database = try IronroadDatabase.inMemory()
        let set = SQLiteStoreSet(
            database: database,
            user: .owner,
            energyXPDeadlinePolicy: .default,
            refreshExerciseTemplates: { [] }
        )

        let payload = try await set.strengthStandards.strengthStandards(for: .owner)

        #expect(payload.standards.allSatisfy { $0.bodyMassSource == nil })
    }

    @Test("One clock stamps the ledger, the score deadline and the template cache")
    func oneClockStampsEveryTimestamp() async throws {
        let database = try IronroadDatabase.inMemory()
        let instant = Self.instant
        let set = SQLiteStoreSet(
            database: database,
            user: .owner,
            energyXPDeadlinePolicy: WorkoutEnergyXPDeadlinePolicy(gracePeriodSeconds: 3_600),
            now: { instant },
            refreshExerciseTemplates: { [Self.benchTemplate] }
        )

        _ = try await set.ingestLedger.claim(workoutID: "w1")
        let status = try await set.ingestLedger.status(workoutID: "w1")
        #expect(status == .inFlight(since: instant))

        let processor = ScoringWorkoutProcessor(
            fetchWorkout: { _ in Self.benchWorkout },
            templates: set.exerciseTemplates,
            scoreStore: set.workoutScores,
            configuration: BodyweightConfiguration(bodyMassKilograms: 80)
        )
        try await processor.process(workoutID: "realistic-bench-workout")

        let challenge = try #require(
            try await set.workoutEnergyXP
                .pendingChallenges(limit: 50, for: .owner).challenges.first
        )
        #expect(challenge.deadlineAt == instant.addingTimeInterval(3_600))

        let fetchedAt = try await database.writer.read { db in
            try Double.fetchOne(
                db,
                sql: "SELECT fetched_at FROM exercise_template WHERE id = 'bench-template'"
            )
        }
        #expect(fetchedAt == instant.timeIntervalSince1970)
    }

    @Test("The user reaches the ledger and the score store")
    func theUserReachesTheLedgerAndTheScoreStore() async throws {
        let database = try IronroadDatabase.inMemory()
        let user = try UserID("qa-second")
        let set = SQLiteStoreSet(
            database: database,
            user: user,
            energyXPDeadlinePolicy: WorkoutEnergyXPDeadlinePolicy(gracePeriodSeconds: 3_600),
            now: { Self.instant },
            refreshExerciseTemplates: { [Self.benchTemplate] }
        )

        _ = try await set.ingestLedger.claim(workoutID: "w1")

        let processor = ScoringWorkoutProcessor(
            fetchWorkout: { _ in Self.benchWorkout },
            templates: set.exerciseTemplates,
            scoreStore: set.workoutScores,
            configuration: BodyweightConfiguration(bodyMassKilograms: 80)
        )
        try await processor.process(workoutID: "realistic-bench-workout")

        let ingestUsers = try await database.writer.read { db in
            try String.fetchAll(db, sql: "SELECT user_id FROM ingest")
        }
        let xpAwardUsers = try await database.writer.read { db in
            try String.fetchAll(db, sql: "SELECT user_id FROM xp_award")
        }
        #expect(ingestUsers == ["qa-second"])
        #expect(xpAwardUsers == ["qa-second"])
    }
}
