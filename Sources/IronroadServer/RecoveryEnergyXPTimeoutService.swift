import Foundation
import Logging
import ServiceLifecycle

/// Periodically turns expired pending Energy-XP outcomes into the neutral
/// server-owned fallback. The first sweep runs immediately at process start;
/// later sweeps use the configured cadence.
public struct RecoveryEnergyXPTimeoutService: Service {
    public typealias Finalize = @Sendable (
        _ now: Date,
        _ limit: Int
    ) async throws -> WorkoutEnergyXPTimeoutBatch
    typealias Clock = @Sendable () -> Date
    typealias Sleep = @Sendable (Duration) async throws -> Void

    private let interval: Duration
    private let batchLimit: Int
    private let finalize: Finalize
    private let now: Clock
    private let sleep: Sleep
    private let logger: Logger

    public init(
        store: any WorkoutEnergyXPTimeoutStore,
        policy: WorkoutEnergyXPDeadlinePolicy = .default,
        // Previously reachable only from tests via the internal seam below;
        // the QA server needs to inject a shifted clock from production wiring.
        now: @escaping @Sendable () -> Date = Date.init,
        logger: Logger = Logger(label: "ironroad.energy-xp-timeout")
    ) {
        self.init(
            interval: policy.scanInterval,
            batchLimit: policy.scanBatchLimit,
            finalize: { now, limit in
                try await store.finalizeExpired(at: now, limit: limit)
            },
            now: now,
            sleep: { try await Task.sleep(for: $0) },
            logger: logger
        )
    }

    /// Injectable seams make timing and multi-page draining deterministic in
    /// unit tests without sleeping or depending on wall-clock time.
    init(
        interval: Duration,
        batchLimit: Int,
        finalize: @escaping Finalize,
        now: @escaping Clock,
        sleep: @escaping Sleep,
        logger: Logger = Logger(label: "ironroad.energy-xp-timeout")
    ) {
        precondition(interval > .zero)
        precondition(batchLimit > 0)
        self.interval = interval
        self.batchLimit = batchLimit
        self.finalize = finalize
        self.now = now
        self.sleep = sleep
        self.logger = logger
    }

    public func run() async throws {
        do {
            try await cancelWhenGracefulShutdown {
                while true {
                    try Task.checkCancellation()
                    do {
                        let finalizedCount = try await sweep(at: now())
                        if finalizedCount > 0 {
                            logger.info("Finalized expired Energy XP outcomes", metadata: [
                                "count": .stringConvertible(finalizedCount)
                            ])
                        }
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        // A transient database failure must not terminate the
                        // HTTP server. Leave every row pending and retry after
                        // the normal cadence.
                        logger.error("Could not finalize expired Energy XP", metadata: [
                            "error": .string(String(describing: error))
                        ])
                    }

                    try await sleep(interval)
                }
            }
        } catch is CancellationError {
            // Normal task cancellation and graceful shutdown end the scanner.
        }
    }

    private func sweep(at instant: Date) async throws -> Int {
        var total = 0
        while true {
            try Task.checkCancellation()
            let batch = try await finalize(instant, batchLimit)
            total += batch.finalizedCount
            guard batch.hasMore else { return total }

            // A conformer promising another page without consuming any rows
            // would otherwise spin forever inside a service cycle.
            guard batch.finalizedCount > 0 else {
                throw RecoveryEnergyXPTimeoutServiceError.nonProgressingBatch
            }
        }
    }
}

enum RecoveryEnergyXPTimeoutServiceError: Error, Equatable {
    case nonProgressingBatch
}
