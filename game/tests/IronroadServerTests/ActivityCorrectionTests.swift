import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

private struct Templates: ExerciseTemplateProviding {
    let values: [String: HevyExerciseTemplate]
    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] { values.filter { ids.contains($0.key) } }
}

private let bench = HevyExerciseTemplate(id: "bench", title: "Barbell Bench Press", type: "weight_reps",
                                         primaryMuscleGroup: .chest, secondaryMuscleGroups: [.triceps], isCustom: false)
private let rowing = HevyExerciseTemplate(id: "0222DB42", title: "Rowing Machine", type: "distance_duration",
                                          primaryMuscleGroup: .cardio, secondaryMuscleGroups: [], isCustom: false)
// Review fix (finding 9, PR #228, 28 Sep 2026): a bodyweight template (its
// XP depends on resolved body mass) whose skill the correction never pays,
// beside a *weighted* template (mass resolution never touches it, so any
// change can only be the level-multiplier knock-on) whose skill the
// correction does pay — the same pair that isolates the two effects in the
// reviewer's own probe (`ReviewStage5ProbeTests.swift`, findings 1(a)/1(b)).
private let pushUp = HevyExerciseTemplate(id: "pushup", title: "Push Up", type: "reps_only",
                                          primaryMuscleGroup: .chest, secondaryMuscleGroups: [], isCustom: false)
private let barbellRow = HevyExerciseTemplate(id: "bbrow", title: "Barbell Row", type: "weight_reps",
                                              primaryMuscleGroup: .upperBack, secondaryMuscleGroups: [], isCustom: false)

/// The same 19 September shape `game/tests/IronroadPersistenceTests/ActivityIngestIntegrationTests.swift`
/// seeds — duplicated locally rather than shared across test targets, since
/// this file lives in `IronroadServerTests`, not `IronroadPersistenceTests`.
private func incidentWorkout(rowSet: HevySet = HevySet(type: .normal, distanceMeters: 1000, durationSeconds: 300)) -> HevyWorkout {
    HevyWorkout(id: "incident", startTime: "2026-09-19T09:30:00Z", endTime: "2026-09-19T11:00:00Z", exercises: [
        HevyExercise(title: "Bench", exerciseTemplateID: "bench", sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]),
        HevyExercise(title: "Bench", exerciseTemplateID: "bench", sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]),
        HevyExercise(title: "Bench", exerciseTemplateID: "bench", sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]),
        HevyExercise(title: "Bench", exerciseTemplateID: "bench", sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]),
        HevyExercise(title: "Rowing Machine", exerciseTemplateID: "0222DB42", sets: [rowSet]),
    ])
}

/// A second, unrelated Hevy workout with its own cardio row, so
/// `targetedCorrectionLeavesUnrelatedActivitiesUnchanged` has something to
/// prove untouched.
private func otherWorkout() -> HevyWorkout {
    HevyWorkout(id: "other", startTime: "2026-09-20T09:00:00Z", endTime: "2026-09-20T10:00:00Z", exercises: [
        HevyExercise(title: "Bench", exerciseTemplateID: "bench", sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]),
        HevyExercise(title: "Rowing Machine", exerciseTemplateID: "0222DB42",
                    sets: [HevySet(type: .normal, distanceMeters: 800, durationSeconds: 240)]),
    ])
}

private func process(
    _ workout: HevyWorkout, version: ScoringVersion, database: IronroadDatabase,
    resolver: @escaping ProjectionBodyMassResolver = { _, _, _ in 80 }, configured: Double = 80
) async throws {
    try await ScoringWorkoutProcessor(
        fetchWorkout: { _ in workout },
        templates: Templates(values: [
            "bench": bench, "0222DB42": rowing, "pushup": pushUp, "bbrow": barbellRow
        ]),
        // `.immediateNeutral` (production's own policy, `fly.toml`): without
        // it Energy for "incident" stays pending, and `settleActivity`
        // silently declines to settle anything founded under it — exactly
        // review blocker 2's shape, reproduced here by a correction that
        // never wrote a settlement row and never threw.
        scoreStore: SQLiteWorkoutScoreStore(database: database, bodyMassResolver: resolver,
                                            workoutXPFinalizationPolicy: .immediateNeutral, user: .owner,
                                            pilotDropRoll: { 0.999 }),
        configuration: BodyweightConfiguration(bodyMassKilograms: configured),
        scoringVersion: version, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }
    ).process(workoutID: workout.id!)
}

private func store(_ database: IronroadDatabase, resolver: @escaping ProjectionBodyMassResolver = { _, _, _ in 80 }) -> SQLiteActivityCorrectionStore {
    SQLiteActivityCorrectionStore(database: database, bodyMassResolver: resolver)
}

/// Review fix (finding 9, PR #228, 28 Sep 2026): the one dated weigh-in a
/// production-shaped history has, read by `SQLiteBodyMassProvider` exactly
/// as `game/sources/ironroad-server/Entrypoint.swift`'s correction commands now
/// build their own resolver — the fix for finding 1(a). 95 kg deliberately
/// differs from the constant `configured: 80` fallback, so any read of the
/// fallback instead of this row is visible.
private func seedDatedWeighIn(_ database: IronroadDatabase, kilograms: Double = 95) async throws {
    try await database.writer.write { db in
        try db.execute(sql: """
            INSERT INTO body_mass_reading (user_id, reading_id, kilograms, measured_at, source, received_at)
            VALUES ('owner', 'weigh-1', ?, ?, 'manual', ?)
            """, arguments: [kilograms, HevyTimestamp.parse("2026-09-01T07:00:00Z")!.timeIntervalSince1970,
                             HevyTimestamp.parse("2026-09-01T07:00:00Z")!.timeIntervalSince1970])
    }
}

/// A Hevy workout dated after the 19 September correction, with a
/// bodyweight exercise sharing no skill with it (Push Up, chest) beside a
/// weighted one that does (Barbell Row, upper back — Rowing's activity
/// scoring pays Conditioning, Back, Hamstrings and Core).
private func laterWorkout() -> HevyWorkout {
    HevyWorkout(id: "later", startTime: "2026-09-21T09:00:00Z", endTime: "2026-09-21T10:00:00Z", exercises: [
        HevyExercise(title: "Push Up", exerciseTemplateID: "pushup",
                    sets: Array(repeating: HevySet(type: .normal, reps: 15), count: 3)),
        HevyExercise(title: "Barbell Row", exerciseTemplateID: "bbrow",
                    sets: Array(repeating: HevySet(type: .normal, weightKg: 70, reps: 8), count: 3))
    ])
}

private func earnedXP(_ database: IronroadDatabase, workoutID: String) async throws -> [Skill: Double] {
    try await database.writer.read { db in
        try Row.fetchAll(db, sql: "SELECT skill, SUM(xp) AS xp FROM xp_event WHERE workout_id = ? AND kind = 'earned' GROUP BY skill",
                         arguments: [workoutID])
            .reduce(into: [Skill: Double]()) { result, row in
                guard let skill = Skill(rawValue: row["skill"] as String) else { return }
                result[skill] = row["xp"]
            }
    }
}

@Suite("Activity correction: the one previewed 19 September row")
struct ActivityCorrectionTests {

    @Test func previewReadsOnlyStoredEvidence() async throws {
        let database = try IronroadDatabase.inMemory()
        try await process(incidentWorkout(), version: .v5, database: database)
        // No fetch closure of any kind reaches `preview` — its only inputs
        // are the database and the workout/exercise identifiers.
        let preview = try await store(database).preview(workoutID: "incident", exerciseIndex: 4, for: .owner)
        #expect(preview.evidence.distanceMetres == 1000)
        #expect(preview.evidence.activeSeconds == 300)
        #expect(preview.baseXPBySkill[.conditioning] == 700)
        #expect(preview.templateID == "0222DB42")
        #expect(preview.activity == .rowing)
    }

    @Test func correctionPreviewDigestMustMatch() async throws {
        let database = try IronroadDatabase.inMemory()
        try await process(incidentWorkout(), version: .v5, database: database)
        let staleDigest = try await store(database).preview(workoutID: "incident", exerciseIndex: 4, for: .owner).digest
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE workout_set SET distance_metres = 1100 WHERE workout_id = 'incident' AND exercise_index = 4")
        }
        await #expect(throws: SQLiteActivityCorrectionError.digestMismatch) {
            try await store(database).apply(workoutID: "incident", exerciseIndex: 4, digest: staleDigest,
                                            operationID: "op-stale", now: Date(timeIntervalSince1970: 1_790_000_000), for: .owner)
        }
        let activityCount = try await database.writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity")! }
        #expect(activityCount == 0, "a digest mismatch must write nothing")
    }

    @Test func correctionIsIdempotentByOperation() async throws {
        let database = try IronroadDatabase.inMemory()
        try await process(incidentWorkout(), version: .v5, database: database)
        let digest = try await store(database).preview(workoutID: "incident", exerciseIndex: 4, for: .owner).digest
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        _ = try await store(database).apply(workoutID: "incident", exerciseIndex: 4, digest: digest,
                                            operationID: "activity-correction-2026-09-19-row", now: now, for: .owner)
        _ = try await store(database).apply(workoutID: "incident", exerciseIndex: 4, digest: digest,
                                            operationID: "activity-correction-2026-09-19-row", now: now, for: .owner)
        let (activityCount, revisionCount) = try await database.writer.read { db in
            (try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity")!,
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity_revision WHERE cause = 'correction'")!)
        }
        #expect(activityCount == 1)
        #expect(revisionCount == 1)
    }

    @Test func targetedCorrectionLeavesUnrelatedActivitiesUnchanged() async throws {
        let database = try IronroadDatabase.inMemory()
        try await process(incidentWorkout(), version: .v5, database: database)
        try await process(otherWorkout(), version: .v6, database: database) // its own, unrelated, real activity
        let before = try await database.writer.read { db in
            (try Row.fetchAll(db, sql: """
                SELECT activity_id, skill, base_xp FROM activity_award_skill
                WHERE activity_id != 'activity-hevy-incident-4' ORDER BY activity_id, skill
                """).map(\.description),
             try Row.fetchAll(db, sql: """
                SELECT workout_id, exercise_index, set_index, skill, xp FROM workout_set_xp
                WHERE workout_id = 'other' ORDER BY exercise_index, set_index, skill
                """).map(\.description))
        }
        let digest = try await store(database).preview(workoutID: "incident", exerciseIndex: 4, for: .owner).digest
        _ = try await store(database).apply(workoutID: "incident", exerciseIndex: 4, digest: digest,
                                            operationID: "activity-correction-2026-09-19-row",
                                            now: Date(timeIntervalSince1970: 1_790_000_000), for: .owner)
        let after = try await database.writer.read { db in
            (try Row.fetchAll(db, sql: """
                SELECT activity_id, skill, base_xp FROM activity_award_skill
                WHERE activity_id != 'activity-hevy-incident-4' ORDER BY activity_id, skill
                """).map(\.description),
             try Row.fetchAll(db, sql: """
                SELECT workout_id, exercise_index, set_index, skill, xp FROM workout_set_xp
                WHERE workout_id = 'other' ORDER BY exercise_index, set_index, skill
                """).map(\.description))
        }
        #expect(before == after)
    }

    /// Review fix (finding 1(a), PR #228, 28 Sep 2026): the CLI's own
    /// resolver construction (`SQLiteBodyMassProvider` wrapping the
    /// configured constant, exactly as `game/sources/ironroad-server/Entrypoint.swift`
    /// now builds it) must read the dated weigh-in, not the constant. A
    /// later bodyweight workout that trains a skill the correction never
    /// pays (Push Up → chest; Rowing's activity scoring pays Conditioning,
    /// Back, Hamstrings and Core) can only move if the wrong mass regraded
    /// it — the same shape as the reviewer's own probe, which found Chest
    /// moving from 6487.6 to 6657.5 under the old raw-constant resolver.
    @Test func correctionUsesTheDatedResolverForABodyweightSkillItNeverPays() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedDatedWeighIn(database, kilograms: 95)
        let dated = SQLiteBodyMassProvider(database: database, configured: { _, _, _ in 80 }).resolver
        try await process(incidentWorkout(), version: .v5, database: database, resolver: dated, configured: 95)
        try await process(laterWorkout(), version: .v5, database: database, resolver: dated, configured: 95)
        try await database.writer.write { db in
            try performReplay(anchor: nil, reason: .devReplay, now: Date(timeIntervalSince1970: 1_790_000_000),
                              in: db, for: .owner, bodyMassResolver: dated)
        }
        let before = try await earnedXP(database, workoutID: "later")
        #expect(before[.chest] ?? 0 > 0, "the fixture must actually credit chest before asserting it never moves")

        let correctionStore = store(database, resolver: dated)
        let digest = try await correctionStore.preview(workoutID: "incident", exerciseIndex: 4, for: .owner).digest
        _ = try await correctionStore.apply(workoutID: "incident", exerciseIndex: 4, digest: digest,
                                            operationID: "activity-correction-2026-09-19-row",
                                            now: Date(timeIntervalSince1970: 1_790_005_000), for: .owner)

        let after = try await earnedXP(database, workoutID: "later")
        #expect(before[.chest] == after[.chest],
            "a bodyweight skill the correction never pays must not move once the dated resolver is honoured")
    }

    /// Review fix (findings 1(b) and 4, PR #228, 28 Sep 2026): the level
    /// multiplier a shared skill picks up from the backpay is real and
    /// expected (it follows from replay-based backpay: crediting Back on
    /// 19 September raises P for every later session that also trains
    /// Back) — the fix is disclosing it accurately, not suppressing it.
    /// `preview.knockOnXPBySkill` must equal what `apply` actually moves
    /// on the other workout, and `preview.creditedXPBySkill` must equal
    /// what `apply` actually credits the corrected activity — both read
    /// from a real dry-run replay now, not an approximation at today's
    /// levels.
    @Test func correctionPreviewDisclosesTheKnockOnAndMatchesWhatApplyWrites() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedDatedWeighIn(database, kilograms: 95)
        let dated = SQLiteBodyMassProvider(database: database, configured: { _, _, _ in 80 }).resolver
        try await process(incidentWorkout(), version: .v5, database: database, resolver: dated, configured: 95)
        try await process(laterWorkout(), version: .v5, database: database, resolver: dated, configured: 95)
        try await database.writer.write { db in
            try performReplay(anchor: nil, reason: .devReplay, now: Date(timeIntervalSince1970: 1_790_000_000),
                              in: db, for: .owner, bodyMassResolver: dated)
        }
        let before = try await earnedXP(database, workoutID: "later")

        let correctionStore = store(database, resolver: dated)
        let preview = try await correctionStore.preview(workoutID: "incident", exerciseIndex: 4, for: .owner)
        #expect(!preview.knockOnXPBySkill.isEmpty,
            "the fixture must actually share a skill (upper back) with the correction to prove disclosure")
        _ = try await correctionStore.apply(workoutID: "incident", exerciseIndex: 4, digest: preview.digest,
                                            operationID: "activity-correction-2026-09-19-row",
                                            now: Date(timeIntervalSince1970: 1_790_005_000), for: .owner)

        let after = try await earnedXP(database, workoutID: "later")
        for (skill, disclosed) in preview.knockOnXPBySkill {
            let actual = (after[skill] ?? 0) - (before[skill] ?? 0)
            #expect(abs(actual - disclosed) < 1e-6,
                "preview disclosed \(disclosed) for \(skill) but apply actually moved it by \(actual)")
        }

        let applied = try await earnedXP(database, workoutID: "activity-hevy-incident-4")
        #expect(applied == preview.creditedXPBySkill,
            "the previewed credited figures must equal what apply actually credited the corrected activity")
    }

    /// Review fix (findings 1(b)/4, PR #228, 28 Sep 2026): preview now runs
    /// the same mutation apply would, inside a transaction it always rolls
    /// back — so it hits this exact guard itself now, before the operator
    /// ever sees a digest to apply with (previously only `apply` refused;
    /// `preview` returned a normal preview for a workout that could never
    /// actually be corrected).
    @Test func correctionRefusesAWorkoutAlreadyScoringActivities() async throws {
        let database = try IronroadDatabase.inMemory()
        // Ingesting at v6 already founds "activity-hevy-incident-4" for
        // real, through the ordinary activity route — one row, before
        // preview ever runs.
        try await process(incidentWorkout(), version: .v6, database: database) // already stamped v6
        let activityCountBefore = try await database.writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity")! }
        await #expect(throws: SQLiteActivityCorrectionError.workoutAlreadyScoresActivities) {
            try await store(database).preview(workoutID: "incident", exerciseIndex: 4, for: .owner)
        }
        let activityCountAfter = try await database.writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity")! }
        #expect(activityCountAfter == activityCountBefore, "a refused preview's dry run must still roll back completely")
    }

    @Test func correctionSettlesWaivedAndRollsNothing() async throws {
        let database = try IronroadDatabase.inMemory()
        try await process(incidentWorkout(), version: .v5, database: database)
        let digest = try await store(database).preview(workoutID: "incident", exerciseIndex: 4, for: .owner).digest
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        _ = try await store(database).apply(workoutID: "incident", exerciseIndex: 4, digest: digest,
                                            operationID: "activity-correction-2026-09-19-row", now: now, for: .owner)
        let (cause, rollCounts) = try await database.writer.read { db in
            (try String.fetchOne(db, sql: "SELECT cause FROM activity_settlement WHERE activity_id = 'activity-hevy-incident-4'"),
             [try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM session_drop_roll WHERE workout_id = 'activity-hevy-incident-4'")!,
              try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM kinetics_forge WHERE workout_id = 'activity-hevy-incident-4'")!,
              try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM skill_pet WHERE source_workout_id = 'activity-hevy-incident-4'")!,
              try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM equipment_pilot_roll WHERE workout_id = 'activity-hevy-incident-4'")!])
        }
        #expect(cause == "waived")
        #expect(rollCounts == [0, 0, 0, 0])
        _ = try await database.writer.write { db in
            try settleDueActivities(now: now.addingTimeInterval(999_999), rules: .init(clueScrollRules: .default, randomEventsEnabled: false, randomEventRules: .default),
                                    finalizer: SQLiteWorkoutOutcomeFinalizer(), bodyMassResolver: { _, _, _ in 80 }, in: db, for: .owner)
        }
        let stillWaived = try await database.writer.read { db in
            try String.fetchOne(db, sql: "SELECT cause FROM activity_settlement WHERE activity_id = 'activity-hevy-incident-4'")
        }
        #expect(stillWaived == "waived", "a later sweep must not re-settle an already-settled activity")
    }

    /// Review fix (finding 3, PR #228 re-review, 28 Sep 2026): a direct test
    /// of `game/sources/ironroad-server/Entrypoint.swift`'s own wiring, which
    /// nothing else in the suite reaches — `Entrypoint.swift` calls exactly
    /// this factory now, so this fails if that call site (or the factory
    /// itself) ever again passes the raw configured constant straight
    /// through instead of wrapping it.
    @Test func datedBodyMassResolverPrefersAReadingOverTheConfiguredConstant() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seedDatedWeighIn(database, kilograms: 95)
        let resolver = SQLiteActivityCorrectionStore.datedBodyMassResolver(
            database: database, configured: { _, _, _ in 80 }
        )
        let resolved = try await database.writer.read { db in
            try resolver(db, Date(timeIntervalSince1970: 1_790_000_000), .owner)
        }
        #expect(resolved == 95, "the dated weigh-in must win over the configured constant")
    }

    /// Review fix (finding 4, PR #228 re-review, 28 Sep 2026): the three
    /// error cases from the correction-tool rewrite had no regression test
    /// of their own — `operationTargetMismatch` (a repeat apply naming a
    /// different workout/exercise/digest than the operation it reused),
    /// `settlementNotWaived` (the parent workout's Energy still pending, so
    /// `settleActivity` returns `nil` rather than `.waived`), and a repeat
    /// apply under a matching target returning exactly the figures the
    /// first apply stored, not a fresh approximation at today's levels.
    @Test func repeatApplyRefusesAMismatchedTargetAndReturnsTheStoredFigures() async throws {
        let database = try IronroadDatabase.inMemory()
        try await process(incidentWorkout(), version: .v5, database: database)
        try await process(otherWorkout(), version: .v5, database: database)
        let digest = try await store(database).preview(workoutID: "incident", exerciseIndex: 4, for: .owner).digest
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        let firstApply = try await store(database).apply(
            workoutID: "incident", exerciseIndex: 4, digest: digest,
            operationID: "activity-correction-2026-09-19-row", now: now, for: .owner
        )

        // A different workout under the same operation id: refused, not
        // silently treated as a fresh apply for the new target.
        await #expect(throws: SQLiteActivityCorrectionError.operationTargetMismatch) {
            try await store(database).apply(
                workoutID: "other", exerciseIndex: 4, digest: "not-a-real-digest",
                operationID: "activity-correction-2026-09-19-row", now: now, for: .owner
            )
        }

        // The same workout, the same digest: returns exactly what the first
        // apply stored, not a fresh read at today's (since-advanced) levels.
        let repeatApply = try await store(database).apply(
            workoutID: "incident", exerciseIndex: 4, digest: digest,
            operationID: "activity-correction-2026-09-19-row", now: now.addingTimeInterval(999_999), for: .owner
        )
        #expect(repeatApply.creditedXPBySkill == firstApply.creditedXPBySkill)
        #expect(repeatApply.knockOnXPBySkill == firstApply.knockOnXPBySkill)

        // "other" was never itself corrected (its Rowing row stays a v5
        // legacy cardio row, never an activity) — the mismatched repeat
        // must not have founded one for it either, leaving only the one
        // real activity the first apply founded for "incident".
        let activityCount = try await database.writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity")! }
        #expect(activityCount == 1, "the mismatched repeat must not have founded an activity for 'other'")
    }

    /// `settleActivity` returns `nil`, not `.waived`, when the corrected
    /// row's parent Hevy workout has not reached a terminal Energy outcome
    /// — apply must refuse rather than leave the activity unsettled for a
    /// later sweep to roll loot for (owner decision 2: backpay is XP only).
    /// Preview shares the same mutation (`performCorrectionMutation`) as
    /// apply, always rolled back, so it hits this exact guard itself first
    /// — the same reason `correctionRefusesAWorkoutAlreadyScoringActivities`
    /// above expects its throw from preview, not apply: there is no valid
    /// digest to reach apply with once preview itself refuses.
    @Test func applyRefusesWhenTheParentWorkoutsEnergyIsStillPending() async throws {
        let database = try IronroadDatabase.inMemory()
        try await ScoringWorkoutProcessor(
            fetchWorkout: { _ in incidentWorkout() },
            templates: Templates(values: ["bench": bench, "0222DB42": rowing]),
            // Genuine pre-v70 history: no terminal score or receipt is created
            // and rewound. The real correction still sees a pending parent.
            scoreStore: LegacyPendingEnergyScoreStore(database: database,
                now: { HevyTimestamp.parse("2026-09-19T11:00:00Z")! }),
            configuration: BodyweightConfiguration(bodyMassKilograms: 80),
            scoringVersion: .v5, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }
        ).process(workoutID: "incident")
        let challenges = try await SQLiteRecoveryEnergyXPStore(database: database)
            .pendingChallenges(limit: 50, for: .owner).challenges
        #expect(challenges.map(\.workoutID) == ["incident"])
        let unpublishedCount = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM game_event WHERE workout_id = 'incident' AND state = 'pending'")!
        }
        #expect(unpublishedCount == 1)
        await #expect(throws: SQLiteActivityCorrectionError.settlementNotWaived) {
            try await store(database).preview(workoutID: "incident", exerciseIndex: 4, for: .owner)
        }
        let (activityCount, operationCount) = try await database.writer.read { db in
            (try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity")!,
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity_correction_operation")!)
        }
        #expect(activityCount == 0, "a refused preview's dry run must still roll back completely")
        #expect(operationCount == 0, "a refused preview must not have stored an operation row")
        #expect(try await SQLiteRecoveryEnergyXPStore(database: database)
            .pendingChallenges(limit: 50, for: .owner).challenges == challenges,
            "the refused dry run must leave the historical parent pending")
    }
}
