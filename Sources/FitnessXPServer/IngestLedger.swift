import Foundation

/// Where a workout has got to in the ingest pipeline.
public enum IngestStatus: Sendable, Equatable {
    /// Claimed and being processed. Carries when, so a crashed process does
    /// not wedge a workout in this state forever.
    case inFlight(since: Date)
    /// XP written. Terminal and permanent — XP is append-only, so a completed
    /// workout must never be processed a second time.
    case completed(at: Date)
    /// Processing failed. Re-claimable, because a retry after a transient
    /// Hevy fault is exactly what should succeed.
    case failed(at: Date, error: String)
}

/// Idempotency for webhook ingest.
///
/// Hevy expects HTTP 200 within 5 seconds and resends otherwise, so duplicate
/// deliveries are routine rather than exceptional. Without an atomic claim,
/// two retries racing each other award XP twice, and since XP is append-only
/// that cannot be corrected afterwards.
///
/// Behind a protocol because the canonical store — CloudKit or a server-side
/// database — is still undecided. The ledger is needed either way.
public protocol IngestLedger: Sendable {
    /// Atomically claim a workout for processing.
    ///
    /// Returns `true` only for the caller that should proceed. Returns
    /// `false` when the workout is already completed, or is in flight and has
    /// not gone stale.
    func claim(workoutID: String, staleAfter: TimeInterval) async throws -> Bool

    func markCompleted(workoutID: String) async throws
    func markFailed(workoutID: String, error: String) async throws
    func status(workoutID: String) async throws -> IngestStatus?
}

extension IngestLedger {
    /// Default staleness window: comfortably longer than any real ingest, and
    /// short enough that a crash does not strand a workout for long.
    public func claim(workoutID: String) async throws -> Bool {
        try await claim(workoutID: workoutID, staleAfter: 300)
    }
}

/// In-memory ledger. An actor, because the atomicity of `claim` is the whole
/// point — a check-then-write across an await would let two retries both pass.
///
/// Loses state on restart, so a workout mid-flight when the process dies will
/// be re-ingested on the next delivery. That is the safe direction to fail
/// while the durable store is undecided: a duplicate is visible and fixable,
/// a silently skipped session is neither.
public actor InMemoryIngestLedger: IngestLedger {
    private var entries: [String: IngestStatus] = [:]
    private let now: @Sendable () -> Date

    public init(now: @escaping @Sendable () -> Date = { Date() }) {
        self.now = now
    }

    public func claim(workoutID: String, staleAfter: TimeInterval) -> Bool {
        switch entries[workoutID] {
        case .completed:
            // Terminal. Appended XP is never recomputed.
            return false

        case .inFlight(let since):
            guard now().timeIntervalSince(since) > staleAfter else { return false }
            entries[workoutID] = .inFlight(since: now())
            return true

        case .failed, nil:
            entries[workoutID] = .inFlight(since: now())
            return true
        }
    }

    public func markCompleted(workoutID: String) {
        entries[workoutID] = .completed(at: now())
    }

    public func markFailed(workoutID: String, error: String) {
        entries[workoutID] = .failed(at: now(), error: error)
    }

    public func status(workoutID: String) -> IngestStatus? {
        entries[workoutID]
    }

    /// Every workout that failed, for the loud-failure surface. Silent
    /// failure means levels quietly stop moving and you do not notice for a
    /// fortnight.
    public func failures() -> [(workoutID: String, at: Date, error: String)] {
        entries.compactMap { id, status in
            guard case .failed(let at, let error) = status else { return nil }
            return (workoutID: id, at: at, error: error)
        }
        .sorted { $0.at > $1.at }
    }
}
