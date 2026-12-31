import IronroadCore
import IronroadServer
import Foundation
import GRDB

public enum SQLiteEquipmentStoreError: Error, Equatable {
    case invalidDrop
    case invalidStoredItem(String)
    case invalidStoredSlot(String)
    case invalidStoredDate
    /// A sale counted more unworn copies than there are.
    case sparesMissing
}

public struct SQLiteEquipmentStore: EquipmentStore {
    private let database: IronroadDatabase

    public init(database: IronroadDatabase) {
        self.database = database
    }

    public func state(for user: UserID) async throws -> EquipmentStatePayload {
        try await database.writer.read { db in
            try readEquipmentState(from: db, includePending: false, for: user)
        }
    }

    public func update(
        slot: EquipmentSlot,
        itemID: EquipmentItemID?,
        copyID: String?,
        at date: Date,
        for user: UserID
    ) async throws -> EquipmentSlotUpdateResult {
        guard date.timeIntervalSince1970.isFinite else {
            throw SQLiteEquipmentStoreError.invalidStoredDate
        }

        return try await database.writer.write { db in
            let wornBefore = try equipmentStateJSON(in: db, for: user)
            guard let itemID else {
                try db.execute(
                    sql: """
                        UPDATE equipment_drop SET equipped_at = NULL
                        WHERE slot = ? AND user_id = ?
                        """,
                    arguments: [slot.rawValue, user.rawValue]
                )
                try recordWornGear(changedFrom: wornBefore, at: date, in: db, for: user)
                return .updated(try readEquipmentState(
                    from: db,
                    includePending: false,
                    for: user
                ))
            }

            let definition = EquipmentCatalog.item(itemID)
            guard definition.slot == slot else { return .slotMismatch }
            // `LEFT JOIN`, not an `INNER JOIN`: a Health session's drop has
            // no Energy row by design (Health has no recovery-energy debit),
            // so a missing match must read as terminal (owned), the same
            // `COALESCE(outcome.status, 'terminal')` `readSkillPets` uses,
            // not silently exclude the item from ownership. Discarded copies
            // are excluded outright: they must never become equippable again.
            // When `copyID` is given, the match is the exact copy; otherwise
            // the oldest held copy wins, so an older client body that only
            // sends `itemID` keeps working (spec: "Server interface").
            let targetWorkoutID = try String.fetchOne(
                db,
                sql: """
                    SELECT drop_row.source_workout_id
                    FROM equipment_drop drop_row
                    LEFT JOIN recovery_energy_xp_outcome outcome
                      ON outcome.workout_id = drop_row.source_workout_id
                    WHERE drop_row.item_id = ?
                      AND drop_row.user_id = ?
                      AND drop_row.discarded_at IS NULL
                      AND COALESCE(outcome.status, 'terminal') <> 'pending'
                      AND (
                        ? IS NULL
                        OR (drop_row.item_id || '@' || drop_row.source_workout_id) = ?
                      )
                    ORDER BY drop_row.acquired_at, drop_row.source_workout_id
                    LIMIT 1
                    """,
                arguments: [itemID.rawValue, user.rawValue, copyID, copyID]
            )
            guard let targetWorkoutID else { return .itemNotOwned }
            if try isGearBroken(ItemID(rawValue: itemID.rawValue), in: db, for: user) { return .broken }

            if slot == .weapon {
                try db.execute(sql: """
                    UPDATE bag_item SET worn_slot = NULL, updated_at = ?
                    WHERE user_id = ? AND worn_slot IN ('weapon', 'shield')
                    """, arguments: [date.timeIntervalSince1970, user.rawValue])
            }

            try db.execute(
                sql: """
                    UPDATE equipment_drop SET equipped_at = NULL
                    WHERE slot = ? AND user_id = ?
                    """,
                arguments: [slot.rawValue, user.rawValue]
            )
            try db.execute(
                sql: """
                    UPDATE equipment_drop SET equipped_at = ?
                    WHERE user_id = ? AND source_workout_id = ? AND item_id = ?
                    """,
                arguments: [
                    date.timeIntervalSince1970, user.rawValue, targetWorkoutID, itemID.rawValue
                ]
            )
            try recordWornGear(changedFrom: wornBefore, at: date, in: db, for: user)
            return .updated(try readEquipmentState(
                from: db,
                includePending: false,
                for: user
            ))
        }
    }

    public func discard(
        copyID: String,
        at date: Date,
        for user: UserID
    ) async throws -> EquipmentDiscardResult {
        guard date.timeIntervalSince1970.isFinite else {
            throw SQLiteEquipmentStoreError.invalidStoredDate
        }

        return try await database.writer.write { db in
            // Terminal rows only (a pending workout's copy is not yet real to
            // the player), but including already-discarded ones, so a repeat
            // discard is recognised as idempotent rather than "not found".
            let row = try Row.fetchOne(
                db,
                sql: """
                    SELECT drop_row.item_id, drop_row.source_workout_id, drop_row.discarded_at
                    FROM equipment_drop drop_row
                    LEFT JOIN recovery_energy_xp_outcome outcome
                      ON outcome.workout_id = drop_row.source_workout_id
                    WHERE drop_row.user_id = ?
                      AND (drop_row.item_id || '@' || drop_row.source_workout_id) = ?
                      AND COALESCE(outcome.status, 'terminal') <> 'pending'
                    """,
                arguments: [user.rawValue, copyID]
            )
            guard let row else { return .notFound }

            let alreadyDiscarded: Double? = row["discarded_at"]
            guard alreadyDiscarded == nil else {
                return .discarded(try readEquipmentState(
                    from: db,
                    includePending: false,
                    for: user
                ))
            }

            guard try discardEquipmentCopy(itemID: row["item_id"], sourceWorkoutID: row["source_workout_id"],
                                           at: date, in: db, for: user) else { return .notFound }
            return .discarded(try readEquipmentState(
                from: db,
                includePending: false,
                for: user
            ))
        }
    }
}

/// A discard and a wager both take a specific owned copy out of use. The
/// caller has checked that its award is settled in this same transaction.
func discardEquipmentCopy(itemID: String, sourceWorkoutID: String, at date: Date, in db: Database, for user: UserID) throws -> Bool {
    let wornBefore = try equipmentStateJSON(in: db, for: user)
    try db.execute(sql: """
        UPDATE equipment_drop SET equipped_at = NULL, discarded_at = ?
        WHERE user_id = ? AND source_workout_id = ? AND item_id = ? AND discarded_at IS NULL
        """, arguments: [date.timeIntervalSince1970, user.rawValue, sourceWorkoutID, itemID])
    guard db.changesCount == 1 else { return false }
    try recordWornGear(changedFrom: wornBefore, at: date, in: db, for: user)
    return true
}

/// A wager returns its exact copy to the bag. It stays unworn, so the worn
/// record is unchanged. A deleted source can never be re-created here.
func restoreWageredCopy(itemID: String, sourceWorkoutID: String, in db: Database, for user: UserID) throws -> Bool {
    try db.execute(sql: """
        UPDATE equipment_drop SET discarded_at = NULL
        WHERE user_id = ? AND source_workout_id = ? AND item_id = ?
          AND discarded_at IS NOT NULL AND equipped_at IS NULL
        """, arguments: [user.rawValue, sourceWorkoutID, itemID])
    return db.changesCount == 1
}

/// Marks the oldest unworn copies discarded, as `discard` does one at a time.
/// Each keeps its find record, so the item log still counts it. What is worn
/// does not change, so there is no worn gear to record.
func discardOldestSpares(
    of itemID: EquipmentItemID, count: Int, at date: Date, in db: Database, for user: UserID
) throws {
    try db.execute(
        sql: """
            UPDATE equipment_drop SET discarded_at = ?
            WHERE user_id = ? AND item_id = ? AND source_workout_id IN (
                SELECT drop_row.source_workout_id
                FROM equipment_drop drop_row
                LEFT JOIN recovery_energy_xp_outcome outcome
                  ON outcome.workout_id = drop_row.source_workout_id
                WHERE drop_row.user_id = ? AND drop_row.item_id = ?
                  AND drop_row.discarded_at IS NULL AND drop_row.equipped_at IS NULL
                  AND COALESCE(outcome.status, 'terminal') <> 'pending'
                ORDER BY drop_row.acquired_at, drop_row.source_workout_id
                LIMIT ?
            )
            """,
        arguments: [
            date.timeIntervalSince1970, user.rawValue, itemID.rawValue, user.rawValue, itemID.rawValue, count
        ]
    )
    // Throwing puts the whole trade back.
    guard db.changesCount == count else { throw SQLiteEquipmentStoreError.sparesMissing }
}

func readEquipmentState(
    from db: Database,
    includePending: Bool,
    for user: UserID
) throws -> EquipmentStatePayload {
    // `LEFT JOIN`, not an `INNER JOIN`: a Health session's drop has no
    // Energy row by design (Health has no recovery-energy debit), so a
    // missing match must read as terminal (visible) rather than excluded,
    // the same `COALESCE(outcome.status, 'terminal')` `readSkillPets` uses.
    let terminalClause = includePending ? "" : "AND COALESCE(outcome.status, 'terminal') <> 'pending'"
    let rows = try Row.fetchAll(
        db,
        sql: """
            SELECT drop_row.item_id, drop_row.slot,
                   drop_row.source_workout_id, drop_row.acquired_at,
                   drop_row.equipped_at
            FROM equipment_drop drop_row
            LEFT JOIN recovery_energy_xp_outcome outcome
              ON outcome.workout_id = drop_row.source_workout_id
            WHERE drop_row.user_id = ? AND drop_row.discarded_at IS NULL \(terminalClause)
            ORDER BY drop_row.acquired_at, drop_row.source_workout_id, drop_row.item_id
            """,
        arguments: [user.rawValue]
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
    to db: Database,
    for user: UserID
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
                user_id, item_id, slot, source_workout_id, base_workout_xp,
                roll, chance, acquired_at, equipped_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, NULL)
            """,
        arguments: [
            user.rawValue,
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
