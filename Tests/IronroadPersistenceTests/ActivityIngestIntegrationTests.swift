import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

private struct Templates: ExerciseTemplateProviding {
    let values: [String: HevyExerciseTemplate]
    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] { values.filter { ids.contains($0.key) } }
}

private let bench = HevyExerciseTemplate(id: "bench", title: "Barbell Bench Press", type: "weight_reps",
                                         primaryMuscleGroup: .chest, secondaryMuscleGroups: [.triceps], isCustom: false)
private let rowing = HevyExerciseTemplate(id: "0222DB42", title: "Rowing Machine", type: "distance_duration",
                                          primaryMuscleGroup: .cardio, secondaryMuscleGroups: [], isCustom: false)

/// The 19 September shape: a 90-minute lifting session whose fifth
/// exercise is a 1,000 m row in 5:00.
private func incidentWorkout(rowSet: HevySet = HevySet(type: .normal, distanceMeters: 1000, durationSeconds: 300)) -> HevyWorkout {
    HevyWorkout(id: "incident", startTime: "2026-09-19T09:30:00Z", endTime: "2026-09-19T11:00:00Z", exercises: [
        HevyExercise(title: "Bench", exerciseTemplateID: "bench", sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]),
        HevyExercise(title: "Bench", exerciseTemplateID: "bench", sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]),
        HevyExercise(title: "Bench", exerciseTemplateID: "bench", sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]),
        HevyExercise(title: "Bench", exerciseTemplateID: "bench", sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]),
        HevyExercise(title: "Rowing Machine", exerciseTemplateID: "0222DB42", sets: [rowSet]),
    ])
}

private func process(_ workout: HevyWorkout, version: ScoringVersion, database: IronroadDatabase) async throws {
    try await ScoringWorkoutProcessor(
        fetchWorkout: { _ in workout },
        templates: Templates(values: ["bench": bench, "0222DB42": rowing]),
        scoreStore: SQLiteWorkoutScoreStore(database: database, bodyMassResolver: { _, _, _ in 80 }, user: .owner,
                                            pilotDropRoll: { 0.999 }),
        configuration: BodyweightConfiguration(bodyMassKilograms: 80),
        scoringVersion: version, dropRoll: { 0.999 }
    ).process(workoutID: workout.id!)
}

@Suite("Activity ingest through the real processor and store")
struct ActivityIngestIntegrationTests {

    @Test func theNineteenSeptemberRowScoresUnderV6() async throws {
        let database = try IronroadDatabase.inMemory()
        try await process(incidentWorkout(), version: .v6, database: database)
        let base = try await database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT skill, base_xp FROM activity_award_skill WHERE activity_id = 'activity-hevy-incident-4'")
                .reduce(into: [String: Double]()) { $0[$1["skill"]] = $1["base_xp"] }
        }
        #expect(base == ["conditioning": 700, "back": 231, "hamstrings": 231, "core": 231])
        let message = try await database.writer.read { db in
            try String.fetchOne(db, sql: "SELECT message FROM workout_set WHERE workout_id = 'incident' AND exercise_index = 4")
        }
        #expect(message == IngestCopy.scoredAsSeparateActivity.message)
    }

    @Test func rowStaysUnscoredUnderTheCurrentVersion() async throws {
        #expect(ScoringVersion.current == .v5)
        let database = try IronroadDatabase.inMemory()
        try await process(incidentWorkout(), version: .current, database: database)
        let state = try await database.writer.read { db in
            (try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity")!,
             try String.fetchOne(db, sql: "SELECT message FROM workout_set WHERE workout_id = 'incident' AND exercise_index = 4"))
        }
        #expect(state.0 == 0)
        #expect(state.1 == IngestCopy.timedOrMeasuredNotScored.message)
    }

    @Test func liftingIsIdenticalWithOrWithoutTheRow() async throws {
        func chest(_ version: ScoringVersion) async throws -> Double {
            let database = try IronroadDatabase.inMemory()
            try await process(incidentWorkout(), version: version, database: database)
            return try await database.writer.read { db in
                try Double.fetchOne(db, sql: "SELECT SUM(xp) FROM xp_event WHERE workout_id = 'incident' AND skill = 'chest'") ?? 0
            }
        }
        #expect(try await chest(.v5) == chest(.v6))
    }

    @Test func invalidCardioDoesNotPoisonLifting() async throws {
        let database = try IronroadDatabase.inMemory()
        try await process(incidentWorkout(rowSet: HevySet(type: .normal, distanceMeters: -5, durationSeconds: 300)),
                          version: .v6, database: database)
        let state = try await database.writer.read { db in
            (try String.fetchOne(db, sql: "SELECT method FROM activity"),
             try Double.fetchOne(db, sql: "SELECT SUM(xp) FROM xp_event WHERE workout_id = 'incident'") ?? 0)
        }
        #expect(state.0 == "invalid")
        #expect(state.1 > 0)
    }

    @Test func historicalVersionsRemainStable() async throws {
        let database = try IronroadDatabase.inMemory()
        try await process(incidentWorkout(), version: .v5, database: database)
        let before = try await database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT workout_id, skill, xp FROM xp_event ORDER BY workout_id, skill").map(\.description)
        }
        try await database.writer.write { db in
            try performReplay(anchor: nil, reason: .devReplay, now: Date(timeIntervalSince1970: 1_800_000_000), in: db, for: .owner,
                              bodyMassResolver: { _, _, _ in 80 })
        }
        let after = try await database.writer.read { db in
            (try Row.fetchAll(db, sql: "SELECT workout_id, skill, xp FROM xp_event ORDER BY workout_id, skill").map(\.description),
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity")!)
        }
        #expect(after.0 == before && after.1 == 0)
    }
}
