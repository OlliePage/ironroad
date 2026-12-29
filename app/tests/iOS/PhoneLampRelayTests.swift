import Foundation
import IronroadCore
import Testing
@testable import Ironroad

/// A server that, like the real one, replays a request ID it has already
/// applied before checking stock.
@MainActor
private final class FakeLampServer {
    var stock = 3
    var applied: [String: LampSpendResponse] = [:]
    var sends = 0
    var losesNextReply = false
    var refuses = false

    func send(_ request: LampSpendRequest) throws -> LampSpendResponse {
        sends += 1
        if refuses { throw LampSpendRefusal.insufficientHeld }
        if let earlier = applied[request.requestID] {
            return .init(requestID: earlier.requestID, itemID: earlier.itemID, skill: earlier.skill, quantity: earlier.quantity,
                         xpByLamp: earlier.xpByLamp, levelBefore: earlier.levelBefore, levelAfter: earlier.levelAfter,
                         bag: earlier.bag, duplicate: true)
        }
        stock -= request.quantity
        let response = lampResponse(request)
        applied[request.requestID] = response
        if losesNextReply { losesNextReply = false; throw SkillsAPIError.transport }
        return response
    }
}

@MainActor
@Suite("Lamp relay on iPhone", .serialized)
struct PhoneLampRelayTests {
    private func relayRequest(_ fixture: LampRecoveryFixture, operation: String = UUID().uuidString.lowercased()) -> LampRelayRequest {
        LampRelayRequest(operationID: operation, readScope: fixture.scope, itemID: "lamp_lesser", skill: .quads, quantity: 1)
    }

    @Test("A relayed rub spends once under the derived request ID")
    func confirms() async throws {
        let fixture = try LampRecoveryFixture()
        let server = FakeLampServer()
        let book = fixture.book { try server.send($0) }
        let request = relayRequest(fixture)
        guard case .confirmed(let response) = await book.relay(request) else { Issue.record("not confirmed"); return }
        #expect(response.requestID == request.serverRequestID)
        #expect(server.stock == 2)
    }

    @Test("Delivering the same operation again replays instead of spending")
    func duplicateDelivery() async throws {
        let fixture = try LampRecoveryFixture()
        let server = FakeLampServer()
        let book = fixture.book { try server.send($0) }
        let request = relayRequest(fixture)
        _ = await book.relay(request)
        guard case .confirmed(let again) = await book.relay(request) else { Issue.record("not confirmed"); return }
        #expect(again.duplicate)
        #expect(server.stock == 2)
    }

    @Test("A second delivery while the first is in flight does not send again", .timeLimit(.minutes(1)))
    func concurrentDelivery() async throws {
        let fixture = try LampRecoveryFixture()
        let server = FakeLampServer()
        let gate = AsyncStream<Void>.makeStream()
        let sending = AsyncStream<Void>.makeStream()
        let book = fixture.book { request in
            sending.continuation.yield()
            for await _ in gate.stream { break }
            return try server.send(request)
        }
        let request = relayRequest(fixture)
        async let first = book.relay(request)
        for await _ in sending.stream { break }
        #expect(await book.relay(request) == .pending)
        gate.continuation.yield()
        guard case .confirmed = await first else { Issue.record("first not confirmed"); return }
        #expect(server.sends == 1)
    }

    @Test("A lost reply is pending; asking again confirms the same spend")
    func lostReply() async throws {
        let fixture = try LampRecoveryFixture()
        let server = FakeLampServer()
        server.losesNextReply = true
        let book = fixture.book { try server.send($0) }
        let request = relayRequest(fixture)
        #expect(await book.relay(request) == .pending)
        #expect(book.pendingRequest?.requestID == request.serverRequestID)
        guard case .confirmed = await book.relay(request) else { Issue.record("not confirmed"); return }
        #expect(server.stock == 2)
    }

    @Test("An unresolved phone spend makes the Watch wait, sending nothing")
    func busy() async throws {
        let fixture = try LampRecoveryFixture()
        let server = FakeLampServer()
        server.losesNextReply = true
        let book = fixture.book { try server.send($0) }
        await book.spend(grade: .lesser, skill: .chest, quantity: 1)
        let sendsBefore = server.sends
        #expect(await book.relay(relayRequest(fixture)) == .notAccepted("busy"))
        #expect(server.sends == sendsBefore)
    }

    @Test("A request from another account or for two lamps is refused unsent")
    func scope() async throws {
        let fixture = try LampRecoveryFixture()
        let server = FakeLampServer()
        let book = fixture.book { try server.send($0) }
        let foreign = LampRelayRequest(operationID: UUID().uuidString.lowercased(), readScope: "other", itemID: "lamp_lesser", skill: .quads, quantity: 1)
        let two = LampRelayRequest(operationID: UUID().uuidString.lowercased(), readScope: fixture.scope, itemID: "lamp_lesser", skill: .quads, quantity: 2)
        #expect(await book.relay(foreign) == .notAccepted("connectionChanged"))
        #expect(await book.relay(two) == .notAccepted("connectionChanged"))
        #expect(server.sends == 0)
    }

    @Test("A proven refusal is relayed as refused")
    func refused() async throws {
        let fixture = try LampRecoveryFixture()
        let server = FakeLampServer()
        server.refuses = true
        let book = fixture.book { try server.send($0) }
        #expect(await book.relay(relayRequest(fixture)) == .refused)
    }

    @Test("A sent rub stays pending when the account changes mid-flight and the new account's record is unreadable")
    func accountChangesMidFlight() async throws {
        let fixture = try LampRecoveryFixture()
        let server = FakeLampServer()
        let originalScope = fixture.scope
        let book = fixture.book { request in
            let response = try server.send(request)
            fixture.settings.readKey = "account-b"
            let newScope = ReadRequestIdentity.current(fixture.settings).scope
            try FileManager.default.createDirectory(at: fixture.directory, withIntermediateDirectories: true)
            try Data("garbage".utf8).write(to: fixture.storage.fileURL(scope: newScope))
            await Task.yield()
            await Task.yield()
            return response
        }
        #expect(await book.relay(relayRequest(fixture)) == .pending)
        #expect(server.sends == 1)
        // The scope change must have happened before the send returned, or the .pending above proves nothing.
        #expect(ReadRequestIdentity.current(fixture.settings).scope != originalScope)
        #expect(book.pendingRequest == nil)
    }

    @Test("Without a write key nothing is sent")
    func noWriteKey() async throws {
        let fixture = try LampRecoveryFixture()
        let server = FakeLampServer()
        fixture.settings.appWriteKey = ""
        let book = fixture.book { try server.send($0) }
        #expect(await book.relay(relayRequest(fixture)) == .notAccepted("writeNotConfigured"))
        #expect(server.sends == 0)
    }

    @Test("A write key lost after a lost reply leaves the redelivery pending")
    func writeKeyLostAfterSend() async throws {
        let fixture = try LampRecoveryFixture()
        let server = FakeLampServer()
        server.losesNextReply = true
        let book = fixture.book { try server.send($0) }
        let request = relayRequest(fixture)
        #expect(await book.relay(request) == .pending)
        fixture.settings.appWriteKey = ""
        #expect(await book.relay(request) == .pending)
        #expect(server.sends == 1)
    }

    @Test("A Watch rub celebrates on the Watch, never with the iPhone's haptic")
    func relayDoesNotCelebrateOnPhone() async throws {
        let fixture = try LampRecoveryFixture()
        let server = FakeLampServer()
        server.losesNextReply = true
        let recorder = CelebrationFeedbackRecorder()
        let book = PhoneLampSpendBook(settings: fixture.settings, storage: fixture.storage,
                                      send: { _, _, _, request in try server.send(request) }, feedback: recorder)
        let lost = relayRequest(fixture)
        #expect(await book.relay(lost) == .pending)
        guard case .confirmed = await book.relay(lost) else { Issue.record("retry not confirmed"); return }
        guard case .confirmed = await book.relay(relayRequest(fixture)) else { Issue.record("not confirmed"); return }
        #expect(recorder.sizes.isEmpty)
        await book.spend(grade: .lesser, skill: .chest, quantity: 1)
        #expect(recorder.sizes == [.small])
    }
}
