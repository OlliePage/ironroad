import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("Signing in with Apple, as the phone does it")
struct SignInExchangeTests {
    private static let address = "https://ironroad-dev.fly.dev"
    private static let tag = String(repeating: "ab", count: 32)
    private static let challenge = #"{"schemaVersion":1,"nonce":"n0nce","ticket":"t1cket"}"#

    private struct Sent: Equatable {
        let path: String
        let body: String
        let key: String?
    }

    /// Answers each request in turn, and keeps what was sent.
    private actor Server {
        private var answers: [(Int, String)]
        private(set) var sent: [Sent] = []

        init(_ answers: [(Int, String)]) { self.answers = answers }

        func post(_ path: String, _ body: Data, _ key: String?) throws -> (status: Int, body: Data) {
            sent.append(Sent(path: path, body: String(decoding: body, as: UTF8.self), key: key))
            guard !answers.isEmpty else { throw URLError(.notConnectedToInternet) }
            let answer = answers.removeFirst()
            return (answer.0, Data(answer.1.utf8))
        }
    }

    private func exchange(_ server: Server, address: String = SignInExchangeTests.address) -> SignInExchange {
        SignInExchange(address: address, device: .iPad) { try await server.post($0, $1, $2) }
    }

    private func signIn(_ answer: (Int, String)) async throws -> SignInAnswer {
        let exchange = exchange(Server([(200, Self.challenge), answer]))
        return try await exchange.signIn(exchange.challenge(), identityToken: "note")
    }

    private static func signedIn(tag: String = tag, app: String = "irk1_app") -> String {
        #"{"schemaVersion":1,"status":"signedIn","accountTag":"\#(tag)","readKey":"irk1_read","#
            + #""appWriteKey":"\#(app)","notificationWriteKey":"irk1_notice"}"#
    }

    @Test("Apple signs the server's address with its nonce, so the note works nowhere else")
    func nonce() async throws {
        let challenge = try await exchange(Server([(200, Self.challenge)])).challenge()
        let here = exchange(Server([])).appleNonce(for: challenge)
        #expect(here == SHA256.hexDigest(Array("https://ironroad-dev.fly.dev\nn0nce".utf8)))
        #expect(here != exchange(Server([]), address: "https://ironroad.fly.dev").appleNonce(for: challenge))
    }

    @Test("A player who is let in gets their three keys and their tag, for the note and the ticket alone")
    func letIn() async throws {
        let server = Server([(200, Self.challenge), (200, Self.signedIn())])
        let exchange = exchange(server)
        let answer = try await exchange.signIn(exchange.challenge(), identityToken: "note")
        #expect(answer == .signedIn(SignInKeys(accountTag: Self.tag, readKey: "irk1_read", appWriteKey: "irk1_app",
                                               notificationWriteKey: "irk1_notice")))
        let sent = await server.sent
        #expect(sent.map(\.path) == ["/auth/apple/challenge", "/auth/apple/sign-in"])
        #expect(sent.allSatisfy { $0.key == nil })
        #expect(sent[0].body.isEmpty)
        let body = try JSONSerialization.jsonObject(with: Data(sent[1].body.utf8)) as? [String: Any]
        #expect(body?.keys.sorted() == ["device", "identityToken", "schemaVersion", "ticket"])
        #expect(body?["device"] as? String == "ipad")
        #expect(body?["ticket"] as? String == "t1cket")
    }

    @Test("A Watch takes its own narrow key, and never a full one")
    func watch() async throws {
        func answer(_ key: String) async throws -> SignInAnswer {
            let server = Server([(200, Self.challenge), (200, """
                {"schemaVersion":1,"status":"signedIn","accountTag":"\(Self.tag)","readKey":"irk1_read",
                 "notificationWriteKey":"irk1_notice","watchKey":"\(key)"}
                """)])
            let exchange = SignInExchange(address: "https://ironroad-dev.fly.dev", device: .watch) { try await server.post($0, $1, $2) }
            return try await exchange.signIn(exchange.challenge(), identityToken: "note")
        }
        #expect(try await answer("irw1_key") == .signedIn(SignInKeys(accountTag: Self.tag, readKey: "irk1_read", appWriteKey: "irw1_key",
                                                                     notificationWriteKey: "irk1_notice")))
        await #expect(throws: SignInProblem.unexpected) { _ = try await answer("irk1_full") }
    }

    @Test("A player who is not let in yet gets their two words")
    func waiting() async throws {
        #expect(try await signIn((202, #"{"schemaVersion":1,"status":"waiting","words":["amber","otter"]}"#))
            == .waiting(["amber", "otter"]))
    }

    @Test("Half a set of keys, or somebody without a name, signs nobody in", arguments: [
        signedIn(app: "shared-key"), signedIn(tag: "short"), #"{"schemaVersion":1,"status":"signedIn"}"#,
        #"{"schemaVersion":2,"status":"signedIn"}"#, "", #"{"schemaVersion":1,"status":"waiting","words":[]}"#,
    ])
    func unusable(body: String) async {
        await #expect(throws: SignInProblem.unexpected) { try await signIn((200, body)) }
    }

    @Test("Each refusal says what the player can do", arguments: [
        (401, "sign_in_refused", SignInProblem.refused), (409, "ticket_expired", .tookTooLong),
        (503, "apple_unreachable", .appleUnreachable), (503, "not_open_yet", .notOpenYet),
        (503, "waiting_list_full", .waitingListFull), (503, "too_many_new_players", .tooManyNew), (503, "sign_in_unavailable", .switchedOff),
        (503, "service_unavailable", .unexpected), (404, "", .switchedOff), (500, "", .unexpected),
    ])
    func refusals(status: Int, code: String, problem: SignInProblem) async {
        await #expect(throws: problem) {
            try await signIn((status, #"{"error":{"code":"\#(code)","message":"No."}}"#))
        }
    }

    @Test("With no signal it says so")
    func offline() async {
        await #expect(throws: SignInProblem.offline) { try await exchange(Server([])).challenge() }
    }

    @Test("A sign-out is over once the server has answered, and not before",
          arguments: [(204, true), (401, true), (503, false), (409, false)])
    func signOut(status: Int, isOver: Bool) async {
        let server = Server([(status, "")])
        let owed = OwedSignOut(address: Self.address, appWriteKey: "irk1_app", reason: .apple)
        #expect(await exchange(server).signOut(owed) == isOver)
        #expect(await server.sent == [Sent(path: "/auth/sign-out", body: #"{"reason":"apple","schemaVersion":1}"#, key: "irk1_app")])
        // No signal, or the wrong server: the key goes nowhere else.
        #expect(await exchange(server).signOut(owed) == false)
        let other = Server([(204, "")])
        #expect(await exchange(other, address: "https://ironroad.fly.dev").signOut(owed) == false)
        #expect(await other.sent.isEmpty)
    }

    @Test("An account is deleted with the player's own key, a fresh note and Apple's code", arguments: [
        (202, #"{"schemaVersion":1,"status":"deleting","appleHasForgotten":true}"#, true),
        (202, #"{"schemaVersion":1,"status":"deleting","appleHasForgotten":false}"#, false),
        // The first answer was lost: the account is gone, and its key with it.
        (401, "", false),
    ])
    func deleteAccount(status: Int, body: String, appleHasForgotten: Bool) async throws {
        let server = Server([(200, Self.challenge), (status, body)])
        let exchange = exchange(server)
        let hasForgotten = try await exchange.deleteAccount(exchange.challenge(), identityToken: "note", authorizationCode: "c0de",
                                                            appWriteKey: "irk1_app")
        #expect(hasForgotten == appleHasForgotten)
        #expect(await server.sent.last == Sent(path: "/account/delete",
            body: #"{"authorizationCode":"c0de","identityToken":"note","schemaVersion":1,"ticket":"t1cket"}"#, key: "irk1_app"))
    }

    @Test("A refusal to delete says why, and is never taken for a deletion", arguments: [
        (403, "sign_in_refused", SignInProblem.notTheirAccount), (403, "owner_stays", .ownerStays),
        (409, "ticket_expired", .tookTooLong), (503, "service_unavailable", .unexpected),
    ])
    func deletionRefused(status: Int, code: String, problem: SignInProblem) async {
        let exchange = exchange(Server([(200, Self.challenge), (status, #"{"error":{"code":"\#(code)","message":"No."}}"#)]))
        await #expect(throws: problem) {
            try await exchange.deleteAccount(exchange.challenge(), identityToken: "note", authorizationCode: nil, appWriteKey: "irk1_app")
        }
    }

    @Test("Deleting is offered only on a clear yes", arguments: [
        (200, #"{"schemaVersion":1,"canBeDeleted":true}"#, true), (200, #"{"schemaVersion":1,"canBeDeleted":false}"#, false),
        (401, #"{"schemaVersion":1,"canBeDeleted":true}"#, false), (404, "", false), (200, "{}", false),
    ])
    func canBeDeleted(status: Int, body: String, isOffered: Bool) {
        #expect(SignInExchange.canBeDeleted((status, Data(body.utf8))) == isOffered)
    }

    @Test("Everything it can say passes the display copy policy")
    func copy() {
        for problem in SignInProblem.allCases {
            #expect(DisplayCopyPolicy.violations(in: problem.message).isEmpty, "\(problem.message)")
        }
    }
}
