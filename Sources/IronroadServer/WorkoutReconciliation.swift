import Foundation
import HevyKit
import IronroadCore
import Logging
import ServiceLifecycle

/// Every tunable the reconciliation pass uses. Nothing here is inlined at a
/// call site — the spec's "no number without a name" rule applies to a
/// detection pass exactly as it does to scoring.
public struct ReconciliationConstants: Sendable, Equatable {
    /// Hevy's own cap on `/v1/workouts/events`, matching every other list
    /// endpoint except exercise templates.
    public var pageSize: Int
    /// A pass reads at most this many pages before yielding, so one very
    /// long backlog cannot hold the service loop open indefinitely. When a
    /// pass is stopped by this cap the cursor is held rather than advanced —
    /// see `WorkoutReconciliationService.runOnePass` — so the unread pages
    /// are never skipped. 200 pages at Hevy's 10-per-page cap is 2,000
    /// events, far above any real single-user backlog; the cap exists to
    /// bound one pass's runtime, not to be reached in practice.
    public var maximumPagesPerPass: Int
    /// How far back the very first pass — no cursor row yet — looks.
    /// **Assumption**, per the plan: the feed is a fallback, not a
    /// heartbeat, so a month is generous rather than exact.
    public var initialLookbackSeconds: TimeInterval
    /// Subtracted from the latest timestamp a pass observes before the
    /// cursor is advanced, so ordinary clock skew between this process and
    /// Hevy cannot lose an event at the boundary. The UNIQUE constraint on
    /// `workout_revision` absorbs the resulting overlap.
    public var cursorOverlapSeconds: TimeInterval
    /// The largest number of revisions `GET /reconciliation` returns.
    public var maximumRevisionsListed: Int

    public init(
        pageSize: Int = 10,
        maximumPagesPerPass: Int = 200,
        initialLookbackSeconds: TimeInterval = 30 * 24 * 60 * 60,
        cursorOverlapSeconds: TimeInterval = 60,
        maximumRevisionsListed: Int = 200
    ) {
        precondition(pageSize > 0, "Reconciliation page size must be positive.")
        precondition(maximumPagesPerPass > 0, "Reconciliation page cap must be positive.")
        precondition(
            initialLookbackSeconds.isFinite && initialLookbackSeconds > 0,
            "Reconciliation initial lookback must be finite and positive."
        )
        precondition(
            cursorOverlapSeconds.isFinite && cursorOverlapSeconds >= 0,
            "Reconciliation cursor overlap must be finite and non-negative."
        )
        precondition(maximumRevisionsListed > 0, "Reconciliation listing bound must be positive.")
        self.pageSize = pageSize
        self.maximumPagesPerPass = maximumPagesPerPass
        self.initialLookbackSeconds = initialLookbackSeconds
        self.cursorOverlapSeconds = cursorOverlapSeconds
        self.maximumRevisionsListed = maximumRevisionsListed
    }

    public static let `default` = ReconciliationConstants()
}

/// The three kinds of drift Decision 2 defines. Matches the `workout_revision`
/// migration's `CHECK (kind IN (...))` exactly — the store and the fold must
/// never drift from each other on the set of legal values.
public enum WorkoutRevisionKind: String, Sendable, Equatable, Codable, CaseIterable {
    /// Hevy reports the workout changed after Ironroad scored it.
    case edited
    /// Hevy reports the workout was deleted after Ironroad scored it.
    case deleted
    /// Hevy has a workout Ironroad never heard of at all — a missed webhook.
    case unscored
}

/// One append-only drift row, before it is written. `observedAt` is not here:
/// it is stamped once, for the whole pass, by `ReconciliationStore.record`.
public struct WorkoutRevision: Sendable, Equatable {
    public let workoutID: String
    public let kind: WorkoutRevisionKind
    /// Hevy's `updated_at` (for `.edited`/`.unscored`) or `deleted_at` (for
    /// `.deleted`), when Hevy sent one and it parsed. Nil for `.unscored`
    /// when Hevy's `updated_at` did not parse, and nil for a `.deleted`
    /// revision whose event carried no `deleted_at` at all — both are
    /// routine, not just an unparseable value.
    public let hevyUpdatedAt: Date?
    /// The moment Ironroad scored this workout — `ingest.since` for the id,
    /// falling back to `xp_award.occurred_at` — or nil for `.unscored`,
    /// which by definition has no scoring moment.
    public let scoredAt: Date?

    public init(
        workoutID: String,
        kind: WorkoutRevisionKind,
        hevyUpdatedAt: Date?,
        scoredAt: Date?
    ) {
        self.workoutID = workoutID
        self.kind = kind
        self.hevyUpdatedAt = hevyUpdatedAt
        self.scoredAt = scoredAt
    }
}

/// What the reconciliation pass knows about a workout id before it decides
/// what an event about it means. Computed once per pass, for every workout id
/// the pass's events mention, so the fold below never queries storage itself.
public enum ScoringFact: Sendable, Equatable {
    /// Ironroad scored this workout. `at` is `ingest.since` for the id, or
    /// `xp_award.occurred_at` when the ingest row is missing.
    case scored(at: Date)
    /// Ironroad has claimed this workout (`ingest` row present, `failed` or
    /// `inFlight`) but has not scored it yet — the retry service's business.
    case inFlight
    /// Hevy's own copy of a workout logged in Ironroad. It is finished with and
    /// was paid under the other ID, so an edit or a deletion of it changes nothing.
    case repeatOfLogged
    /// Finished while Hevy was switched off, and never brought in.
    case leftOut
    /// Ironroad has never heard of this workout at all.
    case unknown
}

/// The persistence seam Decision 3/4/5 need. Concrete storage
/// (`SQLiteReconciliationStore`) lives in `IronroadPersistence`, which may
/// depend on this protocol but never the reverse.
public protocol ReconciliationStore: Sendable {
    /// The resolved user's cursor, or nil before its first pass.
    func cursor(for user: UserID) async throws -> ReconciliationCursor?

    /// What is already known about each id, for exactly the ids one pass's
    /// events mention. An id absent from the events this pass read is never
    /// queried, so a huge account history costs nothing here.
    func scoringFacts(workoutIDs: [String], for user: UserID) async throws -> [String: ScoringFact]

    /// Appends every revision one pass classified. The migration's UNIQUE
    /// constraint makes a repeat a no-op, so a pass that re-observes an
    /// already-recorded edit (the cursor's overlap window, or a retried
    /// pass after a failure) writes nothing new for it.
    func record(_ revisions: [WorkoutRevision], observedAt: Date, for user: UserID) async throws

    /// Durable edits/deletions not yet committed by the causal writer. The
    /// feed cursor may advance independently because these intents survive.
    func pendingApplications(limit: Int, for user: UserID) async throws -> [PendingWorkoutRevision]

    /// Persists how far a completed pass read. Never called after a pass
    /// that ended on a Hevy error.
    func advanceCursor(to since: Date, lastPassAt: Date, for user: UserID) async throws

    /// `GET /reconciliation`'s full read side: newest first, bounded by
    /// `ReconciliationConstants.maximumRevisionsListed`, each row joined
    /// with the workout's title and standing XP where they exist.
    func list(for user: UserID) async throws -> ReconciliationPayload
}

public struct PendingWorkoutRevision: Sendable, Equatable {
    public let revisionID: Int64
    public let workoutID: String
    public let kind: WorkoutRevisionKind
    public var causeKey: String { "hevy-revision:\(revisionID)" }

    public init(revisionID: Int64, workoutID: String, kind: WorkoutRevisionKind) {
        self.revisionID = revisionID
        self.workoutID = workoutID
        self.kind = kind
    }
}

public extension ReconciliationStore {
    func pendingApplications(limit: Int, for user: UserID) async throws -> [PendingWorkoutRevision] { [] }
}

/// A user's reconciliation progress. `since` is the next pass's starting
/// point; `lastPassAt` is when that pass finished, for operators to see a
/// stalled service.
public struct ReconciliationCursor: Sendable, Equatable {
    public let since: Date
    public let lastPassAt: Date

    public init(since: Date, lastPassAt: Date) {
        self.since = since
        self.lastPassAt = lastPassAt
    }
}

/// One row of `GET /reconciliation`'s response.
public struct ReconciliationRevisionPayload: Codable, Sendable, Equatable {
    public let workoutID: String
    public let kind: WorkoutRevisionKind
    public let hevyUpdatedAt: Date?
    public let scoredAt: Date?
    public let observedAt: Date
    /// Nil for `.unscored`, where Ironroad has never stored a title.
    public let title: String?
    /// The sum of this workout's `earned` `xp_event` rows — the figure that
    /// still stands, since this workstream changes no XP. Zero for
    /// `.unscored`.
    public let standingXP: Double

    public init(
        workoutID: String,
        kind: WorkoutRevisionKind,
        hevyUpdatedAt: Date?,
        scoredAt: Date?,
        observedAt: Date,
        title: String?,
        standingXP: Double
    ) {
        self.workoutID = workoutID
        self.kind = kind
        self.hevyUpdatedAt = hevyUpdatedAt
        self.scoredAt = scoredAt
        self.observedAt = observedAt
        self.title = title
        self.standingXP = standingXP
    }
}

/// `GET /reconciliation`'s full response body.
public struct ReconciliationPayload: Codable, Sendable, Equatable {
    /// Nil before the resolved user's first pass has ever completed.
    public let lastPassAt: Date?
    /// Nil before the resolved user's first pass has ever completed.
    public let since: Date?
    public let revisions: [ReconciliationRevisionPayload]

    public init(lastPassAt: Date?, since: Date?, revisions: [ReconciliationRevisionPayload]) {
        self.lastPassAt = lastPassAt
        self.since = since
        self.revisions = revisions
    }
}

/// The pass as a pure fold: every branch of Decision 2, with no storage, no
/// clock and no I/O, so every branch is a table test with hand-built events
/// and facts. `WorkoutReconciliationService` is the only caller.
public enum ReconciliationPass {
    /// Reasons events did not become a revision, keyed for the tick's log
    /// summary. Never authoritative storage — only `record`'s rows are.
    public enum SkipReason {
        /// `.updated` for a workout already scored, whose `updated_at` is at
        /// or before the scoring moment: the update that fired the webhook,
        /// not a later edit.
        public static let priorEdit = "skipped_prior_edit"
        /// `.updated` for a workout already scored, whose `updated_at` Hevy
        /// sent but this pass could not parse — never mistaken for "not
        /// later than scoring".
        public static let missingHevyUpdatedAt = "missing_hevy_updated_at"
        /// `.updated` or `.deleted` for a workout the ingest ledger has
        /// claimed but not yet scored — the retry service's business.
        public static let inFlight = "skipped_in_flight"
        /// `.updated` or `.deleted` for Hevy's copy of a workout logged here.
        public static let repeatOfLogged = "skipped_repeat_of_logged"
        /// Any event of a workout that finished while Hevy was switched off.
        public static let leftOut = "skipped_left_out"
        /// Something done in Hevy while it was switched off here.
        public static let hevyOff = "skipped_hevy_off"
        /// `.deleted` for an id Ironroad has never scored.
        public static let unknownDeletion = "skipped_unknown_deletion"
        /// `.updated` whose workout carried no id at all.
        public static let missingWorkoutID = "missing_workout_id"
        /// `.unknown(type:)` — counted, never recorded, per Decision 2.
        public static func unknownEventType(_ type: String) -> String { "unknown_event_type:\(type)" }
    }

    public static func classify(
        events: [HevyWorkoutEvent],
        facts: [String: ScoringFact],
        hevy: HevySwitch = HevySwitch()
    ) -> (revisions: [WorkoutRevision], skipped: [String: Int]) {
        var revisions: [WorkoutRevision] = []
        var skipped: [String: Int] = [:]

        func skip(_ reason: String) {
            skipped[reason, default: 0] += 1
        }
        // Not kept to be applied later: what is in the Log stays as it was. An
        // event with no date is judged by how Hevy stands now. A workout that has
        // not been scored is judged by when it finished, as the scorer judges it:
        // one from before counts even if Hevy only sends it afterwards.
        func passesOver(_ workoutID: String, _ changedAt: Date?, finishedAt: Date? = nil) -> Bool {
            if facts[workoutID] == .leftOut {
                skip(SkipReason.leftOut)
                return true
            }
            let isNew = facts[workoutID] ?? .unknown == .unknown
            guard !((isNew ? finishedAt ?? changedAt : changedAt).map(hevy.wasOn(at:)) ?? hevy.isOn) else { return false }
            skip(SkipReason.hevyOff)
            return true
        }

        for event in events {
            switch event {
            case .updated(let workout):
                guard let workoutID = workout.id else {
                    skip(SkipReason.missingWorkoutID)
                    continue
                }
                guard !passesOver(workoutID, HevyTimestamp.parse(workout.updatedAt), finishedAt: workout.endDate) else { continue }
                switch facts[workoutID] ?? .unknown {
                case .scored(let scoredAt):
                    guard let hevyUpdatedAt = HevyTimestamp.parse(workout.updatedAt) else {
                        skip(SkipReason.missingHevyUpdatedAt)
                        continue
                    }
                    guard hevyUpdatedAt > scoredAt else {
                        skip(SkipReason.priorEdit)
                        continue
                    }
                    revisions.append(WorkoutRevision(
                        workoutID: workoutID,
                        kind: .edited,
                        hevyUpdatedAt: hevyUpdatedAt,
                        scoredAt: scoredAt
                    ))
                case .inFlight:
                    skip(SkipReason.inFlight)
                case .repeatOfLogged:
                    skip(SkipReason.repeatOfLogged)
                case .leftOut:
                    skip(SkipReason.leftOut)
                case .unknown:
                    revisions.append(WorkoutRevision(
                        workoutID: workoutID,
                        kind: .unscored,
                        hevyUpdatedAt: HevyTimestamp.parse(workout.updatedAt),
                        scoredAt: nil
                    ))
                }

            case .deleted(let id, let deletedAt):
                guard !passesOver(id, HevyTimestamp.parse(deletedAt)) else { continue }
                switch facts[id] ?? .unknown {
                case .scored(let scoredAt):
                    revisions.append(WorkoutRevision(
                        workoutID: id,
                        kind: .deleted,
                        hevyUpdatedAt: HevyTimestamp.parse(deletedAt),
                        scoredAt: scoredAt
                    ))
                case .inFlight:
                    skip(SkipReason.inFlight)
                case .repeatOfLogged:
                    skip(SkipReason.repeatOfLogged)
                case .leftOut:
                    skip(SkipReason.leftOut)
                case .unknown:
                    skip(SkipReason.unknownDeletion)
                }

            case .unknown(let type):
                skip(SkipReason.unknownEventType(type))
            }
        }

        return (revisions, skipped)
    }
}

/// Periodically reads `/v1/workouts/events` and records drift, in
/// `SkillDecayService`'s style: injected `now`/`sleep`, a pure fold doing the
/// actual classification, and a store that is the only thing that can fail
/// without stopping the server. Scoped to one account, resolved once at
/// composition time — the same seam `SkillDecayService` uses, and for the
/// same reason: nothing behind `ReconciliationStore` is written or read for
/// more than one user per call.
public struct WorkoutReconciliationService: Service {
    public typealias ApplyRevision = @Sendable (PendingWorkoutRevision, Date) async throws -> Void
    public typealias FetchEvents = @Sendable (
        _ since: Date,
        _ page: Int,
        _ pageSize: Int
    ) async throws -> HevyPage<HevyWorkoutEvent>
    typealias Clock = @Sendable () -> Date
    typealias Sleep = @Sendable (Duration) async throws -> Void

    private let store: any ReconciliationStore
    private let user: UserID
    private let fetchEvents: FetchEvents
    private let applyRevision: ApplyRevision?
    private let interval: Duration
    private let constants: ReconciliationConstants
    private let now: Clock
    private let sleep: Sleep
    private let meter: UsageMeter?
    private let hevy: @Sendable () async throws -> HevySwitch
    private let logger: Logger

    public init(
        store: any ReconciliationStore,
        user: UserID,
        fetchEvents: @escaping FetchEvents,
        applyRevision: ApplyRevision? = nil,
        interval: Duration,
        constants: ReconciliationConstants = .default,
        now: @escaping @Sendable () -> Date = Date.init,
        meter: UsageMeter? = nil,
        hevy: @escaping @Sendable () async throws -> HevySwitch = { HevySwitch() },
        logger: Logger = Logger(label: "ironroad.reconciliation")
    ) {
        self.init(
            store: store,
            user: user,
            fetchEvents: fetchEvents,
            applyRevision: applyRevision,
            interval: interval,
            constants: constants,
            now: now,
            sleep: { try await Task.sleep(for: $0) },
            meter: meter,
            hevy: hevy,
            logger: logger
        )
    }

    /// Injectable seams keep the cadence and Hevy's responses deterministic
    /// under test, exactly as `SkillDecayService` and
    /// `FailedWorkoutRetryService` do.
    init(
        store: any ReconciliationStore,
        user: UserID,
        fetchEvents: @escaping FetchEvents,
        applyRevision: ApplyRevision? = nil,
        interval: Duration,
        constants: ReconciliationConstants = .default,
        now: @escaping Clock,
        sleep: @escaping Sleep,
        meter: UsageMeter? = nil,
        hevy: @escaping @Sendable () async throws -> HevySwitch = { HevySwitch() },
        logger: Logger = Logger(label: "ironroad.reconciliation")
    ) {
        precondition(interval > .zero, "Workout reconciliation interval must be positive.")
        self.store = store
        self.user = user
        self.fetchEvents = fetchEvents
        self.applyRevision = applyRevision
        self.interval = interval
        self.constants = constants
        self.now = now
        self.sleep = sleep
        self.meter = meter
        self.hevy = hevy
        self.logger = logger
    }

    /// One pass runs immediately at process start — the feed is a fallback
    /// an operator reaches for after suspecting drift, not a heartbeat that
    /// can afford to wait a full interval before its first look — then every
    /// `interval` after that.
    public func run() async throws {
        do {
            try await cancelWhenGracefulShutdown {
                while true {
                    try Task.checkCancellation()
                    await meter.job(for: user) { await runOnePass() }
                    try await sleep(interval)
                }
            }
        } catch is CancellationError {
            // Normal task cancellation and graceful shutdown end the service.
        }
    }

    func runOnePass() async {
        let instant = now()
        // Previously recorded work is retried even when this feed request
        // fails or its cursor has moved past the original source event.
        let attempted = await applyPending(at: instant, excluding: [])

        let cursor: ReconciliationCursor?
        do {
            cursor = try await store.cursor(for: user)
        } catch {
            logger.error("Could not read the reconciliation cursor", metadata: [
                "error": .string(String(describing: error))
            ])
            return
        }
        let since = cursor?.since ?? instant.addingTimeInterval(-constants.initialLookbackSeconds)

        var events: [HevyWorkoutEvent] = []
        let exhausted: Bool
        do {
            var page = 1
            var pageCount = 1
            var pagesRead = 0
            repeat {
                let result = try await fetchEvents(since, page, constants.pageSize)
                events.append(contentsOf: result.items)
                pageCount = result.pageCount
                pagesRead += 1
                page += 1
            } while page <= pageCount && pagesRead < constants.maximumPagesPerPass
            // `page > pageCount` means the loop ended because the feed ran
            // out, not because the cap was hit — see the cursor rule below.
            exhausted = page > pageCount
        } catch is CancellationError {
            return
        } catch {
            // A Hevy error must not stop the service and must not move the
            // cursor: the next tick retries the same window.
            logger.warning("Workout reconciliation pass ended on a Hevy error", metadata: [
                "error": .string(String(describing: error))
            ])
            return
        }

        let latestSeen: Date? = events.reduce(into: Date?.none) { (latest: inout Date?, event: HevyWorkoutEvent) in
            let eventDate: Date?
            switch event {
            case .updated(let workout): eventDate = HevyTimestamp.parse(workout.updatedAt)
            case .deleted(_, let deletedAt): eventDate = HevyTimestamp.parse(deletedAt)
            case .unknown: eventDate = nil
            }
            guard let eventDate else { return }
            if let current = latest {
                if eventDate > current { latest = eventDate }
            } else {
                latest = eventDate
            }
        }

        let workoutIDs = Set(events.compactMap { event -> String? in
            switch event {
            case .updated(let workout): return workout.id
            case .deleted(let id, _): return id
            case .unknown: return nil
            }
        })

        do {
            let facts = try await store.scoringFacts(workoutIDs: Array(workoutIDs), for: user)
            let (revisions, skipped) = try await ReconciliationPass.classify(events: events, facts: facts, hevy: hevy())
            if !revisions.isEmpty {
                try await store.record(revisions, observedAt: instant, for: user)
            }
            _ = await applyPending(at: instant, excluding: attempted)

            if exhausted {
                // Ordering-independent: the feed's own order is never
                // established (see HANDOVER's Hevy section), so the cursor
                // never assumes oldest-first. A far-future Hevy timestamp
                // cannot jump the cursor past `instant`; when nothing parsed
                // (or nothing was seen at all), `latestSeen` is nil and the
                // pass falls back to `instant`.
                let newSince = min(latestSeen ?? instant, instant)
                    .addingTimeInterval(-constants.cursorOverlapSeconds)
                try await store.advanceCursor(to: newSince, lastPassAt: instant, for: user)
            } else {
                // Stopped by `maximumPagesPerPass` with pages still unread.
                // Advancing here — to any timestamp seen in what was read —
                // would skip whatever lies on the unread pages forever, since
                // the next pass starts from wherever the cursor lands. Hold
                // it exactly where it was; the next pass re-reads the same
                // window and makes further progress.
                logger.warning(
                    "Workout reconciliation backlog exceeds the page cap; holding the cursor",
                    metadata: [
                        "maximumPagesPerPass": .stringConvertible(constants.maximumPagesPerPass)
                    ]
                )
            }

            if !revisions.isEmpty || !skipped.isEmpty {
                logger.info("Workout reconciliation pass complete", metadata: [
                    "recorded": .stringConvertible(revisions.count),
                    "skipped": .string(
                        skipped
                            .sorted { $0.key < $1.key }
                            .map { "\($0.key)=\($0.value)" }
                            .joined(separator: ",")
                    )
                ])
            }
        } catch is CancellationError {
            return
        } catch {
            // A ledger fault must not terminate the HTTP receiver. The
            // cursor is left untouched, so the next tick re-reads the same
            // window rather than silently losing it.
            logger.error("Could not record workout reconciliation results", metadata: [
                "error": .string(String(describing: error))
            ])
        }
    }

    private func applyPending(at instant: Date, excluding: Set<Int64>) async -> Set<Int64> {
        guard let applyRevision else { return excluding }
        var attempted = excluding
        do {
            let revisions = try await store.pendingApplications(limit: constants.maximumRevisionsListed, for: user)
            for revision in revisions where !attempted.contains(revision.revisionID) {
                guard !Task.isCancelled else { return attempted }
                attempted.insert(revision.revisionID)
                do {
                    try await applyRevision(revision, instant)
                } catch is CancellationError {
                    return attempted
                } catch {
                    logger.warning("Recorded workout revision remains pending", metadata: [
                        "workoutID": .string(revision.workoutID),
                        "revisionID": .stringConvertible(revision.revisionID),
                        "error": .string(String(describing: error))
                    ])
                }
            }
        } catch {
            logger.error("Could not read pending workout revisions", metadata: ["error": .string(String(describing: error))])
        }
        return attempted
    }
}
