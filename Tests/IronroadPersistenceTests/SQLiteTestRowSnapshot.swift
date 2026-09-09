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

    static func fetchAll(_ db: Database, sql: String,
                         arguments: StatementArguments = StatementArguments()) throws -> [Self] {
        try Row.fetchAll(db, sql: sql, arguments: arguments).map(Self.init)
    }

    static func fetchOne(_ db: Database, sql: String,
                         arguments: StatementArguments = StatementArguments()) throws -> Self? {
        try Row.fetchOne(db, sql: sql, arguments: arguments).map(Self.init)
    }
}
