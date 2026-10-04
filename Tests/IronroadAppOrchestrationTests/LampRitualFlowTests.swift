import IronroadCore
import Testing
@testable import IronroadAppOrchestration

private let outcome = LampRitualOutcome(response: LampSpendResponse(
    requestID: "lamp-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", itemID: "lamp_lesser", skill: .quads, quantity: 1,
    xpByLamp: [412], levelBefore: 27, levelAfter: 28, bag: .empty, duplicate: false))
private let predicted = LampRitualOutcome(
    predicted: try! LampSpend.spend(grade: .lesser, quantity: 1, atTotalXP: 0, rules: .default).get(),
                                          skill: .quads, grade: .lesser, quantity: 1)
private let applying = LampRitualPhase.applying(predicted, revealDone: false)

@Suite("Lamp ritual flow")
struct LampRitualFlowTests {
    @Test("The hold plays the light at once; the server's answer takes over the same reveal")
    func happyPath() {
        var phase = LampRitualPhase.choosing
        phase = LampRitualFlow.reduce(phase, .select(.quads))
        #expect(phase == .selected(.quads))
        phase = LampRitualFlow.reduce(phase, .holdCompleted(predicted))
        #expect(phase == applying)
        phase = LampRitualFlow.reduce(phase, .confirmed(outcome))
        #expect(phase == .revealing(outcome))
        phase = LampRitualFlow.reduce(phase, .revealFinished)
        #expect(phase == .result(outcome))
    }

    @Test("A slow answer holds the finished light, then goes straight to the server's result")
    func slowAnswer() {
        let done = LampRitualFlow.reduce(applying, .revealFinished)
        #expect(done == .applying(predicted, revealDone: true))
        #expect(LampRitualFlow.reduce(done, .revealFinished) == done)
        #expect(LampRitualFlow.reduce(done, .confirmed(outcome)) == .result(outcome))
        #expect(LampRitualFlow.reduce(done, .failed(.notSent)) == .failed(.notSent))
    }

    @Test("A second hold completion while applying changes nothing")
    func doubleHold() {
        #expect(LampRitualFlow.reduce(applying, .holdCompleted(predicted)) == applying)
        #expect(LampRitualFlow.reduce(.choosing, .holdCompleted(predicted)) == .choosing)
        #expect(LampRitualFlow.reduce(.selected(.chest), .holdCompleted(predicted)) == .selected(.chest))
        #expect(LampRitualFlow.reduce(applying, .select(.chest)) == applying)
    }

    @Test("Known failures return to choosing; unknown ones stay until checked")
    func failures() {
        #expect(LampRitualFlow.reduce(applying, .failed(.refused)) == .failed(.refused))
        #expect(LampRitualFlow.reduce(.applying(predicted, revealDone: true), .failed(.unconfirmed)) == .failed(.unconfirmed))
        #expect(LampRitualFlow.reduce(.failed(.refused), .dismissFailure) == .choosing)
        #expect(LampRitualFlow.reduce(.failed(.notSent), .dismissFailure) == .choosing)
        #expect(LampRitualFlow.reduce(.failed(.unconfirmed), .dismissFailure) == .failed(.unconfirmed))
        #expect(LampRitualFlow.reduce(.failed(.unconfirmed), .confirmed(outcome)) == .revealing(outcome))
    }

    @Test("A missing key while checking stays on Check result")
    func checkNeedsKey() {
        #expect(LampRitualFlow.reduce(.failed(.unconfirmed), .failed(.checkNeedsWriteKey)) == .failed(.checkNeedsWriteKey))
        #expect(LampRitualFlow.reduce(.failed(.checkNeedsWriteKey), .dismissFailure) == .failed(.checkNeedsWriteKey))
    }

    @Test("Reopening after a lost reply starts at Check result")
    func initial() {
        #expect(LampRitualFlow.initialPhase(hasPendingRequest: true, isStorageBlocked: false) == .failed(.unconfirmed))
        #expect(LampRitualFlow.initialPhase(hasPendingRequest: false, isStorageBlocked: true) == .failed(.recoveryBlocked))
        #expect(LampRitualFlow.initialPhase(hasPendingRequest: false, isStorageBlocked: false) == .choosing)
    }

    @Test("Rub another needs a known, positive remaining count")
    func rubAnother() {
        #expect(LampRitualFlow.offersRubAnother(left: 2, stockFresh: true, levelsLive: true))
        #expect(!LampRitualFlow.offersRubAnother(left: 0, stockFresh: true, levelsLive: true))
        #expect(!LampRitualFlow.offersRubAnother(left: nil, stockFresh: true, levelsLive: true))
        #expect(!LampRitualFlow.offersRubAnother(left: 2, stockFresh: false, levelsLive: true))
        #expect(!LampRitualFlow.offersRubAnother(left: 2, stockFresh: true, levelsLive: false))
        #expect(LampRitualFlow.reduce(.result(outcome), .rubAnother) == .choosing)
    }

    @Test("A later failure cannot downgrade an unresolved request to a dismissable one")
    func noDowngrade() {
        #expect(LampRitualFlow.reduce(.failed(.unconfirmed), .failed(.notSent)) == .failed(.unconfirmed))
        #expect(LampRitualFlow.reduce(.failed(.unconfirmed), .failed(.writeKeyMissing)) == .failed(.unconfirmed))
        #expect(LampRitualFlow.reduce(.failed(.unconfirmed), .failed(.refused)) == .failed(.refused))
        #expect(LampRitualFlow.reduce(.failed(.recoveryBlocked), .failed(.unconfirmed)) == .failed(.unconfirmed))
    }

    @Test("No stray event from an in-flight or unresolved phase invites a fresh spend")
    func neverBackToChoosing() {
        let phases: [LampRitualPhase] = [applying, .applying(predicted, revealDone: true), .revealing(outcome), .failed(.unconfirmed), .failed(.recoveryBlocked)]
        let events: [LampRitualEvent] = [
            .select(.chest), .deselect, .holdCompleted(predicted), .failed(.notSent), .failed(.writeKeyMissing),
            .revealFinished, .rubAnother, .dismissFailure,
        ]
        for phase in phases {
            for event in events {
                let next = LampRitualFlow.reduce(phase, event)
                #expect(next != .choosing, "\(phase) + \(event)")
                if case .selected = next { Issue.record("\(phase) + \(event) reached selected") }
            }
        }
    }

    @Test("A replayed spend goes straight to the result, never the reveal")
    func duplicateSkipsReveal() {
        let replay = LampRitualOutcome(response: LampSpendResponse(
            requestID: "lamp-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", itemID: "lamp_lesser", skill: .quads, quantity: 1,
            xpByLamp: [412], levelBefore: 27, levelAfter: 28, bag: .empty, duplicate: true))
        #expect(LampRitualFlow.reduce(applying, .confirmed(replay)) == .result(replay))
        #expect(LampRitualFlow.reduce(.failed(.unconfirmed), .confirmed(replay)) == .result(replay))
        #expect(LampRitualFlow.reduce(applying, .confirmed(outcome)) == .revealing(outcome))
    }
}
