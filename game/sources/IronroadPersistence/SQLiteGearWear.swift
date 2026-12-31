import Foundation
import GRDB
import IronroadCore
import IronroadServer

// What wears gear out, when it breaks, and its repair (`GearWear`). World
// state: no replay of workouts touches it, and none of it moves XP already
// earned.

/// v116. One row for each piece each session wore, and one for each repair. A
/// piece's number is a count of its rows since its last repair, so everything
/// owned as this runs reads 100, and nothing before it counts.
func migrateGearWear(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE gear_wear (
            id          INTEGER PRIMARY KEY AUTOINCREMENT,
            user_id     TEXT NOT NULL,
            item_id     TEXT NOT NULL,
            source_kind TEXT NOT NULL CHECK (source_kind IN ('workout', 'fight', 'repair')),
            source_id   TEXT NOT NULL,
            worn_at     DOUBLE NOT NULL,
            broke       INTEGER NOT NULL DEFAULT 0 CHECK (broke IN (0, 1)),
            UNIQUE (user_id, source_id, item_id)
        );
        CREATE INDEX idx_gear_wear_item ON gear_wear (user_id, item_id, id);
        """)
}

/// `IRONROAD_GEAR_WEAR`, as this server's connections answer it. Nothing in the
/// file asks: it is no part of any table, view or trigger.
func gearWearsFunction(_ isOn: Bool) -> DatabaseFunction {
    DatabaseFunction("gear_wears", argumentCount: 0) { _ in isOn }
}

/// Whether sessions wear gear out and repairs can be paid for. Off, what is
/// worn or broken stays as it is. What arrives then is not charged for once it
/// is on again, because a session is counted once, as it settles. That is as
/// it arrives, but for one that waits for the player to call it separate.
func gearWears(in db: Database) throws -> Bool {
    try Bool.fetchOne(db, sql: "SELECT gear_wears()") ?? false
}

/// How many uses each piece has behind it since it was new or last repaired.
/// Deleting a workout takes its XP back, and its wear with it.
func readGearUses(in db: Database, for user: UserID) throws -> [ItemID: Int] {
    let rows = try Row.fetchAll(db, sql: """
        SELECT wear.item_id, COUNT(*) AS uses FROM gear_wear wear
        WHERE wear.user_id = ? AND wear.source_kind <> 'repair'
          AND wear.id > COALESCE((SELECT MAX(repair.id) FROM gear_wear repair
                                  WHERE repair.user_id = wear.user_id AND repair.item_id = wear.item_id
                                    AND repair.source_kind = 'repair'), 0)
          AND NOT EXISTS (SELECT 1 FROM workout_log log
                          WHERE log.user_id = wear.user_id AND log.workout_id = wear.source_id
                            AND log.deleted_at IS NOT NULL)
        GROUP BY wear.item_id
        """, arguments: [user.rawValue])
    return Dictionary(uniqueKeysWithValues: rows.map { (ItemID(rawValue: $0["item_id"]), $0["uses"]) })
}

/// Wears each piece by one, once for each session. A piece this takes to 0
/// breaks and is off the body there and then.
///
/// The session keeps all that its gear gave it, the last one too. A replay
/// asks what was worn as the session arrived, so the change is recorded a
/// moment later.
@discardableResult
func wearGear(_ pieces: some Sequence<ItemID>, by use: GearWear.Use, id: String, at date: Date,
              in db: Database, for user: UserID) throws -> [ItemID] {
    guard try gearWears(in: db) else { return [] }
    var worn: [ItemID] = []
    for piece in Set(pieces) where GearWear.use(of: piece) == use {
        try db.execute(sql: """
            INSERT OR IGNORE INTO gear_wear (user_id, item_id, source_kind, source_id, worn_at) VALUES (?, ?, ?, ?, ?)
            """, arguments: [user.rawValue, piece.rawValue, use.rawValue, id, date.timeIntervalSince1970])
        if db.changesCount > 0 { worn.append(piece) }
    }
    guard !worn.isEmpty else { return [] }
    let uses = try readGearUses(in: db, for: user)
    let broken = try worn.filter { id in
        try GearWear.left(after: uses[id] ?? 0, of: use, smithGear: smithPiece(id, in: db, for: user)) == 0
    }
    guard !broken.isEmpty else { return [] }
    let wornBefore = try equipmentStateJSON(in: db, for: user)
    for piece in broken {
        try db.execute(sql: "UPDATE gear_wear SET broke = 1 WHERE user_id = ? AND source_id = ? AND item_id = ?",
                       arguments: [user.rawValue, id, piece.rawValue])
        try db.execute(sql: "UPDATE bag_item SET worn_slot = NULL WHERE user_id = ? AND item_id = ?",
                       arguments: [user.rawValue, piece.rawValue])
        try db.execute(sql: "UPDATE equipment_drop SET equipped_at = NULL WHERE user_id = ? AND item_id = ?",
                       arguments: [user.rawValue, piece.rawValue])
    }
    try recordWornGear(changedFrom: wornBefore, at: date.addingTimeInterval(0.001), in: db, for: user)
    return broken
}

/// The best level each skill ever reached, which is what gear asks for (EP13).
func peakLevels(_ totals: [SkillTotals]) -> [Skill: Int] {
    Dictionary(totals.map { ($0.skill, $0.peakLevel) }, uniquingKeysWith: max)
}

/// Whether a piece has to be repaired before it can be worn.
func isGearBroken(_ itemID: ItemID, in db: Database, for user: UserID) throws -> Bool {
    guard let use = GearWear.use(of: itemID) else { return false }
    return try GearWear.left(after: readGearUses(in: db, for: user)[itemID] ?? 0, of: use,
                             smithGear: smithPiece(itemID, in: db, for: user)) == 0
}

/// Every held piece below 100, plus the terms of any held smith's piece.
func readGear(in db: Database, for user: UserID) throws -> GearPayload? {
    let uses = try readGearUses(in: db, for: user)
    let held = try heldGear(in: db, for: user)
    let smith = try SmithArmour.products.compactMap { product -> SmithGear? in
        guard held.contains(ItemID(rawValue: product.productID)) else { return nil }
        return try smithGear(productID: product.productID, in: db, for: user)
    }
    guard !uses.isEmpty || !smith.isEmpty else { return nil }
    let pieces = ItemCatalog.all.compactMap { item -> GearConditionPayload? in
        guard held.contains(item.id), let count = uses[item.id] else { return nil }
        return GearConditionPayload(item.id, after: count, smithGear: smith.first { $0.productID == item.id.rawValue })
    }
    guard !pieces.isEmpty || !smith.isEmpty else { return nil }
    return GearPayload(kineticsThousandths: try kineticsWallet(in: db, for: user).balanceThousandths, pieces: pieces,
                       repairsStopped: try gearWears(in: db) ? nil : true, smithGear: smith.isEmpty ? nil : smith)
}

/// The bag's pieces, and the Barbells, which are kept apart from it.
private func heldGear(in db: Database, for user: UserID) throws -> Set<ItemID> {
    Set(try String.fetchAll(db, sql: """
        SELECT item_id FROM bag_item WHERE user_id = ? AND quantity > 0
        UNION SELECT item_id FROM equipment_drop WHERE user_id = ? AND discarded_at IS NULL
        """, arguments: [user.rawValue, user.rawValue]).map(ItemID.init(rawValue:)))
}

/// Takes the Kinetics and makes the piece read 100 again, in one transaction.
/// It stays off until the player puts it on. The id is looked up before
/// anything can refuse, so a request sent again gets its first answer.
func repairGear(_ request: GearRepairRequest, at date: Date, in db: Database, for user: UserID) throws -> GearRepairResult {
    if let first = try readKinetics(transactionID: request.transactionID, in: db, for: user) {
        guard first.kind == .repair, first.itemID == request.itemID, first.thousandths == -request.thousandths else { return .conflict }
        return .repaired(try bagReadBag(db, for: user))
    }
    guard try gearWears(in: db) else { return .refused(.repairsStopped) }
    let piece = ItemID(rawValue: request.itemID)
    guard try heldGear(in: db, for: user).contains(piece) else { return .refused(.notHeld) }
    guard let price = try GearWear.repairThousandths(piece, after: readGearUses(in: db, for: user)[piece] ?? 0,
                                                    smithGear: smithPiece(piece, in: db, for: user)) else {
        return .refused(.nothingToRepair)
    }
    guard price == request.thousandths else { return .refused(.priceChanged) }
    guard try spendableKinetics(at: date, in: db, for: user) >= price else { return .refused(.notEnoughKinetics) }
    try recordKinetics(KineticsLedgerEntry(kind: .repair, itemID: request.itemID, quantity: 1, thousandths: -price),
                       transactionID: request.transactionID, at: date, in: db, for: user)
    try startGearWearAgain(piece, transactionID: request.transactionID, at: date, in: db, for: user)
    return .repaired(try bagReadBag(db, for: user))
}

/// From here the piece reads 100, whether the campfire repaired it or the shop
/// sold the player a new one. The shop's trade is kept as a repair too, because
/// v116 has no other word for it; `kinetics_ledger` says which it was.
func startGearWearAgain(_ piece: ItemID, transactionID: String, at date: Date, in db: Database, for user: UserID) throws {
    try db.execute(sql: "INSERT INTO gear_wear (user_id, item_id, source_kind, source_id, worn_at) VALUES (?, ?, 'repair', ?, ?)",
                   arguments: [user.rawValue, piece.rawValue, transactionID, date.timeIntervalSince1970])
}

/// What a workout's result says broke in it, the activities it holds included,
/// in the catalogue's order.
func readBrokenGear(workoutID: String, in db: Database, for user: UserID) throws -> [ItemID] {
    let broken = Set(try String.fetchAll(db, sql: """
        SELECT wear.item_id FROM gear_wear wear
        WHERE wear.user_id = :user AND wear.broke = 1
          AND (wear.source_id = :workout OR wear.source_id IN (
              SELECT record.activity_id FROM activity_record record
              WHERE record.user_id = :user AND record.source = 'hevy' AND record.source_workout_id = :workout))
        """, arguments: ["user": user.rawValue, "workout": workoutID]).map(ItemID.init(rawValue:)))
    return ItemCatalog.all.map(\.id).filter(broken.contains)
}
