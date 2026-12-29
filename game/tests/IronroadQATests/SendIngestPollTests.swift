import Foundation
import Testing

@testable import IronroadQA

/// `SendIngestPoll` is the pure decision `ironroad-qa send` makes on every
/// check of `GET /dev/ingest/<id>` while waiting for one replay's ledger row
/// to reach a terminal state. Kept as a pure function of the poll result and
/// the elapsed time — never reaching for a clock, a socket or `Task.sleep`
/// itself — specifically so this suite can prove the property the whole
/// design leans on without a live server or a real sleep: `send` must never
/// tell its caller to advance the QA clock while a row is still
/// `.stillWaiting`. `SQLiteIngestLedger.claim`'s 300-second `staleAfter`
/// window is measured on the QA clock, so advancing it early would make a
/// row `send` itself just claimed look stale to a later delivery, which
/// could then reclaim and re-score it (Task 22 brief, Important 2).
@Suite("Send ingest poll")
struct SendIngestPollTests {

    private static let timeout: TimeInterval = 30

    // MARK: - Not yet claimed (404 → nil)

    @Test("A workout the ledger has never heard of is still waiting, not a failure")
    func neverHeardOfIsStillWaiting() {
        let outcome = SendIngestPoll.evaluate(status: nil, elapsed: 0, timeout: Self.timeout)
        #expect(outcome == .stillWaiting)
    }

    @Test("Not yet claimed, but comfortably past the timeout, times out")
    func neverHeardOfPastTimeoutTimesOut() {
        // Distinct from `elapsedExactlyAtTimeoutTimesOut` below: this is
        // "well past", not "exactly at", the boundary — the two used to be
        // byte-identical inputs and expectations (a review found the
        // duplicate), so this one is now deliberately not on the boundary.
        let outcome = SendIngestPoll.evaluate(status: nil, elapsed: Self.timeout + 10, timeout: Self.timeout)
        #expect(outcome == .timedOut)
    }

    // MARK: - In flight

    @Test("An in-flight row is still waiting, however long it has been in flight, provided the poll timeout has not elapsed")
    func inFlightIsStillWaiting() {
        let status = QAIngestStatusPayload(workoutID: "w1", status: .inFlight(since: Date()))
        let outcome = SendIngestPoll.evaluate(status: status, elapsed: 1, timeout: Self.timeout)
        #expect(outcome == .stillWaiting)
    }

    @Test("An in-flight row past the timeout times out rather than waiting forever")
    func inFlightPastTimeoutTimesOut() {
        let status = QAIngestStatusPayload(workoutID: "w1", status: .inFlight(since: Date()))
        let outcome = SendIngestPoll.evaluate(status: status, elapsed: Self.timeout + 1, timeout: Self.timeout)
        #expect(outcome == .timedOut)
    }

    // MARK: - Completed

    @Test("A completed row is reported as completed with the ledger's own instant, regardless of elapsed time")
    func completedReportsLedgerInstant() {
        let completedAt = Date(timeIntervalSince1970: 1_800_000_000)
        let status = QAIngestStatusPayload(workoutID: "w1", status: .completed(at: completedAt))
        // Even past the timeout: a terminal state that arrives late is still
        // the answer, not a race with the timeout check.
        let outcome = SendIngestPoll.evaluate(status: status, elapsed: Self.timeout + 100, timeout: Self.timeout)
        #expect(outcome == .completed(at: completedAt))
    }

    // MARK: - Failed

    @Test("A failed row is reported as failed with the ledger's own error text")
    func failedReportsLedgerError() {
        let status = QAIngestStatusPayload(workoutID: "w1", status: .failed(at: Date(), error: "boom"))
        let outcome = SendIngestPoll.evaluate(status: status, elapsed: 0, timeout: Self.timeout)
        #expect(outcome == .failed(error: "boom"))
    }

    @Test("A failed row is reported as failed even before the timeout would otherwise have elapsed")
    func failedDoesNotWaitForTimeout() {
        // Distinguishes "terminal beats waiting" from "terminal only checked
        // once we would otherwise have timed out" — a poll loop that checked
        // the timeout first would still pass every other test here but would
        // report `.timedOut` instead of `.failed` whenever both conditions
        // happened to be true at once.
        let status = QAIngestStatusPayload(workoutID: "w1", status: .failed(at: Date(), error: "boom"))
        let outcome = SendIngestPoll.evaluate(status: status, elapsed: Self.timeout, timeout: Self.timeout)
        #expect(outcome == .failed(error: "boom"))
    }

    // MARK: - Boundary

    @Test("Elapsed exactly equal to the timeout, with no terminal state yet, times out rather than waiting once more")
    func elapsedExactlyAtTimeoutTimesOut() {
        let outcome = SendIngestPoll.evaluate(status: nil, elapsed: Self.timeout, timeout: Self.timeout)
        #expect(outcome == .timedOut)
    }

    @Test("Elapsed a hair below the timeout still waits")
    func elapsedJustBelowTimeoutStillWaits() {
        let outcome = SendIngestPoll.evaluate(status: nil, elapsed: Self.timeout - 0.001, timeout: Self.timeout)
        #expect(outcome == .stillWaiting)
    }
}
