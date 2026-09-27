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
    private(set) var failureCodes: [String] = []
    private let cutoffValue: Date?

    init(cutoff: Date? = firstDay, completedAt: Date? = nil) {
        self.cutoffValue = cutoff
        self.current = LiftHistoryImportState(completedAt: completedAt)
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
        current.completedAt = date
    }

    func restartScan(for user: UserID) async throws {
        restartCount += 1
        current.nextPage = 1
        current.pageCount = nil
    }

    func recordFailure(_ code: String, at date: Date, for user: UserID) async throws {
        failureCodes.append(code)
        current.failureCode = code
        current.lastAttemptAt = date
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
    constants: LiftHistoryImportConstants = LiftHistoryImportConstants(
        pageSize: 10, pagePause: .seconds(0), retryInterval: .seconds(0),
        idleInterval: .seconds(0), maximumPagesPerPass: 60
    ),
    sleep: @escaping @Sendable (Duration) async throws -> Void = { _ in }
) -> LiftHistoryImportService {
    LiftHistoryImportService(
        store: store, user: .owner,
        fetchPage: { page, size in try await source.fetch(page: page, size: size) },
        constants: constants, now: { firstDay }, sleep: sleep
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

    @Test("A completed import is a no-op")
    func completeIsANoOp() async throws {
        let store = FakeLiftHistoryImportStore(completedAt: firstDay)
        let source = ScriptedPageSource()
        let svc = service(store: store, source: source)

        let state = try await svc.runOnce()
        #expect(await source.pageCalls.isEmpty)
        #expect(state.completedAt == firstDay)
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
        for _ in 0..<50 {
            if await recorder.calls.count >= 2 { observedSecondSleep = true; break }
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(observedSecondSleep)

        task.cancel()
        try await task.value // must return (not hang, not throw) once cancelled
    }
}
