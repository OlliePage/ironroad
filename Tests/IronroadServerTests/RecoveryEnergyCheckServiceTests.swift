import Foundation
import Testing
@testable import IronroadServer

@Suite("Energy re-estimate service")
struct RecoveryEnergyCheckServiceTests {
    @Test(arguments: [CheckProbe.Mode.pages, .failure, .nonProgress])
    private func startupCadenceAndRecovery(mode: CheckProbe.Mode) async {
        let probe = CheckProbe(mode: mode)
        let instant = Date(timeIntervalSince1970: 20_000)
        let service = RecoveryEnergyCheckService(interval: .seconds(47), batchLimit: 100,
            reestimate: { now, limit, cursor in try await probe.page(now, limit, cursor) },
            now: { instant }, sleep: { try await probe.sleep($0) })
        await #expect(throws: CheckProbe.Finished.self) { try await service.run() }
        #expect(await probe.sleeps == [.seconds(47), .seconds(47)])
        #expect(await probe.times.allSatisfy { $0 == instant })
        #expect(await probe.limits.allSatisfy { $0 == 100 })
        let cursors = await probe.cursors
        if mode == .pages {
            #expect(cursors == [nil, .init(afterRowID: 100, upperRowID: 101), nil, .init(afterRowID: 100, upperRowID: 101)])
        } else {
            #expect(cursors == [nil, nil])
        }
    }

    @Test func publicInitialiserUsesClockAndCancellationStopsCleanly() async throws {
        let instant = Date(timeIntervalSince1970: 30_000)
        let store = CheckCancellationStore()
        let service = RecoveryEnergyCheckService(store: store, intervalSeconds: 3600, now: { instant })
        let task = Task { try await service.run() }
        await store.waitForFirstPage()
        task.cancel()
        try await task.value
        #expect(await store.times == [instant])
        #expect(await store.limits == [100])
    }

    @Test(arguments: [true, false])
    func disabledNeverTouchesStore(intervalZero: Bool) async throws {
        let probe = CheckProbe(mode: .pages)
        let service = RecoveryEnergyCheckService(interval: intervalZero ? .zero : .seconds(47),
            enabled: intervalZero, batchLimit: 100,
            reestimate: { now, limit, cursor in try await probe.page(now, limit, cursor) },
            now: Date.init, sleep: { try await probe.sleep($0) })
        try await service.run()
        #expect(await probe.times.isEmpty)
        #expect(await probe.sleeps.isEmpty)
    }
}

private actor CheckProbe {
    enum Mode: Sendable { case pages, failure, nonProgress }
    struct Finished: Error {}
    struct Failure: Error {}
    let mode: Mode
    var times: [Date] = []
    var limits: [Int] = []
    var cursors: [RecoveryEnergyCheckCursor?] = []
    var sleeps: [Duration] = []
    init(mode: Mode) { self.mode = mode }
    func page(_ now: Date, _ limit: Int, _ cursor: RecoveryEnergyCheckCursor?) throws -> RecoveryEnergyCheckBatch {
        times.append(now); limits.append(limit); cursors.append(cursor)
        if mode == .failure, times.count == 1 { throw Failure() }
        if mode == .nonProgress, times.count == 1 {
            return .init(attemptedCount: 0, changedCount: 0, continuation: .init(afterRowID: 0, upperRowID: 101))
        }
        if mode == .pages, cursor == nil {
            return .init(attemptedCount: 100, changedCount: 0, continuation: .init(afterRowID: 100, upperRowID: 101))
        }
        return .init(attemptedCount: 1, changedCount: 1, continuation: nil)
    }
    func sleep(_ duration: Duration) throws {
        sleeps.append(duration)
        if sleeps.count == 2 { throw Finished() }
    }
}

private actor CheckCancellationStore: RecoveryEnergyCheckSweepStore {
    var times: [Date] = []
    var limits: [Int] = []
    var waiters: [CheckedContinuation<Void, Never>] = []
    func reestimateOpen(at now: Date, limit: Int, cursor: RecoveryEnergyCheckCursor?) -> RecoveryEnergyCheckBatch {
        times.append(now); limits.append(limit)
        let pending = waiters
        waiters.removeAll()
        for waiter in pending { waiter.resume() }
        return .init(attemptedCount: 0, changedCount: 0, continuation: nil)
    }
    func waitForFirstPage() async {
        if !times.isEmpty { return }
        await withCheckedContinuation { waiters.append($0) }
    }
}
