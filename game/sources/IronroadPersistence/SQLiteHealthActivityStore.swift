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
    private let healthVisitorsEnabled: Bool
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
        healthVisitorsEnabled: Bool = false,
        content: any WorkoutOutcomeContentProviding = EnglishWorkoutOutcomeContentV1(),
        deliveryCreationEnabled: Bool = false,
        clueScrollRules: ClueScrollRules = .default,
        mixingEnabled: Bool = false,
        dropRoll: @escaping @Sendable () -> Double = { Double.random(in: 0..<1) },
        pilotDropRoll: @escaping @Sendable () -> Double = { Double.random(in: 0..<1) },
        // With outfits, a new activity counts under `ScoringVersion.withOutfits`, as a new workout does.
        outfits: OutfitLadder? = nil,
        logger: Logger = Logger(label: "ironroad.health-activities")
    ) {
        self.database = database
        self.bodyMassResolver = bodyMassResolver
        self.muscleMemoryRules = muscleMemoryRules
        self.randomEventsEnabled = randomEventsEnabled
        self.healthVisitorsEnabled = healthVisitorsEnabled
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
            // One that Ironroad recorded was never among Health's to delete, and
            // may have waited on the phone until now. The player may still have
            // deleted it by itself.
            func isLeft(by session: EndedSession?) throws -> Bool {
                try submission.isRecordedHere == true
                    ? isDeletedByItself(record.sourceWorkoutID, session: session, in: db, for: user)
                    : isLeftOut(record.sourceWorkoutID, session: session, kind: .healthWorkouts, in: db, for: user)
            }
            if try isLeft(by: nil) { return .duplicate(Self.leftOut(submission, record: record)) }
            if let repeated = try answerToARepeat(submission, record: record, receivedAt: receivedAt, in: db, for: user) { return repeated }
            // Another device's copy, which has an id of its own.
            let session = EndedSession(kind: record.activity.rawValue, endedAt: record.windowEnd.timeIntervalSince1970)
            if try isLeft(by: session) { return .duplicate(Self.leftOut(submission, record: record)) }
            // After the repeats, so what was paid before this rule stays paid.
            if submission.isRecordedHere != true, try isFromBeforeJoiningDay(record.windowEnd, in: db, for: user) {
                return .duplicate(Self.leftOut(submission, record: record, because: .beforeJoining))
            }
            guard try !anotherPlayerSent(healthSample: record.sourceWorkoutID, than: user, in: db) else { return .conflict }
            let previouslyVisible = try visibleEnergyHistoryActivityIDs(in: db, for: user)
            let resolution = try resolveActivity(
                ActivityAwardRequest(record: record,
                                     rulesVersion: outfits == nil ? submission.formulaVersion : ScoringVersion.withOutfits.id),
                causeKey: "health-import:\(record.recordID)", recordedAt: receivedAt,
                settlementRules: HealthSessionRewardRules(clueScrollRules: clueScrollRules,
                    randomEventsEnabled: randomEventsEnabled, randomEventRules: randomEventRules,
                    mixingEnabled: mixingEnabled, healthVisitorsEnabled: healthVisitorsEnabled),
                settlementFinalizer: SQLiteWorkoutOutcomeFinalizer(content: content, deliveryCreationEnabled: deliveryCreationEnabled),
                bodyMassResolver: bodyMassResolver,
                in: db, for: user
            )
            try noteRecordedHere(submission.isRecordedHere, recordID: record.recordID, in: db, for: user)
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
                // `answerToARepeat` above, inside this same transaction,
                // already ruled out an existing `record_id`.
                throw SQLiteHealthActivityStoreError.foundingRaced(record.recordID)
            }
            try capturePublishedActivityEnergyHistory(excluding: previouslyVisible, at: receivedAt, in: db, for: user)
            return .recorded(try receipt(submissionID: submission.submissionID, activityID: activityID,
                                         linkState: linkState, duplicate: false, in: db, for: user))
        }
    }

    /// What the phone is told of an outing the player deleted from this server,
    /// or did before they joined. It is a repeat worth nothing, so the phone does
    /// not send it again.
    private static func leftOut(_ submission: HealthActivitySubmission, record: ActivityRecord,
                                because reason: ActivityReceiptCopy = .deletedByPlayer) -> HealthActivityReceiptPayload {
        HealthActivityReceiptPayload(
            submissionID: submission.submissionID, activityID: ActivityAwards.activityID(foundingRecordID: record.recordID),
            linkState: .founding, method: submission.method, explanation: reason.message,
            baseXP: [], duplicate: true)
    }

    /// What a second copy of an outing is told: from the same device after a
    /// lost answer, or from another one, which may know it by another ID. Nil
    /// for an outing that has not been here before.
    ///
    /// Two devices can work out slightly different figures, so the first copy's
    /// stand, unless the second read more of the outing (`raiseToFullerReading`).
    /// The answer names the ID that was sent, because the iPhone refuses any
    /// other and would send again for ever.
    private func answerToARepeat(_ submission: HealthActivitySubmission, record: ActivityRecord, receivedAt: Date,
                                 in db: Database, for user: UserID) throws -> HealthActivityRecordResult? {
        let sql = "SELECT activity_id, link_state FROM activity_record WHERE user_id = ? AND record_id = ?"
        var firstID = record.recordID
        var row = try Row.fetchOne(db, sql: sql, arguments: [user.rawValue, firstID])
        let isSameID = row != nil
        if !isSameID, let known = try sameOuting(activity: record.activity, start: record.windowStart, end: record.windowEnd,
                                                 distanceMetres: record.distanceMetres, for: user, in: db) {
            firstID = known
            row = try Row.fetchOne(db, sql: sql, arguments: [user.rawValue, firstID])
        }
        guard let row else { return nil }
        let first = try readActivityRecord(recordID: firstID, in: db, for: user)
        // One ID names one outing, so its distance may be anything. Its kind
        // and its times may not.
        guard first.activity == record.activity, withinSameOutingSeconds(first.windowStart, record.windowStart),
              withinSameOutingSeconds(first.windowEnd, record.windowEnd) else { return .conflict }
        let activityID: String = row["activity_id"]
        guard let linkState = ActivityLinkState(rawValue: row["link_state"] as String) else {
            throw SQLiteHealthActivityStoreError.unknownStoredActivity(activityID)
        }
        // Health's copy of a run may have come before the run itself. That it is
        // Health's says nothing of the one that is here.
        if submission.isRecordedHere == true { try noteRecordedHere(true, recordID: firstID, in: db, for: user) }
        logRepeat(of: first, sent: record, isSameID: isSameID)
        // Apple Health's own copy came first, and only Ironroad's says which plan it was.
        if let planID = record.planID {
            try db.execute(sql: "UPDATE activity_record SET plan_id = ? WHERE user_id = ? AND record_id = ? AND plan_id IS NULL",
                           arguments: [planID, user.rawValue, firstID])
        }
        let told = try noteSetTime(record.plannedSeconds, on: firstID, at: receivedAt, in: db, for: user)
        if let anchor = try raiseToFullerReading(firstID, with: record, at: receivedAt, in: db, for: user) ?? told {
            try performReplay(anchor: anchor, reason: .activityRevision, now: receivedAt,
                              in: db, for: user, bodyMassResolver: bodyMassResolver)
        }
        return .duplicate(try receipt(submissionID: submission.submissionID, activityID: activityID,
                                      linkState: linkState, duplicate: true, in: db, for: user))
    }

    /// One line for every repeat: how the outing was recognised, and how far
    /// apart the two copies are. Never whose it was, which one, or its figures.
    private func logRepeat(of first: ActivityRecord, sent second: ActivityRecord, isSameID: Bool) {
        // A figure beside no figure would be the figure itself.
        func apart(_ one: Double?, _ other: Double?) -> String {
            switch (one.flatMap { $0 > 0 ? $0 : nil }, other.flatMap { $0 > 0 ? $0 : nil }) {
            case (nil, nil): "both_missing"
            case (let one?, let other?): String(format: "%.3f", abs(one - other))
            default: "one_missing"
            }
        }
        let isIdentical = first.windowStart == second.windowStart && first.windowEnd == second.windowEnd
            && first.activeSeconds == second.activeSeconds && first.distanceMetres == second.distanceMetres
            && first.averageWatts == second.averageWatts && first.heartRateBaseXP == second.heartRateBaseXP
        logger.info("An outing already recorded was sent again", metadata: [
            "repeat": .string(!isSameID ? "matched_by_times" : isIdentical ? "same_id_same_figures" : "same_id_other_figures"),
            "startSecondsApart": .string(apart(first.windowStart.timeIntervalSince1970, second.windowStart.timeIntervalSince1970)),
            "endSecondsApart": .string(apart(first.windowEnd.timeIntervalSince1970, second.windowEnd.timeIntervalSince1970)),
            "activeSecondsApart": .string(apart(first.activeSeconds, second.activeSeconds)),
            "distanceMetresApart": .string(apart(first.distanceMetres, second.distanceMetres)),
            "averageWattsApart": .string(apart(first.averageWatts, second.averageWatts)),
            "heartRateFigure": .string(first.heartRateBaseXP == second.heartRateBaseXP ? "same" : "different"),
        ])
    }

    private func receipt(submissionID: String, activityID: String, linkState: ActivityLinkState, duplicate: Bool,
                         in db: Database, for user: UserID) throws -> HealthActivityReceiptPayload {
        guard let row = try Row.fetchOne(db, sql: "SELECT method, explanation FROM activity WHERE user_id = ? AND activity_id = ?",
                                         arguments: [user.rawValue, activityID]),
              let method = ActivityScoreMethod(rawValue: row["method"] as String),
              let explanation = ActivityScoreCopy(rawValue: row["explanation"] as String)
        else { throw SQLiteHealthActivityStoreError.unknownStoredActivity(activityID) }
        // Review finding 11 (PR #187, 28 Sep 2026): a record still awaiting
        // "Same activity?" has been paid nothing. The skills below are the
        // *target* activity's, whichever record is paying it, so reading them
        // here would report XP this record never had. Method and explanation
        // still describe the activity's current score.
        let skills = linkState == .pending ? [] : try Row.fetchAll(
            db, sql: "SELECT skill, base_xp FROM activity_award_skill WHERE user_id = ? AND activity_id = ?",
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
    if try anotherPlayerDeleted(healthSample: id, than: user, in: db) { return true }
    return try Bool.fetchOne(db, sql: """
        SELECT EXISTS (SELECT 1 FROM activity_record WHERE source = 'health' AND source_workout_id = ? AND user_id <> ?)
            OR EXISTS (SELECT 1 FROM derived_award WHERE award_id = ? AND user_id <> ?)
        """, arguments: [id, user.rawValue, DerivedAwardConstants.awardIDPrefix + id, user.rawValue]) ?? false
}
