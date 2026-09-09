import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("Scoring and replay agreement")
struct ScoringReplayAgreementTests {
    private let date = Date(timeIntervalSince1970: 1_700_000_000)

    @Test("The real v2 processor applies P at the prior level and a no-change replay preserves it")
    func ingestThenReplaySameVersionV2() async throws {
        let database = try IronroadDatabase.inMemory()
        let xp = SQLiteSkillXPStore(database: database)
        let grant = Double(LevelCurve.xp(forLevel: 50))
        try await xp.append(
            workoutID: "prior-lamp", xpBySkill: [.chest: grant], kind: .granted,
            occurredAt: date.addingTimeInterval(-1), for: .owner
        )
        let workout = fixture(id: "level-50", type: "weight_reps", weight: 80)
        try await processor(database: database, workout: workout, type: "weight_reps")
            .process(workoutID: "level-50")
        let before = try await snapshot(database)
        // First-session denominator is the set's own Epley estimate. This
        // expected amount does not call the shared scorer being verified.
        let unmodified = 8.0 * 250 * pow(1 / (1 + 8.0 / 30), 2.5)
        let expected = unmodified * (1 + 9 * pow(50.0 / 99, 2))
        #expect(abs((before.xp["level-50/chest/earned"] ?? -1) - expected) < 1e-9)
        _ = try await SQLiteProjectionStore(database: database, bodyMassResolver: { _, _, _ in 80 })
            .replay(fromDate: nil, reason: .devReplay, now: date, for: .owner)
        let after = try await snapshot(database)
        expectSame(before, after)
    }

    @Test("Bodyweight replay uses effective load while history retains Hevy's raw weight", arguments: [
        LoadCase(type: "reps_only", weight: nil, effective: 80),
        LoadCase(type: "bodyweight_weighted", weight: nil, effective: 80),
        LoadCase(type: "bodyweight_weighted", weight: 0, effective: 80),
        LoadCase(type: "bodyweight_weighted", weight: 20, effective: 100),
        LoadCase(type: "bodyweight_assisted", weight: 0, effective: 80),
        LoadCase(type: "bodyweight_assisted", weight: 20, effective: 60)
    ])
    func bodyweightReplayUsesResolvedLoad(_ input: LoadCase) async throws {
        let database = try IronroadDatabase.inMemory()
        let workout = fixture(id: "bodyweight", type: input.type, weight: input.weight)
        try await processor(database: database, workout: workout, type: input.type)
            .process(workoutID: "bodyweight")
        let before = try await snapshot(database)
        #expect(abs((before.bests["exercise"]?.peak ?? -1) - input.effective * (1 + 8.0 / 30)) < 1e-9)
        _ = try await SQLiteProjectionStore(database: database, bodyMassResolver: { _, _, _ in 80 })
            .replay(fromDate: nil, reason: .devReplay, now: date, for: .owner)
        let after = try await snapshot(database)
        expectSame(before, after)
        let detail = try #require(try await SQLiteWorkoutHistoryStore(database: database)
            .workout(id: "bodyweight", for: .owner))
        #expect(detail.exercises[0].sets[0].weightKilograms == input.weight)
    }

    @Test("A pending replay retains its source XP until a real timeout makes that XP effective")
    func pendingSourceRowsSurviveReplayAndTimeout() async throws {
        let database = try IronroadDatabase.inMemory()
        try await processor(database: database, workout: fixture(id: "pending", type: "weight_reps", weight: 80),
                            type: "weight_reps", policy: .energyEvidence).process(workoutID: "pending")
        let before = try await snapshot(database)
        #expect((before.xp["pending/chest/earned"] ?? 0) > 0)
        #expect(before.totals.first { $0.skill == .chest }?.total == 0)
        _ = try await SQLiteProjectionStore(database: database, bodyMassResolver: { _, _, _ in 80 })
            .replay(fromDate: nil, reason: .devReplay, now: date, for: .owner)
        expectSame(before, try await snapshot(database))
        let timeout = SQLiteRecoveryEnergyXPStore(database: database)
        _ = try await timeout.finalizeExpired(at: date.addingTimeInterval(86_400), limit: 10)
        let after = try await snapshot(database)
        #expect(after.xp == before.xp)
        #expect(after.totals.first { $0.skill == .chest }?.total == before.xp["pending/chest/earned"])
    }

    @Test("Frozen awards, bonuses and source coordinates survive independently of the set trace")
    func provenFrozenInputsPreserveIndependentRecordedAmounts() async throws {
        let database = try IronroadDatabase.inMemory()
        let ordinary = fixture(id: "frozen", type: "weight_reps", weight: 80)
        let workout = HevyWorkout(id: ordinary.id, title: ordinary.title, startTime: ordinary.startTime,
                                  endTime: ordinary.endTime, exercises: [
            HevyExercise(title: "First", exerciseTemplateID: "exercise", sets: [
                HevySet(type: .normal, weightKg: nil, reps: 8),
                HevySet(type: .normal, weightKg: 80, reps: 8)
            ]),
            HevyExercise(title: "Repeated", exerciseTemplateID: "exercise", sets: [
                HevySet(type: .normal, weightKg: 80, reps: 8)
            ])
        ])
        try await processor(database: database, workout: workout, type: "weight_reps", version: .v1)
            .process(workoutID: "frozen")
        try await database.writer.write { db in
            // Proven adaptation is retained from real ingestion; absence of
            // attribution makes awards frozen without guessing old loads.
            try db.execute(sql: "DELETE FROM workout_exercise_attribution WHERE workout_id = 'frozen'")
            try db.execute(sql: "UPDATE xp_event SET xp = 900 WHERE workout_id = 'frozen'")
            try db.execute(sql: "INSERT INTO muscle_memory_event (user_id, workout_id, skill, xp_bonus, occurred_at) VALUES ('owner', 'frozen', 'chest', 123, ?)", arguments: [date.timeIntervalSince1970])
        }
        try await applyEnergy(database, workoutID: "frozen", numerator: 3, denominator: 2)
        let before = try await snapshot(database)
        #expect(before.sets.keys.sorted() == ["frozen/0/1/chest", "frozen/1/0/chest"])
        #expect(before.sets.values.reduce(0, +) != 900)
        _ = try await SQLiteProjectionStore(database: database).replay(fromDate: nil, reason: .devReplay, now: date, for: .owner)
        expectSame(before, try await snapshot(database))
        let after = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        #expect(after.first { $0.skill == .chest }?.earned == 1_350)
        #expect(after.first { $0.skill == .chest }?.muscleMemory == 184.5)
    }

    @Test("Deleting the only workout removes its best and preserves another user's best")
    func deletedOnlyWorkoutRemovesBest() async throws {
        let database = try IronroadDatabase.inMemory()
        try await processor(database: database, workout: fixture(id: "deleted", type: "weight_reps", weight: 500),
                            type: "weight_reps", version: .v1).process(workoutID: "deleted")
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE workout_log SET deleted_at = ? WHERE workout_id = 'deleted'", arguments: [date.timeIntervalSince1970])
            try db.execute(sql: "INSERT INTO rolling_best (user_id, exercise_id, peak, reference_value, last_observation) VALUES ('other', 'exercise', 999, 999, ?)", arguments: [date.timeIntervalSince1970])
        }
        _ = try await SQLiteProjectionStore(database: database).replay(fromDate: date, reason: .hevyDelete, now: date, for: .owner)
        let deleted = try await snapshot(database)
        #expect(deleted.bests.isEmpty)
        #expect(deleted.xp.isEmpty)
        let other = try await SQLiteRollingBestStore(database: database).bests(forExerciseIDs: ["exercise"], for: UserID("other"))
        #expect(other["exercise"]?.peak == 999)
        try await processor(database: database, workout: fixture(id: "next", type: "weight_reps", weight: 80),
                            type: "weight_reps", version: .v1).process(workoutID: "next")
        let next = try await snapshot(database)
        #expect(abs((next.xp["next/chest/earned"] ?? 0) - 8.0 * 100 * pow(1 / (1 + 8.0 / 30), 2.5)) < 1e-9)
    }

    @Test("Move Points use the same base at levels 1, 50 and 99", arguments: [1, 50, 99])
    func movePointsExcludeProgressionMultiplier(_ level: Int) async throws {
        let database = try IronroadDatabase.inMemory()
        if level > 1 {
            try await SQLiteSkillXPStore(database: database).append(workoutID: "lamp", xpBySkill: [.chest: Double(LevelCurve.xp(forLevel: level))], kind: .granted, occurredAt: date.addingTimeInterval(-1), for: .owner)
        }
        try await processor(database: database, workout: fixture(id: "move", type: "weight_reps", weight: 80),
                            type: "weight_reps").process(workoutID: "move")
        let state = try await SQLiteJourneyStore(database: database).state(for: .owner)
        let base = 8.0 * 250 * pow(1 / (1 + 8.0 / 30), 2.5)
        #expect(state.balance == Journey.movePoints(baseSessionXP: base, multiplier: 1))
    }

    struct LoadCase: Sendable {
        let type: String
        let weight: Double?
        let effective: Double
    }

    private func fixture(id: String, type: String, weight: Double?) -> HevyWorkout {
        let formatter = ISO8601DateFormatter()
        return HevyWorkout(
            id: id, title: "Replay fixture", startTime: formatter.string(from: date.addingTimeInterval(-1800)),
            endTime: formatter.string(from: date), exercises: [
                HevyExercise(title: "Recorded exercise", exerciseTemplateID: "exercise", sets: [
                    HevySet(type: .normal, weightKg: weight, reps: 8)
                ])
            ]
        )
    }

    private func processor(database: IronroadDatabase, workout: HevyWorkout, type: String,
                           version: ScoringVersion = .current,
                           policy: WorkoutXPFinalizationPolicy = .immediateNeutral) -> ScoringWorkoutProcessor {
        let committedAt = date
        return ScoringWorkoutProcessor(
            fetchWorkout: { _ in workout },
            templates: AgreementTemplates(values: ["exercise": HevyExerciseTemplate(
                id: "exercise", title: "Recorded exercise", type: type,
                primaryMuscleGroup: .chest, secondaryMuscleGroups: [], isCustom: false
            )]),
            scoreStore: SQLiteWorkoutScoreStore(
                database: database, workoutXPFinalizationPolicy: policy,
                now: { committedAt }, user: .owner
            ),
            configuration: BodyweightConfiguration(bodyMassKilograms: 80), scoringVersion: version,
            dropRoll: { 0.999 }
        )
    }

    private func applyEnergy(_ database: IronroadDatabase, workoutID: String, numerator: Int, denominator: Int) async throws {
        try await database.writer.write { db in
            try db.execute(sql: """
                UPDATE recovery_energy_xp_outcome
                SET status = 'applied', pre_workout_balance = 100, tier = 'freshLegs',
                    multiplier_numerator = ?, multiplier_denominator = ?, energy_rules_version = 1,
                    store_instance_id = 'agreement-test', ledger_revision = 1, workout_cursor = 1,
                    computed_at = ?, evidence_status = 'complete', finalized_at = ?
                WHERE user_id = 'owner' AND workout_id = ?
                """, arguments: [numerator, denominator, date.timeIntervalSince1970, date.timeIntervalSince1970, workoutID])
        }
    }

    private struct Snapshot {
        let xp: [String: Double]
        let sets: [String: Double]
        let bests: [String: LiftingXP.RollingBest]
        let totals: [SkillTotals]
    }

    private func snapshot(_ database: IronroadDatabase) async throws -> Snapshot {
        let (xp, sets) = try await database.writer.read { db in
            let xpRows = try Row.fetchAll(db, sql: "SELECT workout_id, skill, kind, xp FROM xp_event WHERE user_id = 'owner'")
            let setRows = try Row.fetchAll(db, sql: "SELECT workout_id, exercise_index, set_index, skill, xp FROM workout_set_xp WHERE user_id = 'owner'")
            return (
                Dictionary(uniqueKeysWithValues: xpRows.map { row in
                    ("\(row["workout_id"] as String)/\(row["skill"] as String)/\(row["kind"] as String)", row["xp"] as Double)
                }),
                Dictionary(uniqueKeysWithValues: setRows.map { row in
                    ("\(row["workout_id"] as String)/\(row["exercise_index"] as Int)/\(row["set_index"] as Int)/\(row["skill"] as String)", row["xp"] as Double)
                })
            )
        }
        return Snapshot(
            xp: xp, sets: sets,
            bests: try await SQLiteRollingBestStore(database: database).bests(forExerciseIDs: ["exercise"], for: .owner),
            totals: try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        )
    }

    private func expectSame(_ before: Snapshot, _ after: Snapshot) {
        #expect(before.xp.keys.sorted() == after.xp.keys.sorted())
        for (key, value) in before.xp { #expect(abs(value - (after.xp[key] ?? -1)) < 1e-9) }
        #expect(before.sets.keys.sorted() == after.sets.keys.sorted())
        for (key, value) in before.sets { #expect(abs(value - (after.sets[key] ?? -1)) < 1e-9) }
        #expect(before.bests == after.bests)
        #expect(before.totals == after.totals)
    }
}

private struct AgreementTemplates: ExerciseTemplateProviding {
    let values: [String: HevyExerciseTemplate]
    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        values.filter { ids.contains($0.key) }
    }
}
