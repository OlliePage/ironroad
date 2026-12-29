import Foundation
import HevyKit
import IronroadCore
import Logging
import ServiceLifecycle

/// Discovers source workouts without a delivery, then hands their IDs to the
/// existing ingest boundary. All progress is durable; one actor-owned pass
/// coalesces the periodic service and the QA manual trigger.
public actor WorkoutImportService: Service {
    public typealias FetchPage = @Sendable (Int, Int) async throws -> HevyPage<HevyWorkout>
    public typealias FetchWorkout = @Sendable (String) async throws -> HevyWorkout
    public typealias Submit = @Sendable (String) async -> WebhookIngestService.Outcome
    typealias Sleep = @Sendable (Duration) async throws -> Void

    private let store: any WorkoutImportStore
    private let user: UserID
    private let fetchPage: FetchPage
    private let fetchWorkout: FetchWorkout
    private let submit: Submit
    private let constants: WorkoutImportConstants
    private let now: @Sendable () -> Date
    private let sleep: Sleep
    private let meter: UsageMeter?
    private let logger: Logger
    private var ownedPass: (id: UUID, task: Task<Void, Error>)?
    private var stopped = false

    public init(
        store: any WorkoutImportStore,
        user: UserID,
        fetchPage: @escaping FetchPage,
        fetchWorkout: @escaping FetchWorkout,
        submit: @escaping Submit,
        constants: WorkoutImportConstants = .default,
        now: @escaping @Sendable () -> Date = Date.init,
        meter: UsageMeter? = nil,
        logger: Logger = Logger(label: "ironroad.workout-import")
    ) {
        self.init(
            store: store, user: user, fetchPage: fetchPage,
            fetchWorkout: fetchWorkout, submit: submit, constants: constants,
            now: now, sleep: { try await Task.sleep(for: $0) }, meter: meter, logger: logger
        )
    }

    init(
        store: any WorkoutImportStore, user: UserID,
        fetchPage: @escaping FetchPage, fetchWorkout: @escaping FetchWorkout,
        submit: @escaping Submit, constants: WorkoutImportConstants,
        now: @escaping @Sendable () -> Date, sleep: @escaping Sleep, meter: UsageMeter? = nil,
        logger: Logger = Logger(label: "ironroad.workout-import")
    ) {
        self.store = store
        self.user = user
        self.fetchPage = fetchPage
        self.fetchWorkout = fetchWorkout
        self.submit = submit
        self.constants = constants
        self.now = now
        self.sleep = sleep
        self.meter = meter
        self.logger = logger
    }

    public func runOnce() async throws {
        guard !stopped else { throw CancellationError() }
        if let ownedPass {
            return try await ownedPass.task.value
        }
        let id = UUID()
        let task = Task { try await meter.job(for: user) { try await self.performPass() } }
        ownedPass = (id, task)
        do {
            try await task.value
            if ownedPass?.id == id { ownedPass = nil }
        } catch {
            if ownedPass?.id == id { ownedPass = nil }
            throw error
        }
    }

    /// Service shutdown owns cancellation. A cancelled HTTP waiter cannot
    /// cancel a pass other callers still need.
    public func stop() {
        stopped = true
        ownedPass?.task.cancel()
    }

    public func run() async throws {
        let interval = Duration.seconds(constants.intervalSeconds)
        let soon = Duration.seconds(min(constants.firstLookPauseSeconds, constants.intervalSeconds))
        let firstLookPasses = constants.firstLookPasses
        let sleep = self.sleep
        do {
            try await cancelWhenGracefulShutdown {
                try await withTaskCancellationHandler {
                    var firstLooks = 0
                    while true {
                        try Task.checkCancellation()
                        var wait = interval
                        do {
                            try await self.runOnce()
                            if firstLooks < firstLookPasses, try await self.isStillOnFirstLook() {
                                firstLooks += 1
                                wait = soon
                            }
                        } catch is CancellationError {
                            throw CancellationError()
                        } catch {
                            // Public state carries only a stable failure code;
                            // upstream bodies and credentials never reach it.
                            self.logger.warning("Workout discovery will retry")
                        }
                        try await sleep(wait)
                    }
                } onCancel: {
                    Task { await self.stop() }
                }
            }
        } catch is CancellationError {
            stop()
        }
    }

    private func isStillOnFirstLook() async throws -> Bool {
        try await store.state(for: user).map { $0.bootstrapCompletedAt == nil } ?? false
    }

    private func checkOwnership() throws {
        try Task.checkCancellation()
        guard !stopped else { throw CancellationError() }
    }

    private func performPass() async throws {
        try checkOwnership()
        _ = try await store.connect(at: now(), for: user)
        var sourceError: (any Error)?
        do {
            try await scan()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            try checkOwnership()
            try await store.recordFailure(Self.sourceFailure(error), for: user)
            sourceError = error
        }

        // An upstream outage must not strand already durable discoveries.
        do {
            try await drainQueue()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            try checkOwnership()
            try await store.recordFailure(.handoffFailed, for: user)
            throw error
        }
        if let sourceError { throw sourceError }
    }

    private func scan() async throws {
        guard var state = try await store.state(for: user) else {
            throw WorkoutImportError.connectionMissing
        }
        var remaining = constants.maximumPagesPerPass

        if state.bootstrapReady {
            try await finishBootstrap(state)
            return
        }

        // Resume deep scans, while still checking the first page for recent
        // arrivals. This read does not contribute to the deep scan digest.
        // Reserve one page for forward progress. A deliberately tiny test or
        // operator budget must not spend every resumed pass on the head.
        if state.nextPage > 1, remaining > 1 {
            let head = try await page(1)
            remaining -= 1
            if state.nextPage > max(1, head.pageCount) {
                try checkOwnership()
                try await store.restartScan(for: user)
                state = try await store.acceptPage(
                    head.workouts, page: 1, pageCount: head.pageCount,
                    advancing: true, observedAt: now(), for: user
                )
            } else {
                state = try await store.acceptPage(
                    head.workouts, page: 1, pageCount: head.pageCount,
                    advancing: false, observedAt: now(), for: user
                )
            }
            if state.bootstrapReady {
                try await finishBootstrap(state)
                return
            }
            if state.bootstrapCompletedAt != nil, state.nextPage == 1 { return }
        }

        while remaining > 0 {
            try checkOwnership()
            let requestedPage = state.nextPage
            let response = try await page(requestedPage)
            remaining -= 1
            if requestedPage > max(1, response.pageCount) {
                // Deletions may shrink the list while a deep page is in flight.
                // Never treat that empty page as a completed history scan.
                try await store.restartScan(for: user)
                guard let restarted = try await store.state(for: user) else {
                    throw WorkoutImportError.connectionMissing
                }
                state = restarted
                continue
            }
            state = try await store.acceptPage(
                response.workouts, page: requestedPage, pageCount: response.pageCount,
                advancing: true, observedAt: now(), for: user
            )
            if state.bootstrapReady {
                try await finishBootstrap(state)
                return
            }
            if state.bootstrapCompletedAt != nil, state.nextPage == 1 { return }
            // The first completed bootstrap scan resets to page one. Use the
            // remaining budget to look for a matching second observed scan.
        }
    }

    private func page(_ number: Int) async throws -> (pageCount: Int, workouts: [DiscoveredWorkout]) {
        let result = try await fetchPage(number, constants.pageSize)
        try checkOwnership()
        guard result.page == number, result.page > 0, result.pageCount >= 0,
              result.items.count <= constants.pageSize,
              result.items.isEmpty || result.page <= result.pageCount else {
            throw WorkoutImportError.invalidSourcePage
        }
        return (result.pageCount, try result.items.map(DiscoveredWorkout.init))
    }

    private func finishBootstrap(_ state: WorkoutImportState) async throws {
        guard state.bootstrapReady, let fingerprint = state.scanFingerprint else {
            throw WorkoutImportError.invalidStoredState
        }
        if let candidate = state.candidate {
            let fresh: DiscoveredWorkout
            do {
                fresh = try DiscoveredWorkout(try await fetchWorkout(candidate.workoutID))
            } catch HevyError.workoutNotFound {
                try checkOwnership()
                try await store.restartBootstrap(for: user)
                return
            } catch HevyError.badRequest(let status, _) where status == 404 {
                try checkOwnership()
                try await store.restartBootstrap(for: user)
                return
            }
            try checkOwnership()
            guard fresh == candidate else {
                try await store.restartBootstrap(for: user)
                return
            }
        }
        try checkOwnership()
        _ = try await store.completeBootstrap(
            candidate: state.candidate, fingerprint: fingerprint, at: now(), for: user
        )
    }

    private func drainQueue() async throws {
        try checkOwnership()
        let status = try await store.status(configured: true, for: user)
        let capacity = max(0, constants.maximumSourceJobsInFlight - status.processingCount)
        guard capacity > 0 else { return }
        let discoveries = try await store.pending(limit: capacity, for: user)
        for discovery in discoveries {
            try checkOwnership()
            let outcome = await submit(discovery.workoutID)
            try checkOwnership()
            switch outcome {
            case .accepted(let id) where id == discovery.workoutID,
                 .duplicate(let id) where id == discovery.workoutID:
                try await store.markSubmitted(workoutID: discovery.workoutID, at: now(), for: user)
            default:
                throw WorkoutImportError.handoffFailed
            }
        }
    }

    private static func sourceFailure(_ error: any Error) -> WorkoutSyncPayload.FailureCode {
        switch error {
        case is DecodingError, WorkoutImportError.invalidSourcePage,
             WorkoutImportError.invalidWorkout, HevyError.decodingFailed:
            .invalidSourceResponse
        default:
            .sourceUnavailable
        }
    }
}
