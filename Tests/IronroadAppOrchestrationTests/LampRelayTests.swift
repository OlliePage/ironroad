import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

private func request(scope: String = "scope-a", quantity: Int = 1, operationID: String = "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2") -> LampRelayRequest {
    LampRelayRequest(operationID: operationID, readScope: scope, itemID: "lamp_lesser", skill: .quads, quantity: quantity)
}

@Suite("Lamp relay envelope")
struct LampRelayTests {
    @Test("The server request ID is derived from the Watch's stable operation")
    func serverID() {
        #expect(request().serverRequestID == "lamp-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2")
        #expect(LampSpendConstants.isValidRequestID(request().serverRequestID))
    }

    @Test("Only one lamp, a real lamp, a lowercase UUID and the current scope are valid")
    func validity() {
        #expect(request().isValid(expectedScope: "scope-a"))
        #expect(!request().isValid(expectedScope: "scope-b"))
        #expect(!request(quantity: 2).isValid(expectedScope: "scope-a"))
        #expect(!request(operationID: "8F2B41C0-7E9D-4A65-83BA-1E7C9D05F3A2").isValid(expectedScope: "scope-a"))
        #expect(!LampRelayRequest(operationID: "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", readScope: "scope-a",
                                  itemID: "potion_bonus_xp", skill: .quads, quantity: 1).isValid(expectedScope: "scope-a"))
    }

    @Test("Requests and replies survive the WatchConnectivity dictionary")
    func roundTrip() {
        #expect(LampRelayRequest.decode(message: request().message) == request())
        let response = LampSpendResponse(requestID: request().serverRequestID, itemID: "lamp_lesser", skill: .quads,
            quantity: 1, xpByLamp: [412], levelBefore: 27, levelAfter: 28, bag: .empty, duplicate: false)
        for reply in [LampRelayReply.notAccepted("busy"), .pending, .refused, .confirmed(response)] {
            #expect(LampRelayReply.decode(reply: reply.message) == reply)
        }
    }

    @Test("A message with extra keys is not a lamp request")
    func strictMessage() {
        var message = request().message
        message["requestConnectionConfiguration"] = UUID().uuidString
        #expect(LampRelayRequest.decode(message: message) == nil)
    }

    @Test("A garbled or empty reply counts as unknown, never success")
    func malformedIsPending() {
        #expect(LampRelayReply.decode(reply: [:]) == .pending)
        #expect(LampRelayReply.decode(reply: [LampRelayReply.replyKey: Data("nonsense".utf8)]) == .pending)
    }
}
