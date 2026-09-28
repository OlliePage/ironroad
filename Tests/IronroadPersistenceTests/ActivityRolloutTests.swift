import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

@Suite("Activity rollout: what switching on changes and what it does not")
struct ActivityRolloutTests {

    @Test func v6IsCurrentAndIngestStampsIt() {
        #expect(ScoringVersion.current == .v6)
        #expect(ScoringVersion.current.activity == .v6)
    }

    @Test func legacyDerivedAwardGradesIdenticallyUnderV5AndV6() throws {
        let totals = Dictionary(uniqueKeysWithValues: Skill.allCases.map {
            ($0, SkillTotals(skill: $0, earned: Double(LevelCurve.xp(forLevel: 40)), granted: 0))
        })
        for skill in [Skill.endurance, .conditioning, .prayer, .flexibility] {
            let v5 = try WorkoutScoring.grade(baseXPBySkill: [skill: 1_250], version: .v5, totalsBefore: totals)
            let v6 = try WorkoutScoring.grade(baseXPBySkill: [skill: 1_250], version: .v6, totalsBefore: totals)
            #expect(v5 == v6, "\(skill)")
        }
    }

    private struct Templates: ExerciseTemplateProviding {
        let values: [String: HevyExerciseTemplate]
        func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] { values.filter { ids.contains($0.key) } }
    }

    private static let bench = HevyExerciseTemplate(id: "bench", title: "Barbell Bench Press", type: "weight_reps",
                                                     primaryMuscleGroup: .chest, secondaryMuscleGroups: [.triceps], isCustom: false)
    private static let rowing = HevyExerciseTemplate(id: "0222DB42", title: "Rowing Machine", type: "distance_duration",
                                                      primaryMuscleGroup: .cardio, secondaryMuscleGroups: [], isCustom: false)

    private func process(_ workout: HevyWorkout, version: ScoringVersion, database: IronroadDatabase) async throws {
        try await ScoringWorkoutProcessor(
            fetchWorkout: { _ in workout },
            templates: Templates(values: ["bench": Self.bench, "0222DB42": Self.rowing]),
            scoreStore: SQLiteWorkoutScoreStore(database: database, bodyMassResolver: { _, _, _ in 80 }, user: .owner,
                                                pilotDropRoll: { 0.999 }),
            configuration: BodyweightConfiguration(bodyMassKilograms: 80),
            scoringVersion: version, dropRoll: { 0.999 }
        ).process(workoutID: workout.id!)
    }

    /// Ingest one workout under `.v5` explicitly (its historical stamp),
    /// then, without flipping anything else, ingest a second under
    /// `.current` (now `.v6`) and replay from scratch. The first workout
    /// must keep its stamp, have no activity, and its `xp_event` rows must
    /// be byte-identical to before the replay; the second must found its
    /// row's activity (`historicalVersionsRemainStable`).
    @Test func alreadyScoredWorkoutsKeepTheirStamp() async throws {
        let database = try IronroadDatabase.inMemory()
        let firstWorkout = HevyWorkout(id: "legacy", startTime: "2026-08-01T09:00:00Z", endTime: "2026-08-01T10:00:00Z", exercises: [
            HevyExercise(title: "Bench", exerciseTemplateID: "bench", sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]),
        ])
        try await process(firstWorkout, version: .v5, database: database)
        let before = try await database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT workout_id, skill, xp FROM xp_event WHERE workout_id = 'legacy' ORDER BY skill").map(\.description)
        }

        let secondWorkout = HevyWorkout(id: "current-day", startTime: "2026-09-28T09:00:00Z", endTime: "2026-09-28T09:30:00Z", exercises: [
            HevyExercise(title: "Rowing Machine", exerciseTemplateID: "0222DB42",
                        sets: [HevySet(type: .normal, distanceMeters: 1000, durationSeconds: 300)]),
        ])
        try await process(secondWorkout, version: .current, database: database)

        try await database.writer.write { db in
            try performReplay(anchor: nil, reason: .devReplay, now: Date(timeIntervalSince1970: 1_800_000_000), in: db, for: .owner,
                              bodyMassResolver: { _, _, _ in 80 })
        }

        let state = try await database.writer.read { db in
            (try Int.fetchOne(db, sql: "SELECT scoring_version FROM workout_log WHERE workout_id = 'legacy'")!,
             try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM activity WHERE activity_id LIKE 'activity-hevy-legacy-%')")!,
             try Row.fetchAll(db, sql: "SELECT workout_id, skill, xp FROM xp_event WHERE workout_id = 'legacy' ORDER BY skill").map(\.description),
             try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM activity WHERE activity_id = 'activity-hevy-current-day-0')")!)
        }
        #expect(state.0 == 5, "the legacy workout keeps its v5 stamp")
        #expect(state.1 == false, "the legacy workout founds no activity")
        #expect(state.2 == before, "the legacy workout's xp_event rows are byte-identical after replay")
        #expect(state.3 == true, "the second workout's row founds its activity under current (v6)")
    }
}
