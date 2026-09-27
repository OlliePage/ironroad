import Foundation
import HevyKit
import IronroadCore
import Logging
import ServiceLifecycle

/// Every number the counting-only history importer uses.
public struct LiftHistoryImportConstants: Sendable, Equatable {
    /// The Hevy API's maximum page size.
    public let pageSize: Int
    /// Between pages within a pass: 27 pages (the owner's history) at 2s
    /// each is about a minute, gentle on the account's rate limit.
    public let pagePause: Duration
    /// After a failure, or while waiting for a cutoff to exist.
    public let retryInterval: Duration
    /// Once the history is complete: there is nothing left to import.
    public let idleInterval: Duration
    public let maximumPagesPerPass: Int

    public init(
        pageSize: Int = 10,
        pagePause: Duration = .seconds(2),
        retryInterval: Duration = .seconds(15 * 60),
        idleInterval: Duration = .seconds(24 * 60 * 60),
        maximumPagesPerPass: Int = 60
    ) {
        self.pageSize = pageSize
        self.pagePause = pagePause
        self.retryInterval = retryInterval
        self.idleInterval = idleInterval
        self.maximumPagesPerPass = maximumPagesPerPass
    }

    public static let `default` = Self()
}

/// Pages through a Hevy account's full workout history once, copying every
/// workout older than the cutoff for counting only (plan 2026-09-27,
/// decisions D6, D10, D11). Resumable and idempotent: a rate limit, a 5xx, or
/// the account gaining or losing a workout mid-scan all leave the importer
/// able to continue or safely restart, because `LiftHistoryImportStore`
/// upserts every workout it accepts.
public actor LiftHistoryImportService: Service {
    typealias Sleep = @Sendable (Duration) async throws -> Void

    private let store: any LiftHistoryImportStore
    private let user: UserID
    private let fetchPage: WorkoutImportService.FetchPage
    private let constants: LiftHistoryImportConstants
    private let now: @Sendable () -> Date
    private let sleep: Sleep
    private let logger: Logger

    public init(
        store: any LiftHistoryImportStore,
        user: UserID,
        fetchPage: @escaping WorkoutImportService.FetchPage,
        constants: LiftHistoryImportConstants = .default,
        now: @escaping @Sendable () -> Date = Date.init,
        logger: Logger = Logger(label: "ironroad.lift-history")
    ) {
        self.init(
            store: store, user: user, fetchPage: fetchPage, constants: constants,
            now: now, sleep: { try await Task.sleep(for: $0) }, logger: logger
        )
    }

    init(
        store: any LiftHistoryImportStore,
        user: UserID,
        fetchPage: @escaping WorkoutImportService.FetchPage,
        constants: LiftHistoryImportConstants = .default,
        now: @escaping @Sendable () -> Date = Date.init,
        sleep: @escaping Sleep,
        logger: Logger = Logger(label: "ironroad.lift-history")
    ) {
        self.store = store
        self.user = user
        self.fetchPage = fetchPage
        self.constants = constants
        self.now = now
        self.sleep = sleep
        self.logger = logger
    }

    @discardableResult
    public func runOnce() async throws -> LiftHistoryImportState {
        try await performPass().state
    }

    /// Never returns while not cancelled (Review Focus 1): once the history
    /// is complete there is nothing left for `run()` to do but idle, and a
    /// `Service`'s `run()` returning ends the whole `ServiceGroup`.
    public func run() async throws {
        do {
            try await cancelWhenGracefulShutdown {
                while true {
                    try Task.checkCancellation()
                    var hitBudget = false
                    var failed = false
                    do {
                        let pass = try await self.performPass()
                        hitBudget = pass.hitBudget
                        if pass.state.completedAt != nil {
                            try await self.sleep(self.constants.idleInterval)
                            continue
                        }
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        self.logger.warning("Lift history import will retry")
                        failed = true
                    }
                    if failed {
                        try await self.sleep(self.constants.retryInterval)
                    } else if hitBudget {
                        try await self.sleep(self.constants.pagePause)
                    } else {
                        try await self.sleep(self.constants.retryInterval)
                    }
                }
            }
        } catch is CancellationError {
            // Graceful shutdown owns exit; nothing further to release.
        }
    }

    private func performPass() async throws -> (state: LiftHistoryImportState, hitBudget: Bool) {
        var state = try await store.state(for: user)
        guard state.completedAt == nil else { return (state, false) }
        guard let cutoff = try await store.cutoff(for: user) else { return (state, false) }

        var iterations = 0
        while iterations < constants.maximumPagesPerPass {
            iterations += 1
            try Task.checkCancellation()
            let requestedPage = state.nextPage

            let response: HevyPage<HevyWorkout>
            do {
                response = try await fetchPage(requestedPage, constants.pageSize)
            } catch {
                try await recordFailure(for: error)
                throw error
            }

            guard response.page == requestedPage, response.page > 0, response.pageCount >= 0,
                  response.items.count <= constants.pageSize,
                  response.items.isEmpty || response.page <= response.pageCount else {
                let error = WorkoutImportError.invalidSourcePage
                try await recordFailure(for: error)
                throw error
            }

            if let existingPageCount = state.pageCount, response.pageCount != existingPageCount {
                try await store.restartScan(for: user)
                state = try await store.state(for: user)
                continue
            }

            if response.items.isEmpty {
                try await store.complete(at: now(), for: user)
                state = try await store.state(for: user)
                return (state, false)
            }

            let historical: [HistoricalWorkout]
            do {
                historical = try response.items.map(HistoricalWorkout.init)
            } catch {
                try await recordFailure(for: error)
                throw error
            }

            // `HistoricalWorkout.init(_:)` silently drops a set whose reps,
            // weight or index falls outside a sane bound (review fix ahead
            // of merge, 27 Sep 2026); this is the one place with enough
            // context — the raw page — to log that it happened.
            let rawSetCount = response.items.reduce(0) { total, workout in
                total + (workout.exercises ?? []).reduce(0) { $0 + ($1.sets?.count ?? 0) }
            }
            let keptSetCount = historical.reduce(0) { total, workout in
                total + workout.exercises.reduce(0) { $0 + $1.sets.count }
            }
            if keptSetCount < rawSetCount {
                logger.warning("Lift history import skipped sets with insane values", metadata: [
                    "page": .stringConvertible(requestedPage),
                    "skippedSets": .stringConvertible(rawSetCount - keptSetCount)
                ])
            }

            do {
                state = try await store.acceptPage(
                    historical, page: requestedPage, pageCount: response.pageCount,
                    cutoff: cutoff, at: now(), for: user
                )
            } catch {
                try await recordFailure(for: error)
                throw error
            }

            if requestedPage >= response.pageCount {
                try await store.complete(at: now(), for: user)
                state = try await store.state(for: user)
                return (state, false)
            }

            try await sleep(constants.pagePause)
        }
        return (state, true)
    }

    private func recordFailure(for error: any Error) async throws {
        let code: String
        switch error {
        case HevyError.rateLimited: code = "rate_limited"
        case HevyError.unauthorised: code = "unauthorised"
        case WorkoutImportError.invalidSourcePage, WorkoutImportError.invalidWorkout, HevyError.decodingFailed:
            code = "invalid_source_response"
        default: code = "source_unavailable"
        }
        try await store.recordFailure(code, at: now(), for: user)
    }
}
