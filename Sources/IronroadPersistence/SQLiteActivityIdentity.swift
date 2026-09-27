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
                     in db: Database, for user: UserID) throws -> ActivityResolution {
    let record = request.record
    if let existingActivityID = try String.fetchOne(
        db, sql: "SELECT activity_id FROM activity_record WHERE user_id = ? AND record_id = ?",
        arguments: [user.rawValue, record.recordID]
    ) {
        return ActivityResolution(kind: .duplicate(activityID: existingActivityID), replayAnchor: nil)
    }
    let candidates = try readMatchCandidates(for: record, rules: rules, in: db, for: user)
    switch ActivityMatching.decide(newcomer: record, candidates: candidates, rules: rules) {
    case .found:
        guard let score = try writeFoundingActivity(request, causeKey: causeKey, recordedAt: recordedAt, in: db, for: user) else {
            // Ruled out by the duplicate lookup above, inside this same transaction.
            throw SQLiteActivityAwardError.unknownStoredActivity(record.recordID)
        }
        if settleImmediately {
            try settleActivity(request.activityID, now: recordedAt, rules: settlementRules, finalizer: settlementFinalizer,
                               eventIDGenerator: settlementEventID, in: db, for: user)
        }
        return ActivityResolution(kind: .founded(score), replayAnchor: record.occurredAt)
    case .sure(let candidate):
        let (revision, anchor) = try linkRecord(
            record, rulesVersion: request.rulesVersion, toActivity: candidate.activityID,
            cause: .linked, causeKey: causeKey, existingPendingRecord: false,
            recordedAt: recordedAt, failpoint: failpoint,
            settlementRules: settlementRules, settlementFinalizer: settlementFinalizer, settlementEventID: settlementEventID,
            settleImmediately: settleImmediately,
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
               r.elapsed_seconds, r.distance_metres, r.average_watts, r.heart_rate_base_xp,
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
               occurred_at, active_seconds, elapsed_seconds, distance_metres, average_watts, heart_rate_base_xp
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
    return ActivityRecord(
        recordID: recordID, source: source, sourceWorkoutID: row["source_workout_id"], activity: activity,
        windowStart: Date(timeIntervalSince1970: row["window_start"]), windowEnd: Date(timeIntervalSince1970: row["window_end"]),
        windowIsExact: row["window_is_exact"], occurredAt: Date(timeIntervalSince1970: row["occurred_at"]),
        activeSeconds: row["active_seconds"], elapsedSeconds: row["elapsed_seconds"],
        distanceMetres: row["distance_metres"], averageWatts: row["average_watts"],
        heartRateBaseXP: row["heart_rate_base_xp"]
    )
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
    let earlier = (newPayer.activity == .yoga || newPayer.activity == .pilates)
        ? try flexibilityMinutesEarlier(than: occurredAt, excludingActivityID: activityID, in: db, for: user)
        : 0
    let score = try ActivityScoring.score(newPayer.evidence(flexibilityMinutesEarlierToday: earlier), version: version)
    try db.execute(sql: "DELETE FROM activity_award_skill WHERE user_id = ? AND activity_id = ?",
                   arguments: [user.rawValue, activityID])
    try insertActivitySkills(score.skillShares, activityID: activityID, in: db, for: user)
    try db.execute(sql: """
        UPDATE activity SET revision = ?, scored_record_id = ?, method = ?, explanation = ?, speed_factor = ?
        WHERE user_id = ? AND activity_id = ?
        """, arguments: [nextRevision, newPayer.recordID, score.method.rawValue, score.explanation.rawValue,
                         score.speedFactor, user.rawValue, activityID])
    try insertActivityRevision(activityID: activityID, revision: nextRevision, cause: cause, causeKey: causeKey,
                              scoredRecordID: newPayer.recordID, score: score, recordedAt: recordedAt, in: db, for: user)
    if failpoint == .afterRevisionRow { throw ActivityRevisionFailpointError.injected }
    if settleImmediately {
        try settleActivity(activityID, now: recordedAt, rules: settlementRules, finalizer: settlementFinalizer,
                           eventIDGenerator: settlementEventID, in: db, for: user)
    }
    return (nextRevision, occurredAt)
}
