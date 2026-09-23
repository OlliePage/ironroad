import IronroadCore
import IronroadServer
import Foundation
import GRDB
import Testing

@testable import IronroadPersistence

private let firstDay = Date(timeIntervalSince1970: 1_788_000_000)
private let now = Date(timeIntervalSince1970: 1_788_100_000)

/// Seeds the exercise template cache the way a wholesale refresh leaves it —
/// copied from `SQLiteStrengthStandardsStoreTests`.
private func seedLibrary(
    _ database: IronroadDatabase,
    _ templates: [(id: String, title: String, type: String, group: String, custom: Bool)]
) async throws {
    try await database.writer.write { db in
        for template in templates {
            try db.execute(
                sql: """
                    INSERT INTO exercise_template
                        (id, title, type, primary_muscle_group,
                         secondary_muscle_groups, is_custom, fetched_at)
                    VALUES (?, ?, ?, ?, '[]', ?, ?)
                    """,
                arguments: [
                    template.id, template.title, template.type, template.group,
                    template.custom, firstDay.timeIntervalSince1970
                ]
            )
        }
    }
}

/// Writes one workout's immutable trace directly, in the shape the score
/// commit leaves it — copied from `SQLiteStrengthStandardsStoreTests`.
private func seedWorkout(
    _ database: IronroadDatabase,
    id: String,
    endedAt: Date,
    exercises: [(templateID: String?, sets: [(weight: Double?, repetitions: Double?, setType: String)])],
    user: UserID = .owner
) async throws {
    try await database.writer.write { db in
        try db.execute(
            sql: "INSERT INTO xp_award (workout_id, kind, occurred_at, user_id) VALUES (?, 'earned', ?, ?)",
            arguments: [id, endedAt.timeIntervalSince1970, user.rawValue]
        )
        try db.execute(
            sql: """
                INSERT INTO workout_log (workout_id, kind, title, started_at, ended_at, user_id)
                VALUES (?, 'earned', 'Workout', ?, ?, ?)
                """,
            arguments: [id, endedAt.timeIntervalSince1970 - 3_600, endedAt.timeIntervalSince1970, user.rawValue]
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
                        INSERT INTO workout_set (workout_id, exercise_index, set_index, set_type,
                            weight_kg, repetitions, is_scored, user_id)
                        VALUES (?, ?, ?, ?, ?, ?, 1, ?)
                        """,
                    arguments: [id, exerciseIndex, setIndex, set.setType, set.weight, set.repetitions, user.rawValue]
                )
            }
        }
    }
}

private func markDeleted(_ database: IronroadDatabase, workoutID: String, at date: Date) async throws {
    try await database.writer.write { db in
        try db.execute(sql: "UPDATE workout_log SET deleted_at = ? WHERE workout_id = ?",
                       arguments: [date.timeIntervalSince1970, workoutID])
    }
}

private func completionCount(_ database: IronroadDatabase, for user: UserID = .owner) async throws -> Int {
    try await database.writer.read { db in
        try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM diary_task_completion WHERE user_id = ?",
                         arguments: [user.rawValue]) ?? 0
    }
}

private func outingRowCount(_ database: IronroadDatabase, for user: UserID = .owner) async throws -> Int {
    try await database.writer.read { db in
        try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM diary_outing WHERE user_id = ?",
                         arguments: [user.rawValue]) ?? 0
    }
}

private func bagQuantity(_ database: IronroadDatabase, item: String, for user: UserID = .owner) async throws -> Int {
    try await database.writer.read { db in
        try Int.fetchOne(db, sql: "SELECT quantity FROM bag_item WHERE user_id = ? AND item_id = ?",
                         arguments: [user.rawValue, item]) ?? 0
    }
}

private func outing(
    id: String, kind: DiaryOutingKind, endedAt: Date, durationSeconds: Double = 1_800,
    distanceMetres: Double? = nil, ascentMetres: Double? = nil
) -> DiaryOutingPayload {
    DiaryOutingPayload(id: id, kind: kind, startedAt: endedAt.addingTimeInterval(-durationSeconds), endedAt: endedAt,
                       durationSeconds: durationSeconds, distanceMetres: distanceMetres, ascentMetres: ascentMetres)
}

/// The five exercises (and their library templates) that together tick
/// every Easy Barbell task: the four named lifts, plus a fifth distinct
/// barbell lift so `barbell.easy.five-lifts` (5 distinct lifts) also ticks.
private let easyBarbellLibrary: [(id: String, title: String, type: String, group: String, custom: Bool)] = [
    ("bench", "Bench Press (Barbell)", "weight_reps", "chest", false),
    ("squat", "Squat (Barbell)", "weight_reps", "quadriceps", false),
    ("deadlift", "Deadlift (Barbell)", "weight_reps", "glutes", false),
    ("ohp", "Overhead Press (Barbell)", "weight_reps", "shoulders", false),
    ("row", "Bent Over Row (Barbell)", "weight_reps", "back", false)
]

private let easyBarbellExercises: [(templateID: String?, sets: [(weight: Double?, repetitions: Double?, setType: String)])] = [
    ("bench", [(100, 5, "normal")]),
    ("squat", [(100, 5, "normal")]),
    ("deadlift", [(100, 5, "normal")]),
    ("ohp", [(50, 5, "normal")]),
    ("row", [(80, 5, "normal")])
]

private func makeStore(_ database: IronroadDatabase, enabled: Bool = true) -> SQLiteDiaryStore {
    SQLiteDiaryStore(database: database, bodyMass: SQLiteBodyMassProvider(database: database), enabled: enabled)
}

@Suite("SQLite diary store")
struct SQLiteDiaryStoreTests {

    @Test("A disabled store throws unavailable")
    func disabledStoreThrowsUnavailable() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = makeStore(database, enabled: false)
        await #expect(throws: DiaryStoreError.unavailable) {
            _ = try await store.diaries(at: now, for: .owner)
        }
    }

    @Test("A committed barbell bench set ticks the bench-press task with the workout's end as completedAt")
    func benchSetTicksTask() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [("bench", "Bench Press (Barbell)", "weight_reps", "chest", false)])
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: [("bench", [(100, 5, "normal")])])
        let store = makeStore(database)

        let payload = try await store.diaries(at: now, for: .owner)
        let task = payload.diaries.first { $0.id == .barbell }?.tiers.first { $0.tier == .easy }?
            .tasks.first { $0.id == "barbell.easy.bench-press" }

        #expect(task?.completedAt == firstDay)
        #expect(task?.evidence?.contains("Bench Press") == true)
    }

    @Test("A tick survives the workout it came from being soft-deleted")
    func tickSurvivesDeletion() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [("bench", "Bench Press (Barbell)", "weight_reps", "chest", false)])
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: [("bench", [(100, 5, "normal")])])
        let store = makeStore(database)
        _ = try await store.diaries(at: now, for: .owner)

        try await markDeleted(database, workoutID: "w1", at: now)
        let payload = try await store.diaries(at: now, for: .owner)
        let task = payload.diaries.first { $0.id == .barbell }?.tiers.first { $0.tier == .easy }?
            .tasks.first { $0.id == "barbell.easy.bench-press" }

        #expect(task?.completedAt == firstDay)
    }

    @Test("A second read inserts no further completion rows")
    func secondReadInsertsNothingNew() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [("bench", "Bench Press (Barbell)", "weight_reps", "chest", false)])
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: [("bench", [(100, 5, "normal")])])
        let store = makeStore(database)

        _ = try await store.diaries(at: now, for: .owner)
        let firstCount = try await completionCount(database)
        _ = try await store.diaries(at: now, for: .owner)
        let secondCount = try await completionCount(database)

        #expect(firstCount == 1)
        #expect(secondCount == firstCount)
    }

    @Test("Recording a new outing counts it as recorded")
    func recordOutingsRecordsNew() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = makeStore(database)
        let submission = DiaryOutingSubmission(outings: [
            outing(id: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", kind: .walking, endedAt: now, distanceMetres: 2_000)
        ])

        let receipt = try await store.recordOutings(submission, at: now, for: .owner)

        #expect(receipt.recorded == 1)
        #expect(receipt.duplicates == 0)
        #expect(receipt.conflicts.isEmpty)
        #expect(try await outingRowCount(database) == 1)
    }

    @Test("Recording the same outing twice counts the second as a duplicate")
    func recordOutingsDuplicate() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = makeStore(database)
        let submission = DiaryOutingSubmission(outings: [
            outing(id: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", kind: .walking, endedAt: now, distanceMetres: 2_000)
        ])
        _ = try await store.recordOutings(submission, at: now, for: .owner)

        let receipt = try await store.recordOutings(submission, at: now, for: .owner)

        #expect(receipt.recorded == 0)
        #expect(receipt.duplicates == 1)
        #expect(receipt.conflicts.isEmpty)
        #expect(try await outingRowCount(database) == 1)
    }

    @Test("Recording an outing id again with different content counts it as a conflict and leaves the stored row untouched")
    func recordOutingsConflict() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = makeStore(database)
        let id = "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"
        _ = try await store.recordOutings(.init(outings: [
            outing(id: id, kind: .walking, endedAt: now, distanceMetres: 2_000)
        ]), at: now, for: .owner)

        let receipt = try await store.recordOutings(.init(outings: [
            outing(id: id, kind: .walking, endedAt: now, distanceMetres: 3_000)
        ]), at: now, for: .owner)

        #expect(receipt.recorded == 0)
        #expect(receipt.duplicates == 0)
        #expect(receipt.conflicts == [id])
        #expect(try await outingRowCount(database) == 1)
        let storedDistance = try await database.writer.read { db in
            try Double.fetchOne(db, sql: "SELECT distance_metres FROM diary_outing WHERE outing_id = ?", arguments: [id])
        }
        #expect(storedDistance == 2_000)
    }

    @Test("More outings than the submission limit are refused with too_many_outings, before any is written")
    func recordOutingsTooMany() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = makeStore(database)
        let template = outing(id: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", kind: .walking, endedAt: now, distanceMetres: 2_000)
        let submission = DiaryOutingSubmission(outings: Array(repeating: template, count: 51))

        await #expect(throws: DiaryStoreError.invalid("too_many_outings")) {
            _ = try await store.recordOutings(submission, at: now, for: .owner)
        }
        #expect(try await outingRowCount(database) == 0)
    }

    @Test("An invalid outing refuses the whole batch with its reason, before any is written")
    func recordOutingsInvalidBatchRefused() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = makeStore(database)
        let submission = DiaryOutingSubmission(outings: [
            outing(id: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", kind: .walking, endedAt: now, distanceMetres: 2_000),
            outing(id: "not-a-uuid", kind: .running, endedAt: now, distanceMetres: 5_000)
        ])

        await #expect(throws: DiaryStoreError.invalid("invalid_id")) {
            _ = try await store.recordOutings(submission, at: now, for: .owner)
        }
        #expect(try await outingRowCount(database) == 0)
    }

    @Test("An outing that finishes a 5 km run appears in newlyCompleted")
    func recordOutingsNewlyCompleted() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = makeStore(database)
        let submission = DiaryOutingSubmission(outings: [
            outing(id: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", kind: .running, endedAt: now,
                  durationSeconds: 1_500, distanceMetres: 5_000)
        ])

        let receipt = try await store.recordOutings(submission, at: now, for: .owner)

        #expect(receipt.newlyCompleted.contains("road.easy.run-5km"))
    }

    @Test("Acknowledging a notice clears it and returns the acknowledged count")
    func acknowledgeClearsNotice() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [("bench", "Bench Press (Barbell)", "weight_reps", "chest", false)])
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: [("bench", [(100, 5, "normal")])])
        let store = makeStore(database)
        let before = try await store.diaries(at: now, for: .owner)
        #expect(before.notices.contains { $0.taskID == "barbell.easy.bench-press" })

        let receipt = try await store.acknowledge(.init(taskIDs: ["barbell.easy.bench-press"]), at: now, for: .owner)

        #expect(receipt.acknowledged == 1)
        let after = try await store.diaries(at: now, for: .owner)
        #expect(after.notices.contains { $0.taskID == "barbell.easy.bench-press" } == false)
    }

    @Test("Claiming an incomplete tier throws tierIncomplete")
    func claimIncompleteTierThrows() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = makeStore(database)
        await #expect(throws: DiaryStoreError.tierIncomplete) {
            _ = try await store.claimReward(diary: .barbell, tier: .easy, at: now, for: .owner)
        }
    }

    @Test("Completing every Easy Barbell task and claiming credits one lamp_lesser to the bag and records the claim")
    func claimCompleteTierCreditsLamp() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, easyBarbellLibrary)
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: easyBarbellExercises)
        let store = makeStore(database)

        let receipt = try await store.claimReward(diary: .barbell, tier: .easy, at: now, for: .owner)

        #expect(receipt.duplicate == false)
        #expect(receipt.items.map(\.itemID) == ["lamp_lesser"])
        #expect(receipt.claimedAt == now)
        #expect(try await bagQuantity(database, item: "lamp_lesser") == 1)
    }

    @Test("A second claim of an already-claimed tier returns duplicate and credits nothing more")
    func secondClaimIsDuplicate() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, easyBarbellLibrary)
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: easyBarbellExercises)
        let store = makeStore(database)
        let first = try await store.claimReward(diary: .barbell, tier: .easy, at: now, for: .owner)

        let later = now.addingTimeInterval(3_600)
        let second = try await store.claimReward(diary: .barbell, tier: .easy, at: later, for: .owner)

        #expect(second.duplicate == true)
        #expect(second.claimedAt == first.claimedAt)
        #expect(second.items.map(\.itemID) == ["lamp_lesser"])
        #expect(try await bagQuantity(database, item: "lamp_lesser") == 1)
    }
}
