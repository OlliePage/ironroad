import Foundation
import Testing

@testable import IronroadQA

/// Pins the exact text `ironroad-qa send` prints at every step — pure
/// data-in/text-out, unit-tested here rather than proven only by running the
/// untested-by-design `ironroad-qa` executable, matching the precedent
/// `QAClockCommandOutcome` and `CaptureOutcomeMessage` already set (Task 20
/// review, Important 5).
@Suite("Send outcome message")
struct SendOutcomeMessageTests {

    // MARK: - Preflight

    @Test("The missing-fixture message names the requested name and the exact path checked")
    func missingFixtureMessageExactText() {
        #expect(
            SendOutcomeMessage.missingFixture(name: "ghost", path: ".build/qa-smoke-fixtures/ghost.json")
                == "No fixture named 'ghost' at .build/qa-smoke-fixtures/ghost.json"
        )
    }

    @Test("The missing-exercise-templates message tells the operator exactly how to fix it")
    func missingExerciseTemplatesMessageNamesTheFix() {
        let message = SendOutcomeMessage.missingExerciseTemplates(path: "tools/qa/fixtures/exercise-templates.json")
        #expect(message.contains("tools/qa/fixtures/exercise-templates.json"))
        #expect(message.contains("ironroad-qa capture templates"))
    }

    // MARK: - Totals

    @Test("Total level before/after report the plain number, with no other text")
    func totalLevelMessages() {
        #expect(SendOutcomeMessage.totalLevelBefore(15) == "Total level before: 15")
        #expect(SendOutcomeMessage.totalLevelAfter(18) == "Total level after: 18")
    }

    // MARK: - Per-replay progress

    @Test("A completed replay line names the index, total, fixture name, minted id and completion instant")
    func replayCompletedExactText() {
        let completedAt = Date(timeIntervalSince1970: 1_631_800_000) // 2021-09-16T13:46:40Z
        let message = SendOutcomeMessage.replayCompleted(
            index: 2, total: 3, name: "smoke", workoutID: "abc-123", completedAt: completedAt
        )
        #expect(message == "[2/3] smoke → abc-123 completed at 2021-09-16T13:46:40Z")
    }

    @Test("A failed replay line quotes the ledger's own error text")
    func replayFailedIncludesLedgerError() {
        let message = SendOutcomeMessage.replayFailed(
            index: 1, total: 3, name: "smoke", workoutID: "abc-123", error: "scoring blew up"
        )
        #expect(message.contains("[1/3] smoke → abc-123"))
        #expect(message.contains("scoring blew up"))
    }

    @Test("A failed replay with no ledger error text still produces a complete sentence, not a blank or 'nil'")
    func replayFailedWithNoErrorTextDoesNotPrintNil() {
        let message = SendOutcomeMessage.replayFailed(
            index: 1, total: 1, name: "smoke", workoutID: "abc-123", error: nil
        )
        #expect(!message.lowercased().contains("nil"))
        // Not `!message.isEmpty` — every branch of `replayFailed` interpolates
        // a literal, so that assertion could never fail regardless of what
        // this function does (a review finding). Assert the actual fallback
        // text, and that the nil-error branch still composes the full
        // `[i/N] name → id` preamble rather than short-circuiting it.
        #expect(message == "[1/1] smoke → abc-123 failed to ingest: the ledger recorded no reason")
    }

    @Test("A timed-out replay line names the configured timeout")
    func replayTimedOutNamesTimeout() {
        let message = SendOutcomeMessage.replayTimedOut(
            index: 1, total: 1, name: "smoke", workoutID: "abc-123", timeout: 30
        )
        #expect(message.contains("[1/1] smoke → abc-123"))
        #expect(message.contains("30s"))
    }

    // MARK: - Clock advance

    @Test("The clock-advanced line names both the interval and the resulting instant")
    func clockAdvancedExactText() {
        let instant = Date(timeIntervalSince1970: 1_631_800_000) // 2021-09-16T13:46:40Z
        let message = SendOutcomeMessage.clockAdvanced(by: QADuration(seconds: 172_800), to: instant)
        #expect(message.contains("2d"))
        #expect(message.contains("2021-09-16T13:46:40Z"))
    }

    // MARK: - The pending Energy-XP note

    @Test("The pending-outcome note is printed after at least one completed replay, with the exact pinned wording")
    func pendingEnergyOutcomeNoteExactText() {
        #expect(
            SendOutcomeMessage.pendingEnergyOutcomeNote(replaysCompleted: 1)
                == "The last replay is pending its Energy outcome; `ironroad-qa clock advance 1d` finalises it as neutral."
        )
    }

    @Test("The pending-outcome note is unchanged regardless of how many replays completed")
    func pendingEnergyOutcomeNoteSameForAnyPositiveCount() {
        #expect(
            SendOutcomeMessage.pendingEnergyOutcomeNote(replaysCompleted: 1)
                == SendOutcomeMessage.pendingEnergyOutcomeNote(replaysCompleted: 60)
        )
    }

    @Test("No note is printed when no replay actually completed")
    func noNoteWhenNoneCompleted() {
        // Unreachable through the live CLI today — `QACommandLine` never
        // produces a `repeatCount` of zero, so a real `send` invocation that
        // reaches this print always has `replaysCompleted >= 1` — but this
        // function takes no `QACommand` and cannot enforce that on its own
        // callers, so the branch is proven directly here rather than left as
        // an unexercised assumption.
        #expect(SendOutcomeMessage.pendingEnergyOutcomeNote(replaysCompleted: 0) == nil)
    }
}
