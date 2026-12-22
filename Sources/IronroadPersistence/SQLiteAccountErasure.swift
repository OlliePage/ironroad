import Foundation
import GRDB
import IronroadCore

/// `ironroad-server account-erase`: deletes everything the database holds
/// about one account, or nothing at all.
///
/// `preview` only counts. `erase` deletes in one transaction, checks the
/// result before it commits, and then rebuilds the file, because SQLite leaves
/// deleted text in the pages it has not used again yet.
public struct SQLiteAccountErasure: Sendable {
    public enum ErasureError: Error, Sendable, Equatable {
        case schemaMismatch([String])
        case unknownUser(String)
        case ownerProtected
        /// The transaction failed, so nothing was deleted. Says why.
        case rolledBack(String)
    }

    public struct Contents: Sendable, Equatable {
        public let user: UserID
        /// Every account table, those with no rows included.
        public let rowsByTable: [String: Int]
        /// Custom exercises that no other account's rows use.
        public let customExercisesRemoved: Int
        /// Custom exercises this account uses that another account uses too.
        public let customExercisesKept: Int
        public var rows: Int { rowsByTable.values.reduce(0, +) }
        fileprivate var isOwner: Bool { user == .owner }
    }

    /// Whether the deleted text has left the database file as well.
    public enum CleanUp: Sendable, Equatable {
        case done
        case failed(String)
    }

    private let database: IronroadDatabase
    /// Runs inside the transaction, before its final checks, so a test can
    /// give each check something to catch.
    private let beforeChecks: @Sendable (Database) throws -> Void

    public init(database: IronroadDatabase) { self.init(database: database, beforeChecks: { _ in }) }

    init(database: IronroadDatabase, beforeChecks: @escaping @Sendable (Database) throws -> Void) {
        self.database = database
        self.beforeChecks = beforeChecks
    }

    /// What an erase would delete. Changes nothing.
    public func preview(for user: UserID) throws -> Contents {
        let contents = try database.writer.read { try count(user, in: $0) }
        guard contents.rows > 0 else { throw ErasureError.unknownUser(user.rawValue) }
        return contents
    }

    /// Deletes the account, all of it or none, then cleans the file. For an
    /// account with no rows it only does the clean-up, which is how one that
    /// failed is finished later.
    public func erase(_ user: UserID, includingOwner: Bool = false) throws -> (erased: Contents, cleanUp: CleanUp) {
        guard user != .owner || includingOwner else { throw ErasureError.ownerProtected }
        let erased: Contents
        do {
            erased = try database.writer.write { try deleteRows(of: user, in: $0) }
        } catch let error as ErasureError {
            throw error
        } catch {
            throw ErasureError.rolledBack("\(error)")
        }
        return (erased, cleanUp())
    }

    // MARK: In one transaction

    private func count(_ user: UserID, in db: Database) throws -> Contents {
        let problems = try AccountTableManifest.problems(in: db)
        guard problems.isEmpty else { throw ErasureError.schemaMismatch(problems) }
        let rows = try AccountTableManifest.rowCounts(for: user, in: db)
        guard rows.values.contains(where: { $0 > 0 }) else {
            return Contents(user: user, rowsByTable: rows, customExercisesRemoved: 0, customExercisesKept: 0)
        }
        let own = try AccountTableManifest.customExercises(usedBy: .own, user, in: db)
        let others = try AccountTableManifest.customExercises(usedBy: .others, user, in: db)
        return Contents(user: user, rowsByTable: rows,
                        customExercisesRemoved: try unsharedExercises(besides: user, in: db).count,
                        customExercisesKept: own.intersection(others).count)
    }

    /// The exercise list does not say who typed a custom exercise's name, so
    /// this is every one that another account does not need: this account's
    /// own, and any that no stored workout uses. Hevy's list fills it again.
    private func unsharedExercises(besides user: UserID, in db: Database) throws -> Set<String> {
        try String.fetchSet(db, sql: "SELECT id FROM exercise_template WHERE is_custom IS NOT 0")
            .subtracting(AccountTableManifest.customExercises(usedBy: .others, user, in: db))
    }

    private func deleteRows(of user: UserID, in db: Database) throws -> Contents {
        let contents = try count(user, in: db)
        guard contents.rows > 0 else { return contents }
        let schema = try readSchema(of: db)
        let others = try rowsOfOthers(besides: user, in: db)
        let danglingBefore = try danglingRows(in: db)

        // Workout receipts refuse every deletion, by trigger. All triggers step
        // aside and come back in the order they were made, which decides the
        // order they fire in. Nobody else sees the database without them: until
        // the commit, no one can write to it or read what this has done.
        let triggers = try Row.fetchAll(db, sql: "SELECT name, sql FROM sqlite_master WHERE type = 'trigger' ORDER BY rowid")
        for trigger in triggers { try db.execute(sql: "DROP TRIGGER \((trigger["name"] as String).quotedDatabaseIdentifier)") }
        for table in try AccountTableManifest.deletionOrder(in: db) {
            try db.execute(sql: "DELETE FROM \(table.quotedDatabaseIdentifier) WHERE user_id = ?", arguments: [user.rawValue])
        }
        for id in try unsharedExercises(besides: user, in: db) {
            try db.execute(sql: "DELETE FROM exercise_template WHERE id = ?", arguments: [id])
        }
        for trigger in triggers { try db.execute(sql: trigger["sql"]) }

        try beforeChecks(db)

        let changed = try schema.symmetricDifference(readSchema(of: db)).map(\.name)
        guard changed.isEmpty else {
            throw ErasureError.rolledBack("the schema did not come back as it was: \(list(changed))")
        }
        let left = try AccountTableManifest.rowCounts(for: user, in: db).filter { $0.value > 0 }.map(\.key)
        guard left.isEmpty else {
            throw ErasureError.rolledBack("these tables still hold rows of \(user): \(list(left))")
        }
        let othersAfter = try rowsOfOthers(besides: user, in: db)
        let disturbed = Set(others.keys).union(othersAfter.keys).filter { others[$0] != othersAfter[$0] }
        guard disturbed.isEmpty else {
            throw ErasureError.rolledBack("it changed how many rows another account has: \(list(disturbed))")
        }
        let dangling = try danglingRows(in: db).subtracting(danglingBefore).map(\.table)
        guard dangling.isEmpty else {
            throw ErasureError.rolledBack("rows left in these tables break a foreign key: \(list(dangling))")
        }
        return contents
    }

    private func list(_ names: some Sequence<String>) -> String { Set(names).sorted().joined(separator: ", ") }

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

    /// How many rows every other account has in every table, keyed by a
    /// "table of account" name that can go straight into a message.
    private func rowsOfOthers(besides user: UserID, in db: Database) throws -> [String: Int] {
        var counts: [String: Int] = [:]
        for table in AccountTableManifest.accountTables {
            let rows = try Row.fetchAll(db, sql: """
                SELECT user_id, COUNT(*) AS held FROM \(table.quotedDatabaseIdentifier) WHERE user_id <> ? GROUP BY user_id
                """, arguments: [user.rawValue])
            for row in rows { counts["\(table) of \(row["user_id"] as String)"] = row["held"] }
        }
        return counts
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

    // MARK: The file

    /// `VACUUM` rebuilds the database without the pages the deleted rows were
    /// on. The checkpoint then moves the rebuilt pages into the file and
    /// empties the write-ahead log, which a reader can hold up.
    private func cleanUp() -> CleanUp {
        do {
            try database.writer.vacuum()
            _ = try database.writer.writeWithoutTransaction { try $0.checkpoint(.truncate) }
            return .done
        } catch {
            return .failed("\(error)")
        }
    }

    // MARK: What the operator reads

    static let ownerNote = """
        owner is the server's own account, and every new database starts with its notification settings. An erase takes \
        those too, and until the app sends a Health activity the server can neither read them nor score a Hevy workout.
        """

    /// What would bring an erased account's data back, or trip over the
    /// clean-up, while the server runs. It reads its settings when it starts.
    static let stopFirst: [String] = [
        """
        Hevy import, which fetches the same workouts again. Set IRONROAD_IMPORT_INTERVAL_SECONDS=0, \
        IRONROAD_LIFT_HISTORY_IMPORT=false and IRONROAD_RECONCILE_INTERVAL_SECONDS=0.
        """,
        "The Hevy webhook, which sends new workouts. Remove it at hevy.com/settings?developer.",
        """
        The Energy check, which keeps its place by row numbers that the clean-up can change. \
        Set ENERGY_CHECK_INTERVAL_SECONDS=0.
        """,
        "The app on the player's iPhone and Watch, which sends their Health activities, Energy and notification token again."
    ]

    public static func previewText(_ contents: Contents) -> String {
        let user = contents.user
        let counts = """
            Dry run for \(user). Nothing was changed.

            An erase would delete these rows, \(contents.rows) in all:
            \(rowsText(contents))
            """
        let next = """
            To erase the account, stop what is listed above, then run:
              ironroad-server account-erase --user \(user) --apply --confirm \(user)\(contents.isOwner ? " --erase-owner-account" : "")
            Only a snapshot taken beforehand can bring it back.
            """
        return ([counts] + (contents.isOwner ? [ownerNote] : []) + [afterwardsText, next]).joined(separator: "\n\n")
    }

    public static func erasedText(_ contents: Contents, cleanUp: CleanUp) -> String {
        let result = contents.rows == 0 ? "The database holds no rows for \(contents.user), so nothing was deleted." : """
            Erased these rows of \(contents.user), \(contents.rows) in all:
            \(rowsText(contents))
            """
        let file = switch cleanUp {
        case .done: "The database file was rebuilt, so deleted text is no longer in it."
        case .failed(let reason): """
            The clean-up FAILED, so deleted text may still be readable inside the database file or its write-ahead log: \(reason)
            Run the same command again to finish it. It needs room for one copy of the database beside the file, and for \
            another in the temporary folder.
            """
        }
        return ([result, file] + (contents.isOwner ? [ownerNote] : []) + [afterwardsText]).joined(separator: "\n\n")
    }

    private static func rowsText(_ contents: Contents) -> String {
        let rows = contents.rowsByTable.filter { $0.value > 0 }.sorted { $0.key < $1.key }.map { "  \($0.key): \($0.value)" }
        return rows.joined(separator: "\n") + """

            The server's copy of Hevy's exercise list does not say who named a custom exercise, so every one that no other \
            account uses goes too:
              custom exercises removed: \(contents.customExercisesRemoved)
              custom exercises of this account kept, because another account uses them: \(contents.customExercisesKept)
            """
    }

    private static let afterwardsText = """
        An erase cannot reach:
        \(AccountTableManifest.outOfReach.map { "  - \($0)" }.joined(separator: "\n"))

        A running server would import the same Hevy workouts again. Stop these before an erase:
        \(stopFirst.map { "  - \($0)" }.joined(separator: "\n"))
        """
}

extension SQLiteAccountErasure.ErasureError: CustomStringConvertible {
    public var description: String {
        switch self {
        case .schemaMismatch(let problems): "Nothing was erased.\n" + problems.joined(separator: "\n")
        case .unknownUser(let user): "The database holds no rows for \(user). list-users shows every account it holds."
        case .ownerProtected: "Nothing was erased: owner is the server's own account. Add --erase-owner-account to erase it."
        case .rolledBack(let reason): "Nothing was erased, because the erase failed and was undone: \(reason)"
        }
    }
}
