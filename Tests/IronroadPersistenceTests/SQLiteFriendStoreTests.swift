import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

/// Everybody here is made up.
@Suite("Friends in the database")
struct SQLiteFriendStoreTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let (alex, rowan, sandy) = (UserID.owner, try! UserID("rowan"), try! UserID("sandy"))
    private static let unknown = FriendCode(typed: "BBBB-BBBB")!

    private struct Server {
        let database: IronroadDatabase
        let store: SQLiteFriendStore

        init(codes: [String]? = nil) throws {
            database = try IronroadDatabase.inMemory()
            let left = Codes(codes ?? [])
            store = codes == nil ? SQLiteFriendStore(database: database) : SQLiteFriendStore(database: database, makeCode: left.next)
            try database.writer.write { db in
                for (user, letter) in [(alex, "a"), (rowan, "b"), (sandy, "c")] {
                    try db.execute(sql: "INSERT INTO account (user_id, local_tag, joined_at) VALUES (?, ?, 1)",
                                   arguments: [user.rawValue, String(repeating: letter, count: 64)])
                }
            }
        }

        func run(_ sql: String) async throws { try await database.writer.write { try $0.execute(sql: sql) } }
        func count(_ table: String) async throws -> Int {
            try await database.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM \(table)") ?? 0 }
        }
        func close(_ user: UserID) async throws { try await run("UPDATE account SET closed_at = 2 WHERE user_id = '\(user)'") }

        /// `user` asks somebody they will call `name`.
        func code(from user: UserID, for name: String, at date: Date = now) async throws -> FriendCode {
            let requestID = UUID().uuidString.lowercased()
            #expect(try await store.invite(requestID: requestID, name: name, at: date, for: user) == .made)
            let made = try #require(try await store.friends(at: date, for: user).invitations.first { $0.requestID == requestID })
            return try #require(FriendCode(typed: made.code))
        }

        /// Alex and Rowan are friends. Returns what the two of them share.
        @discardableResult func befriend() async throws -> String {
            #expect(try await store.accept(code(from: alex, for: "Ro"), name: "Al", at: now, for: rowan) == .friends)
            return try #require(try await store.friends(at: now, for: alex).friends.first).linkID
        }

        func names(of user: UserID, at date: Date = now) async throws -> [String] {
            try await store.friends(at: date, for: user).friends.map(\.name)
        }
    }

    private final class Codes: @unchecked Sendable {
        private let lock = NSLock()
        private var left: [String]
        init(_ codes: [String]) { left = codes }
        func next() -> FriendCode { lock.withLock { FriendCode(typed: left.removeFirst())! } }
    }

    // MARK: Becoming friends

    @Test("Somebody who uses a code becomes a friend, and so does whoever made it, each by the other's own name for them")
    func accept() async throws {
        let server = try Server()
        let link = try await server.befriend()
        let (alex, rowan) = (try await server.store.friends(at: Self.now, for: Self.alex), try await server.store.friends(at: Self.now, for: Self.rowan))
        #expect(alex.friends.map(\.name) == ["Ro"] && rowan.friends.map(\.name) == ["Al"])
        #expect(alex.friends.map(\.linkID) == [link] && rowan.friends.map(\.linkID) == [link])
        #expect(alex.invitations.isEmpty)
        #expect(try await server.store.friends(at: Self.now, for: Self.sandy).friends.isEmpty, "Nobody else gained one")
    }

    @Test("An invitation sent again is the same one, and one sent again with another name is refused")
    func sameInvitation() async throws {
        let server = try Server(), id = UUID().uuidString.lowercased()
        #expect(try await server.store.invite(requestID: id, name: "Ro", at: Self.now, for: Self.alex) == .made)
        let first = try await server.store.friends(at: Self.now, for: Self.alex).invitations
        #expect(try await server.store.invite(requestID: id, name: "Ro", at: Self.now.addingTimeInterval(60), for: Self.alex) == .made)
        #expect(try await server.store.friends(at: Self.now, for: Self.alex).invitations == first)
        #expect(try await server.store.invite(requestID: id, name: "Sam", at: Self.now, for: Self.alex) == .nameChanged)
        // Another player's request may have the same id.
        #expect(try await server.store.invite(requestID: id, name: "Sam", at: Self.now, for: Self.rowan) == .made)
        #expect(try await server.count("friend_invitation") == 2)
    }

    @Test("A player can have twenty out at once, and one more when one is cancelled or runs out")
    func twenty() async throws {
        let server = try Server(), last = UUID().uuidString.lowercased()
        func one(more id: String = UUID().uuidString.lowercased(), at date: Date = Self.now, by user: UserID = Self.alex) async throws -> FriendInviting {
            try await server.store.invite(requestID: id, name: "Ro", at: date, for: user)
        }
        for _ in 1...19 { #expect(try await one() == .made) }
        #expect(try await one(more: last) == .made)
        #expect(try await one() == .tooMany)
        #expect(try await one(more: last) == .made, "It is one of the twenty")
        #expect(try await one(by: Self.rowan) == .made, "They are Alex's twenty")
        try await server.store.cancelInvitation(requestID: last, at: Self.now, for: Self.alex)
        #expect(try await one() == .made)
        #expect(try await one(at: Self.now.addingTimeInterval(FriendCode.life)) == .made)
        #expect(try await server.count("friend_invitation") == 1)
    }

    @Test("A code that is taken, or that made a friendship, is never made again")
    func freshCodes() async throws {
        let server = try Server(codes: ["BBBBBBBB", "BBBBBBBB", "CCCCCCCC", "BBBBBBBB", "CCCCCCCC", "DDDDDDDD"])
        let used = try await server.code(from: Self.alex, for: "Ro")
        #expect(try await server.code(from: Self.alex, for: "Sam").text == "CCCCCCCC")
        #expect(try await server.store.accept(used, name: "Al", at: Self.now, for: Self.rowan) == .friends)
        #expect(try await server.code(from: Self.alex, for: "Kit").text == "DDDDDDDD")
    }

    @Test("A code works for the last second of its fourteenth day, and not after it")
    func fourteenDays() async throws {
        let server = try Server(), end = Self.now.addingTimeInterval(14 * 86_400)
        let (first, second) = (try await server.code(from: Self.alex, for: "Ro"), try await server.code(from: Self.alex, for: "Sam"))
        #expect(try await server.store.friends(at: end.addingTimeInterval(-1), for: Self.alex).invitations.map(\.expiresAt) == [end, end])
        #expect(try await server.store.accept(first, name: "Al", at: end.addingTimeInterval(-1), for: Self.rowan) == .friends)
        #expect(try await server.store.friends(at: end, for: Self.alex).invitations.isEmpty)
        #expect(try await server.store.accept(second, name: "Al", at: end, for: Self.sandy) == .unknown)
        #expect(try await server.names(of: Self.sandy, at: end).isEmpty)
    }

    @Test("Every code that cannot be used gets one answer, whatever is wrong with it, and changes nothing")
    func unusableCodes() async throws {
        let server = try Server()
        let (used, cancelled, old, closed) = (try await server.code(from: Self.alex, for: "Ro"), try await server.code(from: Self.alex, for: "Kit"),
            try await server.code(from: Self.alex, for: "Kit", at: Self.now.addingTimeInterval(-FriendCode.life)),
            try await server.code(from: Self.rowan, for: "Sam"))
        #expect(try await server.store.accept(used, name: "Al", at: Self.now, for: Self.rowan) == .friends)
        let invitation = try #require(try await server.store.friends(at: Self.now, for: Self.alex).invitations.first { $0.code == cancelled.text })
        try await server.store.cancelInvitation(requestID: invitation.requestID, at: Self.now, for: Self.alex)
        try await server.close(Self.rowan)
        for code in [used, cancelled, old, closed, Self.unknown] {
            #expect(try await server.store.accept(code, name: "Someone", at: Self.now, for: Self.sandy) == .unknown)
        }
        #expect(try await server.count("friendship") == 2)
        #expect(try await server.names(of: Self.sandy).isEmpty)
    }

    @Test("A player cannot use their own code, and somebody else still can")
    func ownCode() async throws {
        let server = try Server()
        let code = try await server.code(from: Self.alex, for: "Ro")
        #expect(try await server.store.accept(code, name: "Me", at: Self.now, for: Self.alex) == .ownCode)
        #expect(try await server.names(of: Self.alex).isEmpty)
        #expect(try await server.store.accept(code, name: "Al", at: Self.now, for: Self.rowan) == .friends)
    }

    @Test("When two people use one code at once, one of them becomes a friend")
    func oneCodeTwice() async throws {
        let server = try Server()
        for _ in 1...10 {
            let code = try await server.code(from: Self.alex, for: "Someone")
            async let rowan = server.store.accept(code, name: "Al", at: Self.now, for: Self.rowan)
            async let sandy = server.store.accept(code, name: "Al", at: Self.now, for: Self.sandy)
            #expect(try await [rowan, sandy].filter { $0 == .friends }.count == 1)
            #expect(try await server.count("friendship") == 2)
            try await server.run("DELETE FROM friendship")
        }
    }

    @Test("Two who invited each other are friends once, with the names they had first")
    func bothInvited() async throws {
        let server = try Server()
        let (fromAlex, fromRowan) = (try await server.code(from: Self.alex, for: "Ro"), try await server.code(from: Self.rowan, for: "Alex the Great"))
        #expect(try await server.store.accept(fromAlex, name: "Al", at: Self.now, for: Self.rowan) == .friends)
        #expect(try await server.store.accept(fromRowan, name: "Rowan", at: Self.now, for: Self.alex) == .friends)
        #expect(try await [server.count("friendship"), server.count("friend_invitation")] == [2, 0])
        #expect(try await [server.names(of: Self.alex), server.names(of: Self.rowan)] == [["Ro"], ["Al"]])
        // Each sends theirs again.
        #expect(try await server.store.accept(fromAlex, name: "Al", at: Self.now, for: Self.rowan) == .friends)
        #expect(try await server.store.accept(fromRowan, name: "Rowan", at: Self.now, for: Self.alex) == .friends)
        #expect(try await server.count("friendship") == 2)
    }

    @Test("A code sent again because the answer was lost gets the same answer, until the friendship ends")
    func acceptedAgain() async throws {
        let server = try Server()
        let code = try await server.code(from: Self.alex, for: "Ro")
        for _ in 1...2 { #expect(try await server.store.accept(code, name: "Al", at: Self.now, for: Self.rowan) == .friends) }
        #expect(try await server.count("friendship") == 2)
        let link = try #require(try await server.store.friends(at: Self.now, for: Self.rowan).friends.first).linkID
        try await server.store.remove(linkID: link, at: Self.now, for: Self.alex)
        #expect(try await server.store.accept(code, name: "Al", at: Self.now, for: Self.rowan) == .unknown)
        #expect(try await server.count("friendship") == 0)
    }

    // MARK: Afterwards

    @Test("A new name is the player's own, and their friend's stays as it was")
    func rename() async throws {
        let server = try Server()
        let link = try await server.befriend()
        #expect(try await server.store.rename(linkID: link, to: "Rowan", at: Self.now, for: Self.alex))
        #expect(try await [server.names(of: Self.alex), server.names(of: Self.rowan)] == [["Rowan"], ["Al"]])
    }

    @Test("Either of them ends it for both, no record of it is left, and ending it again does nothing", arguments: [true, false])
    func remove(byAlex: Bool) async throws {
        let server = try Server()
        let link = try await server.befriend(), user = byAlex ? Self.alex : Self.rowan
        for _ in 1...2 { try await server.store.remove(linkID: link, at: Self.now, for: user) }
        #expect(try await [server.names(of: Self.alex), server.names(of: Self.rowan)] == [[], []])
        #expect(try await server.count("friendship") == 0)
    }

    @Test("Nobody else can rename or end a friendship, or cancel somebody's invitation, even with its id")
    func strangers() async throws {
        let server = try Server()
        let link = try await server.befriend()
        let id = UUID().uuidString.lowercased()
        #expect(try await server.store.invite(requestID: id, name: "Kit", at: Self.now, for: Self.alex) == .made)
        #expect(try await !server.store.rename(linkID: link, to: "Mine", at: Self.now, for: Self.sandy))
        try await server.store.remove(linkID: link, at: Self.now, for: Self.sandy)
        try await server.store.cancelInvitation(requestID: id, at: Self.now, for: Self.sandy)
        #expect(try await [server.names(of: Self.alex), server.names(of: Self.rowan)] == [["Ro"], ["Al"]])
        #expect(try await server.store.friends(at: Self.now, for: Self.alex).invitations.map(\.requestID) == [id])
    }

    // MARK: Accounts that close

    @Test("A closed account is in nobody's list, and is back in it if it is opened again")
    func closedAccount() async throws {
        let server = try Server()
        try await server.befriend()
        try await server.close(Self.rowan)
        #expect(try await server.names(of: Self.alex).isEmpty)
        try await server.run("UPDATE account SET closed_at = NULL")
        #expect(try await server.names(of: Self.alex) == ["Ro"])
    }

    @Test("A player whose account has just closed can neither read nor change anything")
    func closedCaller() async throws {
        let server = try Server()
        let link = try await server.befriend(), code = try await server.code(from: Self.sandy, for: "Al")
        try await server.close(Self.alex)
        let store = server.store, id = UUID().uuidString.lowercased(), (now, alex) = (Self.now, Self.alex)
        let attempts: [@Sendable () async throws -> Void] = [
            { _ = try await store.friends(at: now, for: alex) },
            { _ = try await store.invite(requestID: id, name: "Kit", at: now, for: alex) },
            { try await store.cancelInvitation(requestID: id, at: now, for: alex) },
            { _ = try await store.accept(code, name: "Sam", at: now, for: alex) },
            { _ = try await store.rename(linkID: link, to: "Rowan", at: now, for: alex) },
            { try await store.remove(linkID: link, at: now, for: alex) }
        ]
        for attempt in attempts {
            await #expect(throws: SQLiteFriendStore.StoreError.noOpenAccount) { try await attempt() }
        }
        #expect(try await [server.count("friendship"), server.count("friend_invitation")] == [2, 1])
    }

    /// Whichever is first, nobody is left looking at a closed account.
    @Test("A code used while the account that made it closes shows nobody that account")
    func acceptedWhileClosing() async throws {
        for _ in 1...10 {
            let server = try Server()
            let code = try await server.code(from: Self.alex, for: "Ro")
            async let accepted = server.store.accept(code, name: "Al", at: Self.now, for: Self.rowan)
            async let closed: Void = server.close(Self.alex)
            let (answer, _) = try await (accepted, closed)
            #expect(try await server.names(of: Self.rowan).isEmpty)
            #expect(try await server.count("friendship") == (answer == .friends ? 2 : 0))
        }
    }

    // MARK: The tables

    @Test("The migration makes both tables, puts nothing in them, and they hold these columns alone")
    func migration() throws {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue, upTo: "v103-friends")
        try queue.read { (db: Database) throws in
            for (table, columns) in [
                ("friendship", ["user_id", "friend_id", "link_id", "name", "made_at", "accepted_code"]),
                ("friend_invitation", ["code", "user_id", "request_id", "name", "made_at", "expires_at"])
            ] {
                #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table)") == 0)
                #expect(try db.columns(in: table).map(\.name) == columns, "Anything new here is something new kept about two players")
            }
        }
    }

    @Test("Each rule in the tables refuses the row that breaks it", arguments: [
        ("a friend of oneself", "friendship VALUES ('sandy', 'sandy', id(2), 'Me', 1, NULL)"),
        ("friends twice", "friendship VALUES ('owner', 'rowan', id(2), 'Ro', 1, NULL)"),
        ("two friends by one id", "friendship VALUES ('owner', 'sandy', id(1), 'Sam', 1, NULL)"),
        ("a friend with no account", "friendship VALUES ('owner', 'stranger', id(2), 'Who', 1, NULL)"),
        ("a friend with no name", "friendship VALUES ('owner', 'sandy', id(2), '', 1, NULL)"),
        ("too long a name", "friendship VALUES ('owner', 'sandy', id(2), printf('%041d', 0), 1, NULL)"),
        ("a code that is no code", "friendship VALUES ('owner', 'sandy', id(2), 'Sam', 1, 'BBBB')"),
        ("one code used twice", "friendship VALUES ('owner', 'sandy', id(2), 'Sam', 1, 'BBBBBBBB')"),
        ("one code, two invitations", "friend_invitation VALUES ('CCCCCCCC', 'rowan', id(4), 'Al', 1, 2)"),
        ("one request, two invitations", "friend_invitation VALUES ('DDDDDDDD', 'owner', id(3), 'Al', 1, 2)"),
        ("an invitation from nobody", "friend_invitation VALUES ('DDDDDDDD', 'stranger', id(4), 'Al', 1, 2)")
    ])
    func rules(name: String, row: String) throws {
        try Server().database.writer.write { db in
            func insert(_ row: String) throws {
                try db.execute(sql: "INSERT INTO " + row.replacing(#/id\((\d)\)/#) { "'00000000-0000-4000-8000-00000000000\($0.1)'" })
            }
            try insert("friendship VALUES ('owner', 'rowan', id(1), 'Ro', 1, NULL)")
            try insert("friendship VALUES ('rowan', 'owner', id(1), 'Al', 1, 'BBBBBBBB')")
            try insert("friend_invitation VALUES ('CCCCCCCC', 'owner', id(3), 'Sam', 1, 2)")
            let error = #expect(throws: DatabaseError.self, "\(name)") { try insert(row) }
            #expect(error?.resultCode == .SQLITE_CONSTRAINT)
        }
    }
}
