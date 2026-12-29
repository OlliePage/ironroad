import Foundation
import GRDB
import Testing

@testable import IronroadPersistence

/// Holds `AccountTableManifest` to the real schema. **This suite is meant to
/// fail when a migration adds a table, or a column to a shared or special
/// one.** Its message says what to write: a table missing from the manifest
/// would be left out of an account's export and left behind by its erase.
@Suite("Account table manifest")
struct AccountTableManifestTests {
    /// The problems in a freshly migrated database after `change`.
    private func problems(after change: (Database) throws -> Void = { _ in }) throws -> [String] {
        try IronroadDatabase.inMemory().writer.write { db in
            try change(db)
            return try AccountTableManifest.problems(in: db)
        }
    }

    private func accountColumns() throws -> [(table: String, name: String)] {
        try IronroadDatabase.inMemory().writer.read { db in
            var columns: [(table: String, name: String)] = []
            for table in AccountTableManifest.accountTables {
                columns += try db.columns(in: table).map { (table, $0.name) }
            }
            return columns
        }
    }

    @Test("Every table a fresh database has is classified, and every classified table exists")
    func freshSchemaIsClassified() throws {
        let found = try problems()
        #expect(found.isEmpty, "\(found.joined(separator: "\n"))")
        // Guards the check itself: an empty manifest reading an empty schema
        // would agree with itself.
        #expect(AccountTableManifest.accountTables.count > 100)
    }

    @Test("A new table is refused with the exact lines to choose from")
    func newTable() throws {
        let found = try problems { db in
            try db.execute(sql: "CREATE TABLE pet_name (user_id TEXT NOT NULL, name TEXT NOT NULL)")
        }
        let message = try #require(found.first)
        #expect(found.count == 1)
        #expect(message.contains("pet_name"))
        #expect(message.contains("game/sources/IronroadPersistence/AccountTableManifest.swift"))
        #expect(message.contains(#".account("pet_name")"#))
        #expect(message.contains(#".shared("pet_name", "#))
        #expect(message.contains(#".special("pet_name", "#))
        #expect(message.contains(#"columns: ["user_id", "name"]"#))
        #expect(message.contains("redactions"))
    }

    @Test("A listed table the schema no longer has is refused by name")
    func missingTable() throws {
        let found = try problems { db in try db.execute(sql: "DROP TABLE lamp_spend") }
        #expect(found.count == 1)
        #expect(found.first?.contains("lamp_spend") == true)
        #expect(found.first?.contains("Remove its line") == true)
    }

    @Test("An account table must have a user_id that is always set", arguments: [
        "CREATE TABLE lamp_spend (request_id TEXT)",
        "CREATE TABLE lamp_spend (request_id TEXT, user_id TEXT)"
    ])
    func accountTableWithoutUser(sql: String) throws {
        let found = try problems { db in
            try db.execute(sql: "DROP TABLE lamp_spend")
            try db.execute(sql: sql)
        }
        #expect(found.count == 1)
        #expect(found.first?.contains("lamp_spend") == true)
        #expect(found.first?.contains("user_id TEXT NOT NULL") == true)
    }

    @Test("A table listed as shared or special cannot hold a user_id unnoticed", arguments: ["content_version", "exercise_template"])
    func sharedTableWithUser(table: String) throws {
        let found = try problems { db in
            try db.execute(sql: "ALTER TABLE \(table) ADD COLUMN user_id TEXT NOT NULL DEFAULT 'owner'")
        }
        #expect(found.count == 1)
        #expect(found.first?.contains(#".account("\#(table)")"#) == true)
    }

    /// `user_id` is not the only name a column about a player can have.
    @Test("A new column on a table listed as shared or special is refused by name", arguments: [
        ("exercise_template", "typed_by"), ("bonus_weekend_schedule", "chosen_by_player"),
        ("content_version", "published_by_email")
    ])
    func newColumnOnASharedTable(table: String, column: String) throws {
        let found = try problems { db in try db.execute(sql: "ALTER TABLE \(table) ADD COLUMN \(column) TEXT") }
        #expect(found.count == 1)
        #expect(found.first?.contains("\(table).\(column)") == true)
        #expect(found.first?.contains("game/sources/IronroadPersistence/AccountTableManifest.swift") == true)
    }

    @Test("A listed column that a shared or special table no longer has is refused")
    func missingColumnOnASharedTable() throws {
        let found = try problems { db in try db.execute(sql: "ALTER TABLE bonus_weekend_schedule DROP COLUMN year") }
        #expect(found.count == 1)
        #expect(found.first?.contains("bonus_weekend_schedule.year") == true)
    }

    /// Whichever wrong line it starts from, the advice has to lead to the one
    /// that is accepted.
    @Test("A table where only some rows are an account's is special, and says what an erase does with them")
    func mixedTable() throws {
        func problems(_ line: AccountTableManifest.Table) throws -> [String] {
            try IronroadDatabase.inMemory().writer.write { db in
                try db.execute(sql: "CREATE TABLE road_song (id TEXT PRIMARY KEY, user_id TEXT)")
                return try AccountTableManifest.problems(in: db, tables: AccountTableManifest.tables + [line])
            }
        }
        let text = "Songs for the road, some asked for by a player. An erase deletes the ones with the account's user_id."
        #expect(try problems(.special("road_song", text, columns: ["id", "user_id"])) == [])
        for wrong: AccountTableManifest.Table in [
            .account("road_song"),
            .shared("road_song", text, columns: ["id", "user_id"]),
            .special("road_song", text, columns: ["id"]),
            .special("road_song", "Songs for the road.", columns: ["id", "user_id"])
        ] {
            let found = try problems(wrong)
            #expect(found.count == 1)
            #expect(found.first?.contains(".special") == true, "\(found)")
            #expect(found.first?.contains(#".account("road_song")"#) == false, "\(found)")
        }
    }

    /// A renamed credential column would otherwise go into the export in full.
    @Test("A redacted column that has been renamed is refused")
    func renamedRedactedColumn() throws {
        let found = try problems { db in
            try db.execute(sql: "ALTER TABLE xp_forecast_library RENAME COLUMN connection TO link")
        }
        #expect(found.count == 1)
        #expect(found.first?.contains("xp_forecast_library.connection") == true)
    }

    @Test("A renamed exercise id column is refused")
    func renamedReferenceColumn() throws {
        let found = try problems { db in
            try db.execute(sql: "ALTER TABLE rolling_best RENAME COLUMN exercise_id TO lift")
        }
        #expect(found.count == 1)
        #expect(found.first?.contains("rolling_best.exercise_id") == true)
    }

    /// An old snapshot, say. Naming every table it lacks would bury the reason.
    @Test("A database this build has not migrated yet is refused in one line, naming the first migration it lacks")
    func olderDatabase() throws {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue, upTo: "v18-shop-transaction")
        let found = try queue.read { try AccountTableManifest.problems(in: $0) }
        #expect(found.count == 1)
        #expect(found.first?.contains("v19-workout-reconciliation") == true)
    }

    /// An older build cannot know what a newer migration added, a credential
    /// column on a table it already lists included.
    @Test("A database migrated by a newer build is refused")
    func newerDatabase() throws {
        let found = try problems { db in
            try db.execute(sql: "INSERT INTO grdb_migrations (identifier) VALUES ('v999-later')")
        }
        #expect(found.count == 1)
        #expect(found.first?.contains("newer build") == true)
    }

    @Test("Foreign keys that go round in a circle are refused, because no deletion order exists")
    func circularForeignKeys() throws {
        let found = try problems { db in
            try db.execute(sql: "DROP TABLE lamp_spend")
            try db.execute(sql: "DROP TABLE decay_pause")
            try db.execute(sql: "CREATE TABLE lamp_spend (id INTEGER PRIMARY KEY, user_id TEXT NOT NULL, pause INTEGER REFERENCES decay_pause(id))")
            try db.execute(sql: "CREATE TABLE decay_pause (id INTEGER PRIMARY KEY, user_id TEXT NOT NULL, spend INTEGER REFERENCES lamp_spend(id))")
        }
        #expect(found.count == 1)
        #expect(found.first?.contains("decay_pause, lamp_spend") == true)
    }

    @Test("Each table is listed once, in order, and every one that is not an account's says why")
    func listIsWellFormed() {
        let names = AccountTableManifest.tables.map(\.name)
        #expect(!names.isEmpty)
        #expect(names == Set(names).sorted(), "Keep the list alphabetical with one line per table")
        for table in AccountTableManifest.tables {
            #expect((table.holding == .account) == table.reason.isEmpty, "\(table.name)")
            #expect((table.holding == .account) == table.columns.isEmpty, "\(table.name)")
        }
        #expect(AccountTableManifest.redactions.allSatisfy { !$0.reason.isEmpty })
    }

    /// Reads every column of every account table, so a credential added to a
    /// table that is already listed cannot slip into an export. The second
    /// list is the ones that only sound like a credential.
    @Test("Every column that sounds like a credential is redacted or was checked by hand")
    func credentialColumns() throws {
        let checked: Set<String> = [
            // Names of what caused a row, or of an operation: never presented by a client to prove anything.
            "activity_revision.cause_key", "correction_event.cause_key", "workout_revision_application.cause_key",
            "energy_history_adjustment.operation_key", "recovery_energy_check.operation_key",
            "recovery_energy_debit_revision.operation_key",
            // The seed a reward roll is drawn from, a digest of what is worn, and a picture's name.
            "activity_settlement.seed_key", "equipment_discovery_action.expected_equipment_state_token",
            "game_event_presentation.icon_token",
            // When a shared key last worked.
            "account.shared_keys_used_at"
        ]
        let redacted = Set(AccountTableManifest.redactions.map { "\($0.table).\($0.column)" })
        let found = try accountColumns().filter { soundsLikeACredential($0.name) }.map { "\($0.table).\($0.name)" }

        #expect(!found.isEmpty)
        #expect(checked.isDisjoint(with: redacted))
        let unseen = Set(found).subtracting(checked).subtracting(redacted).sorted()
        #expect(unseen.isEmpty, """
            These columns sound like credentials: \(unseen.joined(separator: ", ")). If one holds a credential, or \
            something made from one, add it to `redactions` in game/sources/IronroadPersistence/AccountTableManifest.swift. \
            If not, add it to `checked` in this test.
            """)
    }

    private func soundsLikeACredential(_ name: String) -> Bool {
        ["token", "secret", "password", "credential", "challenge", "connection", "key", "auth", "nonce", "signature", "hash",
         "cookie", "session_id", "sessionid"].contains { name.lowercased().contains($0) }
    }

    /// A credential can also sit inside a stored document, where the name of
    /// its column gives nothing away.
    @Test("Every key inside a stored document that sounds like a credential was checked by hand")
    func credentialKeysInDocuments() async throws {
        let checked: Set<String> = [
            // A picture's name.
            "iconToken",
            // The forecast library's redacted fingerprint again. An export holds
            // a redacted value back wherever its own row repeats it.
            "connection"
        ]
        let found = try await AccountDataFixture.inFolder { folder in
            let database = try IronroadDatabase(path: try await AccountDataFixture.copy(in: folder))
            return try await database.writer.read { db in
                var keys: Set<String> = []
                for table in AccountTableManifest.accountTables {
                    for row in try Row.fetchAll(db, sql: "SELECT * FROM \(table.quotedDatabaseIdentifier)") {
                        for case .string(let text) in row.databaseValues.map(\.storage) {
                            keys.formUnion((try? ExactJSON(Data(text.utf8)))?.keys ?? [])
                        }
                    }
                }
                return keys
            }
        }.filter(soundsLikeACredential)
        #expect(Set(found) == checked, """
            If a new key holds a credential, or something made from one, an export must hold it back. If not, add it to \
            `checked` in this test.
            """)
    }

    @Test("Every column that holds an exercise id counts as using that exercise")
    func exerciseReferenceColumns() throws {
        let found = try accountColumns().filter { $0.name.contains("template_id") || $0.name.contains("exercise_id") }
            .map { "\($0.table).\($0.name)" }
        let listed = AccountTableManifest.exerciseReferences.map { "\($0.table).\($0.column)" }
        #expect(!found.isEmpty)
        #expect(Set(found) == Set(listed), """
            Keep `exerciseReferences` in game/sources/IronroadPersistence/AccountTableManifest.swift equal to these columns: \
            it decides which custom exercises an account exports and which ones its erase may remove.
            """)
    }

    @Test("The deletion order puts every table before the ones it points at")
    func deletionOrder() throws {
        try IronroadDatabase.inMemory().writer.read { db in
            let order = try AccountTableManifest.deletionOrder(in: db)
            #expect(order.sorted() == AccountTableManifest.accountTables.sorted())
            let position = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
            var checked = 0
            for table in order {
                for parent in try db.foreignKeys(on: table).map(\.destinationTable) where position[parent] != nil && parent != table {
                    #expect(position[table]! < position[parent]!, "\(table) points at \(parent)")
                    checked += 1
                }
            }
            #expect(checked > 20, "The schema's foreign keys were not read")
        }
    }
}
