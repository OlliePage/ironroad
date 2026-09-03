import Foundation
import IronroadServer

/// What `RecoveryEnergyXPTimeoutService` does every five minutes, run to
/// completion right now. Called by the clock routes so that "advance the
/// clock" means "advance the clock and everything that was waiting on it" —
/// a QA replay that jumps the clock forward two days must not leave
/// Energy-XP outcomes pending until a real background timer would have
/// swept them.
///
/// Writes only through `store.finalizeExpired(at:limit:)` — the same
/// finalisation path production's periodic sweep uses — so nothing here
/// touches a row directly.
public enum ExpiredOutcomeSweep {
    /// Why `drain(_:at:batchLimit:)` could not run to completion.
    public enum SweepError: Error, Equatable {
        /// A batch reported `hasMore` while finalising zero rows. Mirrors
        /// the guard `RecoveryEnergyXPTimeoutService` applies to its own
        /// periodic sweep: without it, a conforming store that always
        /// answers `hasMore: true` would spin this call forever.
        case nonProgressingBatch
    }

    /// Calls `store.finalizeExpired(at: instant, limit: batchLimit)` until a
    /// batch reports no more, and returns the total number of outcomes
    /// finalised across every page. Every call uses the same `instant`, so
    /// a sweep drained across several pages sees one consistent "now"
    /// rather than drifting as the drain runs.
    ///
    /// Throws `.nonProgressingBatch` if a batch claims more work is waiting
    /// while finalising none of it, exactly as
    /// `RecoveryEnergyXPTimeoutService` does inside one of its own periodic
    /// cycles.
    @discardableResult
    public static func drain(
        _ store: any WorkoutEnergyXPTimeoutStore,
        at instant: Date,
        batchLimit: Int
    ) async throws -> Int {
        var total = 0
        while true {
            let batch = try await store.finalizeExpired(at: instant, limit: batchLimit)
            total += batch.finalizedCount
            guard batch.hasMore else { return total }

            guard batch.finalizedCount > 0 else {
                throw SweepError.nonProgressingBatch
            }
        }
    }
}
