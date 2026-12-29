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
    /// Review fix (finding 8, PR #228, 28 Sep 2026): the corrected
    /// activity's own settlement must waive (owner decision 2: backpay is
    /// XP only, never a loot roll). `settleActivity` returns `nil` without
    /// writing when the parent Hevy workout's Energy is still `pending`
    /// (the hold check runs before the waive branch) — apply used to
    /// ignore that `nil`, so a pending-Energy correction would leave
    /// nothing settled and the later sweep would settle it for real
    /// (`.deadline`), rolling loot a backpay must never roll.
    case settlementNotWaived
    /// Review fix (finding 7, PR #228, 28 Sep 2026): a second apply under
    /// the same `operationID` recomputes and returns the stored result
    /// for its own recorded workout/exercise/digest rather than for
    /// whatever `--workout`/`--exercise` the repeat call happened to pass —
    /// this refuses when the repeat names a different target.
    case operationTargetMismatch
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

/// The immutable facts a correction's preview and digest are built from:
/// the evidence read straight from stored rows, never re-derived from a
/// live Hevy fetch or from today's skill levels. Shared by `preview` (which
/// adds a dry-run replay's real figures on top) and `apply`'s idempotent
/// replay (which recomputes exactly these to confirm a repeat still names
/// the same row, then reads its stored real figures instead of
/// re-approximating them).
private struct CorrectionFacts {
    let templateID: String
    let activity: ActivityType
    let evidence: ActivityCorrectionEvidence
    let rulesVersion: Int
    let baseXPBySkill: [Skill: Double]
    let digest: String
}

/// Task 5: reads only stored rows (`workout_log`, `workout_exercise.template_id`,
/// `workout_set` `set_type`/`distance_metres`/`duration_seconds`, and the
/// cached `exercise_template` row for the template's type) and rebuilds the
/// record with stage 2's own aggregation rule
/// (`HevyActivityAdapter.activityByTemplateID`/`.rows`: counted sets are
/// `normal`/`failure`/`dropset`; distance only counts when the template is
/// `distance_duration` typed) — no Hevy fetch, live or otherwise.
private func correctionFacts(
    workoutID: String, exerciseIndex: Int, in db: Database, for user: UserID
) throws -> CorrectionFacts {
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
    let distanceMetres = HevyActivityAdapter.scoredDistance(
        total(counted.map { $0["distance_metres"] as Double? }), templateID: templateID
    )
    let evidence = ActivityCorrectionEvidence(activeSeconds: activeSeconds, distanceMetres: distanceMetres)

    let version = ScoringVersion.v6
    let score = try ActivityScoring.score(
        ActivityEvidence(activity: activity, source: .hevy, activeSeconds: activeSeconds, distanceMetres: distanceMetres),
        version: version
    )
    let baseXPBySkill = score.skillShares.filter { $0.value > 0 }
    let digest = ActivityCorrectionPreview.digest(
        workoutID: workoutID, exerciseIndex: exerciseIndex, templateID: templateID,
        evidence: evidence, rulesVersion: version.id, baseXPBySkill: baseXPBySkill
    )
    return CorrectionFacts(
        templateID: templateID, activity: activity, evidence: evidence,
        rulesVersion: version.id, baseXPBySkill: baseXPBySkill, digest: digest
    )
}

/// Every skill's earned XP, summed per workout id, across the whole account
/// — the before/after snapshot a dry run or a real apply diffs to learn
/// exactly what it changed (review fix, findings 1(b) and 4, PR #228, 28
/// Sep 2026). Raw `xp_event.xp`: the same figure `readTotals` and
/// `readWorkoutAttributions` project through the Energy rational when
/// Energy is not neutral, but a snapshot diff only needs one consistent
/// figure to subtract, and production's `immediateNeutral` policy makes
/// this exact either way.
private func earnedSkillTotalsByWorkout(in db: Database, for user: UserID) throws -> [String: [Skill: Double]] {
    var totals: [String: [Skill: Double]] = [:]
    for row in try Row.fetchAll(db, sql: """
        SELECT workout_id, skill, SUM(xp) AS xp FROM xp_event
        WHERE user_id = ? AND kind = 'earned'
        GROUP BY workout_id, skill
        """, arguments: [user.rawValue]) {
        guard let skill = Skill(rawValue: row["skill"] as String) else { continue }
        totals[row["workout_id"] as String, default: [:]][skill] = row["xp"]
    }
    return totals
}

/// `after` minus `before`, for `activityID` alone (what the correction
/// itself credited) and summed by skill across every *other* workout id
/// (the knock-on a later session's own level multiplier picks up from the
/// backpay — inherent to replay-based backpay, per finding 1(b): real,
/// expected, and must be disclosed, not eliminated). Zero deltas are
/// dropped so an unaffected skill never appears with a spurious "+0".
private func correctionDeltas(
    activityID: String, before: [String: [Skill: Double]], after: [String: [Skill: Double]]
) -> (credited: [Skill: Double], knockOn: [Skill: Double]) {
    var knockOn: [Skill: Double] = [:]
    for workoutID in Set(before.keys).union(after.keys) where workoutID != activityID {
        let beforeSkills = before[workoutID] ?? [:]
        let afterSkills = after[workoutID] ?? [:]
        for skill in Set(beforeSkills.keys).union(afterSkills.keys) {
            let delta = (afterSkills[skill] ?? 0) - (beforeSkills[skill] ?? 0)
            if delta != 0 { knockOn[skill, default: 0] += delta }
        }
    }
    let credited = after[activityID] ?? [:]
    return (credited, knockOn)
}

/// The one shared mutation: founds the corrected activity's record,
/// replays from its placement and settles it waived — exactly what apply
/// commits for real, and exactly what preview's dry run below rolls back.
/// Kept as one function so the two paths can never drift onto two
/// different mutations (review fix, findings 1(b)/4, PR #228, 28 Sep
/// 2026).
private func performCorrectionMutation(
    workoutID: String, exerciseIndex: Int, facts: CorrectionFacts, causeKey: String, now: Date,
    settlementFinalizer: SQLiteWorkoutOutcomeFinalizer, settlementEventID: @escaping @Sendable () -> String,
    bodyMassResolver: @escaping ProjectionBodyMassResolver, in db: Database, for user: UserID
) throws -> String {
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
        recordID: recordID, source: .hevy, sourceWorkoutID: workoutID, activity: facts.activity,
        windowStart: startedAt ?? endedAt, windowEnd: endedAt, windowIsExact: false, occurredAt: endedAt,
        activeSeconds: facts.evidence.activeSeconds, elapsedSeconds: nil,
        distanceMetres: facts.evidence.distanceMetres, averageWatts: nil
    )
    let request = ActivityAwardRequest(record: record, rulesVersion: facts.rulesVersion)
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
    let previouslyVisible = try visibleEnergyHistoryActivityIDs(in: db, for: user)
    try performReplay(anchor: min(endedAt, anchor), reason: .activityRevision, now: now, in: db, for: user,
                      bodyMassResolver: bodyMassResolver)
    // Owner decision 2 (Loot 2): the 19 September correction settles waived
    // — backpay is XP only, never a loot roll. Review fix (finding 8,
    // PR #228): a `nil` result (the parent Hevy workout's Energy is still
    // pending, so settlement held) or any cause but `.waived` must refuse
    // rather than silently leave the activity unsettled.
    guard try settleActivity(
        request.activityID, now: now, finalizer: settlementFinalizer, eventIDGenerator: settlementEventID,
        waive: true, bodyMassResolver: bodyMassResolver, in: db, for: user
    ) == .waived else {
        throw SQLiteActivityCorrectionError.settlementNotWaived
    }
    try capturePublishedActivityEnergyHistory(excluding: previouslyVisible, at: now, in: db, for: user)
    return request.activityID
}

/// The public entry point's `preview`: the base facts plus a dry run of the
/// exact mutation `apply` would commit, rolled back before returning
/// (review fix, findings 1(b) and 4, PR #228, 28 Sep 2026) — so
/// `creditedXPBySkill` is what apply will actually credit (at the
/// correction's real, historical placement, through the same replay), not
/// an approximation read from today's levels, and `knockOnXPBySkill`
/// discloses every other workout's own level-multiplier drift the backpay
/// causes, which the operator reads before deciding whether to apply it.
/// The causeKey is synthetic and never collides with a real operation's:
/// the whole mutation rolls back regardless.
func previewActivityCorrection(
    workoutID: String, exerciseIndex: Int, now: Date,
    settlementFinalizer: SQLiteWorkoutOutcomeFinalizer = SQLiteWorkoutOutcomeFinalizer(),
    settlementEventID: @escaping @Sendable () -> String = makeWorkoutOutcomeEventID,
    bodyMassResolver: @escaping ProjectionBodyMassResolver,
    in db: Database, for user: UserID
) throws -> ActivityCorrectionPreview {
    let facts = try correctionFacts(workoutID: workoutID, exerciseIndex: exerciseIndex, in: db, for: user)
    let before = try earnedSkillTotalsByWorkout(in: db, for: user)
    // The `after` snapshot and the deltas built from it must be read
    // *inside* the savepoint, before it rolls back — reading them after
    // `inSavepoint` returns would see the mutation already undone, and
    // both figures would come back empty (the bug that shipped first:
    // `creditedXPBySkill`/`knockOnXPBySkill` were always `[:]`).
    var deltas: (credited: [Skill: Double], knockOn: [Skill: Double]) = ([:], [:])
    try db.inSavepoint {
        let activityID = try performCorrectionMutation(
            workoutID: workoutID, exerciseIndex: exerciseIndex, facts: facts,
            causeKey: "correction-preview:\(workoutID):\(exerciseIndex):\(now.timeIntervalSince1970)", now: now,
            settlementFinalizer: settlementFinalizer, settlementEventID: settlementEventID,
            bodyMassResolver: bodyMassResolver, in: db, for: user
        )
        let after = try earnedSkillTotalsByWorkout(in: db, for: user)
        deltas = correctionDeltas(activityID: activityID, before: before, after: after)
        return .rollback
    }
    return ActivityCorrectionPreview(
        workoutID: workoutID, exerciseIndex: exerciseIndex, templateID: facts.templateID, activity: facts.activity,
        evidence: facts.evidence, rulesVersion: facts.rulesVersion, baseXPBySkill: facts.baseXPBySkill,
        creditedXPBySkill: deltas.credited, knockOnXPBySkill: deltas.knockOn,
        secondaryEffects: "none: settled waived, so no drops, pets, clue scrolls, Kinetics or notices"
    )
}

/// Recomputes the digest inside this write transaction and refuses unless
/// it matches, the workout exists, is not deleted, is stamped with a
/// version whose `activity` rules are nil (never scored for activities),
/// its template maps, and no `hevy-<workout>-<index>` record exists yet.
///
/// A second apply with the same `operationID` (review fix, finding 7, PR
/// #228, 28 Sep 2026) reads its stored row from `activity_correction_operation`
/// rather than recomputing: refuses if this call names a different
/// workout/exercise/digest than what that operation actually applied, and
/// otherwise returns exactly that operation's real, historical figures —
/// never a fresh approximation at today's levels, which would silently stop
/// reproducing the first apply's result the moment anything else changed
/// the operator's totals.
@discardableResult
func applyActivityCorrection(
    workoutID: String, exerciseIndex: Int, digest: String, operationID: String, now: Date,
    settlementFinalizer: SQLiteWorkoutOutcomeFinalizer = SQLiteWorkoutOutcomeFinalizer(),
    settlementEventID: @escaping @Sendable () -> String = makeWorkoutOutcomeEventID,
    bodyMassResolver: @escaping ProjectionBodyMassResolver,
    in db: Database, for user: UserID
) throws -> ActivityCorrectionPreview {
    if let stored = try Row.fetchOne(db, sql: """
        SELECT workout_id, exercise_index, digest, activity_id, credited_xp_json, knock_on_xp_json
        FROM activity_correction_operation WHERE user_id = ? AND operation_id = ?
        """, arguments: [user.rawValue, operationID]) {
        let storedWorkoutID: String = stored["workout_id"]
        let storedExerciseIndex: Int = stored["exercise_index"]
        let storedDigest: String = stored["digest"]
        guard storedWorkoutID == workoutID, storedExerciseIndex == exerciseIndex, storedDigest == digest else {
            throw SQLiteActivityCorrectionError.operationTargetMismatch
        }
        let facts = try correctionFacts(workoutID: workoutID, exerciseIndex: exerciseIndex, in: db, for: user)
        let decoder = JSONDecoder()
        let credited = try decoder.decode([String: Double].self, from: Data((stored["credited_xp_json"] as String).utf8))
        let knockOn = try decoder.decode([String: Double].self, from: Data((stored["knock_on_xp_json"] as String).utf8))
        return ActivityCorrectionPreview(
            workoutID: workoutID, exerciseIndex: exerciseIndex, templateID: facts.templateID, activity: facts.activity,
            evidence: facts.evidence, rulesVersion: facts.rulesVersion, baseXPBySkill: facts.baseXPBySkill,
            creditedXPBySkill: try skillKeyed(credited), knockOnXPBySkill: try skillKeyed(knockOn),
            secondaryEffects: "none: settled waived, so no drops, pets, clue scrolls, Kinetics or notices"
        )
    }

    let facts = try correctionFacts(workoutID: workoutID, exerciseIndex: exerciseIndex, in: db, for: user)
    guard facts.digest == digest else { throw SQLiteActivityCorrectionError.digestMismatch }

    let before = try earnedSkillTotalsByWorkout(in: db, for: user)
    let activityID = try performCorrectionMutation(
        workoutID: workoutID, exerciseIndex: exerciseIndex, facts: facts,
        causeKey: "correction:\(operationID)", now: now,
        settlementFinalizer: settlementFinalizer, settlementEventID: settlementEventID,
        bodyMassResolver: bodyMassResolver, in: db, for: user
    )
    let after = try earnedSkillTotalsByWorkout(in: db, for: user)
    let deltas = correctionDeltas(activityID: activityID, before: before, after: after)

    let encoder = JSONEncoder()
    let creditedJSON = String(decoding: try encoder.encode(rawKeyed(deltas.credited)), as: UTF8.self)
    let knockOnJSON = String(decoding: try encoder.encode(rawKeyed(deltas.knockOn)), as: UTF8.self)
    try db.execute(sql: """
        INSERT INTO activity_correction_operation (
            user_id, operation_id, workout_id, exercise_index, digest, activity_id,
            credited_xp_json, knock_on_xp_json, applied_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
        """, arguments: [
            user.rawValue, operationID, workoutID, exerciseIndex, digest, activityID,
            creditedJSON, knockOnJSON, now.timeIntervalSince1970
        ])

    return ActivityCorrectionPreview(
        workoutID: workoutID, exerciseIndex: exerciseIndex, templateID: facts.templateID, activity: facts.activity,
        evidence: facts.evidence, rulesVersion: facts.rulesVersion, baseXPBySkill: facts.baseXPBySkill,
        creditedXPBySkill: deltas.credited, knockOnXPBySkill: deltas.knockOn,
        secondaryEffects: "none: settled waived, so no drops, pets, clue scrolls, Kinetics or notices"
    )
}

private func rawKeyed(_ bySkill: [Skill: Double]) -> [String: Double] {
    Dictionary(uniqueKeysWithValues: bySkill.map { ($0.key.rawValue, $0.value) })
}

private func skillKeyed(_ raw: [String: Double]) throws -> [Skill: Double] {
    try Dictionary(uniqueKeysWithValues: raw.map { key, value -> (Skill, Double) in
        guard let skill = Skill(rawValue: key) else {
            throw SQLiteActivityCorrectionError.workoutNotFound // unreachable: only this file ever writes this column
        }
        return (skill, value)
    })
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

    /// The resolver `ironroad-server`'s two `activity-correction` commands
    /// build (`game/sources/ironroad-server/Entrypoint.swift`), extracted so the
    /// CLI's own wiring is a plain function call onto covered library code
    /// rather than inline construction repeated at each command's call
    /// site. Review fix (finding 1(a), PR #228 review; finding 3, PR #228
    /// re-review, 28 Sep 2026): wraps the raw configured constant in
    /// `SQLiteBodyMassProvider` exactly as `SQLiteStoreSet` does internally
    /// for `rescore` and the live server, so a dated `body_mass_reading`
    /// row wins and the constant is only ever the fallback —
    /// `datedBodyMassResolverPrefersAReadingOverTheConfiguredConstant`
    /// fails if the CLI ever again passes the raw constant straight
    /// through instead of calling this.
    public static func datedBodyMassResolver(
        database: IronroadDatabase, configured: @escaping ProjectionBodyMassResolver
    ) -> ProjectionBodyMassResolver {
        SQLiteBodyMassProvider(database: database, configured: configured).resolver
    }

    public func preview(
        workoutID: String, exerciseIndex: Int, now: Date = Date(), for user: UserID
    ) async throws -> ActivityCorrectionPreview {
        try await database.writer.write { db in
            try previewActivityCorrection(
                workoutID: workoutID, exerciseIndex: exerciseIndex, now: now,
                settlementFinalizer: SQLiteWorkoutOutcomeFinalizer(deliveryCreationEnabled: deliveryCreationEnabled),
                bodyMassResolver: bodyMassResolver, in: db, for: user
            )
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
