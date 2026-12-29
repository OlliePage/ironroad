import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

/// `SQLiteProjectionStore`: the materialiser that turns `Projection.replay`'s
/// pure fold into the rows every read path trusts, rewriting only from an
/// anchor forward, in one transaction (Decision 4 of
/// `.superpowers/sdd/2026-09-07-scoring-version-and-projection`).
///
/// `worldStateNeverReplays` is the contract every later card checks itself
/// against: `journey_spend`, `journey_node_event`, `journey_gather`, `journey_region`, `fight`,
/// `bag_item`, `worn_gear_record`, `pile_item`, `shop_transaction`,
/// `kinetics_ledger`, `skill_pet` and an opened `session_drop` never move.
/// `replayReproducesIngestExactly` is the other load-bearing test: if the fold
/// and the materialiser disagree about what a column stores, this is where it
/// shows up.
@Suite("SQLiteProjectionStore")
struct SQLiteProjectionStoreTests {

    // MARK: - Fixture building

    /// One exercise, scored for real through `LiftingXP.calculate` with the
    /// given constants — never a hand-typed number — so both what ingest
    /// writes and what the fold later recomputes come from the identical
    /// formula and inputs, and a mismatch between them is a real bug rather
    /// than an arithmetic slip in the fixture.
    private struct Fixture {
        let workout: WorkoutDetailPayload
        let xpBySkill: [Skill: Double]
        let rollingBests: [String: LiftingXP.RollingBest]
        let attributionByExerciseIndex: [Int: [Skill: Double]]
    }

    private static func buildFixture(
        workoutID: String,
        occurredAt: Date,
        exerciseTemplateID: String,
        exerciseTitle: String,
        sets: [(weightKilograms: Double, repetitions: Double)],
        attribution: [Skill: Double],
        priorBest: LiftingXP.RollingBest?,
        constants: LiftingXP.Constants
    ) throws -> Fixture {
        let liftingSets = sets.map {
            LiftingXP.Set(weightKilograms: $0.weightKilograms, repetitions: $0.repetitions, kind: .normal)
        }
        let liftingAttribution = attribution.map { LiftingXP.Attribution(skill: $0.key, share: $0.value) }
        let exercise = LiftingXP.Exercise(
            id: exerciseTemplateID, sets: liftingSets, attribution: liftingAttribution, rollingBest: priorBest
        )
        let result = try LiftingXP.calculate(exercises: [exercise], at: occurredAt, constants: constants)

        let setPayloads: [WorkoutSetPayload] = sets.indices.map { index in
            let setResult = result.setResults[index]
            let attributions = Skill.allCases.compactMap { skill in
                setResult.xpBySkill[skill].map { WorkoutXPAttributionPayload(skill: skill, xp: $0) }
            }
            return WorkoutSetPayload(
                index: index,
                type: "normal",
                weightKilograms: sets[index].weightKilograms,
                repetitions: sets[index].repetitions,
                distanceMetres: nil,
                durationSeconds: nil,
                rpe: nil,
                attributions: attributions,
                isScored: true,
                message: nil
            )
        }
        let exercisePayload = WorkoutExercisePayload(
            index: 0, title: exerciseTitle, templateID: exerciseTemplateID, sets: setPayloads
        )
        let workoutAttributions = Skill.allCases.compactMap { skill in
            result.xpBySkill[skill].map { WorkoutXPAttributionPayload(skill: skill, xp: $0) }
        }
        let debit = RecoveryEnergyWorkoutDebit(
            workoutID: workoutID,
            startedAt: occurredAt.addingTimeInterval(-3_600),
            occurredAt: occurredAt,
            title: "Workout",
            cost: 20,
            formulaVersion: 1
        )
        let workout = WorkoutDetailPayload(
            id: workoutID,
            title: "Workout",
            startedAt: debit.startedAt,
            endedAt: occurredAt,
            attributions: workoutAttributions,
            exercises: [exercisePayload],
            detailsAvailable: true,
            detailMessage: nil,
            recoveryEnergyDebit: debit
        )
        return Fixture(
            workout: workout,
            xpBySkill: result.xpBySkill,
            rollingBests: result.rollingBestsByExerciseID,
            attributionByExerciseIndex: [0: attribution]
        )
    }

    /// Commits `fixture` through the full production overload
    /// (`v23-scoring-version`), writing real `workout_exercise_attribution`
    /// rows so the entry is ordinary and recomputable, not frozen.
    private static func commit(
        _ fixture: Fixture,
        scoringVersion: Int,
        scoreStore: SQLiteWorkoutScoreStore
    ) async throws {
        _ = try await scoreStore.commit(
            workoutID: fixture.workout.id,
            xpBySkill: fixture.xpBySkill,
            kind: .earned,
            occurredAt: fixture.workout.endedAt,
            rollingBests: fixture.rollingBests,
            workout: fixture.workout,
            recoveryEnergyDebit: try #require(fixture.workout.recoveryEnergyDebit),
            equipmentDrops: [],
            petRolls: [:],
            sessionDrops: [],
            clueScrollRoll: nil,
            clueScrollChance: nil,
            scoringVersion: scoringVersion,
            attribution: fixture.attributionByExerciseIndex,
            unitRolls: []
        )
        // This fixture explicitly supplies weight_reps adaptation; it is not
        // a migration inference from a positive display weight. Unknown
        // legacy context has a separate refusal regression below.
        let input = WorkoutScoringInput(bodyMassAtIngestKilograms: 80, exercises: fixture.workout.exercises.map { exercise in
            .init(sourceExerciseIndex: exercise.index, exerciseType: "weight_reps", sets: exercise.sets.map {
                .init(sourceSetIndex: $0.index, effectiveLoadAtIngest: $0.weightKilograms)
            }, modifiersBySkill: [:])
        })
        let json = String(decoding: try JSONEncoder().encode(input), as: UTF8.self)
        try await scoreStore.database.writer.write { db in
            try db.execute(sql: "INSERT INTO workout_scoring_input (user_id, workout_id, input_json) SELECT user_id, workout_id, ? FROM workout_log WHERE workout_id = ?", arguments: [json, fixture.workout.id])
        }
    }

    /// Resolves a workout's pending Energy outcome (written automatically by
    /// the full commit overload) to `applied` with a chosen rational
    /// multiplier — a direct SQL write standing in for
    /// `SQLiteRecoveryEnergyXPStore.apply`'s much longer attestation flow,
    /// legitimate here because this suite is testing the projection store,
    /// not the Energy subsystem. Every column the outcome row's own `applied`
    /// CHECK branch requires is filled in, not only `status` and the
    /// multiplier.
    private static func resolveEnergyApplied(
        workoutID: String,
        numerator: Int,
        denominator: Int,
        at date: Date,
        database: IronroadDatabase
    ) async throws {
        try await database.writer.write { db in
            try db.execute(
                sql: """
                    UPDATE recovery_energy_xp_outcome
                    SET status = 'applied',
                        pre_workout_balance = 100,
                        tier = 'freshLegs',
                        multiplier_numerator = ?,
                        multiplier_denominator = ?,
                        energy_rules_version = 1,
                        store_instance_id = 'test-store',
                        ledger_revision = 1,
                        workout_cursor = 1,
                        computed_at = ?,
                        evidence_status = 'complete',
                        finalized_at = ?
                    WHERE workout_id = ?
                    """,
                arguments: [
                    numerator, denominator, date.timeIntervalSince1970, date.timeIntervalSince1970, workoutID
                ]
            )
        }
    }

    /// The other terminal state a stored outcome can resolve to: no Energy
    /// evidence ever arrived, so the workout is scored neutrally. The
    /// `neutralUnavailable` CHECK branch pins the multiplier at exactly
    /// `1/1` — this status can never carry a divisor worth testing, unlike
    /// `applied` above.
    private static func resolveEnergyNeutral(
        workoutID: String,
        at date: Date,
        database: IronroadDatabase
    ) async throws {
        try await database.writer.write { db in
            try db.execute(
                sql: """
                    UPDATE recovery_energy_xp_outcome
                    SET status = 'neutralUnavailable',
                        pre_workout_balance = NULL,
                        tier = NULL,
                        multiplier_numerator = 1,
                        multiplier_denominator = 1,
                        energy_rules_version = NULL,
                        store_instance_id = NULL,
                        ledger_revision = NULL,
                        workout_cursor = NULL,
                        computed_at = NULL,
                        evidence_status = 'recoveryUnavailable',
                        finalized_at = ?
                    WHERE workout_id = ?
                    """,
                arguments: [date.timeIntervalSince1970, workoutID]
            )
        }
    }

    // MARK: - Snapshots

    private struct XPEventSnapshot: Equatable {
        let workoutID: String, skill: String, kind: String, occurredAt: Double, userID: String, xp: Double
    }

    private static func snapshotXPEvents(
        _ db: Database, for user: UserID
    ) throws -> [XPEventSnapshot] {
        try Row.fetchAll(
            db,
            sql: """
                SELECT workout_id, skill, kind, occurred_at, user_id, xp FROM xp_event
                WHERE user_id = ? ORDER BY workout_id, skill, kind
                """,
            arguments: [user.rawValue]
        ).map {
            XPEventSnapshot(
                workoutID: $0["workout_id"], skill: $0["skill"], kind: $0["kind"],
                occurredAt: $0["occurred_at"], userID: $0["user_id"], xp: $0["xp"]
            )
        }
    }

    private struct MuscleMemorySnapshot: Equatable {
        let workoutID: String, skill: String, occurredAt: Double, userID: String, xpBonus: Double
    }

    private static func snapshotMuscleMemory(
        _ db: Database, for user: UserID
    ) throws -> [MuscleMemorySnapshot] {
        try Row.fetchAll(
            db,
            sql: """
                SELECT workout_id, skill, occurred_at, user_id, xp_bonus FROM muscle_memory_event
                WHERE user_id = ? ORDER BY workout_id, skill
                """,
            arguments: [user.rawValue]
        ).map {
            MuscleMemorySnapshot(
                workoutID: $0["workout_id"], skill: $0["skill"], occurredAt: $0["occurred_at"],
                userID: $0["user_id"], xpBonus: $0["xp_bonus"]
            )
        }
    }

    private struct SetXPSnapshot: Equatable {
        let workoutID: String, exerciseIndex: Int, setIndex: Int, skill: String, userID: String, xp: Double
    }

    private static func snapshotSetXP(
        _ db: Database, for user: UserID
    ) throws -> [SetXPSnapshot] {
        try Row.fetchAll(
            db,
            sql: """
                SELECT workout_id, exercise_index, set_index, skill, user_id, xp FROM workout_set_xp
                WHERE user_id = ? ORDER BY workout_id, exercise_index, set_index, skill
                """,
            arguments: [user.rawValue]
        ).map {
            SetXPSnapshot(
                workoutID: $0["workout_id"], exerciseIndex: $0["exercise_index"], setIndex: $0["set_index"],
                skill: $0["skill"], userID: $0["user_id"], xp: $0["xp"]
            )
        }
    }

    private struct RollingBestSnapshot: Equatable {
        let exerciseID: String, userID: String, peak: Double, referenceValue: Double, lastObservation: Double
    }

    private static func snapshotRollingBests(
        _ db: Database, for user: UserID
    ) throws -> [RollingBestSnapshot] {
        try Row.fetchAll(
            db,
            sql: """
                SELECT exercise_id, user_id, peak, reference_value, last_observation FROM rolling_best
                WHERE user_id = ? ORDER BY exercise_id
                """,
            arguments: [user.rawValue]
        ).map {
            RollingBestSnapshot(
                exerciseID: $0["exercise_id"], userID: $0["user_id"], peak: $0["peak"],
                referenceValue: $0["reference_value"], lastObservation: $0["last_observation"]
            )
        }
    }

    /// A generous tolerance against `(base × M) / M` not landing on exactly
    /// the same double as `base` after the round trip through the write-back
    /// divisor — comfortably tighter than any real divisor bug (a missing
    /// division, or dividing by the wrong workout's factor, is off by a
    /// multiplicative factor, not an epsilon).
    private static let xpTolerance = 1e-6

    private static func closeEnough(_ a: Double, _ b: Double) -> Bool {
        abs(a - b) < xpTolerance
    }

    // MARK: - replayReproducesIngestExactly

    @Test("A no-change replay preserves the exact interior noon decay rows on both passes")
    func interiorDecayCheckpointIsPreserved() async throws {
        let database = try IronroadDatabase.inMemory()
        let score = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        let start = Date(timeIntervalSince1970: 20_000 * 86_400 + 43_200)
        let noon = start.addingTimeInterval(40 * 86_400)
        let first = try Self.buildFixture(
            workoutID: "before-noon", occurredAt: start, exerciseTemplateID: "bench",
            exerciseTitle: "Bench", sets: [(80, 8)], attribution: [.chest: 1],
            priorBest: nil, constants: ScoringVersion.v1.lifting
        )
        try await Self.commit(first, scoringVersion: 1, scoreStore: score)
        try await Self.resolveEnergyNeutral(workoutID: first.workout.id, at: start, database: database)
        _ = try await SQLiteSkillDecayStore(database: database).evaluate(at: noon, for: .owner)
        let second = try Self.buildFixture(
            workoutID: "at-noon", occurredAt: noon, exerciseTemplateID: "bench",
            exerciseTitle: "Bench", sets: [(80, 8)], attribution: [.chest: 1],
            priorBest: first.rollingBests["bench"], constants: ScoringVersion.v1.lifting
        )
        try await Self.commit(second, scoringVersion: 1, scoreStore: score)
        try await Self.resolveEnergyNeutral(workoutID: second.workout.id, at: noon, database: database)
        let before = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM skill_decay_event ORDER BY user_id, skill, evaluated_day")
        }
        #expect(!before.isEmpty)
        #expect(before.last?["occurred_at"] as Double? == noon.timeIntervalSince1970)
        let projection = SQLiteProjectionStore(database: database)
        for _ in 0..<2 {
            _ = try await projection.replay(fromDate: nil, reason: .devReplay,
                                             now: noon.addingTimeInterval(5 * 86_400), for: .owner)
            let after = try await database.writer.read { db in
                try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM skill_decay_event ORDER BY user_id, skill, evaluated_day")
            }
            #expect(after == before)
        }
    }

    @Test("Replaying a v1-scored history from nil reproduces every projection row ingest wrote")
    func replayReproducesIngestExactly() async throws {
        let database = try IronroadDatabase.inMemory()
        let scoreStore = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        let constants = ScoringVersion.v1.lifting

        // Workout A: first use of "bench". Workout B: the same template
        // again, ten days later — its e1RM denominator comes from A's
        // rolling best, so this also proves the merge-by-template
        // reconstruction (`readMergedExercises`) carries the rolling best
        // forward across workouts exactly as ingest did. Workout C: a
        // different exercise/skill entirely, for variety.
        let dayA = Date(timeIntervalSince1970: 1_700_000_000)
        let dayB = dayA.addingTimeInterval(10 * 86_400)
        let dayC = dayA.addingTimeInterval(20 * 86_400)

        let fixtureA = try Self.buildFixture(
            workoutID: "workout-a", occurredAt: dayA, exerciseTemplateID: "bench-template",
            exerciseTitle: "Barbell Bench Press", sets: [(100, 5), (100, 5)],
            attribution: [.chest: 1.0, .triceps: 0.33], priorBest: nil, constants: constants
        )
        try await Self.commit(fixtureA, scoringVersion: ScoringVersion.v1.id, scoreStore: scoreStore)
        try await Self.resolveEnergyApplied(
            workoutID: "workout-a", numerator: 11, denominator: 10, at: dayA.addingTimeInterval(60),
            database: database
        )

        let priorBench = fixtureA.rollingBests["bench-template"]
        let fixtureB = try Self.buildFixture(
            workoutID: "workout-b", occurredAt: dayB, exerciseTemplateID: "bench-template",
            exerciseTitle: "Barbell Bench Press", sets: [(110, 5)],
            attribution: [.chest: 1.0, .triceps: 0.33], priorBest: priorBench, constants: constants
        )
        try await Self.commit(fixtureB, scoringVersion: ScoringVersion.v1.id, scoreStore: scoreStore)
        try await Self.resolveEnergyApplied(
            workoutID: "workout-b", numerator: 9, denominator: 10, at: dayB.addingTimeInterval(60),
            database: database
        )

        let fixtureC = try Self.buildFixture(
            workoutID: "workout-c", occurredAt: dayC, exerciseTemplateID: "row-template",
            exerciseTitle: "Barbell Row", sets: [(80, 8), (80, 8), (80, 6)],
            attribution: [.back: 1.0, .biceps: 0.33], priorBest: nil, constants: constants
        )
        try await Self.commit(fixtureC, scoringVersion: ScoringVersion.v1.id, scoreStore: scoreStore)
        try await Self.resolveEnergyNeutral(
            workoutID: "workout-c", at: dayC.addingTimeInterval(60), database: database
        )

        let (beforeXP, beforeMM, beforeSetXP, beforeBests) = try await database.writer.read { db in
            (
                try Self.snapshotXPEvents(db, for: .owner),
                try Self.snapshotMuscleMemory(db, for: .owner),
                try Self.snapshotSetXP(db, for: .owner),
                try Self.snapshotRollingBests(db, for: .owner)
            )
        }
        // None of these three fixtures ever revisits a decayed peak, so no
        // session prices a muscle-memory bonus — the divisor for that table
        // is proven by code inspection (`energyDivisorByWorkoutID` is read
        // identically for `xp_event` and `muscle_memory_event`), not by a
        // nonzero round trip here. See the report's Concerns.
        #expect(beforeMM.isEmpty)
        #expect(!beforeXP.isEmpty)
        #expect(!beforeSetXP.isEmpty)
        #expect(!beforeBests.isEmpty)

        let store = SQLiteProjectionStore(database: database)
        let receipt = try await store.replay(
            fromDate: nil, reason: .devReplay, now: dayC.addingTimeInterval(3_600), for: .owner
        )
        #expect(receipt.workoutsReplayed == 3)

        let (afterXP, afterMM, afterSetXP, afterBests) = try await database.writer.read { db in
            (
                try Self.snapshotXPEvents(db, for: .owner),
                try Self.snapshotMuscleMemory(db, for: .owner),
                try Self.snapshotSetXP(db, for: .owner),
                try Self.snapshotRollingBests(db, for: .owner)
            )
        }

        #expect(afterMM.isEmpty)
        #expect(afterXP.count == beforeXP.count)
        for (b, a) in zip(beforeXP, afterXP) {
            #expect(b.workoutID == a.workoutID)
            #expect(b.skill == a.skill)
            #expect(b.kind == a.kind)
            #expect(b.userID == a.userID)
            #expect(b.occurredAt == a.occurredAt)
            #expect(Self.closeEnough(b.xp, a.xp), "xp_event \(b.workoutID)/\(b.skill): \(b.xp) vs \(a.xp)")
        }

        #expect(afterSetXP.count == beforeSetXP.count)
        for (b, a) in zip(beforeSetXP, afterSetXP) {
            #expect(b.workoutID == a.workoutID)
            #expect(b.exerciseIndex == a.exerciseIndex)
            #expect(b.setIndex == a.setIndex)
            #expect(b.skill == a.skill)
            #expect(b.userID == a.userID)
            #expect(
                Self.closeEnough(b.xp, a.xp),
                "workout_set_xp \(b.workoutID)/\(b.exerciseIndex)/\(b.setIndex)/\(b.skill): \(b.xp) vs \(a.xp)"
            )
        }

        #expect(afterBests.count == beforeBests.count)
        for (b, a) in zip(beforeBests, afterBests) {
            #expect(b.exerciseID == a.exerciseID)
            #expect(b.userID == a.userID)
            #expect(Self.closeEnough(b.peak, a.peak), "rolling_best \(b.exerciseID) peak: \(b.peak) vs \(a.peak)")
            #expect(
                Self.closeEnough(b.referenceValue, a.referenceValue),
                "rolling_best \(b.exerciseID) reference: \(b.referenceValue) vs \(a.referenceValue)"
            )
            #expect(b.lastObservation == a.lastObservation)
        }
    }

    // MARK: - replayFromAnchorLeavesEarlierRowsUntouched

    @Test("A replay from an anchor leaves every row before it byte-identical, id included")
    func replayFromAnchorLeavesEarlierRowsUntouched() async throws {
        let database = try IronroadDatabase.inMemory()
        let scoreStore = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        let constants = ScoringVersion.v1.lifting

        let dayA = Date(timeIntervalSince1970: 1_700_000_000)
        let dayB = dayA.addingTimeInterval(100 * 86_400)

        let fixtureA = try Self.buildFixture(
            workoutID: "early-workout", occurredAt: dayA, exerciseTemplateID: "squat-template",
            exerciseTitle: "Barbell Squat", sets: [(120, 5)], attribution: [.quads: 1.0],
            priorBest: nil, constants: constants
        )
        try await Self.commit(fixtureA, scoringVersion: ScoringVersion.v1.id, scoreStore: scoreStore)

        let fixtureB = try Self.buildFixture(
            workoutID: "later-workout", occurredAt: dayB, exerciseTemplateID: "squat-template",
            exerciseTitle: "Barbell Squat", sets: [(130, 5)], attribution: [.quads: 1.0],
            priorBest: fixtureA.rollingBests["squat-template"], constants: constants
        )
        try await Self.commit(fixtureB, scoringVersion: ScoringVersion.v1.id, scoreStore: scoreStore)

        let beforeRows = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(
                db,
                sql: "SELECT id, workout_id, skill, xp FROM xp_event WHERE workout_id = ? ORDER BY id",
                arguments: ["early-workout"]
            )
        }
        #expect(!beforeRows.isEmpty)

        let store = SQLiteProjectionStore(database: database)
        _ = try await store.replay(
            fromDate: dayB, reason: .devReplay, now: dayB.addingTimeInterval(3_600), for: .owner
        )

        let afterRows = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(
                db,
                sql: "SELECT id, workout_id, skill, xp FROM xp_event WHERE workout_id = ? ORDER BY id",
                arguments: ["early-workout"]
            )
        }
        // Byte-identical, including the autoincrement `id`: the row was
        // never touched, not deleted-and-reinserted to the same values.
        #expect(beforeRows == afterRows)
    }

    // MARK: - worldStateNeverReplays

    @Test("World state never replays: journey, fights, the bag, the shop, pets and drops are untouched")
    func worldStateNeverReplays() async throws {
        let database = try IronroadDatabase.inMemory()
        let scoreStore = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        let constants = ScoringVersion.v1.lifting

        let fixture = try Self.buildFixture(
            workoutID: "anchor-workout", occurredAt: Date(timeIntervalSince1970: 1_700_000_000),
            exerciseTemplateID: "deadlift-template", exerciseTitle: "Barbell Deadlift",
            sets: [(140, 5)], attribution: [.back: 1.0], priorBest: nil, constants: constants
        )
        try await Self.commit(fixture, scoringVersion: ScoringVersion.v1.id, scoreStore: scoreStore)

        let fightID: Int64 = try await database.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO journey_spend (user_id, ordinal, region_id, from_leg, to_leg, cost, spent_at)
                    VALUES (?, 1, 'r1', 0, 1, 5, 100.0)
                    """,
                arguments: ["owner"]
            )
            try db.execute(
                sql: """
                    INSERT INTO journey_node_event
                        (user_id, region_id, leg, kind, spend_ordinal, item_id, quantity, occurred_at)
                    VALUES (?, 'r1', 0, 'rest', 1, NULL, NULL, 100.0)
                    """,
                arguments: ["owner"]
            )
            try db.execute(
                sql: """
                    INSERT INTO journey_gather
                        (user_id, region_id, leg, table_id, spend_ordinal, items_json, occurred_at)
                    VALUES (?, 'r1', 0, 'gather-table', 1, '[]', 100.0)
                    """,
                arguments: ["owner"]
            )
            try db.execute(
                sql: """
                    INSERT INTO fight
                        (user_id, species_id, seed, rules_version, input_json, opened_at)
                    VALUES (?, 'rat', '0123456789abcdef', 1, '{}', 100.0)
                    """,
                arguments: ["owner"]
            )
            let fightID = db.lastInsertedRowID
            try db.execute(
                sql: """
                    INSERT INTO journey_region
                        (user_id, region_index, region_id, fight_id, generator_version, seed,
                         levels_json, params_json, document_json, document_sha256, opened_at)
                    VALUES (?, 1, 'region_1', ?, '1.1.0', '0123456789abcdef', '[]', '{}', '{}', ?, 100.0)
                    """,
                arguments: ["owner", fightID, String(repeating: "0", count: 64)]
            )
            try db.execute(
                sql: """
                    INSERT INTO bag_item (user_id, item_id, quantity, worn_slot, updated_at)
                    VALUES (?, 'bones', 3, NULL, 100.0)
                    """,
                arguments: ["owner"]
            )
            try db.execute(
                sql: """
                    INSERT INTO worn_gear_record (user_id, worn_json, recorded_at)
                    VALUES (?, '{"generic":[{"itemID":"boots","slot":"feet"}],"legacy":[]}', 100.0)
                    """,
                arguments: ["owner"]
            )
            try db.execute(
                sql: """
                    INSERT INTO pile_item
                        (user_id, fight_id, item_id, quantity, dropped_at, recovered_at)
                    VALUES (?, ?, 'shield', 1, 100.0, NULL)
                    """,
                arguments: ["owner", fightID]
            )
            try db.execute(
                sql: """
                    INSERT INTO shop_transaction
                        (user_id, transaction_id, kind, item_id, quantity, coins, day, occurred_at)
                    VALUES (?, 'txn-1', 'sell', 'bones', 3, 10, 1, 100.0)
                    """,
                arguments: ["owner"]
            )
            try db.execute(
                sql: """
                    INSERT INTO kinetics_ledger
                        (user_id, transaction_id, kind, item_id, quantity, thousandths, occurred_at)
                    VALUES (?, 'txn-2', 'buy', 'bread', 1, -1000, 100.0)
                    """,
                arguments: ["owner"]
            )
            try db.execute(
                sql: """
                    INSERT INTO gear_wear (user_id, item_id, source_kind, source_id, worn_at, broke)
                    VALUES (?, 'leather_hood', 'workout', 'anchor-workout', 100.0, 1)
                    """,
                arguments: ["owner"]
            )
            try db.execute(
                sql: """
                    INSERT INTO skill_pet
                        (user_id, skill, source_workout_id, peak_earned_xp_before,
                         peak_earned_xp_after, roll, chance, acquired_at)
                    VALUES (?, 'back', ?, 0, 100, 0.01, 0.05, 100.0)
                    """,
                arguments: ["owner", "anchor-workout"]
            )
            try db.execute(
                sql: """
                    INSERT INTO session_drop
                        (user_id, workout_id, item_id, quantity, roll, chance, occurred_at, opened_at)
                    VALUES (?, ?, 'ironbound-barbell', 1, 0.01, 0.05, 100.0, 150.0)
                    """,
                arguments: ["owner", "anchor-workout"]
            )
            return fightID
        }
        _ = fightID

        let worldStateTables: [(table: String, selectSQL: String, arguments: StatementArguments)] = [
            (
                "journey_spend",
                "SELECT id, user_id, ordinal, region_id, from_leg, to_leg, cost, spent_at, skipped_legs, ways FROM journey_spend WHERE user_id = ?",
                ["owner"]
            ),
            (
                "journey_node_event",
                """
                SELECT id, user_id, region_id, leg, kind, spend_ordinal, item_id, quantity, occurred_at
                FROM journey_node_event WHERE user_id = ?
                """,
                ["owner"]
            ),
            (
                "journey_gather",
                """
                SELECT id, user_id, region_id, leg, table_id, spend_ordinal, items_json, occurred_at
                FROM journey_gather WHERE user_id = ?
                """,
                ["owner"]
            ),
            ("journey_region", "SELECT * FROM journey_region WHERE user_id = ?", ["owner"]),
            (
                "fight",
                """
                SELECT id, user_id, species_id, seed, rules_version, input_json, opened_at,
                       submitted_at, choices_json, outcome, fingerprint, region_id
                FROM fight WHERE user_id = ?
                """,
                ["owner"]
            ),
            (
                "bag_item",
                "SELECT user_id, item_id, quantity, worn_slot, updated_at FROM bag_item WHERE user_id = ?",
                ["owner"]
            ),
            (
                "worn_gear_record",
                "SELECT id, user_id, worn_json, recorded_at FROM worn_gear_record WHERE user_id = ?",
                ["owner"]
            ),
            (
                "pile_item",
                """
                SELECT id, user_id, fight_id, item_id, quantity, dropped_at, recovered_at
                FROM pile_item WHERE user_id = ?
                """,
                ["owner"]
            ),
            (
                "shop_transaction",
                """
                SELECT id, user_id, transaction_id, kind, item_id, quantity, coins, day, occurred_at
                FROM shop_transaction WHERE user_id = ?
                """,
                ["owner"]
            ),
            (
                "kinetics_ledger",
                """
                SELECT id, user_id, transaction_id, kind, item_id, quantity, thousandths, occurred_at
                FROM kinetics_ledger WHERE user_id = ?
                """,
                ["owner"]
            ),
            (
                "gear_wear",
                "SELECT id, user_id, item_id, source_kind, source_id, worn_at, broke FROM gear_wear WHERE user_id = ?",
                ["owner"]
            ),
            (
                "skill_pet",
                """
                SELECT id, user_id, skill, source_workout_id, peak_earned_xp_before,
                       peak_earned_xp_after, roll, chance, acquired_at
                FROM skill_pet WHERE user_id = ?
                """,
                ["owner"]
            ),
            (
                "session_drop (opened)",
                """
                SELECT id, user_id, workout_id, item_id, quantity, roll, chance, occurred_at, opened_at
                FROM session_drop WHERE user_id = ? AND opened_at IS NOT NULL
                """,
                ["owner"]
            )
        ]

        let before: [String: [SQLiteTestRowSnapshot]] = try await database.writer.read { db in
            try worldStateTables.reduce(into: [:]) { result, entry in
                result[entry.table] = try SQLiteTestRowSnapshot.fetchAll(db, sql: entry.selectSQL, arguments: entry.arguments)
            }
        }

        let store = SQLiteProjectionStore(database: database)
        _ = try await store.replay(
            fromDate: nil, reason: .devReplay, now: Date(timeIntervalSince1970: 1_700_000_500), for: .owner
        )

        // Decision 4 names exactly these tables as never rewritten by a
        // replay; this loop is the enumeration constraints.md's world-state
        // test requires, checked table by table.
        let after: [String: [SQLiteTestRowSnapshot]] = try await database.writer.read { db in
            try worldStateTables.reduce(into: [:]) { result, entry in
                result[entry.table] = try SQLiteTestRowSnapshot.fetchAll(db, sql: entry.selectSQL, arguments: entry.arguments)
            }
        }
        for entry in worldStateTables {
            #expect(before[entry.table] == after[entry.table], "\(entry.table) changed after replay")
        }
    }

    // MARK: - grantedXPSurvives

    @Test("A lamp's granted xp_event row survives a replay untouched")
    func grantedXPSurvives() async throws {
        let database = try IronroadDatabase.inMemory()
        let xpStore = SQLiteSkillXPStore(database: database)
        try await xpStore.append(
            workoutID: "lamp-1", xpBySkill: [.chest: 500], kind: .granted,
            occurredAt: Date(timeIntervalSince1970: 1_700_000_000), for: .owner
        )

        let before = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(
                db, sql: "SELECT id, workout_id, skill, xp, kind FROM xp_event WHERE kind = 'granted'"
            )
        }
        #expect(before.count == 1)

        let store = SQLiteProjectionStore(database: database)
        _ = try await store.replay(
            fromDate: nil, reason: .devReplay, now: Date(timeIntervalSince1970: 1_700_100_000), for: .owner
        )

        let after = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(
                db, sql: "SELECT id, workout_id, skill, xp, kind FROM xp_event WHERE kind = 'granted'"
            )
        }
        #expect(before == after)
    }

    // MARK: - xpAwardMarkersSurvive

    @Test("xp_award markers are never touched by a replay")
    func xpAwardMarkersSurvive() async throws {
        let database = try IronroadDatabase.inMemory()
        let scoreStore = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        let fixture = try Self.buildFixture(
            workoutID: "marker-workout", occurredAt: Date(timeIntervalSince1970: 1_700_000_000),
            exerciseTemplateID: "ohp-template", exerciseTitle: "Overhead Press",
            sets: [(50, 8)], attribution: [.shoulders: 1.0], priorBest: nil,
            constants: ScoringVersion.v1.lifting
        )
        try await Self.commit(fixture, scoringVersion: ScoringVersion.v1.id, scoreStore: scoreStore)

        let before = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT workout_id, kind, occurred_at, user_id FROM xp_award")
        }
        #expect(!before.isEmpty)

        let store = SQLiteProjectionStore(database: database)
        _ = try await store.replay(
            fromDate: nil, reason: .devReplay, now: Date(timeIntervalSince1970: 1_700_100_000), for: .owner
        )

        let after = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT workout_id, kind, occurred_at, user_id FROM xp_award")
        }
        #expect(before == after)
    }

    // MARK: - projectionRunRowWrittenEvenWhenNothingChanged

    @Test("A projection_run row is written even when the account has no history at all")
    func projectionRunRowWrittenEvenWhenNothingChanged() async throws {
        let database = try IronroadDatabase.inMemory()
        let before = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM projection_run") ?? 0
        }
        #expect(before == 0)

        let store = SQLiteProjectionStore(database: database)
        let receipt = try await store.replay(
            fromDate: nil, reason: .devReplay, now: Date(timeIntervalSince1970: 1_700_000_000), for: .owner
        )
        #expect(receipt.workoutsReplayed == 0)
        #expect(receipt.levelsChanged.isEmpty)

        let after = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(
                db,
                sql: """
                    SELECT reason, from_workout_id, workouts_replayed, levels_changed_json
                    FROM projection_run
                    """
            )
        }
        #expect(after.count == 1)
        #expect(after[0]["reason"] as String == "dev_replay")
        #expect(after[0]["from_workout_id"] as String? == nil)
        #expect(after[0]["workouts_replayed"] as Int == 0)
        #expect(after[0]["levels_changed_json"] as String == "{}")
    }

    // MARK: - secondUserUntouched

    @Test("Replaying one user's history never touches a second user's rows")
    func secondUserUntouched() async throws {
        let database = try IronroadDatabase.inMemory()
        let other = try UserID("second-account")
        try await seedEnergyTestNotificationPreferences(database, user: other)

        let ownerFixture = try Self.buildFixture(
            workoutID: "owner-workout", occurredAt: Date(timeIntervalSince1970: 1_700_000_000),
            exerciseTemplateID: "curl-template", exerciseTitle: "Barbell Curl",
            sets: [(30, 10)], attribution: [.biceps: 1.0], priorBest: nil,
            constants: ScoringVersion.v1.lifting
        )
        try await Self.commit(
            ownerFixture, scoringVersion: ScoringVersion.v1.id,
            scoreStore: SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        )

        let otherFixture = try Self.buildFixture(
            workoutID: "other-workout", occurredAt: Date(timeIntervalSince1970: 1_700_000_000),
            exerciseTemplateID: "curl-template", exerciseTitle: "Barbell Curl",
            sets: [(35, 10)], attribution: [.biceps: 1.0], priorBest: nil,
            constants: ScoringVersion.v1.lifting
        )
        try await Self.commit(
            otherFixture, scoringVersion: ScoringVersion.v1.id,
            scoreStore: SQLiteWorkoutScoreStore(database: database, user: other, pilotDropRoll: { 0.999 })
        )

        let before = try await database.writer.read { db in
            (
                try Self.snapshotXPEvents(db, for: other),
                try Self.snapshotSetXP(db, for: other),
                try Self.snapshotRollingBests(db, for: other)
            )
        }
        #expect(!before.0.isEmpty)
        #expect(!before.1.isEmpty)
        #expect(!before.2.isEmpty)

        let store = SQLiteProjectionStore(database: database)
        _ = try await store.replay(
            fromDate: nil, reason: .devReplay, now: Date(timeIntervalSince1970: 1_700_100_000), for: .owner
        )

        let after = try await database.writer.read { db in
            (
                try Self.snapshotXPEvents(db, for: other),
                try Self.snapshotSetXP(db, for: other),
                try Self.snapshotRollingBests(db, for: other)
            )
        }
        #expect(before.0 == after.0)
        #expect(before.1 == after.1)
        #expect(before.2 == after.2)
    }

    // MARK: - totalsBeforeAndAfterAreReported

    @Test("The receipt reports the level before and after a replay that actually changes one")
    func totalsBeforeAndAfterAreReported() async throws {
        let database = try IronroadDatabase.inMemory()
        let scoreStore = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        let fixture = try Self.buildFixture(
            workoutID: "doomed-workout", occurredAt: Date(timeIntervalSince1970: 1_700_000_000),
            exerciseTemplateID: "leg-press-template", exerciseTitle: "Leg Press",
            sets: [(200, 10), (200, 10), (200, 8)], attribution: [.quads: 1.0], priorBest: nil,
            constants: ScoringVersion.v1.lifting
        )
        // A workout with no Energy debit at all (`recoveryEnergyDebit: nil`
        // routes `commit` past the debit-aware branch entirely): no outcome
        // row means `readTotals`'s projection treats this workout's
        // multiplier as `1` from the moment it lands (`COALESCE(…, 1.0)`),
        // so the level this asserts against is never entangled with
        // Energy's own pending/terminal state.
        let debitFreeWorkout = WorkoutDetailPayload(
            id: fixture.workout.id,
            title: fixture.workout.title,
            startedAt: fixture.workout.startedAt,
            endedAt: fixture.workout.endedAt,
            attributions: fixture.workout.attributions,
            exercises: fixture.workout.exercises,
            detailsAvailable: fixture.workout.detailsAvailable,
            detailMessage: fixture.workout.detailMessage,
            recoveryEnergyDebit: nil
        )
        _ = try await scoreStore.commit(
            workoutID: debitFreeWorkout.id, xpBySkill: fixture.xpBySkill, kind: .earned,
            occurredAt: debitFreeWorkout.endedAt, rollingBests: fixture.rollingBests, workout: debitFreeWorkout
        )

        let quadsLevelBeforeDeletion = try await SQLiteSkillXPStore(database: database)
            .totals(for: .owner).first { $0.skill == .quads }?.level ?? LevelCurve.minimumLevel
        #expect(quadsLevelBeforeDeletion > LevelCurve.minimumLevel)

        try await database.writer.write { db in
            try db.execute(
                sql: "UPDATE workout_log SET deleted_at = ? WHERE workout_id = ?",
                arguments: [1_700_000_500.0, "doomed-workout"]
            )
        }

        let store = SQLiteProjectionStore(database: database)
        let receipt = try await store.replay(
            fromDate: nil, reason: .devReplay, now: Date(timeIntervalSince1970: 1_700_000_600), for: .owner
        )

        let change = try #require(receipt.levelsChanged[.quads])
        #expect(change.before == quadsLevelBeforeDeletion)
        #expect(change.after == LevelCurve.minimumLevel)

        let quadsLevelAfter = try await SQLiteSkillXPStore(database: database)
            .totals(for: .owner).first { $0.skill == .quads }?.level ?? LevelCurve.minimumLevel
        #expect(quadsLevelAfter == LevelCurve.minimumLevel)
    }

    // MARK: - Frozen entries (trap 3): a pre-v23 workout round-trips unchanged

    /// A workout with **no** `workout_exercise_attribution` rows at all is
    /// frozen (every workout scored before `v23-scoring-version`). Built
    /// directly with raw SQL rather than through `SQLiteWorkoutScoreStore`,
    /// exactly as a real legacy row looks: `workout_set_xp` and `xp_event`
    /// already hold the recorded, unscaled XP the old pipeline wrote, and no
    /// attribution row exists for any of its exercises.
    @Test("Unknown pre-v23 adaptation refuses replay before changing recorded rows")
    func unknownHistoricalAdaptationRefusesReplay() async throws {
        let database = try IronroadDatabase.inMemory()
        let occurredAt: Double = 1_600_000_000

        try await database.writer.write { db in
            try db.execute(
                sql: "INSERT INTO xp_award (workout_id, kind, occurred_at, user_id) VALUES (?, 'earned', ?, ?)",
                arguments: ["legacy-workout", occurredAt, "owner"]
            )
            try db.execute(
                sql: """
                    INSERT INTO workout_log
                        (workout_id, kind, title, started_at, ended_at, user_id, scoring_version)
                    VALUES (?, 'earned', 'Legacy Leg Day', ?, ?, ?, 1)
                    """,
                arguments: ["legacy-workout", occurredAt - 3_600, occurredAt, "owner"]
            )
            try db.execute(
                sql: """
                    INSERT INTO workout_exercise (workout_id, exercise_index, title, template_id, user_id)
                    VALUES (?, 0, 'Leg Extension', 'leg-extension-template', ?)
                    """,
                arguments: ["legacy-workout", "owner"]
            )
            try db.execute(
                sql: """
                    INSERT INTO workout_set
                        (workout_id, exercise_index, set_index, set_type, weight_kg, repetitions,
                         is_scored, user_id)
                    VALUES (?, 0, 0, 'normal', 60, 12, 1, ?)
                    """,
                arguments: ["legacy-workout", "owner"]
            )
            // The pre-v23 pipeline's own recorded figure — not recomputed
            // from today's `LiftingXP.Constants`, deliberately: no formula
            // is trusted to recover it, per the controller ruling.
            try db.execute(
                sql: """
                    INSERT INTO workout_set_xp (workout_id, exercise_index, set_index, skill, xp, user_id)
                    VALUES (?, 0, 0, 'quads', 271.828, ?)
                    """,
                arguments: ["legacy-workout", "owner"]
            )
            try db.execute(
                sql: "INSERT INTO xp_event (workout_id, skill, xp, kind, occurred_at, user_id) VALUES (?, 'quads', 271.828, 'earned', ?, ?)",
                arguments: ["legacy-workout", occurredAt, "owner"]
            )
            // No `workout_exercise_attribution` row at all — that absence is
            // what marks this workout frozen.
        }

        let before = try await database.writer.read { db in
            (
                try Self.snapshotXPEvents(db, for: .owner),
                try Self.snapshotSetXP(db, for: .owner)
            )
        }
        #expect(before.0 == [
            XPEventSnapshot(
                workoutID: "legacy-workout", skill: "quads", kind: "earned", occurredAt: occurredAt,
                userID: "owner", xp: 271.828
            )
        ])

        let store = SQLiteProjectionStore(database: database)
        await #expect(throws: SQLiteProjectionStoreError.missingHistoricalAdaptation(workoutID: "legacy-workout")) {
            try await store.replay(
                fromDate: nil, reason: .devReplay, now: Date(timeIntervalSince1970: occurredAt + 3_600), for: .owner
            )
        }

        let after = try await database.writer.read { db in
            (
                try Self.snapshotXPEvents(db, for: .owner),
                try Self.snapshotSetXP(db, for: .owner)
            )
        }
        // Frozen means the fold's `factorBySkill` is the identity — no `P`,
        // no Energy division — so this is exact equality, not tolerance.
        #expect(before.0 == after.0)
        #expect(before.1 == after.1)

        let counts = try await database.writer.read { db in
            (try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM rolling_best"),
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM projection_run"))
        }
        #expect(counts.0 == 0)
        #expect(counts.1 == 0)
    }
}
