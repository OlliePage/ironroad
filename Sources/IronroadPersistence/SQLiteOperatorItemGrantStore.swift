import Foundation
import GRDB
import IronroadCore

/// The operator's developer tool for putting a catalogue item straight into a
/// player's bag (`ironroad-server grant-item`), used to test lamps, caskets,
/// stacking and newly drawn item art without waiting for a drop.
///
/// Every grant adds again, deliberately: Ollie tests stacking (shards
/// combining, say) by repeating the same grant (owner direction, 4 Oct 2026).
/// The operation name is therefore a label on the audit row, never a key that
/// blocks a repeat. The credit goes through `bagAdjust`, the one sanctioned
/// writer of `bag_item`, in the same transaction as its audit row.
public struct SQLiteOperatorItemGrantStore: Sendable {
    public enum GrantError: Error, Equatable {
        case unknownItem(suggestions: [ItemID])
        case unknownUser
        case quantityOutOfRange
    }

    public struct Grant: Sendable, Equatable, Codable {
        public let user: String
        public let item: String
        public let granted: Int
        public let quantity: Int
        public let operation: String
        public let grantedAt: Date
    }

    public struct KnownUser: Sendable, Equatable, Codable {
        public let user: String
        public let bagItems: Int
        public let tables: Int
    }

    public static let quantityRange = 1...1_000

    private let database: IronroadDatabase

    public init(database: IronroadDatabase) {
        self.database = database
    }

    /// `grant-item`: a database that is already there. A mistyped path must
    /// not end in "granted", with the item in a new, empty database.
    public init(databasePath: String) throws {
        self.init(database: try IronroadDatabase.existing(path: databasePath, readOnly: false))
    }

    /// Once there are accounts, only a player who has one can be given an item:
    /// a mistyped id must not end in "granted", in a bag that nobody can open
    /// and `knownUsers` does not show.
    public func grant(item: ItemID, quantity: Int, operationID: String, at date: Date, for user: UserID) throws -> Grant {
        guard ItemCatalog.item(item) != nil else {
            throw GrantError.unknownItem(suggestions: Self.closeMatches(to: item.rawValue))
        }
        guard Self.quantityRange.contains(quantity) else { throw GrantError.quantityOutOfRange }
        return try database.writer.write { db in
            let players = try Self.players(db)
            guard players.isEmpty || players.contains(user.rawValue) else { throw GrantError.unknownUser }
            try bagAdjust(db, item: item, by: quantity, at: date, for: user)
            try db.execute(
                sql: """
                    INSERT INTO operator_item_grant (user_id, item_id, quantity, operation_id, granted_at)
                    VALUES (?, ?, ?, ?, ?)
                    """,
                arguments: [user.rawValue, item.rawValue, quantity, operationID, date.timeIntervalSince1970]
            )
            let held = try Int.fetchOne(
                db, sql: "SELECT quantity FROM bag_item WHERE user_id = ? AND item_id = ?",
                arguments: [user.rawValue, item.rawValue]) ?? 0
            return Grant(user: user.rawValue, item: item.rawValue, granted: quantity, quantity: held,
                         operation: operationID, grantedAt: date)
        }
    }

    /// Every player in `account`, and how many tables hold rows of theirs. In
    /// a database that no server with accounts has started on yet there are no
    /// players to read, so it is everyone who owns a row anywhere.
    public func knownUsers() throws -> [KnownUser] {
        try database.writer.read { db in
            let tables = try String.fetchAll(
                db, sql: "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name")
            var tableCounts: [String: Int] = [:]
            for table in tables where try db.columns(in: table).contains(where: { $0.name == "user_id" }) {
                let quoted = table.quotedDatabaseIdentifier
                for user in try String.fetchAll(db, sql: "SELECT DISTINCT user_id FROM \(quoted) WHERE user_id IS NOT NULL") {
                    tableCounts[user, default: 0] += 1
                }
            }
            let players = try Self.players(db)
            return try (players.isEmpty ? Array(tableCounts.keys) : players).sorted().map { user in
                let bagItems = try Int.fetchOne(
                    db, sql: "SELECT COUNT(*) FROM bag_item WHERE user_id = ? AND quantity > 0", arguments: [user]) ?? 0
                return KnownUser(user: user, bagItems: bagItems, tables: tableCounts[user] ?? 0)
            }
        }
    }

    /// Nobody, in a database that no server with accounts has started on yet.
    private static func players(_ db: Database) throws -> [String] {
        try db.tableExists("account") ? String.fetchAll(db, sql: "SELECT user_id FROM account") : []
    }

    /// `list-users`, which only looks: it refuses a database that is not there
    /// and reads an older one without migrating it.
    public static func knownUsers(databasePath: String) throws -> [KnownUser] {
        try SQLiteOperatorItemGrantStore(database: IronroadDatabase.existing(path: databasePath, readOnly: true)).knownUsers()
    }

    /// Catalogue ids containing the typed text, or else the nearest few by
    /// edit distance, so a typo such as `lamp_lessor` names `lamp_lesser`.
    public static func closeMatches(to typed: String, limit: Int = 5) -> [ItemID] {
        let needle = typed.lowercased()
        let ids = ItemCatalog.all.map(\.id)
        let containing = ids.filter { $0.rawValue.contains(needle) || needle.contains($0.rawValue) }
        if !needle.isEmpty, !containing.isEmpty { return Array(containing.prefix(limit)) }
        let tolerance = max(3, needle.count / 3)
        let scored: [(id: ItemID, distance: Int)] = ids.map { (id: $0, distance: editDistance(needle, $0.rawValue)) }
        let near = scored.filter { $0.distance <= tolerance }.sorted { lhs, rhs in
            lhs.distance == rhs.distance ? lhs.id.rawValue < rhs.id.rawValue : lhs.distance < rhs.distance
        }
        return near.prefix(limit).map(\.id)
    }

    private static func editDistance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        guard !a.isEmpty else { return b.count }
        guard !b.isEmpty else { return a.count }
        var previous = Array(0...b.count)
        for i in 1...a.count {
            var current = [i] + Array(repeating: 0, count: b.count)
            for j in 1...b.count {
                current[j] = min(previous[j] + 1, current[j - 1] + 1,
                                 previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            previous = current
        }
        return previous[b.count]
    }
}
