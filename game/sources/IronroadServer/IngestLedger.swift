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

    /// Kept in place of an error when nothing is wrong: the workout is scored
    /// once its player has said what they weigh. The health report leaves it out.
    public static let needsWeight = "waiting for the player's weight"

    var waitsForWeight: Bool {
        if case .failed(_, Self.needsWeight) = self { true } else { false }
    }
}

/// Idempotency for webhook ingest.
///
/// Hevy expects HTTP 200 within 5 seconds and resends otherwise, so duplicate
/// deliveries are routine rather than exceptional. Without an atomic claim,
/// two retries racing each other award XP twice, and since XP is append-only
/// that cannot be corrected afterwards.
///
/// The MVP's production implementation is SQLite. Keeping the boundary as a
/// protocol makes claim and recovery behaviour deterministic in focused tests
/// without weakening the durable production path.
public protocol IngestLedger: Sendable {
    /// Atomically claim a workout for processing.
    ///
    /// Returns `true` only for the caller that should proceed. Returns
    /// `false` when the workout is already completed, or is in flight and has
    /// not gone stale.
    func claim(workoutID: String, staleAfter: TimeInterval) async throws -> Bool

    /// Work which was acknowledged but did not reach the terminal state.
    ///
    /// Implementations return failed and in-flight workouts oldest first, so
    /// startup recovery gives the longest-stranded session priority. A caller
    /// must still `claim` each ID: enumeration is deliberately read-only and
    /// is not an ownership boundary.
    func recoverableWorkoutIDs() async throws -> [String]

    /// Atomically move every failed row back to in-flight, oldest first.
    ///
    /// This is the periodic-retry ownership boundary. It must never claim an
    /// in-flight row, regardless of age; only startup recovery can do that.
    func claimFailedWorkoutIDs() async throws -> [String]

    func markCompleted(workoutID: String) async throws
    func markFailed(workoutID: String, error: String) async throws
    func status(workoutID: String) async throws -> IngestStatus?
}

extension IngestLedger {
    /// Default window for suppressing retries while a live process owns the
    /// work. Startup recovery uses zero explicitly after the old owner is gone.
    public func claim(workoutID: String) async throws -> Bool {
        try await claim(workoutID: workoutID, staleAfter: 300)
    }

}

/// In-memory ledger. An actor, because the atomicity of `claim` is the whole
/// point — a check-then-write across an await would let two retries both pass.
///
/// Loses state on restart, so production uses the SQLite implementation. This
/// remains useful for focused tests and ephemeral callers.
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
            // Zero is an explicit forced reclaim for startup recovery. That
            // method runs before the server accepts deliveries, so it cannot
            // steal work from a live request.
            guard staleAfter <= 0 || now().timeIntervalSince(since) > staleAfter else {
                return false
            }
            entries[workoutID] = .inFlight(since: now())
            return true

        case .failed, nil:
            entries[workoutID] = .inFlight(since: now())
            return true
        }
    }

    public func recoverableWorkoutIDs() -> [String] {
        entries.compactMap { workoutID, status -> (workoutID: String, at: Date)? in
            switch status {
            case .inFlight(let since):
                (workoutID, since)
            case .failed(let at, _):
                (workoutID, at)
            case .completed:
                nil
            }
        }
        .sorted {
            if $0.at == $1.at { return $0.workoutID < $1.workoutID }
            return $0.at < $1.at
        }
        .map(\.workoutID)
    }

    public func claimFailedWorkoutIDs() -> [String] {
        let failed = entries.compactMap { workoutID, status -> (String, Date)? in
            guard case .failed(let at, _) = status else { return nil }
            return (workoutID, at)
        }
        .sorted {
            if $0.1 == $1.1 { return $0.0 < $1.0 }
            return $0.1 < $1.1
        }
        .map(\.0)

        let claimedAt = now()
        for workoutID in failed {
            entries[workoutID] = .inFlight(since: claimedAt)
        }
        return failed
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
