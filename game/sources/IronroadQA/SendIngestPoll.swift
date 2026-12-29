import Foundation

/// The outcome of one check of `GET /dev/ingest/<id>` while `ironroad-qa
/// send` waits for a single replay's ledger row to reach a terminal state.
public enum SendIngestOutcome: Equatable, Sendable {
    /// The ledger reached its terminal success state. `at` is the ledger's
    /// own recorded completion instant (`QAIngestStatusPayload.since`).
    case completed(at: Date)
    /// The ledger reached its terminal failure state. `error` is the
    /// ledger's own recorded reason (`QAIngestStatusPayload.error`) — kept
    /// optional to match that field's own wire type rather than
    /// force-unwrapping, even though no known `IngestStatus.failed` case
    /// produces a `nil` reason today (`IngestLedger.markFailed(workoutID:error:)`
    /// takes a non-optional `String`).
    case failed(error: String?)
    /// Neither terminal state was reached within `timeout` seconds of the
    /// first poll for this replay.
    case timedOut
    /// Not yet terminal, and still within the timeout — poll again after
    /// `QAToolSettings.ingestPollInterval`.
    case stillWaiting
}

/// The pure decision behind `send`'s ingest-polling loop.
///
/// Kept as a pure function of the poll result and the elapsed time — never
/// reaching for a clock, a socket or `Task.sleep` itself — so it can be
/// exercised directly by `SendIngestPollTests` rather than only by manually
/// running the untested-by-design `ironroad-qa` executable, matching the
/// precedent `QAClockCommandOutcome` and `CaptureOutcomeMessage` already
/// set for this module's other command bodies (Task 20 review, Important 5).
///
/// `evaluate` is a pure classifier and does not itself enforce anything: it
/// has no knowledge of the QA clock and cannot call
/// `QAServerClient.advanceClock(by:)` or refrain from calling it. The
/// ordering constraint this exists to serve — never advance the clock while
/// a row is still `.inFlight`, because `SQLiteIngestLedger.claim`'s
/// 300-second `staleAfter` window is measured on the QA clock, so advancing
/// it early would make a row `send` itself just claimed look stale to a
/// later delivery, which could then reclaim and re-score it (Task 22 brief,
/// Important 2) — actually lives in `SendCommands.run`'s poll loop
/// (`game/sources/ironroad-qa/SendCommand.swift`): that loop only ever calls
/// `advanceClock(by:)` after breaking out on a terminal `SendIngestOutcome`,
/// never on `.stillWaiting`. What lives here, and what this file's own tests
/// actually prove, is only the classification `evaluate` returns for a given
/// `(status, elapsed, timeout)` — the enforcement is that loop's job, and is
/// provable only by reading its control flow, not by a call into this type.
public enum SendIngestPoll {

    /// `status` is the ledger's current view for one workout ID — `nil` for
    /// "not claimed yet" (`GET /dev/ingest/<id>` answered 404), which is
    /// exactly as ordinary as `.inFlight` while a webhook delivery is still
    /// being processed. `elapsed` is how long `send` has been polling for
    /// this one replay so far; `timeout` is
    /// `QAToolSettings.ingestPollTimeout`.
    ///
    /// A terminal state (`.completed`/`.failed`) is reported the moment it
    /// is seen, even if `elapsed >= timeout` at that exact call — "the
    /// ledger just told us the answer" always outranks "we would otherwise
    /// have given up".
    public static func evaluate(
        status: QAIngestStatusPayload?,
        elapsed: TimeInterval,
        timeout: TimeInterval
    ) -> SendIngestOutcome {
        if let status {
            switch status.state {
            case .completed:
                return .completed(at: status.since)
            case .failed:
                return .failed(error: status.error)
            case .inFlight:
                break
            }
        }
        guard elapsed < timeout else {
            return .timedOut
        }
        return .stillWaiting
    }
}
