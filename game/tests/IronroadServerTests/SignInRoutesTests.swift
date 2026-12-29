import Foundation
import GRDB
import Hummingbird
import HummingbirdTesting
import IronroadCore
import IronroadPersistence
import Testing

@testable import IronroadServer

/// The whole exchange over HTTP and a real database, with a local key pair in
/// Apple's place.
@Suite("Signing in and out")
struct SignInRoutesTests {
    private static let friend = "002345.0a1b2c3d4e5f60718293a4b5c6d7e8f9.1200"
    private static let sharedWriteKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"

    private struct NoProcessor: WorkoutProcessor { func process(workoutID: String) async throws {} }

    // MARK: A server

    private struct Reply: Sendable {
        let status: Int
        let text: String
        let isStored: Bool
        private var fields: [String: Any] { (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] ?? [:] }
        subscript(name: String) -> String { fields[name] as? String ?? "" }
        var words: String { (fields["words"] as? [String] ?? []).joined(separator: "-") }
        var code: String { (fields["error"] as? [String: Any])?["code"] as? String ?? "" }
        var names: Set<String> { Set(fields.keys) }
    }

    private struct Server: Sendable {
        let desk: SignInDesk
        let store: SQLiteSignInStore
        let commands: SQLiteAccountCommands
        let database: IronroadDatabase
        let client: any TestClientProtocol

        func post(_ path: String, _ body: String = "", key: String? = nil) async throws -> Reply {
            let response = try await client.execute(uri: path, method: .post, headers: key.map { [.authorization: $0] } ?? [:],
                                                    body: ByteBuffer(string: body))
            return Reply(status: Int(response.status.code), text: String(buffer: response.body),
                         isStored: response.headers[.cacheControl] != "no-store")
        }

        /// With no device, as apps before 28 December 2026 ask.
        func send(_ attempt: SignInAttempt, from device: String? = nil) async throws -> Reply {
            let device = device.map { #","device":"\#($0)""# } ?? ""
            return try await post("/auth/apple/sign-in",
                                  #"{"schemaVersion":1,"ticket":"\#(attempt.ticket)","identityToken":"\#(attempt.note)"\#(device)}"#)
        }

        func signIn(_ subject: String = SignInDesk.subject) async throws -> Reply { try await send(desk.attempt(subject: subject)) }

        func opens(_ key: String) async throws -> Bool {
            try await client.execute(uri: "/sync", method: .get, headers: [.authorization: key]).status != .unauthorized
        }

        /// Lets the Apple Account in as the owner.
        func becomeOwner() async throws {
            _ = try commands.link(words: try await signIn().words, to: .owner, replacing: false, at: desk.ticketClock.now)
        }
    }

    private func withServer(
        _ mode: SignInMode, sharedKeys: Bool = false, _ body: @escaping @Sendable (Server) async throws -> Void
    ) async throws {
        let desk = SignInDesk()
        let database = try IronroadDatabase.inMemory()
        try await SQLiteAccountStore(database: database).prepareOwner(readKey: "the owner's read key", at: desk.ticketClock.now)
        let store = SQLiteSignInStore(database: database)
        let shared = AppAuthenticator(readAPIKey: "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2", appWriteAPIKey: Self.sharedWriteKey,
                                      notificationWriteAPIKey: "notify-key-5a7d82c4f19e46b308d7c2a91e64f8b3")
        let callers = ServerCallers(shared: sharedKeys ? SharedKeyCallers(authenticator: shared) : nil, signIn: mode, store: store,
                                    watchKeys: SQLiteWatchKeyStore(database: database), runner: ImmediateBackgroundRunner(), now: { desk.ticketClock.now }, logger: desk.log.logger)
        let routes = SignInRoutes(mode: mode, apple: .init(tickets: desk.tickets, keys: desk.keys, noteCheck: desk.noteCheck),
                                  store: store, now: { desk.ticketClock.now }, logger: desk.log.logger)
        let ingest = WebhookIngestService(authenticator: WebhookAuthenticator(expectedHeader: "Bearer webhook"),
            ledger: InMemoryIngestLedger(), processor: NoProcessor(), archive: InMemoryRawBodyArchive(), runner: ImmediateBackgroundRunner())
        let router = WebhookRouter.build(ingest: ingest, webhookPath: "/webhooks/hevy", xpStore: InMemorySkillXPStore(),
            readAPIKey: nil, appWriteAPIKey: nil, notificationWriteAPIKey: nil, callers: callers, signIn: routes)
        try await Application(router: router).test(.router) { client in
            try await body(Server(desk: desk, store: store, commands: SQLiteAccountCommands(database: database),
                                  database: database, client: client))
        }
    }

    // MARK: The whole of it

    @Test("A stranger waits, is let in, signs in and signs out, and nothing private reaches the log")
    func wholeExchange() async throws {
        try await withServer(.friends) { server in
            var secrets = [SignInDesk.subject, SignInDesk.email]
            func attempt() async throws -> SignInAttempt {
                let challenge = try await server.post("/auth/apple/challenge")
                #expect(challenge.status == 200)
                #expect(!challenge.isStored)
                #expect(challenge.names == ["schemaVersion", "nonce", "ticket"])
                let attempt = server.desk.attempt(ticket: challenge["ticket"], nonce: challenge["nonce"])
                secrets += [challenge["nonce"], challenge["ticket"]] + attempt.note.split(separator: ".").map(String.init)
                return attempt
            }

            let first = try await server.send(try await attempt())
            #expect(first.status == 202)
            #expect(!first.isStored)
            #expect(first.names == ["schemaVersion", "status", "words"])
            #expect(first["status"] == "waiting")
            let again = try await server.send(try await attempt())
            #expect(!first.words.isEmpty && again.words == first.words, "the words are the same each time")
            secrets.append(first.words)

            _ = try server.commands.admit(words: first.words, label: "Sam", at: server.desk.ticketClock.now)
            let signedIn = try await server.send(try await attempt())
            #expect(signedIn.status == 200)
            #expect(!signedIn.isStored)
            #expect(signedIn.names == ["schemaVersion", "status", "accountTag", "readKey", "appWriteKey", "notificationWriteKey"])
            #expect(signedIn["accountTag"].count == 64)
            let keys = ["readKey", "appWriteKey", "notificationWriteKey"].map { signedIn[$0] }
            secrets += keys + [signedIn["accountTag"]]
            #expect(Set(keys).count == 3)
            #expect(try await server.opens(keys[0]))

            let out = try await server.post("/auth/sign-out", #"{"schemaVersion":1,"reason":"player"}"#, key: keys[1])
            #expect(out.status == 204)
            #expect(!out.isStored)
            #expect(try await !server.opens(keys[0]))

            let lines = server.desk.log.lines
            for secret in secrets { #expect(!lines.contains { $0.contains(secret) }) }
            #expect(lines.filter { $0.contains("Asked to be let in") }.count == 2)
            #expect(lines.filter { $0.contains("Signed in") && $0.contains("account") }.count == 1)
            #expect(lines.filter { $0.contains("Signed out") }.count == 1)
            #expect(lines.count == 4)
        }
    }

    @Test("An iPhone, an iPad and a Watch are signed in together, and a Watch signs out only itself")
    func everyDevice() async throws {
        try await withServer(.owner) { server in
            try await server.becomeOwner()
            let old = try await server.signIn()
            let iPad = try await server.send(server.desk.attempt(), from: "ipad")
            var asWatch = server.desk.attempt()
            #expect(try await server.send(asWatch, from: "watch").status == 401, "an iPhone's note signed a Watch in")
            asWatch = server.desk.attempt()
            asWatch.claims["aud"] = #""uk.co.ollie.ironroad.watch""#
            let watch = try await server.send(asWatch, from: "watch")
            #expect(watch.status == 200)
            #expect(watch.names == ["schemaVersion", "status", "accountTag", "readKey", "notificationWriteKey", "watchKey"])
            #expect(Set([old, iPad, watch].map { $0["accountTag"] }).count == 1)
            for reply in [old, iPad, watch] { #expect(try await server.opens(reply["readKey"])) }

            let iPhone = try await server.send(server.desk.attempt(), from: "iphone")
            #expect(try await !server.opens(old["readKey"]), "an app that does not say is taken for an iPhone")
            let goodbye = #"{"schemaVersion":1,"reason":"player"}"#
            #expect(try await server.post("/auth/sign-out", goodbye, key: watch["watchKey"]).status == 204)
            #expect(try await !server.opens(watch["readKey"]))
            for reply in [iPhone, iPad] { #expect(try await server.opens(reply["readKey"])) }
            #expect(try await server.send(server.desk.attempt(), from: "toaster").status == 400)
        }
    }

    @Test("Once it is open, signing in makes the account, and the next device finds the same one")
    func open() async throws {
        try await withServer(.open) { server in
            try await server.database.writer.write { db in
                // They asked while others still had to be let in.
                try db.execute(sql: "INSERT INTO join_request (words, apple_subject, requested_at) VALUES ('amber-otter', ?, ?)",
                               arguments: [Self.friend, server.desk.ticketClock.now.timeIntervalSince1970])
            }
            let iPhone = try await server.send(server.desk.attempt(subject: Self.friend), from: "iphone")
            let iPad = try await server.send(server.desk.attempt(subject: Self.friend), from: "ipad")
            #expect(iPhone.status == 200 && iPad.status == 200)
            #expect(iPhone["accountTag"].count == 64 && iPad["accountTag"] == iPhone["accountTag"])
            for reply in [iPhone, iPad] { #expect(try await server.opens(reply["readKey"])) }
            let stranger = try await server.signIn()
            #expect(stranger.status == 200 && stranger["accountTag"] != iPhone["accountTag"], "nobody becomes somebody else")
            let owners = try await server.database.writer.read { db in
                try (Int.fetchOne(db, sql: "SELECT COUNT(*) FROM account"),
                     Bool.fetchOne(db, sql: "SELECT apple_subject IS NULL FROM account WHERE user_id = 'owner'"),
                     Int.fetchOne(db, sql: "SELECT COUNT(*) FROM join_request"),
                     Int.fetchOne(db, sql: "SELECT COUNT(*) FROM decay_speed WHERE user_id <> 'owner'"))
            }
            #expect(owners.0 == 3 && owners.1 == true && owners.2 == 0 && owners.3 == 2)
        }
    }

    @Test("A flood of new accounts stops by itself for a day, and shuts out nobody who plays")
    func flood() async throws {
        try await withServer(.open) { server in
            let first = try await server.signIn()
            try await server.database.writer.write { db in
                for each in 1..<SQLiteSignInStore.mostNewInADay {
                    try db.execute(sql: "INSERT INTO account (user_id, local_tag, joined_at) VALUES (?, ?, ?)",
                        arguments: ["player-\(each)", String(format: "%064d", each), server.desk.ticketClock.now.timeIntervalSince1970])
                }
            }
            let next = server.desk.attempt(subject: Self.friend)
            #expect(try await server.send(next).code == "too_many_new_players")
            #expect(try await server.send(next).code == "too_many_new_players", "the ticket is not used up")
            let again = try await server.signIn()
            #expect(again.status == 200 && again["accountTag"] == first["accountTag"])
        }
    }

    @Test("The first person to sign in is never made the owner, however sign-in is set", arguments: [SignInMode.owner, .friends])
    func neverTheOwnerByDefault(mode: SignInMode) async throws {
        try await withServer(mode) { server in
            let replies = [try await server.signIn(), try await server.signIn(Self.friend)]
            #expect(replies.map(\.status) == [202, 202])
        }
    }

    // MARK: Attacks and accidents

    @Test("A note passed on by a false server is refused, in words that do not say why")
    func relayedNote() async throws {
        try await withServer(.owner) { server in
            try await server.becomeOwner()
            let relayed = try await server.send(server.desk.attempt(address: "https://ironroad.fly.dev.example.com"))
            #expect(relayed.status == 401)
            #expect(relayed.code == "sign_in_refused")
            var forged = server.desk.attempt()
            forged.signer = .impostor
            let other = try await server.send(forged)
            #expect(other.text == relayed.text)
            #expect(!relayed.isStored)
        }
    }

    @Test("When the answer is lost, signing in again replaces the keys that never arrived")
    func lostAnswer() async throws {
        try await withServer(.owner) { server in
            try await server.becomeOwner()
            let (lost, second) = (try await server.signIn(), try await server.signIn())
            #expect(lost["accountTag"] == second["accountTag"])
            #expect(try await !server.opens(lost["readKey"]))
            #expect(try await server.opens(second["readKey"]))
        }
    }

    @Test("Of two devices that sign in at once, one ends up signed in")
    func twoDevices() async throws {
        try await withServer(.owner) { server in
            try await server.becomeOwner()
            let attempts = [server.desk.attempt(), server.desk.attempt()]
            let replies = try await withThrowingTaskGroup(of: Reply.self) { group in
                for attempt in attempts { group.addTask { try await server.send(attempt) } }
                return try await group.reduce(into: []) { $0.append($1) }
            }
            #expect(replies.map(\.status) == [200, 200])
            var working = 0
            for reply in replies where try await server.opens(reply["readKey"]) { working += 1 }
            #expect(working == 1)
        }
    }

    @Test("One note sent twice at the same moment signs in once")
    func sameNoteTwice() async throws {
        try await withServer(.owner) { server in
            try await server.becomeOwner()
            let attempt = server.desk.attempt()
            let replies = try await withThrowingTaskGroup(of: Reply.self) { group in
                for _ in 0..<2 { group.addTask { try await server.send(attempt) } }
                return try await group.reduce(into: []) { $0.append($1) }
            }
            #expect(replies.map(\.status).sorted() == [200, 409])
            #expect(replies.contains { $0.code == "ticket_expired" })
        }
    }

    @Test("Twenty people can wait. The next is told to come back, and the same note works once there is room")
    func fullWaitingList() async throws {
        try await withServer(.owner) { server in
            var words: [String] = []
            for index in 0..<20 { words.append(try await server.signIn("person.\(index)").words) }
            #expect(Set(words).count == 20)
            let late = server.desk.attempt(subject: "person.20")
            let full = try await server.send(late)
            #expect(full.status == 503)
            #expect(full.code == "waiting_list_full")
            #expect(try await server.signIn("person.7").words == words[7], "somebody already waiting still can")
            _ = try server.commands.refuse(words: words[3])
            #expect(try await server.send(late).status == 202)

            // Fourteen days on, the rest have been forgotten without a daily pass.
            for clock in [server.desk.ticketClock, server.desk.realClock] { clock.advance(by: 14 * 86_400 + 1) }
            #expect(try await server.signIn("person.21").status == 202)
        }
    }

    @Test("A player whose account has been closed is a stranger again, and their old keys are no good")
    func closedAccount() async throws {
        try await withServer(.friends) { server in
            _ = try server.commands.admit(words: try await server.signIn(Self.friend).words, label: "Sam", at: server.desk.ticketClock.now)
            let keys = try await server.signIn(Self.friend)
            let user = try await server.database.writer.read { try String.fetchOne($0, sql: "SELECT user_id FROM account WHERE label = 'Sam'") }
            _ = try server.commands.close(try UserID(try #require(user)), at: server.desk.ticketClock.now)
            #expect(try await !server.opens(keys["readKey"]))
            #expect(try await server.signIn(Self.friend).status == 202)
        }
    }

    // MARK: Settings

    @Test("What signing in and out answer depends on how sign-in is set", arguments: [
        (SignInMode.off, 503, 503, 503, 503), (.owner, 200, 200, 503, 204), (.friends, 200, 200, 200, 204),
        (.open, 200, 200, 200, 204), (.closed, 503, 503, 503, 204)
    ])
    func modes(mode: SignInMode, challenge: Int, owner: Int, friend: Int, signOut: Int) async throws {
        try await withServer(mode) { server in
            for (index, user) in ["owner", "friend"].enumerated() {
                try await server.database.writer.write { db in
                    try db.execute(sql: "INSERT OR IGNORE INTO account (user_id, local_tag, joined_at) VALUES (?, ?, 1)",
                                   arguments: [user, String(repeating: "f", count: 64)])
                    try db.execute(sql: "UPDATE account SET apple_subject = ? WHERE user_id = ?",
                                   arguments: [index == 0 ? SignInDesk.subject : Self.friend, user])
                }
            }
            #expect(try await server.post("/auth/apple/challenge").status == challenge)
            let asOwner = try await server.signIn()
            #expect(asOwner.status == owner)
            let friendsNote = server.desk.attempt(subject: Self.friend)
            let asFriend = try await server.send(friendsNote)
            #expect(asFriend.status == friend)
            if mode == .owner {
                #expect(asFriend.code == "not_open_yet")
                #expect(try await server.send(friendsNote).code == "not_open_yet", "the ticket is not used up")
            }
            let key = try await server.store.begin(for: .owner, at: server.desk.ticketClock.now).appWrite.text
            #expect(try await server.post("/auth/sign-out", #"{"schemaVersion":1,"reason":"player"}"#, key: key).status == signOut)
            for reply in [asOwner, asFriend] where reply.status == 503 && mode != .owner { #expect(reply.code == "sign_in_unavailable") }
        }
    }

    // MARK: Faults

    @Test("A database fault says try later, and does not use the ticket up")
    func databaseFault() async throws {
        try await withServer(.owner) { server in
            try await server.becomeOwner()
            let attempt = server.desk.attempt()
            try await server.database.writer.write { try $0.execute(sql: "ALTER TABLE sign_in RENAME TO hidden") }
            let failed = try await server.send(attempt)
            #expect(failed.status == 503)
            #expect(failed.code == "service_unavailable")
            #expect(server.desk.log.lines.contains { $0.contains("Could not sign a player in") })
            #expect(!server.desk.log.lines.contains { $0.contains(SignInDesk.subject) })
            try await server.database.writer.write { try $0.execute(sql: "ALTER TABLE hidden RENAME TO sign_in") }
            #expect(try await server.send(attempt).status == 200)
        }
    }

    @Test("Nobody is sent to Apple's sheet while a note could not be checked")
    func appleDown() async throws {
        try await withServer(.owner) { server in
            await server.desk.apple.goDown()
            let refused = try await server.post("/auth/apple/challenge")
            #expect(refused.status == 503)
            #expect(refused.code == "apple_unreachable")
            #expect(!refused.isStored)
            #expect(try await server.signIn().code == "apple_unreachable")
        }
    }

    @Test("Anything but the exact request is refused before the note is looked at", arguments: [
        ("", 400), ("[]", 400), (#"{"schemaVersion":1,"ticket":"t"}"#, 400),
        (#"{"schemaVersion":2,"ticket":"t","identityToken":"n"}"#, 400),
        (#"{"schemaVersion":1,"ticket":"t","identityToken":"n","email":"e"}"#, 400),
        (#"{"schemaVersion":1,"ticket":"t","ticket":"t","identityToken":"n"}"#, 400),
        (#"{"schemaVersion":1,"ticket":1,"identityToken":"n"}"#, 400),
        (#"{"schemaVersion":1,"ticket":"t","identityToken":"n"}"#, 401),
        (#"{"schemaVersion":1,"ticket":"t","identityToken":""# + String(repeating: "n", count: 16_384) + #""}"#, 413)
    ])
    func bodies(body: String, status: Int) async throws {
        try await withServer(.owner) { server in
            let reply = try await server.post("/auth/apple/sign-in", body)
            #expect(reply.status == status)
            #expect(!reply.isStored)
            #expect(reply.code == [400: "invalid_request", 401: "sign_in_refused", 413: "payload_too_large"][status])
        }
    }

    // MARK: Signing out

    @Test("Signing out writes down why, and a strange reason or a shared key ends nothing")
    func signOut() async throws {
        try await withServer(.owner, sharedKeys: true) { server in
            for (reason, stored) in [("player", "signed_out"), ("apple", "apple")] {
                let keys = try await server.store.begin(for: .owner, at: server.desk.ticketClock.now)
                for body in ["", #"{"schemaVersion":1,"reason":"bored"}"#, #"{"schemaVersion":1}"#] {
                    #expect(try await server.post("/auth/sign-out", body, key: keys.appWrite.text).status == 400)
                }
                let shared = try await server.post("/auth/sign-out", #"{"schemaVersion":1,"reason":"player"}"#, key: Self.sharedWriteKey)
                #expect(shared.status == 409)
                #expect(try await server.opens(keys.read.text))
                #expect(try await server.post("/auth/sign-out", #"{"schemaVersion":1,"reason":"\#(reason)"}"#, key: keys.appWrite.text).status == 204)
                #expect(try await !server.opens(keys.read.text))
                let ended = try await server.database.writer.read {
                    try String.fetchAll($0, sql: "SELECT ended_reason FROM sign_in ORDER BY rowid DESC LIMIT 1")
                }
                #expect(ended == [stored])
            }
        }
    }
}
