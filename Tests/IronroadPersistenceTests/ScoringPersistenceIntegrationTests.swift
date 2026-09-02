import IronroadCore
import IronroadServer
import Foundation
import GRDB
import HevyKit
import Testing

@testable import IronroadPersistence

@Suite("Production scoring persistence")
struct ScoringPersistenceIntegrationTests {
    @Test("A realistic bench workout stays pending, finalises, and a retry cannot change it")
    func benchWorkoutScoresExactlyOnce() async throws {
        let database = try IronroadDatabase.inMemory()
        let scoreStore = SQLiteWorkoutScoreStore(database: database, user: .owner)
        let xpStore = SQLiteSkillXPStore(database: database)
        let template = HevyExerciseTemplate(
            id: "bench-template",
            title: "Barbell Bench Press",
            type: "weight_reps",
            primaryMuscleGroup: .chest,
            secondaryMuscleGroups: [.triceps, .shoulders],
            isCustom: false
        )
        let workout = HevyWorkout(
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
        let processor = ScoringWorkoutProcessor(
            fetchWorkout: { id in
                #expect(id == "realistic-bench-workout")
                return workout
            },
            templates: IntegrationTemplates(values: ["bench-template": template]),
            scoreStore: scoreStore,
            configuration: BodyweightConfiguration(bodyMassKilograms: 80)
        )

        try await processor.process(workoutID: "realistic-bench-workout")
        let pendingTotals = try await xpStore.totals(for: .owner)
        #expect(pendingTotals.allSatisfy { $0.total == 0 })
        let pendingLevels = Dictionary(uniqueKeysWithValues: pendingTotals.map {
            ($0.skill, $0.level)
        })
        #expect(HeadlineNumbers.totalLevel(levelsBySkill: pendingLevels) == 15)

        let pendingHistory = try #require(
            try await SQLiteWorkoutHistoryStore(database: database)
                .workout(id: "realistic-bench-workout", for: .owner)
        )
        #expect(pendingHistory.detailsAvailable)
        #expect(pendingHistory.recoveryEnergyXP?.status == .pending)
        #expect(pendingHistory.exercises.map(\.title) == ["Barbell Bench Press"])
        #expect(pendingHistory.exercises[0].sets.count == 4)
        #expect(pendingHistory.exercises.flatMap(\.sets)
            .flatMap(\.attributions).reduce(0) { $0 + $1.xp } > 0)

        let debitStore = SQLiteRecoveryEnergyWorkoutDebitStore(database: database)
        let debitPage = try await debitStore.debits(after: 0, limit: 50, for: .owner)
        let debit = try #require(debitPage.debits.only)
        #expect(debit.workoutID == "realistic-bench-workout")
        #expect(debit.occurredAt == workout.endDate)
        #expect(debit.title == "Workout")
        #expect(debit.cost == 17)
        #expect(debit.formulaVersion == 1)
        #expect(pendingHistory.recoveryEnergyDebit == debit.debit)

        let energyXPStore = SQLiteRecoveryEnergyXPStore(database: database)
        let challenge = try #require(
            try await energyXPStore.pendingChallenges(limit: 50, for: .owner)
                .challenges.only
        )
        let result = try await energyXPStore.apply(
            RecoveryEnergyXPAttestationPayload(
                formulaVersion: challenge.formulaVersion,
                evidenceVersion: challenge.evidenceVersion,
                workoutID: challenge.workoutID,
                challenge: challenge.challenge,
                preWorkoutBalance: 100,
                energyRulesVersion: challenge.energyRulesVersion,
                storeInstanceID: "integration-store",
                ledgerRevision: 1,
                workoutCursor: challenge.requiredDebitCursor,
                computedAt: Date(),
                evidenceStatus: .complete
            ),
            for: .owner
        )
        guard case .applied(let outcome) = result else {
            Issue.record("Expected applied Fresh-legs outcome, got \(result)")
            return
        }
        #expect(outcome.tier == .freshLegs)

        let beforeRetry = try await xpStore.totals(for: .owner)
        let levels = Dictionary(uniqueKeysWithValues: beforeRetry.map {
            ($0.skill, $0.level)
        })
        #expect(HeadlineNumbers.totalLevel(levelsBySkill: levels) > 15)
        #expect(beforeRetry.first { $0.skill == .chest }?.earned ?? 0 > 0)

        let history = try #require(
            try await SQLiteWorkoutHistoryStore(database: database)
                .workout(id: "realistic-bench-workout", for: .owner)
        )
        #expect(history.recoveryEnergyXP == outcome)
        for skill in [Skill.chest, .shoulders, .triceps] {
            let fromSets = history.exercises
                .flatMap(\.sets)
                .flatMap(\.attributions)
                .filter { $0.skill == skill.rawValue }
                .reduce(0) { $0 + $1.xp }
            let awarded = beforeRetry.first { $0.skill == skill }?.earned ?? 0
            #expect(abs(fromSets - awarded) < 1e-8)
        }

        await #expect(throws: DuplicateXPAppend.self) {
            try await processor.process(workoutID: "realistic-bench-workout")
        }
        #expect(try await xpStore.totals(for: .owner) == beforeRetry)
        #expect(try await debitStore.debits(after: 0, limit: 50, for: .owner) == debitPage)
    }

    @Test("A zero-XP workout still commits one duration-based Energy debit")
    func zeroXPWorkoutStillHasDebit() async throws {
        let database = try IronroadDatabase.inMemory()
        let workout = HevyWorkout(
            id: "restorative-mobility",
            title: "  Mobility  ",
            startTime: "2026-09-01T10:00:00Z",
            endTime: "2026-09-01T11:00:00Z",
            exercises: []
        )
        let processor = ScoringWorkoutProcessor(
            fetchWorkout: { _ in workout },
            templates: IntegrationTemplates(values: [:]),
            scoreStore: SQLiteWorkoutScoreStore(database: database, user: .owner),
            configuration: BodyweightConfiguration(bodyMassKilograms: 80)
        )

        try await processor.process(workoutID: "restorative-mobility")

        let totals = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        #expect(totals.allSatisfy { $0.total == 0 })
        let page = try await SQLiteRecoveryEnergyWorkoutDebitStore(
            database: database
        ).debits(after: 0, limit: 50, for: .owner)
        let debit = try #require(page.debits.only)
        #expect(debit.workoutID == "restorative-mobility")
        #expect(debit.title == "Mobility")
        #expect(debit.cost == 20)
    }

    @Test("A debit insert failure rolls the complete score transaction back")
    func debitFailureRollsBackScoreTransaction() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try db.execute(sql: """
                CREATE TRIGGER reject_recovery_energy_debit
                BEFORE INSERT ON recovery_energy_workout_debit
                BEGIN
                    SELECT RAISE(ABORT, 'injected debit failure');
                END
                """)
        }
        let template = HevyExerciseTemplate(
            id: "bench-template",
            title: "Barbell Bench Press",
            type: "weight_reps",
            primaryMuscleGroup: .chest,
            secondaryMuscleGroups: [.triceps],
            isCustom: false
        )
        let workout = HevyWorkout(
            id: "rollback-workout",
            title: "Rollback Push",
            startTime: "2026-09-01T10:00:00Z",
            endTime: "2026-09-01T11:00:00Z",
            exercises: [HevyExercise(
                title: "Barbell Bench Press",
                exerciseTemplateID: "bench-template",
                sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]
            )]
        )
        let scoreStore = SQLiteWorkoutScoreStore(database: database, user: .owner)
        let processor = ScoringWorkoutProcessor(
            fetchWorkout: { _ in workout },
            templates: IntegrationTemplates(values: ["bench-template": template]),
            scoreStore: scoreStore,
            configuration: BodyweightConfiguration(bodyMassKilograms: 80)
        )

        await #expect(throws: (any Error).self) {
            try await processor.process(workoutID: "rollback-workout")
        }

        let totals = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        #expect(totals.allSatisfy { $0.total == 0 })
        #expect(try await SQLiteWorkoutHistoryStore(database: database)
            .recentWorkouts(limit: 50, for: .owner).isEmpty)
        #expect(try await scoreStore.bests(forExerciseIDs: ["bench-template"]).isEmpty)
        #expect(try await SQLiteRecoveryEnergyWorkoutDebitStore(database: database)
            .debits(after: 0, limit: 50, for: .owner).debits.isEmpty)

        try await database.writer.write { db in
            try db.execute(sql: "DROP TRIGGER reject_recovery_energy_debit")
        }
        try await processor.process(workoutID: "rollback-workout")
        #expect(try await SQLiteRecoveryEnergyWorkoutDebitStore(database: database)
            .debits(after: 0, limit: 50, for: .owner).debits.count == 1)
    }
}

private struct IntegrationTemplates: ExerciseTemplateProviding {
    let values: [String: HevyExerciseTemplate]

    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        let requested = Set(ids)
        return values.filter { requested.contains($0.key) }
    }
}

private extension Collection {
    var only: Element? { count == 1 ? first : nil }
}
