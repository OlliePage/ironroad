import Foundation
import Testing
import IronroadServer

@testable import IronroadQA

@Suite("Expired outcome sweep")
struct ExpiredOutcomeSweepTests {

    @Test("Two pages drain to one total at one instant")
    func twoPagesDrainToOneTotal() async throws {
        let instant = Date(timeIntervalSince1970: 20_000)
        let probe = SweepProbe(mode: .twoPages)

        let total = try await ExpiredOutcomeSweep.drain(probe, at: instant, batchLimit: 2)

        #expect(total == 3)
        #expect(await probe.instants == [instant, instant])
        #expect(await probe.limits == [2, 2])
    }

    @Test("An empty sweep returns zero")
    func emptySweepReturnsZero() async throws {
        let instant = Date(timeIntervalSince1970: 30_000)
        let probe = SweepProbe(mode: .empty)

        let total = try await ExpiredOutcomeSweep.drain(probe, at: instant, batchLimit: 100)

        #expect(total == 0)
        // Proves the store was actually consulted at the given instant,
        // rather than this passing merely because nothing ran.
        #expect(await probe.instants == [instant])
        #expect(await probe.limits == [100])
    }

    @Test("A non-progressing batch throws rather than spinning")
    func nonProgressingBatchThrows() async throws {
        let instant = Date(timeIntervalSince1970: 40_000)
        let probe = SweepProbe(mode: .nonProgressing)

        await #expect(throws: ExpiredOutcomeSweep.SweepError.nonProgressingBatch) {
            try await ExpiredOutcomeSweep.drain(probe, at: instant, batchLimit: 5)
        }

        // A conforming store that always claims more work while finalising
        // none of it must be caught on the first page, not spun on forever.
        #expect(await probe.instants.count == 1)
    }
}

/// Modelled on `TimeoutServiceProbe` in `RecoveryEnergyXPTimeoutServiceTests`
/// — records every call `drain` makes so the tests can assert both the
/// running total and the exact instant/limit each page was called with.
private actor SweepProbe: WorkoutEnergyXPTimeoutStore {
    enum Mode: Equatable { case twoPages, empty, nonProgressing }

    private let mode: Mode
    private(set) var instants: [Date] = []
    private(set) var limits: [Int] = []

    init(mode: Mode) {
        self.mode = mode
    }

    func finalizeExpired(at now: Date, limit: Int) async throws -> WorkoutEnergyXPTimeoutBatch {
        instants.append(now)
        limits.append(limit)
        switch mode {
        case .twoPages:
            return instants.count == 1
                ? WorkoutEnergyXPTimeoutBatch(finalizedCount: 2, hasMore: true)
                : WorkoutEnergyXPTimeoutBatch(finalizedCount: 1, hasMore: false)
        case .empty:
            return WorkoutEnergyXPTimeoutBatch(finalizedCount: 0, hasMore: false)
        case .nonProgressing:
            return WorkoutEnergyXPTimeoutBatch(finalizedCount: 0, hasMore: true)
        }
    }
}
