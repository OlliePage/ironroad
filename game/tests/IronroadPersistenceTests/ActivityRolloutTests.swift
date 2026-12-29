import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

@Suite("Activity rollout: what switching on changes and what it does not")
struct ActivityRolloutTests {

    @Test func currentCarriesTheV6ActivityRules() {
        // v7 (pre-session best) replaced v6 as current and keeps its rules.
        #expect(ScoringVersion.current == .v7)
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

    private func processor(_ workout: HevyWorkout, version: ScoringVersion, database: IronroadDatabase) -> ScoringWorkoutProcessor {
        ScoringWorkoutProcessor(
            fetchWorkout: { _ in workout },
            templates: Templates(values: ["bench": Self.bench, "0222DB42": Self.rowing]),
            scoreStore: SQLiteWorkoutScoreStore(database: database, bodyMassResolver: { _, _, _ in 80 }, user: .owner,
                                                pilotDropRoll: { 0.999 }),
            configuration: BodyweightConfiguration(bodyMassKilograms: 80),
            scoringVersion: version, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }
        )
    }

    private func process(_ workout: HevyWorkout, version: ScoringVersion, database: IronroadDatabase) async throws {
        try await processor(workout, version: version, database: database).process(workoutID: workout.id!)
    }

    /// Ingest one workout under `.v5` explicitly (its historical stamp),
    /// then, without flipping anything else, ingest a second under
    /// `.current` (now `.v7`, which carries v6's activity rules) and replay from scratch. The first workout
    /// must keep its stamp, have no activity, and its `xp_event` rows must
    /// be byte-identical to before the replay; the second must found its
    /// row's activity (`historicalVersionsRemainStable`).
    ///
    /// Review fix (finding 9, PR #228, 28 Sep 2026): the original version
    /// of this test gave the v5 workout only a lifting exercise, disjoint
    /// in every skill from the v6 workout, and never reingested it — it
    /// could not have caught a v5 cardio row being re-founded as an
    /// activity, or P drift from a later reingest landing under `.current`
    /// instead of the workout's own stamp. The legacy workout now carries
    /// its own Rowing row, and is reingested a second time — through the
    /// real `reingest(workoutID:causeKey:at:)` path a Hevy edit webhook
    /// uses, with a processor built at `.current` (v6), exactly the live
    /// server's own processor after the switch-on — proving the reingest
    /// path itself preserves the workout's original stamp rather than
    /// adopting the processor's own running version.
    @Test func alreadyScoredWorkoutsKeepTheirStamp() async throws {
        let database = try IronroadDatabase.inMemory()
        let firstWorkout = HevyWorkout(id: "legacy", startTime: "2026-08-01T09:00:00Z", endTime: "2026-08-01T10:00:00Z", exercises: [
            HevyExercise(title: "Bench", exerciseTemplateID: "bench", sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]),
            HevyExercise(title: "Rowing Machine", exerciseTemplateID: "0222DB42",
                        sets: [HevySet(type: .normal, distanceMeters: 1000, durationSeconds: 300)]),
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

        // A Hevy edit (say, a corrected rep count on the Bench set) arrives
        // after the switch-on: reingested through a processor running
        // `.current` (v6), the same processor the live server uses for
        // every webhook once deployed — the workout must still replay
        // under its own stamped v5, never re-founding its Rowing row.
        _ = try await processor(firstWorkout, version: .current, database: database)
            .reingest(workoutID: "legacy", causeKey: "hevy-edit-after-switch-on", at: Date(timeIntervalSince1970: 1_800_100_000))

        let state = try await database.writer.read { db in
            (try Int.fetchOne(db, sql: "SELECT scoring_version FROM workout_log WHERE workout_id = 'legacy'")!,
             try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM activity WHERE activity_id LIKE 'activity-hevy-legacy-%')")!,
             try Row.fetchAll(db, sql: "SELECT workout_id, skill, xp FROM xp_event WHERE workout_id = 'legacy' ORDER BY skill").map(\.description),
             try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM activity WHERE activity_id = 'activity-hevy-current-day-0')")!)
        }
        #expect(state.0 == 5, "the legacy workout keeps its v5 stamp even after a post-switch-on reingest")
        #expect(state.1 == false, "the legacy workout's own cardio row founds no activity, before or after reingest")
        #expect(state.2 == before, "the legacy workout's xp_event rows are byte-identical after replay and a same-shape reingest")
        #expect(state.3 == true, "the second workout's row founds its activity under current (v6)")
    }
}
