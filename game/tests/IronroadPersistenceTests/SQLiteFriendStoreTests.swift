import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

/// Everybody here is made up.
@Suite("Everybody who plays, in the database")
struct SQLiteFriendStoreTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let (alex, rowan, sandy) = (UserID.owner, try! UserID("rowan"), try! UserID("sandy"))

    private struct Server {
        let database: IronroadDatabase
        let store: SQLiteFriendStore

        init() throws {
            database = try IronroadDatabase.inMemory()
            store = SQLiteFriendStore(database: database)
            try database.writer.write { db in
                for (index, user) in [alex, rowan, sandy].enumerated() {
                    try db.execute(sql: "INSERT INTO account (user_id, local_tag, joined_at) VALUES (?, ?, ?)",
                                   arguments: [user.rawValue, String(repeating: "\(index)", count: 64), index])
                }
            }
        }

        func run(_ sql: String) async throws { try await database.writer.write { try $0.execute(sql: sql) } }
        func friends(of user: UserID) async throws -> FriendsPayload { try await store.friends(at: now, for: user) }
    }

    // MARK: Who sees whom

    @Test("Everybody with an account sees everybody else with one, in the order they joined")
    func everybody() async throws {
        let server = try Server()
        for (user, name) in [(Self.alex, "Alex"), (Self.rowan, "Ro")] { try await server.store.setName(name, at: Self.now, for: user) }
        #expect(try await server.friends(of: Self.alex).friends.map(\.name) == ["Ro", "New player"])
        #expect(try await server.friends(of: Self.rowan).friends.map(\.name) == ["Alex", "New player"])
        #expect(try await server.friends(of: Self.sandy).friends.map(\.name) == ["Alex", "Ro"])
    }

    @Test("Somebody still waiting, closed or being deleted is in nobody's list, and an account that is opened again is back in it")
    func onlyOpenAccounts() async throws {
        let server = try Server()
        try await server.store.setName("Ro", at: Self.now, for: Self.rowan)
        try await server.run("INSERT INTO join_request (words, apple_subject, requested_at) VALUES ('amber otter', 'somebody', 1)")
        #expect(try await server.friends(of: Self.alex).friends.count == 2)
        try await server.run("UPDATE account SET closed_at = 2 WHERE user_id = 'rowan'")
        try await server.run("UPDATE account SET closed_at = 2, erase_requested_at = 2 WHERE user_id = 'sandy'")
        let alone = try await server.friends(of: Self.alex)
        #expect(alone.friends.isEmpty && alone.you.totalLevel == Skill.allCases.count)
        try await server.run("UPDATE account SET closed_at = NULL WHERE user_id = 'rowan'")
        #expect(try await server.friends(of: Self.alex).friends.map(\.name) == ["Ro"])
    }

    @Test("A player whose account has just closed can neither read nor change anything")
    func closedCaller() async throws {
        let server = try Server()
        try await server.run("UPDATE account SET closed_at = 2 WHERE user_id = 'owner'")
        await #expect(throws: SQLiteFriendStore.StoreError.noOpenAccount) { try await server.friends(of: Self.alex) }
        await #expect(throws: SQLiteFriendStore.StoreError.noOpenAccount) {
            try await server.store.setName("Alex", at: Self.now, for: Self.alex)
        }
        await #expect(throws: SQLiteFriendStore.StoreError.noOpenAccount) {
            try await server.store.setOutfitSharing(true, for: Self.alex)
        }
        #expect(try await server.database.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM player_name") } == 0)
    }

    // MARK: Names

    @Test("What Ollie let a player in as is offered to that player alone, until they choose a name")
    func suggestion() async throws {
        let server = try Server()
        try await server.run("UPDATE account SET label = 'Ro from work' WHERE user_id = 'rowan'")
        let before = try await server.friends(of: Self.rowan)
        #expect(before.name == nil && before.suggestedName == "Ro from work")
        let others = try await server.friends(of: Self.alex)
        #expect(others.suggestedName == nil && others.friends.map(\.name) == ["New player", "New player"])
        try await server.store.setName("Ro", at: Self.now, for: Self.rowan)
        let after = try await server.friends(of: Self.rowan)
        #expect(after.name == "Ro" && after.suggestedName == nil)
        try await server.run("UPDATE account SET label = 'sandy@example.com' WHERE user_id = 'sandy'")
        #expect(try await server.friends(of: Self.sandy).suggestedName == nil, "An email address is nobody's name")
    }

    @Test("Two players may go by one name, and are still two")
    func oneNameTwice() async throws {
        let server = try Server()
        for user in [Self.rowan, Self.sandy] { try await server.store.setName("Sam", at: Self.now, for: user) }
        #expect(try await server.friends(of: Self.alex).friends.map(\.name) == ["Sam", "Sam"])
    }

    // MARK: The table

    @Test("The migration makes the table with nobody in it, and it holds these columns alone")
    func migration() throws {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue, upTo: "v103-player-name")
        try queue.read { (db: Database) throws in
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM player_name") == 0)
            #expect(try db.columns(in: "player_name").map(\.name) == ["user_id", "name", "set_at"])
        }
    }

    @Test("Each rule in the table refuses the row that breaks it", arguments: [
        ("a name for nobody", "('stranger', 'Who', 1)"), ("no name", "('rowan', '', 1)"),
        ("too long a name", "('rowan', printf('%041d', 0), 1)"), ("two names", "('owner', 'Al', 1)")
    ])
    func rules(name: String, row: String) throws {
        try Server().database.writer.write { db in
            try db.execute(sql: "INSERT INTO player_name VALUES ('owner', 'Alex', 1)")
            let error = #expect(throws: DatabaseError.self, "\(name)") { try db.execute(sql: "INSERT INTO player_name VALUES " + row) }
            #expect(error?.resultCode == .SQLITE_CONSTRAINT)
        }
    }
}
