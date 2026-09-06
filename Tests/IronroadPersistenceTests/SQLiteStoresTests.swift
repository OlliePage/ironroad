import IronroadCore
import IronroadServer
import Foundation
import GRDB
import Testing

@testable import IronroadPersistence

private let storeDate = Date(timeIntervalSince1970: 1_700_000_000)

@Suite("SQLite stores")
struct SQLiteStoresTests {
    @Test("Rolling bests round-trip and overwrite")
    func rollingBestsRoundTrip() async throws {
        let store = SQLiteRollingBestStore(database: try IronroadDatabase.inMemory())
        try await store.save([
            "bench": .init(peak: 120, referenceValue: 118, lastObservation: storeDate)
        ], for: .owner)
        try await store.save([
            "bench": .init(peak: 125, referenceValue: 125, lastObservation: storeDate)
        ], for: .owner)

        let best = try #require(try await store.bests(forExerciseIDs: ["bench"], for: .owner)["bench"])
        #expect(best.peak == 125)
        #expect(best.referenceValue == 125)
        #expect(best.lastObservation == storeDate)
    }

    @Test("XP totals accumulate in fixed skill order")
    func xpAccumulates() async throws {
        let store = SQLiteSkillXPStore(database: try IronroadDatabase.inMemory())
        try await store.append(
            workoutID: "w1",
            xpBySkill: [.chest: 1_000, .triceps: 330],
            kind: .earned,
            occurredAt: storeDate,
            for: .owner
        )
        try await store.append(
            workoutID: "w2",
            xpBySkill: [.chest: 500],
            kind: .earned,
            occurredAt: storeDate,
            for: .owner
        )

        let totals = try await store.totals(for: .owner)
        #expect(totals.map(\.skill) == Skill.allCases)
        #expect(totals.first { $0.skill == .chest }?.earned == 1_500)
        #expect(totals.first { $0.skill == .triceps }?.earned == 330)
    }

    @Test("A disjoint-skill retry is rejected by the award marker")
    func disjointDuplicateIsRejected() async throws {
        let store = SQLiteSkillXPStore(database: try IronroadDatabase.inMemory())
        try await store.append(
            workoutID: "w1",
            xpBySkill: [.chest: 100],
            kind: .earned,
            occurredAt: storeDate,
            for: .owner
        )

        await #expect(throws: DuplicateXPAppend.self) {
            try await store.append(
                workoutID: "w1",
                xpBySkill: [.back: 999],
                kind: .earned,
                occurredAt: storeDate,
            for: .owner
            )
        }
        #expect(try await store.totals(for: .owner).first { $0.skill == .back }?.earned == 0)
    }

    @Test("An empty append is recorded and rejects a retry")
    func emptyAppendIsRecorded() async throws {
        let store = SQLiteSkillXPStore(database: try IronroadDatabase.inMemory())
        try await store.append(
            workoutID: "w1",
            xpBySkill: [:],
            kind: .earned,
            occurredAt: storeDate,
            for: .owner
        )

        await #expect(throws: DuplicateXPAppend.self) {
            try await store.append(
                workoutID: "w1",
                xpBySkill: [.chest: 100],
                kind: .earned,
                occurredAt: storeDate,
            for: .owner
            )
        }
    }

    @Test("Earned and granted awards remain distinct")
    func kindsAreDistinct() async throws {
        let store = SQLiteSkillXPStore(database: try IronroadDatabase.inMemory())
        try await store.append(
            workoutID: "w1",
            xpBySkill: [.quads: 100],
            kind: .earned,
            occurredAt: storeDate,
            for: .owner
        )
        try await store.append(
            workoutID: "w1",
            xpBySkill: [.quads: 50],
            kind: .granted,
            occurredAt: storeDate,
            for: .owner
        )

        let quads = try #require(try await store.totals(for: .owner).first { $0.skill == .quads })
        #expect(quads.earned == 100)
        #expect(quads.granted == 50)
    }

    @Test("Invalid XP is rejected before claiming the award")
    func invalidXPIsRejected() async throws {
        let store = SQLiteSkillXPStore(database: try IronroadDatabase.inMemory())
        await #expect(throws: InvalidXPAppend.self) {
            try await store.append(
                workoutID: "w1",
                xpBySkill: [.chest: -.infinity],
                kind: .earned,
                occurredAt: storeDate,
            for: .owner
            )
        }

        // The invalid attempt did not consume the immutable award key.
        try await store.append(
            workoutID: "w1",
            xpBySkill: [.chest: 100],
            kind: .earned,
            occurredAt: storeDate,
            for: .owner
        )
    }

    @Test("XP survives reopening the database")
    func xpPersists() async throws {
        let path = NSTemporaryDirectory() + "xp-\(UUID().uuidString).sqlite"
        defer { try? FileManager.default.removeItem(atPath: path) }

        let first = SQLiteSkillXPStore(database: try IronroadDatabase(path: path))
        try await first.append(
            workoutID: "w1",
            xpBySkill: [.chest: 1_000],
            kind: .earned,
            occurredAt: storeDate,
            for: .owner
        )

        let second = SQLiteSkillXPStore(database: try IronroadDatabase(path: path))
        #expect(try await second.totals(for: .owner).first { $0.skill == .chest }?.earned == 1_000)
    }

    @Test("Atomic score commit cannot move bests on a duplicate")
    func scoreCommitIsAtomic() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database, user: .owner)
        try await store.commit(
            workoutID: "w1",
            xpBySkill: [.chest: 100],
            kind: .earned,
            occurredAt: storeDate,
            rollingBests: [
                "bench": .init(peak: 120, referenceValue: 120, lastObservation: storeDate)
            ]
        )

        await #expect(throws: DuplicateXPAppend.self) {
            try await store.commit(
                workoutID: "w1",
                xpBySkill: [.back: 999],
                kind: .earned,
                occurredAt: storeDate,
                rollingBests: [
                    "bench": .init(peak: 999, referenceValue: 999, lastObservation: storeDate)
                ]
            )
        }

        let best = try #require(try await store.bests(forExerciseIDs: ["bench"])["bench"])
        #expect(best.peak == 120)
        let totals = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        #expect(totals.first { $0.skill == .back }?.earned == 0)
    }

    @Test("An invalid Energy debit is rejected before the award key is claimed")
    func invalidEnergyDebitDoesNotConsumeAward() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database, user: .owner)
        let validDebit = RecoveryEnergyWorkoutDebit(
            workoutID: "w-energy",
            startedAt: storeDate.addingTimeInterval(-3_600),
            occurredAt: storeDate,
            title: "Mobility",
            cost: 20,
            formulaVersion: 1
        )
        let workout = WorkoutDetailPayload(
            id: "w-energy",
            title: "Mobility",
            startedAt: storeDate.addingTimeInterval(-3_600),
            endedAt: storeDate,
            attributions: [],
            exercises: [],
            detailsAvailable: true,
            detailMessage: nil,
            recoveryEnergyDebit: validDebit
        )

        await #expect(
            throws: SQLiteRecoveryEnergyWorkoutDebitError.invalidTitle
        ) {
            try await store.commit(
                workoutID: "w-energy",
                xpBySkill: [:],
                kind: .earned,
                occurredAt: storeDate,
                rollingBests: [:],
                workout: workout,
                recoveryEnergyDebit: RecoveryEnergyWorkoutDebit(
                    workoutID: "w-energy",
                    startedAt: storeDate.addingTimeInterval(-3_600),
                    occurredAt: storeDate,
                    title: "Different title",
                    cost: 20,
                    formulaVersion: 1
                )
            )
        }

        try await store.commit(
            workoutID: "w-energy",
            xpBySkill: [:],
            kind: .earned,
            occurredAt: storeDate,
            rollingBests: [:],
            workout: workout
        )
        let page = try await SQLiteRecoveryEnergyWorkoutDebitStore(
            database: database
        ).debits(after: 0, limit: 50, for: .owner)
        #expect(page.debits.map(\.debit) == [validDebit])
    }

    @Test("A failure after event-shell insertion rolls the entire initial score back")
    func testEventShellFailureRollsBackEntireInitialScore() async throws {
        let path = NSTemporaryDirectory() + "event-shell-rollback-\(UUID().uuidString).sqlite"
        defer { try? FileManager.default.removeItem(atPath: path) }
        let occurredAt = Date(timeIntervalSince1970: 1_788_270_000)
        let workout = Self.workoutWithEnergy(id: "event-shell-rollback", at: occurredAt)
        let drop = WorkoutEquipmentDrop(
            itemID: .ironboundBarbell,
            slot: .weapon,
            baseWorkoutXP: 100,
            roll: 0,
            chance: WorkoutDropTable.ironboundBarbellChance(baseWorkoutXP: 100),
            acquiredAt: occurredAt
        )
        let firstDatabase = try IronroadDatabase(path: path)
        let failingStore = SQLiteWorkoutScoreStore(
            database: firstDatabase,
            now: { Date(timeIntervalSince1970: 1_788_270_100) },
            user: .owner,
            eventIDGenerator: { "evt_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" },
            initialScoreFailpoint: .afterEventShell
        )

        await #expect(throws: SQLiteInitialScoreInjectedFailure.afterEventShell) {
            try await failingStore.commit(
                workoutID: workout.id,
                xpBySkill: [.chest: 100],
                kind: .earned,
                occurredAt: occurredAt,
                rollingBests: [
                    "bench": .init(
                        peak: 120,
                        referenceValue: 120,
                        lastObservation: occurredAt
                    )
                ],
                workout: workout,
                recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
                equipmentDrop: drop
            )
        }

        let reopened = try IronroadDatabase(path: path)
        try await reopened.writer.read { db in
            for table in [
                "xp_award", "xp_event", "workout_log", "rolling_best",
                "recovery_energy_workout_debit", "recovery_energy_xp_outcome",
                "equipment_drop", "game_event"
            ] {
                let count = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table)")
                #expect(count == 0)
            }
        }

        let retryStore = SQLiteWorkoutScoreStore(
            database: reopened,
            now: { Date(timeIntervalSince1970: 1_788_270_100) },
            user: .owner,
            eventIDGenerator: { "evt_cccccccccccccccccccccccccccccccc" }
        )
        try await retryStore.commit(
            workoutID: workout.id,
            xpBySkill: [.chest: 100],
            kind: .earned,
            occurredAt: occurredAt,
            rollingBests: [
                "bench": .init(
                    peak: 120,
                    referenceValue: 120,
                    lastObservation: occurredAt
                )
            ],
            workout: workout,
            recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
            equipmentDrop: drop
        )
        try await reopened.writer.read { db in
            for table in [
                "xp_award", "xp_event", "workout_log", "rolling_best",
                "recovery_energy_workout_debit", "recovery_energy_xp_outcome",
                "equipment_drop", "game_event"
            ] {
                let count = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table)")
                #expect(count == 1)
            }
            let eventID = try String.fetchOne(
                db,
                sql: "SELECT event_id FROM game_event"
            )
            #expect(eventID == "evt_cccccccccccccccccccccccccccccccc")
        }
    }

    @Test("commit stamps workout_log.scoring_version with the version passed, not the column's SQL default")
    func commitStampsTheCurrentVersion() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database, user: .owner)
        let workout = Self.workoutWithEnergy(id: "w-version", at: storeDate)

        // Deliberately v2, not `ScoringVersion.current.id` (v1): v1's id
        // happens to equal `workout_log.scoring_version`'s own SQL
        // `DEFAULT 1`, so a test that passed v1 could pass even if the
        // Swift call site never bound the column at all. v2 cannot.
        _ = try await store.commit(
            workoutID: workout.id,
            xpBySkill: [.chest: 100],
            kind: .earned,
            occurredAt: storeDate,
            rollingBests: [:],
            workout: workout,
            recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
            equipmentDrop: nil,
            petRolls: [:],
            sessionDrops: [],
            clueScrollRoll: nil,
            clueScrollChance: nil,
            scoringVersion: ScoringVersion.v2.id,
            attribution: [:],
            unitRolls: []
        )

        let storedVersion = try await database.writer.read { db in
            try Int.fetchOne(
                db,
                sql: "SELECT scoring_version FROM workout_log WHERE workout_id = ?",
                arguments: [workout.id]
            )
        }
        #expect(storedVersion == ScoringVersion.v2.id)
    }

    @Test("commit writes one workout_exercise_attribution row per exercise-skill share, and nine session_drop_roll rows in entry order")
    func commitWritesAttributionAndRolls() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database, user: .owner)
        let workout = Self.workoutWithTwoExercises(id: "w-attribution", at: storeDate)
        // Absolute shares, exactly as the adapter computes them — primary
        // 1.0, each secondary 0.33 *on top*, summing above 1 rather than to
        // it (ruling, 2026-09-07): a bench press tagged chest (primary) and
        // triceps (secondary) pays 100% + 33% of the set's base XP, not a
        // 67%/33% split of it.
        let attribution: [Int: [Skill: Double]] = [
            0: [.chest: 1.0, .triceps: 0.33],
            1: [.quads: 1.0]
        ]
        // Nine distinct, easily-distinguished unit rolls: the seven
        // `SessionDropTable.default.entries` rolls, the fragment pick, then
        // the clue-scroll roll, in that fixed order.
        let unitRolls: [Double] = (0..<9).map { Double($0) / 10 }

        _ = try await store.commit(
            workoutID: workout.id,
            xpBySkill: [.chest: 167, .triceps: 33, .quads: 200],
            kind: .earned,
            occurredAt: storeDate,
            rollingBests: [:],
            workout: workout,
            recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
            equipmentDrop: nil,
            petRolls: [:],
            sessionDrops: [],
            clueScrollRoll: nil,
            clueScrollChance: nil,
            scoringVersion: ScoringVersion.current.id,
            attribution: attribution,
            unitRolls: unitRolls
        )

        let attributionRows = try await database.writer.read { db in
            try Row.fetchAll(
                db,
                sql: """
                    SELECT exercise_index, skill, share
                    FROM workout_exercise_attribution
                    WHERE workout_id = ?
                    ORDER BY exercise_index, skill
                    """,
                arguments: [workout.id]
            )
        }
        #expect(attributionRows.count == 3)
        let byExerciseAndSkill: [String: Double] = Dictionary(
            uniqueKeysWithValues: attributionRows.map {
                (
                    "\($0["exercise_index"] as Int)-\($0["skill"] as String)",
                    $0["share"] as Double
                )
            }
        )
        #expect(byExerciseAndSkill["0-chest"] == 1.0)
        #expect(byExerciseAndSkill["0-triceps"] == 0.33)
        #expect(byExerciseAndSkill["1-quads"] == 1.0)

        let rollRows = try await database.writer.read { db in
            try Row.fetchAll(
                db,
                sql: """
                    SELECT entry_index, roll FROM session_drop_roll
                    WHERE workout_id = ? ORDER BY entry_index
                    """,
                arguments: [workout.id]
            )
        }
        #expect(rollRows.map { $0["entry_index"] as Int } == Array(0..<9))
        #expect(rollRows.map { $0["roll"] as Double } == unitRolls)
    }

    private static func workoutWithTwoExercises(id: String, at occurredAt: Date) -> WorkoutDetailPayload {
        let debit = RecoveryEnergyWorkoutDebit(
            workoutID: id,
            startedAt: occurredAt.addingTimeInterval(-3_600),
            occurredAt: occurredAt,
            title: "Push Day",
            cost: 20,
            formulaVersion: 1
        )
        return WorkoutDetailPayload(
            id: id,
            title: "Push Day",
            startedAt: debit.startedAt,
            endedAt: occurredAt,
            attributions: [
                .init(skill: .chest, xp: 167),
                .init(skill: .triceps, xp: 33),
                .init(skill: .quads, xp: 200)
            ],
            exercises: [
                .init(
                    index: 0,
                    title: "Bench Press",
                    templateID: "bench",
                    sets: [.init(
                        index: 0,
                        type: "normal",
                        weightKilograms: 100,
                        repetitions: 5,
                        distanceMetres: nil,
                        durationSeconds: nil,
                        rpe: nil,
                        attributions: [
                            .init(skill: .chest, xp: 167),
                            .init(skill: .triceps, xp: 33)
                        ],
                        isScored: true,
                        message: nil
                    )]
                ),
                .init(
                    index: 1,
                    title: "Leg Press",
                    templateID: "leg-press",
                    sets: [.init(
                        index: 0,
                        type: "normal",
                        weightKilograms: 150,
                        repetitions: 8,
                        distanceMetres: nil,
                        durationSeconds: nil,
                        rpe: nil,
                        attributions: [.init(skill: .quads, xp: 200)],
                        isScored: true,
                        message: nil
                    )]
                )
            ],
            detailsAvailable: true,
            detailMessage: nil,
            recoveryEnergyDebit: debit
        )
    }

    private static func workoutWithEnergy(id: String, at occurredAt: Date) -> WorkoutDetailPayload {
        let debit = RecoveryEnergyWorkoutDebit(
            workoutID: id,
            startedAt: occurredAt.addingTimeInterval(-3_600),
            occurredAt: occurredAt,
            title: "Chest Day",
            cost: 20,
            formulaVersion: 1
        )
        return WorkoutDetailPayload(
            id: id,
            title: "Chest Day",
            startedAt: debit.startedAt,
            endedAt: occurredAt,
            attributions: [.init(skill: .chest, xp: 100)],
            exercises: [.init(
                index: 0,
                title: "Bench Press",
                templateID: "bench",
                sets: [.init(
                    index: 0,
                    type: "normal",
                    weightKilograms: 100,
                    repetitions: 5,
                    distanceMetres: nil,
                    durationSeconds: nil,
                    rpe: nil,
                    attributions: [.init(skill: .chest, xp: 100)],
                    isScored: true,
                    message: nil
                )]
            )],
            detailsAvailable: true,
            detailMessage: nil,
            recoveryEnergyDebit: debit
        )
    }

    @Test("v23's migration backfills workout_exercise_attribution from workout_set_xp's own ratios")
    func migrationBackfillsAttributionFromSetXP() throws {
        // A pre-v23 shape, seeded by inserting `workout_set_xp` rows
        // directly through SQL a v22 schema would accept — `IronroadDatabase
        // .inMemory()` always migrates to head on open, so this is the only
        // way to exercise the real migration's backfill rather than a
        // second, hand-rolled implementation of the same arithmetic.
        let queue = try DatabaseQueue()
        let migrator = IronroadDatabase.migrator
        try migrator.migrate(queue, upTo: "v22-journey-gather")

        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO xp_award (workout_id, kind, occurred_at, user_id)
                VALUES ('legacy-attr', 'earned', 100, 'owner')
                """)
            try db.execute(sql: """
                INSERT INTO workout_log
                    (workout_id, title, started_at, ended_at, user_id)
                VALUES ('legacy-attr', 'Push Day', 40, 100, 'owner')
                """)
            try db.execute(sql: """
                INSERT INTO workout_exercise
                    (workout_id, exercise_index, title, template_id, user_id)
                VALUES
                    ('legacy-attr', 0, 'Squat', 'squat', 'owner'),
                    ('legacy-attr', 1, 'Bench Press', 'bench', 'owner'),
                    ('legacy-attr', 2, 'Static Hold', 'hold', 'owner')
                """)
            try db.execute(sql: """
                INSERT INTO workout_set (
                    workout_id, exercise_index, set_index, set_type,
                    weight_kg, repetitions, is_scored, message, user_id
                ) VALUES
                    ('legacy-attr', 0, 0, 'normal', 140, 5, 1, NULL, 'owner'),
                    ('legacy-attr', 1, 0, 'normal', 0, 0, 0, 'unscored', 'owner'),
                    ('legacy-attr', 1, 1, 'normal', 100, 5, 1, NULL, 'owner'),
                    ('legacy-attr', 2, 0, 'normal', 0, 0, 0, 'unscored', 'owner')
                """)
            // Exercise 0 has one scored set, one skill: share 1.0.
            // Exercise 1's set 0 sums to zero (unscored) and must be
            // skipped in favour of the lowest set that sums positive — set
            // 1, chest (the primary, its raw share always 1.0, so its XP is
            // always the set's base) 100 and triceps (a secondary, raw
            // share 0.33) 33 = 33% of that same base — giving chest share
            // exactly 1.0 (its own XP over the set's max, itself) and
            // triceps share exactly 0.33 (33 / 100), **not** 33 / (100+33):
            // shares are absolute, not fractions of the set's total XP —
            // ruling, 2026-09-07.
            // Exercise 2 has no `workout_set_xp` rows at all: no scored
            // set, so it must get no attribution rows.
            try db.execute(sql: """
                INSERT INTO workout_set_xp (
                    workout_id, exercise_index, set_index, skill, xp, user_id
                ) VALUES
                    ('legacy-attr', 0, 0, 'quads', 120, 'owner'),
                    ('legacy-attr', 1, 0, 'chest', 0, 'owner'),
                    ('legacy-attr', 1, 1, 'chest', 100, 'owner'),
                    ('legacy-attr', 1, 1, 'triceps', 33, 'owner')
                """)
        }

        try migrator.migrate(queue)

        let rows = try queue.read { db in
            try Row.fetchAll(
                db,
                sql: """
                    SELECT exercise_index, skill, share
                    FROM workout_exercise_attribution
                    WHERE workout_id = 'legacy-attr'
                    ORDER BY exercise_index, skill
                    """
            )
        }
        let byExerciseAndSkill: [String: Double] = Dictionary(
            uniqueKeysWithValues: rows.map {
                (
                    "\($0["exercise_index"] as Int)-\($0["skill"] as String)",
                    $0["share"] as Double
                )
            }
        )

        #expect(rows.count == 3)
        #expect(byExerciseAndSkill["0-quads"] == 1.0)
        #expect(byExerciseAndSkill["1-chest"] == 1.0)
        #expect(abs((byExerciseAndSkill["1-triceps"] ?? -1) - 0.33) < 0.001)
        #expect(rows.allSatisfy { ($0["exercise_index"] as Int) != 2 })
    }
}
