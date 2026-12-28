import Foundation
import IronroadCore
import Logging

/// The signals `GET /health/report` evaluates. Raw values match each case's own
/// name, so `MonitoringSignalPayload.id` encodes verbatim.
public enum MonitoringSignalID: String, Sendable, Equatable, Codable, CaseIterable {
    case webhookSilence
    case failedIngests
    case staleInFlight
    case overdueEnergy
    case energySnapshotStale
    case energyProvisionalScores
    case reconciliationStale
    case unscoredWorkouts
    case deadLetterPushes
    case filesystemUse
    case archiveCount
}

/// Whether a signal (or the whole report) is within bounds. `Comparable` so
/// "the worst signal wins" (Decision 1) is a plain `max()` over the report's
/// signals.
public enum MonitoringSignalStatus: String, Sendable, Equatable, Codable, CaseIterable, Comparable {
    case ok
    case warn
    case critical

    private var severity: Int {
        switch self {
        case .ok: 0
        case .warn: 1
        case .critical: 2
        }
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.severity < rhs.severity
    }
}

/// The unit a signal's `value`/`warnAt`/`criticalAt` are expressed in.
public enum MonitoringUnit: String, Sendable, Equatable, Codable {
    case days
    case hours
    case percent
    case count
}

/// Every tunable `MonitoringEvaluator.evaluate` and `SQLiteMonitoringStore`
/// need, named per the spec's "no number without a name" rule exactly as
/// `ReconciliationConstants` is. Every number here is an **Assumption**
/// (the plan's Decision 1) except `filesystemUseWarnPercent` and
/// `filesystemUseCriticalPercent`, which are the runbook's own
/// (`docs/operations/production-runbook.md`, *Capacity thresholds*).
public struct MonitoringThresholds: Sendable, Equatable {
    public var webhookSilenceWarnDays: Double
    public var webhookSilenceCriticalDays: Double

    public var failedIngestsWarnCount: Int
    public var failedIngestsCriticalCount: Int

    public var staleInFlightWarnCount: Int
    public var staleInFlightCriticalCount: Int
    /// How old an `inFlight` ingest row must be before it counts as stale.
    public var staleInFlightSeconds: TimeInterval

    public var overdueEnergyWarnCount: Int
    public var overdueEnergyCriticalCount: Int
    /// How far past its `deadline_at` a pending outcome must be before it
    /// counts as overdue — the sweep should have finalised it well before
    /// this, so a genuinely overdue row means the sweep itself is stuck.
    public var overdueGraceSeconds: TimeInterval

    public var energySnapshotStaleWarnHours: Double
    /// Critical sends an email, and a week away from the iPhone must not. The
    /// cost: uploads that have silently broken are not emailed about for two weeks.
    public var energySnapshotStaleCriticalHours: Double
    /// Snapshot freshness matters only when a workout was scored in this window.
    public var energyRecentScoreWindowHours: Double
    public var energyProvisionalScoresWarnCount: Int
    /// Critical only when the readings have stopped too: none at all, or none
    /// within `energySnapshotStaleCriticalHours`.
    public var energyProvisionalScoresCriticalCount: Int
    public var energyProvisionalScoreWindowDays: Int

    /// `reconciliationStale`'s warn/critical bounds are multiples of the
    /// configured reconciliation interval (Decision 1), not fixed numbers —
    /// the interval itself "comes from the existing setting" (Decision 5),
    /// never duplicated here.
    public var reconciliationStaleWarnMultiplier: Double
    public var reconciliationStaleCriticalMultiplier: Double

    public var unscoredWorkoutsWarnCount: Int
    public var unscoredWorkoutsCriticalCount: Int

    public var deadLetterPushesWarnCount: Int
    public var deadLetterPushesCriticalCount: Int
    public var deadLetterWindowDays: Int

    public var filesystemUseWarnPercent: Double
    public var filesystemUseCriticalPercent: Double

    public var archiveCountWarnCount: Int
    public var archiveCountCriticalCount: Int

    /// Decision 4's log cadence: a `warn` signal logs at most once per this
    /// many seconds, so a monitor polling every five minutes does not also
    /// write a warning line every five minutes. `HealthHeartbeatService` logs
    /// a call that did not get through no more often than this either.
    public var warnLogIntervalSeconds: TimeInterval

    public init(
        webhookSilenceWarnDays: Double = 5,
        webhookSilenceCriticalDays: Double = 10,
        failedIngestsWarnCount: Int = 1,
        failedIngestsCriticalCount: Int = 5,
        staleInFlightWarnCount: Int = 1,
        staleInFlightCriticalCount: Int = 5,
        staleInFlightSeconds: TimeInterval = 3_600,
        overdueEnergyWarnCount: Int = 1,
        overdueEnergyCriticalCount: Int = 10,
        overdueGraceSeconds: TimeInterval = 3_600,
        energySnapshotStaleWarnHours: Double = 72,
        energySnapshotStaleCriticalHours: Double = 336,
        energyRecentScoreWindowHours: Double = 72,
        energyProvisionalScoresWarnCount: Int = 1,
        energyProvisionalScoresCriticalCount: Int = 5,
        energyProvisionalScoreWindowDays: Int = 7,
        reconciliationStaleWarnMultiplier: Double = 2,
        reconciliationStaleCriticalMultiplier: Double = 4,
        unscoredWorkoutsWarnCount: Int = 1,
        unscoredWorkoutsCriticalCount: Int = 3,
        deadLetterPushesWarnCount: Int = 1,
        deadLetterPushesCriticalCount: Int = 5,
        deadLetterWindowDays: Int = 7,
        filesystemUseWarnPercent: Double = 70,
        filesystemUseCriticalPercent: Double = 85,
        archiveCountWarnCount: Int = 1_000,
        archiveCountCriticalCount: Int = 5_000,
        warnLogIntervalSeconds: TimeInterval = 21_600
    ) {
        self.webhookSilenceWarnDays = webhookSilenceWarnDays
        self.webhookSilenceCriticalDays = webhookSilenceCriticalDays
        self.failedIngestsWarnCount = failedIngestsWarnCount
        self.failedIngestsCriticalCount = failedIngestsCriticalCount
        self.staleInFlightWarnCount = staleInFlightWarnCount
        self.staleInFlightCriticalCount = staleInFlightCriticalCount
        self.staleInFlightSeconds = staleInFlightSeconds
        self.overdueEnergyWarnCount = overdueEnergyWarnCount
        self.overdueEnergyCriticalCount = overdueEnergyCriticalCount
        self.overdueGraceSeconds = overdueGraceSeconds
        self.energySnapshotStaleWarnHours = energySnapshotStaleWarnHours
        self.energySnapshotStaleCriticalHours = energySnapshotStaleCriticalHours
        self.energyRecentScoreWindowHours = energyRecentScoreWindowHours
        self.energyProvisionalScoresWarnCount = energyProvisionalScoresWarnCount
        self.energyProvisionalScoresCriticalCount = energyProvisionalScoresCriticalCount
        self.energyProvisionalScoreWindowDays = energyProvisionalScoreWindowDays
        self.reconciliationStaleWarnMultiplier = reconciliationStaleWarnMultiplier
        self.reconciliationStaleCriticalMultiplier = reconciliationStaleCriticalMultiplier
        self.unscoredWorkoutsWarnCount = unscoredWorkoutsWarnCount
        self.unscoredWorkoutsCriticalCount = unscoredWorkoutsCriticalCount
        self.deadLetterPushesWarnCount = deadLetterPushesWarnCount
        self.deadLetterPushesCriticalCount = deadLetterPushesCriticalCount
        self.deadLetterWindowDays = deadLetterWindowDays
        self.filesystemUseWarnPercent = filesystemUseWarnPercent
        self.filesystemUseCriticalPercent = filesystemUseCriticalPercent
        self.archiveCountWarnCount = archiveCountWarnCount
        self.archiveCountCriticalCount = archiveCountCriticalCount
        self.warnLogIntervalSeconds = warnLogIntervalSeconds
    }

    public static let `default` = MonitoringThresholds()

    public enum ValidationError: Error, Equatable, CustomStringConvertible {
        case warnNotBelowCritical(MonitoringSignalID)
        case nonPositiveWindow(String)

        public var description: String {
            switch self {
            case .warnNotBelowCritical(let id):
                "\(id.rawValue)'s warn threshold must be strictly below its critical threshold."
            case .nonPositiveWindow(let name):
                "\(name) must be positive."
            }
        }
    }

    /// Refuses warn ≥ critical for every signal, and a non-positive window
    /// or log interval — the same belt-and-braces reasoning
    /// `ShopRules.validate()`/`JourneyNodeRules.validate()` document, kept
    /// here rather than relied upon at the call site.
    public func validate() throws {
        guard webhookSilenceWarnDays < webhookSilenceCriticalDays else {
            throw ValidationError.warnNotBelowCritical(.webhookSilence)
        }
        guard failedIngestsWarnCount < failedIngestsCriticalCount else {
            throw ValidationError.warnNotBelowCritical(.failedIngests)
        }
        guard staleInFlightWarnCount < staleInFlightCriticalCount else {
            throw ValidationError.warnNotBelowCritical(.staleInFlight)
        }
        guard overdueEnergyWarnCount < overdueEnergyCriticalCount else {
            throw ValidationError.warnNotBelowCritical(.overdueEnergy)
        }
        guard energySnapshotStaleWarnHours < energySnapshotStaleCriticalHours else {
            throw ValidationError.warnNotBelowCritical(.energySnapshotStale)
        }
        guard energyProvisionalScoresWarnCount < energyProvisionalScoresCriticalCount else {
            throw ValidationError.warnNotBelowCritical(.energyProvisionalScores)
        }
        guard energyRecentScoreWindowHours > 0 else {
            throw ValidationError.nonPositiveWindow("energyRecentScoreWindowHours")
        }
        guard energyProvisionalScoreWindowDays > 0 else {
            throw ValidationError.nonPositiveWindow("energyProvisionalScoreWindowDays")
        }
        guard reconciliationStaleWarnMultiplier < reconciliationStaleCriticalMultiplier else {
            throw ValidationError.warnNotBelowCritical(.reconciliationStale)
        }
        guard unscoredWorkoutsWarnCount < unscoredWorkoutsCriticalCount else {
            throw ValidationError.warnNotBelowCritical(.unscoredWorkouts)
        }
        guard deadLetterPushesWarnCount < deadLetterPushesCriticalCount else {
            throw ValidationError.warnNotBelowCritical(.deadLetterPushes)
        }
        guard filesystemUseWarnPercent < filesystemUseCriticalPercent else {
            throw ValidationError.warnNotBelowCritical(.filesystemUse)
        }
        guard archiveCountWarnCount < archiveCountCriticalCount else {
            throw ValidationError.warnNotBelowCritical(.archiveCount)
        }
        guard staleInFlightSeconds > 0 else {
            throw ValidationError.nonPositiveWindow("staleInFlightSeconds")
        }
        guard overdueGraceSeconds > 0 else {
            throw ValidationError.nonPositiveWindow("overdueGraceSeconds")
        }
        guard deadLetterWindowDays > 0 else {
            throw ValidationError.nonPositiveWindow("deadLetterWindowDays")
        }
        guard warnLogIntervalSeconds > 0 else {
            throw ValidationError.nonPositiveWindow("warnLogIntervalSeconds")
        }
    }
}

/// Everything `SQLiteMonitoringStore` gathers for one account, before
/// `MonitoringEvaluator` judges any of it against `MonitoringThresholds`.
/// Raw dates and counts rather than pre-computed days/hours, so the
/// evaluator — not the store — owns every "now minus X" calculation and can
/// be pinned at exact boundaries with an injected `now`.
public struct MonitoringMeasurements: Sendable, Equatable {
    /// `MAX(ingest.since)` for the resolved user — the last claim of any
    /// kind, successful or not. Nil when no workout has ever been claimed.
    public var lastIngestClaimAt: Date?
    /// `COUNT(ingest.state = 'failed')` for the resolved user.
    public var failedIngests: Int
    /// `COUNT(ingest.state = 'inFlight')` for the resolved user, already
    /// filtered to rows older than `MonitoringThresholds.staleInFlightSeconds`.
    public var staleInFlight: Int
    /// `COUNT(recovery_energy_xp_outcome.status = 'pending')` for the
    /// resolved user, already filtered to rows whose `deadline_at` is more
    /// than `MonitoringThresholds.overdueGraceSeconds` in the past.
    public var overdueEnergy: Int
    /// Terminal scores in the recent-score window, by initial finalized_at.
    public var energyRecentScoredWorkouts: Int
    /// Newest account snapshot's as_of, never received_at.
    public var energySnapshotAsOf: Date?
    /// Originally provisional cached-era scores, by stable scored_status and
    /// evidence_source, within the provisional-score window. Corrections do not erase this.
    public var energyProvisionalScores: Int
    /// `reconciliation_cursor.last_pass_at` for the resolved user. Nil when
    /// no pass has ever completed.
    public var reconciliationLastPassAt: Date?
    /// The configured `WorkoutReconciliationService` interval — "the
    /// existing setting" Decision 5 names — or nil when the service is not
    /// configured (`0`, per `ServerSettings.workoutReconciliationInterval`'s
    /// own disable switch, or the reconciliation service itself not actually
    /// built — see `reconciliationConfigured` on `MonitoringReportBuilder`).
    public var reconciliationIntervalSeconds: TimeInterval?
    /// The process's own start time, supplied by `Entrypoint` beside the
    /// interval (fixer pass M3). Reconciliation's very first pass runs
    /// immediately at service start-up, but if it never subsequently
    /// succeeds, `reconciliationLastPassAt` stays nil forever and the old
    /// "no pass yet, so ok" branch would too — a reconciliation subsystem
    /// that has never once succeeded would read `ok` indefinitely. Used only
    /// as the staleness reference when `reconciliationLastPassAt` is nil;
    /// nil here (not configured, or a caller that never supplies one) keeps
    /// the original "freshly deployed, not yet evidence of staleness"
    /// behaviour.
    public var reconciliationReferenceAt: Date?
    /// Workouts with an `unscored` `workout_revision` for the resolved user
    /// that have not since been scored — still unscored right now,
    /// not merely observed unscored within some window (fixer pass H2: an
    /// `observed_at` age window let a permanently unscored workout "age out"
    /// to `ok` once it passed the window, while still unscored). Leaves out
    /// `unscoredWorkoutsBeforeConnection`.
    public var unscoredWorkouts: Int
    /// The unscored workouts from before the resolved user's Hevy connection,
    /// which are never brought in: known, not missing. The one that was
    /// brought in at the connection is not among them.
    public var unscoredWorkoutsBeforeConnection: Int
    /// Dead-letter rows across all durable notification queues, filtered to
    /// rows created in the last `MonitoringThresholds.deadLetterWindowDays`.
    /// The notices lost when Apple refuses a device's address count as one for
    /// each registration of that device; every other failure counts singly.
    /// Deployment-wide, not scoped to the resolved user: the outbox itself
    /// is deployment-wide by design (see HANDOVER's *Multi-user seams*).
    public var deadLetterPushes: Int
    /// Percentage used of the volume holding `databasePath`. Deployment-wide
    /// by its nature — one volume serves every account. Nil when this
    /// deployment supplied no filesystem closure (fixer pass L5) — rendered
    /// as `ok`/null, "Not measured in this deployment.", the same shape
    /// `reconciliationStale` already uses when unconfigured.
    public var filesystemUsePercent: Double?
    /// Files under `archiveDirectory`. Deployment-wide for the same reason.
    /// Nil under the same condition as `filesystemUsePercent`.
    public var archiveCount: Int?
    /// Set when a filesystem closure was supplied but threw (fixer pass L8):
    /// the error's description, so the route can mark only `filesystemUse`
    /// critical with this in its `note`, rather than the whole report
    /// throwing and every signal going dark. Nil whenever
    /// `filesystemUsePercent` was measured, or not measured because no
    /// closure was supplied at all.
    public var filesystemUseError: String?
    /// The `archiveCount` counterpart to `filesystemUseError`.
    public var archiveCountError: String?
    /// The player has switched Hevy off, so it is meant to be silent.
    public var hevyIsOff: Bool
    /// When they last switched it on again, from which its silence counts.
    public var hevyOnSince: Date?
    /// How the player's own Hevy key stands. Nil for one who has given none, and
    /// for the owner, whose key is the server's.
    public var ownHevy: HevyConnection.State?

    public init(
        lastIngestClaimAt: Date? = nil,
        failedIngests: Int = 0,
        staleInFlight: Int = 0,
        overdueEnergy: Int = 0,
        energyRecentScoredWorkouts: Int = 0,
        energySnapshotAsOf: Date? = nil,
        energyProvisionalScores: Int = 0,
        reconciliationLastPassAt: Date? = nil,
        reconciliationIntervalSeconds: TimeInterval? = nil,
        reconciliationReferenceAt: Date? = nil,
        unscoredWorkouts: Int = 0,
        unscoredWorkoutsBeforeConnection: Int = 0,
        deadLetterPushes: Int = 0,
        filesystemUsePercent: Double? = 0,
        archiveCount: Int? = 0,
        filesystemUseError: String? = nil,
        archiveCountError: String? = nil,
        hevyIsOff: Bool = false,
        hevyOnSince: Date? = nil,
        ownHevy: HevyConnection.State? = nil
    ) {
        self.lastIngestClaimAt = lastIngestClaimAt
        self.failedIngests = failedIngests
        self.staleInFlight = staleInFlight
        self.overdueEnergy = overdueEnergy
        self.energyRecentScoredWorkouts = energyRecentScoredWorkouts
        self.energySnapshotAsOf = energySnapshotAsOf
        self.energyProvisionalScores = energyProvisionalScores
        self.reconciliationLastPassAt = reconciliationLastPassAt
        self.reconciliationIntervalSeconds = reconciliationIntervalSeconds
        self.reconciliationReferenceAt = reconciliationReferenceAt
        self.unscoredWorkouts = unscoredWorkouts
        self.unscoredWorkoutsBeforeConnection = unscoredWorkoutsBeforeConnection
        self.deadLetterPushes = deadLetterPushes
        self.filesystemUsePercent = filesystemUsePercent
        self.archiveCount = archiveCount
        self.filesystemUseError = filesystemUseError
        self.archiveCountError = archiveCountError
        self.hevyIsOff = hevyIsOff
        self.hevyOnSince = hevyOnSince
        self.ownHevy = ownHevy
    }
}

/// The persistence seam Task 2 needs. Concrete storage
/// (`SQLiteMonitoringStore`) lives in `IronroadPersistence`, which may depend
/// on this protocol but never the reverse — the same rule `ReconciliationStore`
/// follows.
public protocol MonitoringStore: Sendable {
    func measure(at now: Date, for user: UserID) async throws -> MonitoringMeasurements
}

/// One row of `GET /health/report`'s `signals` array.
public struct MonitoringSignalPayload: Codable, Sendable, Equatable {
    public let id: MonitoringSignalID
    public let status: MonitoringSignalStatus
    /// Nil exactly when the signal has nothing to measure yet: no workout
    /// ever claimed (`webhookSilence`); reconciliation not configured or
    /// never yet completed a pass with no reference to fall back on
    /// (`reconciliationStale`); or `filesystemUse`/`archiveCount` when this
    /// deployment supplied no closure for it, or the closure it supplied
    /// threw (fixer pass L5/L8); or snapshot freshness with no recent score
    /// or no snapshot. Never nil for a count signal.
    public let value: Double?
    public let unit: MonitoringUnit
    /// Nil only for `reconciliationStale` when reconciliation is not
    /// configured — its bounds are multiples of an interval that does not
    /// exist in that case. Present for every other signal always, including
    /// an unmeasured or erroring `filesystemUse`/`archiveCount`, whose bounds
    /// are fixed numbers rather than derived from anything.
    public let warnAt: Double?
    public let criticalAt: Double?
    /// Set on a store-error report (every signal, the error's kind); on an
    /// unconfigured `reconciliationStale`; on an unmeasured `filesystemUse`
    /// or `archiveCount` ("Not measured in this deployment."); or on either
    /// of those two when its own closure threw (that closure's error,
    /// marking only that signal critical rather than the whole report —
    /// fixer pass L8); or snapshot freshness with no recent score or a
    /// missing reading; on `energyProvisionalScores` held at `warn` because
    /// readings still come in; on `unscoredWorkouts` when it leaves workouts
    /// out; or on a `webhookSilence` that Hevy itself or its switch explains.
    /// Nil otherwise.
    public let note: String?

    public init(
        id: MonitoringSignalID,
        status: MonitoringSignalStatus,
        value: Double?,
        unit: MonitoringUnit,
        warnAt: Double?,
        criticalAt: Double?,
        note: String? = nil
    ) {
        self.id = id
        self.status = status
        self.value = value
        self.unit = unit
        self.warnAt = warnAt
        self.criticalAt = criticalAt
        self.note = note
    }
}

/// `GET /health/report`'s full response body.
public struct MonitoringReportPayload: Codable, Sendable, Equatable {
    /// The worst of `signals`' own statuses (Decision 1).
    public let status: MonitoringSignalStatus
    public let checkedAt: Date
    public let signals: [MonitoringSignalPayload]

    public init(status: MonitoringSignalStatus, checkedAt: Date, signals: [MonitoringSignalPayload]) {
        self.status = status
        self.checkedAt = checkedAt
        self.signals = signals
    }
}

/// The report as a pure fold: every branch of Decision 1/2, with no storage,
/// no clock read and no I/O, so every branch — ok, the warn boundary, the
/// critical boundary, a null measurement — is a table test with hand-built
/// measurements. `MonitoringReportBuilder` is the only production caller.
public enum MonitoringEvaluator {
    public static func evaluate(
        measurements: MonitoringMeasurements,
        thresholds: MonitoringThresholds,
        now: Date
    ) -> MonitoringReportPayload {
        let reconciliationStale = reconciliationStaleSignal(
            measurements: measurements, thresholds: thresholds, now: now
        )
        let signals: [MonitoringSignalPayload] = [
            webhookSilenceSignal(
                measurements: measurements, thresholds: thresholds,
                reconciliationStale: reconciliationStale, now: now
            ),
            countSignal(
                id: .failedIngests,
                count: measurements.failedIngests,
                warn: thresholds.failedIngestsWarnCount,
                critical: thresholds.failedIngestsCriticalCount
            ),
            countSignal(
                id: .staleInFlight,
                count: measurements.staleInFlight,
                warn: thresholds.staleInFlightWarnCount,
                critical: thresholds.staleInFlightCriticalCount
            ),
            countSignal(
                id: .overdueEnergy,
                count: measurements.overdueEnergy,
                warn: thresholds.overdueEnergyWarnCount,
                critical: thresholds.overdueEnergyCriticalCount
            ),
            energySnapshotStaleSignal(measurements: measurements, thresholds: thresholds, now: now),
            energyProvisionalScoresSignal(measurements: measurements, thresholds: thresholds, now: now),
            reconciliationStale,
            countSignal(
                id: .unscoredWorkouts,
                count: measurements.unscoredWorkouts,
                warn: thresholds.unscoredWorkoutsWarnCount,
                critical: thresholds.unscoredWorkoutsCriticalCount,
                note: measurements.unscoredWorkoutsBeforeConnection > 0
                    ? "Leaves out \(measurements.unscoredWorkoutsBeforeConnection) from before the Hevy connection."
                    : nil
            ),
            countSignal(
                id: .deadLetterPushes,
                count: measurements.deadLetterPushes,
                warn: thresholds.deadLetterPushesWarnCount,
                critical: thresholds.deadLetterPushesCriticalCount
            ),
            possiblyUnmeasuredSignal(
                id: .filesystemUse,
                value: measurements.filesystemUsePercent,
                error: measurements.filesystemUseError,
                unit: .percent,
                warn: thresholds.filesystemUseWarnPercent,
                critical: thresholds.filesystemUseCriticalPercent
            ),
            possiblyUnmeasuredSignal(
                id: .archiveCount,
                value: measurements.archiveCount.map(Double.init),
                error: measurements.archiveCountError,
                unit: .count,
                warn: Double(thresholds.archiveCountWarnCount),
                critical: Double(thresholds.archiveCountCriticalCount)
            )
        ]

        return MonitoringReportPayload(
            status: signals.map(\.status).max() ?? .ok,
            checkedAt: now,
            signals: signals
        )
    }

    /// One report for everybody: the owner's, with any signal that is worse for
    /// another player put in its place, saying whose it is.
    ///
    /// What a player's own iPhone has not sent, or their own Hevy key no longer
    /// brings, stops at a warning: either is for that player to put right, and a
    /// report that is critical looks like a server that has stopped. Only the
    /// owner has a silence to be late: a friend is free to rest.
    static func worst(
        owner: MonitoringReportPayload, others: [(player: UserID, hevy: HevyConnection.State?, report: MonitoringReportPayload)]
    ) -> MonitoringReportPayload {
        var signals = owner.signals
        for (player, hevy, report) in others {
            for theirs in report.signals {
                let status: MonitoringSignalStatus
                switch theirs.id {
                case .failedIngests, .unscoredWorkouts: status = hevy == .refused ? min(theirs.status, .warn) : theirs.status
                case .staleInFlight, .overdueEnergy: status = theirs.status
                case .energySnapshotStale, .energyProvisionalScores: status = min(theirs.status, .warn)
                case .reconciliationStale:
                    guard hevy != nil else { continue }
                    status = min(theirs.status, .warn)
                case .webhookSilence, .deadLetterPushes, .filesystemUse, .archiveCount: continue
                }
                guard let index = signals.firstIndex(where: { $0.id == theirs.id }), status > signals[index].status else { continue }
                signals[index] = MonitoringSignalPayload(
                    id: theirs.id, status: status, value: theirs.value, unit: theirs.unit,
                    warnAt: theirs.warnAt, criticalAt: theirs.criticalAt,
                    note: ["For player \(player.rawValue).", hevy == .refused ? "Hevy does not take their key." : nil, theirs.note]
                        .compactMap { $0 }.joined(separator: " "))
            }
        }
        return MonitoringReportPayload(status: signals.map(\.status).max() ?? .ok, checkedAt: owner.checkedAt, signals: signals)
    }

    /// Decision 2's store-error path: every signal reports `critical` with
    /// the error's kind in `note`, so a store fault is visible rather than
    /// guessed at as `ok`. Never a crash, never a bare `500` — the route
    /// still answers with this envelope, at `503`.
    public static func unavailable(
        thresholds: MonitoringThresholds,
        now: Date,
        errorKind: String
    ) -> MonitoringReportPayload {
        let note = "Could not gather monitoring measurements: \(errorKind)"
        let signals = MonitoringSignalID.allCases.map { id in
            MonitoringSignalPayload(
                id: id,
                status: .critical,
                value: nil,
                unit: unit(for: id),
                warnAt: nil,
                criticalAt: nil,
                note: note
            )
        }
        return MonitoringReportPayload(status: .critical, checkedAt: now, signals: signals)
    }

    private static func fixedSignal(
        id: MonitoringSignalID,
        value: Double?,
        unit: MonitoringUnit,
        warn: Double,
        critical: Double
    ) -> MonitoringSignalPayload {
        MonitoringSignalPayload(
            id: id,
            status: value.map { status(value: $0, warn: warn, critical: critical) } ?? .ok,
            value: value,
            unit: unit,
            warnAt: warn,
            criticalAt: critical
        )
    }

    /// Ten quiet days read `critical` unless Hevy itself says they were only
    /// quiet: a reconciliation pass has completed and is still fresh, and no
    /// workout was missed. Then the signal stops at `warn`, so a holiday is
    /// not an outage. A workout that arrived but keeps failing, or got stuck,
    /// was missed too: reconciliation leaves those to the retry, so
    /// `unscoredWorkouts` never counts them.
    private static func webhookSilenceSignal(
        measurements: MonitoringMeasurements,
        thresholds: MonitoringThresholds,
        reconciliationStale: MonitoringSignalPayload,
        now: Date
    ) -> MonitoringSignalPayload {
        let silence = fixedSignal(
            id: .webhookSilence,
            value: measurements.lastIngestClaimAt.map { now.timeIntervalSince(max($0, measurements.hevyOnSince ?? $0)) / 86_400 },
            unit: .days,
            warn: thresholds.webhookSilenceWarnDays,
            critical: thresholds.webhookSilenceCriticalDays
        )
        if measurements.hevyIsOff {
            return MonitoringSignalPayload(
                id: silence.id, status: .ok, value: silence.value, unit: silence.unit,
                warnAt: silence.warnAt, criticalAt: silence.criticalAt, note: "Hevy is switched off.")
        }
        // `reconciliationStale` also reads `ok` when it is not configured, for
        // a while after a restart with no pass ever completed, and for a pass
        // dated ahead of now, which a clock put right leaves behind.
        let hevyAnswered = (measurements.reconciliationIntervalSeconds ?? 0) > 0
            && (measurements.reconciliationLastPassAt.map { $0 <= now } ?? false)
            && reconciliationStale.status == .ok
        let nothingMissed = measurements.unscoredWorkouts == 0
            && measurements.failedIngests == 0
            && measurements.staleInFlight == 0
        guard silence.status == .critical, hevyAnswered, nothingMissed else { return silence }
        return MonitoringSignalPayload(
            id: silence.id,
            status: .warn,
            value: silence.value,
            unit: silence.unit,
            warnAt: silence.warnAt,
            criticalAt: silence.criticalAt,
            note: "Hevy answered and holds nothing we missed."
        )
    }

    private static func energySnapshotStaleSignal(
        measurements: MonitoringMeasurements, thresholds: MonitoringThresholds, now: Date
    ) -> MonitoringSignalPayload {
        let warn = thresholds.energySnapshotStaleWarnHours
        let critical = thresholds.energySnapshotStaleCriticalHours
        guard measurements.energyRecentScoredWorkouts > 0 else {
            return MonitoringSignalPayload(id: .energySnapshotStale, status: .ok, value: nil,
                unit: .hours, warnAt: warn, criticalAt: critical,
                note: "No workouts scored in the recent-score window.")
        }
        guard let asOf = measurements.energySnapshotAsOf else {
            return MonitoringSignalPayload(id: .energySnapshotStale, status: .critical, value: nil,
                unit: .hours, warnAt: warn, criticalAt: critical,
                note: "Missing Energy snapshot for recently scored workouts.")
        }
        return fixedSignal(id: .energySnapshotStale, value: max(0, now.timeIntervalSince(asOf)) / 3_600,
            unit: .hours, warn: warn, critical: critical)
    }

    /// Workouts with the iPhone at home are scored provisionally by design, and
    /// nothing in the count says that was why. So it stops at `warn` while
    /// readings still come in, however rarely.
    private static func energyProvisionalScoresSignal(
        measurements: MonitoringMeasurements, thresholds: MonitoringThresholds, now: Date
    ) -> MonitoringSignalPayload {
        let scores = countSignal(
            id: .energyProvisionalScores,
            count: measurements.energyProvisionalScores,
            warn: thresholds.energyProvisionalScoresWarnCount,
            critical: thresholds.energyProvisionalScoresCriticalCount
        )
        guard scores.status == .critical, let asOf = measurements.energySnapshotAsOf,
              now.timeIntervalSince(asOf) / 3_600 < thresholds.energySnapshotStaleCriticalHours
        else { return scores }
        return MonitoringSignalPayload(
            id: scores.id, status: .warn, value: scores.value, unit: scores.unit,
            warnAt: scores.warnAt, criticalAt: scores.criticalAt,
            note: "Energy readings have not stopped."
        )
    }

    private static func countSignal(
        id: MonitoringSignalID,
        count: Int,
        warn: Int,
        critical: Int,
        note: String? = nil
    ) -> MonitoringSignalPayload {
        let value = Double(count)
        return MonitoringSignalPayload(
            id: id,
            status: status(value: value, warn: Double(warn), critical: Double(critical)),
            value: value,
            unit: .count,
            warnAt: Double(warn),
            criticalAt: Double(critical),
            note: note
        )
    }

    /// A signal that may have nothing to report at all — no closure supplied
    /// for this deployment — or whose own closure errored (fixer pass
    /// L5/L8), on top of the ordinary warn/critical evaluation every other
    /// fixed-bound signal gets. An error takes priority over a present value
    /// (there is none, by construction: the store never both measures and
    /// errors the same signal) and is reported `critical` regardless of
    /// where the number would otherwise have landed — the measurement itself
    /// is what failed, so "would this number have been fine" is not the
    /// question.
    private static func possiblyUnmeasuredSignal(
        id: MonitoringSignalID,
        value: Double?,
        error: String?,
        unit: MonitoringUnit,
        warn: Double,
        critical: Double
    ) -> MonitoringSignalPayload {
        if let error {
            return MonitoringSignalPayload(
                id: id, status: .critical, value: nil, unit: unit,
                warnAt: warn, criticalAt: critical,
                note: "Could not measure \(id.rawValue): \(error)"
            )
        }
        guard let value else {
            return MonitoringSignalPayload(
                id: id, status: .ok, value: nil, unit: unit,
                warnAt: warn, criticalAt: critical,
                note: "Not measured in this deployment."
            )
        }
        return MonitoringSignalPayload(
            id: id, status: status(value: value, warn: warn, critical: critical),
            value: value, unit: unit, warnAt: warn, criticalAt: critical
        )
    }

    /// `reconciliationStale`'s bounds scale with the configured interval
    /// (Decision 1), so — unlike every other signal — they cannot be read
    /// straight off `thresholds`.
    private static func reconciliationStaleSignal(
        measurements: MonitoringMeasurements,
        thresholds: MonitoringThresholds,
        now: Date
    ) -> MonitoringSignalPayload {
        guard let intervalSeconds = measurements.reconciliationIntervalSeconds, intervalSeconds > 0 else {
            return MonitoringSignalPayload(
                id: .reconciliationStale,
                status: .ok,
                value: nil,
                unit: .hours,
                warnAt: nil,
                criticalAt: nil,
                note: "Reconciliation is not configured."
            )
        }

        let intervalHours = intervalSeconds / 3_600
        let warnAt = intervalHours * thresholds.reconciliationStaleWarnMultiplier
        let criticalAt = intervalHours * thresholds.reconciliationStaleCriticalMultiplier

        // No pass has ever completed. Rather than reading that as "freshly
        // deployed, not yet evidence of staleness" forever (fixer pass M3 —
        // a reconciliation subsystem that has never once succeeded would
        // otherwise read `ok` indefinitely), fall back to the process's own
        // start time: a real gap since boot, even with no pass to measure
        // from. Only when neither is known — this deployment supplied no
        // reference at all — does "not yet evidence of staleness" still hold.
        guard let reference = measurements.reconciliationLastPassAt ?? measurements.reconciliationReferenceAt else {
            return MonitoringSignalPayload(
                id: .reconciliationStale,
                status: .ok,
                value: nil,
                unit: .hours,
                warnAt: warnAt,
                criticalAt: criticalAt
            )
        }

        let hoursStale = now.timeIntervalSince(reference) / 3_600
        return MonitoringSignalPayload(
            id: .reconciliationStale,
            status: status(value: hoursStale, warn: warnAt, critical: criticalAt),
            value: hoursStale,
            unit: .hours,
            warnAt: warnAt,
            criticalAt: criticalAt
        )
    }

    /// At-or-above the boundary counts as that boundary's status (Decision
    /// 1's warn/critical numbers name the point the state changes at, not
    /// the last point before it changes).
    private static func status(value: Double, warn: Double, critical: Double) -> MonitoringSignalStatus {
        if value >= critical { return .critical }
        if value >= warn { return .warn }
        return .ok
    }

    private static func unit(for id: MonitoringSignalID) -> MonitoringUnit {
        switch id {
        case .webhookSilence: .days
        case .failedIngests, .staleInFlight, .overdueEnergy,
             .unscoredWorkouts, .deadLetterPushes, .archiveCount, .energyProvisionalScores: .count
        case .reconciliationStale, .energySnapshotStale: .hours
        case .filesystemUse: .percent
        }
    }
}

/// Decision 4's log cadence, held across calls: a `warn` signal logs at most
/// once per `MonitoringThresholds.warnLogIntervalSeconds`, so a monitor
/// polling `/health/report` every five minutes does not also write a warning
/// line every five minutes. An actor because the route can be called
/// concurrently. `critical` is never throttled — Decision 4 logs it "every
/// call" — so this gate is consulted for `warn` signals only.
public actor MonitoringWarnLogGate {
    private var lastLoggedAt: [MonitoringSignalID: Date] = [:]

    public init() {}

    /// The subset of `warnSignalIDs` eligible to log now — never logged, or
    /// last logged at least `interval` ago — recording `now` against each of
    /// those before returning, so the same signal is not reported eligible
    /// twice inside one interval even under concurrent calls.
    public func eligibleForLogging(
        _ warnSignalIDs: [MonitoringSignalID],
        at now: Date,
        interval: TimeInterval
    ) -> [MonitoringSignalID] {
        var eligible: [MonitoringSignalID] = []
        for id in warnSignalIDs {
            if let last = lastLoggedAt[id], now.timeIntervalSince(last) < interval {
                continue
            }
            eligible.append(id)
            lastLoggedAt[id] = now
        }
        return eligible
    }
}

/// Measures, evaluates and logs one report (Decision 4), for `GET
/// /health/report` and `HealthHeartbeatService` alike. `ServerComposition`
/// builds one per server and gives it to both, so they always agree, and a
/// warning both see is logged once.
public struct MonitoringReportBuilder: Sendable {
    let thresholds: MonitoringThresholds
    private let store: any MonitoringStore
    private let players: (@Sendable () async throws -> [UserID])?
    private let reconciliationConfigured: Bool
    private let warnLogGate = MonitoringWarnLogGate()
    private let logger: Logger

    /// `reconciliationConfigured` is whether `WorkoutReconciliationService`
    /// is actually built for this composition — `ServerComposition.build`'s
    /// own store/closure/interval condition, passed in rather than re-derived,
    /// so the two can never drift (fixer pass M3). `true` by default: a test
    /// with a hand-built `MonitoringMeasurements` trusts the store's own
    /// `reconciliationIntervalSeconds`. `players` lists the open accounts;
    /// without it the report is about one player.
    public init(
        store: any MonitoringStore,
        players: (@Sendable () async throws -> [UserID])? = nil,
        thresholds: MonitoringThresholds = .default,
        reconciliationConfigured: Bool = true,
        logger: Logger = Logger(label: "ironroad.monitoring")
    ) {
        self.store = store
        self.players = players
        self.thresholds = thresholds
        self.reconciliationConfigured = reconciliationConfigured
        self.logger = logger
    }

    /// Never throws. `user` is resolved in here, so an account that cannot be
    /// resolved is a critical report exactly as a store fault is. Every other
    /// open account is measured too, and the worst of each signal is reported.
    public func report(
        at now: Date,
        for user: @autoclosure () throws -> UserID
    ) async -> MonitoringReportPayload {
        let report: MonitoringReportPayload
        do {
            let user = try user()
            var measurements = try await store.measure(at: now, for: user)
            // The store bakes its own `reconciliationIntervalSeconds` in at
            // construction time, before this composition has decided whether
            // the service it describes was ever actually built (fixer pass
            // M3): a positive interval with no fetch closure supplied builds
            // no service at all, and this signal must not wait forever for a
            // pass that can never happen.
            if !reconciliationConfigured {
                measurements.reconciliationIntervalSeconds = nil
            }
            var others: [(player: UserID, hevy: HevyConnection.State?, report: MonitoringReportPayload)] = []
            for player in try await players?() ?? [] where player != user {
                var theirs = try await store.measure(at: now, for: player)
                if !reconciliationConfigured { theirs.reconciliationIntervalSeconds = nil }
                others.append((player, theirs.ownHevy, MonitoringEvaluator.evaluate(measurements: theirs, thresholds: thresholds, now: now)))
            }
            report = MonitoringEvaluator.worst(owner: MonitoringEvaluator.evaluate(
                measurements: measurements, thresholds: thresholds, now: now), others: others)
        } catch {
            // A store fault must not crash the route or answer a bare 500
            // (Decision 2): report it as a critical signal instead, with the
            // error's kind in `note`.
            logger.error("Could not gather monitoring measurements", metadata: [
                "error": .string(String(describing: error))
            ])
            report = MonitoringEvaluator.unavailable(
                thresholds: thresholds,
                now: now,
                errorKind: String(describing: type(of: error))
            )
        }

        // Decision 4's log cadence: nothing at `ok`, `warn` at most once per
        // signal per `warnLogIntervalSeconds`, `critical` every call.
        switch report.status {
        case .ok:
            break
        case .warn:
            let warnSignalIDs = report.signals.filter { $0.status == .warn }.map(\.id)
            let eligible = await warnLogGate.eligibleForLogging(
                warnSignalIDs, at: now, interval: thresholds.warnLogIntervalSeconds
            )
            if !eligible.isEmpty {
                logger.warning("Monitoring report has warning signals", metadata: [
                    "signals": .string(eligible.map(\.rawValue).sorted().joined(separator: ","))
                ])
            }
        case .critical:
            let criticalSignalIDs = report.signals
                .filter { $0.status == .critical }
                .map(\.id.rawValue)
                .sorted()
            logger.error("Monitoring report is critical", metadata: [
                "signals": .string(criticalSignalIDs.joined(separator: ","))
            ])
        }
        return report
    }
}
