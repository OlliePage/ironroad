import Crypto
import Foundation
import GRDB
import Hummingbird
import HummingbirdTesting
import IronroadCore
import IronroadPersistence
import Testing

@testable import IronroadServer

/// "Delete my account" over HTTP and a real database, with a local key pair in
/// Apple's place. `SQLiteAccountDeletionStoreTests` has what goes from the tables.
@Suite("Asking for an account to be deleted")
struct AccountDeletionRouteTests {
    private static let friend = "002345.0a1b2c3d4e5f60718293a4b5c6d7e8f9.1200"
    private static let friendID = try! UserID("friend")
    private static let sharedKeys = (read: "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2", write: "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30",
                                     notify: "notify-key-5a7d82c4f19e46b308d7c2a91e64f8b3")

    private struct NoProcessor: WorkoutProcessor { func process(workoutID: String) async throws {} }

    private struct Reply: Sendable {
        let status: Int
        let text: String
        private var fields: [String: Any] { (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] ?? [:] }
        subscript(name: String) -> Bool? { fields[name] as? Bool }
        var code: String { (fields["error"] as? [String: Any])?["code"] as? String ?? "" }
    }

    /// Loses its database when a test says so.
    private final class Deletions: AccountDeletionStore, @unchecked Sendable {
        struct Fault: Error {}
        let store: any AccountDeletionStore
        private let lock = NSLock()
        private var broken = false
        var isBroken: Bool { get { lock.withLock { broken } } set { lock.withLock { broken = newValue } } }

        init(_ store: any AccountDeletionStore) { self.store = store }
        func close(_ user: UserID, askedBy subject: AppleSubject, at date: Date) async throws -> AccountClosing {
            if isBroken { throw Fault() }
            return try await store.close(user, askedBy: subject, at: date)
        }
        func eraseRequested(at date: Date) async throws -> Int { try await store.eraseRequested(at: date) }
    }

    private struct Server: Sendable {
        let desk: SignInDesk
        let apple: AppleForms
        let deletions: Deletions
        let signIns: SQLiteSignInStore
        let database: IronroadDatabase
        let client: any TestClientProtocol

        func keys(for user: UserID = friendID) async throws -> SignInKeys {
            try await signIns.begin(for: user, at: desk.ticketClock.now)
        }

        func canBeDeleted(_ key: String) async throws -> Bool? {
            let response = try await client.execute(uri: "/account", method: .get, headers: [.authorization: key])
            return Reply(status: Int(response.status.code), text: String(buffer: response.body))["canBeDeleted"]
        }

        func delete(_ attempt: SignInAttempt, code: String? = "a-code-from-apple", key: String) async throws -> Reply {
            let code = code.map { #","authorizationCode":"\#($0)""# } ?? ""
            return try await post(#"{"schemaVersion":1,"ticket":"\#(attempt.ticket)","identityToken":"\#(attempt.note)"\#(code)}"#, key: key)
        }

        func post(_ body: String, key: String) async throws -> Reply {
            let response = try await client.execute(uri: "/account/delete", method: .post, headers: [.authorization: key],
                                                    body: ByteBuffer(string: body))
            #expect(response.headers[.cacheControl] == "no-store")
            return Reply(status: Int(response.status.code), text: String(buffer: response.body))
        }

        func isClosed(_ user: UserID = friendID) async throws -> Bool {
            try await !signIns.players().contains(user)
        }
    }

    private func withServer(
        _ mode: SignInMode = .friends, hasAppleKey: Bool = true, _ body: @escaping @Sendable (Server) async throws -> Void
    ) async throws {
        let desk = SignInDesk()
        let database = try IronroadDatabase.inMemory()
        try await SQLiteAccountStore(database: database).prepareOwner(readKey: "the owner's read key", at: desk.ticketClock.now)
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO account (user_id, local_tag, label, apple_subject, joined_at) VALUES ('friend', ?, 'Sam', ?, 1)",
                           arguments: [String(repeating: "f", count: 64), Self.friend])
            try db.execute(sql: "UPDATE account SET apple_subject = ? WHERE user_id = 'owner'", arguments: [SignInDesk.subject])
        }
        let signIns = SQLiteSignInStore(database: database)
        let deletions = Deletions(SQLiteAccountDeletionStore(database: database))
        let apple = AppleForms()
        let now: @Sendable () -> Date = { desk.ticketClock.now }
        let shared = AppAuthenticator(readAPIKey: Self.sharedKeys.read, appWriteAPIKey: Self.sharedKeys.write,
                                      notificationWriteAPIKey: Self.sharedKeys.notify)
        let callers = ServerCallers(shared: SharedKeyCallers(authenticator: shared), signIn: mode, store: signIns,
                                    watchKeys: SQLiteWatchKeyStore(database: database), runner: ImmediateBackgroundRunner(),
                                    now: now, logger: desk.log.logger)
        let removal = AppleRemoval(key: try AppleForms.key(), transport: { try await apple.answer($0) },
                                   realClock: { desk.realClock.now }, logger: desk.log.logger)
        let routes = SignInRoutes(mode: mode, apple: .init(tickets: desk.tickets, keys: desk.keys, noteCheck: desk.noteCheck),
                                  store: signIns, deletions: deletions, removal: hasAppleKey ? removal : nil,
                                  runner: ImmediateBackgroundRunner(), now: now, logger: desk.log.logger)
        let ingest = WebhookIngestService(authenticator: WebhookAuthenticator(expectedHeader: "Bearer webhook"),
            ledger: InMemoryIngestLedger(), processor: NoProcessor(), archive: InMemoryRawBodyArchive(), runner: ImmediateBackgroundRunner())
        let router = WebhookRouter.build(ingest: ingest, webhookPath: "/webhooks/hevy", xpStore: InMemorySkillXPStore(),
            readAPIKey: nil, appWriteAPIKey: nil, notificationWriteAPIKey: nil, callers: callers, signIn: routes)
        try await Application(router: router).test(.router) { client in
            try await body(Server(desk: desk, apple: apple, deletions: deletions, signIns: signIns, database: database, client: client))
        }
    }

    @Test("A player's own note deletes their account, Apple is told, and nothing private reaches the log")
    func deleted() async throws {
        try await withServer { server in
            let keys = try await server.keys()
            #expect(try await server.canBeDeleted(keys.read.text) == true)
            let attempt = server.desk.attempt(subject: Self.friend)
            let reply = try await server.delete(attempt, key: keys.appWrite.text)

            #expect(reply.status == 202)
            #expect(reply["appleHasForgotten"] == true)
            #expect(try await server.isClosed())
            #expect(await server.apple.paths == ["/auth/token", "/auth/revoke"])
            // What the app takes to mean the same, if that answer was lost.
            #expect(try await server.delete(server.desk.attempt(subject: Self.friend), key: keys.appWrite.text).status == 401)
            #expect(try await !server.isClosed(.owner))
            for secret in [Self.friend, attempt.note, attempt.ticket, "a-code-from-apple", "refresh-token-of-apple", "Sam", keys.appWrite.text] {
                #expect(!server.desk.log.lines.contains { $0.contains(secret) })
            }
        }
    }

    @Test("It carries on, and says that Apple was not told, whatever goes wrong with Apple", arguments: AppleForms.Trouble.allCases)
    func appleNotTold(trouble: AppleForms.Trouble) async throws {
        try await withServer { server in
            await server.apple.have(trouble)
            let reply = try await server.delete(server.desk.attempt(subject: Self.friend), key: try await server.keys().appWrite.text)
            #expect(reply.status == 202)
            #expect(reply["appleHasForgotten"] == false)
            #expect(try await server.isClosed())
        }
    }

    @Test("So it does without a code, or without a key to ask Apple with")
    func nothingToAskWith() async throws {
        for hasKey in [true, false] {
            try await withServer(hasAppleKey: hasKey) { server in
                let reply = try await server.delete(server.desk.attempt(subject: Self.friend), code: hasKey ? nil : "a-code",
                                                    key: try await server.keys().appWrite.text)
                #expect(reply.status == 202)
                #expect(reply["appleHasForgotten"] == false)
                #expect(await server.apple.paths.isEmpty)
            }
        }
    }

    /// 401 would tell the phone that its key is no good, and it would sign out.
    @Test("Somebody else's note, or a bad one, is refused without a 401, and deletes nothing")
    func wrongNote() async throws {
        try await withServer { server in
            let key = try await server.keys().appWrite.text
            var forged = server.desk.attempt(subject: Self.friend)
            forged.signer = .impostor
            for attempt in [server.desk.attempt(subject: SignInDesk.subject), forged] {
                let reply = try await server.delete(attempt, key: key)
                #expect(reply.status == 403)
                #expect(reply.code == "sign_in_refused")
            }
            #expect(try await server.post("{}", key: key).status == 400)
            #expect(try await server.delete(server.desk.attempt(subject: Self.friend), code: "two words", key: key).status == 400)
            #expect(try await !server.isClosed())
            #expect(await server.apple.paths.isEmpty)
        }
    }

    @Test("The owner is refused, with a key of their own and with a shared one, before Apple's note is looked at")
    func owner() async throws {
        try await withServer(.owner) { server in
            let keys = try await server.keys(for: .owner)
            for key in [keys.appWrite.text, Self.sharedKeys.write] {
                for body in [#"{"schemaVersion":1}"#, "{}"] {
                    let reply = try await server.post(body, key: key)
                    #expect(reply.status == 403)
                    #expect(reply.code == "owner_stays")
                }
            }
            #expect(try await server.canBeDeleted(keys.read.text) == false)
            #expect(try await server.canBeDeleted(Self.sharedKeys.read) == false)
            #expect(try await !server.isClosed(.owner))
        }
    }

    @Test("If it was the server that failed, the same ticket works again")
    func serverFault() async throws {
        try await withServer { server in
            let key = try await server.keys().appWrite.text
            let attempt = server.desk.attempt(subject: Self.friend)
            server.deletions.isBroken = true
            #expect(try await server.delete(attempt, key: key).status == 503)
            #expect(try await !server.isClosed())
            server.deletions.isBroken = false
            #expect(try await server.delete(attempt, key: key).status == 202)
        }
    }

    @Test("While nobody can sign in, nobody is asked to: the answer is to try later", arguments: [SignInMode.off, .closed])
    func shut(mode: SignInMode) async throws {
        try await withServer(mode) { server in
            let reply = try await server.post("{}", key: Self.sharedKeys.write)
            #expect(reply.status == 503)
            #expect(reply.code == "sign_in_unavailable")
            #expect(try await server.canBeDeleted(Self.sharedKeys.read) == false)
        }
    }
}

/// Apple's end of the two forms the server sends when an account is deleted.
actor AppleForms {
    enum Trouble: CaseIterable, Sendable { case unreachable, codeRefused, noToken, notJSON, revokeRefused }
    private struct Unreachable: Error {}

    private(set) var forms: [AppleRemoval.Form] = []
    private var trouble: Trouble?
    var paths: [String] { forms.map(\.url.path) }

    func have(_ trouble: Trouble) { self.trouble = trouble }

    /// Made afresh, and good for nothing outside a test.
    static func key(_ made: P256.Signing.PrivateKey = P256.Signing.PrivateKey()) throws -> AppleRemoval.Key {
        try AppleRemoval.Key(teamID: "TEAM000001", keyID: "KEY0000001", privateKeyPEM: made.pemRepresentation)
    }

    func answer(_ form: AppleRemoval.Form) throws -> ApplePublicKeys.Response {
        forms.append(form)
        func reply(_ status: Int, _ body: String = "") -> ApplePublicKeys.Response { .init(status: status, body: Data(body.utf8)) }
        if trouble == .unreachable { throw Unreachable() }
        if form.url.path == "/auth/revoke" { return reply(trouble == .revokeRefused ? 400 : 200) }
        return switch trouble {
        case .codeRefused: reply(400, #"{"error":"invalid_grant"}"#)
        case .noToken: reply(200, "{}")
        case .notJSON: reply(200, "<html>")
        default: reply(200, #"{"access_token":"access-token-of-apple","refresh_token":"refresh-token-of-apple","expires_in":3600}"#)
        }
    }
}

@Suite("Having Apple forget a player")
struct AppleRemovalTests {
    private func fields(_ form: AppleRemoval.Form) -> [String: String] {
        var components = URLComponents()
        components.percentEncodedQuery = String(decoding: form.body, as: UTF8.self)
        return Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
    }

    @Test("It swaps the code for a token and revokes that, signed with our key as Apple describes")
    func twoForms() async throws {
        let (apple, clock, made) = (AppleForms(), SignInClock(), P256.Signing.PrivateKey())
        let removal = AppleRemoval(key: try AppleForms.key(made), transport: { try await apple.answer($0) },
                                   realClock: { clock.now }, logger: SignInLog().logger)
        #expect(await removal.remove(code: "c.0&x=1+/"))

        let forms = await apple.forms
        #expect(forms.map(\.url.absoluteString) == ["https://appleid.apple.com/auth/token", "https://appleid.apple.com/auth/revoke"])
        let (swap, end) = (fields(forms[0]), fields(forms[1]))
        #expect(swap["grant_type"] == "authorization_code")
        #expect(swap["code"] == "c.0&x=1+/")
        #expect(end["token"] == "refresh-token-of-apple")
        #expect(end["token_type_hint"] == "refresh_token")
        for sent in [swap, end] {
            #expect(sent["client_id"] == "uk.co.ollie.ironroad")
            let parts = try #require(sent["client_secret"]).split(separator: ".").map(String.init)
            #expect(parts.count == 3)
            let signature = try P256.Signing.ECDSASignature(rawRepresentation: #require(Base64URL.decode(parts[2])))
            #expect(made.publicKey.isValidSignature(signature, for: Data("\(parts[0]).\(parts[1])".utf8)))
            func json(_ part: String) throws -> Part { try JSONDecoder().decode(Part.self, from: #require(Base64URL.decode(part))) }
            let now = Int(clock.now.timeIntervalSince1970)
            #expect(try json(parts[0]) == Part(alg: "ES256", kid: "KEY0000001"))
            #expect(try json(parts[1]) == Part(iss: "TEAM000001", iat: now, exp: now + 300, aud: "https://appleid.apple.com",
                                               sub: "uk.co.ollie.ironroad"))
        }
    }

    private struct Part: Decodable, Equatable {
        var alg, kid, iss: String?
        var iat, exp: Int?
        var aud, sub: String?
    }

    @Test("Neither the key nor a form prints what is in it")
    func redacted() async throws {
        let made = P256.Signing.PrivateKey()
        let key = try AppleForms.key(made)
        let form = AppleRemoval.Form(url: URL(string: "https://appleid.apple.com/auth/token")!, body: Data("code=secret".utf8),
                                     timeLimit: .seconds(5), maximumAnswerBytes: 1)
        for text in printings(of: key) { #expect(!text.contains("PRIVATE KEY") && !text.contains("TEAM000001")) }
        for text in printings(of: form) { #expect(!text.contains("secret") && !text.contains("11 bytes")) }
    }
}
