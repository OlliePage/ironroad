import FitnessXPCore
import FitnessXPServer
import Foundation
import GRDB

public enum SQLiteEquipmentStoreError: Error, Equatable {
    case invalidDrop
    case invalidStoredItem(String)
    case invalidStoredSlot(String)
    case invalidStoredDate
}

public struct SQLiteEquipmentStore: EquipmentStore {
    private let database: FitnessXPDatabase

    public init(database: FitnessXPDatabase) {
        self.database = database
    }

    public func state() async throws -> EquipmentStatePayload {
        try await database.writer.read { db in
            try readEquipmentState(from: db, includePending: false)
        }
    }

    public func update(
        slot: EquipmentSlot,
        itemID: EquipmentItemID?,
        at date: Date
    ) async throws -> EquipmentSlotUpdateResult {
        guard date.timeIntervalSince1970.isFinite else {
            throw SQLiteEquipmentStoreError.invalidStoredDate
        }

        return try await database.writer.write { db in
            guard let itemID else {
                try db.execute(
                    sql: "UPDATE equipment_drop SET equipped_at = NULL WHERE slot = ?",
                    arguments: [slot.rawValue]
                )
                return .updated(try readEquipmentState(
                    from: db,
                    includePending: false
                ))
            }

            let definition = EquipmentCatalog.item(itemID)
            guard definition.slot == slot else { return .slotMismatch }
            let isOwned = try Bool.fetchOne(
                db,
                sql: """
                    SELECT EXISTS (
                        SELECT 1
                        FROM equipment_drop drop_row
                        JOIN recovery_energy_xp_outcome outcome
                          ON outcome.workout_id = drop_row.source_workout_id
                        WHERE drop_row.item_id = ?
                          AND outcome.status <> 'pending'
                    )
                    """,
                arguments: [itemID.rawValue]
            ) ?? false
            guard isOwned else { return .itemNotOwned }

            try db.execute(
                sql: "UPDATE equipment_drop SET equipped_at = NULL WHERE slot = ?",
                arguments: [slot.rawValue]
            )
            try db.execute(
                sql: "UPDATE equipment_drop SET equipped_at = ? WHERE item_id = ?",
                arguments: [date.timeIntervalSince1970, itemID.rawValue]
            )
            return .updated(try readEquipmentState(
                from: db,
                includePending: false
            ))
        }
    }
}

func readEquipmentState(
    from db: Database,
    includePending: Bool
) throws -> EquipmentStatePayload {
    let terminalClause = includePending ? "" : "AND outcome.status <> 'pending'"
    let rows = try Row.fetchAll(
        db,
        sql: """
            SELECT drop_row.item_id, drop_row.slot,
                   drop_row.source_workout_id, drop_row.acquired_at,
                   drop_row.equipped_at
            FROM equipment_drop drop_row
            JOIN recovery_energy_xp_outcome outcome
              ON outcome.workout_id = drop_row.source_workout_id
            WHERE 1 = 1 \(terminalClause)
            ORDER BY drop_row.acquired_at, drop_row.item_id
            """
    )

    let items = try rows.map { row -> OwnedEquipmentItemPayload in
        let rawItemID: String = row["item_id"]
        let rawSlot: String = row["slot"]
        guard let itemID = EquipmentItemID(rawValue: rawItemID) else {
            throw SQLiteEquipmentStoreError.invalidStoredItem(rawItemID)
        }
        guard let slot = EquipmentSlot(rawValue: rawSlot) else {
            throw SQLiteEquipmentStoreError.invalidStoredSlot(rawSlot)
        }
        let definition = EquipmentCatalog.item(itemID)
        guard definition.slot == slot else {
            throw SQLiteEquipmentStoreError.invalidStoredSlot(rawSlot)
        }
        let acquiredTimestamp: Double = row["acquired_at"]
        let equippedTimestamp: Double? = row["equipped_at"]
        guard acquiredTimestamp.isFinite,
              equippedTimestamp?.isFinite != false else {
            throw SQLiteEquipmentStoreError.invalidStoredDate
        }
        return OwnedEquipmentItemPayload(
            item: definition,
            sourceWorkoutID: row["source_workout_id"],
            acquiredAt: Date(timeIntervalSince1970: acquiredTimestamp),
            isEquipped: equippedTimestamp != nil
        )
    }
    return EquipmentStatePayload(items: items)
}

func writeEquipmentDrop(
    _ drop: WorkoutEquipmentDrop,
    workoutID: String,
    to db: Database
) throws {
    guard drop.baseWorkoutXP.isFinite, drop.baseWorkoutXP > 0,
          drop.roll.isFinite, (0..<1).contains(drop.roll),
          drop.chance.isFinite, drop.chance > 0, drop.chance <= 1,
          drop.roll < drop.chance,
          drop.acquiredAt.timeIntervalSince1970.isFinite,
          EquipmentCatalog.item(drop.itemID).slot == drop.slot
    else { throw SQLiteEquipmentStoreError.invalidDrop }

    try db.execute(
        sql: """
            INSERT INTO equipment_drop (
                item_id, slot, source_workout_id, base_workout_xp,
                roll, chance, acquired_at, equipped_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, NULL)
            """,
        arguments: [
            drop.itemID.rawValue,
            drop.slot.rawValue,
            workoutID,
            drop.baseWorkoutXP,
            drop.roll,
            drop.chance,
            drop.acquiredAt.timeIntervalSince1970
        ]
    )
}
