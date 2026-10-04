import Foundation
import IronroadCore
import Logging
import Testing

@testable import IronroadServer

@Suite("Push delivery service")
struct PushDeliveryServiceTests {
    private static let now = Date(timeIntervalSince1970: 50_000)

    @Test("Accepted, invalid-token, permanent, and expired claims complete exactly once")
    func terminalCompletions() async {
        let expired = Self.claim(
            index: 4,
            expiresAt: Self.now.addingTimeInterval(-1)
        )
        let outbox = ScriptedNotificationOutbox(batches: [[
            Self.claim(index: 1), Self.claim(index: 2),
            Self.claim(index: 3), expired
        ]])
        let provider = ScriptedPushProvider(results: [
            .accepted,
            .invalidToken(reason: "apns_invalid_token"),
            .permanentFailure(reason: "apns_payload_or_configuration")
        ])
        let sleeper = ServiceSleepProbe()
        let service = Self.service(
            outbox: outbox,
            provider: provider,
            maximumConcurrency: 1,
            sleep: { try await sleeper.sleep($0) }
        )

        await #expect(throws: ServiceSleepProbe.Finished.self) {
            try await service.run()
        }

        let completions = await outbox.recordedCompletions()
        #expect(completions.count == 4)
        #expect(completions[0].result == PushDeliveryResult.accepted)
        #expect(completions[1].result
            == PushDeliveryResult.invalidToken(reason: "apns_invalid_token"))
        #expect(completions[2].result
            == PushDeliveryResult.permanentFailure(
                reason: "apns_payload_or_configuration"
            ))
        #expect(completions[3].claim.deliveryID == expired.deliveryID)
        #expect(completions[3].result
            == PushDeliveryResult.permanentFailure(
                reason: "notification_expired"
            ))
        #expect(await provider.sentDeliveryIDs() == [
            "delivery-1", "delivery-2", "delivery-3"
        ])
    }

    @Test("Every finished delivery leaves one log line saying what happened to it")
    func outcomeLogsNameTheResult() {
        let claim = Self.claim(index: 1)
        let accepted = PushDeliveryService.outcomeLog(for: claim, result: .accepted)
        #expect(accepted.level == .info)
        #expect(accepted.metadata["environment"] == .string(claim.environment.rawValue))
        #expect(accepted.metadata["platform"] == .string(claim.platform.rawValue))

        // A rejected token silently disables the registration, so it must be loud.
        let invalid = PushDeliveryService.outcomeLog(
            for: claim, result: .invalidToken(reason: "apns_invalid_token"))
        #expect(invalid.level == .error)
        #expect(invalid.metadata["reason"] == .string("apns_invalid_token"))
        #expect(invalid.metadata["installationID"] == .string(claim.installationID))

        let permanent = PushDeliveryService.outcomeLog(
            for: claim, result: .permanentFailure(reason: "apns_provider_configuration"))
        #expect(permanent.level == .error)
        #expect(permanent.metadata["reason"] == .string("apns_provider_configuration"))

        let retry = PushDeliveryService.outcomeLog(
            for: claim, result: .retryable(reason: "apns_transient", retryAfter: nil))
        #expect(retry.level == .warning)
    }

    @Test("Equal jitter has pinned exponential bounds and a 900-second cap")
    func retryPolicyBounds() {
        let low = PushRetryPolicy(jitter: { 0 })
        let high = PushRetryPolicy(jitter: { 1 })
        #expect(low.retryDate(after: Self.now, attempt: 1)
            == Self.now.addingTimeInterval(2.5))
        #expect(high.retryDate(after: Self.now, attempt: 1)
            == Self.now.addingTimeInterval(5))
        #expect(low.retryDate(after: Self.now, attempt: 2)
            == Self.now.addingTimeInterval(5))
        #expect(high.retryDate(after: Self.now, attempt: 2)
            == Self.now.addingTimeInterval(10))
        #expect(low.retryDate(after: Self.now, attempt: 100)
            == Self.now.addingTimeInterval(450))
        #expect(high.retryDate(after: Self.now, attempt: 100)
            == Self.now.addingTimeInterval(900))
    }

    @Test("Transient failure uses pinned backoff and remains durable for restart")
    func testTransientFailureUsesPinnedBackoffAndSurvivesRestart() async {
        let claim = Self.claim(index: 1, attempt: 1)
        let outbox = ScriptedNotificationOutbox(batches: [[claim]])
        let provider = ScriptedPushProvider(results: [
            .retryable(reason: "apns_transient", retryAfter: nil)
        ])
        let sleeper = ServiceSleepProbe()
        let firstService = Self.service(
            outbox: outbox,
            provider: provider,
            retryPolicy: PushRetryPolicy(jitter: { 0.25 }),
            sleep: { try await sleeper.sleep($0) }
        )

        await #expect(throws: ServiceSleepProbe.Finished.self) {
            try await firstService.run()
        }
        let first = await outbox.recordedCompletions()
        #expect(first.count == 1)
        #expect(first[0].retryAt == Self.now.addingTimeInterval(3.125))

        // Reconstructing the service does not own or erase retry state; the
        // durable outbox remains the source of truth for the next process.
        let persisted = await outbox.persistedRetry()
        #expect(persisted?.claim.deliveryID == claim.deliveryID)
        #expect(persisted?.dueAt == Self.now.addingTimeInterval(3.125))
    }

    @Test("A future provider retry-after wins over local jitter")
    func rateLimitUsesProviderDate() async {
        let retryAfter = Self.now.addingTimeInterval(73)
        let outbox = ScriptedNotificationOutbox(batches: [[Self.claim(index: 1)]])
        let provider = ScriptedPushProvider(results: [
            .retryable(reason: "apns_rate_limited", retryAfter: retryAfter)
        ])
        let sleeper = ServiceSleepProbe()
        let service = Self.service(
            outbox: outbox,
            provider: provider,
            retryPolicy: PushRetryPolicy(jitter: { 0 }),
            sleep: { try await sleeper.sleep($0) }
        )

        await #expect(throws: ServiceSleepProbe.Finished.self) {
            try await service.run()
        }
        let completion = await outbox.recordedCompletions().first
        #expect(completion?.result
            == .retryable(reason: "apns_rate_limited", retryAfter: retryAfter))
        #expect(completion?.retryAt == nil)
    }

    @Test("Maximum attempts turn another transient response into dead letter")
    func maximumAttempts() async {
        let outbox = ScriptedNotificationOutbox(batches: [[
            Self.claim(index: 1, attempt: 3)
        ]])
        let provider = ScriptedPushProvider(results: [
            .retryable(reason: "apns_transient", retryAfter: nil)
        ])
        let sleeper = ServiceSleepProbe()
        let service = Self.service(
            outbox: outbox,
            provider: provider,
            maximumAttempts: 3,
            sleep: { try await sleeper.sleep($0) }
        )

        await #expect(throws: ServiceSleepProbe.Finished.self) {
            try await service.run()
        }
        let completion = await outbox.recordedCompletions().first
        #expect(completion?.result
            == .permanentFailure(reason: "maximum_attempts_exhausted"))
        #expect(completion?.retryAt == nil)
    }

    @Test("An empty queue sleeps at the polling interval and never busy-loops")
    func emptyPolling() async {
        let outbox = ScriptedNotificationOutbox()
        let provider = ScriptedPushProvider()
        let sleeper = ServiceSleepProbe()
        let service = Self.service(
            outbox: outbox,
            provider: provider,
            pollInterval: .milliseconds(750),
            sleep: { try await sleeper.sleep($0) }
        )

        await #expect(throws: ServiceSleepProbe.Finished.self) {
            try await service.run()
        }
        #expect(await sleeper.durations() == [.milliseconds(750)])
        #expect(await outbox.claimCallCount() == 1)
        #expect(await provider.sentDeliveryIDs().isEmpty)
    }

    @Test("A claimed batch never exceeds configured provider concurrency")
    func boundedConcurrency() async {
        let claims = (1...6).map { Self.claim(index: $0) }
        let outbox = ScriptedNotificationOutbox(batches: [claims])
        let provider = BlockingPushProvider()
        let sleeper = ServiceSleepProbe()
        let service = Self.service(
            outbox: outbox,
            provider: provider,
            maximumConcurrency: 3,
            sleep: { try await sleeper.sleep($0) }
        )
        let task = Task { try await service.run() }

        await provider.waitUntilStarted(3)
        #expect(await provider.startedCount() == 3)
        #expect(await provider.peakConcurrency() == 3)
        await provider.releaseAll(with: .accepted)

        await provider.waitUntilStarted(6)
        #expect(await provider.peakConcurrency() == 3)
        await provider.releaseAll(with: .accepted)

        await #expect(throws: ServiceSleepProbe.Finished.self) {
            try await task.value
        }
        #expect(await outbox.recordedCompletions().count == 6)
    }

    @Test("Cancellation stops claims and gives in-flight sends a bounded grace window")
    func gracefulCancellation() async {
        let outbox = ScriptedNotificationOutbox(batches: [[
            Self.claim(index: 1), Self.claim(index: 2)
        ]])
        let provider = BlockingPushProvider()
        let timeout = ShutdownSleepProbe()
        let runner = DetachedBackgroundRunner()
        let service = Self.service(
            outbox: outbox,
            provider: provider,
            maximumConcurrency: 1,
            runner: runner,
            shutdownSleep: { await timeout.sleep($0) }
        )
        let task = Task { try await service.run() }

        await provider.waitUntilStarted(1)
        task.cancel()
        await timeout.waitUntilSleeping()
        #expect(await outbox.claimCallCount() == 1)
        #expect(await runner.inFlightCount == 1)

        await provider.releaseAll(with: .accepted)
        do {
            try await task.value
        } catch {
            Issue.record("Graceful cancellation should return cleanly: \(error)")
        }
        await timeout.finish()
        #expect(await outbox.recordedCompletions().count == 1)
        #expect(await provider.startedCount() == 1)
        #expect(await runner.inFlightCount == 0)
    }

    @Test("Shutdown timeout returns while an uncooperative provider remains reclaimable")
    func boundedShutdownTimeout() async {
        let outbox = ScriptedNotificationOutbox(batches: [[Self.claim(index: 1)]])
        let provider = BlockingPushProvider()
        let timeout = ImmediateShutdownProbe()
        let runner = DetachedBackgroundRunner()
        let service = Self.service(
            outbox: outbox,
            provider: provider,
            runner: runner,
            shutdownSleep: { await timeout.sleep($0) }
        )
        let task = Task { try await service.run() }

        await provider.waitUntilStarted(1)
        task.cancel()
        do {
            try await task.value
        } catch {
            Issue.record("Shutdown timeout should end the service cleanly: \(error)")
        }
        #expect(await timeout.durations() == [.seconds(10)])
        #expect(await outbox.recordedCompletions().isEmpty)

        // The send ignored cancellation, so release it explicitly for a clean
        // test teardown. Its exact lease remains safe to complete or reclaim.
        await provider.releaseAll(with: .accepted)
        await runner.drain()
        #expect(await outbox.recordedCompletions().count == 1)
    }

    @Test("An APNs outage cannot fail or repeat a committed webhook ingest")
    func testAPNsOutageCannotFailCommittedIngest() async {
        let ledger = InMemoryIngestLedger()
        let processor = OutageIsolationProcessor()
        let secret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"
        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: secret),
            ledger: ledger,
            processor: processor,
            archive: InMemoryRawBodyArchive(),
            runner: ImmediateBackgroundRunner()
        )
        let body = Data(#"{"workoutId":"workout-committed"}"#.utf8)
        #expect(await ingest.receive(authorizationHeader: secret, body: body)
            == .accepted(workoutID: "workout-committed"))

        let outbox = ScriptedNotificationOutbox(batches: [[Self.claim(index: 1)]])
        let provider = ScriptedPushProvider(results: [
            .retryable(reason: "apns_network", retryAfter: nil)
        ])
        let sleeper = ServiceSleepProbe()
        let service = Self.service(
            outbox: outbox,
            provider: provider,
            retryPolicy: PushRetryPolicy(jitter: { 0 }),
            sleep: { try await sleeper.sleep($0) }
        )
        await #expect(throws: ServiceSleepProbe.Finished.self) {
            try await service.run()
        }

        if case .completed = await ledger.status(workoutID: "workout-committed") {
            // Expected: the outbox is downstream of the committed ingest.
        } else {
            Issue.record("APNs failure changed the committed ingest state")
        }
        #expect(await processor.processedCount() == 1)
        #expect(await outbox.persistedRetry() != nil)
    }

    private static func service(
        outbox: any NotificationOutbox,
        provider: any PushProvider,
        retryPolicy: PushRetryPolicy = PushRetryPolicy(jitter: { 0.5 }),
        pollInterval: Duration = .seconds(2),
        maximumConcurrency: Int = 4,
        maximumAttempts: Int = 20,
        runner: DetachedBackgroundRunner = DetachedBackgroundRunner(),
        sleep: @escaping PushDeliveryService.Sleep = { _ in
            throw ServiceSleepProbe.Finished()
        },
        shutdownSleep: @escaping PushDeliveryService.ShutdownSleep = { _ in }
    ) -> PushDeliveryService {
        PushDeliveryService(
            outbox: outbox,
            provider: provider,
            constants: PushDeliveryConstants(
                batchSize: 20,
                pollInterval: pollInterval,
                leaseTTL: 30,
                maximumConcurrency: maximumConcurrency,
                maximumAttempts: maximumAttempts,
                shutdownTimeout: .seconds(10)
            ),
            retryPolicy: retryPolicy,
            now: { Self.now },
            sleep: sleep,
            shutdownSleep: shutdownSleep,
            runner: runner
        )
    }

    private static func claim(
        index: Int,
        expiresAt: Date = now.addingTimeInterval(86_400),
        attempt: Int = 1
    ) -> ClaimedPushDelivery {
        let identifier = String(format: "%032x", index)
        let eventID = "evt_\(identifier)"
        return ClaimedPushDelivery(
            deliveryID: "delivery-\(index)",
            eventID: eventID,
            installationID: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa",
            platform: .ios,
            environment: .sandbox,
            topic: PushPlatform.ios.topic,
            token: try! PushToken(hexadecimal: "01020304"),
            registrationRevision: 1,
            apnsID: UUID(),
            collapseID: eventID,
            presentation: WorkoutOutcomePresentationPayload(
                contentVersion: 1,
                category: .workoutSummary,
                categoryIdentifier: .workoutSummary,
                title: "Workout complete",
                body: "+120 XP earned.",
                iconToken: .adventureLog,
                actionIdentifier: .viewWorkout,
                actionTitle: "View workout",
                route: .workoutOutcome
            ),
            terminalAt: now,
            expiresAt: expiresAt,
            leaseID: UUID(),
            attempt: attempt
        )
    }
}

private actor ScriptedNotificationOutbox: NotificationOutbox {
    struct Completion: Sendable, Equatable {
        let claim: ClaimedPushDelivery
        let result: PushDeliveryResult
        let at: Date
        let retryAt: Date?
    }

    struct PersistedRetry: Sendable, Equatable {
        let claim: ClaimedPushDelivery
        let dueAt: Date
    }

    private var batches: [[ClaimedPushDelivery]]
    private var claims = 0
    private var completions: [Completion] = []
    private var retry: PersistedRetry?

    init(batches: [[ClaimedPushDelivery]] = []) {
        self.batches = batches
    }

    func claimDue(
        at: Date,
        limit: Int,
        leaseTTL: TimeInterval
    ) -> [ClaimedPushDelivery] {
        claims += 1
        guard !batches.isEmpty else { return [] }
        return Array(batches.removeFirst().prefix(limit))
    }

    func complete(
        _ claim: ClaimedPushDelivery,
        result: PushDeliveryResult,
        at: Date,
        retryAt: Date?
    ) -> PushDeliveryCompletionResult {
        let completion = Completion(
            claim: claim,
            result: result,
            at: at,
            retryAt: retryAt
        )
        completions.append(completion)
        if case .retryable(_, let providerRetryAfter) = result,
           let dueAt = retryAt ?? providerRetryAfter {
            retry = PersistedRetry(claim: claim, dueAt: dueAt)
        }
        return .applied
    }

    func recordedCompletions() -> [Completion] { completions }
    func persistedRetry() -> PersistedRetry? { retry }
    func claimCallCount() -> Int { claims }
}

private actor ScriptedPushProvider: PushProvider {
    private var results: [PushDeliveryResult]
    private var deliveryIDs: [String] = []

    init(results: [PushDeliveryResult] = []) {
        self.results = results
    }

    func send(_ delivery: ClaimedPushDelivery) -> PushDeliveryResult {
        deliveryIDs.append(delivery.deliveryID)
        return results.isEmpty ? .accepted : results.removeFirst()
    }

    func sentDeliveryIDs() -> [String] { deliveryIDs }
}

private actor BlockingPushProvider: PushProvider {
    private var started = 0
    private var active = 0
    private var peak = 0
    private var sends: [CheckedContinuation<PushDeliveryResult, Never>] = []
    private var startWaiters: [(Int, CheckedContinuation<Void, Never>)] = []

    func send(_ delivery: ClaimedPushDelivery) async -> PushDeliveryResult {
        started += 1
        active += 1
        peak = max(peak, active)
        resumeStartWaiters()
        let result = await withCheckedContinuation { continuation in
            sends.append(continuation)
        }
        active -= 1
        return result
    }

    func waitUntilStarted(_ count: Int) async {
        guard started < count else { return }
        await withCheckedContinuation { continuation in
            startWaiters.append((count, continuation))
        }
    }

    func releaseAll(with result: PushDeliveryResult) {
        let current = sends
        sends.removeAll(keepingCapacity: false)
        for continuation in current { continuation.resume(returning: result) }
    }

    func startedCount() -> Int { started }
    func peakConcurrency() -> Int { peak }

    private func resumeStartWaiters() {
        var remaining: [(Int, CheckedContinuation<Void, Never>)] = []
        for (target, waiter) in startWaiters {
            if started >= target { waiter.resume() } else { remaining.append((target, waiter)) }
        }
        startWaiters = remaining
    }
}

private actor ServiceSleepProbe {
    struct Finished: Error, Sendable {}
    private var recorded: [Duration] = []

    func sleep(_ duration: Duration) throws {
        recorded.append(duration)
        throw Finished()
    }

    func durations() -> [Duration] { recorded }
}

private actor ShutdownSleepProbe {
    private var continuation: CheckedContinuation<Void, Never>?
    private var entered = false
    private var entryWaiters: [CheckedContinuation<Void, Never>] = []

    func sleep(_ duration: Duration) async {
        entered = true
        let waiters = entryWaiters
        entryWaiters.removeAll(keepingCapacity: false)
        for waiter in waiters { waiter.resume() }
        await withCheckedContinuation { continuation = $0 }
    }

    func waitUntilSleeping() async {
        guard !entered else { return }
        await withCheckedContinuation { entryWaiters.append($0) }
    }

    func finish() {
        continuation?.resume()
        continuation = nil
    }
}

private actor ImmediateShutdownProbe {
    private var recorded: [Duration] = []
    func sleep(_ duration: Duration) { recorded.append(duration) }
    func durations() -> [Duration] { recorded }
}

private actor OutageIsolationProcessor: WorkoutProcessor {
    private var count = 0
    func process(workoutID: String) { count += 1 }
    func processedCount() -> Int { count }
}
