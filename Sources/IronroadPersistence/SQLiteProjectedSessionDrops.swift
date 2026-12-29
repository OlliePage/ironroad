import Foundation
import GRDB
import IronroadCore
import IronroadServer

enum SQLiteProjectedSessionDropError: Error, Equatable {
    case sourceNotOwned
    case invalidBaseXP
    case invalidDate
    case invalidStoredRolls
    case invalidClueReward
    case invalidBundle
}

/// Reconciles only ordinary session-table, gear and Whetstone rewards, using the caller's writer
/// transaction and unmodified pre-P/pre-Energy base. Missing base is unknown
/// legacy input, not zero. Opened bundles and completed clue rewards are world
/// state; a clue contribution can share a physical row with an ordinary win.
/// `outfitFind` is the piece this replay says the workout found, if any: its
/// roll is saved with the scoring input and already judged. A deleted workout
/// loses what it still holds and is given no rolls.
func reconcileUnopenedSessionDrops(workoutID: String, baseWorkoutXP: Double?, isDeleted: Bool = false, outfitFind: SessionDropRoll? = nil,
                                   occurredAt: Date, in db: Database, for user: UserID) throws {
    guard try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM workout_log WHERE user_id = ? AND workout_id = ?)",
                            arguments: [user.rawValue, workoutID]) == true else {
        throw SQLiteProjectedSessionDropError.sourceNotOwned
    }
    guard let baseWorkoutXP else { return }
    let rows = try Row.fetchAll(db, sql: """
        SELECT id, item_id, quantity, roll, chance, occurred_at, opened_at FROM session_drop
        WHERE user_id = ? AND workout_id = ? ORDER BY item_id
        """, arguments: [user.rawValue, workoutID])
    // One opened item freezes the entire bundle, including malformed legacy
    // luck that is no longer needed. Never manufacture a second reward draw.
    guard rows.allSatisfy({ ($0["opened_at"] as Double?) == nil }) else { return }
    guard baseWorkoutXP.isFinite, baseWorkoutXP >= 0 else { throw SQLiteProjectedSessionDropError.invalidBaseXP }
    guard occurredAt.timeIntervalSince1970.isFinite else { throw SQLiteProjectedSessionDropError.invalidDate }

    let storedRolls = try Row.fetchAll(db, sql: """
        SELECT entry_index, roll, table_version FROM session_drop_roll
        WHERE user_id = ? AND workout_id = ? ORDER BY entry_index
        """, arguments: [user.rawValue, workoutID])
    // The odds a workout was rolled at decide it for good, never today's: a
    // row that has since stopped dropping stays won, and none is added.
    let unitRolls: [Double]
    let table: SessionDropTable
    if storedRolls.isEmpty {
        // From before rolls were saved, so from before the table ever changed.
        var stream = SeededStream(seed: FNV1a64.hash(user.rawValue.utf8), name: "drops:\(workoutID)")
        unitRolls = (0..<9).map { _ in stream.nextUnit() }
        table = .original
    } else {
        guard storedRolls.count == 9, let version: Int = storedRolls[0]["table_version"],
              storedRolls.allSatisfy({ ($0["table_version"] as Int?) == version }),
              let rolledOn = SessionDropTable.supported(version: version) else {
            throw SQLiteProjectedSessionDropError.invalidStoredRolls
        }
        table = rolledOn
        unitRolls = try storedRolls.enumerated().map { index, row in
            guard let storedIndex: Int = row["entry_index"], storedIndex == index,
                  let roll: Double = row["roll"], roll.isFinite, (0..<1).contains(roll) else {
                throw SQLiteProjectedSessionDropError.invalidStoredRolls
            }
            return roll
        }
    }
    // Only a stored gear roll can win a weapon, re-judged against the odds it
    // was drawn at, never today's `gear_drop` table. A workout from before
    // gear rolls were saved has none and so gains none.
    let gearWins = try Row.fetchAll(db, sql: """
        SELECT item_id, roll, one_in FROM gear_drop_roll
        WHERE user_id = ? AND workout_id = ? ORDER BY item_id
        """, arguments: [user.rawValue, workoutID]).compactMap { row -> SessionDropRoll? in
        guard let item: String = row["item_id"], !item.isEmpty,
              let roll: Double = row["roll"], roll.isFinite, (0..<1).contains(roll),
              let oneIn: Double = row["one_in"], oneIn.isFinite, oneIn >= 1 else {
            throw SQLiteProjectedSessionDropError.invalidStoredRolls
        }
        let chance = GearDropTable.chance(oneIn: oneIn, baseWorkoutXP: baseWorkoutXP)
        guard roll < chance else { return nil }
        return SessionDropRoll(itemID: ItemID(rawValue: item), quantity: 1, roll: roll, chance: chance)
    }

    let whetstone = try readWhetstoneFind(workoutID: workoutID, correctedBaseXP: baseWorkoutXP, in: db, for: user)

    var existing: [String: Row] = [:]
    for row in rows {
        guard let item: String = row["item_id"], !item.isEmpty,
              let quantity: Int = row["quantity"], quantity > 0,
              let roll: Double = row["roll"], roll.isFinite, (0..<1).contains(roll),
              let chance: Double = row["chance"], chance.isFinite, chance > roll, chance <= 1,
              let date: Double = row["occurred_at"], date.isFinite else {
            throw SQLiteProjectedSessionDropError.invalidBundle
        }
        existing[item] = row
    }

    // Issuance encodes one reward. The actual judge reads reward.first and
    // deposits exactly that quantity, even if old JSON contains extra entries.
    // Reconstruct that immutable component; never re-judge a completed quest.
    let clueRows = try Row.fetchAll(db, sql: """
        SELECT reward_json FROM clue_scroll
        WHERE user_id = ? AND completed_workout_id = ? AND completed_at IS NOT NULL ORDER BY id
        """, arguments: [user.rawValue, workoutID])
    var clueQuantities: [String: Int] = [:]
    for row in clueRows {
        guard let json: String = row["reward_json"],
              let rewards = try? APIJSONCoding.decode([SessionDropItemPayload].self, from: Data(json.utf8)),
              let reward = rewards.first, !reward.itemID.isEmpty, reward.quantity > 0 else {
            throw SQLiteProjectedSessionDropError.invalidClueReward
        }
        let (quantity, overflow) = clueQuantities[reward.itemID, default: 0].addingReportingOverflow(reward.quantity)
        guard !overflow else { throw SQLiteProjectedSessionDropError.invalidClueReward }
        clueQuantities[reward.itemID] = quantity
    }

    var desired = Dictionary(uniqueKeysWithValues: table
        .roll(baseWorkoutXP: baseWorkoutXP, unitRolls: Array(unitRolls.prefix(8)))
        .map { ($0.itemID.rawValue, $0) })
    // Gear wins belong in `desired`, or the removal pass below would delete an
    // unopened weapon. Content keeps gear to weapons, armour and mixing
    // ingredients, which the session table never drops; a shared item would
    // still keep both wins.
    for gear in gearWins + [outfitFind, whetstone].compactMap({ $0 }) {
        let ordinary = desired[gear.itemID.rawValue]
        desired[gear.itemID.rawValue] = ordinary.map {
            .init(itemID: $0.itemID, quantity: $0.quantity + 1, roll: $0.roll, chance: $0.chance)
        } ?? gear
    }
    var clueOnly: Set<String> = []
    for (item, clueQuantity) in clueQuantities {
        guard let row = existing[item], (row["quantity"] as Int) >= clueQuantity else {
            // Missing/consumed quantities cannot be recreated as unopened
            // rewards merely because a completed quest still exists.
            throw SQLiteProjectedSessionDropError.invalidClueReward
        }
        if let ordinary = desired[item] {
            let (quantity, overflow) = ordinary.quantity.addingReportingOverflow(clueQuantity)
            guard !overflow else { throw SQLiteProjectedSessionDropError.invalidClueReward }
            desired[item] = .init(itemID: ordinary.itemID, quantity: quantity,
                                  roll: ordinary.roll, chance: ordinary.chance)
        } else {
            desired[item] = .init(itemID: ItemID(rawValue: item), quantity: clueQuantity, roll: 0, chance: 1)
            clueOnly.insert(item)
        }
    }

    // Every recoverable-data check precedes every mutation. The caller owns
    // rollback of these rows together with its XP, replay audit and source edit.
    try Task.checkCancellation()
    if storedRolls.isEmpty, !isDeleted {
        try writeSessionDropRolls(unitRolls, tableVersion: table.version, workoutID: workoutID, to: db, for: user)
    }
    for row in rows {
        let item: String = row["item_id"]
        let id: Int64 = row["id"]
        guard let drop = desired.removeValue(forKey: item) else {
            try db.execute(sql: "DELETE FROM session_drop WHERE user_id = ? AND workout_id = ? AND id = ? AND opened_at IS NULL",
                           arguments: [user.rawValue, workoutID, id])
            continue
        }
        // Mixed rows follow the revised ordinary source date. A clue-only
        // row retains its existing timestamp: no separate old clue timestamp
        // was recorded in this shared bundle row.
        let seconds: Double = clueOnly.contains(item) ? row["occurred_at"] : occurredAt.timeIntervalSince1970
        if (row["quantity"] as Int) != drop.quantity || (row["roll"] as Double) != drop.roll
            || (row["chance"] as Double) != drop.chance || (row["occurred_at"] as Double) != seconds {
            try db.execute(sql: """
                UPDATE session_drop SET quantity = ?, roll = ?, chance = ?, occurred_at = ?
                WHERE user_id = ? AND workout_id = ? AND id = ? AND opened_at IS NULL
                """, arguments: [drop.quantity, drop.roll, drop.chance, seconds, user.rawValue, workoutID, id])
        }
    }
    try writeSessionDrops(desired.values.sorted { $0.itemID.rawValue < $1.itemID.rawValue },
                          workoutID: workoutID, occurredAt: occurredAt, to: db, for: user)
    try Task.checkCancellation()
}
