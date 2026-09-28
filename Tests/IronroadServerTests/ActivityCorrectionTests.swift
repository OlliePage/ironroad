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

/// The same 19 September shape `Tests/IronroadPersistenceTests/ActivityIngestIntegrationTests.swift`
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

private func process(_ workout: HevyWorkout, version: ScoringVersion, database: IronroadDatabase) async throws {
    try await ScoringWorkoutProcessor(
        fetchWorkout: { _ in workout },
        templates: Templates(values: ["bench": bench, "0222DB42": rowing]),
        // `.immediateNeutral` (production's own policy, `fly.toml`): without
        // it Energy for "incident" stays pending, and `settleActivity`
        // silently declines to settle anything founded under it — exactly
        // review blocker 2's shape, reproduced here by a correction that
        // never wrote a settlement row and never threw.
        scoreStore: SQLiteWorkoutScoreStore(database: database, bodyMassResolver: { _, _, _ in 80 },
                                            workoutXPFinalizationPolicy: .immediateNeutral, user: .owner,
                                            pilotDropRoll: { 0.999 }),
        configuration: BodyweightConfiguration(bodyMassKilograms: 80),
        scoringVersion: version, dropRoll: { 0.999 }
    ).process(workoutID: workout.id!)
}

private func store(_ database: IronroadDatabase) -> SQLiteActivityCorrectionStore {
    SQLiteActivityCorrectionStore(database: database, bodyMassResolver: { _, _, _ in 80 })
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

    @Test func correctionRefusesAWorkoutAlreadyScoringActivities() async throws {
        let database = try IronroadDatabase.inMemory()
        try await process(incidentWorkout(), version: .v6, database: database) // already stamped v6
        let digest = try await store(database).preview(workoutID: "incident", exerciseIndex: 4, for: .owner).digest
        await #expect(throws: SQLiteActivityCorrectionError.workoutAlreadyScoresActivities) {
            try await store(database).apply(workoutID: "incident", exerciseIndex: 4, digest: digest,
                                            operationID: "op", now: Date(timeIntervalSince1970: 1_790_000_000), for: .owner)
        }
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
}
