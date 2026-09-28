import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

private let day: Double = 86_400
private let firstDay = Date(timeIntervalSince1970: 1_646_611_200) // 7 Mar 2022

private func seedLibrary(
    _ database: IronroadDatabase,
    _ templates: [(id: String, title: String, group: String, type: String)]
) async throws {
    try await database.writer.write { db in
        for template in templates {
            try db.execute(
                sql: """
                    INSERT INTO exercise_template
                        (id, title, type, primary_muscle_group, secondary_muscle_groups, is_custom, fetched_at)
                    VALUES (?, ?, ?, ?, '[]', 0, ?)
                    """,
                arguments: [template.id, template.title, template.type, template.group, firstDay.timeIntervalSince1970]
            )
        }
    }
}

/// Writes one scored workout's immutable trace directly, in the shape the
/// score commit leaves it. Copied from `SQLiteCollectionLogStoreTests.swift`.
private func seedWorkout(
    _ database: IronroadDatabase,
    id: String,
    endedAt: Date,
    exercises: [(templateID: String?, sets: [(type: String, weight: Double?, reps: Double?)])],
    user: UserID = .owner,
    deletedAt: Date? = nil
) async throws {
    try await database.writer.write { db in
        try db.execute(
            sql: "INSERT INTO xp_award (workout_id, kind, occurred_at, user_id) VALUES (?, 'earned', ?, ?)",
            arguments: [id, endedAt.timeIntervalSince1970, user.rawValue]
        )
        try db.execute(
            sql: """
                INSERT INTO workout_log (workout_id, kind, title, started_at, ended_at, user_id, deleted_at)
                VALUES (?, 'earned', 'Workout', ?, ?, ?, ?)
                """,
            arguments: [
                id, endedAt.timeIntervalSince1970 - 3_600, endedAt.timeIntervalSince1970,
                user.rawValue, deletedAt?.timeIntervalSince1970
            ]
        )
        for (exerciseIndex, exercise) in exercises.enumerated() {
            try db.execute(
                sql: """
                    INSERT INTO workout_exercise (workout_id, exercise_index, title, template_id, user_id)
                    VALUES (?, ?, ?, ?, ?)
                    """,
                arguments: [id, exerciseIndex, exercise.templateID ?? "untemplated", exercise.templateID, user.rawValue]
            )
            for (setIndex, set) in exercise.sets.enumerated() {
                try db.execute(
                    sql: """
                        INSERT INTO workout_set
                            (workout_id, exercise_index, set_index, set_type, weight_kg, repetitions, is_scored, user_id)
                        VALUES (?, ?, ?, ?, ?, ?, 1, ?)
                        """,
                    arguments: [id, exerciseIndex, setIndex, set.type, set.weight, set.reps, user.rawValue]
                )
            }
        }
    }
}

private func markDeleted(_ database: IronroadDatabase, workoutID: String, at date: Date, user: UserID = .owner) async throws {
    try await database.writer.write { db in
        try db.execute(
            sql: "UPDATE workout_log SET deleted_at = ? WHERE workout_id = ? AND user_id = ?",
            arguments: [date.timeIntervalSince1970, workoutID, user.rawValue]
        )
    }
}

private func seedHistoryWorkout(
    _ database: IronroadDatabase, id: String, endedAt: Date, templateID: String, reps: Double, user: UserID = .owner
) async throws {
    try await database.writer.write { db in
        try db.execute(
            sql: "INSERT INTO lift_history_workout (user_id, workout_id, ended_at, imported_at) VALUES (?, ?, ?, ?)",
            arguments: [user.rawValue, id, endedAt.timeIntervalSince1970, endedAt.timeIntervalSince1970]
        )
        try db.execute(
            sql: """
                INSERT INTO lift_history_exercise (user_id, workout_id, exercise_index, title, template_id)
                VALUES (?, ?, 0, 'Bench Press (Barbell)', ?)
                """,
            arguments: [user.rawValue, id, templateID]
        )
        try db.execute(
            sql: """
                INSERT INTO lift_history_set (user_id, workout_id, exercise_index, set_index, set_type, weight_kg, repetitions)
                VALUES (?, ?, 0, 0, 'normal', 100, ?)
                """,
            arguments: [user.rawValue, id, reps]
        )
    }
}

@Suite("SQLite lift records store")
struct SQLiteLiftRecordsStoreTests {
    @Test("Scored and historical workouts add up, and history status tracks the importer")
    func scoredAndHistoricalWorkoutsAddUp() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [("BB", "Bench Press (Barbell)", "chest", "weight_reps")])
        try await seedWorkout(
            database, id: "w1", endedAt: firstDay.addingTimeInterval(3 * day),
            exercises: [(templateID: "BB", sets: [("normal", 100, 5)])]
        )

        let importStore = SQLiteLiftHistoryImportStore(database: database)
        let historyPage = try [
            HistoricalWorkout(
                workoutID: "h1", endedAt: firstDay.addingTimeInterval(1 * day),
                exercises: [HistoricalExercise(index: 0, title: "Bench Press (Barbell)", templateID: "BB", sets: [
                    HistoricalSet(index: 0, setType: "normal", weightKilograms: 100, repetitions: 5)
                ])]
            ),
            HistoricalWorkout(
                workoutID: "h2", endedAt: firstDay.addingTimeInterval(2 * day),
                exercises: [HistoricalExercise(index: 0, title: "Bench Press (Barbell)", templateID: "BB", sets: [
                    HistoricalSet(index: 0, setType: "normal", weightKilograms: 100, repetitions: 5)
                ])]
            ),
        ]
        _ = try await importStore.acceptPage(
            historyPage, page: 1, pageCount: 1, cutoff: firstDay.addingTimeInterval(3 * day),
            at: firstDay, for: .owner
        )

        let store = SQLiteLiftRecordsStore(database: database)
        var payload = try await store.skillLifts(.chest, historyEnabled: true, for: .owner)
        let bench = payload.lifts.first { $0.key == "bench press" }
        #expect(bench?.sessions == 3)
        #expect(payload.history.state == .counting)

        try await importStore.complete(at: firstDay.addingTimeInterval(4 * day), for: .owner)

        payload = try await store.skillLifts(.chest, historyEnabled: true, for: .owner)
        #expect(payload.history.state == .complete)
        #expect(payload.history.workoutsCounted == 2)
    }

    @Test("A lift's history treats imported and scored workouts alike and skips deleted ones")
    func liftSessionsUnionScoredAndHistory() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [("BB", "Bench Press (Barbell)", "chest", "weight_reps")])
        try await seedHistoryWorkout(database, id: "h1", endedAt: firstDay.addingTimeInterval(1 * day), templateID: "BB", reps: 8)
        try await seedWorkout(
            database, id: "w1", endedAt: firstDay.addingTimeInterval(3 * day),
            exercises: [(templateID: "BB", sets: [("warmup", 60, 10), ("normal", 100, 5), ("normal", 102.5, 4)])]
        )
        try await seedWorkout(
            database, id: "gone", endedAt: firstDay.addingTimeInterval(4 * day),
            exercises: [(templateID: "BB", sets: [("normal", 100, 5)])]
        )
        try await markDeleted(database, workoutID: "gone", at: firstDay.addingTimeInterval(5 * day))

        let store = SQLiteLiftRecordsStore(database: database)
        let history = try await store.liftSessions(.chest, key: "bench press", historyEnabled: true, for: .owner)
        #expect(history?.sessions.map(\.workoutID) == ["w1", "h1"])
        #expect(history?.sessions.first?.sets.map(\.weightKilograms) == [100, 102.5])
        #expect(history?.sessions.first?.sets.map(\.repetitions) == [5, 4])
        #expect(history?.sessions.last?.sets.map(\.repetitions) == [8])

        let scoredOnly = try await store.liftSessions(.chest, key: "bench press", historyEnabled: false, for: .owner)
        #expect(scoredOnly?.sessions.map(\.workoutID) == ["w1"])
        #expect(try await store.liftSessions(.chest, key: "nonsense", historyEnabled: true, for: .owner) == nil)
    }

    @Test("A workout scored and also present in history counts once")
    func aScoredWorkoutInHistoryCountsOnce() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [("BB", "Bench Press (Barbell)", "chest", "weight_reps")])
        try await seedWorkout(
            database, id: "dup", endedAt: firstDay.addingTimeInterval(1 * day),
            exercises: [(templateID: "BB", sets: [("normal", 100, 5)])]
        )
        // Bypasses the store's own guard, simulating a history row that
        // slipped in for a workout later scored.
        try await seedHistoryWorkout(database, id: "dup", endedAt: firstDay.addingTimeInterval(1 * day), templateID: "BB", reps: 5)

        let store = SQLiteLiftRecordsStore(database: database)
        let payload = try await store.skillLifts(.chest, historyEnabled: true, for: .owner)
        let bench = payload.lifts.first { $0.key == "bench press" }
        #expect(bench?.sessions == 1)
    }

    @Test("A deleted workout does not count, even if a history row shares its ID")
    func deletedWorkoutsDoNotCount() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [("BB", "Bench Press (Barbell)", "chest", "weight_reps")])
        try await seedWorkout(
            database, id: "gone", endedAt: firstDay.addingTimeInterval(1 * day),
            exercises: [(templateID: "BB", sets: [("normal", 100, 5)])]
        )
        try await markDeleted(database, workoutID: "gone", at: firstDay.addingTimeInterval(2 * day))
        try await seedHistoryWorkout(database, id: "gone", endedAt: firstDay.addingTimeInterval(1 * day), templateID: "BB", reps: 5)

        let store = SQLiteLiftRecordsStore(database: database)
        let payload = try await store.skillLifts(.chest, historyEnabled: true, for: .owner)
        let bench = payload.lifts.first { $0.key == "bench press" }
        #expect(bench?.sessions == 0)

        let counts = try await store.workoutCounts(workoutID: "gone", historyEnabled: true, for: .owner)
        #expect(counts == nil)
    }

    @Test("history disabled reads only the scored trace")
    func historyDisabledReadsOnlyTheScoredTrace() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [("BB", "Bench Press (Barbell)", "chest", "weight_reps")])
        try await seedHistoryWorkout(database, id: "h1", endedAt: firstDay.addingTimeInterval(1 * day), templateID: "BB", reps: 5)
        try await seedWorkout(
            database, id: "w1", endedAt: firstDay.addingTimeInterval(3 * day),
            exercises: [(templateID: "BB", sets: [("normal", 100, 5)])]
        )

        let store = SQLiteLiftRecordsStore(database: database)
        let payload = try await store.skillLifts(.chest, historyEnabled: false, for: .owner)
        let bench = payload.lifts.first { $0.key == "bench press" }
        #expect(bench?.sessions == 1)
        #expect(payload.history.state == .disabled)
    }

    @Test("Workout counts include earlier history")
    func workoutCountsIncludeEarlierHistory() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [("BB", "Bench Press (Barbell)", "chest", "weight_reps")])
        for index in 1...99 {
            try await seedHistoryWorkout(database, id: "h\(index)", endedAt: firstDay.addingTimeInterval(Double(index) * day), templateID: "BB", reps: 10)
        }
        try await seedWorkout(
            database, id: "w100", endedAt: firstDay.addingTimeInterval(100 * day),
            exercises: [(templateID: "BB", sets: [("normal", 100, 10)])]
        )

        let store = SQLiteLiftRecordsStore(database: database)
        let counts = try await store.workoutCounts(workoutID: "w100", historyEnabled: true, for: .owner)
        let line = try #require(counts?.lines.first { $0.key == "bench press" })
        #expect(line.sessions == 100)
        #expect(line.repetitions == 1_000)
        #expect(line.milestones.map(\.threshold).sorted() == [100, 1_000])
    }

    @Test("Counts and lifts agree on whether history counts (review fix)")
    func countsAndLiftsAgreeOnHistoryEnabled() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [("BB", "Bench Press (Barbell)", "chest", "weight_reps")])
        try await seedHistoryWorkout(database, id: "h1", endedAt: firstDay.addingTimeInterval(1 * day), templateID: "BB", reps: 5)
        try await seedWorkout(
            database, id: "w1", endedAt: firstDay.addingTimeInterval(2 * day),
            exercises: [(templateID: "BB", sets: [("normal", 100, 5)])]
        )

        let store = SQLiteLiftRecordsStore(database: database)
        let liftsWithHistoryOff = try await store.skillLifts(.chest, historyEnabled: false, for: .owner)
        let benchWithHistoryOff = liftsWithHistoryOff.lifts.first { $0.key == "bench press" }
        #expect(benchWithHistoryOff?.sessions == 1)

        // Before the fix, workoutCounts hard-coded historyEnabled: true, so
        // the scored workout's own count line disagreed with the lifts list
        // above about whether the history session counts.
        let countsWithHistoryOff = try await store.workoutCounts(workoutID: "w1", historyEnabled: false, for: .owner)
        let lineWithHistoryOff = try #require(countsWithHistoryOff?.lines.first { $0.key == "bench press" })
        #expect(lineWithHistoryOff.sessions == 1)

        let countsWithHistoryOn = try await store.workoutCounts(workoutID: "w1", historyEnabled: true, for: .owner)
        let lineWithHistoryOn = try #require(countsWithHistoryOn?.lines.first { $0.key == "bench press" })
        #expect(lineWithHistoryOn.sessions == 2)
    }

    @Test("A huge stored repetition value cannot trap the read path (review fix)")
    func hugeStoredRepetitionsAnswerSuccessfully() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [("BB", "Bench Press (Barbell)", "chest", "weight_reps")])
        // Seeded directly, bypassing HistoricalWorkout's own import-time
        // bound check, to prove the read side alone cannot trap on
        // whatever is already stored (defence in depth).
        try await seedHistoryWorkout(database, id: "h1", endedAt: firstDay.addingTimeInterval(1 * day), templateID: "BB", reps: 1.0e30)
        try await seedWorkout(
            database, id: "w1", endedAt: firstDay.addingTimeInterval(2 * day),
            exercises: [(templateID: "BB", sets: [("normal", 100, 5)])]
        )

        let store = SQLiteLiftRecordsStore(database: database)
        let payload = try await store.skillLifts(.chest, historyEnabled: true, for: .owner)
        let bench = payload.lifts.first { $0.key == "bench press" }
        #expect(bench?.sessions == 2)

        let counts = try await store.workoutCounts(workoutID: "w1", historyEnabled: true, for: .owner)
        #expect(counts?.lines.first?.key == "bench press")
    }

    @Test("Users are separate")
    func usersAreSeparate() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [("BB", "Bench Press (Barbell)", "chest", "weight_reps")])
        try await seedWorkout(
            database, id: "w1", endedAt: firstDay.addingTimeInterval(1 * day),
            exercises: [(templateID: "BB", sets: [("normal", 100, 5)])]
        )

        let store = SQLiteLiftRecordsStore(database: database)
        let other = try UserID("other")
        let payload = try await store.skillLifts(.chest, historyEnabled: true, for: other)
        let bench = payload.lifts.first { $0.key == "bench press" }
        #expect(bench?.sessions == 0)
    }
}
