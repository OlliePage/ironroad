import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

/// A key is only ever handed to `#expect` as a `WatchKey`, which does not
/// print itself, or as a yes or no.
@Suite("The Watch's key")
struct SQLiteWatchKeyStoreTests {
    /// 9:00 on 26 December 2026, in UTC.
    private static let now = Date(timeIntervalSince1970: 1_798_275_600)
    private static func day(_ days: Double) -> Date { now.addingTimeInterval(days * 86_400) }
    private static let friend = AccountDataFixture.friend
    /// What is kept of the app-write key that asks. Whether it is still in use
    /// is for the server to say, which knows the shared keys.
    private static let iPhone = PersonalKey.fingerprint(of: "an app-write key")

    /// A server's database with two players, `owner` and `friend`.
    private struct Server {
        let database: IronroadDatabase
        let signIns: SQLiteSignInStore
        let store: SQLiteWatchKeyStore

        init(_ database: IronroadDatabase) throws {
            self.database = database
            signIns = SQLiteSignInStore(database: database)
            store = SQLiteWatchKeyStore(database: database)
            try database.writer.write { db in
                for (user, letter) in [(UserID.owner, "a"), (friend, "b")] {
                    try db.execute(sql: "INSERT INTO account (user_id, local_tag, joined_at) VALUES (?, ?, 1)",
                        arguments: [user.rawValue, String(repeating: letter, count: 64)])
                }
            }
        }

        /// Signs a player in, and answers as whom their iPhone then asks.
        func signIn(_ user: UserID = .owner, at date: Date = now) async throws -> Caller {
            let keys = try await signIns.begin(for: user, at: date)
            let fingerprint = PersonalKey.fingerprint(of: keys.appWrite.text)
            let open = try #require(try await signIns.signIn(fingerprint: fingerprint, scope: .appWrite, at: date))
            return Caller(user: user, signInID: open.id)
        }

        func make(_ caller: Caller, at date: Date = now) async throws -> WatchKey {
            try #require(try await store.makeWatchKey(for: caller, madeBy: iPhone, at: date))
        }

        func open(_ key: WatchKey, at date: Date = now) async throws -> OpenWatchKey? {
            try await store.watchKey(fingerprint: WatchKey.fingerprint(of: key.text), at: date)
        }

        func works(_ key: WatchKey, at date: Date = now) async throws -> Bool { try await open(key, at: date) != nil }

        func count(_ sql: String) async throws -> Int? { try await database.writer.read { try Int.fetchOne($0, sql: sql) } }
        func rows() async throws -> Int? { try await count("SELECT COUNT(*) FROM watch_key") }
        func run(_ sql: String) async throws { try await database.writer.write { try $0.execute(sql: sql) } }
    }

    /// The owner's iPhone with a shared key, which belongs to no sign-in.
    private static let sharedKey = Caller(user: .owner, signInID: nil)

    private func server() throws -> Server { try Server(.inMemory()) }

    // MARK: The table

    @Test("The migration adds one empty table to a database that is in use, and to a new one")
    func migration() throws {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue, upTo: "v91-account-usage")
        try queue.write { db in
            #expect(try !db.tableExists("watch_key"))
            try db.execute(sql: """
                INSERT INTO account (user_id, local_tag, joined_at) VALUES ('owner', '\(String(repeating: "a", count: 64))', 1);
                INSERT INTO sign_in (sign_in_id, user_id, created_at, last_used_at)
                VALUES ('00000000-0000-4000-8000-000000000001', 'owner', 1, 1);
                INSERT INTO access_key VALUES (zeroblob(32), 'owner', '00000000-0000-4000-8000-000000000001', 'app_write');
                """)
        }
        try IronroadDatabase.migrator.migrate(queue, upTo: "v92-watch-key")
        try queue.read { db in
            let rows = try ["watch_key", "account", "sign_in", "access_key"].map { try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \($0)") }
            #expect(rows == [0, 1, 1, 1])
            #expect(try String.fetchAll(db, sql: "PRAGMA foreign_key_check").isEmpty)
        }
        let columns = try IronroadDatabase.inMemory().writer.read { try $0.columns(in: "watch_key").map(\.name) }
        #expect(columns == ["key_hash", "user_id", "made_by", "sign_in_id", "is_own", "created_at", "last_used_at"])
    }

    @Test("Each rule in the table refuses the row that breaks it", arguments: [
        ("two keys an iPhone asked for", "('owner', randomblob(32), randomblob(32), NULL, 1, NULL)"),
        ("one key for two players", "('friend', zeroblob(32), randomblob(32), NULL, 1, NULL)"),
        ("a key for nobody", "('stranger', randomblob(32), randomblob(32), NULL, 1, NULL)"),
        ("a key that is not 32 bytes", "('friend', randomblob(31), randomblob(32), NULL, 1, NULL)"),
        ("a key kept as text, as nobody ever should", "('friend', 'irw1_012345678901234567890123456', randomblob(32), NULL, 1, NULL)"),
        ("nothing about what made it", "('friend', randomblob(32), NULL, NULL, 1, NULL)"),
        ("what made it kept as text", "('friend', randomblob(32), 'irk1_012345678901234567890123456', NULL, 1, NULL)"),
        ("a Watch's own key with no sign-in", "('friend', randomblob(32), randomblob(32), NULL, 1, NULL)"),
        ("a sign-in there never was", "('friend', randomblob(32), randomblob(32), '00000000-0000-4000-8000-000000000009', 1, NULL)")
    ])
    func rules(name: String, values: String) throws {
        try server().database.writer.write { db in
            func insert(_ values: String, isOwn: Bool) throws {
                try db.execute(sql: """
                    INSERT INTO watch_key (is_own, user_id, key_hash, made_by, sign_in_id, created_at, last_used_at)
                    VALUES (\(isOwn ? 1 : 0), \(values.dropFirst())
                    """)
            }
            try insert("('owner', zeroblob(32), randomblob(32), NULL, 1, NULL)", isOwn: false)
            let error = #expect(throws: DatabaseError.self, "\(name)") { try insert(values, isOwn: name.contains("own key")) }
            #expect(error?.resultCode == .SQLITE_CONSTRAINT)
        }
    }

    // MARK: Making

    @Test("A key says whose it is, what made it and which sign-in it goes with, and that it has not been used")
    func made() async throws {
        let server = try server()
        let shared = try await server.make(Self.sharedKey)
        #expect(try await server.open(shared) == OpenWatchKey(user: .owner, signInID: nil, madeBy: Self.iPhone, lastUsedAt: nil))
        let caller = try await server.signIn(Self.friend)
        let own = try await server.make(caller)
        #expect(try await server.open(own)
            == OpenWatchKey(user: Self.friend, signInID: caller.signInID, madeBy: Self.iPhone, lastUsedAt: nil))
    }

    @Test("Half a key, a changed one and one nobody made open nothing, and it is never taken for a player's own")
    func wrongKeys() async throws {
        let server = try server()
        let key = try await server.make(Self.sharedKey)
        for wrong in [String(key.text.prefix(24)), key.text + "A", key.text.lowercased(), "irw1_", WatchKey().text] {
            let opens = try await server.store.watchKey(fingerprint: WatchKey.fingerprint(of: wrong), at: Self.now) != nil
            #expect(!opens)
        }
        for scope in [AppAuthenticator.Scope.read, .appWrite, .notificationWrite, .contentPublish, .operator] {
            #expect(try await server.signIns.signIn(fingerprint: WatchKey.fingerprint(of: key.text), scope: scope, at: Self.now) == nil)
        }
    }

    @Test("The database file holds fingerprints, and nowhere the key")
    func onlyFingerprints() async throws {
        try await AccountDataFixture.inFolder { folder in
            let server = try Server(IronroadDatabase(path: folder.appendingPathComponent("server.sqlite").path))
            let key = try await server.make(Self.sharedKey)
            let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                .map { try Data(contentsOf: $0) }
            func isKept(_ bytes: Data) -> Bool { files.contains { $0.range(of: bytes) != nil } }
            let random = String(key.text.dropFirst("irw1_".count))
            let bytes = try #require(Data(base64Encoded: random.replacing("-", with: "+").replacing("_", with: "/") + "="))
            #expect(isKept(WatchKey.fingerprint(of: key.text)))
            #expect(!isKept(Data(random.utf8)) && !isKept(bytes))
        }
    }

    @Test("A new key takes over from the one before, unused, and touches no other player's")
    func takesOver() async throws {
        let server = try server()
        let theirs = try await server.make(server.signIn(Self.friend))
        let earlier = try await server.make(Self.sharedKey)
        try await server.store.noteWatchKeyUse(for: .owner, at: Self.now)
        let later = try await server.make(Self.sharedKey, at: Self.day(1))
        #expect(try await !server.works(earlier))
        #expect(try await server.open(later)?.lastUsedAt == nil)
        #expect(try await server.works(theirs))
        #expect(try await server.rows() == 2)
    }

    /// The iPhone asked, lost its signal and was signed in again before the
    /// first request arrived.
    @Test("A request from a sign-in that has since ended makes nothing, and leaves the new sign-in's key working")
    func lateRequest() async throws {
        let server = try server()
        let earlier = try await server.signIn()
        let key = try await server.make(server.signIn(at: Self.day(1)), at: Self.day(1))
        #expect(try await server.store.makeWatchKey(for: earlier, madeBy: Self.iPhone, at: Self.day(1)) == nil)
        #expect(try await server.works(key, at: Self.day(1)))
        #expect(try await server.rows() == 1)
    }

    @Test("Nor does one from a sign-in that has run out, from another player's, or for an account that is closed or gone")
    func nobodyToMakeItFor() async throws {
        let server = try server()
        func isRefused(_ caller: Caller, at date: Date = Self.now) async throws -> Bool {
            try await server.store.makeWatchKey(for: caller, madeBy: Self.iPhone, at: date) == nil
        }
        let caller = try await server.signIn(Self.friend)
        let key = try await server.make(caller)
        #expect(try await isRefused(caller, at: Self.day(180)))
        #expect(try await isRefused(Caller(user: .owner, signInID: caller.signInID)))
        #expect(try await isRefused(Caller(user: UserID("stranger"), signInID: nil)))
        #expect(try await server.works(key))

        try await server.run("UPDATE account SET closed_at = 1")
        #expect(try await isRefused(caller))
        #expect(try await isRefused(Self.sharedKey))
        #expect(try await server.rows() == 1)
    }

    @Test("Making one that fails halfway leaves the earlier key working, and its error shows no key or fingerprint")
    func failsHalfway() async throws {
        let server = try server()
        let key = try await server.make(Self.sharedKey)
        // The new row is refused, after the earlier one has gone.
        try await server.run("CREATE TRIGGER full BEFORE INSERT ON watch_key BEGIN SELECT RAISE(ABORT, 'no room'); END")
        let error = await #expect(throws: DatabaseError.self) { try await server.make(Self.sharedKey) }
        let words = error.map { "\($0) \(String(reflecting: $0))" } ?? ""
        #expect(words.contains("no room") && words.contains("watch_key"))
        #expect(!words.contains("x'") && !words.contains("X'") && !words.contains("irw1_"))
        #expect(try await server.works(key))
    }

    @Test("However many requests arrive at once, exactly one key is left, and it works")
    func atTheSameInstant() async throws {
        try await AccountDataFixture.inFolder { folder in
            let server = try Server(IronroadDatabase(path: folder.appendingPathComponent("server.sqlite").path))
            let keys = try await withThrowingTaskGroup(of: WatchKey.self) { group in
                for _ in 0..<20 { group.addTask { try await server.make(Self.sharedKey) } }
                return try await group.reduce(into: []) { $0.append($1) }
            }
            var working = 0
            for key in keys where try await server.works(key) { working += 1 }
            #expect(working == 1)
            #expect(try await server.rows() == 1)
        }
    }

    // MARK: Ending with the sign-in

    @Test("A sign-in's key stops when the sign-in ends, whatever the reason", arguments: SignInEnd.allCases)
    func endsWithSignIn(reason: SignInEnd) async throws {
        let server = try server()
        let key = try await server.make(server.signIn())
        let theirs = try await server.make(server.signIn(Self.friend))
        #expect(try await server.signIns.end(for: .owner, because: reason, at: Self.now))
        #expect(try await !server.works(key))
        #expect(try await server.works(theirs))
        #expect(try await server.rows() == 1)
    }

    /// Someone who has gone back to a setup code can still have an old sign-in
    /// open, and that may be signed out or run out long after.
    @Test("One made with a shared key stops when the player is signed in or out as a whole, and not when some sign-in ends",
          arguments: SignInEnd.allCases)
    func sharedKeysOwn(reason: SignInEnd) async throws {
        let server = try server()
        let signIn = try await server.signIn()
        let key = try await server.make(Self.sharedKey)
        #expect(try await server.signIns.end(signIn.signInID, for: .owner, because: reason, at: Self.now))
        #expect(try await server.works(key))
        _ = try await server.signIns.end(for: .owner, because: reason, at: Self.now)
        #expect(try await !server.works(key))
        #expect(try await server.rows() == 0)
    }

    @Test("Signing in stops a key that was made with a shared key")
    func signingIn() async throws {
        let server = try server()
        let key = try await server.make(Self.sharedKey)
        _ = try await server.signIn(Self.friend)
        #expect(try await server.works(key))
        _ = try await server.signIn()
        #expect(try await !server.works(key))
        #expect(try await server.rows() == 0)
    }

    @Test("Signing out a player who has no sign-in open still stops their Watch's key")
    func noSignInOpen() async throws {
        let server = try server()
        let key = try await server.make(Self.sharedKey)
        #expect(try await !server.signIns.end(for: .owner, because: .operator, at: Self.now))
        #expect(try await !server.works(key))
        #expect(try await server.rows() == 0)
    }

    @Test("A late sign-out of a sign-in that has been replaced leaves the current key working")
    func lateSignOut() async throws {
        let server = try server()
        let earlier = try await server.signIn()
        let current = try await server.make(server.signIn())
        #expect(try await !server.signIns.end(earlier.signInID, for: .owner, because: .signedOut, at: Self.now))
        #expect(try await server.works(current))

        // And one that comes when no sign-in is open at all.
        #expect(try await server.signIns.end(for: .owner, because: .signedOut, at: Self.now))
        let shared = try await server.make(Self.sharedKey)
        #expect(try await !server.signIns.end(earlier.signInID, for: .owner, because: .signedOut, at: Self.now))
        #expect(try await server.works(shared))
    }

    @Test("A key stops at the second its sign-in runs out, with no daily pass to say so, and the pass then deletes it")
    func runsOut() async throws {
        let server = try server()
        let key = try await server.make(server.signIn())
        _ = try await server.signIn(Self.friend)
        let shared = try await server.make(Caller(user: Self.friend, signInID: nil))
        #expect(try await server.works(key, at: Self.day(180).addingTimeInterval(-1)))
        #expect(try await !server.works(key, at: Self.day(180)))
        // Used until yesterday, but a year old.
        try await server.run("UPDATE sign_in SET last_used_at = \(Self.day(364).timeIntervalSince1970)")
        #expect(try await server.works(key, at: Self.day(365).addingTimeInterval(-1)))
        #expect(try await !server.works(key, at: Self.day(365)))

        #expect(try await server.signIns.upkeep(at: Self.day(365)).signInsEnded == 2)
        #expect(try await server.works(shared, at: Self.day(365)))
        #expect(try await server.rows() == 1)
    }

    /// Closing an account deletes its key. This is in case one is ever left.
    @Test("A closed account's key opens nothing, whatever made it")
    func closedAccount() async throws {
        let server = try server()
        let keys = [try await server.make(Self.sharedKey), try await server.make(server.signIn(Self.friend))]
        try await server.run("UPDATE account SET closed_at = 1")
        for key in keys { #expect(try await !server.works(key)) }
        #expect(try await server.rows() == 2)
    }

    @Test("With two sign-ins open the key follows the one that made it")
    func twoSignIns() async throws {
        let server = try server()
        let iPhone = try await server.signIn()
        let key = try await server.make(iPhone)
        try await server.run("""
            INSERT INTO sign_in (sign_in_id, user_id, device, created_at, last_used_at)
            VALUES ('00000000-0000-4000-8000-000000000002', 'owner', 'ipad', \(Self.now.timeIntervalSince1970), \(Self.now.timeIntervalSince1970))
            """)
        func end(_ id: String) async throws { try await server.run("UPDATE sign_in SET ended_at = 1, ended_reason = 'replaced' WHERE sign_in_id = '\(id)'") }
        try await end("00000000-0000-4000-8000-000000000002")
        #expect(try await server.works(key))
        try await server.run("UPDATE sign_in SET ended_at = NULL, ended_reason = NULL")
        try await end(try #require(iPhone.signInID))
        #expect(try await !server.works(key))
    }

    // MARK: Ending by itself

    @Test("Ending a player's key stops it and no other, and does no harm twice")
    func endKey() async throws {
        let server = try server()
        let caller = try await server.signIn()
        let key = try await server.make(caller)
        let theirs = try await server.make(server.signIn(Self.friend))
        for _ in 0..<2 { try await server.store.endWatchKey(for: .owner, at: Self.now) }
        #expect(try await !server.works(key))
        #expect(try await server.works(theirs))
        // The sign-in goes on, so the iPhone can ask again.
        let next = try await server.make(caller)
        #expect(try await server.works(next))
    }

    // MARK: Last use

    @Test("A last use is written on that player's key alone, at most once a day, and put right after a fast clock")
    func lastUse() async throws {
        let server = try server()
        let mine = try await server.make(Self.sharedKey)
        let theirs = try await server.make(server.signIn(Self.friend))
        func used(at date: Date) async throws -> Date? {
            try await server.store.noteWatchKeyUse(for: .owner, at: date)
            #expect(try await server.open(theirs)?.lastUsedAt == nil)
            return try await server.open(mine)?.lastUsedAt
        }
        #expect(try await used(at: Self.now) == Self.now)
        // A server started again within the day has forgotten that it wrote.
        #expect(try await used(at: Self.day(1)) == Self.now)
        #expect(try await used(at: Self.day(1).addingTimeInterval(1)) == Self.day(1).addingTimeInterval(1))
        #expect(try await used(at: Self.now) == Self.now)

        // The key may have ended by the time its use is written down.
        try await server.store.endWatchKey(for: .owner, at: Self.now)
        #expect(try await used(at: Self.day(5)) == nil)
        #expect(try await server.rows() == 1)
    }
}
