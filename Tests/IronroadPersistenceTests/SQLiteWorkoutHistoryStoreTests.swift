import IronroadCore
import IronroadServer
import Foundation
import Testing

@testable import IronroadPersistence

private let historyDate = Date(timeIntervalSince1970: 1_788_270_000)

private func historyWorkout(
    id: String,
    endedAt: Date = historyDate,
    chestXP: Double = 100,
    includesUnknown: Bool = false,
    recoveryEnergyDebit: RecoveryEnergyWorkoutDebit? = nil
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
        detailMessage: nil,
        recoveryEnergyDebit: recoveryEnergyDebit
    )
}

@Suite("SQLite workout history")
struct SQLiteWorkoutHistoryStoreTests {
    @Test("Detailed history is committed atomically and round-trips")
    func detailedRoundTrip() async throws {
        let database = try IronroadDatabase.inMemory()
        let scoreStore = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        let debit = RecoveryEnergyWorkoutDebit(
            workoutID: "w1",
            startedAt: historyDate.addingTimeInterval(-3_600),
            occurredAt: historyDate,
            title: "Push Day",
            cost: 20,
            formulaVersion: 1
        )
        let workout = historyWorkout(
            id: "w1",
            includesUnknown: true,
            recoveryEnergyDebit: debit
        )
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
            workout: workout,
            recoveryEnergyDebit: debit
        )

        let history = SQLiteWorkoutHistoryStore(database: database)
        let summaries = try await history.recentWorkouts(limit: 50, for: .owner)
        #expect(summaries.count == 1)
        #expect(summaries[0].id == "w1")
        #expect(summaries[0].detailsAvailable)
        #expect(summaries[0].exerciseCount == 1)
        #expect(abs(summaries[0].totalXP - 133) < 1e-10)
        #expect(summaries[0].recoveryEnergyDebit == debit)
        #expect(summaries[0].recoveryEnergyXP?.status == .neutralUnavailable)

        let loaded = try #require(try await history.workout(id: "w1", for: .owner))
        let terminalOutcome = RecoveryEnergyXPOutcomePayload(
            status: .neutralUnavailable,
            preWorkoutBalance: nil,
            tier: nil,
            multiplier: .init(numerator: 1, denominator: 1),
            formulaVersion: 1,
            baseXP: 133,
            awardedXP: 133,
            finalizationPolicy: .energyEvidence, evidenceSource: "none", energyChecks: []
        )
        let expected = WorkoutDetailPayload(
            id: workout.id,
            title: workout.title,
            startedAt: workout.startedAt,
            endedAt: workout.endedAt,
            attributions: workout.attributions,
            exercises: workout.exercises,
            detailsAvailable: workout.detailsAvailable,
            detailMessage: workout.detailMessage,
            recoveryEnergyDebit: workout.recoveryEnergyDebit,
            recoveryEnergyXP: terminalOutcome, bonusAttributions: [], historyAdjustments: [],
            frozenOriginal: false, sourceRemoved: false, badge: "hevy"
        )
        #expect(loaded == expected)
        #expect(loaded.recoveryEnergyDebit == debit)
        #expect(loaded.exercises[0].sets[1].isScored == false)
        #expect(loaded.exercises[0].sets[1].message?.contains("cluster") == true)
        let setTotal = loaded.exercises.flatMap(\.sets).reduce(0) { $0 + $1.totalXP }
        #expect(abs(setTotal - loaded.totalXP) < 1e-10)
    }

    @Test("Legacy awards return an explicit summary-only detail")
    func legacyAward() async throws {
        let database = try IronroadDatabase.inMemory()
        try await SQLiteSkillXPStore(database: database).append(
            workoutID: "legacy",
            xpBySkill: [.back: 250],
            kind: .earned,
            occurredAt: historyDate,
            for: .owner
        )

        let history = SQLiteWorkoutHistoryStore(database: database)
        let summary = try #require(try await history.recentWorkouts(limit: 10, for: .owner).first)
        #expect(summary.id == "legacy")
        #expect(summary.detailsAvailable == false)
        #expect(summary.totalXP == 250)
        #expect(summary.recoveryEnergyDebit == nil)

        let detail = try #require(try await history.workout(id: "legacy", for: .owner))
        #expect(detail.detailsAvailable == false)
        #expect(detail.exercises.isEmpty)
        #expect(detail.detailMessage?.contains("wasn’t recorded") == true)
        #expect(detail.totalXP == 250)
        #expect(detail.recoveryEnergyDebit == nil)
    }

    @Test("Recent workouts are deterministic and reverse chronological")
    func deterministicOrdering() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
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
            .recentWorkouts(limit: 50, for: .owner)
        #expect(rows.map(\.id) == ["later-a", "later-b", "earlier"])
        #expect(rows.allSatisfy { $0.recoveryEnergyDebit == nil })
    }

    /// Every way an entry is read: one from before set details were kept, one
    /// with its sets, and the original each is later kept as.
    @Test("Every entry says which app it came from, on its row and its own page", arguments: [
        ("ironroad-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", "ironroad"),
        ("8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", "hevy"),
        ("activity-hevy-w-4", "hevy"),
        // What is left in the Log of a run logged inside a lift that was then removed.
        ("activity-hevy-ironroad-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2-4", "ironroad"),
        ("activity-health-ride", "health"),
        ("derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", "health"),
    ])
    func badges(id: String, badge: String) async throws {
        for keepsSets in [false, true] {
            let database = try IronroadDatabase.inMemory()
            if keepsSets {
                try await SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 }).commit(
                    workoutID: id, xpBySkill: [.chest: 100, .triceps: 33], kind: .earned, occurredAt: historyDate,
                    rollingBests: [:], workout: historyWorkout(id: id))
            } else {
                try await SQLiteSkillXPStore(database: database).append(
                    workoutID: id, xpBySkill: [.back: 250], kind: .earned, occurredAt: historyDate, for: .owner)
            }
            let history = SQLiteWorkoutHistoryStore(database: database)
            #expect(try await history.recentWorkouts(limit: 10, for: .owner).map(\.badge) == [badge], "sets: \(keepsSets)")
            let picture = keepsSets ? historyWorkout(id: id).exercises.first?.templateID : nil
            #expect(try await history.recentWorkouts(limit: 10, for: .owner).map(\.pictureTemplateID) == [picture])
            #expect(try await history.workout(id: id, for: .owner)?.badge == badge, "sets: \(keepsSets)")

            _ = try await database.writer.write { db in
                try captureInitialEnergyHistory(source: .init(kind: "award", id: id, capturedAt: historyDate), in: db, for: .owner)
            }
            #expect(try await history.recentWorkouts(limit: 10, for: .owner).map(\.badge) == [badge], "sets: \(keepsSets), kept")
            #expect(try await history.recentWorkouts(limit: 10, for: .owner).map(\.pictureTemplateID) == [picture], "kept")
            let original = try #require(try await history.workout(id: id, frozenOriginal: true, for: .owner))
            #expect(original.badge == badge, "sets: \(keepsSets), kept")
        }
    }

    @Test("A mismatched trace is rejected before any immutable row is written")
    func mismatchIsAtomic() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })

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
            .recentWorkouts(limit: 50, for: .owner).isEmpty)
        #expect(try await store.bests(forExerciseIDs: ["bench"]).isEmpty)
        #expect(try await SQLiteSkillXPStore(database: database)
            .totals(for: .owner).first { $0.skill == .chest }?.earned == 0)
    }

    @Test(
        "A Hevy-shaped workout (no `derived-` prefix) with a title, earned XP and no trace rows still throws attributionMismatch, rather than being mistaken for a derived award's deliberately traceless shape"
    )
    func hevyShapedZeroTraceRowsStillThrows() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        try await store.commit(
            workoutID: "w-corrupt",
            xpBySkill: [.chest: 100, .triceps: 33],
            kind: .earned,
            occurredAt: historyDate,
            rollingBests: [:],
            workout: historyWorkout(id: "w-corrupt")
        )
        // Simulate the trace being lost after the fact — a titled, earned
        // Hevy workout with its exercise/set rows gone, the exact shape a
        // reconciliation bypass keyed on "no trace rows" (rather than on the
        // `derived-` prefix) would wrongly wave through.
        try await database.writer.write { db in
            try db.execute(sql: "DELETE FROM workout_set_xp WHERE workout_id = 'w-corrupt'")
            try db.execute(sql: "DELETE FROM workout_set WHERE workout_id = 'w-corrupt'")
            try db.execute(sql: "DELETE FROM workout_exercise WHERE workout_id = 'w-corrupt'")
        }

        await #expect(throws: SQLiteWorkoutHistoryError.attributionMismatch(skill: .chest)) {
            _ = try await SQLiteWorkoutHistoryStore(database: database)
                .workout(id: "w-corrupt", for: .owner)
        }
    }

    @Test("The history timestamp must equal the immutable award timestamp")
    func timestampMismatchRejected() async {
        let database = try! IronroadDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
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
