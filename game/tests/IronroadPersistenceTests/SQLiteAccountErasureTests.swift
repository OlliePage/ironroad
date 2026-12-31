import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("Account erase")
struct SQLiteAccountErasureTests {
    private typealias Fixture = AccountDataFixture

    /// A copy of the two accounts, opened the way the command opens it.
    private func onCopy(_ body: (IronroadDatabase, String) async throws -> Void) async throws {
        try await Fixture.inFolder { folder in
            let path = try await Fixture.copy(in: folder)
            try await body(try IronroadDatabase.existing(path: path, readOnly: false), path)
        }
    }

    /// The table name friend_outfit and its index contain the fixture's user ID.
    /// Count every occurrence in the file and WAL. Only the exact number already
    /// present in sqlite_master before the erase can remain after clean-up.
    private func texts(_ texts: [String], in path: String, schema: String) throws -> [String] {
        let files = try [path, path + "-wal"].filter { FileManager.default.fileExists(atPath: $0) }
            .map { try Data(contentsOf: URL(fileURLWithPath: $0)) }
        return texts.filter { text in
            let needle = Data(text.utf8)
            var count = 0
            for file in files {
                var start = file.startIndex
                while let match = file.range(of: needle, in: start..<file.endIndex) {
                    count += 1
                    start = match.upperBound
                }
            }
            return count != schema.components(separatedBy: text).count - 1
        }
    }

    private static func repositoryFile(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    private func reason(_ body: () throws -> Void) -> String? {
        do { try body() } catch let SQLiteAccountErasure.ErasureError.rolledBack(reason) { return reason } catch {}
        return nil
    }

    // MARK: Dry run

    @Test("A dry run counts every row and changes nothing, not even the file", arguments: Fixture.users)
    func dryRun(user: UserID) async throws {
        try await Fixture.inFolder { folder in
            let path = try await Fixture.copy(in: folder)
            let bytes = try Data(contentsOf: URL(fileURLWithPath: path))
            let database = try IronroadDatabase.existing(path: path, readOnly: true)
            let (contents, schema) = (try Fixture.contents(database), try Fixture.schema(database))

            let preview = try SQLiteAccountErasure(database: database).preview(for: user)

            #expect(preview.rowsByTable == (try Fixture.rows(of: user, in: database).mapValues(\.count)))
            #expect(try Fixture.differences(contents, Fixture.contents(database)).isEmpty)
            #expect(try Fixture.schema(database) == schema)
            try database.writer.close()
            #expect(try Data(contentsOf: URL(fileURLWithPath: path)) == bytes)
        }
    }

    @Test("An unknown account has nothing to preview")
    func unknownUser() async throws {
        try await onCopy { database, _ in
            #expect(throws: SQLiteAccountErasure.ErasureError.unknownUser("freind")) {
                try SQLiteAccountErasure(database: database).preview(for: UserID("freind"))
            }
        }
    }

    // MARK: Apply

    @Test("An erase removes every row of one account and leaves everything else exactly as it was", arguments: Fixture.users)
    func erase(user: UserID) async throws {
        try await onCopy { database, _ in
            let other = user == .owner ? Fixture.friend : .owner
            let (contents, schema) = (try Fixture.contents(database), try Fixture.schema(database))
            let (held, others) = (try Fixture.rows(of: user, in: database), try Fixture.rows(of: other, in: database))

            let result = try SQLiteAccountErasure(database: database).erase(user, includingOwner: user == .owner)

            #expect(result.erased.rowsByTable == held.mapValues(\.count))
            #expect(result.cleanUp == .done)
            #expect(try Fixture.rows(of: user, in: database).filter { !$0.value.isEmpty }.keys.sorted() == [])
            #expect(try Fixture.differences(others, Fixture.rows(of: other, in: database)).isEmpty)
            let after = try Fixture.contents(database)
            for table in AccountTableManifest.tables where table.holding != .account && table.name != "exercise_template" {
                #expect(after[table.name] == contents[table.name], "\(table.name)")
            }
            #expect(try Fixture.schema(database) == schema)
            #expect(try await database.writer.read { try $0.foreignKeyViolations().next() == nil })
        }
    }

    @Test("The tables that refuse every deletion refuse them again afterwards")
    func guardsReturn() async throws {
        try await onCopy { database, _ in
            _ = try SQLiteAccountErasure(database: database).erase(Fixture.friend)
            for table in ["workout_calculation_receipt", "workout_calculation_set", "workout_calculation_skill"] {
                #expect(try await database.writer.read { try Fixture.rowCount(table, for: .owner, in: $0) } > 0)
                #expect(throws: DatabaseError.self, "\(table)") {
                    try database.writer.write { try $0.execute(sql: "DELETE FROM \(table) WHERE user_id = 'owner'") }
                }
            }
        }
    }

    @Test("Custom exercises go with the account unless another account uses them")
    func customExercises() async throws {
        try await onCopy { database, _ in
            let erasure = SQLiteAccountErasure(database: database)
            let preview = try erasure.preview(for: Fixture.friend)
            let erased = try erasure.erase(Fixture.friend).erased
            #expect(erased == preview)
            // friend's own, the unmarked one friend uses, and the one nobody does.
            #expect(erased.customExercisesRemoved == 3)
            #expect(erased.customExercisesKept == 1)
            #expect(try Fixture.exerciseIDs(database) == ["bench", "row", "0222DB42", "custom-owner", "custom-both"])
        }
    }

    @Test("The owner is refused by default, and nothing is touched")
    func ownerProtected() async throws {
        try await onCopy { database, _ in
            let contents = try Fixture.contents(database)
            #expect(throws: SQLiteAccountErasure.ErasureError.ownerProtected) {
                try SQLiteAccountErasure(database: database).erase(.owner)
            }
            #expect(try Fixture.differences(contents, Fixture.contents(database)).isEmpty)
        }
    }

    @Test("A database the table list does not match is refused before anything is read or deleted")
    func schemaMismatch() async throws {
        try await onCopy { database, _ in
            try await database.writer.write { try $0.execute(sql: "CREATE TABLE brand_new (user_id TEXT NOT NULL)") }
            let contents = try Fixture.contents(database)
            let erasure = SQLiteAccountErasure(database: database)
            for attempt in [{ _ = try erasure.preview(for: Fixture.friend) }, { _ = try erasure.erase(Fixture.friend) }] {
                do {
                    try attempt()
                    Issue.record("An unclassified table must be refused")
                } catch let SQLiteAccountErasure.ErasureError.schemaMismatch(problems) {
                    #expect(problems.count == 1)
                    #expect(problems.first?.contains("brand_new") == true)
                }
            }
            #expect(try Fixture.differences(contents, Fixture.contents(database)).isEmpty)
        }
    }

    /// A new database is made with owner's notification settings in it, and an
    /// erase takes them. If this fails because a workout now scores without
    /// them, drop the warning from `SQLiteAccountErasure.ownerNote` and from
    /// docs/operations/account-data.md.
    @Test("An erased owner cannot have a Hevy workout scored until a Health activity arrives, as the text warns")
    func erasedOwner() async throws {
        try await onCopy { database, path in
            let erased = try SQLiteAccountErasure(database: database).erase(.owner, includingOwner: true).erased
            #expect(SQLiteAccountErasure.previewText(erased).contains(SQLiteAccountErasure.ownerNote))
            #expect(SQLiteAccountErasure.erasedText(erased, cleanUp: .done).contains(SQLiteAccountErasure.ownerNote))

            let server = try IronroadDatabase(path: path)
            let templates = SQLiteStoreSet(
                database: server, user: .owner, energyXPDeadlinePolicy: .default, now: { Fixture.day(0) },
                refreshExerciseTemplates: { Fixture.templates }).exerciseTemplates
            func scoreAgain() async throws {
                try await Fixture.score("again", at: Fixture.day(-1), sets: 3, for: .owner, in: server, templates: templates)
            }
            await #expect(throws: (any Error).self) { try await scoreAgain() }
            #expect(try Fixture.rows(of: .owner, in: server)["workout_log"] == [])

            try await Fixture.recordRun("00000000-0000-4000-8000-000000009999", startedAt: Fixture.day(-3), for: .owner, in: server)
            try await scoreAgain()
            #expect(try Fixture.rows(of: .owner, in: server)["workout_log"]?.contains { $0.contains("workout_id=text \"again\"") } == true)
        }
    }

    // MARK: One phone, two accounts

    /// A phone has one registration, which passes to whoever signs in on it.
    /// What was sent to it before still points there, and the foreign key
    /// would keep the registration, and the account with it, for ever.
    @Test("An account that signed in on a phone another account had used can still be erased")
    func phoneUsedByTwoAccounts() async throws {
        let database = try IronroadDatabase.inMemory()
        let devices = SQLiteDevicePushRegistrationStore(database: database)
        func register(_ token: String, at date: Date, for user: UserID) async throws {
            _ = try await devices.register(
                installationID: "00000000-0000-4000-8000-000000000001", platform: .ios, environment: .sandbox,
                token: PushToken(bytes: Data(token.utf8)), expectedRevision: nil, appVersion: "0.1.0", at: date, for: user)
        }
        try await register("first", at: Fixture.day(0), for: .owner)
        let weekends = SQLiteBonusWeekendStore(database: database, pushEnabled: true)
        try await weekends.configure(enabled: true, at: Fixture.day(0), seed: 42)
        let start = try await database.writer.read { db in
            try Double.fetchOne(db, sql: "SELECT MIN(starts_at) FROM bonus_weekend_schedule WHERE starts_at > ?",
                                arguments: [Fixture.day(0).timeIntervalSince1970])
        }
        let weekend = Date(timeIntervalSince1970: try #require(start) + 60)
        try await weekends.recordStart(at: weekend, for: .owner)
        try await register("second", at: weekend.addingTimeInterval(60), for: Fixture.friend)
        let before = try Fixture.rows(of: .owner, in: database)

        let erasure = SQLiteAccountErasure(database: database)
        let preview = try erasure.preview(for: Fixture.friend)
        let erased = try erasure.erase(Fixture.friend).erased

        #expect(erased == preview)
        #expect(erased.deliveriesOfOthers == ["bonus_weekend_push_delivery of owner": 1])
        #expect(try Fixture.rows(of: Fixture.friend, in: database).allSatisfy { $0.value.isEmpty })
        #expect(try Fixture.differences(before, Fixture.rows(of: .owner, in: database)) == ["bonus_weekend_push_delivery"])
        for text in [SQLiteAccountErasure.previewText(preview), SQLiteAccountErasure.erasedText(erased, cleanUp: .done)] {
            #expect(text.contains("a phone that is now registered to friend"))
            #expect(text.contains("1 in all:\n  bonus_weekend_push_delivery of owner: 1\n"))
        }
    }

    /// Every table a notification is sent from but one: a level-up's foreign
    /// key names the account, so the registration it points at cannot move.
    @Test("Another account loses only its deliveries to this account's phones, and any further loss stops the erase")
    func otherAccountsDeliveries() async throws {
        try await onCopy { database, _ in
            let tables = SQLiteNotificationEventKind.allCases.map(\.deliveryTable).filter { $0 != "level_up_push_delivery" }
            let phones = try await database.writer.write { db in
                for table in tables {
                    try db.execute(sql: """
                        UPDATE \(table) SET installation_id =
                            (SELECT installation_id FROM device_push_registration WHERE user_id = 'friend' AND platform = \(table).platform)
                        WHERE rowid = (SELECT MIN(rowid) FROM \(table) WHERE user_id = 'owner')
                        """)
                    #expect(db.changesCount == 1, "\(table)")
                }
                return try String.fetchAll(db, sql: "SELECT installation_id FROM device_push_registration WHERE user_id = 'friend'")
            }
            let before = try Fixture.rows(of: .owner, in: database)

            let further = SQLiteAccountErasure(database: database, beforeChecks: {
                try $0.execute(sql: "DELETE FROM push_delivery WHERE user_id = 'owner'")
            })
            let reason = reason { _ = try further.erase(Fixture.friend) }
            #expect(reason?.contains("push_delivery of owner") == true, "\(reason ?? "none")")
            #expect(try Fixture.differences(before, Fixture.rows(of: .owner, in: database)).isEmpty)

            let erased = try SQLiteAccountErasure(database: database).erase(Fixture.friend).erased
            #expect(erased.deliveriesOfOthers == Dictionary(uniqueKeysWithValues: tables.map { ("\($0) of owner", 1) }))
            let kept = before.mapValues { $0.filter { row in !phones.contains { row.contains($0) } } }
            #expect(try Fixture.differences(kept, Fixture.rows(of: .owner, in: database)).isEmpty)
        }
    }

    /// An erase may take another account's rows out of these tables only.
    @Test("Nothing but the tables a notification is sent from points at a phone's registration")
    func tablesPointingAtAPhone() throws {
        let pointing = try IronroadDatabase.inMemory().writer.read { db in
            try AccountTableManifest.accountTables.filter { table in
                try db.foreignKeys(on: table).contains { $0.destinationTable == "device_push_registration" }
            }
        }
        #expect(Set(pointing) == Set(SQLiteNotificationEventKind.allCases.map(\.deliveryTable)))
    }

    // MARK: Failure half way

    /// The workout tables' keys name a workout, not its account, so SQLite
    /// lets one account's row hang off another's workout.
    @Test("Another account's row that depends on this one stops the erase part way, and everything comes back")
    func blockedByAnotherAccount() async throws {
        try await onCopy { database, _ in
            try await database.writer.write { db in
                try db.execute(sql: """
                    UPDATE workout_exercise SET user_id = 'friend'
                    WHERE rowid = (SELECT MIN(rowid) FROM workout_exercise WHERE user_id = 'owner')
                    """)
            }
            let (contents, schema) = (try Fixture.contents(database), try Fixture.schema(database))
            let reason = reason { _ = try SQLiteAccountErasure(database: database).erase(.owner, includingOwner: true) }
            #expect(reason?.contains("workout_log") == true, "The reason should name the table: \(reason ?? "none")")
            #expect(try Fixture.differences(contents, Fixture.contents(database)).isEmpty)
            #expect(try Fixture.schema(database) == schema)
        }
    }

    /// Each fault is made after the rows are gone and the guards are back, and
    /// must be the one the final checks name.
    @Test("Each final check stops the erase, says what is wrong, and everything comes back", arguments: [
        ("INSERT INTO lamp_spend SELECT * FROM kept_lamp_spend", ["lamp_spend", "friend"]),
        ("DELETE FROM operator_item_grant WHERE user_id = 'owner'", ["operator_item_grant", "owner"]),
        ("UPDATE fight_drop SET fight_id = 'missing' WHERE user_id = 'owner'", ["fight_drop", "foreign key"]),
        ("DROP TRIGGER workout_calculation_receipt_no_delete", ["workout_calculation_receipt_no_delete"]),
        // A special table where only some rows are an account's. None exists
        // yet, so this one hides a real table for as long as the erase lasts.
        ("CREATE TEMP TABLE exercise_template AS SELECT 'friend' AS user_id", ["exercise_template", "friend"]),
        ("SELECT * FROM no_such_table", ["no_such_table"])
    ])
    func finalChecks(fault: String, named: [String]) async throws {
        try await onCopy { database, _ in
            // Temporary, so it is not part of the schema being compared.
            try await database.writer.writeWithoutTransaction { db in
                try db.execute(sql: "CREATE TEMP TABLE kept_lamp_spend AS SELECT * FROM lamp_spend WHERE user_id = 'friend'")
            }
            let (contents, schema) = (try Fixture.contents(database), try Fixture.schema(database))
            let erasure = SQLiteAccountErasure(database: database, beforeChecks: { db in
                try db.execute(sql: "PRAGMA defer_foreign_keys = ON")
                try db.execute(sql: fault)
            })
            let reason = reason { _ = try erasure.erase(Fixture.friend) }
            for word in named { #expect(reason?.contains(word) == true, "\(word) is missing from: \(reason ?? "none")") }
            #expect(try Fixture.differences(contents, Fixture.contents(database)).isEmpty)
            #expect(try Fixture.schema(database) == schema)
        }
    }

    // MARK: The file

    @Test("Nothing the account wrote is left in the database file or its log")
    func fileBytes() async throws {
        try await onCopy { database, path in
            let schema = try Fixture.schema(database).joined(separator: "\n")
            let all = ["friend", "Typed by friend", "Workout latest-friend", "Typed by nobody", "Workout latest-owner"]
            let before = try texts(all, in: path, schema: schema)
            #expect(before == all)
            #expect(try SQLiteAccountErasure(database: database).erase(Fixture.friend).cleanUp == .done)
            let after = try texts(all, in: path, schema: schema)
            #expect(after == ["Workout latest-owner"])
        }
    }

    /// A running server can hold an old copy of the pages open. The rows are
    /// gone either way, so this is reported rather than undone.
    @Test("A clean-up a running server holds up is reported, and the same command finishes it later")
    func blockedCleanUp() async throws {
        try await Fixture.inFolder { folder in
            let path = try await Fixture.copy(in: folder)
            let server = try IronroadDatabase(path: path)
            let database = try IronroadDatabase.existing(path: path, readOnly: false, waitingUpTo: 0.1)
            func eraseDuringARead() throws -> (erased: SQLiteAccountErasure.Contents, cleanUp: SQLiteAccountErasure.CleanUp) {
                try server.writer.read { db in
                    _ = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM fight")
                    return try SQLiteAccountErasure(database: database).erase(Fixture.friend)
                }
            }
            let schema = try Fixture.schema(database).joined(separator: "\n")
            let markers = ["friend", "Workout latest-friend"]
            let first = try eraseDuringARead()
            #expect(first.erased.rows > 0)
            #expect(first.cleanUp != .done)
            #expect(try Fixture.rows(of: Fixture.friend, in: database).allSatisfy { $0.value.isEmpty })
            let stillThere = try texts(markers, in: path, schema: schema)
            #expect(stillThere == markers, "The report should be true")

            let contents = try Fixture.contents(database)
            let second = try SQLiteAccountErasure(database: database).erase(Fixture.friend)
            #expect(second.erased.rows == 0)
            #expect(second.erased.customExercisesRemoved == 0)
            #expect(second.cleanUp == .done)
            let left = try texts(markers, in: path, schema: schema)
            #expect(left.isEmpty)
            #expect(try Fixture.differences(contents, Fixture.contents(database)).isEmpty)
        }
    }

    @Test("An erase waits its turn while the server is writing")
    func waitsForTheServer() async throws {
        try await onCopy { database, path in
            let server = try IronroadDatabase(path: path)
            /// Holds the server's write lock until some time after the erase
            /// has asked for it.
            func eraseDuringAWrite() throws -> SQLiteAccountErasure.CleanUp {
                let (asked, finished) = (DispatchSemaphore(value: 0), DispatchSemaphore(value: 0))
                nonisolated(unsafe) var result: Result<SQLiteAccountErasure.CleanUp, any Error>?
                try server.writer.write { _ in
                    DispatchQueue.global().async {
                        asked.signal()
                        result = Result { try SQLiteAccountErasure(database: database).erase(Fixture.friend).cleanUp }
                        finished.signal()
                    }
                    asked.wait()
                    Thread.sleep(forTimeInterval: 0.3)
                }
                finished.wait()
                return try #require(result).get()
            }
            #expect(try eraseDuringAWrite() == .done)
            #expect(try Fixture.rows(of: Fixture.friend, in: database).allSatisfy { $0.value.isEmpty })
        }
    }

    // MARK: What the operator reads

    /// It still cleans the file, which is how an erase that was cut short is
    /// finished, but a mistyped id must not pass for an erased player.
    @Test("An erase that finds nothing to delete says so, and ends as a dry run for an unknown account does")
    func nothingToErase() async throws {
        try await onCopy { database, _ in
            let erasure = SQLiteAccountErasure(database: database)
            let contents = try Fixture.contents(database)
            let mistyped = try erasure.erase(UserID("freind"))
            #expect(mistyped.cleanUp == .done)
            #expect(try Fixture.differences(contents, Fixture.contents(database)).isEmpty)
            #expect(SQLiteAccountErasure.exitCode(mistyped.erased, cleanUp: mistyped.cleanUp) == 65)
            let text = SQLiteAccountErasure.erasedText(mistyped.erased, cleanUp: mistyped.cleanUp)
            #expect(text.hasPrefix("Nothing was erased: the database holds no rows for freind. list-users "))

            let real = try erasure.erase(Fixture.friend)
            #expect(SQLiteAccountErasure.exitCode(real.erased, cleanUp: real.cleanUp) == 0)
            for erased in [mistyped.erased, real.erased] {
                #expect(SQLiteAccountErasure.exitCode(erased, cleanUp: .failed("database is locked")) == 74)
            }

            // The words the runbook tells an operator to look for afterwards.
            let answer = "The database holds no rows for <user-id>"
            #expect("\(SQLiteAccountErasure.ErasureError.unknownUser("<user-id>"))".hasPrefix(answer))
            #expect(try Self.repositoryFile("docs/operations/account-data.md").contains(answer))
        }
    }

    /// The command says where to look, and the runbook what to do there.
    @Test("The command and the runbook both name each place an erase cannot reach", arguments: [
        "WEBHOOK_ARCHIVE_DIR", "HEVY_API_KEY", "BODY_MASS_KG", "/data", "tools/scripts/analyst_export.py", "account-export", ".env",
        "push-config.json", ".git/ironroad-updates/runs", ".git/ironroad-rehearsals", "last-grant.json", "tools/qa/data", "tools/qa/fixtures", "tools/qa/calibration/fixtures", "Keychain", "App Store Connect"
    ])
    func placesOutOfReach(place: String) throws {
        #expect(AccountTableManifest.outOfReach.contains { $0.contains(place) })
        #expect(try Self.repositoryFile("docs/operations/account-data.md").contains(place))
    }

    @Test("The dry run says what would go, what it cannot reach, what to stop, and how to apply it")
    func previewText() async throws {
        try await onCopy { database, _ in
            let erasure = SQLiteAccountErasure(database: database)
            let preview = try erasure.preview(for: Fixture.friend)
            let text = SQLiteAccountErasure.previewText(preview)
            #expect(text.contains("Nothing was changed"))
            #expect(text.contains("delete these rows, \(preview.rows) in all"))
            for (table, rows) in preview.rowsByTable { #expect(text.contains("  \(table): \(rows)\n"), "\(table)") }
            #expect(text.contains("custom exercises removed: 3\n"))
            #expect(text.contains("because another account uses them: 1\n"))
            for place in AccountTableManifest.outOfReach { #expect(text.contains(place), "\(place)") }
            #expect(text.contains(SQLiteAccountErasure.byHand))
            for step in SQLiteAccountErasure.stopFirst { #expect(text.contains(step), "\(step)") }
            #expect(text.contains("account-erase --user friend --apply --confirm friend\n"))
            #expect(!text.contains("--erase-owner-account"))
            #expect(!text.contains(SQLiteAccountErasure.ownerNote))
            #expect(!text.contains("Typed by"), "Exercise names are the player's own words")
            #expect(!text.contains("of owner:"), "No phone has changed hands")

            let owner = SQLiteAccountErasure.previewText(try erasure.preview(for: .owner))
            #expect(owner.contains("account-erase --user owner --apply --confirm owner --erase-owner-account\n"))
        }
    }

    @Test("The result says what went, and whether the file still holds it")
    func erasedText() async throws {
        try await onCopy { database, _ in
            let erasure = SQLiteAccountErasure(database: database)
            let erased = try erasure.erase(Fixture.friend).erased
            let done = SQLiteAccountErasure.erasedText(erased, cleanUp: .done)
            #expect(done.contains("Erased these rows of friend, \(erased.rows) in all"))
            for place in AccountTableManifest.outOfReach { #expect(done.contains(place), "\(place)") }
            #expect(done.contains(SQLiteAccountErasure.byHand))
            let failed = SQLiteAccountErasure.erasedText(erased, cleanUp: .failed("database is locked"))
            #expect(failed.contains("Erased these rows of friend, \(erased.rows) in all"))
            #expect(failed.contains("database is locked"))
            #expect(failed.contains("again"))
            let nothing = SQLiteAccountErasure.erasedText(try erasure.erase(Fixture.friend).erased, cleanUp: .done)
            #expect(nothing.contains("no rows for friend"))
            #expect(!nothing.contains("Erased"))
        }
    }

    @Test("Every setting the text tells an operator to change is one the server reads")
    func settingsExist() throws {
        let configuration = try Self.repositoryFile("game/sources/IronroadServer/ServerConfiguration.swift")
        let texts = SQLiteAccountErasure.stopFirst + AccountTableManifest.outOfReach + [SQLiteAccountErasure.byHand]
        let names = Set(texts.flatMap {
            $0.matches(of: /[A-Z]+(_[A-Z]+)+/).map { String($0.output.0) }
        })
        #expect(names.count >= 5)
        for name in names { #expect(configuration.contains("\"\(name)\""), "\(name)") }
    }
}
