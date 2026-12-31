import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Logging

/// One activity settles once. Owner decision 2 (27 September 2026): its loot
/// must be the same whichever app's record arrives first, so nothing is
/// rolled at founding or at a link — only here, from the settled record set.
enum ActivitySettlementCause: String, Sendable, Equatable {
    case complete, deadline, waived
}

/// Draws this activity's one loot roll, in the same transaction as the write
/// that made it eligible (a link, an answer, or the settlement sweep).
/// `nil` when it is held (its Hevy workout's Energy is still pending), or
/// already settled — a settled activity's row is never touched again.
@discardableResult
func settleActivity(
    _ activityID: String, now: Date,
    rules: HealthSessionRewardRules = HealthSessionRewardRules(clueScrollRules: .default, randomEventsEnabled: false, randomEventRules: .default),
    finalizer: SQLiteWorkoutOutcomeFinalizer = SQLiteWorkoutOutcomeFinalizer(),
    eventIDGenerator: @Sendable () -> String = makeWorkoutOutcomeEventID,
    waive: Bool = false,
    // Review blocker 2 (PR #187, 28 Sep 2026): no default. Settlement's
    // replay (`performReplay` below) resolves body mass for every non-frozen
    // workout at v2+ ever scored, not only those after its own anchor, so an
    // account with real lifting history throws `bodyMassRequired` under the
    // old default resolver (`{ _, _, _ in nil }`) the instant any activity
    // settles or answers. Every caller must supply the store's own dated
    // resolver so this cannot recur silently.
    bodyMassResolver: @escaping ProjectionBodyMassResolver,
    in db: Database, for user: UserID
) throws -> ActivitySettlementCause? {
    guard try Bool.fetchOne(db, sql: """
        SELECT NOT EXISTS (SELECT 1 FROM activity_settlement WHERE user_id = ? AND activity_id = ?)
        """, arguments: [user.rawValue, activityID]) == true else { return nil }
    guard let activityRow = try Row.fetchOne(db, sql: """
        SELECT occurred_at, activity_type, scoring_version FROM activity WHERE user_id = ? AND activity_id = ?
        """, arguments: [user.rawValue, activityID]) else {
        throw SQLiteActivityAwardError.unknownStoredActivity(activityID)
    }
    let occurredAt = Date(timeIntervalSince1970: activityRow["occurred_at"] as Double)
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

    // Owner question 10 (15 October 2026): no settlement window. A
    // single-source activity settles the moment it is recorded, cause
    // `.deadline`, ignoring any `settle_after` stored under the old
    // six-hour default, so an activity still waiting on one settles at the
    // sweep's next pass after deploy.
    let cause: ActivitySettlementCause
    if waive {
        cause = .waived
    } else if isComplete {
        cause = .complete
    } else {
        cause = .deadline
    }

    let payingRecordIDs = parsed.filter { pays($0.linkState) }.map(\.recordID).sorted()
    let seedKey = payingRecordIDs.joined(separator: "|")
    var baseXPBySkill: [Skill: Double] = [:]
    for row in try Row.fetchAll(db, sql: "SELECT skill, base_xp FROM activity_award_skill WHERE user_id = ? AND activity_id = ?",
                                arguments: [user.rawValue, activityID]) {
        guard let skill = Skill(rawValue: row["skill"] as String) else { throw SQLiteActivityAwardError.unknownStoredActivity(activityID) }
        baseXPBySkill[skill] = row["base_xp"]
    }
    let lootBaseXP = baseXPBySkill.total
    try db.execute(sql: """
        INSERT INTO activity_settlement (user_id, activity_id, cause, seed_key, loot_base_xp, settled_at)
        VALUES (?, ?, ?, ?, ?, ?)
        """, arguments: [user.rawValue, activityID, cause.rawValue, seedKey, lootBaseXP, now.timeIntervalSince1970])
    guard !waive, lootBaseXP > 0 else { return cause }

    let seed = ActivitySettlement.seed(user: user, recordIDs: payingRecordIDs)
    let roller = SeededActivityLootRoll(seed: seed)
    // Its own stream per item, so no other draw depends on the gear table.
    let gearRoll: (ItemID) -> Double = { itemID in
        var stream = SeededStream(seed: seed, name: "gear:\(itemID.rawValue)")
        return stream.nextUnit()
    }
    let draws = SessionRewardDraws.draw(baseXPBySkill: baseXPBySkill, activity: activityType, occurredAt: occurredAt,
                                        clueScrollRules: rules.clueScrollRules, mixingEnabled: rules.mixingEnabled,
                                        dropRoll: roller.next, gearRoll: gearRoll)
    let beforeTotals = try totalsWithoutActivity(activityID, in: db, for: user)
    // What was on as it was first recorded, as `readActivityEntries` pays it.
    if let skillGear = ScoringVersion.supported(id: activityRow["scoring_version"])?.skillGear,
       let arrivedAt = try Double.fetchOne(db, sql: "SELECT MIN(recorded_at) FROM activity_record WHERE user_id = ? AND activity_id = ?",
                                           arguments: [user.rawValue, activityID]),
       let worn = try readWornGear(at: Date(timeIntervalSince1970: arrivedAt), in: db, for: user) {
        try wearGear(skillGear.used(worn: worn.wornBySlot, levelsBySkill: peakLevels(beforeTotals),
                                    inSessionEarning: baseXPBySkill, activity: activityType),
                     by: .workout, id: activityID, at: now, in: db, for: user)
    }
    // A Hevy-held activity opens no outcome of its own (owner decision 6):
    // it is shown inside its workout's entry (stage 5).
    let opensOutcome = hevyWorkoutID == nil
    // The phone claims a visit under `"derived-" + <the Health workout's own
    // UUID>` (`sourceWorkoutID`, not `recordID` — see stage 3 Task 4). It
    // files the outing itself as `health-<uuid>`, and
    // `RandomEventHealthProof.claimID` turns the one into the other.
    let healthSourceWorkoutID = parsed.first { $0.source == "health" && pays($0.linkState) }?.sourceWorkoutID
    var roadwarden: (proofID: String, enduranceBaseXP: Double)?
    if let healthSourceWorkoutID, let enduranceBase = baseXPBySkill[.endurance], enduranceBase > 0 {
        roadwarden = (proofID: "derived-" + healthSourceWorkoutID, enduranceBaseXP: enduranceBase)
    }
    let context = SessionRewardContext(
        awardID: activityID, title: ActivityDisplayCopy.title(for: activityType),
        occurredAt: occurredAt, receivedAt: now, beforeTotals: beforeTotals,
        baseXPBySkill: baseXPBySkill, draws: draws, roadwarden: roadwarden,
        healthSession: healthSourceWorkoutID.map { ("derived-" + $0, Set(baseXPBySkill.filter { $0.value > 0 }.keys)) },
        opensOutcome: opensOutcome, eventID: eventIDGenerator()
    )
    try writeEquipmentPilotRolls(workoutID: activityID, baseWorkoutXP: lootBaseXP, acquiredAt: occurredAt,
                                 pilotDropRoll: roller.next, in: db, for: user)
    try recordSessionRewards(context, rules: rules, finalizer: finalizer, replay: {
        try performReplay(anchor: occurredAt, reason: .activitySettlement, now: now, in: db, for: user,
                          bodyMassResolver: bodyMassResolver)
    }, in: db, for: user)
    // Review finding 5 (PR #187, 28 Sep 2026): a Hevy-held activity opens no
    // outcome of its own (`opensOutcome == false`, owner decision 6), so
    // `recordSessionRewards`'s own finalisation — reached only through
    // `openAndFinishHealthOutcome` when `context.opensOutcome` is true —
    // never runs for it, and the Hevy workout's own outcome was already
    // finalised under its own id before this activity even existed. Without
    // this, a pilot win rolled here stays `won = 1, finalized_at IS NULL`
    // forever: no bag item, no push. Finalise it directly under the
    // activity's own id, and — re-review, 28 Sep, the residual gap in the
    // "mostly fixed" note — send the discovery push exactly as
    // `SQLiteWorkoutOutcomeFinalizer` does for a workout that opens its own
    // outcome, so a Hevy-held win is not silently discovered.
    if !opensOutcome {
        // A linked row can finish its match before its Energy settles.
        try grantPlumKnot(workoutID: activityID, at: now, in: db, for: user)
        let newlyFinalizedDiscoveries = try finalizeEquipmentDiscoveries(workoutID: activityID, finalizedAt: now, in: db, for: user)
        try queueEquipmentDiscoveryPush(newlyFinalizedDiscoveries,
            deliveryCreationEnabled: finalizer.deliveryCreationEnabled, in: db, for: user)
    }
    return cause
}

/// Every skill total without this activity's own XP, so that a settlement
/// arriving after the XP has landed still records what the activity changed.
/// Decay is capped at what is left: a skill resting on this activity alone may
/// have faded since, and a negative total would stop its result from opening.
private func totalsWithoutActivity(_ activityID: String, in db: Database, for user: UserID) throws -> [SkillTotals] {
    try readTotals(in: db, for: user, excludingEarnedWorkoutID: activityID).map { row in
        SkillTotals(skill: row.skill, earned: row.earned, granted: row.granted,
                    decayed: min(row.decayed, row.earned + row.granted + row.muscleMemory),
                    muscleMemory: row.muscleMemory)
    }
}

/// Read-only: today's not-yet-settled activities, in `activity_id` order,
/// bounded by `limit` — the sweep's own store settles each one in its own
/// transaction (review finding 6), so this is the shared list both that
/// per-activity loop and the atomic `settleDueActivities` below read from.
func dueActivityIDs(limit: Int = 500, in db: Database, for user: UserID) throws -> [String] {
    // Re-review (PR #187, 28 Sep 2026): ordered by `settle_after`, not
    // `activity_id` — every activity gets a `settle_after` at founding
    // (`occurred_at + windowSeconds`), so the earliest deadline sorts first,
    // whether or not it has actually been checked yet. This way a `limit`
    // this order never reaches, since nothing genuinely more overdue ever
    // sorts after it, so an unrelated backlog of not-yet-due or held
    // activities can never starve a truly overdue one out of a 500-row pass.
    try String.fetchAll(db, sql: """
        SELECT a.activity_id FROM activity a
        WHERE a.user_id = ?
          AND NOT EXISTS (SELECT 1 FROM activity_settlement s WHERE s.user_id = a.user_id AND s.activity_id = a.activity_id)
          AND NOT \(activityIsDeletedSQL("a"))
        ORDER BY a.settle_after ASC, a.activity_id ASC
        LIMIT ?
        """, arguments: [user.rawValue, limit])
}

/// Sweeps every not-yet-settled activity, in `activity_id` order, and asks
/// `settleActivity` to decide each one. With no settlement window (owner
/// question 10, 15 October 2026) an activity normally settles inline as it
/// is recorded; this is the route for one held by its Hevy workout's
/// pending Energy outcome once that turns terminal (nothing else re-checks
/// that hold), and for any activity still unsettled from before the window
/// was removed.
///
/// All in the caller's single transaction — direct tests use this for atomic
/// before/after inspection of a whole batch. `ActivitySettlementService`'s
/// production sweep does not: `SQLiteActivitySettlementStore.settleDue`
/// settles each id in its own transaction instead (review finding 6), so one
/// bad activity cannot block the rest, and the writer lock is never held for
/// N full replays at once.
@discardableResult
func settleDueActivities(
    now: Date,
    rules: HealthSessionRewardRules = HealthSessionRewardRules(clueScrollRules: .default, randomEventsEnabled: false, randomEventRules: .default),
    finalizer: SQLiteWorkoutOutcomeFinalizer = SQLiteWorkoutOutcomeFinalizer(),
    eventIDGenerator: @Sendable () -> String = makeWorkoutOutcomeEventID,
    bodyMassResolver: @escaping ProjectionBodyMassResolver,
    in db: Database, for user: UserID
) throws -> Int {
    let ids = try dueActivityIDs(in: db, for: user)
    var settled = 0
    for id in ids {
        if try settleActivity(id, now: now, rules: rules, finalizer: finalizer, eventIDGenerator: eventIDGenerator,
                              bodyMassResolver: bodyMassResolver, in: db, for: user) != nil {
            settled += 1
        }
    }
    return settled
}

/// Until December 2026 deleting an activity hid its Log entry and went on
/// paying it. Puts right whatever that left, in one replay from the earliest
/// change, and returns whether there was any. The change goes in the inbox
/// without an alert: it is this server's correction, not news.
func withdrawDeletedActivities(now: Date, bodyMassResolver: @escaping ProjectionBodyMassResolver,
                               in db: Database, for user: UserID) throws -> Bool {
    let previouslyVisible = try visibleEnergyHistoryActivityIDs(in: db, for: user)
    var changes = try [settleAroundDeletedActivities(at: now, bodyMassResolver: bodyMassResolver, in: db, for: user)]
    if let row = try Row.fetchOne(db, sql: """
        SELECT log.workout_id, log.ended_at FROM workout_log log
        JOIN activity a ON a.user_id = log.user_id AND a.activity_id = log.workout_id
        WHERE log.user_id = ? AND log.deleted_at IS NOT NULL
          AND EXISTS (SELECT 1 FROM xp_event event WHERE event.user_id = log.user_id
                      AND event.workout_id = log.workout_id AND event.kind = 'earned')
        ORDER BY log.ended_at, log.workout_id LIMIT 1
        """, arguments: [user.rawValue]) {
        changes.append(.init(occurredAt: Date(timeIntervalSince1970: row["ended_at"]), deletedActivityID: row["workout_id"]))
    }
    guard let first = changes.compactMap({ $0 }).min(by: { $0.occurredAt < $1.occurredAt }) else { return false }
    // Named for this pass, not for good: this release can be rolled back, and
    // the older server pays a deleted activity again at its next replay.
    try performReplay(anchor: first.occurredAt, reason: .hevyDelete, now: now, in: db, for: user,
                      bodyMassResolver: bodyMassResolver,
                      causeKey: "activity-withdrawn:\(first.deletedActivityID):\(now.timeIntervalSince1970)",
                      sourceWorkoutID: first.deletedActivityID)
    try capturePublishedActivityEnergyHistory(excluding: previouslyVisible, at: now, in: db, for: user)
    return true
}

/// `ActivitySettlementService`'s store (stage 4 Task 5): wraps
/// `settleDueActivities` in its own write transaction, in
/// `SQLiteHealthActivityStore`'s style — the same construction parameters, so
/// `SQLiteStoreSet` can build every activity-related store from one set of
/// arguments.
public struct SQLiteActivitySettlementStore: ActivitySettlementStore {
    /// The largest number of activities one `settleDue` call settles. Review
    /// finding 6: bounds one sweep pass, so a large backlog (a cold start, or
    /// the flag switched on for the first time) cannot hold the process busy
    /// indefinitely in a single call — later ids are simply picked up on the
    /// service's next tick.
    static let maximumBatchSize = 500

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
    private let logger: Logger

    public init(
        database: IronroadDatabase,
        randomEventsEnabled: Bool = false,
        randomEventRules: RandomEventRules = .default,
        healthVisitorsEnabled: Bool = false,
        content: any WorkoutOutcomeContentProviding = EnglishWorkoutOutcomeContentV1(),
        deliveryCreationEnabled: Bool = false,
        clueScrollRules: ClueScrollRules = .default,
        mixingEnabled: Bool = false,
        bodyMassResolver: @escaping ProjectionBodyMassResolver,
        logger: Logger = Logger(label: "ironroad.activity-settlement-store")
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
        self.logger = logger
    }

    /// One transaction per activity (review finding 6): a single bad
    /// activity — corrupt evidence, a missing body-mass reading, anything —
    /// is logged and skipped rather than rolling back every other
    /// settlement in the pass, and the writer lock is only ever held for one
    /// replay at a time rather than the whole backlog's.
    public func settleDue(now: Date, for user: UserID) async throws -> Int {
        do {
            if try await database.writer.write({ db in
                try withdrawDeletedActivities(now: now, bodyMassResolver: bodyMassResolver, in: db, for: user)
            }) { logger.notice("Withdrew XP still paid for deleted activities") }
        } catch let error where !(error is CancellationError) {
            // Never holds up the settlements below; the next pass tries again.
            logger.error("Could not withdraw XP paid for deleted activities", metadata: [
                "error": .string(String(describing: error))
            ])
        }
        let ids = try await database.writer.read { db in
            try dueActivityIDs(limit: Self.maximumBatchSize, in: db, for: user)
        }
        var settled = 0
        for id in ids {
            do {
                let cause = try await database.writer.write { db in
                    let previouslyVisible = try visibleEnergyHistoryActivityIDs(in: db, for: user)
                    let cause = try settleActivity(
                        id, now: now,
                        rules: HealthSessionRewardRules(clueScrollRules: clueScrollRules,
                            randomEventsEnabled: randomEventsEnabled, randomEventRules: randomEventRules,
                            mixingEnabled: mixingEnabled, healthVisitorsEnabled: healthVisitorsEnabled),
                        finalizer: SQLiteWorkoutOutcomeFinalizer(content: content, deliveryCreationEnabled: deliveryCreationEnabled),
                        bodyMassResolver: bodyMassResolver, in: db, for: user
                    )
                    if cause != nil {
                        try capturePublishedActivityEnergyHistory(excluding: previouslyVisible, at: now, in: db, for: user)
                    }
                    return cause
                }
                if cause != nil { settled += 1 }
            } catch is CancellationError {
                // Re-review (PR #187, 28 Sep 2026): a graceful shutdown
                // mid-sweep must actually stop the sweep, not be logged and
                // swallowed like any other per-activity failure -- the
                // generic catch below used to keep settling up to
                // `maximumBatchSize` activities after cancellation before
                // the caller ever saw it.
                throw CancellationError()
            } catch {
                logger.error("Could not settle activity; skipping and continuing the sweep", metadata: [
                    "activityID": .string(id),
                    "error": .string(String(describing: error))
                ])
            }
        }
        return settled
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
    func next() -> Double { stream.nextUnit() }
}
