import Foundation
import GRDB
import IronroadCore
import Testing

@testable import IronroadPersistence

@Suite("Account export")
struct SQLiteAccountExportTests {
    private typealias Fixture = AccountDataFixture
    private static let at = Date(timeIntervalSince1970: 1_800_000_000)

    /// Exports `user` from a copy of the two accounts and hands over the
    /// document, the database and the file.
    private func export<T>(
        _ user: UserID, changing change: @Sendable (Database) throws -> Void = { _ in },
        _ check: (ExactJSON, IronroadDatabase, URL) async throws -> T
    ) async throws -> T {
        try await Fixture.inFolder { folder in
            let database = try IronroadDatabase(path: try await Fixture.copy(in: folder))
            try await database.writer.write { db in
                try db.execute(sql: "PRAGMA ignore_check_constraints = ON")
                try change(db)
            }
            let file = folder.appendingPathComponent("export.json")
            _ = try SQLiteAccountExport(database: database).write(for: user, to: file.path, at: Self.at)
            let data = try Data(contentsOf: file)
            // A second, strict reader: the file has to be ordinary JSON.
            _ = try JSONSerialization.jsonObject(with: data)
            return try await check(try ExactJSON(data), database, file)
        }
    }

    /// An exported row, undone back to what the database holds and spelt the
    /// way the fixture spells a database row.
    private func spelling(_ row: ExactJSON) throws -> String {
        try row.pairs.map { column, value in
            switch value {
            case .null: return Fixture.spelling(column, .null)
            case .integer(let number): return Fixture.spelling(column, .int64(number))
            case .real(let number): return Fixture.spelling(column, .double(number))
            case .text(let text): return Fixture.spelling(column, .string(text))
            case .object:
                let text = value["value"]?.string ?? ""
                switch value["encoding"]?.string {
                case "base64": return Fixture.spelling(column, .blob(try #require(Data(base64Encoded: text))))
                case "int64": return Fixture.spelling(column, .int64(try #require(Int64(text))))
                case "real": return Fixture.spelling(column, .double(text == "Infinity" ? .infinity : -.infinity))
                case "redacted": return "\(column)=redacted"
                default: throw ExactJSON.Malformed(at: 0)
                }
            case .bool, .array: throw ExactJSON.Malformed(at: 0)
            }
        }.joined(separator: " | ")
    }

    private func exportedRows(_ document: ExactJSON) throws -> [String: [String]] {
        try Dictionary(uniqueKeysWithValues: (document["tables"]?.pairs ?? []).map { table, rows in
            (table, try rows.items.map(spelling).sorted())
        })
    }

    /// The account's rows with every credential that is set replaced, which is
    /// all an export may change.
    private func storedRows(of user: UserID, in database: IronroadDatabase) throws -> [String: [String]] {
        try database.writer.read { db in
            try Dictionary(uniqueKeysWithValues: AccountTableManifest.accountTables.map { table in
                let hidden = Set(AccountTableManifest.redactions.filter { $0.table == table }.map(\.column))
                let rows = try Row.fetchAll(db, sql: "SELECT * FROM \(table.quotedDatabaseIdentifier) WHERE user_id = ?",
                                            arguments: [user.rawValue])
                return (table, rows.map { row in
                    let credentials = row.filter { hidden.contains($0.0) }.compactMap { String.fromDatabaseValue($0.1) }
                    return row.map { column, value in
                        if hidden.contains(column), !value.isNull { return "\(column)=redacted" }
                        return credentials.reduce(Fixture.spelling(column, value.storage)) {
                            $0.replacingOccurrences(of: $1, with: "redacted")
                        }
                    }.joined(separator: " | ")
                }.sorted())
            })
        }
    }

    @Test("The two accounts between them have a row in every account table, nearly all written by the stores")
    func fixtureCoversEveryTable() async throws {
        let empty = try await Fixture.tablesLeftEmptyByPlaying()
        #expect(Fixture.notPlayed.isSubset(of: empty), "Update `notPlayed`: playing now fills some of it")
        #expect(AccountTableManifest.accountTables.count - empty.count >= 100, "Playing fills fewer tables than it did: \(empty)")
        try await Fixture.inFolder { folder in
            let database = try IronroadDatabase(path: try await Fixture.copy(in: folder))
            for user in Fixture.users {
                let missing = try Fixture.rows(of: user, in: database).filter(\.value.isEmpty).keys.sorted()
                #expect(missing.isEmpty, "\(user) has no row in \(missing)")
            }
        }
    }

    @Test("An export holds every row the account has, exactly as stored, and nobody else's", arguments: Fixture.users)
    func everyRow(user: UserID) async throws {
        try await export(user) { document, database, _ in
            let exported = try exportedRows(document)
            let stored = try storedRows(of: user, in: database)
            #expect(exported.keys.sorted() == AccountTableManifest.accountTables.sorted())
            for table in AccountTableManifest.accountTables {
                #expect(exported[table] == stored[table], "\(table)")
                #expect(document["counts"]?[table]?.int == stored[table]?.count, "\(table)")
            }
        }
    }

    @Test("The document says what it is, whose, when, and which migration the database had reached")
    func header() async throws {
        try await export(Fixture.friend) { document, _, _ in
            #expect(document["format"]?.string == "ironroad-account-export")
            #expect(document["formatVersion"]?.int == 1)
            #expect(document["user"]?.string == "friend")
            #expect(document["exportedAt"]?.string == "2027-01-15T08:00:00Z")
            #expect(document["lastMigration"]?.string == IronroadDatabase.registeredMigrationIdentifiers.last)
            // Someone reading the file learns what else exists about them, and
            // is not told what only an operator can do about it.
            let left = document["notIncluded"]
            #expect(left?["tables"]?["content_version"]?.string?.isEmpty == false)
            let elsewhere = left?["elsewhere"]?.items.compactMap(\.string) ?? []
            #expect(elsewhere == AccountTableManifest.outOfReach)
            for order in ["erase", "delete", "revoke"] { #expect(!elsewhere.contains { $0.contains(order) }, "\(order)") }
        }
    }

    @Test("An empty table is written as empty, so a reader can tell it from one that was missed")
    func emptyTable() async throws {
        try await export(Fixture.friend, changing: { db in
            try db.execute(sql: "DELETE FROM lamp_spend WHERE user_id = 'friend'")
        }) { document, _, _ in
            #expect(document["counts"]?["lamp_spend"]?.int == 0)
            guard case .array(let rows) = document["tables"]?["lamp_spend"] else { Issue.record("lamp_spend is missing"); return }
            #expect(rows.isEmpty)
        }
    }

    @Test("Credentials are never written, and the document lists each column it held back", arguments: Fixture.users)
    func credentials(user: UserID) async throws {
        try await export(user) { document, database, file in
            let text = try String(contentsOf: file, encoding: .utf8)
            var secrets = try await database.writer.read { db in
                try AccountTableManifest.redactions.flatMap { redaction in
                    try Row.fetchAll(db, sql: "SELECT \(redaction.column) FROM \(redaction.table) WHERE \(redaction.column) IS NOT NULL")
                        .compactMap { String.fromDatabaseValue($0[0]) }
                }
            }
            #expect(secrets.contains(Fixture.hevyKeyFingerprint(user)))
            #expect(secrets.count >= 8, "Both accounts should have a fingerprint, challenges and a push token")
            let token = Fixture.token(user)
            secrets += [token.base64EncodedString(), token.map { String(format: "%02x", $0) }.joined(), "push-token-of"]
            for secret in secrets { #expect(!text.contains(secret), "The export prints \(secret)") }

            let listed = (document["redactions"]?.items ?? []).map { [$0["table"]?.string, $0["column"]?.string, $0["reason"]?.string] }
            #expect(listed == AccountTableManifest.redactions.map { [$0.table, $0.column, $0.reason] })
            #expect(!listed.isEmpty)
        }
    }

    /// Everything SQLite can store in a cell, in the columns that will take it.
    @Test("Whole numbers, fractions, text and blobs come back as the same type and the same value")
    func oddValues() async throws {
        let numbers: [DatabaseValue] = [
            Int64.max.databaseValue, Int64.min.databaseValue, Int64(9_007_199_254_740_991).databaseValue,
            Int64(9_007_199_254_740_992).databaseValue, Int64(-9_007_199_254_740_993).databaseValue, 0.databaseValue,
            1.5.databaseValue
        ]
        let reals: [Double] = [1, -0.0, 0.1, 1 / 3, 1e16, .leastNonzeroMagnitude, .greatestFiniteMagnitude, .infinity, -.infinity]
        let texts = ["", "plain", "\"quoted\" \\ back\\slash / slash", "line\nline\r\ttab \u{1} \u{1f} \u{7f}",
                     "\u{2028}\u{2029} caf\u{e9} cafe\u{301} \u{1f3cb}\u{fe0f}", #"{"encoding":"base64","value":"AA=="}"#, "null", "1.0"]
        let blobs = [Data(), Data([0, 1, 2, 0xff]), Data("text".utf8)]
        try await export(Fixture.friend, changing: { db in
            func insert(_ item: DatabaseValue, _ quantity: DatabaseValue, _ granted: Double) throws {
                try db.execute(sql: """
                    INSERT INTO operator_item_grant (user_id, item_id, quantity, operation_id, granted_at)
                    VALUES ('friend', ?, ?, 'odd', ?)
                    """, arguments: [item, quantity, granted])
            }
            for number in numbers { try insert("number".databaseValue, number, 0) }
            for real in reals { try insert("real".databaseValue, 1.databaseValue, real) }
            for text in texts { try insert(text.databaseValue, 1.databaseValue, 0) }
            for blob in blobs { try insert(blob.databaseValue, 1.databaseValue, 0) }
        }) { document, database, _ in
            let exported = try exportedRows(document)["operator_item_grant"]
            #expect(try exported == storedRows(of: Fixture.friend, in: database)["operator_item_grant"])
            #expect((exported?.count ?? 0) >= numbers.count + reals.count + texts.count + blobs.count)
            // What an ordinary JSON reader would round or refuse is spelt out:
            // four whole numbers beyond 2^53, two infinities and the blobs.
            let spelt = (document["tables"]?["operator_item_grant"]?.items ?? [])
                .flatMap { $0.pairs.compactMap { $0.value["encoding"]?.string } }
            #expect(spelt.sorted() == ["base64", "base64", "base64", "int64", "int64", "int64", "int64", "real", "real"])
        }
    }

    @Test("Only the custom exercises the account's own rows use are copied, without saying whose they are")
    func customExercises() async throws {
        for (user, expected) in [(UserID.owner, ["custom-both", "custom-owner"]),
                                 (Fixture.friend, ["custom-both", "custom-friend", "unmarked-friend"])] {
            try await export(user) { document, _, _ in
                let customs = document["customExercises"]
                #expect(customs?["rows"]?.items.compactMap { $0["id"]?.string } == expected)
                #expect(customs?["rows"]?.items.first?["title"]?.string == "Typed by both")
                #expect(customs?["note"]?.string?.contains("does not record who") == true)
            }
        }
    }

    @Test("An unknown account is refused and no file is made")
    func unknownUser() async throws {
        try await Fixture.inFolder { folder in
            let database = try IronroadDatabase(path: try await Fixture.copy(in: folder))
            let file = folder.appendingPathComponent("export.json")
            #expect(throws: SQLiteAccountExport.ExportError.unknownUser("freind")) {
                try SQLiteAccountExport(database: database).write(for: UserID("freind"), to: file.path, at: Self.at)
            }
            #expect(!FileManager.default.fileExists(atPath: file.path))
        }
    }

    @Test("Nothing already at the path is overwritten, a link that leads nowhere included")
    func existingFile() async throws {
        try await Fixture.inFolder { folder in
            let export = SQLiteAccountExport(database: try IronroadDatabase(path: try await Fixture.copy(in: folder)))
            let file = folder.appendingPathComponent("precious.json")
            try Data("precious".utf8).write(to: file)
            let link = folder.appendingPathComponent("link.json")
            let target = folder.appendingPathComponent("target.json")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
            for path in [file.path, link.path, folder.path] {
                #expect(throws: SQLiteAccountExport.ExportError.fileExists(path)) {
                    try export.write(for: .owner, to: path, at: Self.at)
                }
            }
            #expect(try String(contentsOf: file, encoding: .utf8) == "precious")
            #expect(!FileManager.default.fileExists(atPath: target.path))
        }
    }

    @Test("Only the file's owner can read it")
    func permissions() async throws {
        try await export(.owner) { _, _, file in
            let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber
            #expect(mode?.intValue == 0o600)
        }
    }

    @Test("An export that fails part way leaves no half-written file")
    func partialFile() async throws {
        struct Stopped: Error {}
        try await Fixture.inFolder { folder in
            let database = try IronroadDatabase(path: try await Fixture.copy(in: folder))
            let file = folder.appendingPathComponent("export.json")
            let export = SQLiteAccountExport(database: database, beforeTable: { table in
                if table == "fight" { throw Stopped() }
            })
            #expect(throws: Stopped.self) { try export.write(for: .owner, to: file.path, at: Self.at) }
            #expect(!FileManager.default.fileExists(atPath: file.path))
        }
    }

    /// The server keeps writing while an operator exports. The rows and the
    /// counts must describe one moment.
    @Test("A row the server writes during an export is in neither the rows nor the counts")
    func oneSnapshot() async throws {
        try await Fixture.inFolder { folder in
            let path = try await Fixture.copy(in: folder)
            let server = try IronroadDatabase(path: path)
            let before = try Fixture.rows(of: .owner, in: server)
            let reader = try IronroadDatabase.existing(path: path, readOnly: true)
            let export = SQLiteAccountExport(database: reader, beforeTable: { table in
                guard table == "activity" else { return }
                try server.writer.write { db in
                    try db.execute(sql: """
                        INSERT INTO operator_item_grant (user_id, item_id, quantity, operation_id, granted_at)
                        VALUES ('owner', 'late', 1, 'late', 0)
                        """)
                }
            })
            let file = folder.appendingPathComponent("export.json")
            let summary = try export.write(for: .owner, to: file.path, at: Self.at)
            let document = try ExactJSON(Data(contentsOf: file))
            #expect(try Fixture.rows(of: .owner, in: server)["operator_item_grant"]?.count == before["operator_item_grant"]!.count + 1)
            #expect(try exportedRows(document)["operator_item_grant"] == before["operator_item_grant"])
            #expect(document["counts"]?["operator_item_grant"]?.int == before["operator_item_grant"]?.count)
            #expect(summary.rowsByTable["operator_item_grant"] == before["operator_item_grant"]?.count)
        }
    }

    @Test("The summary counts what was written, and its text never prints a row")
    func summary() async throws {
        try await Fixture.inFolder { folder in
            let database = try IronroadDatabase(path: try await Fixture.copy(in: folder))
            let file = folder.appendingPathComponent("export.json")
            let summary = try SQLiteAccountExport(database: database).write(for: Fixture.friend, to: file.path, at: Self.at)
            let stored = try Fixture.rows(of: Fixture.friend, in: database).mapValues(\.count)
            #expect(summary.rowsByTable == stored)
            #expect(summary.customExercises == 3)
            let text = SQLiteAccountExport.text(summary, user: Fixture.friend, path: file.path)
            #expect(text.contains("Exported friend to \(file.path)."))
            #expect(text.contains("Rows: \(stored.values.reduce(0, +)). Custom exercises: 3."))
            #expect(!text.contains("Typed by"))
        }
    }

    // MARK: Opening the database

    @Test("The tools never create a database, so a mistyped path cannot look like an empty account")
    func missingDatabase() async throws {
        try await Fixture.inFolder { folder in
            let path = folder.appendingPathComponent("mistyped.sqlite").path
            for readOnly in [true, false] {
                #expect(throws: IronroadDatabase.OpenError.notFound(path)) {
                    try IronroadDatabase.existing(path: path, readOnly: readOnly)
                }
            }
            let made = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            #expect(made.isEmpty)
        }
    }

    @Test("An older database is left as it is and refused, not migrated on the way in", arguments: [true, false])
    func olderDatabase(readOnly: Bool) async throws {
        try await Fixture.inFolder { folder in
            let path = folder.appendingPathComponent("old.sqlite").path
            let old = try DatabaseQueue(path: path)
            try IronroadDatabase.migrator.migrate(old, upTo: "v18-shop-transaction")
            try old.close()
            let before = try Data(contentsOf: URL(fileURLWithPath: path))
            let database = try IronroadDatabase.existing(path: path, readOnly: readOnly)
            let file = folder.appendingPathComponent("export.json")
            do {
                _ = try SQLiteAccountExport(database: database).write(for: .owner, to: file.path, at: Self.at)
                Issue.record("An older schema must be refused")
            } catch let SQLiteAccountExport.ExportError.schemaMismatch(problems) {
                #expect(problems.first?.contains("v19-workout-reconciliation") == true)
            }
            try database.writer.close()
            #expect(try Data(contentsOf: URL(fileURLWithPath: path)) == before)
            #expect(!FileManager.default.fileExists(atPath: file.path))
        }
    }

    /// With the server stopped there is no `-wal` or `-shm` beside the file,
    /// and a read-only connection has to manage without them.
    @Test("A read-only connection exports a database no server has open")
    func serverStopped() async throws {
        try await Fixture.inFolder { folder in
            let path = try await Fixture.copy(in: folder)
            let before = try Data(contentsOf: URL(fileURLWithPath: path))
            let database = try IronroadDatabase.existing(path: path, readOnly: true)
            #expect(throws: DatabaseError.self) {
                try database.writer.write { try $0.execute(sql: "DELETE FROM lamp_spend") }
            }
            let file = folder.appendingPathComponent("export.json")
            _ = try SQLiteAccountExport(database: database).write(for: .owner, to: file.path, at: Self.at)
            #expect(try exportedRows(ExactJSON(Data(contentsOf: file))) == storedRows(of: .owner, in: database))
            try database.writer.close()
            #expect(try Data(contentsOf: URL(fileURLWithPath: path)) == before)
        }
    }
}
