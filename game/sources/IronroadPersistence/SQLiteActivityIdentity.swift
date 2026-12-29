import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// Threaded through `linkRecord` and `answerActivityQuestion` to prove D5's
/// atomicity: an injected failure after the audit row lands must leave
/// nothing else committed, and a retry must write exactly one revision.
public enum ActivityRevisionFailpoint: Sendable {
    case none
    case afterRevisionRow
}

public enum ActivityRevisionFailpointError: Error, Equatable {
    case injected
}

/// What arrived, once identity (D4) has decided it: a brand-new activity, a
/// sure link, a doubtful one awaiting an answer, or the same record again.
struct ActivityResolution: Equatable {
    enum Kind: Equatable {
        case founded(ActivityScore)
        case linked(activityID: String, revision: Int)
        case pending(activityID: String)
        case duplicate(activityID: String)
    }
    let kind: Kind
    /// Earliest instant the caller's replay must start from; nil for pending and duplicate.
    let replayAnchor: Date?
}

/// Founds, links or holds pending a newly arrived record, in the caller's
/// write transaction. Never rolls loot: that is settlement's job alone
/// (`settleActivity`), called from here once the write below has landed.
@discardableResult
func resolveActivity(_ request: ActivityAwardRequest, causeKey: String, recordedAt: Date,
                     rules: ActivityMatching.Rules = .v1, failpoint: ActivityRevisionFailpoint = .none,
                     settlementRules: HealthSessionRewardRules = HealthSessionRewardRules(clueScrollRules: .default, randomEventsEnabled: false, randomEventRules: .default),
                     settlementFinalizer: SQLiteWorkoutOutcomeFinalizer = SQLiteWorkoutOutcomeFinalizer(),
                     settlementEventID: @escaping @Sendable () -> String = makeWorkoutOutcomeEventID,
                     settleImmediately: Bool = true,
                     // Task 5 (stage 5 plan): the one previewed correction
                     // founds under cause `.correction`, not `.initial`, so
                     // its receipt reads as corrected rather than as an
                     // ordinary ingest. Every other caller keeps the
                     // default.
                     foundingCause: ActivityRevisionCause = .initial,
                     // Re-review, PR #187 (28 Sep 2026): no default, exactly
                     // like `settleActivity`/`answerActivityQuestion` — the
                     // reviewer flagged the old `{ _, _, _ in nil }` default
                     // here as the same trap left open for the next caller,
                     // even though every production caller already passes
                     // its own dated resolver.
                     bodyMassResolver: @escaping ProjectionBodyMassResolver,
                     in db: Database, for user: UserID) throws -> ActivityResolution {
    let record = request.record
    if let existingActivityID = try String.fetchOne(
        db, sql: "SELECT activity_id FROM activity_record WHERE user_id = ? AND record_id = ?",
        arguments: [user.rawValue, record.recordID]
    ) {
        return ActivityResolution(kind: .duplicate(activityID: existingActivityID), replayAnchor: nil)
    }
    switch try matchDecision(for: record, rules: rules, in: db, for: user) {
    case .found:
        guard let score = try writeFoundingActivity(request, cause: foundingCause, causeKey: causeKey, recordedAt: recordedAt, in: db, for: user) else {
            // Ruled out by the duplicate lookup above, inside this same transaction.
            throw SQLiteActivityAwardError.unknownStoredActivity(record.recordID)
        }
        if settleImmediately {
            try settleActivity(request.activityID, now: recordedAt, rules: settlementRules, finalizer: settlementFinalizer,
                               eventIDGenerator: settlementEventID, bodyMassResolver: bodyMassResolver, in: db, for: user)
        }
        return ActivityResolution(kind: .founded(score), replayAnchor: record.occurredAt)
    case .sure(let candidate):
        let (revision, anchor) = try linkRecord(
            record, rulesVersion: request.rulesVersion, toActivity: candidate.activityID,
            cause: .linked, causeKey: causeKey, existingPendingRecord: false,
            recordedAt: recordedAt, failpoint: failpoint,
            settlementRules: settlementRules, settlementFinalizer: settlementFinalizer, settlementEventID: settlementEventID,
            settleImmediately: settleImmediately, bodyMassResolver: bodyMassResolver,
            in: db, for: user
        )
        return ActivityResolution(kind: .linked(activityID: candidate.activityID, revision: revision), replayAnchor: anchor)
    case .doubtful(let candidate):
        try insertActivityRecord(record, activityID: candidate.activityID, rulesVersion: request.rulesVersion,
                                 linkState: .pending, heartRateBaseXP: record.heartRateBaseXP,
                                 recordedAt: recordedAt, in: db, for: user)
        return ActivityResolution(kind: .pending(activityID: candidate.activityID), replayAnchor: nil)
    }
}

/// What a record is to those already here. Another Apple Health recording of
/// the same time is asked about before anything else is tried.
private func matchDecision(for record: ActivityRecord, rules: ActivityMatching.Rules,
                           in db: Database, for user: UserID) throws -> ActivityMatching.Decision {
    if record.source == .health, let double = ActivityMatching.sameSourceDouble(
        newcomer: record, standing: try readStandingHealthRecords(sharingTimeWith: record, in: db, for: user)) {
        return .doubtful(double)
    }
    return ActivityMatching.decide(
        newcomer: record, candidates: try readMatchCandidates(for: record, rules: rules, in: db, for: user), rules: rules)
}

/// The player's Apple Health records of the same kind that share any time with
/// this one and are paid, or stand for a paid one. `readMatchCandidates` leaves
/// out the newcomer's own source.
private func readStandingHealthRecords(sharingTimeWith newcomer: ActivityRecord,
                                       in db: Database, for user: UserID) throws -> [ActivityMatching.Candidate] {
    try Row.fetchAll(db, sql: """
        SELECT * FROM activity_record r
        WHERE r.user_id = ? AND r.activity_type = ? AND r.source = 'health' AND r.record_id <> ?
          AND r.link_state IN ('founding', 'linked', 'separated')
          AND r.window_start < ? AND r.window_end > ?
          AND NOT \(activityIsDeletedSQL("r"))
        """, arguments: [user.rawValue, newcomer.activity.rawValue, newcomer.recordID,
                         newcomer.windowEnd.timeIntervalSince1970, newcomer.windowStart.timeIntervalSince1970]).map { row in
        ActivityMatching.Candidate(record: try decodeActivityRecord(row), activityID: row["activity_id"], isOpenToNewcomerSource: false)
    }
}

/// The matching rule's raw material: every other-source record this
/// newcomer could plausibly be the same effort as. A SQL prefilter narrows
/// to the same activity type, the other source, a linkable state and a
/// timing window with the grace and a day's slack either side; `decide`
/// applies the exact rule.
func readMatchCandidates(for newcomer: ActivityRecord, rules: ActivityMatching.Rules,
                         in db: Database, for user: UserID) throws -> [ActivityMatching.Candidate] {
    let lowerBound = newcomer.windowStart.addingTimeInterval(-rules.timingGraceSeconds - 86_400)
    let upperBound = newcomer.windowEnd.addingTimeInterval(rules.timingGraceSeconds)
    let rows = try Row.fetchAll(db, sql: """
        SELECT r.record_id, r.activity_id, r.source, r.source_workout_id, r.activity_type,
               r.window_start, r.window_end, r.window_is_exact, r.occurred_at, r.active_seconds,
               r.elapsed_seconds, r.distance_metres, r.average_watts, r.heart_rate_base_xp, r.planned_seconds,
               NOT EXISTS (
                   SELECT 1 FROM activity_record other
                   WHERE other.user_id = r.user_id AND other.activity_id = r.activity_id
                     AND other.source = ? AND other.link_state IN ('founding', 'linked', 'pending')
               ) AS is_open
        FROM activity_record r
        WHERE r.user_id = ?
          AND r.activity_type = ?
          AND r.source != ?
          AND r.link_state IN ('founding', 'linked', 'separated')
          AND r.window_end >= ?
          AND r.window_start <= ?
          AND NOT \(activityIsDeletedSQL("r"))
        """, arguments: [newcomer.source.rawValue, user.rawValue, newcomer.activity.rawValue, newcomer.source.rawValue,
                         lowerBound.timeIntervalSince1970, upperBound.timeIntervalSince1970])
    return try rows.map { row in
        let record = try decodeActivityRecord(row)
        return ActivityMatching.Candidate(record: record, activityID: row["activity_id"], isOpenToNewcomerSource: row["is_open"])
    }
}

func readActivityRecord(recordID: String, in db: Database, for user: UserID) throws -> ActivityRecord {
    guard let row = try Row.fetchOne(db, sql: """
        SELECT record_id, source, source_workout_id, activity_type, window_start, window_end, window_is_exact,
               occurred_at, active_seconds, elapsed_seconds, distance_metres, average_watts, heart_rate_base_xp, planned_seconds
        FROM activity_record WHERE user_id = ? AND record_id = ?
        """, arguments: [user.rawValue, recordID]) else {
        throw SQLiteActivityAwardError.unknownStoredActivity(recordID)
    }
    return try decodeActivityRecord(row)
}

private func decodeActivityRecord(_ row: Row) throws -> ActivityRecord {
    let recordID: String = row["record_id"]
    guard let source = ActivitySource(rawValue: row["source"] as String),
          let activity = ActivityType(rawValue: row["activity_type"] as String) else {
        throw SQLiteActivityAwardError.unknownStoredActivity(recordID)
    }
    var record = ActivityRecord(
        recordID: recordID, source: source, sourceWorkoutID: row["source_workout_id"], activity: activity,
        windowStart: Date(timeIntervalSince1970: row["window_start"]), windowEnd: Date(timeIntervalSince1970: row["window_end"]),
        windowIsExact: row["window_is_exact"], occurredAt: Date(timeIntervalSince1970: row["occurred_at"]),
        activeSeconds: row["active_seconds"], elapsedSeconds: row["elapsed_seconds"],
        distanceMetres: row["distance_metres"], averageWatts: row["average_watts"],
        heartRateBaseXP: row["heart_rate_base_xp"]
    )
    record.plannedSeconds = row["planned_seconds"]
    return record
}

/// D4's link: attach the newcomer, recompute who pays the activity from the
/// two records' evidence, and write an audited revision — always, even when
/// the payer does not change (so the receipt can name both sources). Never
/// moves `occurred_at`, `scoring_version`, `rules_version` or
/// `founding_base_xp` (D5).
@discardableResult
func linkRecord(_ record: ActivityRecord, rulesVersion: Int, toActivity activityID: String,
                cause: ActivityRevisionCause, causeKey: String, existingPendingRecord: Bool,
                recordedAt: Date, failpoint: ActivityRevisionFailpoint = .none,
                settlementRules: HealthSessionRewardRules = HealthSessionRewardRules(clueScrollRules: .default, randomEventsEnabled: false, randomEventRules: .default),
                settlementFinalizer: SQLiteWorkoutOutcomeFinalizer = SQLiteWorkoutOutcomeFinalizer(),
                settlementEventID: @escaping @Sendable () -> String = makeWorkoutOutcomeEventID,
                settleImmediately: Bool = true,
                // Re-review, PR #187 (28 Sep 2026): no default; see
                // `resolveActivity`'s own doc comment.
                bodyMassResolver: @escaping ProjectionBodyMassResolver,
                in db: Database, for user: UserID) throws -> (revision: Int, anchor: Date) {
    if existingPendingRecord {
        try db.execute(sql: "UPDATE activity_record SET link_state = 'linked' WHERE user_id = ? AND record_id = ?",
                       arguments: [user.rawValue, record.recordID])
    } else {
        try insertActivityRecord(record, activityID: activityID, rulesVersion: rulesVersion,
                                 linkState: .linked, heartRateBaseXP: record.heartRateBaseXP,
                                 recordedAt: recordedAt, in: db, for: user)
    }
    guard let activityRow = try Row.fetchOne(db, sql: """
        SELECT scored_record_id, revision, occurred_at, rules_version
        FROM activity WHERE user_id = ? AND activity_id = ?
        """, arguments: [user.rawValue, activityID]) else {
        throw SQLiteActivityAwardError.unknownStoredActivity(activityID)
    }
    let currentPayerRecordID: String = activityRow["scored_record_id"]
    let nextRevision = (activityRow["revision"] as Int) + 1
    let occurredAt = Date(timeIntervalSince1970: activityRow["occurred_at"] as Double)
    let activityRulesVersion: Int = activityRow["rules_version"]
    guard let version = ScoringVersion.supported(id: activityRulesVersion), version.activity != nil else {
        throw ActivityScoring.Error.versionHasNoActivityRules(versionID: activityRulesVersion)
    }
    let currentPayer = try readActivityRecord(recordID: currentPayerRecordID, in: db, for: user)
    let newPayer = ActivityMatching.payingRecord(currentPayer, record, rules: version.activity!)
    let earlier = newPayer.activity.isFlexibility
        ? try flexibilityMinutesEarlier(than: occurredAt, excludingActivityID: activityID, in: db, for: user)
        : 0
    let score = try ActivityScoring.score(newPayer.evidence(flexibilityMinutesEarlierToday: earlier), version: version)
    try reviseActivity(activityID, revision: nextRevision, paidBy: newPayer.recordID, score: score,
                       cause: cause, causeKey: causeKey, at: recordedAt, in: db, for: user)
    if failpoint == .afterRevisionRow { throw ActivityRevisionFailpointError.injected }
    if settleImmediately {
        try settleActivity(activityID, now: recordedAt, rules: settlementRules, finalizer: settlementFinalizer,
                           eventIDGenerator: settlementEventID, bodyMassResolver: bodyMassResolver, in: db, for: user)
    }
    return (nextRevision, occurredAt)
}

/// Gives an activity a new price, and the record it is paid on, as its next
/// audited revision.
private func reviseActivity(_ activityID: String, revision: Int, paidBy recordID: String, score: ActivityScore,
                            cause: ActivityRevisionCause, causeKey: String, at now: Date,
                            in db: Database, for user: UserID) throws {
    try db.execute(sql: "DELETE FROM activity_award_skill WHERE user_id = ? AND activity_id = ?",
                   arguments: [user.rawValue, activityID])
    try insertActivitySkills(score.skillShares, activityID: activityID, in: db, for: user)
    try db.execute(sql: """
        UPDATE activity SET revision = ?, scored_record_id = ?, method = ?, explanation = ?, speed_factor = ?
        WHERE user_id = ? AND activity_id = ?
        """, arguments: [revision, recordID, score.method.rawValue, score.explanation.rawValue,
                         score.speedFactor, user.rawValue, activityID])
    try insertActivityRevision(activityID: activityID, revision: revision, cause: cause, causeKey: causeKey,
                               scoredRecordID: recordID, score: score, recordedAt: now, in: db, for: user)
}

/// Moves a stored record from the activity it was on, which is left exactly as
/// it stands, onto a new one of its own, and returns that one's id. Settling it
/// and replaying are the caller's.
private func foundActivity(
    fromStored record: ActivityRecord, rulesVersion: Int, linkState: ActivityLinkState,
    cause: ActivityRevisionCause, causeKey: String, relatedActivityID: String? = nil,
    at now: Date, in db: Database, for user: UserID
) throws -> String {
    guard let version = ScoringVersion.supported(id: rulesVersion), version.activity != nil else {
        throw ActivityScoring.Error.versionHasNoActivityRules(versionID: rulesVersion)
    }
    let activityID = ActivityAwards.activityID(foundingRecordID: record.recordID)
    let earlier = record.activity.isFlexibility
        ? try flexibilityMinutesEarlier(than: record.occurredAt, excludingActivityID: activityID, in: db, for: user)
        : 0
    let score = try ActivityScoring.score(record.evidence(flexibilityMinutesEarlierToday: earlier), version: version)
    try copyBonusWeekendStamp(from: "activity-record:" + record.recordID, to: activityID, in: db, for: user)
    if linkState == .separated {
        try copyComebackStamp(from: comebackRecordID(record.recordID), to: activityID, in: db, for: user)
    } else {
        // A Hevy row shares its workout's stamp. An Apple Health recording was
        // waiting on a session that has since been deleted, so its own gap is
        // only judged now.
        try stampComebackActivity(activityID, foundedBy: record, in: db, for: user)
    }
    try claimAward(workoutID: activityID, kind: .earned, occurredAt: record.occurredAt, in: db, for: user)
    try writeWorkoutHistory(
        WorkoutDetailPayload(id: activityID, title: ActivityDisplayCopy.title(for: record.activity),
                             startedAt: record.windowIsExact ? record.windowStart : nil,
                             endedAt: record.occurredAt, attributions: [], exercises: [],
                             detailsAvailable: true, detailMessage: nil),
        scoringVersion: version.id, to: db, for: user
    )
    // Addendum Task A3, owner decision 1: the "founding record" rule applies
    // exactly the same here as to any other founding, whichever source the
    // record came from.
    let energyWorkoutID: String? = record.source == .hevy ? record.sourceWorkoutID : nil
    try db.execute(sql: """
        INSERT INTO activity (user_id, activity_id, activity_type, occurred_at, scoring_version, rules_version,
            revision, scored_record_id, method, explanation, speed_factor, founding_base_xp, settle_after, energy_workout_id)
        VALUES (?, ?, ?, ?, ?, ?, 1, ?, ?, ?, ?, ?, ?, ?)
        """, arguments: [user.rawValue, activityID, record.activity.rawValue, record.occurredAt.timeIntervalSince1970,
                         version.id, version.id, record.recordID, score.method.rawValue, score.explanation.rawValue,
                         score.speedFactor, score.baseXP,
                         record.occurredAt.addingTimeInterval(ActivitySettlement.windowSeconds).timeIntervalSince1970,
                         energyWorkoutID])
    try insertActivitySkills(score.skillShares, activityID: activityID, in: db, for: user)
    // One row, never duplicated (`record_id` is its primary key).
    try db.execute(sql: """
        UPDATE activity_record SET activity_id = ?, link_state = ? WHERE user_id = ? AND record_id = ?
        """, arguments: [activityID, linkState.rawValue, user.rawValue, record.recordID])
    try insertActivityRevision(activityID: activityID, revision: 1, cause: cause, causeKey: causeKey,
                               scoredRecordID: record.recordID, score: score, recordedAt: now,
                               relatedActivityID: relatedActivityID, in: db, for: user)
    return activityID
}

/// The earliest change to replay from, and the deletion behind it.
struct DeletedActivityKnockOn {
    let occurredAt: Date
    let deletedActivityID: String
}

/// Marks a revision made because an earlier recording that day was deleted, so
/// its receipt can say so.
let earlierDeletionCauseKeyPrefix = "earlier-deleted:"
/// Marks a revision made because another device had read more of the outing.
let fullerReadingCauseKeyPrefix = "fuller-reading:"
/// Marks a revision made because the player deleted what another app recorded.
let dataDeletionCauseKeyPrefix = "data-deleted:"

/// What a deleted activity leaves to others. A record that was matched with it
/// and still stands is matched again. A later class that day gets the price it
/// would have had without the deleted one's minutes. Covers every deletion so
/// far, and finds nothing the second time.
func settleAroundDeletedActivities(at now: Date, bodyMassResolver: @escaping ProjectionBodyMassResolver,
                                   in db: Database, for user: UserID) throws -> DeletedActivityKnockOn? {
    let changes = try rematchLeftoverRecords(at: now, bodyMassResolver: bodyMassResolver, in: db, for: user)
        + raiseLaterFlexibility(at: now, in: db, for: user)
    return changes.min { $0.occurredAt < $1.occurredAt }
}

/// A Hevy row still stands while its workout is in the Log, and so does an
/// Apple Health recording that was only asked about. Each is treated as if it
/// had just arrived: it joins another recording of the session, or waits on
/// one with its question, or counts on its own.
private func rematchLeftoverRecords(at now: Date, bodyMassResolver: @escaping ProjectionBodyMassResolver,
                                    in db: Database, for user: UserID) throws -> [DeletedActivityKnockOn] {
    try Row.fetchAll(db, sql: """
        SELECT record.record_id, record.activity_id, record.rules_version FROM activity_record record
        LEFT JOIN workout_log workout ON workout.user_id = record.user_id AND workout.workout_id = record.source_workout_id
        WHERE record.user_id = ? AND \(activityIsDeletedSQL("record"))
          AND ((record.source = 'hevy' AND record.link_state IN ('linked', 'pending')
                AND workout.workout_id IS NOT NULL AND workout.deleted_at IS NULL)
               OR (record.source = 'health' AND record.link_state = 'pending'))
        ORDER BY record.occurred_at, record.record_id
        """, arguments: [user.rawValue]).compactMap { row in
        let record = try readActivityRecord(recordID: row["record_id"], in: db, for: user)
        let rulesVersion: Int = row["rules_version"], deletedActivityID: String = row["activity_id"]
        let causeKey = leftByDeletionCauseKey(record.recordID) + deletedActivityID
        switch try matchDecision(for: record, rules: .v1, in: db, for: user) {
        case .found:
            let activityID = try foundActivity(fromStored: record, rulesVersion: rulesVersion, linkState: .founding,
                                               cause: .initial, causeKey: causeKey, at: now, in: db, for: user)
            // A Hevy row's session had its one reward roll on the entry that
            // was deleted. `settleActivity` would hold this for the workout's
            // Energy, and a later sweep would then roll again. The other kind
            // was never paid, and the sweep settles it like any other.
            if record.source == .hevy { try settleWithoutRewards(activityID, at: now, in: db, for: user) }
            return DeletedActivityKnockOn(occurredAt: record.occurredAt, deletedActivityID: deletedActivityID)
        case .sure(let other):
            try move(recordID: record.recordID, toWaitOn: other.activityID, in: db, for: user)
            let (_, occurredAt) = try linkRecord(
                record, rulesVersion: rulesVersion, toActivity: other.activityID, cause: .linked, causeKey: causeKey,
                existingPendingRecord: true, recordedAt: now, settleImmediately: false,
                bodyMassResolver: bodyMassResolver, in: db, for: user)
            return DeletedActivityKnockOn(occurredAt: occurredAt, deletedActivityID: deletedActivityID)
        case .doubtful(let other):
            // It earns nothing until the question is answered. A Hevy row's
            // session has had its roll here too, so the answer has to know.
            try move(recordID: record.recordID, toWaitOn: other.activityID, in: db, for: user)
            if record.source == .hevy {
                try recordAppliedProjectionCause(causeKey, workoutID: deletedActivityID, at: now, runID: nil, in: db, for: user)
            }
            return nil
        }
    }
}

/// What is filed when a deletion leaves a record behind, before the activity
/// that was deleted.
private func leftByDeletionCauseKey(_ recordID: String) -> String { "left-by-deletion:\(recordID):" }

/// Whether a deletion left this record waiting on another activity.
private func waitedAfterADeletion(_ recordID: String, in db: Database, for user: UserID) throws -> Bool {
    let key = leftByDeletionCauseKey(recordID)
    return try Bool.fetchOne(db, sql: """
        SELECT EXISTS(SELECT 1 FROM workout_revision_application WHERE user_id = ? AND substr(cause_key, 1, length(?)) = ?)
        """, arguments: [user.rawValue, key, key]) ?? false
}

/// Settles an activity whose session has already had its one reward roll: its
/// XP counts and nothing is rolled.
private func settleWithoutRewards(_ activityID: String, at now: Date, in db: Database, for user: UserID) throws {
    try db.execute(sql: """
        INSERT INTO activity_settlement (user_id, activity_id, cause, seed_key, loot_base_xp, settled_at)
        SELECT user_id, activity_id, ?, scored_record_id, founding_base_xp, ? FROM activity
        WHERE user_id = ? AND activity_id = ?
        """, arguments: [ActivitySettlementCause.waived.rawValue, now.timeIntervalSince1970, user.rawValue, activityID])
}

private func move(recordID: String, toWaitOn activityID: String, in db: Database, for user: UserID) throws {
    try db.execute(sql: "UPDATE activity_record SET activity_id = ?, link_state = 'pending' WHERE user_id = ? AND record_id = ?",
                   arguments: [activityID, user.rawValue, recordID])
}

/// Only ever raises a price: a class that arrived before an earlier one had
/// synced was paid in full, and a deletion must not take that back.
private func raiseLaterFlexibility(at now: Date, in db: Database, for user: UserID) throws -> [DeletedActivityKnockOn] {
    var raised: [DeletedActivityKnockOn] = []
    for deleted in try Row.fetchAll(db, sql: """
        SELECT activity_id, occurred_at FROM activity
        WHERE user_id = ? AND method = 'flexibilityMinutes' AND \(activityIsDeletedSQL("activity"))
        """, arguments: [user.rawValue]) {
        let deletedAt: Double = deleted["occurred_at"]
        let endOfDay = ActivityDay.bounds(containing: Date(timeIntervalSince1970: deletedAt)).end
        for later in try Row.fetchAll(db, sql: """
            SELECT activity_id, occurred_at, rules_version, revision, scored_record_id,
                   (SELECT SUM(skill.base_xp) FROM activity_award_skill skill
                    WHERE skill.user_id = activity.user_id AND skill.activity_id = activity.activity_id) AS base_xp
            FROM activity
            WHERE user_id = ? AND method = 'flexibilityMinutes' AND occurred_at > ? AND occurred_at < ?
              AND NOT \(activityIsDeletedSQL("activity"))
            """, arguments: [user.rawValue, deletedAt, endOfDay.timeIntervalSince1970]) {
            let activityID: String = later["activity_id"], rulesVersion: Int = later["rules_version"]
            let occurredAt = Date(timeIntervalSince1970: later["occurred_at"])
            guard let version = ScoringVersion.supported(id: rulesVersion) else {
                throw ActivityScoring.Error.versionHasNoActivityRules(versionID: rulesVersion)
            }
            let record = try readActivityRecord(recordID: later["scored_record_id"], in: db, for: user)
            let earlier = try flexibilityMinutesEarlier(than: occurredAt, excludingActivityID: activityID, in: db, for: user)
            let score = try ActivityScoring.score(record.evidence(flexibilityMinutesEarlierToday: earlier), version: version)
            let paid = (later["base_xp"] as Double?) ?? 0
            // Rounding alone is no rise.
            guard score.skillShares.values.reduce(0, +) > paid + 1e-6 else { continue }
            let revision = (later["revision"] as Int) + 1
            try reviseActivity(activityID, revision: revision, paidBy: record.recordID, score: score, cause: .correction,
                               causeKey: "\(earlierDeletionCauseKeyPrefix)\(activityID):\(revision)", at: now, in: db, for: user)
            raised.append(DeletedActivityKnockOn(occurredAt: occurredAt, deletedActivityID: deleted["activity_id"]))
        }
    }
    return raised
}

/// What taking one app's recordings out of a player's activities leaves
/// (`takeOutRecords`).
struct RecordsTakenOut {
    /// Activities that began as one of those recordings, and go with it.
    var founded: Set<String> = []
    /// Activities another recording began, and which stay.
    var kept: Set<String> = []
    /// The earliest of `kept` with a new price.
    var repricedFrom: Date?
    /// Recordings that stay, waiting to stand on their own once `founded` have
    /// gone. Their session has had its one reward roll.
    var waiting: [String] = []
}

/// `pl-data-deletion`: takes these recordings out of whatever they belong to.
/// An activity that another app recorded as well stays, at the price of what is
/// left of it. The caller deletes `founded` and then settles around them.
func takeOutRecords(_ leaving: Set<String>, at now: Date, in db: Database, for user: UserID) throws -> RecordsTakenOut {
    var result = RecordsTakenOut()
    let rows = try Row.fetchAll(db, sql: """
        SELECT record.record_id, record.activity_id, record.source, record.link_state, \(activityIsDeletedSQL("record")) AS is_hidden
        FROM activity_record record WHERE record.user_id = ? ORDER BY record.record_id
        """, arguments: [user.rawValue])
    for (activityID, records) in Dictionary(grouping: rows, by: { $0["activity_id"] as String }).sorted(by: { $0.key < $1.key }) {
        let going = records.filter { leaving.contains($0["record_id"]) }, staying = records.filter { !leaving.contains($0["record_id"]) }
        guard !going.isEmpty else { continue }
        // One whose founding recording went in an earlier deletion stands on
        // others. With the last of those that pay it, nothing is left to price.
        let isFounded = going.contains { ActivityAwards.activityID(foundingRecordID: $0["record_id"]) == activityID }
            || going.contains { ($0["link_state"] as String) != ActivityLinkState.pending.rawValue }
                && staying.allSatisfy { ($0["link_state"] as String) == ActivityLinkState.pending.rawValue }
        // An activity already removed from the Log must not come back as one of
        // its other recordings.
        let isHidden: Bool = records[0]["is_hidden"]
        if isFounded, !isHidden || staying.isEmpty {
            result.founded.insert(activityID)
            // The founding recording goes with its activity. One that waits on
            // it with a question goes now, or it would be matched again.
            for record in going where ActivityAwards.activityID(foundingRecordID: record["record_id"]) != activityID {
                try deleteRecord(record["record_id"], in: db, for: user)
            }
            // A Hevy row that was joined is matched again as it is. A recording
            // from Health only is while it waits.
            for record in staying where (record["source"] as String) == ActivitySource.health.rawValue
                && (record["link_state"] as String) != ActivityLinkState.pending.rawValue {
                let id: String = record["record_id"]
                try move(recordID: id, toWaitOn: activityID, in: db, for: user)
                result.waiting.append(id)
            }
            continue
        }
        for record in going { try deleteRecord(record["record_id"], in: db, for: user) }
        guard !isHidden, going.contains(where: { ($0["link_state"] as String) != ActivityLinkState.pending.rawValue }) else { continue }
        result.kept.insert(activityID)
        let occurredAt = try repriceOnWhatIsLeft(activityID, at: now, in: db, for: user)
        result.repricedFrom = min(result.repricedFrom ?? occurredAt, occurredAt)
    }
    return result
}

/// Settles each of `RecordsTakenOut.waiting` that now stands on its own. One
/// that joined another recording, or asks about it, has nothing to settle.
func settleRecordsLeftStanding(_ recordIDs: [String], at now: Date, in db: Database, for user: UserID) throws {
    for recordID in recordIDs {
        let activityID = ActivityAwards.activityID(foundingRecordID: recordID)
        guard try Bool.fetchOne(db, sql: """
            SELECT EXISTS (SELECT 1 FROM activity WHERE user_id = ? AND activity_id = ?)
                AND NOT EXISTS (SELECT 1 FROM activity_settlement WHERE user_id = ? AND activity_id = ?)
            """, arguments: [user.rawValue, activityID, user.rawValue, activityID]) == true else { continue }
        try settleWithoutRewards(activityID, at: now, in: db, for: user)
    }
}

private func deleteRecord(_ recordID: String, in db: Database, for user: UserID) throws {
    try db.execute(sql: "DELETE FROM activity_record WHERE user_id = ? AND record_id = ?", arguments: [user.rawValue, recordID])
}

/// Prices an activity on the recordings it still has. Every earlier revision
/// that another recording made, or that was paid by it, goes with it.
private func repriceOnWhatIsLeft(_ activityID: String, at now: Date, in db: Database, for user: UserID) throws -> Date {
    guard let row = try Row.fetchOne(db, sql: "SELECT rules_version, revision, occurred_at FROM activity WHERE user_id = ? AND activity_id = ?",
                                     arguments: [user.rawValue, activityID]) else {
        throw SQLiteActivityAwardError.unknownStoredActivity(activityID)
    }
    let rulesVersion: Int = row["rules_version"], revision = (row["revision"] as Int) + 1
    let occurredAt = Date(timeIntervalSince1970: row["occurred_at"])
    guard let version = ScoringVersion.supported(id: rulesVersion), let rules = version.activity else {
        throw ActivityScoring.Error.versionHasNoActivityRules(versionID: rulesVersion)
    }
    let left = try String.fetchAll(db, sql: """
        SELECT record_id FROM activity_record WHERE user_id = ? AND activity_id = ? AND link_state != 'pending'
        ORDER BY recorded_at, record_id
        """, arguments: [user.rawValue, activityID]).map { try readActivityRecord(recordID: $0, in: db, for: user) }
    guard let first = left.first else { throw SQLiteActivityAwardError.unknownStoredActivity(activityID) }
    let payer = left.dropFirst().reduce(first) { ActivityMatching.payingRecord($0, $1, rules: rules) }
    let earlier = payer.activity.isFlexibility
        ? try flexibilityMinutesEarlier(than: occurredAt, excludingActivityID: activityID, in: db, for: user) : 0
    let score = try ActivityScoring.score(payer.evidence(flexibilityMinutesEarlierToday: earlier), version: version)
    try reviseActivity(activityID, revision: revision, paidBy: payer.recordID, score: score, cause: .correction,
                       causeKey: "\(dataDeletionCauseKeyPrefix)\(activityID):\(revision)", at: now, in: db, for: user)
    try db.execute(sql: """
        DELETE FROM activity_revision
        WHERE user_id = ? AND activity_id = ? AND revision < ?
          AND (cause IN ('linked', 'confirmedSame') OR NOT EXISTS (
              SELECT 1 FROM activity_record record
              WHERE record.user_id = activity_revision.user_id AND record.record_id = activity_revision.scored_record_id))
        """, arguments: [user.rawValue, activityID, revision])
    return occurredAt
}

extension ActivityRecord {
    /// The same recording with these figures in place of its own.
    func measuring(activeSeconds: Double?, distanceMetres: Double?, averageWatts: Double?,
                   heartRateBaseXP: Double?) -> Self {
        var measured = Self(recordID: recordID, source: source, sourceWorkoutID: sourceWorkoutID, activity: activity,
                            windowStart: windowStart, windowEnd: windowEnd, windowIsExact: windowIsExact, occurredAt: occurredAt,
                            activeSeconds: activeSeconds, elapsedSeconds: elapsedSeconds, distanceMetres: distanceMetres,
                            averageWatts: averageWatts, heartRateBaseXP: heartRateBaseXP)
        measured.plannedSeconds = plannedSeconds
        return measured
    }
}

/// Another app's copy of an outing was paid first, and only Ironroad's says what
/// time was set for it. That moves the same XP to the skill the player was shown.
/// Returns when to replay from, or nil when what was paid stands, as it does
/// for whatever was paid before a set time counted.
func noteSetTime(_ plannedSeconds: Double?, on storedID: String, at now: Date, in db: Database, for user: UserID) throws -> Date? {
    guard let plannedSeconds else { return nil }
    try db.execute(sql: "UPDATE activity_record SET planned_seconds = ? WHERE user_id = ? AND record_id = ? AND planned_seconds IS NULL",
                   arguments: [plannedSeconds, user.rawValue, storedID])
    guard db.changesCount > 0, let row = try Row.fetchOne(db, sql: """
        SELECT activity_id, rules_version, revision, occurred_at FROM activity
        WHERE user_id = ? AND scored_record_id = ? AND NOT \(activityIsDeletedSQL("activity"))
        """, arguments: [user.rawValue, storedID]) else { return nil }
    let activityID: String = row["activity_id"], rulesVersion: Int = row["rules_version"]
    guard let version = ScoringVersion.supported(id: rulesVersion), version.activity != nil else {
        throw ActivityScoring.Error.versionHasNoActivityRules(versionID: rulesVersion)
    }
    let told = try readActivityRecord(recordID: storedID, in: db, for: user)
    // A stretch is paid by its day, and by no time that was set.
    guard !told.activity.isFlexibility else { return nil }
    var untold = told
    untold.plannedSeconds = nil
    let score = try ActivityScoring.score(told.evidence(), version: version)
    guard try score != ActivityScoring.score(untold.evidence(), version: version) else { return nil }
    let revision = (row["revision"] as Int) + 1
    try reviseActivity(activityID, revision: revision, paidBy: storedID, score: score, cause: .correction,
                       causeKey: "\(fullerReadingCauseKeyPrefix)\(activityID):\(revision)", at: now, in: db, for: user)
    return Date(timeIntervalSince1970: row["occurred_at"])
}

/// Two devices read one outing from Apple Health, and the first to send it was
/// counted. When the second read more of it, such as heart rate that had not
/// reached the first, the outing is priced on that. Only ever raises a price.
/// Returns when to replay from, or nil when what was paid stands.
func raiseToFullerReading(_ storedID: String, with newcomer: ActivityRecord, at now: Date,
                          in db: Database, for user: UserID) throws -> Date? {
    guard let row = try Row.fetchOne(db, sql: """
        SELECT record.activity_id, record.link_state, activity.rules_version, activity.revision, activity.occurred_at,
               (SELECT SUM(skill.base_xp) FROM activity_award_skill skill
                WHERE skill.user_id = activity.user_id AND skill.activity_id = activity.activity_id) AS base_xp
        FROM activity_record record
        JOIN activity ON activity.user_id = record.user_id AND activity.activity_id = record.activity_id
        WHERE record.user_id = ? AND record.record_id = ? AND NOT \(activityIsDeletedSQL("activity"))
        """, arguments: [user.rawValue, storedID]) else { return nil }
    let activityID: String = row["activity_id"], rulesVersion: Int = row["rules_version"]
    guard let version = ScoringVersion.supported(id: rulesVersion), let rules = version.activity else {
        throw ActivityScoring.Error.versionHasNoActivityRules(versionID: rulesVersion)
    }
    let stored = try readActivityRecord(recordID: storedID, in: db, for: user)
    guard ActivityMatching.rank(newcomer, rules: rules) > ActivityMatching.rank(stored, rules: rules) else { return nil }
    // The two copies may differ by a moment, and an outing that was active for
    // longer than it lasted is worth nothing.
    let active = newcomer.activeSeconds ?? stored.activeSeconds
    let fuller = stored.measuring(
        activeSeconds: active.map { min($0, stored.elapsedSeconds ?? $0) },
        distanceMetres: newcomer.distanceMetres ?? stored.distanceMetres,
        averageWatts: newcomer.averageWatts ?? stored.averageWatts,
        heartRateBaseXP: newcomer.heartRateBaseXP ?? stored.heartRateBaseXP)
    func keep() throws {
        try db.execute(sql: """
            UPDATE activity_record SET active_seconds = ?, distance_metres = ?, average_watts = ?, heart_rate_base_xp = ?
            WHERE user_id = ? AND record_id = ?
            """, arguments: [fuller.activeSeconds, fuller.distanceMetres, fuller.averageWatts, fuller.heartRateBaseXP,
                             user.rawValue, storedID])
    }
    // Still waiting on "Same activity?". Nothing is paid until that is
    // answered, and the answer prices what is stored.
    if (row["link_state"] as String) == ActivityLinkState.pending.rawValue { try keep(); return nil }
    // Hevy's recording of the same activity may still be the better one.
    let payer = try String.fetchAll(db, sql: """
        SELECT record_id FROM activity_record
        WHERE user_id = ? AND activity_id = ? AND record_id != ? AND link_state != 'pending'
        """, arguments: [user.rawValue, activityID, storedID]).reduce(fuller) { best, other in
            ActivityMatching.payingRecord(best, try readActivityRecord(recordID: other, in: db, for: user), rules: rules)
        }
    let occurredAt = Date(timeIntervalSince1970: row["occurred_at"])
    let earlier = payer.activity.isFlexibility
        ? try flexibilityMinutesEarlier(than: occurredAt, excludingActivityID: activityID, in: db, for: user) : 0
    let score = try ActivityScoring.score(payer.evidence(flexibilityMinutesEarlierToday: earlier), version: version)
    // Rounding alone is no rise.
    guard score.skillShares.values.reduce(0, +) > ((row["base_xp"] as Double?) ?? 0) + 1e-6 else {
        // Paid on Hevy's recording: kept in case that one is ever deleted. Paid
        // on this one: its figures must go on explaining what was paid.
        if payer.recordID != storedID { try keep() }
        return nil
    }
    try keep()
    let revision = (row["revision"] as Int) + 1
    try reviseActivity(activityID, revision: revision, paidBy: payer.recordID, score: score, cause: .correction,
                       causeKey: "\(fullerReadingCauseKeyPrefix)\(activityID):\(revision)", at: now, in: db, for: user)
    return occurredAt
}

/// Task 7: "Same activity?" — final and idempotent. Same links exactly as a
/// sure match would (D4); Separate founds the record's own activity, settles
/// it at once as any other founding does, and leaves the original exactly as
/// it was.
enum ActivityAnswerOutcome: Equatable {
    case answered(ActivityAnswerReceiptPayload)
    case duplicate(ActivityAnswerReceiptPayload)
    case conflict
    case notFound
}

@discardableResult
func answerActivityQuestion(
    recordID: String, answer: ActivityAnswer, answeredAt: Date,
    settlementRules: HealthSessionRewardRules = HealthSessionRewardRules(clueScrollRules: .default, randomEventsEnabled: false, randomEventRules: .default),
    settlementFinalizer: SQLiteWorkoutOutcomeFinalizer = SQLiteWorkoutOutcomeFinalizer(),
    settlementEventID: @escaping @Sendable () -> String = makeWorkoutOutcomeEventID,
    failpoint: ActivityRevisionFailpoint = .none,
    // Review blocker 2: no default. See `settleActivity`'s own doc comment —
    // this function's own two `performReplay` calls below hit the identical
    // `bodyMassRequired` throw on an account with real lifting history.
    bodyMassResolver: @escaping ProjectionBodyMassResolver,
    in db: Database, for user: UserID
) throws -> ActivityAnswerOutcome {
    guard let recordRow = try Row.fetchOne(db, sql: """
        SELECT activity_id, link_state, rules_version FROM activity_record WHERE user_id = ? AND record_id = ?
        """, arguments: [user.rawValue, recordID]) else { return .notFound }
    // An open question always takes an answer. A deletion can ask about the
    // same record again (`rematchLeftoverRecords`), and any answer it already
    // has was about an activity that has gone.
    guard (recordRow["link_state"] as String) == ActivityLinkState.pending.rawValue else {
        return try repeatedAnswer(answer, recordID: recordID, in: db, for: user)
    }
    let pendingActivityID: String = recordRow["activity_id"]
    let causeKey = "\(answerCauseKey(recordID)):\(pendingActivityID)"
    let rulesVersion: Int = recordRow["rules_version"]
    let record = try readActivityRecord(recordID: recordID, in: db, for: user)

    switch answer {
    case .same:
        let (_, anchor) = try linkRecord(
            record, rulesVersion: rulesVersion, toActivity: pendingActivityID,
            cause: .confirmedSame, causeKey: causeKey, existingPendingRecord: true,
            recordedAt: answeredAt, failpoint: failpoint,
            settlementRules: settlementRules, settlementFinalizer: settlementFinalizer, settlementEventID: settlementEventID,
            bodyMassResolver: bodyMassResolver,
            in: db, for: user
        )
        try performReplay(anchor: anchor, reason: .activityRevision, now: answeredAt, in: db, for: user,
                          bodyMassResolver: bodyMassResolver)
        return .answered(ActivityAnswerReceiptPayload(recordID: recordID, answer: answer, activityIDs: [pendingActivityID], duplicate: false))

    case .separate:
        let newActivityID = try foundActivity(fromStored: record, rulesVersion: rulesVersion, linkState: .separated,
                                              cause: .separated, causeKey: causeKey, relatedActivityID: pendingActivityID,
                                              at: answeredAt, in: db, for: user)
        if failpoint == .afterRevisionRow { throw ActivityRevisionFailpointError.injected }
        if try waitedAfterADeletion(recordID, in: db, for: user) {
            try settleWithoutRewards(newActivityID, at: answeredAt, in: db, for: user)
        } else {
            // The original is left alone: it settled when it was recorded, or it
            // waits for its workout's Energy. So does this one if it is Hevy's.
            try settleActivity(newActivityID, now: answeredAt, rules: settlementRules, finalizer: settlementFinalizer,
                               eventIDGenerator: settlementEventID, bodyMassResolver: bodyMassResolver, in: db, for: user)
        }
        try performReplay(anchor: record.occurredAt, reason: .activityRevision, now: answeredAt, in: db, for: user,
                          bodyMassResolver: bodyMassResolver)
        return .answered(ActivityAnswerReceiptPayload(recordID: recordID, answer: answer,
                                                       activityIDs: [pendingActivityID, newActivityID], duplicate: false))
    }
}

/// What an answer's revision is filed under, before the activity it was about.
/// Until December 2026 this was the whole key.
private func answerCauseKey(_ recordID: String) -> String { "answer:" + recordID }

/// An answer to a question no longer open: the receipt of the last one given,
/// when it says the same, and a conflict when it does not.
private func repeatedAnswer(_ answer: ActivityAnswer, recordID: String, in db: Database, for user: UserID) throws -> ActivityAnswerOutcome {
    let key = answerCauseKey(recordID)
    guard let last = try Row.fetchOne(db, sql: """
        SELECT activity_id, cause, related_activity_id FROM activity_revision
        WHERE user_id = ? AND (cause_key = ? OR substr(cause_key, 1, length(?) + 1) = ? || ':')
        ORDER BY recorded_at DESC, rowid DESC LIMIT 1
        """, arguments: [user.rawValue, key, key, key]) else { return .notFound }
    let expectedCause: ActivityRevisionCause = answer == .same ? .confirmedSame : .separated
    guard (last["cause"] as String) == expectedCause.rawValue else { return .conflict }
    let activityID: String = last["activity_id"]
    // Review finding 10 (PR #187, 28 Sep 2026): a repeated Separate
    // answer must return the same two-id shape as the first answer
    // (`ActivityAnswerReceiptPayload`'s own doc comment), not just the
    // revision row's own activity.
    let relatedActivityID: String? = last["related_activity_id"]
    let activityIDs = relatedActivityID.map { [$0, activityID] } ?? [activityID]
    return .duplicate(ActivityAnswerReceiptPayload(recordID: recordID, answer: answer, activityIDs: activityIDs, duplicate: true))
}

/// `POST /activities/questions/{recordID}/answer`'s store (stage 4 Task 7):
/// wraps `answerActivityQuestion` in its own write transaction and translates
/// its internal outcome into `IronroadServer`'s public one.
public struct SQLiteActivityAnswerStore: ActivityAnswerStore {
    private let database: IronroadDatabase
    private let randomEventsEnabled: Bool
    private let healthVisitorsEnabled: Bool
    private let randomEventRules: RandomEventRules
    private let content: any WorkoutOutcomeContentProviding
    private let deliveryCreationEnabled: Bool
    private let clueScrollRules: ClueScrollRules
    private let mixingEnabled: Bool
    // Review blocker 2: no default. See `settleActivity`'s own doc comment.
    private let bodyMassResolver: ProjectionBodyMassResolver

    public init(
        database: IronroadDatabase,
        randomEventsEnabled: Bool = false,
        randomEventRules: RandomEventRules = .default,
        healthVisitorsEnabled: Bool = false,
        content: any WorkoutOutcomeContentProviding = EnglishWorkoutOutcomeContentV1(),
        deliveryCreationEnabled: Bool = false,
        clueScrollRules: ClueScrollRules = .default,
        mixingEnabled: Bool = false,
        bodyMassResolver: @escaping ProjectionBodyMassResolver
    ) {
        self.database = database
        self.randomEventsEnabled = randomEventsEnabled
        self.healthVisitorsEnabled = healthVisitorsEnabled
        self.randomEventRules = randomEventRules
        self.content = content
        self.deliveryCreationEnabled = deliveryCreationEnabled
        self.clueScrollRules = clueScrollRules
        self.mixingEnabled = mixingEnabled
        self.bodyMassResolver = bodyMassResolver
    }

    public func answer(
        recordID: String, _ request: ActivityAnswerRequest, answeredAt: Date, for user: UserID
    ) async throws -> IronroadServer.ActivityAnswerOutcome {
        try await database.writer.write { db in
            let previouslyVisible = try visibleEnergyHistoryActivityIDs(in: db, for: user)
            let outcome = try answerActivityQuestion(
                recordID: recordID, answer: request.answer, answeredAt: answeredAt,
                settlementRules: HealthSessionRewardRules(clueScrollRules: clueScrollRules,
                    randomEventsEnabled: randomEventsEnabled, randomEventRules: randomEventRules,
                    mixingEnabled: mixingEnabled, healthVisitorsEnabled: healthVisitorsEnabled),
                settlementFinalizer: SQLiteWorkoutOutcomeFinalizer(content: content, deliveryCreationEnabled: deliveryCreationEnabled),
                bodyMassResolver: bodyMassResolver,
                in: db, for: user
            )
            switch outcome {
            case .answered(let receipt):
                try capturePublishedActivityEnergyHistory(excluding: previouslyVisible, at: answeredAt, in: db, for: user)
                return .answered(receipt)
            case .duplicate(let receipt): return .duplicate(receipt)
            case .conflict: return .conflict
            case .notFound: return .notFound
            }
        }
    }
}
