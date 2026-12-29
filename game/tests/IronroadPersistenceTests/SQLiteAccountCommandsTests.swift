import Foundation
import GRDB
import IronroadCore
import Testing

@testable import IronroadPersistence
@testable import IronroadServer

@Suite("The commands that let people in and out")
struct SQLiteAccountCommandsTests {
    /// 9:00 on 22 December 2026, in UTC.
    private static let now = Date(timeIntervalSince1970: 1_797_930_000)
    private typealias Refusal = SQLiteAccountCommands.Refusal

    /// A server's database with its owner in it, and people at the door.
    private struct Door {
        let database: IronroadDatabase
        let commands: SQLiteAccountCommands
        let signIns: SQLiteSignInStore

        init(_ database: IronroadDatabase) async throws {
            self.database = database
            commands = SQLiteAccountCommands(database: database)
            signIns = SQLiteSignInStore(database: database)
            try await SQLiteAccountStore(database: database).prepareOwner(readKey: "the owner's read key", at: now)
        }

        func signIn(_ person: String, onlyOwner: Bool = false) async throws -> SignInOutcome {
            try await signIns.signIn(with: try #require(AppleSubject(person)), on: .iPhone, through: onlyOwner ? .ownerOnly : .whoeverIsLetIn, at: now)
        }

        func words(_ person: String) async throws -> String {
            guard case .waiting(let words) = try await signIn(person) else { throw CocoaError(.featureUnsupported) }
            return words.joined(separator: "-")
        }

        /// The account a person signs in to, or nil while they wait.
        func user(_ person: String) async throws -> UserID? {
            guard case .signedIn(let user, _, _) = try await signIn(person) else { return nil }
            return user
        }

        func admit(_ person: String, as label: String) async throws -> UserID {
            _ = try commands.admit(words: try await words(person), label: label, at: now)
            return try #require(try await user(person))
        }

        func opens(_ keys: DeviceKeys) async throws -> Bool {
            guard case .phone(let keys) = keys else { return false }
            return try await opens(keys)
        }

        func opens(_ keys: SignInKeys) async throws -> Bool {
            try await signIns.signIn(fingerprint: PersonalKey.fingerprint(of: keys.read.text), scope: .read, at: now) != nil
        }

        /// A key for the player's Watch, made by their open sign-in, or with a
        /// shared key when they have none.
        func watchKey(for user: UserID) async throws -> WatchKey {
            let signInID = try await database.writer.read { db in
                try String.fetchOne(db, sql: "SELECT sign_in_id FROM sign_in WHERE user_id = ? AND ended_at IS NULL", arguments: [user.rawValue])
            }
            return try #require(try await SQLiteWatchKeyStore(database: database).makeWatchKey(
                for: Caller(user: user, signInID: signInID), madeBy: Data(count: 32), at: now))
        }

        func opens(_ key: WatchKey) async throws -> Bool {
            try await SQLiteWatchKeyStore(database: database).watchKey(fingerprint: WatchKey.fingerprint(of: key.text), at: now) != nil
        }

        /// As the server keeps one. What it holds means nothing here.
        func giveHevyKey(_ user: UserID) async throws {
            _ = try await SQLiteHevyConnectionStore(database: database).save(
                sealedKey: Data("sealed for \(user)".utf8), fingerprint: "of \(user)", newestWorkoutIDs: [], at: now, for: user)
        }

        func hevyKeys() async throws -> [UserID] {
            try await SQLiteHevyConnectionStore(database: database).connections().map(\.user)
        }

        /// Everything a command could change, to show that a refused one did not.
        func contents() throws -> [String] {
            try database.writer.read { db in
                try ["account", "join_request", "sign_in", "access_key", "watch_key", "notification_preference", "hevy_connection"].flatMap {
                    try Row.fetchAll(db, sql: "SELECT * FROM \($0)").map(\.description)
                }
            }
        }

        func refused(_ refusal: Refusal, _ command: (SQLiteAccountCommands) throws -> String) throws {
            let before = try contents()
            #expect(throws: refusal) { try command(commands) }
            #expect(try contents() == before)
            #expect("\(refusal)".hasPrefix("Nothing was changed."))
        }
    }

    private func door() async throws -> Door { try await Door(IronroadDatabase.inMemory()) }

    // MARK: Letting people in

    @Test("Admitting somebody makes an account of their own, with its notification settings, and uses up the request")
    func admit() async throws {
        let door = try await door()
        let words = try await door.words("sam")
        let text = try door.commands.admit(words: words, label: "  Sam H ", at: Self.now)
        let user = try #require(try await door.user("sam"))
        #expect(user != .owner && UUID(uuidString: user.rawValue) != nil)
        #expect(text == "Sam H has been let in, with the id \(user). They can tap Sign in with Apple again now.")
        let row = try await door.database.writer.read { db in
            try Row.fetchOne(db, sql: """
                SELECT label, length(local_tag) AS tag, apple_linked_at, joined_at, closed_at IS NULL AS open,
                       (SELECT COUNT(*) FROM notification_preference AS set_for WHERE set_for.user_id = account.user_id) AS settings,
                       (SELECT COUNT(*) FROM join_request) AS waiting
                FROM account WHERE user_id = ?
                """, arguments: [user.rawValue])?.description
        }
        #expect(row == #"[label:"Sam H" tag:64 apple_linked_at:1797930000.0 joined_at:1797930000.0 open:1 settings:1 waiting:0]"#)
        #expect(try await door.admit("alex", as: "Alex") != user)
    }

    @Test("Admitting is refused for words nobody has, a bad label, and a label an open account has in any case of letters")
    func admitRefused() async throws {
        let door = try await door()
        let sam = try await door.admit("sam", as: "Sam")
        let words = try await door.words("stranger")
        try door.refused(.nobodyWaiting(words: "no-body")) { try $0.admit(words: "no-body", label: "Jo", at: Self.now) }
        try door.refused(.labelTaken("Sam")) { try $0.admit(words: words, label: "sAM", at: Self.now) }
        for label in ["", "   ", "a\tb", "a\nb", "a\u{2028}b", String(repeating: "a", count: 41)] {
            try door.refused(.badLabel) { try $0.admit(words: words, label: label, at: Self.now) }
        }
        _ = try door.commands.close(sam, at: Self.now)
        #expect(try await door.admit("stranger", as: "Sam") != sam, "a closed account's label is free")
    }

    @Test("The owner is linked once, and only by name")
    func linkOwner() async throws {
        let door = try await door()
        let (mine, theirs) = (try await door.words("ollie"), try await door.words("stranger"))
        #expect(try door.commands.link(words: mine, to: .owner, replacing: false, at: Self.now)
            == "owner is linked to that Apple Account. They can tap Sign in with Apple again now.")
        #expect(try await door.user("ollie") == .owner)
        try door.refused(.alreadyLinked("owner")) { try $0.link(words: theirs, to: .owner, replacing: false, at: Self.now) }
        #expect(try await door.words("stranger") == theirs)
    }

    @Test("Of two links to the owner at the same moment one is refused")
    func linkOwnerTwiceAtOnce() async throws {
        try await AccountDataFixture.inFolder { folder in
            let path = folder.appendingPathComponent("server.sqlite").path
            let door = try await Door(IronroadDatabase(path: path))
            let words = [try await door.words("ollie"), try await door.words("stranger")]
            let linked = try await withThrowingTaskGroup(of: Bool.self) { group in
                for words in words {
                    group.addTask {
                        // As two copies of the program would, each on its own connection.
                        let commands = SQLiteAccountCommands(database: try IronroadDatabase.existing(path: path, readOnly: false))
                        do { _ = try commands.link(words: words, to: .owner, replacing: false, at: Self.now) } catch Refusal.alreadyLinked { return false }
                        return true
                    }
                }
                return try await group.reduce(into: 0) { $0 += $1 ? 1 : 0 }
            }
            #expect(linked == 1)
        }
    }

    @Test("A player with another Apple Account gets their own record back, and the old one opens nothing")
    func replace() async throws {
        let door = try await door()
        let sam = try await door.admit("sam", as: "Sam")
        guard case .signedIn(_, let tag, let keys) = try await door.signIn("sam") else { Issue.record("not signed in"); return }
        _ = try door.commands.link(words: try await door.words("sam's other"), to: sam, replacing: true, at: Self.now)
        #expect(try await !door.opens(keys))
        guard case .signedIn(sam, tag, _) = try await door.signIn("sam's other") else { Issue.record("not the same record"); return }
        #expect(try await door.user("sam") == nil)
    }

    @Test("Closing signs a player out and leaves their record, which can be opened again. The owner's cannot be closed")
    func close() async throws {
        let door = try await door()
        let sam = try await door.admit("sam", as: "Sam")
        guard case .signedIn(_, _, let keys) = try await door.signIn("sam") else { Issue.record("not signed in"); return }
        let watchKey = try await door.watchKey(for: sam)
        #expect(try door.commands.close(sam, at: Self.now).hasPrefix("Sam (\(sam)) is closed"))
        #expect(try await !door.opens(keys))
        #expect(try await !door.opens(watchKey))
        try door.refused(.alreadyClosed(sam.rawValue)) { try $0.close(sam, at: Self.now) }
        try door.refused(.ownerStaysOpen) { try $0.close(.owner, at: Self.now) }
        try door.refused(.unknownAccount("nobody")) { try $0.close(UserID("nobody"), at: Self.now) }
        let words = try await door.words("sam")
        #expect(try door.commands.link(words: words, to: sam, replacing: false, at: Self.now).contains("and open again"))
        #expect(try await door.user("sam") == sam)
    }

    @Test("Closing deletes that player's own Hevy key and no other's, and signing out leaves it")
    func closeDeletesHevyKey() async throws {
        let door = try await door()
        let sam = try await door.admit("sam", as: "Sam"), alex = try await door.admit("alex", as: "Alex")
        try await door.giveHevyKey(sam)
        try await door.giveHevyKey(alex)
        _ = try door.commands.signOut(sam, at: Self.now)
        #expect(try await door.hevyKeys().count == 2)
        #expect(try door.commands.close(sam, at: Self.now).contains(" Their Hevy key was deleted. "))
        #expect(try await door.hevyKeys() == [alex])
        let left = try await door.database.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM hevy_connection") }
        #expect(left == 1)
    }

    /// Otherwise a server on a restored copy would go on reading the Hevy of
    /// somebody who has since taken their key back.
    @Test("Unlinking everyone after a restore deletes every Hevy key, and signing everyone out alone deletes none")
    func unlinkDeletesHevyKeys() async throws {
        let door = try await door()
        for name in ["Sam", "Alex"] { try await door.giveHevyKey(try await door.admit(name, as: name)) }
        #expect(try !door.commands.signOutEveryone(unlinking: false, at: Self.now).contains("Hevy"))
        #expect(try await door.hevyKeys().count == 2)
        #expect(try door.commands.signOutEveryone(unlinking: true, at: Self.now).contains(" 2 players' Hevy keys were deleted."))
        #expect(try await door.hevyKeys().isEmpty)
    }

    @Test("Nobody is given a record whose player has asked for it to be erased")
    func toBeErased() async throws {
        let door = try await door()
        let sam = try await door.admit("sam", as: "Sam")
        _ = try door.commands.close(sam, at: Self.now)
        try await door.database.writer.write { try $0.execute(sql: "UPDATE account SET erase_requested_at = 1 WHERE user_id = ?", arguments: [sam.rawValue]) }
        let words = try await door.words("sam")
        for replacing in [false, true] {
            try door.refused(.toBeErased(sam.rawValue)) { try $0.link(words: words, to: sam, replacing: replacing, at: Self.now) }
        }
    }

    @Test("Refusing takes a request away, and they can ask again")
    func refuse() async throws {
        let door = try await door()
        let words = try await door.words("stranger")
        #expect(try door.commands.refuse(words: words) == "The request from \(words) is gone. Nothing stops them asking again.")
        try door.refused(.nobodyWaiting(words: words)) { try $0.refuse(words: words) }
        #expect(try await door.user("stranger") == nil)
    }

    // MARK: Signing out

    @Test("Signing one player out leaves the others, and the owner is told about the shared keys")
    func signOut() async throws {
        let door = try await door()
        let sam = try await door.admit("sam", as: "Sam")
        let mine = try await door.signIns.begin(for: .owner, at: Self.now)
        #expect(try door.commands.signOut(sam, at: Self.now) == "Sam (\(sam)) is signed out.")
        #expect(try door.commands.signOut(sam, at: Self.now) == "Sam (\(sam)) was not signed in.")
        #expect(try await door.opens(mine))
        #expect(try door.commands.signOut(.owner, at: Self.now).contains("shared keys"))
        #expect(try await !door.opens(mine))
        try door.refused(.unknownAccount("nobody")) { try $0.signOut(UserID("nobody"), at: Self.now) }
    }

    /// A Watch's key can be made with a shared key, when there is no sign-in to end.
    @Test("Signing one player out ends their Watch's key as well, signed in or not, and says so")
    func signOutEndsWatchKey() async throws {
        let door = try await door()
        let sam = try await door.admit("sam", as: "Sam")
        let (mine, theirs) = (try await door.watchKey(for: .owner), try await door.watchKey(for: sam))
        #expect(try door.commands.signOut(.owner, at: Self.now).hasPrefix("owner was not signed in. Their Watch key was ended."))
        #expect(try await !door.opens(mine))
        #expect(try await door.opens(theirs))
        #expect(try door.commands.signOut(sam, at: Self.now) == "Sam (\(sam)) is signed out. Their Watch key was ended.")
        #expect(try await !door.opens(theirs))
    }

    /// The backup was taken before Alex was closed, so it brings Alex's keys and
    /// Apple link back.
    @Test("After a restored backup is cleared no old key works, no Apple Account opens anything, and nobody's files are renamed")
    func restoredBackup() async throws {
        let live = try await door()
        _ = try live.commands.link(words: try await live.words("ollie"), to: .owner, replacing: false, at: Self.now)
        let alex = try await live.admit("alex", as: "Alex")
        guard case .signedIn(_, let tag, let mine) = try await live.signIn("ollie"),
              case .signedIn(_, _, let theirs) = try await live.signIn("alex") else { Issue.record("not signed in"); return }
        _ = try await live.words("stranger")
        let copy = try IronroadDatabase.inMemory()
        try live.database.writer.backup(to: copy.writer)
        _ = try live.commands.close(alex, at: Self.now)

        let restored = try await Door(copy)
        #expect(try await restored.opens(theirs))
        let text = try restored.commands.signOutEveryone(unlinking: true, at: Self.now)
        #expect(text.hasPrefix("2 players were signed out. 2 Apple Accounts were unlinked and 1 waiting request cleared."))
        for keys in [mine, theirs] { #expect(try await !restored.opens(keys)) }
        for person in ["ollie", "alex", "stranger"] { #expect(try await restored.user(person) == nil) }

        // The server starts, by now with another shared read key, and Ollie is matched to the record again.
        try await SQLiteAccountStore(database: copy).prepareOwner(readKey: "a newer read key", at: Self.now)
        _ = try restored.commands.link(words: try await restored.words("ollie"), to: .owner, replacing: false, at: Self.now)
        guard case .signedIn(.owner, tag, _) = try await restored.signIn("ollie") else { Issue.record("not the same files"); return }
    }

    @Test("Signing everyone out without unlinking lets them straight back in")
    func everyone() async throws {
        let door = try await door()
        let sam = try await door.admit("sam", as: "Sam")
        #expect(try door.commands.signOutEveryone(unlinking: false, at: Self.now).hasPrefix("1 player was signed out."))
        #expect(try door.commands.signOutEveryone(unlinking: false, at: Self.now).hasPrefix("0 players were signed out."))
        #expect(try await door.user("sam") == sam)
    }

    @Test("Signing everyone out ends every Watch's key, one made with a shared key included, and says how many")
    func everyWatchKey() async throws {
        let door = try await door()
        let sam = try await door.admit("sam", as: "Sam")
        let keys = [try await door.watchKey(for: .owner), try await door.watchKey(for: sam)]
        #expect(try door.commands.signOutEveryone(unlinking: false, at: Self.now)
            .hasPrefix("1 player was signed out. 2 Watch keys were ended. "))
        for key in keys { #expect(try await !door.opens(key)) }
        _ = try await door.watchKey(for: .owner)
        #expect(try door.commands.signOutEveryone(unlinking: true, at: Self.now).contains(" 1 Watch key was ended. "))
        #expect(try door.commands.signOutEveryone(unlinking: false, at: Self.now).contains(" 0 Watch keys were ended. "))
    }

    @Test("Signing everyone out switches off a device whose player was not signed in")
    func everyonesDevices() async throws {
        let door = try await door()
        let devices = SQLiteDevicePushRegistrationStore(database: door.database), phone = "11111111-1111-1111-1111-111111111111"
        _ = try await devices.register(installationID: phone, platform: .ios, environment: .production,
            token: PushToken(hexadecimal: "01"), expectedRevision: nil, appVersion: "1", at: Self.now, for: .owner)
        #expect(try door.commands.signOutEveryone(unlinking: false, at: Self.now).hasPrefix("0 players were signed out."))
        #expect(try await devices.status(installationID: phone, platform: .ios, for: .owner)?.disabledReason == .signedOut)
    }

    // MARK: -

    @Test("A database from before sign-in, or from before each device had its own, is refused, and nothing is made in it",
          arguments: ["v86-accounts", "v100-own-exercise", "v102-sign-in-devices"])
    func olderDatabase(last: String) async throws {
        try await AccountDataFixture.inFolder { folder in
            let path = folder.appendingPathComponent("old.sqlite").path
            try IronroadDatabase.migrator.migrate(DatabaseQueue(path: path), upTo: last)
            let database = try IronroadDatabase.existing(path: path, readOnly: false)
            #expect(throws: Refusal.olderDatabase) { try SQLiteAccountCommands(database: database).refuse(words: "amber-otter") }
        }
    }

    @Test("There are 256 different plain words to wait under, and a pair is two of them that nobody else has")
    func words() {
        #expect(Set(JoinWords.all).count == 256)
        let odd = JoinWords.all.filter { $0.wholeMatch(of: #/[a-z]{3,12}/#) == nil }
        #expect(odd.isEmpty)
        var taken: Set<String> = []
        for _ in 0..<500 {
            let pair = JoinWords.pick(besides: taken)
            #expect(taken.insert(pair).inserted)
            #expect(Set(pair.split(separator: "-")).count == 2)
        }
    }
}
