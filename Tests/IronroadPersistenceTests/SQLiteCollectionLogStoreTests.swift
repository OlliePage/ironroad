import IronroadCore
import IronroadServer
import Foundation
import GRDB
import Testing

@testable import IronroadPersistence

private let day: Double = 86_400
private let firstDay = Date(timeIntervalSince1970: 1_788_000_000)

/// Seeds the template cache the way a wholesale refresh leaves it: the
/// library's rows, `is_custom` set, nothing user-scoped (the library is
/// shared by design; see HANDOVER's multi-user seams).
private func seedLibrary(
    _ database: IronroadDatabase,
    _ templates: [(id: String, title: String, group: String, custom: Bool)]
) async throws {
    try await database.writer.write { db in
        for template in templates {
            try db.execute(
                sql: """
                    INSERT INTO exercise_template
                        (id, title, type, primary_muscle_group,
                         secondary_muscle_groups, is_custom, fetched_at)
                    VALUES (?, ?, 'weight_reps', ?, '[]', ?, ?)
                    """,
                arguments: [
                    template.id, template.title, template.group,
                    template.custom, firstDay.timeIntervalSince1970
                ]
            )
        }
    }
}

/// Writes one workout's immutable trace directly, in the shape the score
/// commit leaves it (award marker, log row, exercise occurrences, sets), for
/// one account. `sets` are (weightKilograms, repetitions) pairs; a nil weight
/// is a bodyweight set, which counts towards sessions but not e1RM or volume.
private func seedWorkout(
    _ database: IronroadDatabase,
    id: String,
    endedAt: Date,
    exercises: [(templateID: String?, sets: [(Double?, Double?)])],
    user: UserID = .owner
) async throws {
    try await database.writer.write { db in
        try db.execute(
            sql: """
                INSERT INTO xp_award (workout_id, kind, occurred_at, user_id)
                VALUES (?, 'earned', ?, ?)
                """,
            arguments: [id, endedAt.timeIntervalSince1970, user.rawValue]
        )
        try db.execute(
            sql: """
                INSERT INTO workout_log (workout_id, kind, title, started_at, ended_at, user_id)
                VALUES (?, 'earned', 'Workout', ?, ?, ?)
                """,
            arguments: [
                id, endedAt.timeIntervalSince1970 - 3_600,
                endedAt.timeIntervalSince1970, user.rawValue
            ]
        )
        for (exerciseIndex, exercise) in exercises.enumerated() {
            try db.execute(
                sql: """
                    INSERT INTO workout_exercise
                        (workout_id, exercise_index, title, template_id, user_id)
                    VALUES (?, ?, ?, ?, ?)
                    """,
                arguments: [
                    id, exerciseIndex, exercise.templateID ?? "untemplated",
                    exercise.templateID, user.rawValue
                ]
            )
            for (setIndex, set) in exercise.sets.enumerated() {
                try db.execute(
                    sql: """
                        INSERT INTO workout_set
                            (workout_id, exercise_index, set_index, set_type,
                             weight_kg, repetitions, is_scored, user_id)
                        VALUES (?, ?, ?, 'normal', ?, ?, 1, ?)
                        """,
                    arguments: [
                        id, exerciseIndex, setIndex, set.0, set.1, user.rawValue
                    ]
                )
            }
        }
    }
}

private func group(
    _ payload: CollectionLogPayload, _ key: String
) -> CollectionLogGroupPayload? {
    payload.groups.first { $0.key == key }
}

private func entry(
    _ payload: CollectionLogPayload, _ templateID: String
) -> CollectionLogEntryPayload? {
    payload.groups.flatMap(\.entries).first { $0.templateID == templateID }
}

@Suite("SQLite collection log store")
struct SQLiteCollectionLogStoreTests {

    @Test("Every library template is a slot, grouped under the skill its muscle group feeds")
    func libraryBecomesSlots() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [
            ("bench", "Bench Press", "chest", false),
            ("row", "Barbell Row", "upper_back", false),
            ("pulldown", "Lat Pulldown", "lats", false),
            ("deadlift", "Deadlift", "lower_back", false),
            ("run", "Running", "cardio", false),
            ("mine", "My Custom Curl", "biceps", true)
        ])

        let log = try await SQLiteCollectionLogStore(database: database)
            .collectionLog(for: .owner)

        // Four Hevy groups file under two skills: three under back, one
        // under chest. Cardio maps to no skill and lands in "other". The
        // custom template is not a slot and is counted instead.
        #expect(group(log, "back")?.total == 3)
        #expect(group(log, "chest")?.total == 1)
        #expect(group(log, CollectionLog.otherGroupKey)?.total == 1)
        #expect(log.customTemplatesExcluded == 1)
        #expect(log.total == 5)
        #expect(log.filled == 0)
        // Untrained lifting skills are present as empty groups, so the
        // screen can draw "Calves: 0/0" rather than a missing tile.
        #expect(group(log, "calves")?.total == 0)
    }

    @Test("Logging a template fills its slot with sessions, best e1RM, volume and the first date")
    func loggingFillsTheSlot() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [("bench", "Bench Press", "chest", false)])
        try await seedWorkout(
            database, id: "w1", endedAt: firstDay,
            exercises: [("bench", [(60, 10), (80, 5)])]
        )
        try await seedWorkout(
            database, id: "w2", endedAt: firstDay.addingTimeInterval(2 * day),
            // Two occurrences of the same template in one workout still
            // count as one session.
            exercises: [("bench", [(100, 3)]), ("bench", [(nil, 12)])]
        )

        let log = try await SQLiteCollectionLogStore(database: database)
            .collectionLog(for: .owner)
        let bench = try #require(entry(log, "bench"))

        #expect(bench.sessions == 2)
        #expect(bench.tier == 1)
        #expect(bench.firstLoggedAt == firstDay)
        // Volume: 60×10 + 80×5 + 100×3. The bodyweight set has no weight
        // and adds nothing.
        #expect(bench.lifetimeVolumeKilograms == 600 + 400 + 300)
        // Best e1RM is the Epley estimate scoring uses, over the same sets.
        let expectedBest = try LiftingXP.estimatedOneRepMax(
            weightKilograms: 100, repetitions: 3
        )
        let best = try #require(bench.bestEstimatedOneRepMaxKilograms)
        #expect(abs(best - expectedBest) < 1e-9)
        #expect(group(log, "chest")?.filled == 1)
        #expect(log.filled == 1)
    }

    @Test("Bodyweight-only history fills the slot but reports no e1RM")
    func bodyweightHistoryHasNoE1RM() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [("pullup", "Pull Up", "lats", false)])
        try await seedWorkout(
            database, id: "w1", endedAt: firstDay,
            exercises: [("pullup", [(nil, 8), (nil, 6)])]
        )

        let log = try await SQLiteCollectionLogStore(database: database)
            .collectionLog(for: .owner)
        let pullup = try #require(entry(log, "pullup"))
        #expect(pullup.sessions == 1)
        #expect(pullup.bestEstimatedOneRepMaxKilograms == nil)
        #expect(pullup.lifetimeVolumeKilograms == 0)
    }

    @Test("Tiers follow the session thresholds")
    func tiersFollowThresholds() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [("squat", "Squat", "quadriceps", false)])
        for index in 0..<10 {
            try await seedWorkout(
                database, id: "w\(index)",
                endedAt: firstDay.addingTimeInterval(Double(index) * day),
                exercises: [("squat", [(100, 5)])]
            )
        }

        let log = try await SQLiteCollectionLogStore(database: database)
            .collectionLog(for: .owner)
        #expect(entry(log, "squat")?.sessions == 10)
        #expect(entry(log, "squat")?.tier == 2)

        // The thresholds are the constants', not the store's.
        let lowered = try await SQLiteCollectionLogStore(
            database: database,
            constants: CollectionLogConstants(tierSessionThresholds: [1, 2, 10])
        ).collectionLog(for: .owner)
        #expect(entry(lowered, "squat")?.tier == 3)
    }

    @Test("A logged template the library does not know has no slot")
    func unknownTemplateHasNoSlot() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [("bench", "Bench Press", "chest", false)])
        try await seedWorkout(
            database, id: "w1", endedAt: firstDay,
            exercises: [("vanished", [(50, 5)]), (nil, [(20, 10)])]
        )

        let log = try await SQLiteCollectionLogStore(database: database)
            .collectionLog(for: .owner)
        #expect(entry(log, "vanished") == nil)
        #expect(log.filled == 0)
        #expect(log.total == 1)
    }

    @Test("Another account's history does not fill this account's slots")
    func historyIsScopedByAccount() async throws {
        let database = try IronroadDatabase.inMemory()
        let second = try UserID("second")
        try await seedLibrary(database, [("bench", "Bench Press", "chest", false)])
        try await seedWorkout(
            database, id: "theirs", endedAt: firstDay,
            exercises: [("bench", [(60, 10)])], user: second
        )

        let store = SQLiteCollectionLogStore(database: database)
        let owner = try await store.collectionLog(for: .owner)
        let theirs = try await store.collectionLog(for: second)
        #expect(owner.filled == 0)
        #expect(entry(owner, "bench")?.sessions == 0)
        #expect(theirs.filled == 1)
        #expect(entry(theirs, "bench")?.sessions == 1)
        // The library itself is shared: both see the same slots.
        #expect(owner.total == theirs.total)
    }

    @Test("An exercise the owner made up is in nobody else's log, not even in the count of those left out")
    func madeUpExercisesStayTheirs() async throws {
        let database = try IronroadDatabase.inMemory(), second = try UserID("second")
        try await seedLibrary(database, [
            ("bench", "Bench Press", "chest", false), ("owners", "Typed by the owner", "chest", true),
            ("theirs", "Typed by the second", "chest", true), ("unmarked", "Unmarked", "chest", true)
        ])
        // Hevy may not say whether one was made up, which counts as if it was.
        try await database.writer.write { try $0.execute(sql: "UPDATE exercise_template SET is_custom = NULL WHERE id = 'unmarked'") }
        try await seedWorkout(database, id: "w", endedAt: firstDay, exercises: [("theirs", [(60, 10)])], user: second)

        let store = SQLiteCollectionLogStore(database: database)
        let owner = try await store.collectionLog(for: .owner), log = try await store.collectionLog(for: second)
        #expect(owner.customTemplatesExcluded == 2 && entry(owner, "unmarked") != nil)
        #expect(log.customTemplatesExcluded == 1 && entry(log, "unmarked") == nil)
        #expect(log.total == 1 && entry(log, "bench") != nil)
    }

    @Test("An unrefreshed cache is an empty log, not an error")
    func emptyCacheIsEmptyLog() async throws {
        let database = try IronroadDatabase.inMemory()
        let log = try await SQLiteCollectionLogStore(database: database)
            .collectionLog(for: .owner)
        #expect(log.total == 0)
        #expect(log.filled == 0)
        #expect(log.customTemplatesExcluded == 0)
        #expect(group(log, CollectionLog.otherGroupKey) == nil)
        #expect(log.groups.count == Skill.allCases.filter { $0.category == .lifting }.count)
    }
}
