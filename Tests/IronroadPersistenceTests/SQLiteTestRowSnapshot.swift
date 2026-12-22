import Foundation
import GRDB

/// An owned value snapshot for assertions after an async database read.
/// GRDB Row is deliberately non-Sendable; each DatabaseValue owns its scalar,
/// text or blob storage. Preserve column order and all values for exact equality.
struct SQLiteTestRowSnapshot: Equatable, Sendable {
    private struct Column: Equatable, Sendable {
        let name: String
        let value: DatabaseValue
    }

    private let columns: [Column]

    private init(_ row: Row) {
        columns = row.map { Column(name: $0.0, value: $0.1) }
    }

    subscript<Value: DatabaseValueConvertible>(_ name: String) -> Value {
        guard let column = columns.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }),
              let value = Value.fromDatabaseValue(column.value) else {
            preconditionFailure("Missing or invalid database test column: \(name)")
        }
        return value
    }

    /// A nullable column: nil for SQL NULL only. A missing column, or a
    /// non-NULL value that will not convert to `Value`, is a precondition
    /// failure exactly as with the strict subscript above, so a test that
    /// asserts `completed_at` is still NULL cannot be satisfied by invalid
    /// non-NULL text (review finding, 15 September).
    func optional<Value: DatabaseValueConvertible>(_ name: String) -> Value? {
        guard let column = columns.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else {
            preconditionFailure("Missing database test column: \(name)")
        }
        if column.value.isNull { return nil }
        guard let value = Value.fromDatabaseValue(column.value) else {
            preconditionFailure("Invalid database test column: \(name)")
        }
        return value
    }

    static func fetchAll(_ db: Database, sql: String,
                         arguments: StatementArguments = StatementArguments()) throws -> [Self] {
        try Row.fetchAll(db, sql: sql, arguments: arguments).map(Self.init)
    }

    static func fetchOne(_ db: Database, sql: String,
                         arguments: StatementArguments = StatementArguments()) throws -> Self? {
        try Row.fetchOne(db, sql: sql, arguments: arguments).map(Self.init)
    }

    /// Every row of every table, by table, for asserting that a call wrote
    /// nothing at all.
    static func fetchEveryTable(_ db: Database) throws -> [String: [Self]] {
        let tables = try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table'")
        return try Dictionary(uniqueKeysWithValues: tables.map { table in
            (table, try fetchAll(db, sql: "SELECT * FROM \"\(table)\""))
        })
    }
}
