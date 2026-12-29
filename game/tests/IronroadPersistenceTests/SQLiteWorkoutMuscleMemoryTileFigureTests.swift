import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

/// Proves how the Adventure Log's per-skill tile figures relate to muscle
/// memory, so the tile can add the bonus without counting it twice.
@Suite("Workout history: muscle memory versus tile figures")
struct SQLiteWorkoutMuscleMemoryTileFigureTests {
    @Test("Tile attributions exclude the muscle-memory bonus, which arrives only in bonusAttributions")
    func attributionsExcludeBonus() async throws {
        let database = try IronroadDatabase.inMemory()
        let start = Date(timeIntervalSince1970: 1_788_000_000)
        try await database.writer.write { db in
            try claimAward(workoutID: "seed", kind: .earned, occurredAt: start, in: db, for: .owner)
            try writeAward(xpBySkill: [.chest: 5_000], workoutID: "seed", kind: .earned,
                occurredAt: start, muscleMemoryRules: .default, to: db, for: .owner)
            try db.execute(sql: "INSERT INTO skill_decay_event (user_id, skill, evaluated_day, xp_removed, occurred_at) VALUES ('owner', 'chest', '0', 4000, ?)",
                arguments: [start.addingTimeInterval(60).timeIntervalSince1970])
        }
        let endedAt = start.addingTimeInterval(86_400)
        let scoreStore = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        let workout = WorkoutDetailPayload(
            id: "w1", title: "Push Day", startedAt: endedAt.addingTimeInterval(-3_600), endedAt: endedAt,
            attributions: [.init(skill: .chest, xp: 100)],
            exercises: [WorkoutExercisePayload(index: 0, title: "Bench Press", templateID: "bench", sets: [
                WorkoutSetPayload(index: 0, type: "normal", weightKilograms: 100, repetitions: 5, distanceMetres: nil,
                    durationSeconds: nil, rpe: 8, attributions: [.init(skill: .chest, xp: 100)], isScored: true, message: nil)
            ])],
            detailsAvailable: true, detailMessage: nil)
        try await scoreStore.commit(workoutID: "w1", xpBySkill: [.chest: 100], kind: .earned, occurredAt: endedAt,
            rollingBests: [:], workout: workout,
            recoveryEnergyDebit: RecoveryEnergyWorkoutDebit(workoutID: "w1", startedAt: workout.startedAt,
                occurredAt: endedAt, title: "Push Day", cost: 20, formulaVersion: 1))

        let history = SQLiteWorkoutHistoryStore(database: database)
        let detail = try #require(try await history.workout(id: "w1", for: .owner))
        let bonus = try #require(detail.bonusAttributions?.first { $0.skill == Skill.chest.rawValue })
        #expect(bonus.xp > 0)
        #expect(detail.attributions.first { $0.skill == Skill.chest.rawValue }?.xp == 100)

        let summary = try #require(try await history.recentWorkouts(limit: 10, for: .owner).first { $0.id == "w1" })
        #expect(summary.attributions.first { $0.skill == Skill.chest.rawValue }?.xp == 100)
        #expect(summary.bonusAttributions?.first { $0.skill == Skill.chest.rawValue }?.xp == bonus.xp)
    }
}
