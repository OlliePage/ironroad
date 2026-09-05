import Foundation
import IronroadCore
import Testing

@testable import IronroadServer

@Suite("Skill decay service")
struct SkillDecayServiceTests {

    @Test("Default policy scans hourly and evaluates from 03:00 UTC")
    func defaultPolicy() {
        let policy = SkillDecayPolicy.default
        #expect(policy.scanInterval == .seconds(3_600))
        #expect(policy.evaluationHourUTC == 3)
    }

    @Test("The first tick evaluates immediately, whatever the hour")
    func firstTickAlwaysEvaluates() async {
        // 1970-01-01T00:30:00Z: day 0, well before any evaluation hour.
        let instant = Date(timeIntervalSince1970: 30 * 60)
        let probe = SkillDecayServiceProbe(mode: .succeedAlways)
        let service = SkillDecayService(
            interval: .seconds(3_600),
            evaluationHourUTC: 3,
            evaluate: { now in try await probe.evaluate(at: now) },
            now: { instant },
            sleep: { duration in try await probe.sleep(for: duration) }
        )

        await #expect(throws: SkillDecayServiceProbe.Finished.self) {
            try await service.run()
        }
        #expect(await probe.evaluatedInstants == [instant])
    }

    @Test("A second tick on the same day does not evaluate again")
    func sameDayDoesNotReevaluate() async {
        let instant = Date(timeIntervalSince1970: 30 * 60)
        let probe = SkillDecayServiceProbe(mode: .succeedAlways, sleepsBeforeFinishing: 2)
        let service = SkillDecayService(
            interval: .seconds(3_600),
            evaluationHourUTC: 3,
            evaluate: { now in try await probe.evaluate(at: now) },
            now: { instant },
            sleep: { duration in try await probe.sleep(for: duration) }
        )

        await #expect(throws: SkillDecayServiceProbe.Finished.self) {
            try await service.run()
        }
        #expect(await probe.evaluatedInstants == [instant])
    }

    @Test("A new day before the evaluation hour waits; at or after it, evaluates")
    func newDayGatedOnEvaluationHour() async {
        let secondsPerDay: Double = 86_400
        // Day 100 at 05:00 UTC (past the 03:00 gate).
        let firstTick = Date(timeIntervalSince1970: 100 * secondsPerDay + 5 * 3_600)
        // Day 101 at 01:00 UTC (before the gate).
        let secondTick = Date(timeIntervalSince1970: 101 * secondsPerDay + 1 * 3_600)
        // Day 101 at 04:00 UTC (past the gate).
        let thirdTick = Date(timeIntervalSince1970: 101 * secondsPerDay + 4 * 3_600)

        let clock = SkillDecayServiceClockProbe(instants: [firstTick, secondTick, thirdTick])
        let probe = SkillDecayServiceProbe(mode: .succeedAlways, sleepsBeforeFinishing: 3)
        let service = SkillDecayService(
            interval: .seconds(3_600),
            evaluationHourUTC: 3,
            evaluate: { now in try await probe.evaluate(at: now) },
            now: { clock.next() },
            sleep: { duration in try await probe.sleep(for: duration) }
        )

        await #expect(throws: SkillDecayServiceProbe.Finished.self) {
            try await service.run()
        }
        #expect(await probe.evaluatedInstants == [firstTick, thirdTick])
    }

    @Test("A failed evaluation does not advance the day, so the very next tick retries")
    func failedEvaluationRetriesRatherThanWaitingADay() async {
        let instant = Date(timeIntervalSince1970: 30 * 60)
        let probe = SkillDecayServiceProbe(mode: .failOnce, sleepsBeforeFinishing: 2)
        let service = SkillDecayService(
            interval: .seconds(3_600),
            evaluationHourUTC: 3,
            evaluate: { now in try await probe.evaluate(at: now) },
            now: { instant },
            sleep: { duration in try await probe.sleep(for: duration) }
        )

        await #expect(throws: SkillDecayServiceProbe.Finished.self) {
            try await service.run()
        }
        // Both ticks attempted, at the same instant: the failure never
        // recorded a "day already evaluated" the second attempt had to wait
        // out.
        #expect(await probe.evaluatedInstants == [instant, instant])
    }

    @Test("The public initialiser evaluates at the injected clock's instant")
    func publicInitialiserUsesInjectedClock() async throws {
        let instant = Date(timeIntervalSince1970: 50_000)
        let store = RecordingSkillDecayStore()
        let service = SkillDecayService(
            store: store,
            user: .owner,
            policy: SkillDecayPolicy(scanInterval: .seconds(3_600), evaluationHourUTC: 0),
            now: { instant }
        )

        let task = Task { try await service.run() }
        await store.waitForFirstEvaluation()
        task.cancel()
        try await task.value

        #expect(await store.instants == [instant])
    }
}

private actor SkillDecayServiceProbe {
    enum Mode: Equatable { case succeedAlways, failOnce }
    struct Finished: Error {}
    struct EvaluationFailure: Error {}

    private let mode: Mode
    private let sleepsBeforeFinishing: Int
    private(set) var evaluatedInstants: [Date] = []
    private var sleepCount = 0

    init(mode: Mode, sleepsBeforeFinishing: Int = 1) {
        self.mode = mode
        self.sleepsBeforeFinishing = sleepsBeforeFinishing
    }

    func evaluate(at now: Date) throws -> SkillDecayBatch {
        evaluatedInstants.append(now)
        if mode == .failOnce, evaluatedInstants.count == 1 {
            throw EvaluationFailure()
        }
        return SkillDecayBatch(appendedRowCount: 0, totalXPRemoved: 0)
    }

    func sleep(for duration: Duration) throws {
        sleepCount += 1
        if sleepCount >= sleepsBeforeFinishing { throw Finished() }
    }
}

/// Hands out a fixed sequence of instants, one per call, repeating the last
/// one if the loop somehow calls past the end (it should not, given the
/// matching `sleepsBeforeFinishing`).
private final class SkillDecayServiceClockProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var remaining: [Date]

    init(instants: [Date]) {
        self.remaining = instants
    }

    func next() -> Date {
        lock.lock()
        defer { lock.unlock() }
        guard !remaining.isEmpty else {
            fatalError("SkillDecayServiceClockProbe exhausted its instants")
        }
        return remaining.removeFirst()
    }
}

private actor RecordingSkillDecayStore: SkillDecayStore {
    private(set) var instants: [Date] = []
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func evaluate(at now: Date, for user: UserID) -> SkillDecayBatch {
        instants.append(now)
        let resumed = waiters
        waiters.removeAll()
        for waiter in resumed { waiter.resume() }
        return SkillDecayBatch(appendedRowCount: 0, totalXPRemoved: 0)
    }

    func decayedBySkill(for user: UserID) -> [Skill: Double] { [:] }

    func waitForFirstEvaluation() async {
        guard instants.isEmpty else { return }
        await withCheckedContinuation { waiters.append($0) }
    }
}
