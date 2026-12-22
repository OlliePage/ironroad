import Foundation
import GRDB
import IronroadCore
import Testing

@testable import IronroadPersistence

@Suite("Operator item grant")
struct SQLiteOperatorItemGrantStoreTests {
    private static let now = Date(timeIntervalSince1970: 1_791_100_000)

    private func held(_ database: IronroadDatabase, user: UserID = .owner, item: String) throws -> Int? {
        try database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT quantity FROM bag_item WHERE user_id = ? AND item_id = ?",
                             arguments: [user.rawValue, item])
        }
    }

    private func auditRows(_ database: IronroadDatabase) throws -> Int {
        try database.writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM operator_item_grant") ?? 0 }
    }

    @Test("A grant adds to what the bag already holds and reports the new total")
    func grantAddsToExistingStack() throws {
        let database = try IronroadDatabase.inMemory()
        try database.writer.write { db in
            try bagAdjust(db, item: "lamp_lesser", by: 2, at: Self.now, for: .owner)
        }
        let grant = try SQLiteOperatorItemGrantStore(database: database)
            .grant(item: "lamp_lesser", quantity: 3, operationID: "ollie-lamps", at: Self.now, for: .owner)
        #expect(grant.quantity == 5)
        #expect(grant.granted == 3)
        #expect(try held(database, item: "lamp_lesser") == 5)
    }

    @Test("Repeating the same grant adds again and records each one")
    func repeatGrantsAgain() throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteOperatorItemGrantStore(database: database)
        _ = try store.grant(item: "lamp_lesser", quantity: 3, operationID: "same-name", at: Self.now, for: .owner)
        let second = try store.grant(item: "lamp_lesser", quantity: 3, operationID: "same-name", at: Self.now, for: .owner)
        #expect(second.quantity == 6)
        #expect(try auditRows(database) == 2)
    }

    @Test("An unknown item is refused with close matches and nothing written")
    func unknownItemWritesNothing() throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteOperatorItemGrantStore(database: database)
        #expect(throws: SQLiteOperatorItemGrantStore.GrantError.unknownItem(suggestions: ["lamp_lesser"])) {
            try store.grant(item: "lamp_lessor", quantity: 3, operationID: "typo", at: Self.now, for: .owner)
        }
        #expect(try held(database, item: "lamp_lessor") == nil)
        #expect(try auditRows(database) == 0)
    }

    @Test("A grant reaches only the named account")
    func grantIsUserScoped() throws {
        let database = try IronroadDatabase.inMemory()
        let other = try UserID("friend")
        _ = try SQLiteOperatorItemGrantStore(database: database)
            .grant(item: "lamp_radiant", quantity: 1, operationID: "friend-only", at: Self.now, for: other)
        #expect(try held(database, user: other, item: "lamp_radiant") == 1)
        #expect(try held(database, item: "lamp_radiant") == nil)
    }

    /// `list-users` would not show where the item went, and nobody could open
    /// the bag it was in.
    @Test("Once there are accounts, a grant to anyone without one is refused and nothing is written")
    func grantNeedsAnAccount() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteOperatorItemGrantStore(database: database)
        try await SQLiteAccountStore(database: database).prepareOwner(readKey: "any key", at: Self.now)
        let friend = try UserID("friend"), mistyped = try UserID("onwer")
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO account (user_id, local_tag, joined_at) VALUES ('friend', ?, 1)",
                           arguments: [String(repeating: "f", count: 64)])
        }
        #expect(throws: SQLiteOperatorItemGrantStore.GrantError.unknownUser) {
            try store.grant(item: "lamp_lesser", quantity: 1, operationID: "typo", at: Self.now, for: mistyped)
        }
        #expect(try held(database, user: mistyped, item: "lamp_lesser") == nil)
        #expect(try auditRows(database) == 0)

        for user in [UserID.owner, friend] {
            #expect(try store.grant(item: "lamp_lesser", quantity: 1, operationID: "right", at: Self.now, for: user).quantity == 1)
        }
        #expect(try auditRows(database) == 2)
    }

    @Test("Known users are the accounts, whatever rows there are for anyone else")
    func knownUsersAreTheAccounts() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteOperatorItemGrantStore(database: database)
        // A slip from before there were accounts.
        _ = try store.grant(item: "lamp_lesser", quantity: 1, operationID: "seed", at: Self.now, for: try UserID("mistyped"))
        try await SQLiteAccountStore(database: database).prepareOwner(readKey: "any key", at: Self.now)
        _ = try store.grant(item: "coins", quantity: 10, operationID: "seed", at: Self.now, for: .owner)
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO account (user_id, local_tag, joined_at) VALUES ('new-here', ?, 1)",
                           arguments: [String(repeating: "n", count: 64)])
        }
        let users = try store.knownUsers()
        #expect(users.map(\.user) == ["new-here", "owner"])
        #expect(users.map(\.bagItems) == [0, 1])
        #expect(users.map(\.tables).first == 1)
    }

    /// A copy that no server has started on yet, say.
    @Test("Until there is an account, known users are read from every user-scoped table")
    func knownUsersListsEveryAccount() throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteOperatorItemGrantStore(database: database)
        _ = try store.grant(item: "coins", quantity: 10, operationID: "seed", at: Self.now, for: .owner)
        _ = try store.grant(item: "lamp_lesser", quantity: 1, operationID: "seed", at: Self.now, for: try UserID("friend"))
        let users = try store.knownUsers()
        #expect(users.map(\.user) == ["friend", "owner"])
        #expect(users.allSatisfy { $0.bagItems == 1 })
    }

    /// An empty database made at a mistyped path would list `owner`, and pass
    /// for a real server with nothing in it.
    @Test("Listing users refuses a database that is not there, and makes none")
    func knownUsersNeedsADatabase() async throws {
        try await AccountDataFixture.inFolder { folder in
            let path = folder.appendingPathComponent("mistyped.sqlite").path
            #expect(throws: IronroadDatabase.OpenError.notFound(path)) {
                try SQLiteOperatorItemGrantStore.knownUsers(databasePath: path)
            }
            let made = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            #expect(made == [])
        }
    }

    @Test("Granting refuses a database that is not there, and makes none; one that is there gets the item")
    func grantingNeedsADatabase() async throws {
        try await AccountDataFixture.inFolder { folder in
            let mistyped = folder.appendingPathComponent("mistyped.sqlite").path
            #expect(throws: IronroadDatabase.OpenError.notFound(mistyped)) {
                try SQLiteOperatorItemGrantStore(databasePath: mistyped)
            }
            let made = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            #expect(made == [])

            // As on the server: the running process holds it open as well.
            let path = folder.appendingPathComponent("ironroad.sqlite").path
            let running = try IronroadDatabase(path: path)
            let grant = try SQLiteOperatorItemGrantStore(databasePath: path)
                .grant(item: "lamp_lesser", quantity: 2, operationID: "test", at: Date(timeIntervalSince1970: 1_788_270_000), for: .owner)
            #expect(grant.quantity == 2)
            #expect(try await SQLiteOperatorItemGrantStore(database: running).knownUsers().first?.bagItems == 1)
        }
    }

    @Test("Listing users reads an older database without migrating it")
    func knownUsersLeavesAnOlderDatabase() async throws {
        try await AccountDataFixture.inFolder { folder in
            let path = folder.appendingPathComponent("older.sqlite").path
            let older = try DatabaseQueue(path: path)
            try IronroadDatabase.migrator.migrate(older, upTo: "v68-operator-item-grant")
            try older.close()
            let bytes = try Data(contentsOf: URL(fileURLWithPath: path))
            #expect(try SQLiteOperatorItemGrantStore.knownUsers(databasePath: path).map(\.user) == ["owner"])
            #expect(try Data(contentsOf: URL(fileURLWithPath: path)) == bytes)
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["older.sqlite"])
        }
    }
}
