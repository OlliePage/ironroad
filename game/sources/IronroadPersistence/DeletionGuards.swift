import Foundation
import GRDB
import IronroadCore

/// What a deletion of one player's rows must not disturb, noted before it and
/// compared after it, inside the same transaction. `SQLiteAccountErasure`
/// deletes everything a player has, and `SQLitePlayerDataStore` one kind of it.
struct DeletionGuards {
    let user: UserID
    private let schema: Set<SchemaObject>
    private let others: [String: Int]
    private let dangling: Set<DanglingRow>

    /// `leaving` is what other accounts are meant to lose, named as in
    /// `rowsOfOthers`.
    init(besides user: UserID, leaving: [String: Int] = [:], in db: Database) throws {
        self.user = user
        schema = try readSchema(of: db)
        others = try rowsOfOthers(besides: user, from: AccountTableManifest.tablesWithUser(in: db), in: db)
            .merging(leaving, uniquingKeysWith: -).filter { $0.value > 0 }
        dangling = try danglingRows(in: db)
    }

    /// The first thing that is not as it was, in words, or nil.
    func disturbance(in db: Database) throws -> String? {
        let changed = try schema.symmetricDifference(readSchema(of: db)).map(\.name)
        guard changed.isEmpty else { return "the schema did not come back as it was: \(nameList(changed))" }
        let othersAfter = try rowsOfOthers(besides: user, from: AccountTableManifest.tablesWithUser(in: db), in: db)
        let disturbed = Set(others.keys).union(othersAfter.keys).filter { others[$0] != othersAfter[$0] }
        guard disturbed.isEmpty else { return "it changed how many rows another account has: \(nameList(disturbed))" }
        let left = try danglingRows(in: db).subtracting(dangling).map(\.table)
        guard left.isEmpty else { return "rows left in these tables break a foreign key: \(nameList(left))" }
        return nil
    }
}

func nameList(_ names: some Sequence<String>) -> String { Set(names).sorted().joined(separator: ", ") }

/// Workout receipts refuse every deletion, by trigger. All triggers step aside
/// and come back in the order they were made, which decides the order they fire
/// in. Nobody else sees the database without them: until the commit, no one can
/// write to it or read what this has done.
func withTriggersAside(in db: Database, _ body: () throws -> Void) throws {
    let triggers = try Row.fetchAll(db, sql: "SELECT name, sql FROM sqlite_master WHERE type = 'trigger' ORDER BY rowid")
    for trigger in triggers { try db.execute(sql: "DROP TRIGGER \((trigger["name"] as String).quotedDatabaseIdentifier)") }
    try body()
    for trigger in triggers { try db.execute(sql: trigger["sql"]) }
}

/// How many rows every other account has in each of these tables, keyed by a
/// "table of account" name that can go straight into a message.
func rowsOfOthers(besides user: UserID, from tables: [String], where condition: String = "user_id <> :user",
                  in db: Database) throws -> [String: Int] {
    var counts: [String: Int] = [:]
    for table in tables {
        let rows = try Row.fetchAll(db, sql: """
            SELECT user_id, COUNT(*) AS held FROM \(table.quotedDatabaseIdentifier) WHERE \(condition) GROUP BY user_id
            """, arguments: ["user": user.rawValue])
        for row in rows { counts["\(table) of \(row["user_id"] as String)"] = row["held"] }
    }
    return counts
}

private struct SchemaObject: Hashable {
    let type: String
    let name: String
    let table: String
    /// Nil for the indexes SQLite makes itself.
    let sql: String?
}

private func readSchema(of db: Database) throws -> Set<SchemaObject> {
    try Set(Row.fetchAll(db, sql: "SELECT type, name, tbl_name, sql FROM sqlite_master").map {
        SchemaObject(type: $0["type"], name: $0["name"], table: $0["tbl_name"], sql: $0["sql"])
    })
}

private struct DanglingRow: Hashable {
    let table: String
    let rowID: Int64?
    let key: Int
}

private func danglingRows(in db: Database) throws -> Set<DanglingRow> {
    try Set(Row.fetchAll(db, sql: "PRAGMA foreign_key_check").map {
        DanglingRow(table: $0["table"], rowID: $0["rowid"], key: $0["fkid"])
    })
}
