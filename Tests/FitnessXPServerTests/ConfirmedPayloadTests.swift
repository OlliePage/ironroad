import Foundation
import Testing

@testable import FitnessXPServer

@Suite("Confirmed Hevy webhook payload")
struct ConfirmedPayloadTests {

    /// Verbatim from the Hevy developer settings page. This is the contract,
    /// not a guess — if this test ever fails, Hevy changed the payload.
    private let sample = #"""
    {
      "workoutId": "f1085cdb-32b2-4003-967d-53a3af8eaecb"
    }
    """#

    @Test("The documented sample decodes via the known-good path")
    func documentedSample() throws {
        let payload = try WebhookPayload.decode(from: Data(sample.utf8))
        #expect(payload.workoutID == "f1085cdb-32b2-4003-967d-53a3af8eaecb")
        #expect(payload.matchedShape == .topLevelWorkoutID)
    }

    @Test("Whitespace and formatting do not matter")
    func compactForm() throws {
        let payload = try WebhookPayload.decode(
            from: Data(#"{"workoutId":"f1085cdb-32b2-4003-967d-53a3af8eaecb"}"#.utf8)
        )
        #expect(payload.matchedShape == .topLevelWorkoutID)
    }

    @Test("A fallback firing is a signal that Hevy changed the payload")
    func fallbacksStillWork() throws {
        // Kept because the payload has no published schema and so can change
        // without notice. matchedShape is what makes that visible.
        let payload = try WebhookPayload.decode(from: Data(#"{"workout":{"id":"w9"}}"#.utf8))
        #expect(payload.matchedShape != .topLevelWorkoutID)
        #expect(payload.workoutID == "w9")
    }
}
