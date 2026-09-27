import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// One activity settles once. Owner decision 2 (27 September 2026): its loot
/// must be the same whichever app's record arrives first, so nothing is
/// rolled at founding or at a link — only here, from the settled record set.
enum ActivitySettlementCause: String, Sendable, Equatable {
    case complete, deadline, waived
}

/// Draws this activity's one loot roll, in the same transaction as the write
/// that made it eligible (a link, an answer, or the settlement sweep).
/// `nil` when it is not yet settleable (not complete, not due, or held), or
/// already settled — a settled activity's row is never touched again.
@discardableResult
func settleActivity(
    _ activityID: String, now: Date,
    rules: HealthSessionRewardRules = HealthSessionRewardRules(clueScrollRules: .default, randomEventsEnabled: false, randomEventRules: .default),
    finalizer: SQLiteWorkoutOutcomeFinalizer = SQLiteWorkoutOutcomeFinalizer(),
    eventIDGenerator: @Sendable () -> String = makeWorkoutOutcomeEventID,
    waive: Bool = false,
    in db: Database, for user: UserID
) throws -> ActivitySettlementCause? {
    guard try Bool.fetchOne(db, sql: """
        SELECT NOT EXISTS (SELECT 1 FROM activity_settlement WHERE user_id = ? AND activity_id = ?)
        """, arguments: [user.rawValue, activityID]) == true else { return nil }
    guard let activityRow = try Row.fetchOne(db, sql: """
        SELECT occurred_at, settle_after, activity_type FROM activity WHERE user_id = ? AND activity_id = ?
        """, arguments: [user.rawValue, activityID]) else {
        throw SQLiteActivityAwardError.unknownStoredActivity(activityID)
    }
    let occurredAt = Date(timeIntervalSince1970: activityRow["occurred_at"] as Double)
    let settleAfter: Date? = (activityRow["settle_after"] as Double?).map(Date.init(timeIntervalSince1970:))
    guard let activityType = ActivityType(rawValue: activityRow["activity_type"] as String) else {
        throw SQLiteActivityAwardError.unknownStoredActivity(activityID)
    }

    struct RecordRow { let recordID: String; let source: String; let sourceWorkoutID: String; let linkState: String }
    let parsed = try Row.fetchAll(db, sql: """
        SELECT record_id, source, source_workout_id, link_state FROM activity_record
        WHERE user_id = ? AND activity_id = ?
        """, arguments: [user.rawValue, activityID]).map {
        RecordRow(recordID: $0["record_id"], source: $0["source"], sourceWorkoutID: $0["source_workout_id"], linkState: $0["link_state"])
    }
    // A record pays its activity as 'founding', 'linked' or (after a
    // Separate answer) 'separated' — that record is the sole reason its own
    // new activity exists, just as a founding record is.
    func pays(_ linkState: String) -> Bool { linkState == "founding" || linkState == "linked" || linkState == "separated" }
    let hasPending = parsed.contains { $0.linkState == "pending" }
    let payingSources = Set(parsed.filter { pays($0.linkState) }.map(\.source))
    let isComplete = !hasPending && payingSources.isSuperset(of: ["hevy", "health"])

    // Held: never while its Hevy workout's Energy outcome is pending —
    // Kinetics are priced from credited XP.
    let hevyWorkoutID = try String.fetchOne(db, sql: """
        SELECT source_workout_id FROM activity_record
        WHERE user_id = ? AND activity_id = ? AND source = 'hevy' AND link_state IN ('founding', 'linked', 'separated')
        LIMIT 1
        """, arguments: [user.rawValue, activityID])
    if let hevyWorkoutID {
        let energyStatus = try String.fetchOne(db, sql: """
            SELECT status FROM recovery_energy_xp_outcome WHERE user_id = ? AND workout_id = ?
            """, arguments: [user.rawValue, hevyWorkoutID])
        if energyStatus == "pending" { return nil }
    }

    let cause: ActivitySettlementCause
    if waive {
        cause = .waived
    } else if isComplete {
        cause = .complete
    } else if let settleAfter, now >= settleAfter {
        cause = .deadline
    } else {
        return nil
    }

    let payingRecordIDs = parsed.filter { pays($0.linkState) }.map(\.recordID).sorted()
    let seedKey = payingRecordIDs.joined(separator: "|")
    var baseXPBySkill: [Skill: Double] = [:]
    for row in try Row.fetchAll(db, sql: "SELECT skill, base_xp FROM activity_award_skill WHERE user_id = ? AND activity_id = ?",
                                arguments: [user.rawValue, activityID]) {
        guard let skill = Skill(rawValue: row["skill"] as String) else { throw SQLiteActivityAwardError.unknownStoredActivity(activityID) }
        baseXPBySkill[skill] = row["base_xp"]
    }
    let lootBaseXP = baseXPBySkill.values.reduce(0, +)
    try db.execute(sql: """
        INSERT INTO activity_settlement (user_id, activity_id, cause, seed_key, loot_base_xp, settled_at)
        VALUES (?, ?, ?, ?, ?, ?)
        """, arguments: [user.rawValue, activityID, cause.rawValue, seedKey, lootBaseXP, now.timeIntervalSince1970])
    guard !waive, lootBaseXP > 0 else { return cause }

    let seed = ActivitySettlement.seed(user: user, recordIDs: payingRecordIDs)
    let roller = SeededActivityLootRoll(seed: seed)
    let draws = SessionRewardDraws.draw(baseXPBySkill: baseXPBySkill, occurredAt: occurredAt,
                                        clueScrollRules: rules.clueScrollRules, dropRoll: roller.next)
    let beforeTotals = try readTotals(in: db, for: user)
    // A Hevy-held activity opens no outcome of its own (owner decision 6):
    // it is shown inside its workout's entry (stage 5).
    let opensOutcome = hevyWorkoutID == nil
    // The phone's `RandomEventHealthProof` already sends `"derived-" + <the
    // Health workout's own UUID>` (`sourceWorkoutID`, not `recordID` — see
    // stage 3 Task 4), so completion needs no phone change.
    let healthSourceWorkoutID = parsed.first { $0.source == "health" && pays($0.linkState) }?.sourceWorkoutID
    var roadwarden: (proofID: String, enduranceBaseXP: Double)?
    if let healthSourceWorkoutID, let enduranceBase = baseXPBySkill[.endurance], enduranceBase > 0 {
        roadwarden = (proofID: "derived-" + healthSourceWorkoutID, enduranceBaseXP: enduranceBase)
    }
    let context = SessionRewardContext(
        awardID: activityID, title: ActivityDisplayCopy.title(for: activityType),
        occurredAt: occurredAt, receivedAt: now, beforeTotals: beforeTotals,
        baseXPBySkill: baseXPBySkill, draws: draws, roadwarden: roadwarden,
        opensOutcome: opensOutcome, eventID: eventIDGenerator()
    )
    try writeEquipmentPilotRolls(workoutID: activityID, baseWorkoutXP: lootBaseXP, acquiredAt: occurredAt,
                                 pilotDropRoll: roller.next, in: db, for: user)
    try recordSessionRewards(context, rules: rules, finalizer: finalizer, replay: {
        try performReplay(anchor: occurredAt, reason: .activitySettlement, now: now, in: db, for: user)
    }, in: db, for: user)
    return cause
}

/// Sweeps every not-yet-settled activity, in `activity_id` order, and asks
/// `settleActivity` to decide each one — the single-source route to
/// settlement (its own deadline), the route for a Health workout that
/// reaches the server more than the window late, and the route for a
/// complete-but-held activity once its Hevy workout's Energy outcome turns
/// terminal (nothing else re-checks that hold; the initial link already
/// found the activity complete and was refused only by the hold).
@discardableResult
func settleDueActivities(
    now: Date,
    rules: HealthSessionRewardRules = HealthSessionRewardRules(clueScrollRules: .default, randomEventsEnabled: false, randomEventRules: .default),
    finalizer: SQLiteWorkoutOutcomeFinalizer = SQLiteWorkoutOutcomeFinalizer(),
    eventIDGenerator: @Sendable () -> String = makeWorkoutOutcomeEventID,
    in db: Database, for user: UserID
) throws -> Int {
    let ids = try String.fetchAll(db, sql: """
        SELECT a.activity_id FROM activity a
        WHERE a.user_id = ?
          AND NOT EXISTS (SELECT 1 FROM activity_settlement s WHERE s.user_id = a.user_id AND s.activity_id = a.activity_id)
        ORDER BY a.activity_id
        """, arguments: [user.rawValue])
    var settled = 0
    for id in ids {
        if try settleActivity(id, now: now, rules: rules, finalizer: finalizer, eventIDGenerator: eventIDGenerator,
                              in: db, for: user) != nil {
            settled += 1
        }
    }
    return settled
}

/// `ActivitySettlementService`'s store (stage 4 Task 5): wraps
/// `settleDueActivities` in its own write transaction, in
/// `SQLiteHealthActivityStore`'s style — the same construction parameters, so
/// `SQLiteStoreSet` can build every activity-related store from one set of
/// arguments.
public struct SQLiteActivitySettlementStore: ActivitySettlementStore {
    private let database: IronroadDatabase
    private let randomEventsEnabled: Bool
    private let randomEventRules: RandomEventRules
    private let content: any WorkoutOutcomeContentProviding
    private let deliveryCreationEnabled: Bool
    private let clueScrollRules: ClueScrollRules

    public init(
        database: IronroadDatabase,
        randomEventsEnabled: Bool = false,
        randomEventRules: RandomEventRules = .default,
        content: any WorkoutOutcomeContentProviding = EnglishWorkoutOutcomeContentV1(),
        deliveryCreationEnabled: Bool = false,
        clueScrollRules: ClueScrollRules = .default
    ) {
        self.database = database
        self.randomEventsEnabled = randomEventsEnabled
        self.randomEventRules = randomEventRules
        self.content = content
        self.deliveryCreationEnabled = deliveryCreationEnabled
        self.clueScrollRules = clueScrollRules
    }

    public func settleDue(now: Date, for user: UserID) async throws -> Int {
        try await database.writer.write { db in
            try settleDueActivities(
                now: now,
                rules: HealthSessionRewardRules(clueScrollRules: clueScrollRules,
                    randomEventsEnabled: randomEventsEnabled, randomEventRules: randomEventRules),
                finalizer: SQLiteWorkoutOutcomeFinalizer(content: content, deliveryCreationEnabled: deliveryCreationEnabled),
                in: db, for: user
            )
        }
    }
}

/// A named stream, seeded once by the settled record set, that draws every
/// unit roll settlement needs (session drops, the equipment pilot). A class
/// because `SessionRewardDraws.draw` and `writeEquipmentPilotRolls` both take
/// a repeatable `() -> Double` closure — the same shape the legacy random
/// path uses — rather than an `inout SeededStream`; used only synchronously,
/// inside one write transaction.
private final class SeededActivityLootRoll: @unchecked Sendable {
    private var stream: SeededStream
    init(seed: UInt64) { stream = SeededStream(seed: seed, name: "activity-loot") }
    func next() -> Double { Double(stream.next() >> 11) / 9_007_199_254_740_992 }
}
