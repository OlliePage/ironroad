import Foundation
import Logging
import ServiceLifecycle

public struct PushDeliveryConstants: Sendable, Equatable {
    public let batchSize: Int
    public let pollInterval: Duration
    public let leaseTTL: TimeInterval
    public let maximumConcurrency: Int
    public let maximumAttempts: Int
    public let shutdownTimeout: Duration

    public init(
        batchSize: Int = 20,
        pollInterval: Duration = .seconds(2),
        leaseTTL: TimeInterval = 30,
        maximumConcurrency: Int = 4,
        maximumAttempts: Int = 20,
        shutdownTimeout: Duration = .seconds(10)
    ) {
        precondition((1...100).contains(batchSize))
        precondition(pollInterval >= .milliseconds(250)
            && pollInterval <= .seconds(60))
        precondition((5...300).contains(leaseTTL))
        precondition((1...16).contains(maximumConcurrency))
        precondition((1...100).contains(maximumAttempts))
        precondition(shutdownTimeout >= .seconds(1)
            && shutdownTimeout <= .seconds(60))
        self.batchSize = batchSize
        self.pollInterval = pollInterval
        self.leaseTTL = leaseTTL
        self.maximumConcurrency = maximumConcurrency
        self.maximumAttempts = maximumAttempts
        self.shutdownTimeout = shutdownTimeout
    }

    public static let `default` = PushDeliveryConstants()
}

/// Equal-jitter exponential backoff. One-based attempt `n` uses a cap of
/// `min(5 * 2^(n-1), 900)` seconds and chooses uniformly from its upper half.
public struct PushRetryPolicy: Sendable {
    public typealias Jitter = @Sendable () -> Double

    public let baseDelay: TimeInterval
    public let maximumDelay: TimeInterval
    private let jitter: Jitter

    public init(
        baseDelay: TimeInterval = 5,
        maximumDelay: TimeInterval = 900,
        jitter: @escaping Jitter = { Double.random(in: 0...1) }
    ) {
        precondition(baseDelay > 0 && baseDelay.isFinite)
        precondition(maximumDelay >= baseDelay && maximumDelay.isFinite)
        self.baseDelay = baseDelay
        self.maximumDelay = maximumDelay
        self.jitter = jitter
    }

    public func retryDate(after now: Date, attempt: Int) -> Date {
        precondition(now.timeIntervalSince1970.isFinite)
        precondition(attempt >= 1)
        var cap = baseDelay
        if attempt > 1 {
            for _ in 1..<attempt {
                cap = min(maximumDelay, cap * 2)
                if cap == maximumDelay { break }
            }
        }
        let sample = jitter()
        let unit = sample.isFinite ? min(1, max(0, sample)) : 0
        return now.addingTimeInterval((cap / 2) + ((cap / 2) * unit))
    }
}

/// Claims durable delivery intents, performs provider calls outside SQLite,
/// then completes the exact lease. Provider and storage failures never escape
/// into webhook ingest or stop the HTTP service.
public struct PushDeliveryService: Service {
    public typealias Clock = @Sendable () -> Date
    typealias Sleep = @Sendable (Duration) async throws -> Void
    typealias ShutdownSleep = @Sendable (Duration) async -> Void

    private let outbox: any NotificationOutbox
    private let provider: any PushProvider
    private let constants: PushDeliveryConstants
    private let retryPolicy: PushRetryPolicy
    private let now: Clock
    private let sleep: Sleep
    private let shutdownSleep: ShutdownSleep
    private let runner: DetachedBackgroundRunner
    private let logger: Logger

    public init(
        outbox: any NotificationOutbox,
        provider: any PushProvider,
        constants: PushDeliveryConstants = .default,
        retryPolicy: PushRetryPolicy = PushRetryPolicy(),
        logger: Logger = Logger(label: "ironroad.push-delivery")
    ) {
        self.init(
            outbox: outbox,
            provider: provider,
            constants: constants,
            retryPolicy: retryPolicy,
            now: Date.init,
            sleep: { try await Task.sleep(for: $0) },
            shutdownSleep: { duration in try? await Task.sleep(for: duration) },
            runner: DetachedBackgroundRunner(),
            logger: logger
        )
    }

    init(
        outbox: any NotificationOutbox,
        provider: any PushProvider,
        constants: PushDeliveryConstants,
        retryPolicy: PushRetryPolicy,
        now: @escaping Clock,
        sleep: @escaping Sleep,
        shutdownSleep: @escaping ShutdownSleep,
        runner: DetachedBackgroundRunner = DetachedBackgroundRunner(),
        logger: Logger = Logger(label: "ironroad.push-delivery")
    ) {
        self.outbox = outbox
        self.provider = provider
        self.constants = constants
        self.retryPolicy = retryPolicy
        self.now = now
        self.sleep = sleep
        self.shutdownSleep = shutdownSleep
        self.runner = runner
        self.logger = logger
    }

    public func run() async throws {
        var terminalError: Error?
        do {
            try await cancelWhenGracefulShutdown {
                try await runLoop()
            }
        } catch is CancellationError {
            // Both direct task cancellation and lifecycle shutdown converge on
            // the same bounded drain below.
        } catch {
            terminalError = error
        }

        let drained = await runner.drain(
            timeout: constants.shutdownTimeout,
            sleep: shutdownSleep
        )
        if !drained {
            await runner.cancelAll()
            let inFlightCount = await runner.inFlightCount
            logger.warning("Push delivery shutdown grace period elapsed", metadata: [
                "inFlight": .stringConvertible(inFlightCount)
            ])
        }
        if let terminalError { throw terminalError }
    }

    private func runLoop() async throws {
        while true {
            try Task.checkCancellation()
            let claims: [ClaimedPushDelivery]
            do {
                claims = try await outbox.claimDue(
                    at: now(),
                    limit: constants.batchSize,
                    leaseTTL: constants.leaseTTL
                )
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                logger.error("Could not claim due push deliveries")
                try await sleep(constants.pollInterval)
                continue
            }

            if claims.isEmpty {
                try await sleep(constants.pollInterval)
                continue
            }
            try await process(claims)
        }
    }

    private func process(_ claims: [ClaimedPushDelivery]) async throws {
        var start = claims.startIndex
        while start < claims.endIndex {
            try Task.checkCancellation()
            let end = claims.index(
                start,
                offsetBy: constants.maximumConcurrency,
                limitedBy: claims.endIndex
            ) ?? claims.endIndex
            for claim in claims[start..<end] {
                await runner.run {
                    await deliver(claim)
                }
            }
            try await runner.waitUntilIdle()
            start = end
        }
    }

    private func deliver(_ claim: ClaimedPushDelivery) async {
        let beforeSend = now()
        if beforeSend >= claim.expiresAt {
            await complete(
                claim,
                result: .permanentFailure(reason: "notification_expired"),
                at: beforeSend,
                retryAt: nil
            )
            return
        }

        var result = await provider.send(claim)
        let completedAt = now()
        var retryAt: Date?
        if case .retryable(_, let providerRetryAfter) = result {
            if claim.attempt >= constants.maximumAttempts {
                result = .permanentFailure(reason: "maximum_attempts_exhausted")
            } else if providerRetryAfter.map({
                !$0.timeIntervalSince1970.isFinite || $0 <= completedAt
            }) ?? true {
                retryAt = retryPolicy.retryDate(
                    after: completedAt,
                    attempt: claim.attempt
                )
            }
        }
        await complete(
            claim,
            result: result,
            at: completedAt,
            retryAt: retryAt
        )
    }

    /// One line per finished delivery. Apple accepting a push and the server
    /// disabling a device registration were both silent, so a tester with no
    /// notifications left nothing to read. Reasons are the fixed classifier
    /// strings, never provider text, and identifiers are random UUIDs.
    static func outcomeLog(
        for claim: ClaimedPushDelivery,
        result: PushDeliveryResult
    ) -> (level: Logger.Level, message: Logger.Message, metadata: Logger.Metadata) {
        var metadata: Logger.Metadata = [
            "deliveryID": .string(claim.deliveryID),
            "eventID": .string(claim.eventID),
            "platform": .string(claim.platform.rawValue),
            "environment": .string(claim.environment.rawValue),
            "attempt": .stringConvertible(claim.attempt)
        ]
        switch result {
        case .accepted:
            return (.info, "Push delivery accepted by APNs", metadata)
        case .retryable(let reason, _):
            metadata["reason"] = .string(reason)
            return (.warning, "Push delivery will be retried", metadata)
        case .invalidToken(let reason):
            metadata["reason"] = .string(reason)
            metadata["installationID"] = .string(claim.installationID)
            return (.error, "Push delivery rejected as an invalid token; the device registration was disabled", metadata)
        case .permanentFailure(let reason):
            metadata["reason"] = .string(reason)
            return (.error, "Push delivery was permanently rejected", metadata)
        }
    }

    private func complete(
        _ claim: ClaimedPushDelivery,
        result: PushDeliveryResult,
        at completedAt: Date,
        retryAt: Date?
    ) async {
        do {
            let completion = try await outbox.complete(
                claim,
                result: result,
                at: completedAt,
                retryAt: retryAt
            )
            if completion == .staleLease {
                logger.info("Ignored stale push-delivery completion", metadata: [
                    "deliveryID": .string(claim.deliveryID)
                ])
            } else {
                let outcome = Self.outcomeLog(for: claim, result: result)
                logger.log(level: outcome.level, outcome.message, metadata: outcome.metadata)
            }
        } catch {
            // The lease remains recoverable. Never include a provider/storage
            // error description here: injected errors can contain credentials.
            logger.error("Could not persist push-delivery completion", metadata: [
                "deliveryID": .string(claim.deliveryID),
                "eventID": .string(claim.eventID)
            ])
        }
    }
}
