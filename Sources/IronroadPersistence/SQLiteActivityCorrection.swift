import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer

public enum SQLiteActivityCorrectionError: Error, Equatable {
    case workoutNotFound
    case workoutDeleted
    case workoutAlreadyScoresActivities
    case templateNotMapped
    case rowAlreadyCorrected
    case digestMismatch
}

/// Sums counted-set values the same way `HevyActivityAdapter.total` does:
/// `nil` if any counted set lacks the figure, `.nan` if any is unreadable, so
/// the scorer refuses the row rather than summing it smaller.
private func total(_ values: [Double?]) -> Double? {
    var sum = 0.0
    for value in values {
        guard let value else { return nil }
        guard value.isFinite, value >= 0 else { return .nan }
        sum += value
    }
    return sum
}

/// Task 5: reads only stored rows (`workout_log`, `workout_exercise.template_id`,
/// `workout_set` `set_type`/`distance_metres`/`duration_seconds`, and the
/// cached `exercise_template` row for the template's type) and rebuilds the
/// record with stage 2's own aggregation rule
/// (`HevyActivityAdapter.activityByTemplateID`/`.rows`: counted sets are
/// `normal`/`failure`/`dropset`; distance only counts when the template is
/// `distance_duration` typed) — no Hevy fetch, live or otherwise.
func previewActivityCorrection(
    workoutID: String, exerciseIndex: Int, in db: Database, for user: UserID
) throws -> ActivityCorrectionPreview {
    guard try Bool.fetchOne(db, sql: """
        SELECT EXISTS(SELECT 1 FROM workout_log WHERE user_id = ? AND workout_id = ?)
        """, arguments: [user.rawValue, workoutID]) == true else {
        throw SQLiteActivityCorrectionError.workoutNotFound
    }

    guard let exerciseRow = try Row.fetchOne(db, sql: """
        SELECT template_id FROM workout_exercise WHERE user_id = ? AND workout_id = ? AND exercise_index = ?
        """, arguments: [user.rawValue, workoutID, exerciseIndex]),
          let templateID = exerciseRow["template_id"] as String?,
          let activity = HevyActivityAdapter.activityByTemplateID[templateID]
    else {
        throw SQLiteActivityCorrectionError.templateNotMapped
    }
    // No `exercise_template` join for "does this template measure
    // distance": the plan's own read set is `workout_log`,
    // `workout_exercise.template_id` and `workout_set`'s three columns
    // only, and the cache is not guaranteed populated for an older
    // workout. `HevyActivityAdapter.rows` gates on the template's cached
    // `type` only to avoid trusting a stray distance figure on a
    // duration-only template; stored `distance_metres` is already `NULL`
    // for any set Hevy itself never recorded one on, which is every set
    // under a duration-only template in practice, so reading it directly
    // reaches the same evidence without that join.
    let sets = try Row.fetchAll(db, sql: """
        SELECT set_type, distance_metres, duration_seconds FROM workout_set
        WHERE user_id = ? AND workout_id = ? AND exercise_index = ?
        """, arguments: [user.rawValue, workoutID, exerciseIndex])
    let counted = sets.filter { row in
        switch HevySetType(rawValue: row["set_type"] as String) {
        case .normal, .failure, .dropset: true
        case .warmup, .unknown: false
        }
    }
    let activeSeconds = total(counted.map { $0["duration_seconds"] as Double? })
    let distanceMetres = total(counted.map { $0["distance_metres"] as Double? })
    let evidence = ActivityCorrectionEvidence(activeSeconds: activeSeconds, distanceMetres: distanceMetres)

    let version = ScoringVersion.v6
    let score = try ActivityScoring.score(
        ActivityEvidence(activity: activity, source: .hevy, activeSeconds: activeSeconds, distanceMetres: distanceMetres),
        version: version
    )
    let baseXPBySkill = score.skillShares.filter { $0.value > 0 }
    let totalsBefore = Dictionary(uniqueKeysWithValues: try readTotals(in: db, for: user).map { ($0.skill, $0) })
    let graded = try WorkoutScoring.grade(baseXPBySkill: baseXPBySkill, version: version, totalsBefore: totalsBefore)

    return ActivityCorrectionPreview(
        workoutID: workoutID, exerciseIndex: exerciseIndex, templateID: templateID, activity: activity,
        evidence: evidence, rulesVersion: version.id, baseXPBySkill: baseXPBySkill,
        creditedXPBySkill: graded.progressionBeforeEnergy,
        secondaryEffects: "none: settled waived, so no drops, pets, clue scrolls, Kinetics or notices"
    )
}

/// Recomputes the preview inside this write transaction and refuses unless
/// its digest matches, the workout exists, is not deleted, is stamped with a
/// version whose `activity` rules are nil (never scored for activities), its
/// template maps, and no `hevy-<workout>-<index>` record exists yet. A
/// second apply with the same `operationID` returns the first result
/// without writing (idempotent by operation, not merely by evidence).
@discardableResult
func applyActivityCorrection(
    workoutID: String, exerciseIndex: Int, digest: String, operationID: String, now: Date,
    settlementFinalizer: SQLiteWorkoutOutcomeFinalizer = SQLiteWorkoutOutcomeFinalizer(),
    settlementEventID: @escaping @Sendable () -> String = makeWorkoutOutcomeEventID,
    bodyMassResolver: @escaping ProjectionBodyMassResolver,
    in db: Database, for user: UserID
) throws -> ActivityCorrectionPreview {
    let causeKey = "correction:\(operationID)"
    if try Bool.fetchOne(db, sql: """
        SELECT EXISTS(SELECT 1 FROM activity_revision WHERE user_id = ? AND cause_key = ?)
        """, arguments: [user.rawValue, causeKey]) == true {
        // Recomputing rereads the same stored, now-corrected rows, so this
        // reproduces the first apply's result exactly, without touching the
        // database a second time.
        return try previewActivityCorrection(workoutID: workoutID, exerciseIndex: exerciseIndex, in: db, for: user)
    }

    let preview = try previewActivityCorrection(workoutID: workoutID, exerciseIndex: exerciseIndex, in: db, for: user)
    guard preview.digest == digest else { throw SQLiteActivityCorrectionError.digestMismatch }

    guard let workoutRow = try Row.fetchOne(db, sql: """
        SELECT started_at, ended_at, deleted_at, scoring_version FROM workout_log WHERE user_id = ? AND workout_id = ?
        """, arguments: [user.rawValue, workoutID]) else {
        throw SQLiteActivityCorrectionError.workoutNotFound
    }
    guard (workoutRow["deleted_at"] as Double?) == nil else {
        throw SQLiteActivityCorrectionError.workoutDeleted
    }
    let storedVersionID: Int = workoutRow["scoring_version"]
    guard let storedVersion = ScoringVersion.supported(id: storedVersionID), storedVersion.activity == nil else {
        throw SQLiteActivityCorrectionError.workoutAlreadyScoresActivities
    }
    let recordID = ActivityAwards.hevyRecordID(workoutID: workoutID, exerciseIndex: exerciseIndex)
    guard try Bool.fetchOne(db, sql: """
        SELECT EXISTS(SELECT 1 FROM activity_record WHERE user_id = ? AND record_id = ?)
        """, arguments: [user.rawValue, recordID]) == false else {
        throw SQLiteActivityCorrectionError.rowAlreadyCorrected
    }

    let endedAt = Date(timeIntervalSince1970: workoutRow["ended_at"] as Double)
    let startedAt = (workoutRow["started_at"] as Double?).map(Date.init(timeIntervalSince1970:))
    let record = ActivityRecord(
        recordID: recordID, source: .hevy, sourceWorkoutID: workoutID, activity: preview.activity,
        windowStart: startedAt ?? endedAt, windowEnd: endedAt, windowIsExact: false, occurredAt: endedAt,
        activeSeconds: preview.evidence.activeSeconds, elapsedSeconds: nil,
        distanceMetres: preview.evidence.distanceMetres, averageWatts: nil
    )
    let request = ActivityAwardRequest(record: record, rulesVersion: preview.rulesVersion)
    let resolution = try resolveActivity(
        request, causeKey: causeKey, recordedAt: now, settleImmediately: false,
        foundingCause: .correction, bodyMassResolver: bodyMassResolver, in: db, for: user
    )
    guard case .founded = resolution.kind, let anchor = resolution.replayAnchor else {
        // The pre-check above already refused an existing record; reaching
        // anything but `.founded` here would be a race inside this one
        // write transaction, which GRDB's serial writer rules out.
        throw SQLiteActivityCorrectionError.rowAlreadyCorrected
    }
    try performReplay(anchor: min(endedAt, anchor), reason: .activityRevision, now: now, in: db, for: user,
                      bodyMassResolver: bodyMassResolver)
    // Owner decision 2 (Loot 2): the 19 September correction settles waived
    // — backpay is XP only, never a loot roll.
    try settleActivity(request.activityID, now: now, finalizer: settlementFinalizer, eventIDGenerator: settlementEventID,
                       waive: true, bodyMassResolver: bodyMassResolver, in: db, for: user)
    return preview
}

/// The public entry point the `ironroad-server activity-correction`
/// subcommand calls — the executable module cannot see the internal
/// `preview`/`applyActivityCorrection` functions above directly, exactly as
/// `SQLiteProjectionStore.rescore` is `rescore`'s own public door.
public struct SQLiteActivityCorrectionStore: Sendable {
    private let database: IronroadDatabase
    private let bodyMassResolver: ProjectionBodyMassResolver
    private let deliveryCreationEnabled: Bool

    public init(
        database: IronroadDatabase,
        bodyMassResolver: @escaping ProjectionBodyMassResolver,
        deliveryCreationEnabled: Bool = false
    ) {
        self.database = database
        self.bodyMassResolver = bodyMassResolver
        self.deliveryCreationEnabled = deliveryCreationEnabled
    }

    public func preview(workoutID: String, exerciseIndex: Int, for user: UserID) async throws -> ActivityCorrectionPreview {
        try await database.writer.read { db in
            try previewActivityCorrection(workoutID: workoutID, exerciseIndex: exerciseIndex, in: db, for: user)
        }
    }

    public func apply(
        workoutID: String, exerciseIndex: Int, digest: String, operationID: String, now: Date, for user: UserID
    ) async throws -> ActivityCorrectionPreview {
        try await database.writer.write { db in
            try applyActivityCorrection(
                workoutID: workoutID, exerciseIndex: exerciseIndex, digest: digest, operationID: operationID, now: now,
                settlementFinalizer: SQLiteWorkoutOutcomeFinalizer(deliveryCreationEnabled: deliveryCreationEnabled),
                bodyMassResolver: bodyMassResolver, in: db, for: user
            )
        }
    }
}
