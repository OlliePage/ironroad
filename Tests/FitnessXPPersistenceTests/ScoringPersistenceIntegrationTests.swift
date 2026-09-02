import FitnessXPCore
import FitnessXPServer
import Foundation
import HevyKit
import Testing

@testable import FitnessXPPersistence

@Suite("Production scoring persistence")
struct ScoringPersistenceIntegrationTests {
    @Test("A realistic bench workout raises total level and a retry cannot change it")
    func benchWorkoutScoresExactlyOnce() async throws {
        let database = try FitnessXPDatabase.inMemory()
        let scoreStore = SQLiteWorkoutScoreStore(database: database)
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
        let beforeRetry = try await xpStore.totals()
        let levels = Dictionary(uniqueKeysWithValues: beforeRetry.map {
            ($0.skill, $0.level)
        })
        #expect(HeadlineNumbers.totalLevel(levelsBySkill: levels) > 15)
        #expect(beforeRetry.first { $0.skill == .chest }?.earned ?? 0 > 0)

        let history = try #require(
            try await SQLiteWorkoutHistoryStore(database: database)
                .workout(id: "realistic-bench-workout")
        )
        #expect(history.detailsAvailable)
        #expect(history.exercises.map(\.title) == ["Barbell Bench Press"])
        #expect(history.exercises[0].sets.count == 4)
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
        #expect(try await xpStore.totals() == beforeRetry)
    }
}

private struct IntegrationTemplates: ExerciseTemplateProviding {
    let values: [String: HevyExerciseTemplate]

    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        let requested = Set(ids)
        return values.filter { requested.contains($0.key) }
    }
}
