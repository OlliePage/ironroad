import Foundation
import HevyKit
import IronroadCore
import Testing

@testable import IronroadServer

private let day: Double = 86_400
private let firstDay = Date(timeIntervalSince1970: 1_646_611_200) // 7 Mar 2022

private func hevyWorkout(_ id: String, endedAt: Date) -> HevyWorkout {
    let formatter = ISO8601DateFormatter()
    return HevyWorkout(
        id: id,
        title: "Push",
        startTime: formatter.string(from: endedAt.addingTimeInterval(-3_600)),
        endTime: formatter.string(from: endedAt)
    )
}

/// An in-memory fake over dictionaries, standing in for the SQLite store
/// (already covered by `SQLiteLiftHistoryImportStoreTests`) so these tests
/// exercise only the paging service's own orchestration.
private actor FakeLiftHistoryImportStore: LiftHistoryImportStore {
    private(set) var current: LiftHistoryImportState
    private(set) var acceptedPages: [Int] = []
    private(set) var restartCount = 0
    private(set) var rescansBegun = 0
    private(set) var failureCodes: [String] = []
    private(set) var confirmed: [String] = []
    private(set) var removed: [String] = []
    private(set) var keptUnchanged: [String] = []
    private var unconfirmed: [String]
    private let cutoffValue: Date?

    init(
        cutoff: Date? = firstDay, completedAt: Date? = nil, scansCompleted: Int = 1,
        unconfirmed: [String] = [], workoutsCounted: Int = 100
    ) {
        self.cutoffValue = cutoff
        self.current = LiftHistoryImportState(
            completedAt: completedAt, workoutsCounted: workoutsCounted, scanCompletedAt: completedAt,
            scansCompleted: completedAt == nil ? 0 : scansCompleted
        )
        self.unconfirmed = unconfirmed
    }

    func state(for user: UserID) async throws -> LiftHistoryImportState { current }
    func cutoff(for user: UserID) async throws -> Date? { cutoffValue }

    func acceptPage(
        _ workouts: [HistoricalWorkout], page: Int, pageCount: Int, cutoff: Date,
        at date: Date, for user: UserID
    ) async throws -> LiftHistoryImportState {
        guard page == current.nextPage else { throw LiftHistoryImportError.stalePage }
        acceptedPages.append(page)
        current.nextPage = page + 1
        current.pageCount = pageCount
        current.workoutsCounted += workouts.count
        current.failureCode = nil
        return current
    }

    func complete(at date: Date, for user: UserID) async throws {
        current.completedAt = current.completedAt ?? date
        current.scanCompletedAt = date
        current.scansCompleted += 1
    }

    func restartScan(for user: UserID) async throws {
        restartCount += 1
        current.nextPage = 1
        current.pageCount = nil
    }

    func beginRescan(at date: Date, for user: UserID) async throws {
        rescansBegun += 1
        current.nextPage = 1
        current.pageCount = nil
        current.scanStartedAt = date
        current.scanCompletedAt = nil
    }

    func unconfirmedWorkouts(limit: Int, for user: UserID) async throws -> [String] {
        Array(unconfirmed.prefix(limit))
    }

    func acceptConfirmed(_ workout: HistoricalWorkout, cutoff: Date, at date: Date, for user: UserID) async throws {
        confirmed.append(workout.workoutID)
        unconfirmed.removeAll { $0 == workout.workoutID }
    }

    func remove(workoutID: String, for user: UserID) async throws {
        removed.append(workoutID)
        unconfirmed.removeAll { $0 == workoutID }
    }

    func keepUnchanged(workoutID: String, at date: Date, for user: UserID) async throws {
        keptUnchanged.append(workoutID)
        unconfirmed.removeAll { $0 == workoutID }
    }

    func recordFailure(_ code: String, at date: Date, for user: UserID) async throws {
        failureCodes.append(code)
        current.failureCode = code
        current.lastAttemptAt = date
    }
}

/// Answers `GET /v1/workouts/{id}` from one scripted queue per id, the last
/// entry repeating; an unscripted id is one Hevy no longer has.
private actor ScriptedWorkoutSource {
    private var queues: [String: [Result<HevyWorkout, HevyError>]] = [:]
    private(set) var calls: [String] = []

    func set(_ id: String, _ responses: [Result<HevyWorkout, HevyError>]) {
        queues[id] = responses
    }

    func fetch(_ id: String) throws -> HevyWorkout {
        calls.append(id)
        guard var queue = queues[id], !queue.isEmpty else { throw HevyError.workoutNotFound(id: id) }
        let result = queue.count > 1 ? queue.removeFirst() : queue[0]
        queues[id] = queue
        return try result.get()
    }
}

private final class SteppingClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ start: Date) { current = start }

    var now: Date {
        lock.lock(); defer { lock.unlock() }
        return current
    }

    func advance(by seconds: TimeInterval) {
        lock.lock(); defer { lock.unlock() }
        current = current.addingTimeInterval(seconds)
    }
}

/// Scripts one queue of responses per page number; the last entry repeats
/// once its queue is exhausted, so a test only scripts the calls it cares
/// about distinguishing.
private actor ScriptedPageSource {
    private var queues: [Int: [Result<HevyPage<HevyWorkout>, HevyError>]] = [:]
    private(set) var pageCalls: [Int] = []

    func set(_ page: Int, _ responses: [Result<HevyPage<HevyWorkout>, HevyError>]) {
        queues[page] = responses
    }

    func fetch(page: Int, size: Int) throws -> HevyPage<HevyWorkout> {
        pageCalls.append(page)
        guard var queue = queues[page], !queue.isEmpty else {
            return HevyPage(page: page, pageCount: 0, items: [])
        }
        let result: Result<HevyPage<HevyWorkout>, HevyError>
        if queue.count > 1 {
            result = queue.removeFirst()
            queues[page] = queue
        } else {
            result = queue[0]
        }
        switch result {
        case .success(let value): return value
        case .failure(let error): throw error
        }
    }
}

/// Records every sleep the service asks for; from the second call onward it
/// delegates to a real, long `Task.sleep`, so cancellation genuinely
/// interrupts it exactly as the production sleep would.
private actor SleepRecorder {
    private(set) var calls: [Duration] = []

    func sleep(_ duration: Duration) async throws {
        calls.append(duration)
        if calls.count >= 2 {
            try await Task.sleep(for: .seconds(3_600))
        }
    }
}

private func service(
    store: FakeLiftHistoryImportStore,
    source: ScriptedPageSource,
    workouts: ScriptedWorkoutSource = ScriptedWorkoutSource(),
    clock: SteppingClock = SteppingClock(firstDay),
    constants: LiftHistoryImportConstants = LiftHistoryImportConstants(
        pageSize: 10, pagePause: .seconds(0), retryInterval: .seconds(0),
        idleInterval: .seconds(0), rescanInterval: .seconds(7 * 86_400), maximumPagesPerPass: 60
    ),
    sleep: @escaping @Sendable (Duration) async throws -> Void = { _ in },
    rescans: @escaping @Sendable () async throws -> Bool = { true }
) -> LiftHistoryImportService {
    LiftHistoryImportService(
        store: store, user: .owner,
        fetchPage: { page, size in try await source.fetch(page: page, size: size) },
        fetchWorkout: { id in try await workouts.fetch(id) },
        constants: constants, now: { clock.now }, sleep: sleep, rescans: rescans
    )
}

@Suite("Lift history import service")
struct LiftHistoryImportServiceTests {
    @Test("Imports every page then completes")
    func importsEveryPageThenCompletes() async throws {
        let store = FakeLiftHistoryImportStore()
        let source = ScriptedPageSource()
        await source.set(1, [.success(HevyPage(page: 1, pageCount: 3, items: [hevyWorkout("h1", endedAt: firstDay)]))])
        await source.set(2, [.success(HevyPage(page: 2, pageCount: 3, items: [hevyWorkout("h2", endedAt: firstDay.addingTimeInterval(day))]))])
        await source.set(3, [.success(HevyPage(page: 3, pageCount: 3, items: [hevyWorkout("h3", endedAt: firstDay.addingTimeInterval(2 * day))]))])

        let svc = service(store: store, source: source)
        let state = try await svc.runOnce()

        #expect(await store.acceptedPages == [1, 2, 3])
        #expect(state.completedAt != nil)
    }

    @Test("Resumes after a rate limit without re-fetching an already-accepted page")
    func resumesAfterARateLimit() async throws {
        let store = FakeLiftHistoryImportStore()
        let source = ScriptedPageSource()
        await source.set(1, [.success(HevyPage(page: 1, pageCount: 3, items: [hevyWorkout("h1", endedAt: firstDay)]))])
        await source.set(2, [
            .failure(.rateLimited(retryAfter: 30)),
            .success(HevyPage(page: 2, pageCount: 3, items: [hevyWorkout("h2", endedAt: firstDay.addingTimeInterval(day))])),
        ])
        await source.set(3, [.success(HevyPage(page: 3, pageCount: 3, items: [hevyWorkout("h3", endedAt: firstDay.addingTimeInterval(2 * day))]))])

        let svc = service(store: store, source: source)

        await #expect(throws: (any Error).self) {
            try await svc.runOnce()
        }
        #expect(await store.failureCodes.last == "rate_limited")
        #expect(await store.current.nextPage == 2)

        let state = try await svc.runOnce()
        #expect(state.completedAt != nil)
        #expect(await source.pageCalls.filter { $0 == 1 }.count == 1)
    }

    @Test("Restarts the scan from page one when the account's page count changes mid-scan")
    func restartsWhenThePageCountChanges() async throws {
        let store = FakeLiftHistoryImportStore()
        let source = ScriptedPageSource()
        await source.set(1, [.success(HevyPage(page: 1, pageCount: 3, items: [hevyWorkout("h1", endedAt: firstDay)]))])
        await source.set(2, [
            .success(HevyPage(page: 2, pageCount: 4, items: [hevyWorkout("h2", endedAt: firstDay.addingTimeInterval(day))])),
            .success(HevyPage(page: 2, pageCount: 3, items: [hevyWorkout("h2", endedAt: firstDay.addingTimeInterval(day))])),
        ])
        await source.set(3, [.success(HevyPage(page: 3, pageCount: 3, items: [hevyWorkout("h3", endedAt: firstDay.addingTimeInterval(2 * day))]))])

        let svc = service(store: store, source: source)
        let state = try await svc.runOnce()

        #expect(await store.restartCount == 1)
        let calls = await source.pageCalls
        #expect(Array(calls.prefix(3)) == [1, 2, 1])
        #expect(state.completedAt != nil)
    }

    @Test("Waits for a cutoff: no fetch at all while none exists")
    func waitsForACutoff() async throws {
        let store = FakeLiftHistoryImportStore(cutoff: nil)
        let source = ScriptedPageSource()
        let svc = service(store: store, source: source)

        let state = try await svc.runOnce()
        #expect(await source.pageCalls.isEmpty)
        #expect(state.completedAt == nil)
    }

    @Test("A confirmed history reads nothing from Hevy until the re-scan interval has passed")
    func confirmedHistoryWaitsForTheRescanInterval() async throws {
        let store = FakeLiftHistoryImportStore(completedAt: firstDay, scansCompleted: 2)
        let source = ScriptedPageSource()
        await source.set(1, [.success(HevyPage(page: 1, pageCount: 1, items: [hevyWorkout("h1", endedAt: firstDay)]))])
        let clock = SteppingClock(firstDay.addingTimeInterval(6 * day))
        let svc = service(store: store, source: source, clock: clock)

        let state = try await svc.runOnce()
        #expect(await source.pageCalls.isEmpty)
        #expect(state.completedAt == firstDay)

        clock.advance(by: day)
        try await svc.runOnce()
        #expect(await store.rescansBegun == 1)
        #expect(await source.pageCalls == [1])
    }

    @Test("While Hevy is switched off a due re-scan is not begun, and is asked about again after the retry interval")
    func switchedOffHoldsTheRescan() async throws {
        let store = FakeLiftHistoryImportStore(completedAt: firstDay, scansCompleted: 2)
        let source = ScriptedPageSource(), recorder = SleepRecorder()
        let constants = LiftHistoryImportConstants(retryInterval: .seconds(900))
        let svc = service(store: store, source: source, clock: SteppingClock(firstDay.addingTimeInterval(8 * day)), constants: constants,
                          sleep: { try await recorder.sleep($0); throw CancellationError() }, rescans: { false })
        try await svc.run()
        #expect(await recorder.calls == [.seconds(900)])
        #expect(await source.pageCalls.isEmpty)
        #expect(await store.rescansBegun == 0)
        // Its records stand: a scan that has begun leaves none until it ends.
        #expect(await store.current.scanCompletedAt == firstDay)
    }

    @Test("A scan already begun when Hevy is switched off goes on to its end")
    func switchedOffFinishesTheScan() async throws {
        let store = FakeLiftHistoryImportStore()
        let source = ScriptedPageSource()
        await source.set(1, [.success(HevyPage(page: 1, pageCount: 1, items: [hevyWorkout("h1", endedAt: firstDay)]))])
        let state = try await service(store: store, source: source, rescans: { false }).runOnce()
        #expect(state.scanCompletedAt != nil)
    }

    @Test("The first completed scan is followed at once by a confirming second scan")
    func firstScanIsConfirmedAtOnce() async throws {
        let store = FakeLiftHistoryImportStore()
        let source = ScriptedPageSource()
        await source.set(1, [.success(HevyPage(page: 1, pageCount: 1, items: [hevyWorkout("h1", endedAt: firstDay)]))])
        let svc = service(store: store, source: source)

        var state = try await svc.runOnce()
        #expect(state.scansCompleted == 1)
        state = try await svc.runOnce()
        #expect(await store.rescansBegun == 1)
        #expect(state.scansCompleted == 2)
        #expect(await source.pageCalls == [1, 1])
    }

    @Test("Each counted workout a scan did not see is put to Hevy: a 404 removes it, anything else refreshes it")
    func unseenWorkoutsAreConfirmedWithHevy() async throws {
        let store = FakeLiftHistoryImportStore(unconfirmed: ["gone", "gone-as-bad-request", "kept"])
        let source = ScriptedPageSource()
        await source.set(1, [.success(HevyPage(page: 1, pageCount: 1, items: [hevyWorkout("h1", endedAt: firstDay)]))])
        let workouts = ScriptedWorkoutSource()
        await workouts.set("gone-as-bad-request", [.failure(.badRequest(status: 404, body: ""))])
        await workouts.set("kept", [.success(hevyWorkout("kept", endedAt: firstDay))])
        let svc = service(store: store, source: source, workouts: workouts)

        let state = try await svc.runOnce()
        #expect(await store.removed == ["gone", "gone-as-bad-request"])
        #expect(await store.confirmed == ["kept"])
        #expect(state.completedAt != nil)
    }

    @Test("A workout Hevy answers for but that cannot be read is kept as it is, and the scan still completes")
    func unreadableWorkoutDoesNotBlockTheScan() async throws {
        let store = FakeLiftHistoryImportStore(unconfirmed: ["broken", "someone-else", "gone"])
        let source = ScriptedPageSource()
        await source.set(1, [.success(HevyPage(page: 1, pageCount: 1, items: [hevyWorkout("h1", endedAt: firstDay)]))])
        let workouts = ScriptedWorkoutSource()
        await workouts.set("broken", [.failure(.decodingFailed(underlying: "no end_time", body: ""))])
        await workouts.set("someone-else", [.success(hevyWorkout("different-id", endedAt: firstDay))])
        let svc = service(store: store, source: source, workouts: workouts)

        let state = try await svc.runOnce()
        #expect(state.completedAt != nil)
        #expect(await store.keptUnchanged == ["broken", "someone-else"])
        #expect(await store.removed == ["gone"])
        #expect(await store.failureCodes.isEmpty)
    }

    @Test("When implausibly many counted workouts go unseen, nothing is removed and the failure is recorded")
    func massRemovalIsRefused() async throws {
        let unseen = (1...12).map { "w\($0)" }
        let store = FakeLiftHistoryImportStore(unconfirmed: unseen, workoutsCounted: 20)
        let source = ScriptedPageSource()
        await source.set(1, [.success(HevyPage(page: 1, pageCount: 1, items: [hevyWorkout("h1", endedAt: firstDay)]))])
        let workouts = ScriptedWorkoutSource()
        let svc = service(store: store, source: source, workouts: workouts)

        let state = try await svc.runOnce()
        #expect(await workouts.calls.isEmpty)
        #expect(await store.removed.isEmpty)
        #expect(state.scanCompletedAt != nil, "the scan ends so the next weekly one can look again")
        #expect(await store.failureCodes == ["implausible_removals"])
    }

    @Test("run() backs off by the retry interval, not the page pause, when a due scan has no cutoff")
    func runBacksOffWithoutACutoff() async throws {
        let store = FakeLiftHistoryImportStore(cutoff: nil, completedAt: firstDay, scansCompleted: 1)
        let source = ScriptedPageSource()
        let recorder = SleepRecorder()
        let svc = service(
            store: store, source: source,
            constants: LiftHistoryImportConstants(
                pageSize: 10, pagePause: .seconds(0), retryInterval: .seconds(900),
                idleInterval: .seconds(0), rescanInterval: .seconds(7 * 86_400), maximumPagesPerPass: 60
            ),
            sleep: { try await recorder.sleep($0) }
        )

        let task = Task { try await svc.run() }
        for _ in 0..<1_500 {
            if await recorder.calls.count >= 1 { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(await recorder.calls.first == .seconds(900))
        task.cancel()
        try await task.value
    }

    @Test("A rate limit while confirming is recorded, and the next pass resumes confirming without re-reading pages")
    func rateLimitWhileConfirming() async throws {
        let store = FakeLiftHistoryImportStore(unconfirmed: ["a", "b"])
        let source = ScriptedPageSource()
        await source.set(1, [.success(HevyPage(page: 1, pageCount: 1, items: [hevyWorkout("h1", endedAt: firstDay)]))])
        let workouts = ScriptedWorkoutSource()
        await workouts.set("a", [.failure(.rateLimited(retryAfter: 30)), .success(hevyWorkout("a", endedAt: firstDay))])
        await workouts.set("b", [.success(hevyWorkout("b", endedAt: firstDay))])
        let svc = service(store: store, source: source, workouts: workouts)

        await #expect(throws: (any Error).self) {
            try await svc.runOnce()
        }
        #expect(await store.failureCodes.last == "rate_limited")
        #expect(await store.current.completedAt == nil)

        let state = try await svc.runOnce()
        #expect(state.completedAt != nil)
        #expect(await store.confirmed == ["a", "b"])
        #expect(await source.pageCalls == [1])
    }

    @Test("Confirming shares the pass's request budget with paging")
    func confirmingSharesTheBudget() async throws {
        let store = FakeLiftHistoryImportStore(unconfirmed: ["a", "b", "c"])
        let source = ScriptedPageSource()
        await source.set(1, [.success(HevyPage(page: 1, pageCount: 1, items: [hevyWorkout("h1", endedAt: firstDay)]))])
        let workouts = ScriptedWorkoutSource()
        for id in ["a", "b", "c"] {
            await workouts.set(id, [.success(hevyWorkout(id, endedAt: firstDay))])
        }
        let svc = service(
            store: store, source: source, workouts: workouts,
            constants: LiftHistoryImportConstants(
                pageSize: 10, pagePause: .seconds(0), retryInterval: .seconds(0),
                idleInterval: .seconds(0), rescanInterval: .seconds(7 * 86_400), maximumPagesPerPass: 2
            )
        )

        var state = try await svc.runOnce()
        #expect(state.completedAt == nil)
        #expect(await workouts.calls == ["a"])

        state = try await svc.runOnce()
        #expect(state.completedAt != nil)
        #expect(await workouts.calls == ["a", "b", "c"])
    }

    @Test("An empty account completes immediately")
    func emptyAccountCompletes() async throws {
        let store = FakeLiftHistoryImportStore()
        let source = ScriptedPageSource()
        await source.set(1, [.success(HevyPage(page: 1, pageCount: 0, items: []))])
        let svc = service(store: store, source: source)

        let state = try await svc.runOnce()
        #expect(state.completedAt != nil)
    }

    @Test("run() stays alive after completion and exits only on cancellation")
    func runStaysAliveAfterCompletion() async throws {
        let store = FakeLiftHistoryImportStore()
        let source = ScriptedPageSource()
        await source.set(1, [.success(HevyPage(page: 1, pageCount: 0, items: []))])
        let recorder = SleepRecorder()
        let svc = service(store: store, source: source, sleep: { try await recorder.sleep($0) })

        let task = Task { try await svc.run() }

        // The pass completes almost immediately, then run() idles: the
        // second idle sleep (recorded here) is where it should now be
        // suspended. Reaching it is proof the task has not returned.
        var observedSecondSleep = false
        for _ in 0..<1_500 {
            if await recorder.calls.count >= 2 { observedSecondSleep = true; break }
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(observedSecondSleep)

        task.cancel()
        try await task.value // must return (not hang, not throw) once cancelled
    }
}
