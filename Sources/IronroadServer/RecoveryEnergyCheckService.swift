import Foundation
import Logging
import ServiceLifecycle

/// Rechecks open cached workouts immediately, then on the configured cadence.
/// Each page advances past attempts even when no estimate changes.
public struct RecoveryEnergyCheckService: Service {
    public typealias Reestimate = @Sendable (Date, Int, RecoveryEnergyCheckCursor?) async throws -> RecoveryEnergyCheckBatch
    private let interval: Duration
    private let enabled: Bool
    private let batchLimit: Int
    private let reestimate: Reestimate
    private let now: @Sendable () -> Date
    private let sleep: @Sendable (Duration) async throws -> Void
    private let logger: Logger

    public init(store: any RecoveryEnergyCheckSweepStore, intervalSeconds: Int = 300,
                enabled: Bool = true, now: @escaping @Sendable () -> Date = Date.init,
                logger: Logger = Logger(label: "ironroad.energy-check-sweep")) {
        self.init(interval: .seconds(intervalSeconds), enabled: enabled, batchLimit: 100,
            reestimate: { try await store.reestimateOpen(at: $0, limit: $1, cursor: $2) },
            now: now, sleep: { try await Task.sleep(for: $0) }, logger: logger)
    }

    init(interval: Duration, enabled: Bool = true, batchLimit: Int, reestimate: @escaping Reestimate,
         now: @escaping @Sendable () -> Date, sleep: @escaping @Sendable (Duration) async throws -> Void,
         logger: Logger = Logger(label: "ironroad.energy-check-sweep")) {
        precondition(interval >= .zero && batchLimit > 0)
        self.interval = interval
        self.enabled = enabled
        self.batchLimit = batchLimit
        self.reestimate = reestimate
        self.now = now
        self.sleep = sleep
        self.logger = logger
    }

    public func run() async throws {
        guard enabled, interval > .zero else { return }
        do {
            try await cancelWhenGracefulShutdown {
                while true {
                    try Task.checkCancellation()
                    do {
                        try await sweep(at: now())
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        logger.error("Energy re-estimate pass failed", metadata: [
                            "error_class": .string(error is RecoveryEnergyCheckServiceError ? "nonProgressingBatch" : "storeFailure")
                        ])
                    }
                    try await sleep(interval)
                }
            }
        } catch is CancellationError { }
    }

    private func sweep(at instant: Date) async throws {
        var cursor: RecoveryEnergyCheckCursor?
        while true {
            try Task.checkCancellation()
            let batch = try await reestimate(instant, batchLimit, cursor)
            guard let next = batch.continuation else { return }
            guard batch.attemptedCount > 0,
                  next.afterRowID > (cursor?.afterRowID ?? 0),
                  next.afterRowID < next.upperRowID,
                  cursor == nil || next.upperRowID == cursor?.upperRowID else {
                throw RecoveryEnergyCheckServiceError.nonProgressingBatch
            }
            cursor = next
        }
    }
}

enum RecoveryEnergyCheckServiceError: Error, Equatable { case nonProgressingBatch }
