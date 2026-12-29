import Foundation
import IronroadCore
import Logging
import ServiceLifecycle
import Testing

@testable import IronroadServer

@Suite("What each account uses of the server")
struct UsageMeterTests {
    private static let friend = try! UserID("friend")

    /// The processor and the clock, moved by hand.
    private final class Dials: @unchecked Sendable {
        private let lock = NSLock()
        private var cpu = 100.0, clock = 1_000.0
        var cpuSeconds: Double { lock.withLock { cpu } }
        var clockSeconds: Double { lock.withLock { clock } }
        func use(_ seconds: Double, over time: Double? = nil) { lock.withLock { cpu += seconds; clock += time ?? seconds } }
    }

    private actor Store: UsageStore {
        private(set) var saved: [(count: UsageCount, date: Date)] = []
        private var failures: Int
        init(failures: Int = 0) { self.failures = failures }
        func add(_ count: UsageCount, at date: Date) async throws {
            if failures > 0 { failures -= 1; throw CocoaError(.fileWriteOutOfSpace) }
            // As the database would: a cancelled task cannot write.
            try Task.checkCancellation()
            saved.append((count, date))
        }
    }

    private let dials = Dials()
    private var meter: UsageMeter { UsageMeter(cpuSeconds: { [dials] in dials.cpuSeconds }, clockSeconds: { [dials] in dials.clockSeconds }) }

    @Test("Work is counted as the account's it was done for, and the rest as the server's own")
    func split() async {
        let meter = meter
        dials.use(1, over: 60)
        let answer = await meter.request(from: .owner, sentBytes: { $0.utf8.count }) { dials.use(2); return "twelve bytes" }
        #expect(answer == "twelve bytes")
        dials.use(0.5)
        await meter.job(for: Self.friend) { dials.use(4, over: 5) }
        await meter.job(for: Self.friend) { dials.use(1) }
        dials.use(0.25)
        #expect(meter.take() == UsageCount(
            accounts: [.owner: AccountUsage(cpuSeconds: 2, requests: 1, sentBytes: 12), Self.friend: AccountUsage(cpuSeconds: 5, jobs: 2)],
            serverCPUSeconds: 1.75, runningSeconds: 60 + 2 + 0.5 + 5 + 1 + 0.25))
        #expect(meter.take() == UsageCount())
    }

    @Test("Two accounts at work at once share what is used meanwhile, however much each has open")
    func overlap() async {
        let meter = meter
        await meter.job(for: .owner) {
            dials.use(1)
            await meter.request(from: .owner, sentBytes: { _ in 0 }) {
                await meter.job(for: Self.friend) { dials.use(4) }
            }
            dials.use(1)
        }
        let count = meter.take()
        #expect(count.accounts[.owner]?.cpuSeconds == 4)
        #expect(count.accounts[Self.friend]?.cpuSeconds == 2)
        #expect(count.serverCPUSeconds == 0)
    }

    @Test("A job that fails is still counted, and is over")
    func failure() async {
        let meter = meter
        await #expect(throws: CancellationError.self) {
            try await meter.job(for: .owner) { dials.use(1); throw CancellationError() }
        }
        dials.use(3)
        #expect(meter.take() == UsageCount(accounts: [.owner: AccountUsage(cpuSeconds: 1, jobs: 1)], serverCPUSeconds: 3, runningSeconds: 4))
    }

    @Test("A long job that is only waiting for its next page is not charged for what the server does meanwhile")
    func rest() async {
        let meter = meter
        await meter.job(for: .owner) {
            dials.use(1)
            await meter.rest(for: .owner) { dials.use(10) }
            dials.use(1)
        }
        let count = meter.take()
        #expect(count.accounts[.owner] == AccountUsage(cpuSeconds: 2, jobs: 1))
        #expect(count.serverCPUSeconds == 10)
    }

    @Test("The real processor clock moves when the server works")
    func realClock() async {
        let meter = UsageMeter()
        let total = await meter.job(for: .owner) { (0..<3_000_000).reduce(0) { $0 &+ $1 &* $1 } }
        #expect(total != 0)
        let count = meter.take()
        #expect((count.accounts[.owner]?.cpuSeconds ?? 0) > 0)
        #expect(count.runningSeconds > 0)
    }

    @Test("With nothing to measure with, the work is simply done")
    func noMeter() async {
        let meter: UsageMeter? = nil
        #expect(await meter.job(for: .owner) { await meter.rest(for: .owner) { 7 } } == 7)
    }

    // MARK: Saving

    @Test("A count that cannot be saved is kept for the next time, and nothing is counted twice")
    func saveFails() async {
        let (meter, store) = (meter, Store(failures: 1))
        let service = UsageRecordingService(meter: meter, store: store, logger: Logger(label: "test"))
        await meter.job(for: .owner) { dials.use(1) }
        await service.save()
        #expect(await store.saved.isEmpty)
        await meter.job(for: .owner) { dials.use(2) }
        await service.save()
        await service.save()
        let saved = await store.saved
        #expect(saved.map(\.count.accounts) == [[.owner: AccountUsage(cpuSeconds: 3, jobs: 2)], [:]])
    }

    @Test("The count is saved every five minutes and once more as the server stops")
    func service() async throws {
        let (meter, store, clock) = (meter, Store(), SignInClock())
        let service = UsageRecordingService(meter: meter, store: store, now: { clock.now }, sleep: { try await clock.sleep(for: $0) },
                                            logger: Logger(label: "test"))
        let running = Task { try await service.run() }
        #expect(await soon { clock.sleeping == 1 })
        await meter.job(for: .owner) { dials.use(1) }
        clock.advance(by: 300)
        #expect(await soon { await store.saved.count == 1 })
        #expect(await soon { clock.sleeping == 1 })
        await meter.job(for: .owner) { dials.use(2) }
        running.cancel()
        try await running.value
        #expect(await store.saved.map { $0.count.accounts[.owner]?.cpuSeconds } == [1, 2])
        #expect(clock.sleeps.allSatisfy { $0 == .seconds(300) })
    }
}
