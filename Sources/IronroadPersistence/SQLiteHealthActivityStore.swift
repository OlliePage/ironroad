import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Logging

/// Records a Health activity summary (D6): founds the activity and credits
/// its XP in the same transaction `SQLiteDerivedAwardStore.record` uses for
/// a legacy Health award, but rolls no one-off reward. Owner decision 2 (27
/// September 2026) requires the loot to be the same whichever app's record
/// arrives first, so stage 4's settlement is the only caller of
/// `recordSessionRewards` for an activity — this store never calls it.
///
/// Carries the same construction parameters as `SQLiteDerivedAwardStore`,
/// roll closures included, so `SQLiteStoreSet` can build both stores from
/// one set of arguments; the roll closures go unused here until stage 4
/// replaces them with seeded draws for settlement.
public struct SQLiteHealthActivityStore: HealthActivityStore {
    private let database: IronroadDatabase
    private let bodyMassResolver: ProjectionBodyMassResolver
    private let muscleMemoryRules: MuscleMemory.Rules
    private let randomEventsEnabled: Bool
    private let randomEventRules: RandomEventRules
    private let content: any WorkoutOutcomeContentProviding
    private let deliveryCreationEnabled: Bool
    private let clueScrollRules: ClueScrollRules
    private let mixingEnabled: Bool
    private let dropRoll: @Sendable () -> Double
    private let pilotDropRoll: @Sendable () -> Double
    private let outfits: OutfitLadder?
    private let logger: Logger

    public init(
        database: IronroadDatabase,
        bodyMassResolver: @escaping ProjectionBodyMassResolver = { _, _, _ in nil },
        muscleMemoryRules: MuscleMemory.Rules = .default,
        randomEventsEnabled: Bool = false,
        randomEventRules: RandomEventRules = .default,
        content: any WorkoutOutcomeContentProviding = EnglishWorkoutOutcomeContentV1(),
        deliveryCreationEnabled: Bool = false,
        clueScrollRules: ClueScrollRules = .default,
        mixingEnabled: Bool = false,
        dropRoll: @escaping @Sendable () -> Double = { Double.random(in: 0..<1) },
        pilotDropRoll: @escaping @Sendable () -> Double = { Double.random(in: 0..<1) },
        // With outfits, a new activity counts under v9, as a new workout does.
        outfits: OutfitLadder? = nil,
        logger: Logger = Logger(label: "ironroad.health-activities")
    ) {
        self.database = database
        self.bodyMassResolver = bodyMassResolver
        self.muscleMemoryRules = muscleMemoryRules
        self.randomEventsEnabled = randomEventsEnabled
        self.randomEventRules = randomEventRules
        self.content = content
        self.deliveryCreationEnabled = deliveryCreationEnabled
        self.clueScrollRules = clueScrollRules
        self.mixingEnabled = mixingEnabled
        self.dropRoll = dropRoll
        self.pilotDropRoll = pilotDropRoll
        self.outfits = outfits
        self.logger = logger
    }

    public func record(
        _ submission: HealthActivitySubmission, record: ActivityRecord, receivedAt: Date, for user: UserID
    ) async throws -> HealthActivityRecordResult {
        try await database.writer.write { db in
            if let existing = try Row.fetchOne(db, sql: """
                SELECT activity_id, activity_type, window_start, window_end, active_seconds,
                       distance_metres, average_watts, heart_rate_base_xp, rules_version, link_state
                FROM activity_record WHERE user_id = ? AND record_id = ?
                """, arguments: [user.rawValue, record.recordID]) {
                var sameBody = true
                sameBody = sameBody && (existing["activity_type"] as String) == record.activity.rawValue
                sameBody = sameBody && (existing["window_start"] as Double) == record.windowStart.timeIntervalSince1970
                sameBody = sameBody && (existing["window_end"] as Double) == record.windowEnd.timeIntervalSince1970
                sameBody = sameBody && (existing["active_seconds"] as Double?) == record.activeSeconds
                sameBody = sameBody && (existing["distance_metres"] as Double?) == record.distanceMetres
                sameBody = sameBody && (existing["average_watts"] as Double?) == record.averageWatts
                sameBody = sameBody && (existing["heart_rate_base_xp"] as Double?) == record.heartRateBaseXP
                // The phone's version, or v9 where this server counted outfits.
                sameBody = sameBody && [submission.formulaVersion, ScoringVersion.v9.id].contains(existing["rules_version"] as Int)
                guard sameBody else { return .conflict }
                let activityID: String = existing["activity_id"]
                guard let linkState = ActivityLinkState(rawValue: existing["link_state"] as String) else {
                    throw SQLiteHealthActivityStoreError.unknownStoredActivity(activityID)
                }
                // Review finding 11 (PR #187, 28 Sep 2026): a still-pending
                // record pays nothing, exactly as its first response says
                // (`baseXP: []`, below in `.pending`). `receipt(...)` reads
                // the *target* activity's own base XP — whichever record is
                // actually paying it — so calling it here for a pending
                // duplicate would report XP this record was never paid.
                // Method/explanation still describe the activity's current
                // score, same as the first response.
                guard linkState != .pending else {
                    guard let row = try Row.fetchOne(db, sql: "SELECT method, explanation FROM activity WHERE user_id = ? AND activity_id = ?",
                                                     arguments: [user.rawValue, activityID]),
                          let method = ActivityScoreMethod(rawValue: row["method"] as String),
                          let explanation = ActivityScoreCopy(rawValue: row["explanation"] as String)
                    else { throw SQLiteHealthActivityStoreError.unknownStoredActivity(activityID) }
                    return .duplicate(HealthActivityReceiptPayload(
                        submissionID: submission.submissionID, activityID: activityID, linkState: linkState,
                        method: method, explanation: explanation.message, baseXP: [], duplicate: true))
                }
                return .duplicate(try receipt(submissionID: submission.submissionID, activityID: activityID,
                                              linkState: linkState, duplicate: true, in: db, for: user))
            }
            guard try !anotherPlayerSent(healthSample: record.sourceWorkoutID, than: user, in: db) else { return .conflict }
            let previouslyVisible = try visibleEnergyHistoryActivityIDs(in: db, for: user)
            let resolution = try resolveActivity(
                ActivityAwardRequest(record: record,
                                     rulesVersion: outfits == nil ? submission.formulaVersion : ScoringVersion.v9.id),
                causeKey: "health-import:\(record.recordID)", recordedAt: receivedAt,
                settlementRules: HealthSessionRewardRules(clueScrollRules: clueScrollRules,
                    randomEventsEnabled: randomEventsEnabled, randomEventRules: randomEventRules,
                    mixingEnabled: mixingEnabled),
                settlementFinalizer: SQLiteWorkoutOutcomeFinalizer(content: content, deliveryCreationEnabled: deliveryCreationEnabled),
                bodyMassResolver: bodyMassResolver,
                in: db, for: user
            )
            if let anchor = resolution.replayAnchor {
                try performReplay(anchor: anchor, reason: .derivedAward, now: receivedAt,
                                  in: db, for: user, bodyMassResolver: bodyMassResolver)
            }
            let activityID: String
            let linkState: ActivityLinkState
            switch resolution.kind {
            case .founded(let score):
                activityID = ActivityAwards.activityID(foundingRecordID: record.recordID)
                linkState = .founding
                if submission.method != score.method {
                    logger.notice("Health activity scored differently on the server than on the phone", metadata: [
                        "recordID": .string(record.recordID),
                        "phoneMethod": .string(submission.method.rawValue),
                        "serverMethod": .string(score.method.rawValue),
                    ])
                }
            case .linked(let id, _):
                activityID = id
                linkState = .linked
            case .pending(let id):
                activityID = id
                linkState = .pending
            case .duplicate:
                // The lookup above, inside this same transaction, already
                // ruled out an existing `record_id`.
                throw SQLiteHealthActivityStoreError.foundingRaced(record.recordID)
            }
            try capturePublishedActivityEnergyHistory(excluding: previouslyVisible, at: receivedAt, in: db, for: user)
            if case .pending = resolution.kind {
                // Awaiting "Same activity?"; this record is paid nothing.
                guard let row = try Row.fetchOne(db, sql: "SELECT method, explanation FROM activity WHERE user_id = ? AND activity_id = ?",
                                                 arguments: [user.rawValue, activityID]),
                      let method = ActivityScoreMethod(rawValue: row["method"] as String),
                      let explanation = ActivityScoreCopy(rawValue: row["explanation"] as String)
                else { throw SQLiteHealthActivityStoreError.unknownStoredActivity(activityID) }
                return .recorded(HealthActivityReceiptPayload(submissionID: submission.submissionID, activityID: activityID,
                                                               linkState: linkState, method: method,
                                                               explanation: explanation.message, baseXP: [], duplicate: false))
            }
            return .recorded(try receipt(submissionID: submission.submissionID, activityID: activityID,
                                         linkState: linkState, duplicate: false, in: db, for: user))
        }
    }

    private func receipt(submissionID: String, activityID: String, linkState: ActivityLinkState, duplicate: Bool,
                         in db: Database, for user: UserID) throws -> HealthActivityReceiptPayload {
        guard let row = try Row.fetchOne(db, sql: "SELECT method, explanation FROM activity WHERE user_id = ? AND activity_id = ?",
                                         arguments: [user.rawValue, activityID]),
              let method = ActivityScoreMethod(rawValue: row["method"] as String),
              let explanation = ActivityScoreCopy(rawValue: row["explanation"] as String)
        else { throw SQLiteHealthActivityStoreError.unknownStoredActivity(activityID) }
        let skills = try Row.fetchAll(db, sql: "SELECT skill, base_xp FROM activity_award_skill WHERE user_id = ? AND activity_id = ?",
                                      arguments: [user.rawValue, activityID])
        let baseXP: [WorkoutXPAttributionPayload] = try skills.map { skillRow in
            guard let skill = Skill(rawValue: skillRow["skill"] as String) else {
                throw SQLiteHealthActivityStoreError.unknownStoredActivity(activityID)
            }
            return WorkoutXPAttributionPayload(skill: skill, xp: skillRow["base_xp"])
        }
        return HealthActivityReceiptPayload(submissionID: submissionID, activityID: activityID, linkState: linkState,
                                            method: method, explanation: explanation.message, baseXP: baseXP,
                                            duplicate: duplicate)
    }
}

enum SQLiteHealthActivityStoreError: Error, Equatable {
    case unknownStoredActivity(String)
    /// Defensive: the duplicate lookup already runs inside the same write
    /// transaction as the founding write, so this is unreachable in practice.
    case foundingRaced(String)
}

/// Whether anyone but `user` has already been paid for this Apple Health sample,
/// by either route. One phone can sign in as two people, and its Health history
/// belongs to the first who sent it.
func anotherPlayerSent(healthSample id: String, than user: UserID, in db: Database) throws -> Bool {
    try Bool.fetchOne(db, sql: """
        SELECT EXISTS (SELECT 1 FROM activity_record WHERE source = 'health' AND source_workout_id = ? AND user_id <> ?)
            OR EXISTS (SELECT 1 FROM derived_award WHERE award_id = ? AND user_id <> ?)
        """, arguments: [id, user.rawValue, DerivedAwardConstants.awardIDPrefix + id, user.rawValue]) ?? false
}
