import Foundation
import GRDB
import IronroadCore
import IronroadServer

public enum SQLiteItemDrinkStoreError: Error { case invalidRequest }

/// One writer transaction takes the drink out of the bag and leaves its boost
/// waiting, beside the answer a retry repeats. It has no XP, loot or decay
/// dependency: scoring a workout is what spends the boost (`spendWaitingDrink`).
public struct SQLiteItemDrinkStore: ItemDrinkStore {
    private let database: IronroadDatabase
    public init(database: IronroadDatabase) { self.database = database }

    public func drink(_ request: ItemDrinkRequest, at date: Date, for user: UserID) async throws -> ItemDrinkResult {
        guard UUID(uuidString: request.requestID) != nil, date.timeIntervalSince1970.isFinite else {
            throw SQLiteItemDrinkStoreError.invalidRequest
        }
        let operationID = request.requestID.lowercased()
        return try await database.writer.write { db in
            if let row = try Row.fetchOne(db, sql: "SELECT * FROM item_drink_operation WHERE user_id = ? AND request_id = ?",
                                         arguments: [user.rawValue, operationID]) {
                guard row["item_id"] as String == request.itemID.rawValue else { return .requestConflict }
                let original = try APIJSONCoding.decode(ItemDrinkResponse.self, from: Data((row["response_json"] as String).utf8))
                return .drunk(ItemDrinkResponse(bag: try bagReadBag(db, for: user), itemID: original.itemID,
                                                message: original.message, duplicate: true))
            }
            guard let message = ItemDrinking.message(for: request.itemID),
                  let factor = ItemDrinking.multiplier(for: request.itemID) else { return .noEffect }
            let held = try Int.fetchOne(db, sql: "SELECT quantity FROM bag_item WHERE user_id = ? AND item_id = ?",
                                        arguments: [user.rawValue, request.itemID.rawValue]) ?? 0
            guard held > 0 else { return .notHeld }
            if let waiting = try waitingDrink(in: db, for: user) { return .alreadyWaiting(payload(waiting).itemID) }
            try bagAdjust(db, item: request.itemID, by: -1, at: date, for: user)
            let response = ItemDrinkResponse(bag: try bagReadBag(db, for: user), itemID: request.itemID,
                                             message: message, duplicate: false)
            let json = String(decoding: try APIJSONCoding.encode(response), as: UTF8.self)
            try db.execute(sql: """
                INSERT INTO item_drink_operation (user_id, request_id, item_id, factor, response_json, drunk_at)
                VALUES (?, ?, ?, ?, ?, ?)
                """, arguments: [user.rawValue, operationID, request.itemID.rawValue, factor, json,
                                 date.timeIntervalSince1970])
            // The bag above was read before this drink was waiting.
            return .drunk(ItemDrinkResponse(bag: try bagReadBag(db, for: user), itemID: request.itemID,
                                            message: message, duplicate: false))
        }
    }
}

/// `item_drink_source` is insert-once, like a bonus weekend's stamp: the
/// workout that used a drink keeps exactly the factor it was paid, and no
/// drink can pay two workouts.
func migrateItemDrinking(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE item_drink_operation (
            user_id TEXT NOT NULL,
            request_id TEXT NOT NULL,
            item_id TEXT NOT NULL,
            factor DOUBLE NOT NULL CHECK (factor > 1),
            response_json TEXT NOT NULL,
            drunk_at DOUBLE NOT NULL,
            PRIMARY KEY (user_id, request_id)
        );
        CREATE TABLE item_drink_source (
            user_id TEXT NOT NULL,
            workout_id TEXT NOT NULL,
            request_id TEXT NOT NULL,
            factor DOUBLE NOT NULL CHECK (factor > 1),
            PRIMARY KEY (user_id, workout_id),
            UNIQUE (user_id, request_id)
        );
        CREATE TRIGGER item_drink_source_no_update BEFORE UPDATE ON item_drink_source
            BEGIN SELECT RAISE(ABORT, 'A spent drink is immutable'); END;
        """)
}

/// The drink no workout has used yet. `drink` never lets a second one wait.
private func waitingDrink(in db: Database, for user: UserID) throws -> Row? {
    try Row.fetchOne(db, sql: """
        SELECT request_id, item_id, factor FROM item_drink_operation AS operation
        WHERE user_id = ? AND NOT EXISTS (SELECT 1 FROM item_drink_source AS source
            WHERE source.user_id = operation.user_id AND source.request_id = operation.request_id)
        """, arguments: [user.rawValue])
}

/// The drink in a row with its `item_id` and `factor`.
private func payload(_ row: Row) -> WorkoutDrinkPayload {
    WorkoutDrinkPayload(itemID: ItemID(rawValue: row["item_id"]), multiplier: row["factor"])
}

/// The waiting drink and the factor it will pay, which is what the XP Forecast plans with.
func readWaitingDrink(in db: Database, for user: UserID) throws -> WorkoutDrinkPayload? {
    // Migration suites still read bags on schemas older than v84.
    guard try db.tableExists("item_drink_source") else { return nil }
    return try waitingDrink(in: db, for: user).map(payload)
}

/// The waiting drink as every bag read shows it (`BagPayload.waitingDrinks`).
func readWaitingDrinks(in db: Database, for user: UserID) throws -> [ItemID] {
    try readWaitingDrink(in: db, for: user).map { [$0.itemID] } ?? []
}

/// Pays the waiting drink, if there is one, into a workout being scored for
/// the first time. Call it once that workout's comeback bonus is decided,
/// because a potion waits for one without. It belongs to that commit, so a
/// workout that fails to score leaves the drink waiting.
func spendWaitingDrink(on workoutID: String, in db: Database, for user: UserID) throws {
    guard let drink = try waitingDrink(in: db, for: user),
          payload(drink).isUsed(withComeback: try readComeback(sourceID: workoutID, in: db, for: user)?.multiplier ?? 1) else { return }
    try db.execute(sql: "INSERT INTO item_drink_source (user_id, workout_id, request_id, factor) VALUES (?, ?, ?, ?)",
                   arguments: [user.rawValue, workoutID, drink["request_id"] as String, drink["factor"] as Double])
}

/// The factor each workout that used a drink was paid, read once per replay.
func readDrinkFactors(in db: Database, for user: UserID) throws -> [String: Double] {
    // Migration suites still replay workouts on schemas older than v84.
    guard try db.tableExists("item_drink_source") else { return [:] }
    return try Row.fetchAll(db, sql: "SELECT workout_id, factor FROM item_drink_source WHERE user_id = ?", arguments: [user.rawValue])
        .reduce(into: [:]) { $0[$1["workout_id"] as String] = $1["factor"] as Double }
}

/// The drinks one workout used, for its line in the Log; nil when it used none.
func readUsedDrinks(workoutID: String, in db: Database, for user: UserID) throws -> [WorkoutDrinkPayload]? {
    guard try db.tableExists("item_drink_source") else { return nil }
    let drinks = try Row.fetchAll(db, sql: """
        SELECT operation.item_id, source.factor FROM item_drink_source AS source
        JOIN item_drink_operation AS operation
            ON operation.user_id = source.user_id AND operation.request_id = source.request_id
        WHERE source.user_id = ? AND source.workout_id = ?
        """, arguments: [user.rawValue, workoutID]).map(payload)
    return drinks.isEmpty ? nil : drinks
}
