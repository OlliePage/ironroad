import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

private let outcome = LampRitualOutcome(response: LampSpendResponse(
    requestID: "lamp-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", itemID: "lamp_lesser", skill: .quads, quantity: 1,
    xpByLamp: [412], levelBefore: 27, levelAfter: 28, bag: .empty, duplicate: false))

@Suite("Lamp ritual flow")
struct LampRitualFlowTests {
    @Test("Choose, hold, confirm, reveal, result")
    func happyPath() {
        var phase = LampRitualPhase.choosing
        phase = LampRitualFlow.reduce(phase, .select(.quads))
        #expect(phase == .selected(.quads))
        phase = LampRitualFlow.reduce(phase, .holdCompleted)
        #expect(phase == .submitting(.quads))
        phase = LampRitualFlow.reduce(phase, .confirmed(outcome))
        #expect(phase == .revealing(outcome))
        phase = LampRitualFlow.reduce(phase, .revealFinished)
        #expect(phase == .result(outcome))
    }

    @Test("A second hold completion while submitting changes nothing")
    func doubleHold() {
        #expect(LampRitualFlow.reduce(.submitting(.quads), .holdCompleted) == .submitting(.quads))
        #expect(LampRitualFlow.reduce(.choosing, .holdCompleted) == .choosing)
        #expect(LampRitualFlow.reduce(.submitting(.quads), .select(.chest)) == .submitting(.quads))
    }

    @Test("Known failures return to choosing; unknown ones stay until checked")
    func failures() {
        #expect(LampRitualFlow.reduce(.submitting(.quads), .failed(.refused)) == .failed(.refused))
        #expect(LampRitualFlow.reduce(.failed(.refused), .dismissFailure) == .choosing)
        #expect(LampRitualFlow.reduce(.failed(.notSent), .dismissFailure) == .choosing)
        #expect(LampRitualFlow.reduce(.failed(.unconfirmed), .dismissFailure) == .failed(.unconfirmed))
        #expect(LampRitualFlow.reduce(.failed(.unconfirmed), .confirmed(outcome)) == .revealing(outcome))
    }

    @Test("Reopening after a lost reply starts at Check result")
    func initial() {
        #expect(LampRitualFlow.initialPhase(hasPendingRequest: true, isStorageBlocked: false) == .failed(.unconfirmed))
        #expect(LampRitualFlow.initialPhase(hasPendingRequest: false, isStorageBlocked: true) == .failed(.recoveryBlocked))
        #expect(LampRitualFlow.initialPhase(hasPendingRequest: false, isStorageBlocked: false) == .choosing)
    }

    @Test("Rub another needs a known, positive remaining count")
    func rubAnother() {
        #expect(LampRitualFlow.offersRubAnother(left: 2))
        #expect(!LampRitualFlow.offersRubAnother(left: 0))
        #expect(!LampRitualFlow.offersRubAnother(left: nil))
        #expect(LampRitualFlow.reduce(.result(outcome), .rubAnother) == .choosing)
    }
}
