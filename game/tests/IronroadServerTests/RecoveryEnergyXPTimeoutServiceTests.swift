import Foundation
import Testing

@testable import IronroadServer

@Suite("Energy XP timeout service")
struct RecoveryEnergyXPTimeoutServiceTests {

    @Test("Default policy grants 24 hours and scans every five minutes")
    func defaultPolicy() {
        let policy = WorkoutEnergyXPDeadlinePolicy.default
        #expect(policy.gracePeriodSeconds == 86_400)
        #expect(policy.scanInterval == .seconds(300))
        #expect(policy.scanBatchLimit == 100)
    }

    @Test("Startup sweep drains every expired page at one server instant")
    func startupSweepDrainsPages() async {
        let instant = Date(timeIntervalSince1970: 20_000)
        let probe = TimeoutServiceProbe(mode: .twoPages)
        let service = RecoveryEnergyXPTimeoutService(
            interval: .seconds(300),
            batchLimit: 2,
            finalize: { now, limit in
                try await probe.finalize(at: now, limit: limit)
            },
            now: { instant },
            sleep: { duration in try await probe.sleep(for: duration) }
        )

        await #expect(throws: TimeoutServiceProbe.Finished.self) {
            try await service.run()
        }

        #expect(await probe.finalizeInstants == [instant, instant])
        #expect(await probe.limits == [2, 2])
        #expect(await probe.sleepDurations == [.seconds(300)])
    }

    @Test("A failed sweep leaves the service alive for the next cadence")
    func sweepFailureDoesNotStopService() async {
        let probe = TimeoutServiceProbe(mode: .failOnce)
        let service = RecoveryEnergyXPTimeoutService(
            interval: .seconds(47),
            batchLimit: 10,
            finalize: { now, limit in
                try await probe.finalize(at: now, limit: limit)
            },
            now: { Date(timeIntervalSince1970: 30_000) },
            sleep: { duration in try await probe.sleep(for: duration) }
        )

        await #expect(throws: TimeoutServiceProbe.Finished.self) {
            try await service.run()
        }

        #expect(await probe.finalizeCount == 2)
        #expect(await probe.sleepDurations == [.seconds(47), .seconds(47)])
    }

    @Test("Cancellation stops while waiting without another sweep")
    func cancellationStopsCleanly() async {
        let probe = TimeoutCancellationProbe()
        let service = RecoveryEnergyXPTimeoutService(
            interval: .seconds(300),
            batchLimit: 100,
            finalize: { now, limit in
                await probe.finalize(at: now, limit: limit)
            },
            now: { Date(timeIntervalSince1970: 40_000) },
            sleep: { duration in try await probe.sleep(for: duration) }
        )
        let task = Task { try await service.run() }

        await probe.waitUntilSleeping()
        task.cancel()

        do {
            try await task.value
        } catch {
            Issue.record("Cancellation should stop the timeout service cleanly: \(error)")
        }
        #expect(await probe.finalizeCount == 1)
    }

    @Test("The public initialiser sweeps at the injected clock's instant")
    func publicInitialiserUsesInjectedClock() async throws {
        let instant = Date(timeIntervalSince1970: 50_000)
        let store = RecordingTimeoutStore()
        let service = RecoveryEnergyXPTimeoutService(
            store: store,
            // Long enough that the test is cancelled while sleeping.
            policy: WorkoutEnergyXPDeadlinePolicy(scanInterval: .seconds(3_600)),
            now: { instant }
        )

        let task = Task { try await service.run() }
        await store.waitForFirstSweep()
        task.cancel()
        try await task.value

        #expect(await store.instants == [instant])
    }
}

private actor TimeoutServiceProbe {
    enum Mode: Equatable { case twoPages, failOnce }
    struct Finished: Error {}
    struct SweepFailure: Error {}

    private let mode: Mode
    private(set) var finalizeInstants: [Date] = []
    private(set) var limits: [Int] = []
    private(set) var sleepDurations: [Duration] = []

    init(mode: Mode) {
        self.mode = mode
    }

    var finalizeCount: Int { finalizeInstants.count }

    func finalize(
        at now: Date,
        limit: Int
    ) throws -> WorkoutEnergyXPTimeoutBatch {
        finalizeInstants.append(now)
        limits.append(limit)
        switch mode {
        case .twoPages:
            return finalizeInstants.count == 1
                ? WorkoutEnergyXPTimeoutBatch(finalizedCount: 2, hasMore: true)
                : WorkoutEnergyXPTimeoutBatch(finalizedCount: 1, hasMore: false)
        case .failOnce:
            if finalizeInstants.count == 1 { throw SweepFailure() }
            return WorkoutEnergyXPTimeoutBatch(finalizedCount: 0, hasMore: false)
        }
    }

    func sleep(for duration: Duration) throws {
        sleepDurations.append(duration)
        let permittedSleeps = mode == .failOnce ? 1 : 0
        if sleepDurations.count > permittedSleeps { throw Finished() }
    }
}

private actor TimeoutCancellationProbe {
    private var didEnterSleep = false
    private var entryWaiters: [CheckedContinuation<Void, Never>] = []
    private(set) var finalizeCount = 0

    func finalize(
        at now: Date,
        limit: Int
    ) -> WorkoutEnergyXPTimeoutBatch {
        finalizeCount += 1
        return WorkoutEnergyXPTimeoutBatch(finalizedCount: 0, hasMore: false)
    }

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
}

private actor RecordingTimeoutStore: WorkoutEnergyXPTimeoutStore {
    private(set) var instants: [Date] = []
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func finalizeExpired(at now: Date, limit: Int) -> WorkoutEnergyXPTimeoutBatch {
        instants.append(now)
        let resumed = waiters
        waiters.removeAll()
        for waiter in resumed { waiter.resume() }
        return WorkoutEnergyXPTimeoutBatch(finalizedCount: 0, hasMore: false)
    }

    func waitForFirstSweep() async {
        guard instants.isEmpty else { return }
        await withCheckedContinuation { waiters.append($0) }
    }
}
