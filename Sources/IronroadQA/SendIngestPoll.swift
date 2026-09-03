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
/// This is also where the ordering constraint from the Task 22 brief's
/// Important 2 actually lives: `SQLiteIngestLedger.claim`'s 300-second
/// `staleAfter` window is measured on the QA clock, so advancing that clock
/// while a row is still `.inFlight` would make a row `send` itself just
/// claimed look stale to a later delivery, which could then reclaim and
/// re-score it. `evaluate` never reports anything but `.stillWaiting` for an
/// in-flight (or not-yet-claimed) row until either a terminal state arrives
/// or `timeout` elapses, and `SendCommands`, the executable-side caller,
/// only ever calls `QAServerClient.advanceClock(by:)` once this function has
/// returned `.completed` — never while still polling.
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
