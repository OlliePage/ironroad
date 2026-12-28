import Foundation
import GRDB
import IronroadCore

// `fi-worn-gear-record`: what each account wore, and when it changed. The bag
// and the Barbell drops hold only what is worn now, so nothing else can say
// what a former self should wear. World state: no replay of workouts touches it.

/// v83. A row is added for every change and never rewritten.
///
/// The record starts with one row for each account that wears something as this
/// runs. Nothing earlier is made up: an old fight kept its weapon and a sum of
/// armour, not the pieces. The queries and keys here are this migration's own
/// copy, and stay as they are if `equipmentStateJSON` ever changes.
func migrateWornGearRecord(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE worn_gear_record (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            user_id TEXT NOT NULL,
            worn_json TEXT NOT NULL,
            recorded_at DOUBLE NOT NULL
        );
        CREATE INDEX idx_worn_gear_record_user ON worn_gear_record (user_id, id);
        CREATE TRIGGER worn_gear_record_no_update BEFORE UPDATE ON worn_gear_record
            BEGIN SELECT RAISE(ABORT, 'A worn gear record is never rewritten'); END;
        """)

    struct Worn: Encodable {
        struct Generic: Encodable { let slot: String, itemID: String }
        struct Legacy: Encodable { let slot: String, itemID: String, sourceWorkoutID: String }
        var generic: [Generic] = []
        var legacy: [Legacy] = []
    }
    var worn: [String: Worn] = [:]
    for row in try Row.fetchAll(db, sql: """
        SELECT user_id, worn_slot, item_id FROM bag_item
        WHERE quantity > 0 AND worn_slot IS NOT NULL
        ORDER BY user_id, worn_slot, item_id
        """) {
        worn[row["user_id"], default: Worn()].generic.append(.init(slot: row["worn_slot"], itemID: row["item_id"]))
    }
    for row in try Row.fetchAll(db, sql: """
        SELECT user_id, slot, item_id, source_workout_id FROM equipment_drop
        WHERE equipped_at IS NOT NULL AND discarded_at IS NULL
        ORDER BY user_id, slot, item_id, source_workout_id
        """) {
        worn[row["user_id"], default: Worn()].legacy.append(
            .init(slot: row["slot"], itemID: row["item_id"], sourceWorkoutID: row["source_workout_id"]))
    }
    let now = Date().timeIntervalSince1970
    for (user, set) in worn.sorted(by: { $0.key < $1.key }) {
        try db.execute(sql: "INSERT INTO worn_gear_record (user_id, worn_json, recorded_at) VALUES (?, ?, ?)",
                       arguments: [user, String(decoding: try APIJSONCoding.encode(set), as: UTF8.self), now])
    }
}

/// Adds what `user` wears now, unless the last row already says so. Whatever
/// changes what is worn calls this in the same transaction, after its last
/// update. `wornBefore` is the `equipmentStateJSON` from before the change.
///
/// Where there is no row, one is added unless nothing is worn now and nothing
/// was before. An account that has never worn anything needs none, but one
/// whose gear was put on by a server from before v83 does, whether this change
/// leaves it on or takes it all off.
func recordWornGear(changedFrom wornBefore: String, at date: Date, in db: Database, for user: UserID) throws {
    let worn = try equipmentStateJSON(in: db, for: user)
    let last = try String.fetchOne(db, sql: """
        SELECT worn_json FROM worn_gear_record WHERE user_id = ? ORDER BY id DESC LIMIT 1
        """, arguments: [user.rawValue])
    let nothing = String(decoding: try APIJSONCoding.encode(EquipmentStateSnapshot(generic: [], legacy: [])), as: UTF8.self)
    guard worn != last, last != nil || worn != nothing || wornBefore != nothing else { return }
    try db.execute(sql: "INSERT INTO worn_gear_record (user_id, worn_json, recorded_at) VALUES (?, ?, ?)",
                   arguments: [user.rawValue, worn, date.timeIntervalSince1970])
}

/// What `user` wore at `date`: the last set recorded by then, or nil when
/// nothing had been. Before v83 ran, nil says nothing about what was worn;
/// after it, nothing had been worn since. An empty set says it was all taken
/// off.
///
/// A server from before v83 adds no rows. From a spell on one until the next
/// choice of what to wear, or the next thing used from the bag, either answer
/// can be wrong.
///
/// The last row by insertion, not by date. Several changes can share an
/// instant, and a clock that went back must not bring back an older set.
func readWornGear(at date: Date, in db: Database, for user: UserID) throws -> EquipmentStateSnapshot? {
    try String.fetchOne(db, sql: """
        SELECT worn_json FROM worn_gear_record
        WHERE user_id = ? AND recorded_at <= ? ORDER BY id DESC LIMIT 1
        """, arguments: [user.rawValue, date.timeIntervalSince1970])
        .map { try APIJSONCoding.decode(EquipmentStateSnapshot.self, from: Data($0.utf8)) }
}

/// What `user` had on at any moment, read once for a whole replay. It answers
/// as `readWornGear` does, for the bag's gear alone, and is empty for a
/// migration that replays before v83.
struct WornGearHistory {
    /// The last first.
    private var rows: [(recordedAt: Double, wornJSON: String)]
    private var read: [Int: [WornSlot: ItemID]] = [:]

    init(in db: Database, for user: UserID) throws {
        guard try db.tableExists("worn_gear_record") else {
            rows = []
            return
        }
        rows = try Row.fetchAll(db, sql: """
            SELECT worn_json, recorded_at FROM worn_gear_record WHERE user_id = ? ORDER BY id DESC
            """, arguments: [user.rawValue]).map { ($0["recorded_at"], $0["worn_json"]) }
    }

    mutating func worn(at date: Date) throws -> [WornSlot: ItemID] {
        guard let index = rows.firstIndex(where: { $0.recordedAt <= date.timeIntervalSince1970 }) else { return [:] }
        if let known = read[index] { return known }
        let snapshot = try APIJSONCoding.decode(EquipmentStateSnapshot.self, from: Data(rows[index].wornJSON.utf8))
        var worn: [WornSlot: ItemID] = [:]
        for piece in snapshot.generic {
            if let slot = WornSlot(rawValue: piece.slot) { worn[slot] = ItemID(rawValue: piece.itemID) }
        }
        read[index] = worn
        return worn
    }
}
