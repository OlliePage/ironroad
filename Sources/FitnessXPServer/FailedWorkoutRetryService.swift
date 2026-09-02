import Foundation
import Logging
import ServiceLifecycle

/// Periodically retries webhook work which failed after Hevy received 200.
///
/// Hummingbird owns this service's lifecycle alongside the HTTP listener. Its
/// sleep is cancelled on graceful shutdown, after which the executable drains
/// any scoring task already handed to the background runner.
public struct FailedWorkoutRetryService: Service {
    public typealias Retry = @Sendable () async throws -> [String]
    typealias Sleep = @Sendable (Duration) async throws -> Void

    private let interval: Duration
    private let retry: Retry
    private let sleep: Sleep
    private let logger: Logger

    public init(
        ingest: WebhookIngestService,
        interval: Duration,
        logger: Logger = Logger(label: "fitness-xp.retry")
    ) {
        self.init(
            interval: interval,
            retry: { try await ingest.retryFailedWorkouts() },
            sleep: { try await Task.sleep(for: $0) },
            logger: logger
        )
    }

    /// Injectable seams keep the cadence deterministic under test. Production
    /// uses the public ingest initialiser above.
    init(
        interval: Duration,
        retry: @escaping Retry,
        sleep: @escaping Sleep,
        logger: Logger = Logger(label: "fitness-xp.retry")
    ) {
        precondition(interval > .zero, "Failed-workout retry interval must be positive.")
        self.interval = interval
        self.retry = retry
        self.sleep = sleep
        self.logger = logger
    }

    public func run() async throws {
        do {
            try await cancelWhenGracefulShutdown {
                while true {
                    // Delay the first pass. Startup recovery already handles
                    // rows inherited from the previous process, so an
                    // immediate second scan would only add database traffic.
                    try await sleep(interval)
                    try Task.checkCancellation()

                    do {
                        let workoutIDs = try await retry()
                        if !workoutIDs.isEmpty {
                            logger.warning("Scheduled failed workout retries", metadata: [
                                "count": .stringConvertible(workoutIDs.count)
                            ])
                        }
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        // A temporary ledger fault must not terminate the HTTP
                        // receiver. Keep the service alive and try on the next
                        // configured interval, while making the fault visible.
                        logger.error("Could not schedule failed workout retries", metadata: [
                            "error": .string(String(describing: error))
                        ])
                    }
                }
            }
        } catch is CancellationError {
            // Normal task cancellation and Hummingbird graceful shutdown both
            // end this long-running service cleanly.
        }
    }
}
