import Foundation
import IronroadCore
import Testing

@testable import IronroadServer

@Suite("Skill decay service")
struct SkillDecayServiceTests {
    @Test("A digest is checked every tick once today's decay has run, not once a day (nt-decay-warning-ux, answer g)")
    func digestChecksEveryTickOnceDecayHasRun() async {
        // Same instant on every tick, so every tick after the first belongs
        // to the same day: `evaluateDigest` used to run at most once for
        // that day (`lastDigestEpochDay`), which is exactly the gap answer g
        // closes — the tile's live arrow can turn on any time that day, so
        // the push must be free to catch up on any tick, not just the one
        // right after decay. A failed attempt is retried on the very next
        // tick too, since there is no "done for today" flag to have blocked
        // it either way.
        let probe = DigestOrderProbe(failDigest: true, sleepsBeforeFinishing: 3)
        let service = SkillDecayService(interval: .seconds(1), evaluationHourUTC: 0,
            evaluate: { _ in await probe.decay() },
            evaluateDigest: { _ in try await probe.digest() },
            now: { Date(timeIntervalSince1970: 100_000) },
            sleep: { _ in try await probe.sleep() })
        await #expect(throws: DigestOrderProbe.Finished.self) { try await service.run() }
        #expect(await probe.calls == ["decay", "digest", "digest", "digest"])
    }

    @Test("Digest waits for a successful decay retry")
    func digestNotRunAfterFailedDecay() async {
        let probe = DigestOrderProbe(failDigest: false)
        let decayProbe = SkillDecayServiceProbe(mode: .failOnce)
        let service = SkillDecayService(interval: .seconds(1), evaluationHourUTC: 0,
            evaluate: { date in
                let result = try await decayProbe.evaluate(at: date)
                _ = await probe.decay()
                return result
            },
            evaluateDigest: { _ in try await probe.digest() },
            now: { Date(timeIntervalSince1970: 100_000) },
            sleep: { _ in try await probe.sleep() })
        await #expect(throws: DigestOrderProbe.Finished.self) { try await service.run() }
        #expect(await decayProbe.evaluatedInstants.count == 2)
        #expect(await probe.calls == ["decay", "digest"])
    }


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

private actor DigestOrderProbe {
    struct Finished: Error {}
    struct DigestFailure: Error {}
    var digestFailuresRemaining: Int
    let sleepsBeforeFinishing: Int
    var calls: [String] = []
    var sleeps = 0
    init(failDigest: Bool, sleepsBeforeFinishing: Int = 2) {
        self.digestFailuresRemaining = failDigest ? 1 : 0
        self.sleepsBeforeFinishing = sleepsBeforeFinishing
    }
    func decay() -> SkillDecayBatch {
        calls.append("decay")
        return .init(appendedRowCount: 1, totalXPRemoved: 1)
    }
    func digest() throws {
        calls.append("digest")
        if digestFailuresRemaining > 0 { digestFailuresRemaining -= 1; throw DigestFailure() }
    }
    func sleep() throws {
        sleeps += 1
        if sleeps == sleepsBeforeFinishing { throw Finished() }
    }
}
