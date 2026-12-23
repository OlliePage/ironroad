import Foundation
import GRDB
import IronroadCore
import IronroadServer

public enum SQLiteSessionDropStoreError: Error, Equatable {
    case invalidDrop
    case invalidDate
}

/// `GET /drops` and `POST /drops/{workoutID}/open`. The roll itself is
/// written beside the score commit in `SQLiteStores.swift`
/// (`writeSessionDrops`, called from `SQLiteWorkoutScoreStore.commit`'s
/// `sessionDrops:` overload) because it needs that same transaction; nothing
/// here ever rolls or writes a `session_drop` row — only reads one, and, on
/// open, credits the bag and stamps `opened_at`.
public struct SQLiteSessionDropStore: SessionDropStore {
    private let database: IronroadDatabase

    public init(database: IronroadDatabase) {
        self.database = database
    }

    public func list(for user: UserID) async throws -> SessionDropsPayload {
        try await database.writer.read { db in
            try readSessionDrops(from: db, for: user)
        }
    }

    public func open(
        workoutID: String,
        at date: Date,
        for user: UserID
    ) async throws -> SessionDropOpenResult {
        guard date.timeIntervalSince1970.isFinite else {
            throw SQLiteSessionDropStoreError.invalidDate
        }
        return try await database.writer.write { db in
            // Ownership first, and indistinguishable from "no such workout at
            // all": neither leaks whether some other user's workout exists.
            let workoutExists = try Bool.fetchOne(
                db,
                sql: "SELECT EXISTS (SELECT 1 FROM workout_log WHERE workout_id = ? AND user_id = ?)",
                arguments: [workoutID, user.rawValue]
            ) ?? false
            guard workoutExists else { return .unknownWorkout }

            // The same terminal check `readSkillPets` and `readEquipmentState`
            // use: a workout with no outcome row at all (there should be none
            // in practice, since every scored workout writes one in the same
            // transaction) reads as terminal rather than excluded.
            let status: String? = try String.fetchOne(
                db,
                sql: "SELECT status FROM recovery_energy_xp_outcome WHERE workout_id = ?",
                arguments: [workoutID]
            )
            guard (status ?? "terminal") != "pending" else { return .pending }

            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT item_id, quantity, opened_at FROM session_drop
                    WHERE user_id = ? AND workout_id = ?
                    ORDER BY item_id
                    """,
                arguments: [user.rawValue, workoutID]
            )
            // A real workout that simply rolled nothing: a no-op, not a 404.
            guard !rows.isEmpty else {
                return .opened(OpenDropsResponse(
                    workoutID: workoutID, items: [], opened: true, duplicate: false, newItemIDs: []
                ))
            }

            // One transaction stamps every row for this workout at once, so
            // they always share one `opened_at` — reading the first row's is
            // enough to know whether this is a repeat.
            let alreadyOpened = (rows[0]["opened_at"] as Double?) != nil
            let items = rows.map { row in
                SessionDropItemPayload(itemID: row["item_id"], quantity: row["quantity"])
            }

            var newItemIDs: [String]? = []
            if !alreadyOpened {
                // Read before granting, inside this writer transaction. A
                // corrupt unrelated ledger must not prevent opening loot;
                // omit metadata when first-find evidence is unavailable.
                if let before = try? readItemLog(from: db, for: user) {
                    let known = Dictionary(uniqueKeysWithValues: before.groups.flatMap(\.entries)
                        .map { ($0.id, $0.obtained) })
                    // The log leaves out an item that has stopped dropping until
                    // the player has one, so a slot it did not list is new too.
                    newItemIDs = items.map(\.itemID)
                        .filter { ItemLogCatalogue.slot(withID: $0) != nil && known[$0] != true }
                } else {
                    newItemIDs = nil
                }
                for row in rows {
                    let itemID = ItemID(rawValue: row["item_id"] as String)
                    let quantity: Int = row["quantity"]
                    try bagAdjust(db, item: itemID, by: quantity, at: date, for: user)
                }
                try db.execute(
                    sql: """
                        UPDATE session_drop SET opened_at = ?
                        WHERE user_id = ? AND workout_id = ? AND opened_at IS NULL
                        """,
                    arguments: [date.timeIntervalSince1970, user.rawValue, workoutID]
                )
            }

            return .opened(OpenDropsResponse(
                workoutID: workoutID, items: items, opened: true, duplicate: alreadyOpened, newItemIDs: newItemIDs
            ))
        }
    }
}

/// Writes every winning roll from this commit's session drop table, after
/// the pet rows, in the caller's transaction. Called only from
/// `SQLiteWorkoutScoreStore.commit`'s `sessionDrops:` overload, itself only
/// after `validate(sessionDrops:)` passed; the per-row guard below is
/// defence in depth against a corrupt roll reaching SQL, the same shape
/// `writeSkillPetDrop` and `writeEquipmentDrop` use.
func writeSessionDrops(
    _ drops: [SessionDropRoll],
    workoutID: String,
    occurredAt: Date,
    to db: Database,
    for user: UserID
) throws {
    guard occurredAt.timeIntervalSince1970.isFinite else {
        throw SQLiteSessionDropStoreError.invalidDate
    }
    for drop in drops {
        guard drop.quantity > 0,
              drop.roll.isFinite, (0..<1).contains(drop.roll),
              drop.chance.isFinite, drop.chance > 0, drop.chance <= 1,
              drop.roll < drop.chance
        else { throw SQLiteSessionDropStoreError.invalidDrop }

        try db.execute(
            sql: """
                INSERT INTO session_drop (
                    user_id, workout_id, item_id, quantity, roll, chance,
                    occurred_at, opened_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, NULL)
                """,
            arguments: [
                user.rawValue, workoutID, drop.itemID.rawValue, drop.quantity,
                drop.roll, drop.chance, occurredAt.timeIntervalSince1970
            ]
        )
    }
}

/// The Log entries a shut bundle waits on: an activity kept inside a workout has
/// its bundle opened from that workout's entry.
func logEntriesWithAShutBundle(in db: Database, for user: UserID) throws -> [String] {
    try String.fetchAll(db, sql: "SELECT DISTINCT workout_id FROM session_drop WHERE user_id = ? AND opened_at IS NULL",
                        arguments: [user.rawValue]).map { id in
        guard ActivityAwards.isActivityAwardID(id) else { return id }
        return try logEntryHolding(activityID: id, in: db, for: user) ?? id
    }
}

/// Reads every workout that rolled at least one session drop, newest first,
/// bounded by `SessionDropConstants.maximumBundlesListed`, plus the
/// `bag_item` projection behind `fragmentSets`. Opened bundles are the ones the
/// bound leaves out first, or enough of them would hide a shut one for good.
func readSessionDrops(from db: Database, for user: UserID) throws -> SessionDropsPayload {
    let rows = try Row.fetchAll(
        db,
        sql: """
            SELECT drop_row.workout_id, drop_row.occurred_at, drop_row.item_id,
                   drop_row.quantity, drop_row.opened_at,
                   COALESCE(outcome.status, 'terminal') AS status
            FROM session_drop drop_row
            LEFT JOIN recovery_energy_xp_outcome outcome
              ON outcome.workout_id = drop_row.workout_id
            WHERE drop_row.user_id = ?
            ORDER BY drop_row.occurred_at DESC, drop_row.workout_id DESC, drop_row.item_id
            """,
        arguments: [user.rawValue]
    )

    var workoutOrder: [String] = []
    var seenWorkouts: Set<String> = []
    var occurredAtByWorkout: [String: Double] = [:]
    var pendingByWorkout: [String: Bool] = [:]
    var openedByWorkout: [String: Bool] = [:]
    var itemsByWorkout: [String: [SessionDropItemPayload]] = [:]

    for row in rows {
        let workoutID: String = row["workout_id"]
        if seenWorkouts.insert(workoutID).inserted {
            workoutOrder.append(workoutID)
            occurredAtByWorkout[workoutID] = row["occurred_at"]
            pendingByWorkout[workoutID] = (row["status"] as String) == "pending"
            openedByWorkout[workoutID] = (row["opened_at"] as Double?) != nil
        }
        itemsByWorkout[workoutID, default: []].append(
            SessionDropItemPayload(itemID: row["item_id"], quantity: row["quantity"])
        )
    }

    let shut = workoutOrder.filter { openedByWorkout[$0] == false }.prefix(SessionDropConstants.maximumBundlesListed)
    let opened = workoutOrder.filter { openedByWorkout[$0] == true }
        .prefix(SessionDropConstants.maximumBundlesListed - shut.count)
    let listed = Set(shut + opened)
    let bundles = try workoutOrder.filter(listed.contains).map {
        workoutID -> SessionDropBundlePayload in
        let isPending = pendingByWorkout[workoutID] == true
        let state: SessionDropBundleState = isPending
            ? .pending
            : (openedByWorkout[workoutID] == true ? .opened : .unopened)
        return SessionDropBundlePayload(
            workoutID: workoutID,
            parentWorkoutID: ActivityAwards.isActivityAwardID(workoutID)
                ? try logEntryHolding(activityID: workoutID, in: db, for: user) : nil,
            occurredAt: Date(timeIntervalSince1970: occurredAtByWorkout[workoutID] ?? 0),
            state: state,
            // Pending bundles omit items outright, not merely hide them, so
            // nothing about a not-yet-terminal roll leaks.
            items: isPending ? [] : (itemsByWorkout[workoutID] ?? [])
        )
    }

    let fragmentSets = try FragmentSets.all.map { set -> FragmentSetProgressPayload in
        let collected: Int = try Int.fetchOne(
            db,
            sql: "SELECT quantity FROM bag_item WHERE user_id = ? AND item_id = ?",
            arguments: [user.rawValue, set.itemID.rawValue]
        ) ?? 0
        return FragmentSetProgressPayload(
            setID: set.id,
            name: set.name,
            collected: collected,
            needed: FragmentSets.fragmentsToUnlock,
            unlocked: collected >= FragmentSets.fragmentsToUnlock
        )
    }

    return SessionDropsPayload(bundles: bundles, fragmentSets: fragmentSets)
}
