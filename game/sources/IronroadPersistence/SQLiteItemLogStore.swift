import IronroadCore
import IronroadServer
import Foundation
import GRDB

/// `GET /item-log`'s read side. A lifetime find-count already exists for
/// every mechanism that can grant a catalogue item — this store sums them,
/// it rolls nothing itself. Where an item can come from more than one
/// mechanism (a monster drop that the workout-side Equipment Pilot can also
/// roll; a fragment a clue scroll can also pay), the counts from every
/// source add into one running total, since `ItemLogBook` tracks one
/// lifetime count per item, not one per source.
public struct SQLiteItemLogStore: ItemLogStore {
    private let database: IronroadDatabase
    /// `IRONROAD_ITEM_MIXING`: whether mixing's places are open to everybody.
    private let mixingEnabled: Bool

    public init(database: IronroadDatabase, mixingEnabled: Bool = false) {
        self.database = database
        self.mixingEnabled = mixingEnabled
    }

    public func itemLog(for user: UserID) async throws -> ItemLogPayload {
        try await database.writer.read { db in
            try readItemLog(from: db, for: user, mixingEnabled: mixingEnabled)
        }
    }
}

/// Shared with the open transaction so first-find evidence and bag credit
/// observe one database state, including concurrent opens from another device.
func readItemLog(from db: Database, for user: UserID, mixingEnabled: Bool = false) throws -> ItemLogPayload {
    var counts: [String: Int] = [:]

    // Fight drops: weapons, armour, food, fight-side potions and the
    // one boss-only cosmetic (`SpeciesRegistry`/`fight_drop`). Coins
    // are excluded at the source (`SQLiteFightStore` never inserts
    // one), so no row for them can ever appear here.
    try addCounts(from: db, sql: """
        SELECT item_id, SUM(quantity) AS total FROM fight_drop
        WHERE user_id = ? GROUP BY item_id
        """, arguments: [user.rawValue], into: &counts)

    // The Ironbound Barbell's own workout roll. Kept even after a
    // copy is later discarded (`equipment_drop`'s own "a dropped
    // copy keeps its find record"), so no `discarded_at` filter;
    // pending-workout rows are excluded exactly as
    // `SQLiteEquipmentStore.readEquipmentState` excludes them
    // elsewhere.
    try addCounts(from: db, sql: """
        SELECT drop_row.item_id, COUNT(*) AS total
        FROM equipment_drop drop_row
        LEFT JOIN recovery_energy_xp_outcome outcome
          ON outcome.workout_id = drop_row.source_workout_id
        WHERE drop_row.user_id = ?
          AND COALESCE(outcome.status, 'terminal') <> 'pending'
        GROUP BY drop_row.item_id
        """, arguments: [user.rawValue], into: &counts)

    // Equipment Pilot wins: `wood_axe`/`leather_hood`/`plate_cuirass`
    // are dual-sourced with the fight table above, so their counts
    // simply add together; `wayfarer_boots`/`wayfarer_shield`/
    // `road_amulet` only ever come from here. A row exists only once
    // finalised (`finalized_at NOT NULL`), so no pending exclusion
    // is needed.
    try addCounts(from: db, sql: """
        SELECT item_id, COUNT(*) AS total FROM equipment_discovery
        WHERE user_id = ? GROUP BY item_id
        """, arguments: [user.rawValue], into: &counts)

    // The session-drop table: lamps, the two ledger-side potions and
    // fragments. A fragment row here may equally have come from a
    // clue scroll — `SQLiteClueScrollStore` inserts into this same
    // table — so this one query already covers both the Workouts
    // and Clues groups' fragment counts. Only opening credits the
    // bag and freezes the bundle against replay; pending/unopened
    // rolls are not obtained items and may still change.
    try addCounts(from: db, sql: """
        SELECT drop_row.item_id, SUM(drop_row.quantity) AS total
        FROM session_drop drop_row
        LEFT JOIN recovery_energy_xp_outcome outcome
          ON outcome.workout_id = drop_row.workout_id
        WHERE drop_row.user_id = ? AND drop_row.opened_at IS NOT NULL
          AND COALESCE(outcome.status, 'terminal') <> 'pending'
        GROUP BY drop_row.item_id
        """, arguments: [user.rawValue], into: &counts)

    // Journey rewards enter the bag immediately. Their immutable
    // arrival ledgers retain the find after the item is consumed.
    try addCounts(from: db, sql: """
        SELECT item_id, SUM(quantity) AS total FROM journey_node_event
        WHERE user_id = ? AND kind IN ('treasure', 'event')
          AND item_id IS NOT NULL AND quantity IS NOT NULL
        GROUP BY item_id
        """, arguments: [user.rawValue], into: &counts)
    for row in try Row.fetchAll(
        db, sql: "SELECT items_json FROM journey_gather WHERE user_id = ?",
        arguments: [user.rawValue]
    ) {
        let json = Data((row["items_json"] as String).utf8)
        let items = try APIJSONCoding.decode([JourneyArrivalItemPayload].self, from: json)
        for item in items { try addCount(item.quantity, itemID: item.itemID, into: &counts) }
    }

    // Visitor cosmetics: `random_event_reward` is a lifetime ledger,
    // one row per completed visit's reward, never deleted — unlike
    // `bag_item.quantity`, it survives the cosmetic later being worn
    // out, discarded or sold.
    try addCounts(from: db, sql: """
        SELECT item_id, SUM(quantity) AS total FROM random_event_reward
        WHERE user_id = ? GROUP BY item_id
        """, arguments: [user.rawValue], into: &counts)

    // Each new cuirass is a find even if it was later staked or lost.
    // An offer against a silver already owned gives no second credit.
    try addCounts(from: db, sql: """
        SELECT item_id, COUNT(*) AS total FROM (
            SELECT silver_granted AS item_id FROM smith_wager WHERE user_id = ?
            UNION ALL SELECT gold_granted FROM smith_wager WHERE user_id = ?
        ) WHERE item_id IS NOT NULL GROUP BY item_id
        """, arguments: [user.rawValue, user.rawValue], into: &counts)

    // Diary rewards, every tier: each claim's own `items_json` is
    // decoded rather than a hand-maintained diary-to-cosmetic table,
    // so this never drifts from `DiaryCatalogue`'s real content —
    // and it is the only ledger a diary's lamp rewards ever reach,
    // since `SQLiteDiaryStore.claimReward` credits the bag directly
    // (`bagAdjust`) rather than writing a `session_drop` row.
    for row in try Row.fetchAll(
        db, sql: "SELECT items_json FROM diary_reward_claim WHERE user_id = ?",
        arguments: [user.rawValue]
    ) {
        let json = Data((row["items_json"] as String).utf8)
        let items = try APIJSONCoding.decode([DiaryRewardItemPayload].self, from: json)
        for item in items { try addCount(item.quantity, itemID: item.itemID, into: &counts) }
    }

    // Mixed shakes: what each mix made is in the receipt its retry is
    // answered from, so a shake stays counted once it is drunk.
    struct Mixed: Decodable { let output: ItemStack? }
    for row in try Row.fetchAll(
        db, sql: "SELECT response_json FROM item_mix_operation WHERE user_id = ?",
        arguments: [user.rawValue]
    ) {
        let json = Data((row["response_json"] as String).utf8)
        guard let made = try APIJSONCoding.decode(Mixed.self, from: json).output else { continue }
        try addCount(made.quantity, itemID: made.itemID.rawValue, into: &counts)
    }

    // The capes given at level 99 are written straight to the bag, as nothing
    // was rolled for them. The bag keeps an item's row at 0 once it has gone,
    // so a cape that a lost fight took is still one that was won.
    for row in try Row.fetchAll(
        db, sql: "SELECT item_id FROM bag_item WHERE user_id = ?", arguments: [user.rawValue]
    ) {
        let itemID = ItemID(rawValue: row["item_id"])
        if SkillCapes.itemIDs.contains(itemID) { counts[itemID.rawValue] = 1 }
    }

    // Pets: bridged from `skill_pet`, ownership only — a pet is
    // never re-rolled once won, and never shown until its source
    // workout's Energy outcome is terminal, matching
    // `readSkillPets`'s own visibility rule.
    for row in try Row.fetchAll(
        db, sql: """
            SELECT pet.skill FROM skill_pet pet
            LEFT JOIN recovery_energy_xp_outcome outcome
              ON outcome.workout_id = pet.source_workout_id
            WHERE pet.user_id = ?
              AND COALESCE(outcome.status, 'terminal') <> 'pending'
            """,
        arguments: [user.rawValue]
    ) {
        counts["pet_\(row["skill"] as String)"] = 1
    }

    return ItemLogBook.payload(counts: counts, mixingAvailable: mixingEnabled)
}

private func addCounts(
    from db: Database, sql: String, arguments: StatementArguments, into counts: inout [String: Int]
) throws {
    for row in try Row.fetchAll(db, sql: sql, arguments: arguments) {
        let itemID: String = row["item_id"]
        let total: Int = row["total"]
        try addCount(total, itemID: itemID, into: &counts)
    }
}

private enum SQLiteItemLogReadError: Error { case invalidCount }

private func addCount(_ quantity: Int, itemID: String, into counts: inout [String: Int]) throws {
    let (total, overflow) = counts[itemID, default: 0].addingReportingOverflow(quantity)
    guard quantity >= 0, !overflow else { throw SQLiteItemLogReadError.invalidCount }
    counts[itemID] = total
}
