import Foundation
import GRDB
import IronroadCore
import IronroadServer

public enum SQLiteEquipmentDiscoveryError: Error, Equatable {
    case invalidLimit
    case invalidDate
    case invalidOperationID
    case invalidRoll
    case corruptStoredDiscovery
}

/// Everything the traveller wears: bag items with a worn slot, and an equipped
/// Barbell drop. `worn_gear_record` keeps it for good, so the keys never change.
struct EquipmentStateSnapshot: Codable {
    struct Generic: Codable {
        let slot: String
        let itemID: String
    }
    struct Legacy: Codable {
        let slot: String
        let itemID: String
        let sourceWorkoutID: String
    }
    let generic: [Generic]
    let legacy: [Legacy]

    /// The bag's gear alone.
    var wornBySlot: [WornSlot: ItemID] {
        generic.reduce(into: [:]) { worn, piece in
            if let slot = WornSlot(rawValue: piece.slot) { worn[slot] = ItemID(rawValue: piece.itemID) }
        }
    }
}

/// The complete worn state as canonical JSON: what the token below carries and
/// `worn_gear_record` keeps.
func equipmentStateJSON(in db: Database, for user: UserID) throws -> String {
    let generic = try Row.fetchAll(db, sql: """
        SELECT worn_slot, item_id FROM bag_item
        WHERE user_id = ? AND quantity > 0 AND worn_slot IS NOT NULL
        ORDER BY worn_slot, item_id
        """, arguments: [user.rawValue]).map { row in
        EquipmentStateSnapshot.Generic(slot: row["worn_slot"], itemID: row["item_id"])
    }
    let legacy = try Row.fetchAll(db, sql: """
        SELECT slot, item_id, source_workout_id FROM equipment_drop
        WHERE user_id = ? AND equipped_at IS NOT NULL AND discarded_at IS NULL
        ORDER BY slot, item_id, source_workout_id
        """, arguments: [user.rawValue]).map { row in
        EquipmentStateSnapshot.Legacy(slot: row["slot"], itemID: row["item_id"],
                                      sourceWorkoutID: row["source_workout_id"])
    }
    return String(decoding: try APIJSONCoding.encode(
        EquipmentStateSnapshot(generic: generic, legacy: legacy)), as: UTF8.self)
}

/// Canonical, versioned JSON makes the complete worn state an opaque compare
/// token without a process-local hash or a second equipment authority.
private func equipmentStateToken(in db: Database, for user: UserID) throws -> String {
    "v1:" + (try equipmentStateJSON(in: db, for: user))
}

/// The immutable draw is written once beside the award marker, before any
/// replay or terminalization can observe the workout.
func writeEquipmentPilotRolls(
    workoutID: String, baseWorkoutXP: Double, acquiredAt: Date,
    pilotDropRoll: @Sendable () -> Double, in db: Database, for user: UserID
) throws {
    let units = (0..<EquipmentPilotCatalog.all.count).map { _ in pilotDropRoll() }
    guard let rolls = EquipmentPilotDropTable.roll(baseWorkoutXP: baseWorkoutXP, unitRolls: units),
          acquiredAt.timeIntervalSince1970.isFinite else {
        throw SQLiteEquipmentDiscoveryError.invalidRoll
    }
    for roll in rolls {
        try db.execute(sql: """
            INSERT INTO equipment_pilot_roll
                (user_id, workout_id, item_id, rules_version, base_workout_xp,
                 roll, chance, won, acquired_at, finalized_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, NULL)
            """, arguments: [user.rawValue, workoutID, roll.itemID.rawValue,
                EquipmentPilotDropTable.rulesVersion, baseWorkoutXP,
                roll.roll, roll.chance, roll.won ? 1 : 0,
                acquiredAt.timeIntervalSince1970])
    }
}

/// Called only while a pending result becomes terminal. The returned values
/// identify fresh wins for the push outbox; retries return an empty array.
func finalizeEquipmentDiscoveries(
    workoutID: String, finalizedAt: Date, in db: Database, for user: UserID
) throws -> [EquipmentDiscoveryPayload] {
    guard finalizedAt.timeIntervalSince1970.isFinite else { throw SQLiteEquipmentDiscoveryError.invalidDate }
    let rows = try Row.fetchAll(db, sql: """
        SELECT item_id, acquired_at FROM equipment_pilot_roll
        WHERE user_id = ? AND workout_id = ? AND won = 1 AND finalized_at IS NULL
        ORDER BY rowid
        """, arguments: [user.rawValue, workoutID])
    var fresh: [EquipmentDiscoveryPayload] = []
    for row in rows {
        let itemID = ItemID(rawValue: row["item_id"] as String)
        guard let catalogueItem = EquipmentPilotCatalog.item(itemID) else {
            throw SQLiteEquipmentDiscoveryError.corruptStoredDiscovery
        }
        let acquiredTimestamp: Double = row["acquired_at"]
        guard acquiredTimestamp.isFinite else { throw SQLiteEquipmentDiscoveryError.corruptStoredDiscovery }
        let id = "evt_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let json = String(decoding: try APIJSONCoding.encode(catalogueItem.definition), as: UTF8.self)
        try bagAdjust(db, item: itemID, by: 1, at: finalizedAt, for: user)
        try db.execute(sql: """
            INSERT INTO equipment_discovery
                (id, user_id, workout_id, item_id, slot, item_json, rarity,
                 acquired_at, finalized_at, seen_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, NULL)
            """, arguments: [id, user.rawValue, workoutID, itemID.rawValue,
                catalogueItem.definition.slot?.rawValue, json,
                catalogueItem.rarity.rawValue, acquiredTimestamp, finalizedAt.timeIntervalSince1970])
        guard let payload = try readEquipmentDiscovery(id: id, in: db, for: user) else {
            throw SQLiteEquipmentDiscoveryError.corruptStoredDiscovery
        }
        fresh.append(payload)
    }
    try db.execute(sql: """
        UPDATE equipment_pilot_roll SET finalized_at = ?
        WHERE user_id = ? AND workout_id = ? AND finalized_at IS NULL
        """, arguments: [finalizedAt.timeIntervalSince1970, user.rawValue, workoutID])
    return fresh
}

public struct SQLiteEquipmentDiscoveryStore: EquipmentDiscoveryStore {
    private let database: IronroadDatabase

    public init(database: IronroadDatabase) { self.database = database }

    public func list(workoutID: String?, unseenOnly: Bool, limit: Int, for user: UserID) async throws -> EquipmentDiscoveryPage {
        guard (1...100).contains(limit) else { throw SQLiteEquipmentDiscoveryError.invalidLimit }
        // Every find of a workout is finished at one moment, so the rarest comes
        // first. The id is random and says nothing to a player.
        let rank = EquipmentPilotCatalog.rarestFirst.enumerated()
            .map { "WHEN '\($0.element.itemID.rawValue)' THEN \($0.offset)" }.joined(separator: " ")
        return try await database.writer.read { db in
            // Review finding 5 (PR #187, 28 Sep 2026): the same relaxation
            // as `readEquipmentDiscovery` — a Hevy-held activity's own id
            // never gets a `game_event` row, so it must not wait for one.
            let ids = try String.fetchAll(db, sql: """
                SELECT discovery.id FROM equipment_discovery discovery
                LEFT JOIN game_event event ON event.user_id = discovery.user_id
                    AND event.source_workout_id = discovery.workout_id
                    AND event.state = 'terminal'
                WHERE discovery.user_id = ? AND (? IS NULL OR discovery.workout_id = ?)
                    AND (? = 0 OR discovery.seen_at IS NULL)
                    AND (event.user_id IS NOT NULL OR substr(discovery.workout_id, 1, 9) = 'activity-')
                ORDER BY discovery.finalized_at DESC, discovery.acquired_at DESC,
                    CASE discovery.item_id \(rank) ELSE \(EquipmentPilotCatalog.all.count) END, discovery.id LIMIT ?
                """, arguments: [user.rawValue, workoutID, workoutID, unseenOnly ? 1 : 0, limit])
            return EquipmentDiscoveryPage(items: try ids.compactMap { try readEquipmentDiscovery(id: $0, in: db, for: user) })
        }
    }

    public func discovery(id: String, for user: UserID) async throws -> EquipmentDiscoveryPayload? {
        try await database.writer.read { db in try readEquipmentDiscovery(id: id, in: db, for: user) }
    }

    public func act(
        id: String, request: EquipmentDiscoveryActionRequest,
        levelsBySkill: [Skill: Int], at date: Date, for user: UserID
    ) async throws -> EquipmentDiscoveryActionResult {
        guard date.timeIntervalSince1970.isFinite else { throw SQLiteEquipmentDiscoveryError.invalidDate }
        guard let operationUUID = UUID(uuidString: request.operationID) else {
            throw SQLiteEquipmentDiscoveryError.invalidOperationID
        }
        let operationID = operationUUID.uuidString.lowercased()
        return try await database.writer.write { db in
            if let prior = try Row.fetchOne(db, sql: """
                SELECT discovery_id, choice, expected_slot_item_id, expected_equipment_state_token
                FROM equipment_discovery_action WHERE user_id = ? AND operation_id = ?
                """, arguments: [user.rawValue, operationID]) {
                let expected: String? = prior["expected_slot_item_id"]
                guard prior["discovery_id"] as String == id,
                      prior["choice"] as String == request.choice.rawValue,
                      expected == request.expectedSlotItemID?.rawValue,
                      prior["expected_equipment_state_token"] as String == request.expectedEquipmentStateToken
                else { return .operationConflict }
                guard let current = try readEquipmentDiscovery(id: id, in: db, for: user) else { return .notFound }
                return .applied(current)
            }
            guard let current = try readEquipmentDiscovery(id: id, in: db, for: user) else { return .notFound }
            if request.choice == .equip {
                guard current.equipmentStateToken == request.expectedEquipmentStateToken else {
                    return .staleSlot(current)
                }
                guard let slot = current.item.slot else { return .notOwned }
                guard current.quantityOwned > 0 else { return .notOwned }
                if let requirement = current.item.requirement,
                   !ItemCatalog.canEquip(current.item, levelsBySkill: levelsBySkill) {
                    return .requirementNotMet(requirement)
                }
                guard current.currentSlotItemID == request.expectedSlotItemID else { return .staleSlot(current) }
                let result = try bagWear(itemID: current.item.id, slot: slot,
                    levelsBySkill: levelsBySkill, at: date, in: db, for: user)
                if case .broken = result { return .broken }
                guard case .updated = result else { return .notOwned }
            }
            try db.execute(sql: "UPDATE equipment_discovery SET seen_at = COALESCE(seen_at, ?) WHERE id = ? AND user_id = ?",
                           arguments: [date.timeIntervalSince1970, id, user.rawValue])
            try db.execute(sql: """
                INSERT INTO equipment_discovery_action
                    (user_id, operation_id, discovery_id, choice, expected_slot_item_id,
                     expected_equipment_state_token, applied_at)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """, arguments: [user.rawValue, operationID, id, request.choice.rawValue,
                    request.expectedSlotItemID?.rawValue, request.expectedEquipmentStateToken,
                    date.timeIntervalSince1970])
            guard let updated = try readEquipmentDiscovery(id: id, in: db, for: user) else {
                throw SQLiteEquipmentDiscoveryError.corruptStoredDiscovery
            }
            return .applied(updated)
        }
    }
}

private func readEquipmentDiscovery(id: String, in db: Database, for user: UserID) throws -> EquipmentDiscoveryPayload? {
    // Review finding 5 (PR #187, 28 Sep 2026), a defect this fix's own test
    // surfaced: a Hevy-held activity opens no outcome of its own (owner
    // decision 6), so no `game_event` row is ever written under the
    // activity's id, and the old required `JOIN` made
    // `finalizeEquipmentDiscoveries` throw `corruptStoredDiscovery` on every
    // real win for one — rolling back the whole settlement transaction, not
    // only the push. A discovery whose id is an activity's own
    // (`ActivityAwards.idPrefix`) is visible once finalised, with no
    // outcome event to wait for; every other id keeps waiting for its
    // outcome to go `terminal`, exactly as before.
    guard let row = try Row.fetchOne(db, sql: """
        SELECT discovery.id, discovery.workout_id, discovery.item_id,
               discovery.item_json, discovery.rarity, discovery.acquired_at,
               discovery.finalized_at, discovery.seen_at,
               COALESCE(bag.quantity, 0) AS quantity_owned,
               worn.item_id AS current_slot_item_id
        FROM equipment_discovery discovery
        LEFT JOIN game_event event ON event.user_id = discovery.user_id
            AND event.source_workout_id = discovery.workout_id AND event.state = 'terminal'
        LEFT JOIN bag_item bag ON bag.user_id = discovery.user_id AND bag.item_id = discovery.item_id
        LEFT JOIN bag_item worn ON worn.user_id = discovery.user_id
            AND worn.worn_slot = discovery.slot AND worn.quantity > 0
        WHERE discovery.id = ? AND discovery.user_id = ?
          AND (event.user_id IS NOT NULL OR substr(discovery.workout_id, 1, 9) = 'activity-')
        """, arguments: [id, user.rawValue]) else { return nil }
    guard let saved = try? APIJSONCoding.decode(ItemDefinition.self, from: Data((row["item_json"] as String).utf8)),
          let rarity = EquipmentPilotRarity(rawValue: row["rarity"] as String),
          saved.id.rawValue == (row["item_id"] as String) else {
        throw SQLiteEquipmentDiscoveryError.corruptStoredDiscovery
    }
    let acquired: Double = row["acquired_at"]
    let finalized: Double = row["finalized_at"]
    let seen: Double? = row["seen_at"]
    guard acquired.isFinite, finalized.isFinite, seen?.isFinite != false else {
        throw SQLiteEquipmentDiscoveryError.corruptStoredDiscovery
    }
    let current: String? = row["current_slot_item_id"]
    // Today's definition, which the bag uses too, so an older find never asks
    // for a level the bag no longer does. The saved copy is for retired items.
    return EquipmentDiscoveryPayload(id: row["id"], workoutID: row["workout_id"],
        item: ItemCatalog.item(saved.id) ?? saved, rarity: rarity, acquiredAt: Date(timeIntervalSince1970: acquired),
        finalizedAt: Date(timeIntervalSince1970: finalized), seenAt: seen.map(Date.init(timeIntervalSince1970:)),
        quantityOwned: row["quantity_owned"], currentSlotItemID: current.map(ItemID.init(rawValue:)),
        equipmentStateToken: try equipmentStateToken(in: db, for: user))
}
