import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("Lamp ritual outcome")
struct LampRitualOutcomeTests {
    @Test("The outcome carries what the server paid, including a duplicate replay")
    func fromResponse() {
        let response = LampSpendResponse(requestID: "lamp-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", itemID: "lamp_greater",
            skill: .quads, quantity: 2, xpByLamp: [400, 412], levelBefore: 27, levelAfter: 28, bag: .empty, duplicate: true)
        let outcome = LampRitualOutcome(response: response)
        #expect(outcome.grade == .greater)
        #expect(outcome.xp == 812)
        #expect(outcome.crossedLevel)
        #expect(outcome.duplicate)
        #expect(outcome.id == response.requestID)
    }

    @Test("Only an unknown result or blocked recovery demands Check result")
    func failures() {
        #expect(LampRitualFailure.unconfirmed.needsCheckResult)
        #expect(LampRitualFailure.recoveryBlocked.needsCheckResult)
        #expect(LampRitualFailure.checkNeedsWriteKey.needsCheckResult)
        #expect(!LampRitualFailure.writeKeyMissing.needsCheckResult)
        #expect(!LampRitualFailure.notSent.needsCheckResult)
        #expect(!LampRitualFailure.refused.needsCheckResult)
        #expect(LampRitualFailure.refused.message == LampSpendPresentation.failureNotApplied)
        #expect(LampRitualFailure.writeKeyMissing.message == LampSpendPresentation.failureWriteKey)
    }
}
