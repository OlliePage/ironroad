import FitnessXPCore
import FitnessXPServer
import Foundation
import Testing

@testable import FitnessXPPersistence

private let historyDate = Date(timeIntervalSince1970: 1_788_270_000)

private func historyWorkout(
    id: String,
    endedAt: Date = historyDate,
    chestXP: Double = 100,
    includesUnknown: Bool = false
) -> WorkoutDetailPayload {
    var sets = [WorkoutSetPayload(
        index: 0,
        type: "normal",
        weightKilograms: 100,
        repetitions: 5,
        distanceMetres: nil,
        durationSeconds: nil,
        rpe: 8,
        attributions: [
            .init(skill: .chest, xp: chestXP),
            .init(skill: .triceps, xp: chestXP * 0.33)
        ],
        isScored: true,
        message: nil
    )]
    if includesUnknown {
        sets.append(WorkoutSetPayload(
            index: 1,
            type: "cluster",
            weightKilograms: 90,
            repetitions: 8,
            distanceMetres: nil,
            durationSeconds: nil,
            rpe: nil,
            attributions: [],
            isScored: false,
            message: "Unrecognised set type ‘cluster’. This set hasn’t been scored."
        ))
    }
    return WorkoutDetailPayload(
        id: id,
        title: "Push Day",
        startedAt: endedAt.addingTimeInterval(-3_600),
        endedAt: endedAt,
        attributions: [
            .init(skill: .chest, xp: chestXP),
            .init(skill: .triceps, xp: chestXP * 0.33)
        ],
        exercises: [WorkoutExercisePayload(
            index: 0,
            title: "Bench Press",
            templateID: "bench",
            sets: sets
        )],
        detailsAvailable: true,
        detailMessage: nil
    )
}

@Suite("SQLite workout history")
struct SQLiteWorkoutHistoryStoreTests {
    @Test("Detailed history is committed atomically and round-trips")
    func detailedRoundTrip() async throws {
        let database = try FitnessXPDatabase.inMemory()
        let scoreStore = SQLiteWorkoutScoreStore(database: database)
        let workout = historyWorkout(id: "w1", includesUnknown: true)
        try await scoreStore.commit(
            workoutID: "w1",
            xpBySkill: [.chest: 100, .triceps: 33],
            kind: .earned,
            occurredAt: historyDate,
            rollingBests: [
                "bench": .init(
                    peak: 120,
                    referenceValue: 120,
                    lastObservation: historyDate
                )
            ],
            workout: workout
        )

        let history = SQLiteWorkoutHistoryStore(database: database)
        let summaries = try await history.recentWorkouts(limit: 50)
        #expect(summaries.count == 1)
        #expect(summaries[0].id == "w1")
        #expect(summaries[0].detailsAvailable)
        #expect(summaries[0].exerciseCount == 1)
        #expect(abs(summaries[0].totalXP - 133) < 1e-10)

        let loaded = try #require(try await history.workout(id: "w1"))
        #expect(loaded == workout)
        #expect(loaded.exercises[0].sets[1].isScored == false)
        #expect(loaded.exercises[0].sets[1].message?.contains("cluster") == true)
        let setTotal = loaded.exercises.flatMap(\.sets).reduce(0) { $0 + $1.totalXP }
        #expect(abs(setTotal - loaded.totalXP) < 1e-10)
    }

    @Test("Legacy awards return an explicit summary-only detail")
    func legacyAward() async throws {
        let database = try FitnessXPDatabase.inMemory()
        try await SQLiteSkillXPStore(database: database).append(
            workoutID: "legacy",
            xpBySkill: [.back: 250],
            kind: .earned,
            occurredAt: historyDate
        )

        let history = SQLiteWorkoutHistoryStore(database: database)
        let summary = try #require(try await history.recentWorkouts(limit: 10).first)
        #expect(summary.id == "legacy")
        #expect(summary.detailsAvailable == false)
        #expect(summary.totalXP == 250)

        let detail = try #require(try await history.workout(id: "legacy"))
        #expect(detail.detailsAvailable == false)
        #expect(detail.exercises.isEmpty)
        #expect(detail.detailMessage?.contains("weren’t recorded") == true)
        #expect(detail.totalXP == 250)
    }

    @Test("Recent workouts are deterministic and reverse chronological")
    func deterministicOrdering() async throws {
        let database = try FitnessXPDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database)
        for (id, offset) in [("later-b", 60.0), ("earlier", 0.0), ("later-a", 60.0)] {
            let date = historyDate.addingTimeInterval(offset)
            try await store.commit(
                workoutID: id,
                xpBySkill: [.chest: 100, .triceps: 33],
                kind: .earned,
                occurredAt: date,
                rollingBests: [:],
                workout: historyWorkout(id: id, endedAt: date)
            )
        }

        let rows = try await SQLiteWorkoutHistoryStore(database: database)
            .recentWorkouts(limit: 50)
        #expect(rows.map(\.id) == ["later-a", "later-b", "earlier"])
    }

    @Test("A mismatched trace is rejected before any immutable row is written")
    func mismatchIsAtomic() async throws {
        let database = try FitnessXPDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database)

        await #expect(throws: SQLiteWorkoutHistoryError.attributionMismatch(skill: .chest)) {
            try await store.commit(
                workoutID: "w1",
                xpBySkill: [.chest: 101, .triceps: 33],
                kind: .earned,
                occurredAt: historyDate,
                rollingBests: [
                    "bench": .init(
                        peak: 120,
                        referenceValue: 120,
                        lastObservation: historyDate
                    )
                ],
                workout: historyWorkout(id: "w1")
            )
        }

        #expect(try await SQLiteWorkoutHistoryStore(database: database)
            .recentWorkouts(limit: 50).isEmpty)
        #expect(try await store.bests(forExerciseIDs: ["bench"]).isEmpty)
        #expect(try await SQLiteSkillXPStore(database: database)
            .totals().first { $0.skill == .chest }?.earned == 0)
    }

    @Test("The history timestamp must equal the immutable award timestamp")
    func timestampMismatchRejected() async {
        let database = try! FitnessXPDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database)
        await #expect(throws: SQLiteWorkoutHistoryError.invalidDate) {
            try await store.commit(
                workoutID: "w1",
                xpBySkill: [.chest: 100, .triceps: 33],
                kind: .earned,
                occurredAt: historyDate,
                rollingBests: [:],
                workout: historyWorkout(
                    id: "w1",
                    endedAt: historyDate.addingTimeInterval(1)
                )
            )
        }
    }
}
