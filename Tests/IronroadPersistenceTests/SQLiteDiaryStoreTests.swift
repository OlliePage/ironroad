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

/// A measured weigh-in, written straight into `body_mass_reading` the way a
/// real reading is stored — `source` is the device provenance column
/// (`healthkit`/`manual`), not `BodyMassReading.Source`; either satisfies
/// `readingResolver`, which always reports a stored row as `.measured`.
private func seedBodyMassReading(
    _ database: IronroadDatabase, kilograms: Double, measuredAt: Date, user: UserID = .owner
) async throws {
    try await database.writer.write { db in
        try db.execute(sql: """
            INSERT INTO body_mass_reading (user_id, reading_id, kilograms, measured_at, source, received_at)
            VALUES (?, ?, ?, ?, 'manual', ?)
            """, arguments: [user.rawValue, "reading-\(measuredAt.timeIntervalSince1970)", kilograms,
                              measuredAt.timeIntervalSince1970, measuredAt.timeIntervalSince1970])
    }
}

/// Writes a `diary_outing` row directly, bypassing `DiaryOutingPayload.validate`,
/// so a test can place an outing at any date regardless of "now" — used where
/// a test needs outings spread across real calendar weeks independent of
/// whatever "now" it later reads at.
private func seedOuting(
    _ database: IronroadDatabase, id: String, kind: DiaryOutingKind, startedAt: Date, endedAt: Date,
    durationSeconds: Double, user: UserID = .owner
) async throws {
    let payload = DiaryOutingPayload(id: id, kind: kind, startedAt: startedAt, endedAt: endedAt,
                                     durationSeconds: durationSeconds, distanceMetres: nil, ascentMetres: nil)
    let json = String(decoding: try APIJSONCoding.encode(payload), as: UTF8.self)
    try await database.writer.write { db in
        try db.execute(sql: """
            INSERT INTO diary_outing (user_id, outing_id, kind, started_at, ended_at, duration_seconds,
                distance_metres, ascent_metres, payload_json, recorded_at)
            VALUES (?, ?, ?, ?, ?, ?, NULL, NULL, ?, ?)
            """, arguments: [user.rawValue, id, kind.rawValue, startedAt.timeIntervalSince1970,
                              endedAt.timeIntervalSince1970, durationSeconds, json, endedAt.timeIntervalSince1970])
    }
}

private func seedPause(_ database: IronroadDatabase, id: String, startedAt: Date, endedAt: Date?,
                       user: UserID = .owner) async throws {
    try await database.writer.write { db in
        try db.execute(sql: """
            INSERT INTO decay_pause (user_id, pause_id, started_at, ended_at, created_at)
            VALUES (?, ?, ?, ?, ?)
            """, arguments: [user.rawValue, id, startedAt.timeIntervalSince1970,
                              endedAt?.timeIntervalSince1970, startedAt.timeIntervalSince1970])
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

private func claimRowCount(_ database: IronroadDatabase, for user: UserID = .owner) async throws -> Int {
    try await database.writer.read { db in
        try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM diary_reward_claim WHERE user_id = ?",
                         arguments: [user.rawValue]) ?? 0
    }
}

private func outing(
    id: String, kind: DiaryOutingKind, endedAt: Date, durationSeconds: Double = 1_800,
    distanceMetres: Double? = nil, ascentMetres: Double? = nil
) -> DiaryOutingPayload {
    DiaryOutingPayload(id: id, kind: kind, startedAt: endedAt.addingTimeInterval(-durationSeconds), endedAt: endedAt,
                       durationSeconds: durationSeconds, distanceMetres: distanceMetres, ascentMetres: ascentMetres)
}

/// Finds one task payload by id anywhere across every diary and tier.
private func task(_ payload: DiariesPayload, _ id: String) -> DiaryTaskPayload? {
    payload.diaries.lazy.flatMap(\.tiers).flatMap(\.tasks).first { $0.id == id }
}

/// Noon on the Monday that starts ISO week `weekTimeZoneIdentifier`-week
/// number `offset` weeks after a fixed Monday anchor — a safe, DST-clear
/// midweek instant so date arithmetic never lands near a week boundary.
private func londonWeek(_ offset: Int) -> Date {
    var calendar = Calendar(identifier: .iso8601)
    calendar.timeZone = TimeZone(identifier: "Europe/London")!
    let mondayAnchor = calendar.date(from: DateComponents(year: 2026, month: 1, day: 5))!
    return calendar.date(byAdding: .weekOfYear, value: offset, to: mondayAnchor)!.addingTimeInterval(12 * 3_600)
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

    @Test("A disabled store throws unavailable from every write method too")
    func disabledStoreThrowsUnavailableOnWrites() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = makeStore(database, enabled: false)

        await #expect(throws: DiaryStoreError.unavailable) {
            _ = try await store.recordOutings(.init(outings: []), at: now, for: .owner)
        }
        await #expect(throws: DiaryStoreError.unavailable) {
            _ = try await store.acknowledge(.init(taskIDs: []), at: now, for: .owner)
        }
        await #expect(throws: DiaryStoreError.unavailable) {
            _ = try await store.claimReward(diary: "barbell", tier: .easy, at: now, for: .owner)
        }
    }

    @Test("A committed barbell bench set ticks the bench-press task with the workout's end as completedAt")
    func benchSetTicksTask() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [("bench", "Bench Press (Barbell)", "weight_reps", "chest", false)])
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: [("bench", [(100, 5, "normal")])])
        let store = makeStore(database)

        let payload = try await store.diaries(at: now, for: .owner)
        let bench = task(payload, "barbell.easy.bench-press")

        #expect(bench?.completedAt == firstDay)
        #expect(bench?.evidence?.contains("Bench Press") == true)
    }

    @Test("A tick survives the workout it came from being soft-deleted afterward")
    func tickSurvivesDeletion() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [("bench", "Bench Press (Barbell)", "weight_reps", "chest", false)])
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: [("bench", [(100, 5, "normal")])])
        let store = makeStore(database)
        _ = try await store.diaries(at: now, for: .owner)

        try await markDeleted(database, workoutID: "w1", at: now)
        let payload = try await store.diaries(at: now, for: .owner)

        #expect(task(payload, "barbell.easy.bench-press")?.completedAt == firstDay)
    }

    @Test("A workout soft-deleted before its first read is never evaluated, so its task is never ticked")
    func deletedBeforeFirstReadNeverTicks() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [("bench", "Bench Press (Barbell)", "weight_reps", "chest", false)])
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: [("bench", [(100, 5, "normal")])])
        try await markDeleted(database, workoutID: "w1", at: now)
        let store = makeStore(database)

        let payload = try await store.diaries(at: now, for: .owner)

        #expect(task(payload, "barbell.easy.bench-press")?.completedAt == nil)
        #expect(try await completionCount(database) == 0)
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

    @Test("A second user's workout never ticks the first user's tasks, and their outings never cross either")
    func userIsolation() async throws {
        let database = try IronroadDatabase.inMemory()
        let userB = try UserID("user-b")
        try await seedLibrary(database, [("bench", "Bench Press (Barbell)", "weight_reps", "chest", false)])
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: [("bench", [(100, 5, "normal")])],
                              user: userB)
        let store = makeStore(database)
        _ = try await store.recordOutings(.init(outings: [
            outing(id: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", kind: .running, endedAt: now,
                  durationSeconds: 1_500, distanceMetres: 5_000)
        ]), at: now, for: userB)

        let payloadA = try await store.diaries(at: now, for: .owner)

        #expect(task(payloadA, "barbell.easy.bench-press")?.completedAt == nil)
        #expect(task(payloadA, "road.easy.run-5km")?.completedAt == nil)
        #expect(try await completionCount(database, for: .owner) == 0)
        #expect(try await completionCount(database, for: userB) > 0)
    }

    // MARK: - Body mass (Important: the bridge from the store's SQLiteBodyMassProvider to the judge)

    @Test("A configured body mass verifies a load-for-repetitions task")
    func configuredBodyMassTicksLoadTask() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [("bench", "Bench Press (Barbell)", "weight_reps", "chest", false)])
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: [("bench", [(65, 5, "normal")])])
        let store = SQLiteDiaryStore(
            database: database,
            bodyMass: SQLiteBodyMassProvider(database: database, configured: { _, _, _ in 80 }),
            enabled: true
        )

        let payload = try await store.diaries(at: now, for: .owner)

        // 65 kg is 0.8125 x an 80 kg body mass, clearing the 0.75x-for-5 bar.
        #expect(task(payload, "barbell.medium.bench-75pc-x5")?.completedAt == firstDay)
    }

    @Test("A measured weigh-in from the day before the workout also verifies a load-for-repetitions task")
    func measuredBodyMassTicksLoadTask() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [("bench", "Bench Press (Barbell)", "weight_reps", "chest", false)])
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: [("bench", [(65, 5, "normal")])])
        try await seedBodyMassReading(database, kilograms: 80, measuredAt: firstDay.addingTimeInterval(-86_400))
        let store = makeStore(database)

        let payload = try await store.diaries(at: now, for: .owner)

        #expect(task(payload, "barbell.medium.bench-75pc-x5")?.completedAt == firstDay)
    }

    @Test("With no body mass at all, a load-for-repetitions task stays incomplete with a body-mass progress message")
    func noBodyMassLeavesLoadTaskIncomplete() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [("bench", "Bench Press (Barbell)", "weight_reps", "chest", false)])
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: [("bench", [(65, 5, "normal")])])
        let store = makeStore(database)

        let payload = try await store.diaries(at: now, for: .owner)
        let mediumBench = task(payload, "barbell.medium.bench-75pc-x5")

        #expect(mediumBench?.completedAt == nil)
        #expect(mediumBench?.progress?.text == "Needs a recorded body mass")
    }

    // MARK: - Pauses

    @Test("An open pause is closed at the read date and neutralises the week it covers")
    func openPauseNeutralisesItsWeek() async throws {
        let database = try IronroadDatabase.inMemory()
        let week0 = londonWeek(0)
        let week1 = londonWeek(1)
        let week2 = londonWeek(2)
        // Week 0 and week 2 each clear the 600s streak minimum on their own;
        // week 1 has no activity at all. Without the pause, week 1's empty
        // total would reset the streak to 0 and week 2 alone could only
        // reach 1 — never the 2-in-a-row target. The pause must neutralise
        // (skip, not reset) week 1 for week 2 to complete the task.
        try await seedOuting(database, id: "week0-yoga", kind: .yoga, startedAt: week0.addingTimeInterval(-700),
                             endedAt: week0, durationSeconds: 700)
        try await seedOuting(database, id: "week2-yoga", kind: .yoga, startedAt: week2.addingTimeInterval(-700),
                             endedAt: week2, durationSeconds: 700)
        // Open (`ended_at` NULL): closed at the read date below, which falls
        // inside week 1's calendar span so it cannot also swallow week 2.
        try await seedPause(database, id: "pause-1", startedAt: week1, endedAt: nil)
        let store = makeStore(database)
        let readDate = week1.addingTimeInterval(2 * 86_400)

        let payload = try await store.diaries(at: readDate, for: .owner)

        #expect(task(payload, "mobility.easy.two-weeks")?.completedAt == week2)
    }

    @Test("A reversed pause row (end before start) is skipped rather than crashing")
    func reversedPauseRowIsSkipped() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [("bench", "Bench Press (Barbell)", "weight_reps", "chest", false)])
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: [("bench", [(100, 5, "normal")])])
        try await seedPause(database, id: "reversed", startedAt: now, endedAt: firstDay)
        let store = makeStore(database)

        let payload = try await store.diaries(at: now, for: .owner)

        #expect(task(payload, "barbell.easy.bench-press")?.completedAt == firstDay)
    }

    // MARK: - Outings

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
        let submission = DiaryOutingSubmission(
            outings: Array(repeating: template, count: DiaryRules.default.maximumOutingsPerSubmission + 1))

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

    @Test("An outing that finishes a 5 km run appears in newlyCompleted, in exact catalogue order")
    func recordOutingsNewlyCompleted() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = makeStore(database)
        let submission = DiaryOutingSubmission(outings: [
            // 40 minutes: slow enough to clear neither medium's 30-minute nor
            // hard's 25-minute 5 km pace bar, so only the two distance tasks
            // below complete — deliberately, not by accident of a fast pace.
            outing(id: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", kind: .running, endedAt: now,
                  durationSeconds: 2_400, distanceMetres: 5_000)
        ])

        let receipt = try await store.recordOutings(submission, at: now, for: .owner)

        // The same 5 km run also clears the 1 km bar, so both road tasks
        // complete together; catalogue order lists run-1km before run-5km.
        #expect(receipt.newlyCompleted == ["road.easy.run-1km", "road.easy.run-5km"])
    }

    @Test("A stored outing whose kind no longer parses is skipped, not thrown, so other outings still tick")
    func unparseableOutingKindIsSkipped() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO diary_outing (user_id, outing_id, kind, started_at, ended_at, duration_seconds,
                    distance_metres, ascent_metres, payload_json, recorded_at)
                VALUES (?, ?, 'unicycling', ?, ?, ?, ?, NULL, '{}', ?)
                """, arguments: [UserID.owner.rawValue, "bad-kind-outing",
                                  now.addingTimeInterval(-1_800).timeIntervalSince1970, now.timeIntervalSince1970,
                                  1_800, 5_000, now.timeIntervalSince1970])
        }
        let submission = DiaryOutingSubmission(outings: [
            outing(id: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", kind: .running, endedAt: now,
                  durationSeconds: 1_500, distanceMetres: 5_000)
        ])
        let store = makeStore(database)

        let receipt = try await store.recordOutings(submission, at: now, for: .owner)

        #expect(receipt.newlyCompleted.contains("road.easy.run-5km"))
    }

    // MARK: - Acknowledgements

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

    @Test("Acknowledging more task ids than the limit is refused with too_many_task_ids")
    func acknowledgeTooManyTaskIDs() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = makeStore(database)
        let tooMany = (0..<(DiaryRules.default.maximumAcknowledgedTasks + 1)).map { "task-\($0)" }

        await #expect(throws: DiaryStoreError.invalid("too_many_task_ids")) {
            _ = try await store.acknowledge(.init(taskIDs: tooMany), at: now, for: .owner)
        }
    }

    // MARK: - Reward claims

    @Test("Claiming an incomplete tier throws tierIncomplete")
    func claimIncompleteTierThrows() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = makeStore(database)
        await #expect(throws: DiaryStoreError.tierIncomplete) {
            _ = try await store.claimReward(diary: "barbell", tier: .easy, at: now, for: .owner)
        }
    }

    @Test("Claiming a well-shaped but unknown diary throws notFound and writes no claim row")
    func claimUnknownDiaryThrowsNotFound() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = makeStore(database)

        // "strongman" parses as a valid `DiaryID` (it is shaped like one)
        // but names no diary the catalogue knows, unlike "barbell" above,
        // which is shaped the same way but has zero completed tasks.
        await #expect(throws: DiaryStoreError.notFound) {
            _ = try await store.claimReward(diary: "strongman", tier: .easy, at: now, for: .owner)
        }
        #expect(try await claimRowCount(database) == 0)
    }

    @Test("Completing every Easy Barbell task and claiming credits one lamp_lesser to the bag and records the claim")
    func claimCompleteTierCreditsLamp() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, easyBarbellLibrary)
        try await seedWorkout(database, id: "w1", endedAt: firstDay, exercises: easyBarbellExercises)
        let store = makeStore(database)

        let receipt = try await store.claimReward(diary: "barbell", tier: .easy, at: now, for: .owner)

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
        let first = try await store.claimReward(diary: "barbell", tier: .easy, at: now, for: .owner)

        let later = now.addingTimeInterval(3_600)
        let second = try await store.claimReward(diary: "barbell", tier: .easy, at: later, for: .owner)

        #expect(second.duplicate == true)
        #expect(second.claimedAt == first.claimedAt)
        #expect(second.items.map(\.itemID) == ["lamp_lesser"])
        #expect(try await bagQuantity(database, item: "lamp_lesser") == 1)
    }

    @Test("A stored claim row whose diary or tier no longer parses throws rather than being silently dropped")
    func corruptClaimRowThrows() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            // A space makes this shape-invalid under `DiaryID`'s validation,
            // unlike a hyphenated string such as "not-a-diary", which is a
            // well-shaped (if unknown) id now that ids are free text rather
            // than a closed case list — that scenario is `claimReward`'s
            // `notFound`, not a corrupt row, and is covered separately.
            try db.execute(sql: """
                INSERT INTO diary_reward_claim (user_id, diary_id, tier, claimed_at, items_json)
                VALUES (?, ?, ?, ?, ?)
                """, arguments: [UserID.owner.rawValue, "not a diary", "easy", now.timeIntervalSince1970, "[]"])
        }
        let store = makeStore(database)

        await #expect(throws: SQLiteDiaryStoreError.corruptClaim) {
            _ = try await store.diaries(at: now, for: .owner)
        }
    }
}
