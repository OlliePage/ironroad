import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// Whetstones (`it-charged-items`, migration `v110-whetstone`): using one,
/// what each session is paid by the stones at work, and finding one.
///
/// A payment is a granted award, as a lamp's is, dated by the server's clock.
/// So a replay leaves it alone, and it never moves decay, the pets, the
/// neglect bonus or Kinetics. It has no table of its own: `xp_event` holds
/// what was paid, under an id that names the use and the session.
public struct SQLiteWhetstoneStore: WhetstoneStore {
    private let database: IronroadDatabase
    private let liveDecay: Bool
    private let bodyMassResolver: ProjectionBodyMassResolver

    /// `liveDecay` as `SQLiteLampStore` takes it: the charge is priced from
    /// the level the phone was shown.
    public init(database: IronroadDatabase, liveDecay: Bool = false,
                bodyMassResolver: @escaping ProjectionBodyMassResolver = { _, _, _ in nil }) {
        self.database = database
        self.liveDecay = liveDecay
        self.bodyMassResolver = bodyMassResolver
    }

    /// `IRONROAD_WHETSTONE`. Off stops new finds and new uses; a stone at work
    /// goes on paying, because its player has already spent it.
    public func configure(enabled: Bool, at date: Date) async throws {
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO whetstone_state (id, enabled, activated_at) VALUES (1, ?, ?)
                ON CONFLICT(id) DO UPDATE SET enabled = excluded.enabled,
                    activated_at = COALESCE(whetstone_state.activated_at, excluded.activated_at)
                """, arguments: [enabled, enabled ? date.timeIntervalSince1970 : nil])
        }
    }

    public func use(_ request: WhetstoneUseRequest, at date: Date, for user: UserID) async throws -> WhetstoneUseResult {
        try validate(occurredAt: date)
        return try await database.writer.write { [liveDecay, bodyMassResolver] db in
            func used(duplicate: Bool) throws -> WhetstoneUseResult {
                guard let row = try Row.fetchOne(db, sql: "SELECT * FROM whetstone_use WHERE user_id = ? AND request_id = ?",
                                                 arguments: [user.rawValue, request.requestID]) else {
                    throw SQLiteWhetstoneError.invalidStoredUse
                }
                return .used(WhetstoneUseResponse(requestID: request.requestID, stone: try readStone(row),
                                                  bag: try bagReadBag(db, for: user), duplicate: duplicate))
            }
            // Before every refusal: a retry is told what happened the first
            // time, whatever has changed since.
            if let skill = try String.fetchOne(db, sql: "SELECT skill FROM whetstone_use WHERE user_id = ? AND request_id = ?",
                                               arguments: [user.rawValue, request.requestID]) {
                return skill == request.skill.rawValue ? try used(duplicate: true) : .conflict
            }
            guard try whetstonesAreOn(in: db) else { return .refused(.switchedOff) }
            let held = try Int.fetchOne(db, sql: "SELECT quantity FROM bag_item WHERE user_id = ? AND item_id = ?",
                                        arguments: [user.rawValue, Whetstone.itemID.rawValue]) ?? 0
            guard held > 0 else { return .refused(.notHeld) }
            guard try stonesAtWork(in: db, for: user)[request.skill] == nil else { return .refused(.alreadyAtWork) }
            let total = try readShownTotals(of: request.skill, at: date, liveDecay: liveDecay, in: db, for: user,
                                            bodyMassResolver: bodyMassResolver)?.total ?? 0
            guard let charge = Whetstone.charge(atTotalXP: total) else { return .refused(.skillAtMaximumLevel) }

            try bagAdjust(db, item: Whetstone.itemID, by: -1, at: date, for: user)
            try db.execute(sql: """
                INSERT INTO whetstone_use (user_id, request_id, skill, level, charge, remaining, used_at)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """, arguments: [user.rawValue, request.requestID, request.skill.rawValue,
                                 LampSpend.level(forTotalXP: total), charge, Double(charge), date.timeIntervalSince1970])
            return try used(duplicate: false)
        }
    }

    public func whetstones(for user: UserID) async throws -> WhetstonesPayload {
        try await database.writer.read { db in
            let working = try stonesAtWork(in: db, for: user).values.map(\.stone)
            return WhetstonesPayload(canUse: try whetstonesAreOn(in: db),
                                     atWork: working.sorted { $0.skill.rawValue < $1.skill.rawValue },
                                     payments: try readWhetstonePayments(in: db, for: user))
        }
    }
}

enum SQLiteWhetstoneError: Error, Equatable {
    case invalidStoredUse
}

func migrateWhetstones(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE whetstone_state (id INTEGER PRIMARY KEY CHECK(id = 1), enabled INTEGER NOT NULL, activated_at DOUBLE);
        CREATE TABLE whetstone_use (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            user_id TEXT NOT NULL,
            request_id TEXT NOT NULL,
            skill TEXT NOT NULL,
            level INTEGER NOT NULL,
            charge INTEGER NOT NULL CHECK (charge > 0),
            remaining DOUBLE NOT NULL CHECK (remaining >= 0 AND remaining <= charge),
            used_at DOUBLE NOT NULL,
            finished_at DOUBLE,
            UNIQUE (user_id, request_id)
        );
        CREATE UNIQUE INDEX idx_whetstone_one_at_work ON whetstone_use (user_id, skill) WHERE finished_at IS NULL;
        CREATE TABLE whetstone_roll (
            user_id TEXT NOT NULL,
            workout_id TEXT NOT NULL,
            roll DOUBLE NOT NULL CHECK (roll >= 0 AND roll < 1),
            chance DOUBLE NOT NULL CHECK (chance > 0 AND chance <= 1),
            base_xp DOUBLE NOT NULL CHECK (base_xp > 0),
            PRIMARY KEY (user_id, workout_id)
        );
        """)
}

// MARK: - A session

/// Pays a session from the stones at work, then judges whether it found one.
/// Called once, in the transaction that first scores the session: after its
/// XP, its boosts and its Energy are settled, and before its result is
/// written, so that the result counts the bonus and shows the box.
///
/// `date` is the server's clock. `deferEnergyHistoryUntilScoreCommit` is true
/// inside a workout's own commit, which accounts for everything at its end.
func applyWhetstones(sessionID: String, occurredAt: Date, at date: Date,
                     deferEnergyHistoryUntilScoreCommit: Bool = false,
                     in db: Database, for user: UserID) throws {
    try payWhetstones(sessionID: sessionID, at: date,
                      deferEnergyHistoryUntilScoreCommit: deferEnergyHistoryUntilScoreCommit, in: db, for: user)
    try rollForWhetstone(sessionID: sessionID, occurredAt: occurredAt, in: db, for: user)
}

private func payWhetstones(sessionID: String, at date: Date, deferEnergyHistoryUntilScoreCommit: Bool,
                           in db: Database, for user: UserID) throws {
    let working = try stonesAtWork(in: db, for: user)
    guard !working.isEmpty else { return }
    let earned = try Row.fetchAll(db, sql: """
        SELECT event.skill, SUM(event.xp * (\(recoveryEnergyXPProgressionProjectionSQL))) AS xp
        FROM xp_event event LEFT JOIN recovery_energy_xp_outcome outcome ON \(activityAwareEnergyOutcomeJoinSQL())
        WHERE event.user_id = ? AND event.workout_id = ? AND event.kind = 'earned'
        GROUP BY event.skill
        """, arguments: [user.rawValue, sessionID]).reduce(into: [String: Double]()) { $0[$1["skill"] as String] = $1["xp"] as Double }
    let sessionBoost = try readBonusWeekendFactor(workoutID: sessionID, in: db, for: user)
        * (readComeback(sourceID: sessionID, in: db, for: user)?.multiplier ?? 1)
    let drinkBoost = try readDrinkFactors(in: db, for: user)[sessionID] ?? 1

    for (skill, use) in working.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
        let bonus = Whetstone.bonus(earnedXP: earned[skill.rawValue] ?? 0,
                                    boosts: skill.isLifting ? sessionBoost * drinkBoost : sessionBoost,
                                    left: use.stone.left)
        guard bonus > 0 else { continue }
        let left = use.stone.left - bonus
        try db.execute(sql: "UPDATE whetstone_use SET remaining = ?, finished_at = ? WHERE id = ? AND user_id = ? AND finished_at IS NULL",
                       arguments: [left, left > 0 ? nil : date.timeIntervalSince1970, use.id, user.rawValue])
        let awardID = Whetstone.awardID(use: use.id, sessionID: sessionID)
        try claimAward(workoutID: awardID, kind: .granted, occurredAt: date, in: db, for: user)
        try writeAward(xpBySkill: [skill: bonus], workoutID: awardID, kind: .granted, occurredAt: date,
                       muscleMemoryRules: .default,
                       deferEnergyHistoryUntilScoreCommit: deferEnergyHistoryUntilScoreCommit, to: db, for: user)
    }
}

/// One roll for the session, kept with the chance and the base XP it was
/// judged on so that a correction can judge the same roll again.
private func rollForWhetstone(sessionID: String, occurredAt: Date, in db: Database, for user: UserID) throws {
    guard try whetstonesAreOn(in: db) else { return }
    let earned = try Double.fetchOne(db, sql: "SELECT SUM(xp) FROM xp_event WHERE user_id = ? AND workout_id = ? AND kind = 'earned'",
                                     arguments: [user.rawValue, sessionID]) ?? 0
    let chance = Whetstone.chance(earnedXP: earned)
    guard chance > 0, let source = try rollSource(sessionID: sessionID, in: db, for: user), source.baseXP > 0 else { return }
    var stream = SeededStream(seed: FNV1a64.hash(user.rawValue.utf8), name: "whetstone:\(source.key)")
    let roll = stream.nextUnit()
    try db.execute(sql: "INSERT INTO whetstone_roll (user_id, workout_id, roll, chance, base_xp) VALUES (?, ?, ?, ?, ?)",
                   arguments: [user.rawValue, sessionID, roll, chance, source.baseXP])
    guard roll < chance else { return }
    try writeSessionDrops([SessionDropRoll(itemID: Whetstone.itemID, quantity: 1, roll: roll, chance: chance)],
                          workoutID: sessionID, occurredAt: occurredAt, to: db, for: user)
}

/// The base XP a replay will hand `reconcileUnopenedSessionDrops` for this
/// session, and what its roll is seeded from. An activity's is the records it
/// settled on, like the rest of its loot, so the order they arrived in never
/// matters. Nil for a session with no such base, which rolls for nothing.
private func rollSource(sessionID: String, in db: Database, for user: UserID) throws -> (key: String, baseXP: Double)? {
    if ActivityAwards.isActivityAwardID(sessionID) {
        return try Row.fetchOne(db, sql: "SELECT seed_key, loot_base_xp FROM activity_settlement WHERE user_id = ? AND activity_id = ?",
                                arguments: [user.rawValue, sessionID]).map { (key: $0["seed_key"] as String, baseXP: $0["loot_base_xp"] as Double) }
    }
    return try Double.fetchOne(db, sql: "SELECT unmodified_base_xp FROM workout_base_award WHERE user_id = ? AND workout_id = ?",
                               arguments: [user.rawValue, sessionID]).map { (key: sessionID, baseXP: $0) }
}

/// The stone a session found, judged again at its corrected base XP, for
/// `reconcileUnopenedSessionDrops`. Its stored roll is the only one it gets.
func readWhetstoneFind(workoutID: String, correctedBaseXP: Double, in db: Database, for user: UserID) throws -> SessionDropRoll? {
    // Migration suites still replay workouts on schemas older than v110.
    guard try db.tableExists("whetstone_roll"),
          let row = try Row.fetchOne(db, sql: "SELECT roll, chance, base_xp FROM whetstone_roll WHERE user_id = ? AND workout_id = ?",
                                     arguments: [user.rawValue, workoutID]) else { return nil }
    let roll: Double = row["roll"]
    let chance = Whetstone.chance(row["chance"], storedBaseXP: row["base_xp"], correctedBaseXP: correctedBaseXP)
    return roll < chance ? SessionDropRoll(itemID: Whetstone.itemID, quantity: 1, roll: roll, chance: chance) : nil
}

// MARK: - Reading

private struct StoneInUse {
    let id: Int64
    let stone: WhetstoneAtWork
}

private func whetstonesAreOn(in db: Database) throws -> Bool {
    guard try db.tableExists("whetstone_state") else { return false }
    return try Bool.fetchOne(db, sql: "SELECT enabled FROM whetstone_state WHERE id = 1") ?? false
}

private func stonesAtWork(in db: Database, for user: UserID) throws -> [Skill: StoneInUse] {
    guard try db.tableExists("whetstone_use") else { return [:] }
    return try Row.fetchAll(db, sql: "SELECT * FROM whetstone_use WHERE user_id = ? AND finished_at IS NULL", arguments: [user.rawValue])
        .reduce(into: [:]) { result, row in
            let stone = try readStone(row)
            result[stone.skill] = StoneInUse(id: row["id"], stone: stone)
        }
}

/// What each stone at work has still to add, for the XP Forecast.
func readWhetstonesLeft(in db: Database, for user: UserID) throws -> [Skill: Double] {
    try stonesAtWork(in: db, for: user).mapValues(\.stone.left)
}

private func readStone(_ row: Row) throws -> WhetstoneAtWork {
    guard let skill = Skill(rawValue: row["skill"]) else { throw SQLiteWhetstoneError.invalidStoredUse }
    return WhetstoneAtWork(skill: skill, level: row["level"], charge: row["charge"], left: row["remaining"],
                           usedAt: Date(timeIntervalSince1970: row["used_at"]))
}

/// What stones added to each Log entry, newest first. An activity kept inside
/// a gym workout counts towards that workout's line, where the player sees it.
private func readWhetstonePayments(in db: Database, for user: UserID) throws -> [WhetstonePayment] {
    let rows = try Row.fetchAll(db, sql: """
        SELECT workout_id, skill, xp, occurred_at FROM xp_event
        WHERE user_id = ? AND kind = 'granted' AND workout_id GLOB ?
        ORDER BY occurred_at DESC, id DESC LIMIT ?
        """, arguments: [user.rawValue, "\(Whetstone.itemID.rawValue):*", Whetstone.maximumPaymentsListed])
    var payments: [WhetstonePayment] = []
    for row in rows {
        guard let paid = Whetstone.parse(awardID: row["workout_id"]), let skill = Skill(rawValue: row["skill"]) else { continue }
        let entry = ActivityAwards.isActivityAwardID(paid.sessionID)
            ? try logEntryHolding(activityID: paid.sessionID, in: db, for: user) ?? paid.sessionID : paid.sessionID
        let xp: Double = row["xp"], paidAt = Date(timeIntervalSince1970: row["occurred_at"])
        if let index = payments.firstIndex(where: { $0.workoutID == entry && $0.skill == skill }) {
            payments[index] = WhetstonePayment(workoutID: entry, skill: skill, xp: payments[index].xp + xp, paidAt: payments[index].paidAt)
        } else {
            payments.append(WhetstonePayment(workoutID: entry, skill: skill, xp: xp, paidAt: paidAt))
        }
    }
    return payments
}
