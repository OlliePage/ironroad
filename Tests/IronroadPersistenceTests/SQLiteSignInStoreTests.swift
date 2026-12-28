import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

/// A key is only ever handed to `#expect` as a `PersonalKey`, which does not
/// print itself, or as a yes or no.
@Suite("Sign-ins and their keys")
struct SQLiteSignInStoreTests {
    /// 9:00 on 22 December 2026, in UTC.
    private static let now = Date(timeIntervalSince1970: 1_797_930_000)
    private static func day(_ days: Double) -> Date { now.addingTimeInterval(days * 86_400) }
    private static let friend = AccountDataFixture.friend

    /// A server's database with two players, `owner` and `friend`.
    private struct Server {
        let database: IronroadDatabase
        let store: SQLiteSignInStore

        init(_ database: IronroadDatabase) throws {
            self.database = database
            store = SQLiteSignInStore(database: database)
            try database.writer.write { db in
                for (user, letter) in [(UserID.owner, "a"), (friend, "b")] {
                    try db.execute(sql: "INSERT INTO account (user_id, local_tag, joined_at) VALUES (?, ?, 1)",
                        arguments: [user.rawValue, String(repeating: letter, count: 64)])
                }
            }
        }

        func open(_ key: PersonalKey, _ scope: AppAuthenticator.Scope = .read, at date: Date = now) async throws -> OpenSignIn? {
            try await store.signIn(fingerprint: PersonalKey.fingerprint(of: key.text), scope: scope, at: date)
        }

        /// How many of a sign-in's three keys still open what they are for.
        func working(_ keys: SignInKeys, at date: Date = now) async throws -> Int {
            var working = 0
            for (scope, key) in keys.byScope where try await open(key, scope, at: date) != nil { working += 1 }
            return working
        }

        /// Every sign-in, oldest first, and how it ended.
        func signIns(of user: UserID = .owner) async throws -> [Ending?] {
            try await database.writer.read { db in
                try Row.fetchAll(db, sql: "SELECT ended_reason, ended_at FROM sign_in WHERE user_id = ? ORDER BY rowid",
                                 arguments: [user.rawValue]).map { row in
                    (row["ended_reason"] as String?).map { Ending(reason: $0, at: Date(timeIntervalSince1970: row["ended_at"])) }
                }
            }
        }

        func count(_ sql: String) async throws -> Int? { try await database.writer.read { try Int.fetchOne($0, sql: sql) } }
        func run(_ sql: String) async throws { try await database.writer.write { try $0.execute(sql: sql) } }
    }

    private struct Ending: Equatable, CustomStringConvertible {
        let reason: String
        let at: Date
        init(reason: String, at: Date) { self.reason = reason; self.at = at }
        init(_ reason: String, _ at: Date = now) { self.init(reason: reason, at: at) }
        var description: String { "\(reason) at \(at.timeIntervalSince1970)" }
    }

    private func server() throws -> Server { try Server(.inMemory()) }

    // MARK: Tables

    @Test("The migration makes both tables and puts nothing in them")
    func migrationWritesNoRow() throws {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue, upTo: "v90-sign-in-keys")
        let rows = try queue.read { db in
            try ["sign_in", "access_key"].map { try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \($0)") }
        }
        #expect(rows == [0, 0])
    }

    @Test("Each rule in the tables refuses the row that breaks it", arguments: [
        ("two open sign-ins on one kind of device", "INSERT INTO sign_in (sign_in_id, user_id, created_at, last_used_at) VALUES (id(2), 'owner', 1, 1)"),
        ("a sign-in for nobody", "INSERT INTO sign_in (sign_in_id, user_id, created_at, last_used_at) VALUES (id(2), 'stranger', 1, 1)"),
        ("a sign-in that ended for no reason", "INSERT INTO sign_in (sign_in_id, user_id, created_at, last_used_at, ended_at) VALUES (id(2), 'friend', 1, 1, 2)"),
        ("a reason, and no end", "INSERT INTO sign_in (sign_in_id, user_id, created_at, last_used_at, ended_reason) VALUES (id(2), 'friend', 1, 1, 'unused')"),
        ("an id that is no UUID", "INSERT INTO sign_in (sign_in_id, user_id, created_at, last_used_at) VALUES ('short', 'friend', 1, 1)"),
        ("a key that is not 32 bytes", "INSERT INTO access_key VALUES (randomblob(31), 'owner', id(1), 'app_write')"),
        ("a key kept as text, as nobody ever should", "INSERT INTO access_key VALUES ('irk1_012345678901234567890123456', 'owner', id(1), 'app_write')"),
        ("one key, two scopes", "INSERT INTO access_key VALUES (zeroblob(32), 'owner', id(1), 'app_write')"),
        ("two keys for one scope", "INSERT INTO access_key VALUES (randomblob(32), 'owner', id(1), 'read')"),
        ("a scope no player has", "INSERT INTO access_key VALUES (randomblob(32), 'owner', id(1), 'operator')"),
        ("a key with no sign-in", "INSERT INTO access_key VALUES (randomblob(32), 'owner', id(9), 'app_write')")
    ])
    func rules(name: String, sql: String) throws {
        try server().database.writer.write { db in
            func run(_ sql: String) throws {
                try db.execute(sql: sql.replacing(#/id\((\d)\)/#) { "'00000000-0000-4000-8000-00000000000\($0.1)'" })
            }
            try run("INSERT INTO sign_in (sign_in_id, user_id, created_at, last_used_at) VALUES (id(1), 'owner', 1, 1)")
            try run("INSERT INTO access_key VALUES (zeroblob(32), 'owner', id(1), 'read')")
            let error = #expect(throws: DatabaseError.self, "\(name)") { try run(sql) }
            #expect(error?.resultCode == .SQLITE_CONSTRAINT)
        }
    }

    // MARK: Beginning

    @Test("A sign-in gives three keys, and each opens its own scope and no other")
    func threeKeys() async throws {
        let server = try server()
        let keys = try await server.store.begin(for: Self.friend, at: Self.now)
        for (scope, key) in keys.byScope {
            for asked in [AppAuthenticator.Scope.read, .appWrite, .notificationWrite, .contentPublish, .operator] {
                let found = try await server.open(key, asked)
                #expect(found?.user == (asked == scope ? Self.friend : nil))
                #expect(found?.lastUsedAt == (asked == scope ? Self.now : nil))
            }
        }
        let first = try await server.open(keys.read)
        let second = try await server.open(keys.appWrite, .appWrite)
        #expect(first != nil && first == second)
        #expect(try await server.open(SignInKeys().read) == nil)
    }

    @Test("The database file holds a key's fingerprint, and nowhere the key")
    func onlyFingerprints() async throws {
        try await AccountDataFixture.inFolder { folder in
            let server = try Server(IronroadDatabase(path: folder.appendingPathComponent("server.sqlite").path))
            let keys = try await server.store.begin(for: .owner, at: Self.now)
            let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                .map { try Data(contentsOf: $0) }
            func isKept(_ bytes: Data) -> Bool { files.contains { $0.range(of: bytes) != nil } }
            for (_, key) in keys.byScope {
                let random = String(key.text.dropFirst("irk1_".count))
                let bytes = try #require(Data(base64Encoded: random.replacing("-", with: "+").replacing("_", with: "/") + "="))
                #expect(isKept(PersonalKey.fingerprint(of: key.text)))
                #expect(!isKept(Data(random.utf8)) && !isKept(bytes))
            }
        }
    }

    @Test("A new sign-in takes over from the open one, whose keys stop at once, and touches no other player's")
    func takesOver() async throws {
        let server = try server()
        let friends = try await server.store.begin(for: Self.friend, at: Self.now)
        let earlier = try await server.store.begin(for: .owner, at: Self.now)
        let later = try await server.store.begin(for: .owner, at: Self.day(1))
        #expect(try await server.working(earlier, at: Self.day(1)) == 0)
        #expect(try await server.working(later, at: Self.day(1)) == 3)
        #expect(try await server.working(friends, at: Self.day(1)) == 3)
        #expect(try await server.signIns() == [Ending("replaced", Self.day(1)), nil])
        #expect(try await server.signIns(of: Self.friend) == [nil])
        #expect(try await server.count("SELECT COUNT(*) FROM access_key") == 6)
    }

    @Test("However many sign-ins arrive at once, exactly one is left open, with all three of its keys")
    func atTheSameInstant() async throws {
        try await AccountDataFixture.inFolder { folder in
            let server = try Server(IronroadDatabase(path: folder.appendingPathComponent("server.sqlite").path))
            let all = try await withThrowingTaskGroup(of: SignInKeys.self) { group in
                for _ in 0..<20 { group.addTask { try await server.store.begin(for: .owner, at: Self.now) } }
                return try await group.reduce(into: []) { $0.append($1) }
            }
            var working: [Int] = []
            for keys in all { working.append(try await server.working(keys)) }
            #expect(working.sorted() == Array(repeating: 0, count: 19) + [3])
            let endings = try await server.signIns()
            #expect(endings.filter { $0 == nil }.count == 1)
            #expect(endings.filter { $0?.reason == "replaced" }.count == 19)
            #expect(try await server.count("SELECT COUNT(*) FROM access_key") == 3)
        }
    }

    @Test("A sign-in that fails halfway changes nothing, and its error shows no key or fingerprint")
    func failsHalfway() async throws {
        let server = try server()
        let keys = try await server.store.begin(for: .owner, at: Self.now)
        // The third key is refused, after the earlier sign-in was ended.
        try await server.run("""
            CREATE TRIGGER full BEFORE INSERT ON access_key WHEN NEW.scope = 'notification_write'
            BEGIN SELECT RAISE(ABORT, 'no room'); END
            """)
        let error = await #expect(throws: DatabaseError.self) { try await server.store.begin(for: .owner, at: Self.day(1)) }
        let words = error.map { "\($0) \(String(reflecting: $0))" } ?? ""
        #expect(words.contains("no room"))
        #expect(words.contains("access_key"))
        #expect(!words.contains("x'") && !words.contains("X'") && !words.contains("irk1_"))
        #expect(try await server.working(keys) == 3)
        #expect(try await server.signIns() == [nil])
    }

    @Test("Nobody can be signed in without an open account", arguments: [
        "DELETE FROM account WHERE user_id = 'friend'", "UPDATE account SET closed_at = 1 WHERE user_id = 'friend'"
    ])
    func noOpenAccount(change: String) async throws {
        let server = try server()
        try await server.run(change)
        await #expect(throws: SQLiteSignInStore.BeginError.noOpenAccount) {
            try await server.store.begin(for: Self.friend, at: Self.now)
        }
        #expect(try await server.count("SELECT COUNT(*) FROM sign_in") == 0)
    }

    @Test("The players are those whose accounts are open, and joining needs no sign-in")
    func players() async throws {
        let server = try server()
        #expect(try await server.store.players() == [Self.friend, .owner])
        try await server.run("UPDATE account SET closed_at = 2 WHERE user_id = '\(Self.friend.rawValue)'")
        #expect(try await server.store.players() == [.owner])
    }

    // MARK: Ending

    @Test("Ending a sign-in stops its keys at once and keeps the dates and the reason", arguments: SignInEnd.allCases)
    func ends(reason: SignInEnd) async throws {
        let server = try server()
        let keys = try await server.store.begin(for: .owner, at: Self.now)
        let friends = try await server.store.begin(for: Self.friend, at: Self.now)
        #expect(try await server.store.end(for: .owner, because: reason, at: Self.day(1)))
        #expect(try await server.working(keys) == 0)
        #expect(try await server.working(friends) == 3)
        #expect(try await server.signIns() == [Ending(reason.rawValue, Self.day(1))])
        #expect(try await server.count("SELECT COUNT(*) FROM access_key WHERE user_id = 'owner'") == 0)

        // Nothing is open now, so the first end stands.
        #expect(try await !server.store.end(for: .owner, because: .closed, at: Self.day(2)))
        #expect(try await server.signIns() == [Ending(reason.rawValue, Self.day(1))])
    }

    /// A device in a drawer must not go on getting notices, whichever keys it
    /// was registered with. One in use registers again by itself.
    @Test("Every sign-in and every end of one switches off all of that player's devices, and nobody else's",
          arguments: [nil] + SignInEnd.allCases)
    func devicesGoOff(reason: SignInEnd?) async throws {
        let server = try server()
        let devices = SQLiteDevicePushRegistrationStore(database: server.database)
        let phone = "11111111-1111-1111-1111-111111111111", friendsPhone = "22222222-2222-2222-2222-222222222222"
        func register(_ id: String, _ platform: PushPlatform, _ token: String, for user: UserID, revision: Int? = nil) async throws {
            _ = try await devices.register(installationID: id, platform: platform, environment: .production,
                token: PushToken(hexadecimal: token), expectedRevision: revision, appVersion: "1", at: Self.now, for: user)
        }
        func held(_ id: String, _ platform: PushPlatform, for user: UserID) async throws -> DevicePushStatusPayload? {
            try await devices.status(installationID: id, platform: platform, for: user)
        }
        // Registered with a shared key, before there was any sign-in.
        try await register(phone, .ios, "01", for: .owner)
        try await register(phone, .watchos, "02", for: .owner)
        try await register(friendsPhone, .ios, "03", for: Self.friend)

        if let reason {
            #expect(try await !server.store.end(for: .owner, because: reason, at: Self.day(1)), "none was open")
        } else {
            _ = try await server.store.begin(for: .owner, at: Self.day(1))
        }
        for platform in PushPlatform.allCases {
            #expect(try await held(phone, platform, for: .owner) == DevicePushStatusPayload(
                enabled: false, revision: 2, environment: .production, disabledReason: .signedOut))
        }
        #expect(try await held(friendsPhone, .ios, for: Self.friend)?.enabled == true)

        try await register(phone, .ios, "01", for: .owner, revision: 2)
        #expect(try await held(phone, .ios, for: .owner)?.enabled == true)
        #expect(try await !server.store.end("a sign-in that ended long ago", for: .owner, because: .signedOut, at: Self.day(2)))
        #expect(try await held(phone, .ios, for: .owner)?.enabled == true, "a late sign-out must not reach it")
    }

    /// Ollie, 28 December 2026: an iPhone, an iPad and a Watch, each signed in.
    @Test("One of each device is signed in side by side, and each ends by itself, with its own notices", arguments: SignInDevice.allCases)
    func sideBySide(device: SignInDevice) async throws {
        let server = try server()
        let devices = SQLiteDevicePushRegistrationStore(database: server.database)
        var reads: [SignInDevice: PersonalKey] = [:]
        for each in SignInDevice.allCases {
            if each == .watch, case .watch(let read, _, _) = try await server.store.beginOnWatch(for: .owner, at: Self.now) {
                reads[each] = read
            } else {
                reads[each] = try await server.store.begin(for: .owner, on: each, at: Self.now).read
            }
            let read = try #require(reads[each])
            let id = try #require(try await server.open(read)).id
            _ = try await devices.register(installationID: UUID().uuidString.lowercased(),
                platform: .ios, environment: .production, token: PushToken(bytes: Data(each.rawValue.utf8)),
                expectedRevision: nil, appVersion: "1", at: Self.now, for: .owner, signInID: id)
        }
        func open() async throws -> Set<SignInDevice> {
            var open: Set<SignInDevice> = []
            for (each, key) in reads where try await server.open(key) != nil { open.insert(each) }
            return open
        }
        func noticed() async throws -> Int? { try await server.count("SELECT COUNT(*) FROM device_push_registration WHERE enabled") }
        #expect(try await open() == Set(SignInDevice.allCases))
        #expect(try await noticed() == 3)

        let read = try #require(reads[device])
        let id = try #require(try await server.open(read)).id
        #expect(try await server.store.end(id, for: .owner, because: .signedOut, at: Self.now))
        #expect(try await open() == Set(SignInDevice.allCases).subtracting([device]))
        #expect(try await noticed() == 2)

        #expect(try await server.store.end(for: .owner, because: .operator, at: Self.now), "a command ends them all")
        #expect(try await open().isEmpty)
        #expect(try await noticed() == 0)
        #expect(try await server.count("SELECT COUNT(*) FROM access_key") == 0)
        #expect(try await server.count("SELECT COUNT(*) FROM watch_key") == 0)
    }

    @Test("An iPad's sign-in leaves alone the iPhone that is still on a setup code, and its Watch")
    func iPadBesideASetupCode() async throws {
        let server = try server()
        _ = try await SQLiteDevicePushRegistrationStore(database: server.database).register(
            installationID: "11111111-1111-1111-1111-111111111111", platform: .ios, environment: .production,
            token: PushToken(hexadecimal: "01"), expectedRevision: nil, appVersion: "1", at: Self.now, for: .owner)
        let key = try #require(try await SQLiteWatchKeyStore(database: server.database)
            .makeWatchKey(for: Caller(user: .owner, signInID: nil), madeBy: Data(repeating: 1, count: 32), at: Self.now))
        func works() async throws -> Bool {
            try await SQLiteWatchKeyStore(database: server.database).watchKey(fingerprint: WatchKey.fingerprint(of: key.text), at: Self.now) != nil
        }
        _ = try await server.store.begin(for: .owner, on: .iPad, at: Self.now)
        #expect(try await works())
        #expect(try await server.count("SELECT COUNT(*) FROM device_push_registration WHERE enabled") == 1)
        _ = try await server.store.begin(for: .owner, on: .iPhone, at: Self.now)
        #expect(try await !works())
        #expect(try await server.count("SELECT COUNT(*) FROM device_push_registration WHERE enabled") == 0)
    }

    @Test("A Watch's own key and the one its iPhone asks for stand side by side, and turning changes off ends both")
    func twoWatchKeys() async throws {
        let server = try server()
        let watchKeys = SQLiteWatchKeyStore(database: server.database)
        func works(_ key: WatchKey) async throws -> Bool {
            try await watchKeys.watchKey(fingerprint: WatchKey.fingerprint(of: key.text), at: Self.now) != nil
        }
        guard case .watch(let read, _, let own) = try await server.store.beginOnWatch(for: .owner, at: Self.now) else {
            Issue.record("not a Watch's keys"); return
        }
        let phone = try #require(try await server.open(server.store.begin(for: .owner, at: Self.now).read))
        let asked = try #require(try await watchKeys.makeWatchKey(for: Caller(user: .owner, signInID: phone.id),
                                                                 madeBy: Data(repeating: 1, count: 32), at: Self.now))
        #expect(try await works(own))
        #expect(try await works(asked))
        #expect(try await !server.store.endWatch(phone.id, for: .owner, because: .signedOut, at: Self.now), "a Watch signed its iPhone out")
        #expect(try await works(asked))
        #expect(try await server.store.end(phone.id, for: .owner, because: .signedOut, at: Self.now))
        #expect(try await works(own))
        #expect(try await !works(asked))
        try await watchKeys.endWatchKey(for: .owner, at: Self.now)
        #expect(try await !works(own))
        #expect(try await server.open(read) == nil, "a sign-in was left half open")
    }

    @Test("Everyone signed in, registered or holding a Watch key before the change keeps what they had")
    func migrationKeepsWhatWasThere() throws {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue, upTo: "v100-own-exercise")
        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO account (user_id, local_tag, joined_at) VALUES ('owner', '\(String(repeating: "a", count: 64))', 1);
                INSERT INTO sign_in (sign_in_id, user_id, created_at, last_used_at) VALUES ('00000000-0000-4000-8000-000000000001', 'owner', 1, 2);
                INSERT INTO watch_key (user_id, key_hash, made_by, sign_in_id, created_at, last_used_at)
                VALUES ('owner', zeroblob(32), zeroblob(32), '00000000-0000-4000-8000-000000000001', 3, 4);
                """)
        }
        try IronroadDatabase.migrator.migrate(queue)
        try queue.read { db in
            #expect(try String.fetchAll(db, sql: "SELECT device FROM sign_in") == ["iphone"])
            let key = try #require(try Row.fetchOne(db, sql: "SELECT * FROM watch_key"))
            #expect((key["user_id"] as String) == "owner")
            #expect((key["is_own"] as Int) == 0)
            #expect((key["created_at"] as Double) == 3)
            #expect((key["last_used_at"] as Double) == 4)
            #expect((key["key_hash"] as Data) == Data(count: 32))
            #expect((key["sign_in_id"] as String) == "00000000-0000-4000-8000-000000000001")
        }
    }

    /// The phone may send its sign-out again long after, or after its player
    /// has signed in on a new phone.
    @Test("A sign-out ends its own sign-in, and neither the one that took over nor another player's")
    func endsItsOwn() async throws {
        let server = try server()
        let earlier = try #require(try await server.open(server.store.begin(for: .owner, at: Self.now).read))
        let later = try await server.store.begin(for: .owner, at: Self.now)
        let friends = try await server.store.begin(for: Self.friend, at: Self.now)
        let friendsID = try #require(try await server.open(friends.read)).id
        #expect(try await !server.store.end(earlier.id, for: .owner, because: .signedOut, at: Self.now))
        #expect(try await !server.store.end(friendsID, for: .owner, because: .signedOut, at: Self.now))
        #expect(try await server.working(later) == 3)
        #expect(try await server.working(friends) == 3)

        let laterID = try #require(try await server.open(later.read)).id
        #expect(try await server.store.end(laterID, for: .owner, because: .signedOut, at: Self.now))
        #expect(try await server.working(later) == 0)
        #expect(try await server.signIns() == [Ending("replaced"), Ending("signed_out")])
    }

    /// Closing an account ends its sign-in. This is in case one ever does not.
    @Test("A closed account's keys open nothing")
    func closedAccount() async throws {
        let server = try server()
        let keys = try await server.store.begin(for: Self.friend, at: Self.now)
        try await server.run("UPDATE account SET closed_at = 1 WHERE user_id = 'friend'")
        #expect(try await server.working(keys) == 0)
    }

    // MARK: Running out

    @Test("A key stops 180 days after it was last used, to the second, with no daily pass to say so")
    func unused() async throws {
        let server = try server()
        let keys = try await server.store.begin(for: .owner, at: Self.now)
        #expect(try await server.working(keys, at: Self.day(180).addingTimeInterval(-1)) == 3)
        #expect(try await server.working(keys, at: Self.day(180)) == 0)

        try await server.store.noteUse(of: #require(try await server.open(keys.read)), at: Self.day(100))
        #expect(try await server.working(keys, at: Self.day(280).addingTimeInterval(-1)) == 3)
        #expect(try await server.working(keys, at: Self.day(280)) == 0)
    }

    @Test("A key stops a year after the sign-in began, however often it is used")
    func yearOld() async throws {
        let server = try server()
        let keys = try await server.store.begin(for: .owner, at: Self.now)
        for days in stride(from: 100.0, through: 360, by: 20) {
            try await server.store.noteUse(of: #require(try await server.open(keys.read, at: Self.day(days))), at: Self.day(days))
        }
        #expect(try await server.working(keys, at: Self.day(365).addingTimeInterval(-1)) == 3)
        #expect(try await server.working(keys, at: Self.day(365)) == 0)
    }

    @Test("A clock that goes backwards, even to before the sign-in, stops no key")
    func clockPutBack() async throws {
        let server = try server()
        let keys = try await server.store.begin(for: .owner, at: Self.now)
        #expect(try await server.working(keys, at: Self.day(-400)) == 3)
        #expect(try await server.store.upkeep(at: Self.day(-400)) == AccountUpkeep(signInsEnded: 0, requestsForgotten: 0))
        #expect(try await server.working(keys) == 3)
    }

    @Test("The daily pass ends what has run out, says why, forgets old requests, and leaves the rest")
    func dailyPass() async throws {
        let server = try server()
        try await server.run("""
            INSERT INTO account (user_id, local_tag, joined_at)
            VALUES ('third', '\(String(repeating: "c", count: 64))', 1), ('fourth', '\(String(repeating: "d", count: 64))', 1)
            """)
        try await server.run("""
            INSERT INTO join_request (words, apple_subject, requested_at)
            VALUES ('amber-otter', 'one', \(Self.day(386).timeIntervalSince1970 - 1)),
                   ('green-kettle', 'two', \(Self.day(386).timeIntervalSince1970))
            """)
        let (third, fourth) = (try UserID("third"), try UserID("fourth"))
        // Two invitations, of which one ran out at this moment.
        try await server.run("""
            INSERT INTO friend_invitation (code, user_id, request_id, name, made_at, expires_at)
            VALUES ('BBBBBBBB', 'third', '00000000-0000-4000-8000-000000000001', 'Kit', 1, \(Self.day(400).timeIntervalSince1970)),
                   ('CCCCCCCC', 'third', '00000000-0000-4000-8000-000000000002', 'Kit', 1, \(Self.day(400).timeIntervalSince1970 + 1))
            """)
        // Used until yesterday, but a year old.
        let yearOld = try await server.store.begin(for: Self.friend, at: Self.day(35))
        try await server.store.noteUse(of: #require(try await server.open(yearOld.read)), at: Self.day(399))
        // Unused for 180 days, and one for a second less.
        let unused = try await server.store.begin(for: .owner, at: Self.day(220))
        let used = try await server.store.begin(for: third, at: Self.day(220).addingTimeInterval(1))
        // Both at once: a year old is the one that would have ended it anyway.
        _ = try await server.store.begin(for: fourth, at: Self.day(1))

        #expect(try await server.store.upkeep(at: Self.day(400)) == AccountUpkeep(signInsEnded: 3, requestsForgotten: 1, invitationsForgotten: 1))
        #expect(try await server.count("SELECT COUNT(*) FROM friend_invitation WHERE code = 'CCCCCCCC'") == 1)
        #expect(try await server.signIns(of: Self.friend) == [Ending("expired", Self.day(400))])
        #expect(try await server.signIns() == [Ending("unused", Self.day(400))])
        #expect(try await server.signIns(of: third) == [nil])
        #expect(try await server.signIns(of: fourth) == [Ending("expired", Self.day(400))])
        #expect(try await server.count("SELECT COUNT(*) FROM access_key") == 3)
        #expect(try await server.count("SELECT COUNT(*) FROM join_request WHERE words = 'green-kettle'") == 1)
        #expect(try await server.count("SELECT COUNT(*) FROM join_request") == 1)
        // The clock is put back, and what was ended stays ended.
        #expect(try await server.working(yearOld, at: Self.day(300)) == 0)
        #expect(try await server.working(unused, at: Self.day(300)) == 0)
        #expect(try await server.working(used, at: Self.day(400)) == 3)

        #expect(try await server.store.upkeep(at: Self.day(400)) == AccountUpkeep(signInsEnded: 0, requestsForgotten: 0))
    }

    // MARK: Last use

    /// The use is written down after its request is answered, so by then the
    /// daily pass or a sign-out may have ended the sign-in.
    @Test("A last use is written on that sign-in alone, and never on one that has ended")
    func lastUse() async throws {
        let server = try server()
        func uses() async throws -> [Double] {
            try await server.database.writer.read { try Double.fetchAll($0, sql: "SELECT last_used_at FROM sign_in ORDER BY rowid") }
        }
        let signIn = try #require(try await server.open(server.store.begin(for: .owner, at: Self.now).read))
        _ = try await server.store.begin(for: Self.friend, at: Self.now)
        let start = Self.now.timeIntervalSince1970
        try await server.store.noteUse(of: signIn, at: Self.day(2))
        #expect(try await uses() == [start + 2 * 86_400, start])

        try await server.store.noteUse(of: OpenSignIn(id: signIn.id, user: Self.friend, lastUsedAt: Self.now), at: Self.day(3))
        try await server.store.end(for: .owner, because: .signedOut, at: Self.day(3))
        try await server.store.noteUse(of: signIn, at: Self.day(4))
        #expect(try await uses() == [start + 2 * 86_400, start])
    }

    @Test("The shared keys' use is written on the owner's account, at most once a day, and put right after a fast clock")
    func sharedKeyUse() async throws {
        let server = try server()
        func used(at date: Date) async throws -> [Double?] {
            try await server.store.noteSharedKeyUse(for: .owner, at: date)
            return try await server.database.writer.read {
                try Optional<Double>.fetchAll($0, sql: "SELECT shared_keys_used_at FROM account ORDER BY user_id = 'owner' DESC")
            }
        }
        let start = Self.now.timeIntervalSince1970
        #expect(try await used(at: Self.now) == [start, nil])
        // A server started again within the day has forgotten that it wrote.
        #expect(try await used(at: Self.day(1)) == [start, nil])
        #expect(try await used(at: Self.day(1).addingTimeInterval(1)) == [start + 86_401, nil])
        #expect(try await used(at: Self.now) == [start, nil])

        try await server.run("DELETE FROM account WHERE user_id = 'owner'")
        #expect(try await used(at: Self.day(5)) == [nil])
    }
}
