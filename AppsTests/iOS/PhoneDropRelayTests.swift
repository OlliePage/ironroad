import Foundation
import IronroadCore
import Testing
import WatchConnectivity
@testable import Ironroad

/// A server that, like the real one, puts a box's items in the bag once and answers a repeat with the same ones.
@MainActor
private final class FakeDropServer {
    struct Ask: Equatable {
        let address: URL
        let read: String, write: String, dropID: String
    }

    private(set) var asks: [Ask] = []
    private var opened: Set<String> = []
    var refusal: SkillsAPIError?
    var answersFor: String?

    func open(_ address: URL, _ read: String, _ write: String, _ dropID: String) throws -> OpenDropsResponse {
        asks.append(.init(address: address, read: read, write: write, dropID: dropID))
        if let refusal { throw refusal }
        let isFirst = opened.insert(dropID).inserted
        return .init(workoutID: answersFor ?? dropID, items: [.init(itemID: "lamp_lesser", quantity: 2)],
                     opened: true, duplicate: !isFirst, newItemIDs: isFirst ? ["lamp_lesser"] : [])
    }
}

/// The iPhone opens a loot box or clue casket for the Watch, because the app write key never leaves it.
@MainActor
@Suite("Opening a box for the Watch", .serialized)
struct PhoneDropRelayTests {
    private let settings = ConnectionSettings.preview()
    private let server = FakeDropServer()
    private var scope: String { ReadRequestIdentity.current(settings).scope }
    private var request: DropRelayRequest { .init(dropID: "w1", readScope: scope) }

    init() {
        settings.serverURLString = "https://box-test.invalid"
        settings.readKey = "read-key"
        settings.appWriteKey = "write-key"
    }

    private func relay() -> PhoneDropRelay {
        PhoneDropRelay(settings: settings, open: { [server] in try await server.open($0, $1, $2, $3) })
    }

    @Test("The box is opened with this iPhone's own keys, and its own pages hear of it")
    func opensOnce() async throws {
        let relay = relay()
        let response = try await relay.open(request).response()
        #expect(response.items == [.init(itemID: "lamp_lesser", quantity: 2)])
        #expect(response.newItemIDs == ["lamp_lesser"] && !response.duplicate)
        #expect(server.asks == [.init(address: try #require(URL(string: "https://box-test.invalid")),
                                      read: "read-key", write: "write-key", dropID: "w1")])
        #expect(relay.lastOpened == .init(dropID: "w1", identity: .current(settings)))
    }

    @Test("Asked again after a lost answer, it brings the same items")
    func aRepeat() async throws {
        let relay = relay()
        let first = try await relay.open(request).response()
        let again = try await relay.open(request).response()
        #expect(again.items == first.items && again.duplicate)
    }

    @Test("A box of another account, or none at all, is not asked for")
    func anotherAccount() async {
        let relay = relay()
        for request in [DropRelayRequest(dropID: "w1", readScope: "another"), .init(dropID: "", readScope: scope)] {
            #expect(await relay.open(request) == .failed(.connectionChanged))
        }
        #expect(server.asks.isEmpty && relay.lastOpened == nil)
    }

    @Test("Without the app write key nothing is asked", arguments: ["", " \n"])
    func noWriteKey(key: String) async {
        settings.appWriteKey = key
        #expect(await relay().open(request) == .failed(.writeNotConfigured))
        #expect(server.asks.isEmpty)
    }

    @Test("The Watch hears why it did not open", arguments: [
        (SkillsAPIError.conflict, DropRelayFailure.notFinal), (.server(status: 404), .missing), (.unauthorised, .unauthorised),
        (.writeNotConfigured, .writeNotConfigured), (.transport, .unconfirmed), (.server(status: 503), .unconfirmed)
    ])
    func whyNot(refusal: SkillsAPIError, failure: DropRelayFailure) async {
        server.refusal = refusal
        let relay = relay()
        #expect(await relay.open(request) == .failed(failure))
        #expect(relay.lastOpened == nil)
    }

    @Test("An answer for another box opens nothing")
    func anAnswerForAnotherBox() async {
        server.answersFor = "w2"
        let relay = relay()
        #expect(await relay.open(request) == .failed(.unconfirmed))
        #expect(relay.lastOpened == nil)
    }

    @Test("An account changed while the server answers is not told of the old one's box")
    func accountChangesMidway() async {
        let settings = settings, server = server
        let relay = PhoneDropRelay(settings: settings, open: {
            let response = try await server.open($0, $1, $2, $3)
            await MainActor.run { settings.readKey = "account-b" }
            return response
        })
        #expect(await relay.open(request) == .failed(.connectionChanged))
        #expect(server.asks.count == 1 && relay.lastOpened == nil)
    }

    // MARK: The Watch's message

    private func answer(to message: [String: Any]) async -> DropRelayReply {
        await withCheckedContinuation { continuation in
            settings.session(.default, didReceiveMessage: message, replyHandler: {
                continuation.resume(returning: DropRelayReply.decode(reply: $0))
            })
        }
    }

    @Test("Until the app has set the relay up, the iPhone says that it is not ready", .timeLimit(.minutes(1)))
    func notReadyBeforeLaunch() async {
        #expect(await answer(to: request.message) == .failed(.phoneNotReady))
    }

    @Test("The Watch's message reaches the relay and its answer goes back", .timeLimit(.minutes(1)))
    func messageReachesTheRelay() async throws {
        let relay = relay()
        settings.dropRelayHandler = { await relay.open($0) }
        #expect(try await answer(to: request.message).response().items == [.init(itemID: "lamp_lesser", quantity: 2)])
        #expect(server.asks.map(\.dropID) == ["w1"])
    }
}
