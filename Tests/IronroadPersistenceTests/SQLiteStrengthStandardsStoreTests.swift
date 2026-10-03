import IronroadCore
import IronroadServer
import Foundation
import GRDB
import Testing

@testable import IronroadPersistence

private let day: Double = 86_400
private let firstDay = Date(timeIntervalSince1970: 1_788_000_000)

/// A fixed reading for every date, standing in for `ConfiguredBodyMass`
/// without threading `ServerConfiguration` into these tests.
private struct FixedBodyMass: BodyMassProviding {
    let kilograms: Double
    func bodyMass(on date: Date, for user: UserID) -> BodyMassReading? {
        BodyMassReading(kilograms: kilograms, measuredAt: nil, source: .configured)
    }
}

/// A different reading per date, so a test can prove the store looks body
/// mass up by the set's own date rather than always resolving one value.
private struct DateKeyedBodyMass: BodyMassProviding {
    let readings: [Date: BodyMassReading]
    func bodyMass(on date: Date, for user: UserID) -> BodyMassReading? {
        readings[date]
    }
}

/// Seeds the template cache the way a wholesale refresh leaves it, following
/// `SQLiteCollectionLogStoreTests`'s precedent but with a controllable type.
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
/// commit leaves it, for one account — copied from
/// `SQLiteCollectionLogStoreTests`.
private func seedWorkout(
    _ database: IronroadDatabase,
    id: String,
    endedAt: Date,
    exercises: [(templateID: String?, sets: [(weight: Double?, repetitions: Double?, setType: String)])],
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
                        VALUES (?, ?, ?, ?, ?, ?, 1, ?)
                        """,
                    arguments: [
                        id, exerciseIndex, setIndex, set.setType,
                        set.weight, set.repetitions, user.rawValue
                    ]
                )
            }
        }
    }
}

private func standard(
    _ payload: StrengthStandardsPayload, _ id: String
) -> StrengthStandardPayload? {
    payload.standards.first { $0.id == id }
}

@Suite("SQLite strength standards store")
struct SQLiteStrengthStandardsStoreTests {

    @Test("A bench at 1.0x body mass is achieved on the day of the qualifying lift")
    func benchAtBodyMassIsAchieved() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [
            ("bench", "Bench Press (Barbell)", "weight_reps", "chest", false)
        ])
        try await seedWorkout(
            database, id: "w1", endedAt: firstDay,
            exercises: [("bench", [(80, 5, "normal")])]
        )

        let store = SQLiteStrengthStandardsStore(
            database: database, bodyMass: FixedBodyMass(kilograms: 80)
        )
        let payload = try await store.strengthStandards(for: .owner)
        let bench = try #require(standard(payload, "bench-press"))

        #expect(bench.achieved)
        #expect(bench.achievedAt == firstDay)
        #expect(bench.qualifyingLift?.workoutID == "w1")
        #expect(bench.qualifyingLift?.templateID == "bench")
        #expect(bench.bodyMassSource == "configured")
        #expect(bench.matchedTemplateIDs == ["bench"])
        #expect(payload.achieved == 1)
    }

    @Test("Body mass is looked up by each set's own date")
    func bodyMassLookedUpByDate() async throws {
        let database = try IronroadDatabase.inMemory()
        let laterDay = firstDay.addingTimeInterval(30 * day)
        try await seedLibrary(database, [
            ("bench", "Bench Press (Barbell)", "weight_reps", "chest", false)
        ])
        // 70kg e1RM: qualifies against the earlier, lighter 70kg reading but
        // would fail against the later, heavier 90kg reading.
        try await seedWorkout(
            database, id: "w1", endedAt: firstDay,
            exercises: [("bench", [(70, 5, "normal")])]
        )

        let store = SQLiteStrengthStandardsStore(
            database: database,
            bodyMass: DateKeyedBodyMass(readings: [
                firstDay: BodyMassReading(kilograms: 70, measuredAt: nil, source: .configured),
                laterDay: BodyMassReading(kilograms: 90, measuredAt: nil, source: .configured)
            ])
        )
        let payload = try await store.strengthStandards(for: .owner)
        let bench = try #require(standard(payload, "bench-press"))

        #expect(bench.achieved)
        #expect(bench.qualifyingLift?.bodyMassKilograms == 70)
    }

    @Test("Only matched templates are counted; a non-barbell variant scores nothing")
    func onlyMatchedTemplatesCount() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [
            ("bench", "Bench Press (Barbell)", "weight_reps", "chest", false),
            ("incline", "Incline Bench Press (Barbell)", "weight_reps", "chest", false),
            ("squat", "Squat (Barbell)", "weight_reps", "quadriceps", false)
        ])
        try await seedWorkout(
            database, id: "w1", endedAt: firstDay,
            exercises: [("incline", [(200, 5, "normal")])]
        )

        let store = SQLiteStrengthStandardsStore(
            database: database, bodyMass: FixedBodyMass(kilograms: 50)
        )
        let payload = try await store.strengthStandards(for: .owner)
        let bench = try #require(standard(payload, "bench-press"))
        let squat = try #require(standard(payload, "squat"))

        #expect(bench.achieved == false)
        #expect(bench.matchedTemplateIDs == ["bench"])
        #expect(squat.matchedTemplateIDs == ["squat"])
    }

    @Test("Ten strict pull-ups is achieved by a bodyweight set, never a weighted one")
    func pullUpAchievedByBodyweightSet() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [
            ("pullup", "Pull Up", "bodyweight_reps", "lats", false)
        ])
        try await seedWorkout(
            database, id: "w1", endedAt: firstDay,
            exercises: [("pullup", [(nil, 10, "normal")])]
        )

        let store = SQLiteStrengthStandardsStore(
            database: database, bodyMass: FixedBodyMass(kilograms: 80)
        )
        let payload = try await store.strengthStandards(for: .owner)
        let pullUp = try #require(standard(payload, "pull-up"))

        #expect(pullUp.achieved)
        #expect(pullUp.qualifyingLift?.estimatedOneRepMaxKilograms == nil)
        #expect(pullUp.bodyMassSource == nil)
    }

    @Test("Another account's history does not achieve this account's standards")
    func historyIsScopedByAccount() async throws {
        let database = try IronroadDatabase.inMemory()
        let second = try UserID("second")
        try await seedLibrary(database, [
            ("bench", "Bench Press (Barbell)", "weight_reps", "chest", false)
        ])
        try await seedWorkout(
            database, id: "theirs", endedAt: firstDay,
            exercises: [("bench", [(80, 5, "normal")])], user: second
        )

        let store = SQLiteStrengthStandardsStore(
            database: database, bodyMass: FixedBodyMass(kilograms: 80)
        )
        let owner = try await store.strengthStandards(for: .owner)
        let theirs = try await store.strengthStandards(for: second)

        #expect(standard(owner, "bench-press")?.achieved == false)
        #expect(standard(theirs, "bench-press")?.achieved == true)
    }

    @Test("A warm-up set of ten pull-ups read from storage does not achieve the standard")
    func warmupSetFromStorageDoesNotAchieve() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [
            ("pullup", "Pull Up", "bodyweight_reps", "lats", false)
        ])
        try await seedWorkout(
            database, id: "w1", endedAt: firstDay,
            exercises: [("pullup", [(nil, 10, "warmup")])]
        )

        let store = SQLiteStrengthStandardsStore(
            database: database, bodyMass: FixedBodyMass(kilograms: 80)
        )
        let payload = try await store.strengthStandards(for: .owner)

        #expect(standard(payload, "pull-up")?.achieved == false)
    }

    @Test("An unrecognised set type read from storage does not achieve the standard")
    func unrecognisedSetTypeFromStorageDoesNotAchieve() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [
            ("pullup", "Pull Up", "bodyweight_reps", "lats", false)
        ])
        try await seedWorkout(
            database, id: "w1", endedAt: firstDay,
            exercises: [("pullup", [(nil, 10, "myorep")])]
        )

        let store = SQLiteStrengthStandardsStore(
            database: database, bodyMass: FixedBodyMass(kilograms: 80)
        )
        let payload = try await store.strengthStandards(for: .owner)

        #expect(standard(payload, "pull-up")?.achieved == false)
    }

    @Test("A dropset read from storage achieves the standard")
    func dropsetFromStorageAchieves() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [
            ("pullup", "Pull Up", "bodyweight_reps", "lats", false)
        ])
        try await seedWorkout(
            database, id: "w1", endedAt: firstDay,
            exercises: [("pullup", [(nil, 10, "dropset")])]
        )

        let store = SQLiteStrengthStandardsStore(
            database: database, bodyMass: FixedBodyMass(kilograms: 80)
        )
        let payload = try await store.strengthStandards(for: .owner)

        #expect(standard(payload, "pull-up")?.achieved == true)
    }

    @Test("An unrefreshed cache yields five unachieved standards with no matched templates")
    func emptyCacheIsFiveUnachievedStandards() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteStrengthStandardsStore(
            database: database, bodyMass: FixedBodyMass(kilograms: 80)
        )

        let payload = try await store.strengthStandards(for: .owner)

        #expect(payload.standards.count == 5)
        #expect(payload.achieved == 0)
        for entry in payload.standards {
            #expect(entry.achieved == false)
            #expect(entry.matchedTemplateIDs.isEmpty)
            #expect(entry.progress == 0)
        }
    }

    @Test("Dumbbell bench sets are counted as excluded, never assessed (audit F48)")
    func dumbbellBenchSetsAreReportedAsExcluded() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedLibrary(database, [
            ("bench", "Bench Press (Barbell)", "weight_reps", "chest", false),
            ("db-bench", "Bench Press (Dumbbell)", "weight_reps", "chest", false)
        ])
        try await seedWorkout(
            database, id: "w1", endedAt: firstDay,
            exercises: [("db-bench", [(30, 8, "warmup"), (40, 8, "normal"), (40, 6, "failure")])]
        )

        let store = SQLiteStrengthStandardsStore(
            database: database, bodyMass: FixedBodyMass(kilograms: 80)
        )
        let payload = try await store.strengthStandards(for: .owner)
        let bench = try #require(standard(payload, "bench-press"))

        #expect(bench.bestLift == nil)
        #expect(!bench.achieved)
        #expect(bench.matchedTemplateIDs == ["bench"])
        #expect(bench.excludedSetCount == 2)
        #expect(bench.exclusionReason == "barbellOnly")
        #expect(bench.exclusionText != nil)
        // The other standards saw nothing of their own movement.
        #expect(standard(payload, "squat")?.excludedSetCount == 0)
        #expect(standard(payload, "pull-up")?.excludedSetCount == nil)
    }
}
