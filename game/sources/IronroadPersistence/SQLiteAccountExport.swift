import Foundation
import GRDB
import IronroadCore

/// `ironroad-server account-export`: everything the database holds about one
/// account, as one JSON file.
///
/// Nothing is left out quietly. Every value keeps the type SQLite gave it,
/// every account table is there even when it is empty, and the document names
/// each credential it holds back and each place it does not cover.
public struct SQLiteAccountExport: Sendable {
    static let format = "ironroad-account-export"
    /// Raise this when a reader of the old shape would misread the new one.
    static let formatVersion = 1

    public enum ExportError: Error, Sendable, Equatable {
        case schemaMismatch([String])
        case unknownUser(String)
        case fileExists(String)
    }

    public struct Summary: Sendable, Equatable {
        /// Every table that can hold an account's rows, those with none
        /// included.
        public let rowsByTable: [String: Int]
        public let customExercises: Int
    }

    private let database: IronroadDatabase
    /// Runs before each table is written, so a test can write to the database
    /// or fail part way through an export.
    private let beforeTable: @Sendable (String) throws -> Void

    public init(database: IronroadDatabase) { self.init(database: database, beforeTable: { _ in }) }

    init(database: IronroadDatabase, beforeTable: @escaping @Sendable (String) throws -> Void) {
        self.database = database
        self.beforeTable = beforeTable
    }

    /// Writes a new file that only its owner can read. Nothing is written over,
    /// and a file that could not be finished is removed.
    public func write(for user: UserID, to path: String, at date: Date) throws -> Summary {
        // One read is one snapshot, so the document describes a single moment
        // however long it takes and whatever a running server writes.
        try database.writer.read { db in
            let problems = try AccountTableManifest.problems(in: db)
            guard problems.isEmpty else { throw ExportError.schemaMismatch(problems) }
            let counts = try AccountTableManifest.rowCounts(for: user, in: db)
            guard counts.values.contains(where: { $0 > 0 }) else { throw ExportError.unknownUser(user.rawValue) }

            let descriptor = open(path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
            guard descriptor >= 0 else {
                if errno == EEXIST { throw ExportError.fileExists(path) }
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
            do {
                let summary = try write(user, counts: counts, at: date, from: db, to: file)
                try file.synchronize()
                return summary
            } catch {
                try? FileManager.default.removeItem(atPath: path)
                throw error
            }
        }
    }

    private func write(_ user: UserID, counts: [String: Int], at date: Date, from db: Database, to file: FileHandle) throws -> Summary {
        let customs = try AccountTableManifest.customExercises(usedBy: .own, user, in: db).sorted()
        let notAccounts = AccountTableManifest.tables.filter { $0.holding != .account }
        let header: [(name: String, value: any Encodable)] = [
            ("format", Self.format),
            ("formatVersion", Self.formatVersion),
            ("user", user.rawValue),
            ("exportedAt", date.formatted(.iso8601)),
            ("lastMigration", try IronroadDatabase.migrator.appliedMigrations(db).last),
            ("values", Self.howToReadValues),
            ("redactions", AccountTableManifest.redactions),
            ("notIncluded", NotIncluded(
                tables: Dictionary(uniqueKeysWithValues: notAccounts.map { ($0.name, $0.reason) }),
                elsewhere: AccountTableManifest.outOfReach)),
            ("counts", counts)
        ]

        // Each row is written as it is read: a long history would not fit in a
        // small server's memory.
        try file.write(contentsOf: Data("{\n".utf8))
        for (name, value) in header { try file.write(contentsOf: Data("\(json(name)): \(json(value)),\n".utf8)) }
        try file.write(contentsOf: Data("""
            "customExercises": {"note": \(json(Self.customExerciseNote)), "rows": [
            """.utf8))
        for (index, id) in customs.enumerated() {
            guard let row = try Row.fetchOne(db, sql: "SELECT * FROM exercise_template WHERE id = ?", arguments: [id]) else { continue }
            try file.write(contentsOf: Data((index == 0 ? "\n" : ",\n").utf8) + json(row, of: "exercise_template"))
        }
        try file.write(contentsOf: Data("\n]},\n\"tables\": {".utf8))
        for (index, table) in try AccountTableManifest.tablesWithUser(in: db).enumerated() {
            try beforeTable(table)
            try file.write(contentsOf: Data("\(index == 0 ? "\n" : ",\n")\(json(table)): [".utf8))
            let key = try db.primaryKey(table).columns.map(\.quotedDatabaseIdentifier).joined(separator: ", ")
            let rows = try Row.fetchCursor(
                db, sql: "SELECT * FROM \(table.quotedDatabaseIdentifier) WHERE user_id = ? ORDER BY \(key)", arguments: [user.rawValue])
            var first = true
            while let row = try rows.next() {
                try file.write(contentsOf: Data((first ? "\n" : ",\n").utf8) + json(row, of: table))
                first = false
            }
            try file.write(contentsOf: Data("\n]".utf8))
        }
        try file.write(contentsOf: Data("\n}\n}\n".utf8))
        return Summary(rowsByTable: counts, customExercises: customs.count)
    }

    // MARK: JSON

    private struct NotIncluded: Encodable {
        let tables: [String: String]
        let elsewhere: [String]
    }

    private static let howToReadValues = """
        Each row is an object of column names and values. A number with a decimal point or an exponent was stored as a REAL, \
        and any other number as an INTEGER. A value that JSON would lose is an object with an `encoding`: base64 is a BLOB; \
        int64 is an INTEGER beyond 9007199254740991 either way, which many readers round; real is an infinite REAL; redacted \
        is a credential that was set but is not shown. Where other text in the same row repeats that credential, the word \
        redacted stands in its place. Times are seconds since 1970 in UTC.
        """

    private static let customExerciseNote = """
        The custom exercises this account's own rows use, from the server's copy of Hevy's exercise list. Somebody typed \
        their names, but the server does not record who, so they may not all be this account's.
        """

    private static let encoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }()

    private func json(_ value: any Encodable) throws -> String {
        String(decoding: try Self.encoder.encode(value), as: UTF8.self)
    }

    private func json(_ row: Row, of table: String) throws -> Data {
        let redacted = Set(AccountTableManifest.redactions.filter { $0.table == table }.map(\.column))
        let credentials = row.filter { redacted.contains($0.0) }.compactMap { String.fromDatabaseValue($0.1) }
        let values = try row.map { column, value in
            if redacted.contains(column), !value.isNull { return try "\(json(column)): \(json(["encoding": "redacted"]))" }
            // The forecast library keeps its fingerprint a second time, inside
            // another column's JSON.
            guard case .string(let text) = value.storage else { return try "\(json(column)): \(json(value))" }
            return try "\(json(column)): \(json(credentials.reduce(text) { $0.replacingOccurrences(of: $1, with: "redacted") }))"
        }
        return Data("{\(values.joined(separator: ", "))}".utf8)
    }

    private func json(_ value: DatabaseValue) throws -> String {
        switch value.storage {
        case .null: "null"
        case .int64(let number) where number.magnitude <= 9_007_199_254_740_991: "\(number)"
        case .int64(let number): try json(["encoding": "int64", "value": "\(number)"])
        // The shortest text that reads back as the same bits. It always has a
        // decimal point or an exponent.
        case .double(let number) where number.isFinite: "\(number)"
        case .double(let number): try json(["encoding": "real", "value": number > 0 ? "Infinity" : "-Infinity"])
        case .string(let text): try json(text)
        case .blob(let data): try json(["encoding": "base64", "value": data.base64EncodedString()])
        }
    }

    // MARK: What the operator reads

    public static func text(_ summary: Summary, user: UserID, path: String) -> String {
        """
        Exported \(user) to \(path).
        Rows: \(summary.rowsByTable.values.reduce(0, +)). Custom exercises: \(summary.customExercises).
        The file lists the credentials it holds back and everything it does not cover.
        It is not encrypted. Move it somewhere safe, then delete it from this machine.
        """
    }
}

extension SQLiteAccountExport.ExportError: CustomStringConvertible {
    public var description: String {
        switch self {
        case .schemaMismatch(let problems): "Nothing was exported.\n" + problems.joined(separator: "\n")
        case .unknownUser(let user): "Nothing was exported: the database holds no rows for \(user). list-users shows every account it holds."
        case .fileExists(let path): "Nothing was exported: \(path) already exists, and an export never replaces a file."
        }
    }
}
