import Foundation
import GRDB
import IronroadCore
import Testing

@testable import IronroadPersistence
@testable import IronroadServer

/// What a player's own "Delete my account" does to the database, on two players
/// with a row in every table. `AccountDeletionRouteTests` has the request.
@Suite("Deleting an account from the app")
struct SQLiteAccountDeletionStoreTests {
    private typealias Fixture = AccountDataFixture
    private struct Cut: Error {}

    private static let friend = Fixture.friend
    private static let asked = Fixture.day(1)
    private static let anHourLater = asked.addingTimeInterval(3_600)
    private static func subject(_ user: UserID) throws -> AppleSubject { try #require(AppleSubject("apple-of-\(user)")) }

    private struct Server {
        let database: IronroadDatabase
        let store: SQLiteAccountDeletionStore
        let signIns: SQLiteSignInStore
        let path: String

        func close(_ user: UserID = friend, askedBy whose: UserID = friend) async throws -> AccountClosing {
            try await store.close(user, askedBy: subject(whose), at: asked)
        }

        /// The tables that hold anything of this player's.
        func tables(of user: UserID = friend) throws -> [String] {
            try Fixture.rows(of: user, in: database).filter { !$0.value.isEmpty }.keys.sorted()
        }

        func run(_ sql: String) async throws { try await database.writer.write { try $0.execute(sql: sql) } }

        /// The same database, with an erase that is cut short before it commits.
        var cutShort: SQLiteAccountDeletionStore {
            SQLiteAccountDeletionStore(database: database,
                                       erasure: SQLiteAccountErasure(database: database, beforeChecks: { _ in throw Cut() }))
        }
    }

    private func onServer(_ body: (Server) async throws -> Void) async throws {
        try await Fixture.inFolder { folder in
            let path = try await Fixture.copy(in: folder)
            let database = try IronroadDatabase(path: path)
            try await database.writer.write { db in
                for user in Fixture.users {
                    try db.execute(sql: """
                        UPDATE account SET apple_subject = ?, label = ?, closed_at = NULL, erase_requested_at = NULL WHERE user_id = ?
                        """, arguments: ["apple-of-\(user)", "Name of \(user)", user.rawValue])
                    #expect(db.changesCount == 1)
                }
            }
            try await body(Server(database: database, store: SQLiteAccountDeletionStore(database: database),
                                  signIns: SQLiteSignInStore(database: database), path: path))
        }
    }

    @Test("Closing ends every key and notification, deletes the Hevy key, unlinks Apple and marks the rows to go, in one step")
    func close() async throws {
        try await onServer { server in
            let phone = try await server.signIns.begin(for: Self.friend, on: .iPhone, at: Self.asked)
            let watch = try await server.signIns.beginOnWatch(for: Self.friend, at: Self.asked)
            let owners = try await server.signIns.begin(for: .owner, on: .iPhone, at: Self.asked)
            #expect(try server.tables().contains("hevy_connection"))

            #expect(try await server.close() == .closed)

            func opens(_ key: PersonalKey) async throws -> Bool {
                try await server.signIns.signIn(fingerprint: PersonalKey.fingerprint(of: key.text), scope: .read, at: Self.asked) != nil
            }
            #expect(try await !opens(phone.read))
            if case .watch(let read, _, _) = watch { #expect(try await !opens(read)) }
            #expect(try await opens(owners.read))
            for (what, sql) in [
                ("the account, marked", """
                    SELECT COUNT(*) = 0 FROM account WHERE user_id = 'friend' AND closed_at IS NOT NULL
                        AND erase_requested_at = \(Self.asked.timeIntervalSince1970) AND apple_subject IS NULL AND label IS NULL
                    """),
                ("notifications", "SELECT COUNT(*) FROM device_push_registration WHERE user_id = 'friend' AND enabled = 1"),
                ("Watch keys", "SELECT COUNT(*) FROM watch_key WHERE user_id = 'friend'"),
                ("the Hevy key", "SELECT COUNT(*) FROM hevy_connection WHERE user_id = 'friend'")
            ] {
                #expect(try await server.database.writer.read { try Int.fetchOne($0, sql: sql) } == 0, "\(what)")
            }
            #expect(try await server.signIns.players() == [.owner])
        }
    }

    @Test("Another person's note, the owner and an account that is closed already change nothing")
    func refused() async throws {
        try await onServer { server in
            let before = try Fixture.contents(server.database)
            #expect(try await server.close(askedBy: .owner) == .notTheirs)
            #expect(try await server.close(.owner, askedBy: .owner) == .ownerStays)
            #expect(try await server.store.eraseRequested(at: Self.anHourLater) == 0)
            #expect(try Fixture.differences(before, Fixture.contents(server.database)).isEmpty)

            #expect(try await server.close() == .closed)
            let closed = try Fixture.contents(server.database)
            #expect(try await server.close() == .closedAlready)
            #expect(try Fixture.differences(closed, Fixture.contents(server.database)).isEmpty)
        }
    }

    @Test("Everything goes straight after, the account an hour later, and the other player's rows stay as they were")
    func erase() async throws {
        try await onServer { server in
            let owners = try Fixture.rows(of: .owner, in: server.database)
            let schema = try Fixture.schema(server.database)
            #expect(try await server.close() == .closed)

            #expect(try await server.store.eraseRequested(at: Self.asked) == 0)
            #expect(try server.tables() == ["account"])
            // The same again finds nothing to do, and the row is not due yet.
            #expect(try await server.store.eraseRequested(at: Self.anHourLater.addingTimeInterval(-1)) == 0)
            #expect(try server.tables() == ["account"])

            #expect(try await server.store.eraseRequested(at: Self.anHourLater) == 1)
            #expect(try server.tables() == [])
            #expect(try await server.store.eraseRequested(at: Self.anHourLater) == 0)
            #expect(try Fixture.differences(owners, Fixture.rows(of: .owner, in: server.database)).isEmpty)
            #expect(try Fixture.schema(server.database) == schema)
            #expect(try await server.database.writer.read { try $0.foreignKeyViolations().next() == nil })
        }
    }

    @Test("One that is cut short leaves all or nothing, and the next pass finishes it")
    func cutShort() async throws {
        try await onServer { server in
            #expect(try await server.close() == .closed)
            let closed = try Fixture.contents(server.database)
            await #expect(throws: Cut.self) { try await server.cutShort.eraseRequested(at: Self.anHourLater) }
            #expect(try Fixture.differences(closed, Fixture.contents(server.database)).isEmpty)

            #expect(try await server.store.eraseRequested(at: Self.anHourLater) == 1)
            #expect(try server.tables() == [])
        }
    }

    @Test("Rows that a request under way writes after the erase go with the next pass")
    func lateWrite() async throws {
        try await onServer { server in
            #expect(try await server.close() == .closed)
            #expect(try await server.store.eraseRequested(at: Self.asked) == 0)
            try await server.run("""
                INSERT INTO account_usage_day (user_id, day, cpu_seconds, requests, jobs, sent_bytes)
                VALUES ('friend', '2027-01-16', 0, 1, 0, 0)
                """)
            // The account does not go before them, however late it is.
            #expect(try !SQLiteAccountErasure(database: server.database).removeAccount(Self.friend))
            #expect(try server.tables() == ["account", "account_usage_day"])

            #expect(try await server.store.eraseRequested(at: Self.anHourLater) == 1)
            #expect(try server.tables() == [])
        }
    }

    @Test("One player who cannot be erased does not keep the next one waiting")
    func oneFailure() async throws {
        try await onServer { server in
            let another = try UserID("another")
            try await server.run("""
                INSERT INTO account (user_id, local_tag, joined_at, closed_at, erase_requested_at)
                VALUES ('another', '\(String(repeating: "c", count: 64))', 1, 1, 1)
                """)
            #expect(try await server.close() == .closed)
            // `another` asked first and has only an account, so only the friend's erase is cut.
            await #expect(throws: Cut.self) { try await server.cutShort.eraseRequested(at: Self.anHourLater) }
            #expect(try server.tables(of: another) == [])
            #expect(try !server.tables().isEmpty)
        }
    }

    /// No rebuild of the file, so this is all `secure_delete` and the empty log.
    @Test("Nothing they wrote is left in the file or its log, with no rebuild")
    func fileBytes() async throws {
        try await onServer { server in
            func held(_ texts: [String]) throws -> [String] {
                let files = try [server.path, server.path + "-wal"].filter { FileManager.default.fileExists(atPath: $0) }
                    .map { try Data(contentsOf: URL(fileURLWithPath: $0)) }
                return texts.filter { text in files.contains { $0.range(of: Data(text.utf8)) != nil } }
            }
            #expect(try await server.database.writer.read { try Int.fetchOne($0, sql: "PRAGMA secure_delete") } == 1)
            let texts = ["Name of friend", "apple-of-friend", "Typed by friend", "Workout latest-friend", "Workout latest-owner"]
            #expect(try held(texts) == texts)
            #expect(try await server.close() == .closed)
            _ = try await server.store.eraseRequested(at: Self.asked)
            #expect(try held(texts) == ["Workout latest-owner"])
        }
    }

    @Test("What a player costs is not written down once their account is to go")
    func usage() async throws {
        try await onServer { server in
            let usage = SQLiteUsageStore(database: server.database)
            let count = UsageCount(accounts: [Self.friend: AccountUsage(requests: 1), .owner: AccountUsage(requests: 1)])
            #expect(try await server.close() == .closed)
            _ = try await server.store.eraseRequested(at: Self.asked)
            try await usage.add(count, at: Self.asked)
            #expect(try server.tables() == ["account"])
        }
    }
}
