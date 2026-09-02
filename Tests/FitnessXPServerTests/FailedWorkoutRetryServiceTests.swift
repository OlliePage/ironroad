import Foundation
import Testing

@testable import FitnessXPServer

@Suite("Failed workout retry service")
struct FailedWorkoutRetryServiceTests {

    @Test("Each interval runs one retry pass")
    func intervalRunsRetryPass() async {
        let probe = RetryServiceProbe()
        let service = FailedWorkoutRetryService(
            interval: .seconds(47),
            retry: { try await probe.retry() },
            sleep: { duration in try await probe.sleep(for: duration) }
        )

        await #expect(throws: RetryServiceProbe.Finished.self) {
            try await service.run()
        }

        #expect(await probe.sleepDurations == [.seconds(47), .seconds(47)])
        #expect(await probe.retryCount == 1)
    }

    @Test("A failed retry pass is logged and the service keeps running")
    func retryFailureDoesNotStopService() async {
        let probe = RetryServiceProbe(failsFirstRetry: true)
        let service = FailedWorkoutRetryService(
            interval: .seconds(30),
            retry: { try await probe.retry() },
            sleep: { duration in try await probe.sleep(for: duration) }
        )

        await #expect(throws: RetryServiceProbe.Finished.self) {
            try await service.run()
        }

        #expect(await probe.retryCount == 2)
    }

    @Test("Cancellation stops the timer without starting another retry")
    func cancellationStopsCleanly() async {
        let probe = CancellationProbe()
        let service = FailedWorkoutRetryService(
            interval: .seconds(300),
            retry: { await probe.retry() },
            sleep: { duration in try await probe.sleep(for: duration) }
        )
        let task = Task { try await service.run() }

        await probe.waitUntilSleeping()
        task.cancel()

        do {
            try await task.value
        } catch {
            Issue.record("Cancellation should stop the retry service cleanly: \(error)")
        }
        #expect(await probe.retryCount == 0)
    }
}

private actor RetryServiceProbe {
    struct Finished: Error {}
    struct RetryFailure: Error {}

    private(set) var sleepDurations: [Duration] = []
    private(set) var retryCount = 0
    private let failsFirstRetry: Bool

    init(failsFirstRetry: Bool = false) {
        self.failsFirstRetry = failsFirstRetry
    }

    func sleep(for duration: Duration) throws {
        sleepDurations.append(duration)
        let permittedSleeps = failsFirstRetry ? 2 : 1
        if sleepDurations.count > permittedSleeps {
            throw Finished()
        }
    }

    func retry() throws -> [String] {
        retryCount += 1
        if failsFirstRetry && retryCount == 1 {
            throw RetryFailure()
        }
        return retryCount == 1 ? ["w1"] : []
    }
}

private actor CancellationProbe {
    private var didEnterSleep = false
    private var entryWaiters: [CheckedContinuation<Void, Never>] = []
    private(set) var retryCount = 0

    func sleep(for duration: Duration) async throws {
        didEnterSleep = true
        let waiters = entryWaiters
        entryWaiters.removeAll()
        for waiter in waiters { waiter.resume() }
        try await Task.sleep(for: duration)
    }

    func waitUntilSleeping() async {
        guard !didEnterSleep else { return }
        await withCheckedContinuation { continuation in
            entryWaiters.append(continuation)
        }
    }

    func retry() -> [String] {
        retryCount += 1
        return []
    }
}
