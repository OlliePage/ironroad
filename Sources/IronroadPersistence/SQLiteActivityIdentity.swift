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
    let candidates = try readMatchCandidates(for: record, rules: rules, in: db, for: user)
    switch ActivityMatching.decide(newcomer: record, candidates: candidates, rules: rules) {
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
                           eventIDGenerator: settlementEventID, bodyMassResolver: bodyMassResolver, in: db, for: user)
    }
    return (nextRevision, occurredAt)
}

/// Task 7: "Same activity?" — final and idempotent. Same links exactly as a
/// sure match would (D4); Separate founds the record's own activity and
/// leaves the original exactly as it was, never re-settling it (a Separate
/// answer never completes anything: both sides stay single-source).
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
    let causeKey = "answer:\(recordID)"
    let expectedCause: ActivityRevisionCause = answer == .same ? .confirmedSame : .separated
    if let existing = try Row.fetchOne(db, sql: """
        SELECT activity_id, cause, related_activity_id FROM activity_revision WHERE user_id = ? AND cause_key = ?
        """, arguments: [user.rawValue, causeKey]) {
        guard (existing["cause"] as String) == expectedCause.rawValue else { return .conflict }
        let activityID: String = existing["activity_id"]
        // Review finding 10 (PR #187, 28 Sep 2026): a repeated Separate
        // answer must return the same two-id shape as the first answer
        // (`ActivityAnswerReceiptPayload`'s own doc comment), not just the
        // revision row's own activity.
        let relatedActivityID: String? = existing["related_activity_id"]
        let activityIDs = relatedActivityID.map { [$0, activityID] } ?? [activityID]
        return .duplicate(ActivityAnswerReceiptPayload(recordID: recordID, answer: answer, activityIDs: activityIDs, duplicate: true))
    }
    guard let recordRow = try Row.fetchOne(db, sql: """
        SELECT activity_id, link_state, rules_version FROM activity_record WHERE user_id = ? AND record_id = ?
        """, arguments: [user.rawValue, recordID]),
          (recordRow["link_state"] as String) == "pending" else {
        return .notFound
    }
    let pendingActivityID: String = recordRow["activity_id"]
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
        let newActivityID = ActivityAwards.activityID(foundingRecordID: recordID)
        guard let version = ScoringVersion.supported(id: rulesVersion), version.activity != nil else {
            throw ActivityScoring.Error.versionHasNoActivityRules(versionID: rulesVersion)
        }
        let earlier = (record.activity == .yoga || record.activity == .pilates)
            ? try flexibilityMinutesEarlier(than: record.occurredAt, excludingActivityID: newActivityID, in: db, for: user)
            : 0
        let score = try ActivityScoring.score(record.evidence(flexibilityMinutesEarlierToday: earlier), version: version)
        try copyBonusWeekendStamp(from: "activity-record:" + record.recordID, to: newActivityID, in: db, for: user)
        try copyComebackStamp(from: comebackRecordID(record.recordID), to: newActivityID, in: db, for: user)
        try claimAward(workoutID: newActivityID, kind: .earned, occurredAt: record.occurredAt, in: db, for: user)
        try writeWorkoutHistory(
            WorkoutDetailPayload(id: newActivityID, title: ActivityDisplayCopy.title(for: record.activity),
                                 startedAt: record.windowIsExact ? record.windowStart : nil,
                                 endedAt: record.occurredAt, attributions: [], exercises: [],
                                 detailsAvailable: true, detailMessage: nil),
            scoringVersion: version.id, to: db, for: user
        )
        // Addendum Task A3, owner decision 1: the "founding record" rule
        // applies exactly the same to a Separate answer's own new activity —
        // its founding record is `record` here, whichever source it came
        // from — as it does to any other founding.
        let energyWorkoutID: String? = record.source == .hevy ? record.sourceWorkoutID : nil
        try db.execute(sql: """
            INSERT INTO activity (user_id, activity_id, activity_type, occurred_at, scoring_version, rules_version,
                revision, scored_record_id, method, explanation, speed_factor, founding_base_xp, settle_after, energy_workout_id)
            VALUES (?, ?, ?, ?, ?, ?, 1, ?, ?, ?, ?, ?, ?, ?)
            """, arguments: [user.rawValue, newActivityID, record.activity.rawValue, record.occurredAt.timeIntervalSince1970,
                             version.id, version.id, recordID, score.method.rawValue, score.explanation.rawValue,
                             score.speedFactor, score.baseXP,
                             record.occurredAt.addingTimeInterval(ActivitySettlement.windowSeconds).timeIntervalSince1970,
                             energyWorkoutID])
        try insertActivitySkills(score.skillShares, activityID: newActivityID, in: db, for: user)
        // The record moves from pending-on-the-original to founding its own;
        // one row, never duplicated (`record_id` is its primary key).
        try db.execute(sql: """
            UPDATE activity_record SET activity_id = ?, link_state = 'separated' WHERE user_id = ? AND record_id = ?
            """, arguments: [newActivityID, user.rawValue, recordID])
        try insertActivityRevision(activityID: newActivityID, revision: 1, cause: .separated, causeKey: causeKey,
                                  scoredRecordID: recordID, score: score, recordedAt: answeredAt,
                                  relatedActivityID: pendingActivityID, in: db, for: user)
        if failpoint == .afterRevisionRow { throw ActivityRevisionFailpointError.injected }
        try performReplay(anchor: record.occurredAt, reason: .activityRevision, now: answeredAt, in: db, for: user,
                          bodyMassResolver: bodyMassResolver)
        // Neither side is settled here: a Separate answer never completes
        // anything (both activities stay single-source), so both wait for
        // their own deadline, exactly as a single-source activity always does.
        return .answered(ActivityAnswerReceiptPayload(recordID: recordID, answer: answer,
                                                       activityIDs: [pendingActivityID, newActivityID], duplicate: false))
    }
}

/// `POST /activities/questions/{recordID}/answer`'s store (stage 4 Task 7):
/// wraps `answerActivityQuestion` in its own write transaction and translates
/// its internal outcome into `IronroadServer`'s public one.
public struct SQLiteActivityAnswerStore: ActivityAnswerStore {
    private let database: IronroadDatabase
    private let randomEventsEnabled: Bool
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
        content: any WorkoutOutcomeContentProviding = EnglishWorkoutOutcomeContentV1(),
        deliveryCreationEnabled: Bool = false,
        clueScrollRules: ClueScrollRules = .default,
        mixingEnabled: Bool = false,
        bodyMassResolver: @escaping ProjectionBodyMassResolver
    ) {
        self.database = database
        self.randomEventsEnabled = randomEventsEnabled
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
                    mixingEnabled: mixingEnabled),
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
