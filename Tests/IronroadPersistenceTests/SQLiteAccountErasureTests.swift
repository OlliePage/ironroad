import Foundation
import GRDB
import IronroadCore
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

    /// Which of these texts the database file or its write-ahead log holds.
    private func texts(_ texts: [String], in path: String) throws -> [String] {
        let files = try [path, path + "-wal"].filter { FileManager.default.fileExists(atPath: $0) }
            .map { try Data(contentsOf: URL(fileURLWithPath: $0)) }
        return texts.filter { text in files.contains { $0.range(of: Data(text.utf8)) != nil } }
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
            let all = ["friend", "Typed by nobody", "Workout latest-owner"]
            let before = try texts(all, in: path)
            #expect(before == all)
            #expect(try SQLiteAccountErasure(database: database).erase(Fixture.friend).cleanUp == .done)
            let after = try texts(all, in: path)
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
            let first = try eraseDuringARead()
            #expect(first.erased.rows > 0)
            #expect(first.cleanUp != .done)
            #expect(try Fixture.rows(of: Fixture.friend, in: database).allSatisfy { $0.value.isEmpty })
            let stillThere = try texts(["friend"], in: path)
            #expect(!stillThere.isEmpty, "The report should be true")

            let contents = try Fixture.contents(database)
            let second = try SQLiteAccountErasure(database: database).erase(Fixture.friend)
            #expect(second.erased.rows == 0)
            #expect(second.erased.customExercisesRemoved == 0)
            #expect(second.cleanUp == .done)
            let left = try texts(["friend"], in: path)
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
            for step in SQLiteAccountErasure.stopFirst { #expect(text.contains(step), "\(step)") }
            #expect(text.contains("account-erase --user friend --apply --confirm friend\n"))
            #expect(!text.contains("--erase-owner-account"))
            #expect(!text.contains(SQLiteAccountErasure.ownerNote))
            #expect(!text.contains("Typed by"), "Exercise names are the player's own words")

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
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let configuration = try String(contentsOf: root.appendingPathComponent("Sources/IronroadServer/ServerConfiguration.swift"),
                                       encoding: .utf8)
        let names = Set((SQLiteAccountErasure.stopFirst + AccountTableManifest.outOfReach).flatMap {
            $0.matches(of: /[A-Z]+(_[A-Z]+)+/).map { String($0.output.0) }
        })
        #expect(names.count >= 5)
        for name in names { #expect(configuration.contains("\"\(name)\""), "\(name)") }
    }
}
