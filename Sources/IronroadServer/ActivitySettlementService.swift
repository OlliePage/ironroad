import Foundation
import IronroadCore
import Logging
import ServiceLifecycle

/// Periodically sweeps every activity not yet settled. Since owner question
/// 10 was answered (15 October 2026: no settlement window) an activity
/// settles inline as it is founded or linked, in the same write transaction
/// (`resolveActivity`/`linkRecord`/`answerActivityQuestion`); this sweep
/// exists only for the activities nothing else ever revisits, chiefly one
/// held until its Hevy workout's Energy outcome turns terminal.
///
/// `SkillDecayService`'s and `FailedWorkoutRetryService`'s style: injected
/// `now`/`sleep`, one pass immediately at process start — an activity's
/// deadline should not wait a full interval after a restart before it is
/// caught — then every configured interval after that. `0` disables the
/// service outright (`ServerComposition` builds it only when the interval is
/// positive, exactly as `WorkoutReconciliationService` is gated).
public struct ActivitySettlementService: Service {
    public typealias SettleDue = @Sendable (_ now: Date) async throws -> Int
    typealias Clock = @Sendable () -> Date
    typealias Sleep = @Sendable (Duration) async throws -> Void

    private let interval: Duration
    private let settleDue: SettleDue
    private let now: Clock
    private let sleep: Sleep
    private let logger: Logger

    public init(
        store: any ActivitySettlementStore,
        user: UserID,
        interval: Duration,
        now: @escaping @Sendable () -> Date = Date.init,
        meter: UsageMeter? = nil,
        logger: Logger = Logger(label: "ironroad.activity-settlement")
    ) {
        self.init(
            interval: interval,
            settleDue: { instant in
                try await meter.job(for: user) { try await store.settleDue(now: instant, for: user) }
            },
            now: now,
            sleep: { try await Task.sleep(for: $0) },
            logger: logger
        )
    }

    /// Injectable seams keep the cadence deterministic under test, exactly as
    /// `SkillDecayService` and `FailedWorkoutRetryService` do.
    init(
        interval: Duration,
        settleDue: @escaping SettleDue,
        now: @escaping Clock,
        sleep: @escaping Sleep,
        logger: Logger = Logger(label: "ironroad.activity-settlement")
    ) {
        precondition(interval > .zero, "Activity settlement interval must be positive.")
        self.interval = interval
        self.settleDue = settleDue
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
                        let settled = try await settleDue(now())
                        if settled > 0 {
                            logger.info("Settled due activities", metadata: [
                                "count": .stringConvertible(settled)
                            ])
                        }
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        // A transient database failure must not terminate the
                        // HTTP server. Keep the service alive and try again on
                        // the next configured interval.
                        logger.error("Could not settle due activities", metadata: [
                            "error": .string(String(describing: error))
                        ])
                    }
                    try await sleep(interval)
                }
            }
        } catch is CancellationError {
            // Normal task cancellation and graceful shutdown end the service.
        }
    }
}
