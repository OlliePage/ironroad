import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("Accounts")
struct SQLiteAccountStoreTests {
    /// 9:00 on 22 December 2026, in UTC.
    private static let now = Date(timeIntervalSince1970: 1_797_930_000)
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    /// Worked out with `sha256sum` and not with this code. The iPhone names
    /// the owner's files after the same digest of the same key.
    private static let tag = "b64a64166ed94438e003abdff1cb540d2d89ba0475d44ca1426a8dd3e1aaadb4"
    private static let laterKey = "read-key-0d94be17c3a24f58b6e1d7a0925fc8e3"
    private static let laterTag = "135afa20b5d1fed0bac02043cbca3d37670c2812e897d518de54b612cc7ba045"

    private struct Owner: Equatable {
        var tag: String
        var joinedAt: Double
    }

    private func owner(_ database: IronroadDatabase) throws -> Owner? {
        try database.writer.read { db in
            try Row.fetchOne(db, sql: "SELECT local_tag, joined_at FROM account WHERE user_id = 'owner'")
                .map { Owner(tag: $0["local_tag"], joinedAt: $0["joined_at"]) }
        }
    }

    @Test("A repair command works on a player who is there, and on the owner in any copy")
    func namedPlayer() async throws {
        let database = try IronroadDatabase.inMemory()
        let accounts = SQLiteAccountStore(database: database)
        #expect(try await accounts.player("owner") == .owner)
        await #expect(throws: SQLiteAccountStore.UnknownPlayer.self) { try await accounts.player("friend-1") }
        try await database.writer.write {
            try $0.execute(sql: "INSERT INTO account (user_id, local_tag, joined_at) VALUES ('friend-1', ?, 1)",
                           arguments: [String(repeating: "b", count: 64)])
        }
        #expect(try await accounts.player("friend-1") == UserID("friend-1"))
        for wrong in ["friend-2", "Friend-1", "", "friend-1 "] {
            await #expect(throws: SQLiteAccountStore.UnknownPlayer.self) { try await accounts.player(wrong) }
        }
    }

    // MARK: Tables

    @Test("The migration makes both tables and puts nobody in them, the owner included")
    func migrationWritesNoRow() throws {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue, upTo: "v86-accounts")
        let rows = try queue.read { db in
            try ["account", "join_request"].map { try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \($0)") }
        }
        #expect(rows == [0, 0])
    }

    @Test("Each rule in the tables refuses the row that breaks it", arguments: [
        ("nobody named, which must never mean the owner", "INSERT INTO account (local_tag, joined_at) VALUES (tag('b'), 1)"),
        ("one Apple Account, two players", "INSERT INTO account (user_id, local_tag, joined_at, apple_subject) VALUES ('second', tag('b'), 1, 'person')"),
        ("two players, one tag", "INSERT INTO account (user_id, local_tag, joined_at) VALUES ('second', tag('a'), 1)"),
        ("a tag that is not 64 characters", "INSERT INTO account (user_id, local_tag, joined_at) VALUES ('second', 'short', 1)"),
        ("an empty label", "INSERT INTO account (user_id, local_tag, joined_at, label) VALUES ('second', tag('b'), 1, '')"),
        ("to be erased, and still open", "INSERT INTO account (user_id, local_tag, joined_at, erase_requested_at) VALUES ('second', tag('b'), 1, 1)"),
        ("one person waiting twice", "INSERT INTO join_request (words, apple_subject, requested_at) VALUES ('green-kettle', 'stranger', 1)"),
        ("two people with the same words", "INSERT INTO join_request (words, apple_subject, requested_at) VALUES ('amber-otter', 'another', 1)")
    ])
    func rules(name: String, sql: String) throws {
        try IronroadDatabase.inMemory().writer.write { db in
            func run(_ sql: String) throws {
                try db.execute(sql: sql.replacing("tag('a')", with: "'\(String(repeating: "a", count: 64))'")
                    .replacing("tag('b')", with: "'\(String(repeating: "b", count: 64))'"))
            }
            try run("INSERT INTO account (user_id, local_tag, joined_at, apple_subject) VALUES ('first', tag('a'), 1, 'person')")
            try run("INSERT INTO join_request (words, apple_subject, requested_at) VALUES ('amber-otter', 'stranger', 1)")
            let error = #expect(throws: DatabaseError.self, "\(name)") { try run(sql) }
            #expect(error?.resultCode == .SQLITE_CONSTRAINT)
        }
    }

    // MARK: The owner's account

    @Test("Starting makes the owner's account, with the tag their iPhone already uses", arguments: [readKey, " \(readKey)\n"])
    func firstStart(key: String) async throws {
        let database = try IronroadDatabase.inMemory()
        try await SQLiteAccountStore(database: database).prepareOwner(readKey: key, at: Self.now)
        #expect(try owner(database) == Owner(tag: Self.tag, joinedAt: 1_797_930_000))
        let open = try await database.writer.read { db in
            try Int.fetchOne(db, sql: """
                SELECT COUNT(*) FROM account WHERE label IS NULL AND apple_subject IS NULL AND apple_linked_at IS NULL
                    AND shared_keys_used_at IS NULL AND closed_at IS NULL AND erase_requested_at IS NULL
                """)
        }
        #expect(open == 1)
    }

    @Test("Starting again keeps the account, and follows the read key only until an Apple Account is linked")
    func laterStarts() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteAccountStore(database: database)
        #expect(try await store.prepareOwner(readKey: Self.readKey, at: Self.now))
        #expect(try await store.prepareOwner(readKey: Self.readKey, at: Self.now.addingTimeInterval(60)))
        #expect(try owner(database) == Owner(tag: Self.tag, joinedAt: 1_797_930_000))

        // A new read key gives the iPhone new file names, so the tag goes too.
        #expect(try await store.prepareOwner(readKey: Self.laterKey, at: Self.now.addingTimeInterval(120)))
        #expect(try owner(database) == Owner(tag: Self.laterTag, joinedAt: 1_797_930_000))

        try await database.writer.write { db in
            try db.execute(sql: "UPDATE account SET apple_subject = 'person', apple_linked_at = 1 WHERE user_id = 'owner'")
        }
        // From now on another key names other files than the tag, and only that is worth a warning.
        #expect(try await store.prepareOwner(readKey: Self.laterKey, at: Self.now.addingTimeInterval(180)))
        #expect(try await store.prepareOwner(readKey: nil, at: Self.now.addingTimeInterval(180)))
        #expect(try await store.prepareOwner(readKey: Self.readKey, at: Self.now.addingTimeInterval(180)) == false)
        #expect(try owner(database) == Owner(tag: Self.laterTag, joinedAt: 1_797_930_000))
    }

    @Test("With no account and no read key the server does not start, and says why", arguments: [nil, "", " \n"])
    func nothingToMakeOneFrom(key: String?) async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteAccountStore(database: database)
        let error = await #expect(throws: SQLiteAccountStore.StartError.self) {
            try await store.prepareOwner(readKey: key, at: Self.now)
        }
        #expect(error.map { "\($0)" }?.contains("READ_API_KEY") == true)
        #expect(try owner(database) == nil)

        // Once there is an account it needs no key, and keeps its tag.
        try await store.prepareOwner(readKey: Self.readKey, at: Self.now)
        try await store.prepareOwner(readKey: key, at: Self.now)
        #expect(try owner(database) == Owner(tag: Self.tag, joinedAt: 1_797_930_000))
    }

    @Test("A database from before accounts keeps every row, and gets the owner's account when the server starts")
    func restoredBackup() async throws {
        try await AccountDataFixture.inFolder { folder in
            let path = folder.appendingPathComponent("restored.sqlite").path
            let older = try DatabaseQueue(path: path)
            try IronroadDatabase.migrator.migrate(older, upTo: "v84-drop-table-version-and-drinking")
            try await older.write { db in
                try bagAdjust(db, item: "lamp_lesser", by: 2, at: Self.now, for: .owner)
            }
            func rows(_ reader: any DatabaseReader) throws -> [String: [String]] {
                try reader.read { db in
                    let tables = try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table'")
                    return try Dictionary(uniqueKeysWithValues: tables.filter { $0 != "grdb_migrations" }
                        .map { ($0, try AccountDataFixture.rows($0, in: db)) })
                }
            }
            let before = try rows(older)
            try older.close()

            let database = try IronroadDatabase(path: path)
            try await SQLiteAccountStore(database: database).prepareOwner(readKey: Self.readKey, at: Self.now)

            let after = try rows(database.writer)
            #expect(AccountDataFixture.differences(before, after.filter { before[$0.key] != nil }) == [])
            #expect(after["account"]?.count == 1)
            #expect(try owner(database)?.tag == Self.tag)
        }
    }

    /// Neither program can be run in a test, and one that forgot this would
    /// start all the same.
    @Test("Both servers make the owner's account before they start", arguments: ["ironroad-server", "ironroad-qa-server"])
    func bothServersPrepareTheOwner(program: String) throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("game/sources/\(program)/Entrypoint.swift"), encoding: .utf8)
        let steps = [".prepareOwner(", "ServerComposition.build("].map { source.range(of: $0)?.lowerBound }
        let (prepares, builds) = (try #require(steps[0]), try #require(steps[1]))
        #expect(prepares < builds)
        // With the shared keys off, nothing is named after the key any more.
        #expect(source.contains("if !tagIsTheKeys, configuration.readAPIKey != nil { logger.warning(\"\\(SQLiteAccountStore.changedReadKeyWarning)\") }"))
    }

    // MARK: account-list

    /// Runs `account-list` on a file with these rows in it.
    private func list(_ sql: String...) async throws -> String {
        try await AccountDataFixture.inFolder { folder in
            let path = folder.appendingPathComponent("server.sqlite").path
            let database = try IronroadDatabase(path: path)
            try await database.writer.write { db in for statement in sql { try db.execute(sql: statement) } }
            return try AccountList.read(databasePath: path).text
        }
    }

    @Test("account-list shows each player and who is waiting, and never Apple's name for anyone or a tag")
    func listsPlayers() async throws {
        let text = try await list("""
            INSERT INTO account (user_id, local_tag, label, apple_subject, apple_linked_at, joined_at, shared_keys_used_at, closed_at, erase_requested_at)
            VALUES
                ('3f2504e0', 'tag-of-tom-\(String(repeating: "t", count: 53))', 'Tom', NULL, NULL, 1797000000, NULL, 1797843600, 1797843600),
                ('6f9619ff', 'tag-of-sam-\(String(repeating: "s", count: 53))', 'Sam', 'apple-name-of-sam', 1797843600, 1797000000, NULL, NULL, NULL),
                ('9c858901', 'tag-of-kit-\(String(repeating: "k", count: 53))', 'Kit', NULL, NULL, 1797000000, NULL, 1797843600, NULL),
                ('owner', 'tag-of-owner\(String(repeating: "o", count: 52))', NULL, NULL, NULL, 1797000000, 1797930000, NULL, NULL)
            """, """
            INSERT INTO join_request (words, apple_subject, requested_at)
            VALUES ('green-kettle', 'apple-name-of-pat', 1797926400), ('amber-otter', 'apple-name-of-lou', 1797843600)
            """, """
            INSERT INTO sign_in (sign_in_id, user_id, created_at, last_used_at, ended_at, ended_reason)
            VALUES
                ('sign-in-1-of-kit-\(String(repeating: "0", count: 19))', '9c858901', 1797000000, 1797000000, 1797843600, 'closed'),
                ('sign-in-2-of-kit-\(String(repeating: "0", count: 19))', '9c858901', 1797000000, 1797000000, 1796634000, 'signed_out'),
                ('sign-in-1-of-sam-\(String(repeating: "0", count: 19))', '6f9619ff', 1797000000, 1797926400, NULL, NULL),
                ('sign-in-2-of-sam-\(String(repeating: "0", count: 19))', '6f9619ff', 1797000000, 1797930000, 1797930000, 'replaced')
            """)
        #expect(text == """
            Players
            owner\tlabel: (none)\tApple Account: not linked\tsign-in: never\tshared keys last used: 2026-12-22T09:00:00Z
            9c858901\tlabel: Kit\tApple Account: not linked\tsign-in: iPhone ended 2026-12-21T09:00:00Z (the account was closed), last used 2026-12-11T14:40:00Z\tclosed: 2026-12-21T09:00:00Z
            6f9619ff\tlabel: Sam\tApple Account: linked\tsign-in: iPhone open, last used 2026-12-22T08:00:00Z
            3f2504e0\tlabel: Tom\tApple Account: not linked\tsign-in: never\tclosed: 2026-12-21T09:00:00Z, to be erased

            Waiting to be let in
            amber-otter\tasked: 2026-12-21T09:00:00Z
            green-kettle\tasked: 2026-12-22T08:00:00Z
            """)
        for hidden in ["apple-name", "tag-of", "sign-in-", "1797000000"] { #expect(!text.contains(hidden), "\(hidden)") }
    }

    @Test("account-list says whose own Hevy is connected, and shows nothing of the key")
    func listsOwnHevy() async throws {
        let text = try await list("INSERT INTO account (user_id, local_tag, label, joined_at) VALUES ('sam', '\(Self.tag)', 'Sam', 1)", """
            INSERT INTO hevy_connection (user_id, sealed_key, fingerprint, state, connected_at, checked_at)
            VALUES ('sam', x'0102', 'fingerprint-of-sams', 'refused', 1797843600, 1797843600)
            """)
        #expect(text.contains("\tsign-in: never\town Hevy: refused\n"))
        #expect(!text.contains("fingerprint-of-sams"))
    }

    /// Every way the server can end one, and one that a later server might add.
    @Test("account-list says in plain words how the last sign-in ended",
          arguments: SignInEnd.allCases.map(\.rawValue) + ["a_later_reason"])
    func howASignInEnded(reason: String) async throws {
        let text = try await list("INSERT INTO account (user_id, local_tag, joined_at) VALUES ('owner', '\(Self.tag)', 1)", """
            INSERT INTO sign_in (sign_in_id, user_id, created_at, last_used_at, ended_at, ended_reason)
            VALUES ('\(UUID().uuidString)', 'owner', 1797843600, 1797843600, 1797930000, '\(reason)')
            """)
        let words = [
            "signed_out": "signed out", "replaced": "a newer sign-in took over", "unused": "not used for 180 days",
            "expired": "a year old", "apple": "removed at Apple", "operator": "by a command",
            "closed": "the account was closed", "a_later_reason": "a_later_reason"
        ]
        let ending = try #require(words[reason], "\(reason) needs words")
        #expect(text.contains("\tsign-in: iPhone ended 2026-12-22T09:00:00Z (\(ending)), last used 2026-12-21T09:00:00Z\t"))
    }

    @Test("account-list says so when nobody plays or waits")
    func listsNobody() async throws {
        #expect(try await list() == """
            Players
            (none: the server makes the owner's account when it starts)

            Waiting to be let in
            (nobody)
            """)
    }

    @Test("account-list says when the shared keys have never been used")
    func sharedKeysNeverUsed() async throws {
        let text = try await list("""
            INSERT INTO account (user_id, local_tag, joined_at) VALUES ('owner', '\(Self.tag)', 1)
            """)
        #expect(text.contains("owner\tlabel: (none)\tApple Account: not linked\tsign-in: never\tshared keys last used: never\n"))
    }

    @Test("account-list only looks: it makes no database, and migrates none")
    func listOnlyLooks() async throws {
        try await AccountDataFixture.inFolder { folder in
            let missing = folder.appendingPathComponent("mistyped.sqlite").path
            #expect(throws: IronroadDatabase.OpenError.notFound(missing)) { try AccountList.read(databasePath: missing) }

            let path = folder.appendingPathComponent("older.sqlite").path
            let older = try DatabaseQueue(path: path)
            try IronroadDatabase.migrator.migrate(older, upTo: "v86-accounts")
            try older.close()
            let bytes = try Data(contentsOf: URL(fileURLWithPath: path))
            let error = #expect(throws: AccountList.ReadError.self) { try AccountList.read(databasePath: path) }
            #expect(error.map { "\($0)" }?.contains("Start this build of the server") == true)
            #expect(try Data(contentsOf: URL(fileURLWithPath: path)) == bytes)
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["older.sqlite"])
        }
    }
}
