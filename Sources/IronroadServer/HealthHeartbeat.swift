import Foundation
import IronroadCore
import Logging
import ServiceLifecycle

/// Lets an outside service notice that this server has stopped, or stopped
/// being well: every five minutes, unless the health report is critical, it
/// calls one address, and that service emails when the calls stop. The server
/// calls out so that nobody else needs a key to look in.
///
/// In `WorkoutReconciliationService`'s style: injected clock and sleep, and
/// nothing that can fail stops the server. The call is passed in as well, for
/// the reason `DevServerClient` gives: `IronroadServer` has no HTTP client.
public struct HealthHeartbeatService: Service {
    /// Makes the one call and answers its HTTP status. Anything that stops a
    /// status coming back throws. The address stays inside it: ServiceLifecycle
    /// logs a description of every service at debug level, stored values and all.
    public typealias Send = @Sendable () async throws -> Int
    typealias Clock = @Sendable () -> Date
    typealias Sleep = @Sendable (Duration) async throws -> Void

    /// The runbook's cadence for this check (`production-runbook.md`, §9).
    static let interval: Duration = .seconds(300)

    private let monitoring: MonitoringReportBuilder
    private let user: UserID
    private let send: Send
    private let now: Clock
    private let sleep: Sleep
    private let logger: Logger

    public init(
        monitoring: MonitoringReportBuilder,
        user: UserID,
        send: @escaping Send,
        now: @escaping @Sendable () -> Date = Date.init,
        logger: Logger = Logger(label: "ironroad.heartbeat")
    ) {
        self.init(
            monitoring: monitoring,
            user: user,
            send: send,
            now: now,
            sleep: { try await Task.sleep(for: $0) },
            logger: logger
        )
    }

    /// Injectable seams keep the cadence deterministic under test, exactly as
    /// `WorkoutReconciliationService` does.
    init(
        monitoring: MonitoringReportBuilder,
        user: UserID,
        send: @escaping Send,
        now: @escaping Clock,
        sleep: @escaping Sleep,
        logger: Logger = Logger(label: "ironroad.heartbeat")
    ) {
        self.monitoring = monitoring
        self.user = user
        self.send = send
        self.now = now
        self.sleep = sleep
        self.logger = logger
    }

    /// The wait comes before the first call, so a server that keeps
    /// restarting never looks well.
    public func run() async throws {
        do {
            try await cancelWhenGracefulShutdown {
                var failureLoggedAt: Date?
                while true {
                    try await sleep(Self.interval)
                    await beat(failureLoggedAt: &failureLoggedAt)
                }
            }
        } catch is CancellationError {
            // Normal task cancellation and graceful shutdown end the service.
        }
    }

    /// Never throws: an error out of `run()` would end every service with it.
    func beat(failureLoggedAt: inout Date?) async {
        let instant = now()
        guard await monitoring.report(at: instant, for: user).status != .critical else { return }

        let reason: String
        do {
            let status = try await send()
            guard !(200..<300).contains(status) else { return }
            reason = "status \(status)"
        } catch {
            // The kind of error only: its description can name the address,
            // and whoever has the address can keep a stopped server looking well.
            reason = String(describing: type(of: error))
        }

        // A shutdown cuts a call short; that is not a failure.
        guard !Task.isCancelled else { return }
        if let failureLoggedAt,
           instant.timeIntervalSince(failureLoggedAt) < monitoring.thresholds.warnLogIntervalSeconds {
            return
        }
        failureLoggedAt = instant
        logger.warning("Health heartbeat did not get through", metadata: ["reason": .string(reason)])
    }
}
