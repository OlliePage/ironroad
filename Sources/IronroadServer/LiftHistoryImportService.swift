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
    /// The longest `run()` sleeps between looks while waiting for the next
    /// re-scan to fall due.
    public let idleInterval: Duration
    /// How long a confirmed history stands before the next full scan looks
    /// for workouts deleted or edited in Hevy since. A week of about 27 page
    /// reads is nothing against the account's rate limit, and an old workout
    /// deleted in Hevy counting for a few more days misleads nobody.
    public let rescanInterval: Duration
    /// Hevy requests one pass may make, pages and single-workout
    /// confirmations together.
    public let maximumPagesPerPass: Int

    public init(
        pageSize: Int = 10,
        pagePause: Duration = .seconds(2),
        retryInterval: Duration = .seconds(15 * 60),
        idleInterval: Duration = .seconds(24 * 60 * 60),
        rescanInterval: Duration = .seconds(7 * 24 * 60 * 60),
        maximumPagesPerPass: Int = 60
    ) {
        self.pageSize = pageSize
        self.pagePause = pagePause
        self.retryInterval = retryInterval
        self.idleInterval = idleInterval
        self.rescanInterval = rescanInterval
        self.maximumPagesPerPass = maximumPagesPerPass
    }

    public static let `default` = Self()
}

/// Pages through a Hevy account's full workout history, copying every
/// workout older than the cutoff for counting only (plan 2026-09-27,
/// decisions D6, D10, D11). Resumable and idempotent: a rate limit, a 5xx, or
/// the account gaining or losing a workout mid-scan all leave the importer
/// able to continue or safely restart, because `LiftHistoryImportStore`
/// upserts every workout it accepts.
///
/// The scan repeats (sh-skill-records-resync): once straight after the first
/// completes, to confirm it, then every `rescanInterval`. Each scan refreshes
/// every workout it reads. Offset paging can skip a workout when the account
/// changes mid-scan, so a counted workout the pages did not show is put to
/// `GET /v1/workouts/{id}` and removed only on Hevy's own 404.
public actor LiftHistoryImportService: Service {
    typealias Sleep = @Sendable (Duration) async throws -> Void

    private let store: any LiftHistoryImportStore
    private let user: UserID
    private let fetchPage: WorkoutImportService.FetchPage
    private let fetchWorkout: WorkoutImportService.FetchWorkout
    private let constants: LiftHistoryImportConstants
    private let now: @Sendable () -> Date
    private let sleep: Sleep
    private let logger: Logger

    public init(
        store: any LiftHistoryImportStore,
        user: UserID,
        fetchPage: @escaping WorkoutImportService.FetchPage,
        fetchWorkout: @escaping WorkoutImportService.FetchWorkout,
        constants: LiftHistoryImportConstants = .default,
        now: @escaping @Sendable () -> Date = Date.init,
        logger: Logger = Logger(label: "ironroad.lift-history")
    ) {
        self.init(
            store: store, user: user, fetchPage: fetchPage, fetchWorkout: fetchWorkout,
            constants: constants, now: now, sleep: { try await Task.sleep(for: $0) }, logger: logger
        )
    }

    init(
        store: any LiftHistoryImportStore,
        user: UserID,
        fetchPage: @escaping WorkoutImportService.FetchPage,
        fetchWorkout: @escaping WorkoutImportService.FetchWorkout,
        constants: LiftHistoryImportConstants = .default,
        now: @escaping @Sendable () -> Date = Date.init,
        sleep: @escaping Sleep,
        logger: Logger = Logger(label: "ironroad.lift-history")
    ) {
        self.store = store
        self.user = user
        self.fetchPage = fetchPage
        self.fetchWorkout = fetchWorkout
        self.constants = constants
        self.now = now
        self.sleep = sleep
        self.logger = logger
    }

    @discardableResult
    public func runOnce() async throws -> LiftHistoryImportState {
        try await performPass().state
    }

    /// Never returns while not cancelled (Review Focus 1): between scans
    /// there is nothing for `run()` to do but idle, and a `Service`'s `run()`
    /// returning ends the whole `ServiceGroup`.
    public func run() async throws {
        do {
            try await cancelWhenGracefulShutdown {
                while true {
                    try Task.checkCancellation()
                    let delay: Duration
                    do {
                        let pass = try await self.performPass()
                        delay = pass.hitBudget ? self.constants.pagePause : await self.idleDelay(after: pass.state)
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        self.logger.warning("Lift history import will retry")
                        delay = self.constants.retryInterval
                    }
                    try await self.sleep(delay)
                }
            }
        } catch is CancellationError {
            // Graceful shutdown owns exit; nothing further to release.
        }
    }

    /// The next scan: the confirming one at once after the first completes,
    /// then one every `rescanInterval`. Nil while a scan is running.
    private func nextScanDue(_ state: LiftHistoryImportState) -> Date? {
        guard let completed = state.scanCompletedAt else { return nil }
        guard state.scansCompleted >= 2 else { return completed }
        return completed.addingTimeInterval(Self.seconds(constants.rescanInterval))
    }

    private func idleDelay(after state: LiftHistoryImportState) -> Duration {
        // No scan finished and none ran: there is no cutoff to scan against yet.
        guard let due = nextScanDue(state) else { return constants.retryInterval }
        let wait = due.timeIntervalSince(now())
        guard wait > 0 else { return constants.pagePause }
        return min(constants.idleInterval, .seconds(wait))
    }

    private static func seconds(_ duration: Duration) -> TimeInterval {
        let parts = duration.components
        return TimeInterval(parts.seconds) + TimeInterval(parts.attoseconds) / 1e18
    }

    private func performPass() async throws -> (state: LiftHistoryImportState, hitBudget: Bool) {
        var state = try await store.state(for: user)
        guard let cutoff = try await store.cutoff(for: user) else { return (state, false) }

        if state.scanCompletedAt != nil {
            guard let due = nextScanDue(state), now() >= due else { return (state, false) }
            try await store.beginRescan(at: now(), for: user)
            state = try await store.state(for: user)
        }

        var budget = constants.maximumPagesPerPass
        pages: while !Self.pagesRead(state) {
            guard budget > 0 else { return (state, true) }
            budget -= 1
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

            if response.items.isEmpty { break pages }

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

            if requestedPage >= response.pageCount { break pages }

            try await sleep(constants.pagePause)
        }

        return try await confirmUnseen(cutoff: cutoff, budget: budget)
    }

    private static func pagesRead(_ state: LiftHistoryImportState) -> Bool {
        guard let pageCount = state.pageCount, pageCount > 0 else { return false }
        return state.nextPage > pageCount
    }

    /// Ends a scan: every counted workout the pages did not show is asked of
    /// Hevy by id, removed on a 404 and refreshed otherwise, and only then is
    /// the scan complete. Shares the pass's request budget with paging, and
    /// resumes here on the next pass once every page has been read.
    private func confirmUnseen(cutoff: Date, budget: Int) async throws -> (state: LiftHistoryImportState, hitBudget: Bool) {
        var budget = budget
        var removed = 0
        var refreshed = 0
        while true {
            let unseen = try await store.unconfirmedWorkouts(limit: max(budget, 1), for: user)
            if unseen.isEmpty { break }
            for workoutID in unseen {
                guard budget > 0 else { return (try await store.state(for: user), true) }
                budget -= 1
                try Task.checkCancellation()
                do {
                    let historical = try HistoricalWorkout(try await fetchWorkout(workoutID))
                    guard historical.workoutID == workoutID else { throw WorkoutImportError.invalidWorkout }
                    try await store.acceptConfirmed(historical, cutoff: cutoff, at: now(), for: user)
                    refreshed += 1
                } catch HevyError.workoutNotFound {
                    try await store.remove(workoutID: workoutID, for: user)
                    removed += 1
                } catch HevyError.badRequest(let status, _) where status == 404 {
                    try await store.remove(workoutID: workoutID, for: user)
                    removed += 1
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    try await recordFailure(for: error)
                    throw error
                }
                try await sleep(constants.pagePause)
            }
        }

        try await store.complete(at: now(), for: user)
        if removed > 0 || refreshed > 0 {
            logger.info("Lift history scan confirmed workouts the pages missed", metadata: [
                "removed": .stringConvertible(removed),
                "refreshed": .stringConvertible(refreshed)
            ])
        }
        return (try await store.state(for: user), false)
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
