import IronroadCore
import Foundation

public enum EquipmentSlotUpdateResult: Sendable, Equatable {
    case updated(EquipmentStatePayload)
    case itemNotOwned
    case slotMismatch
    /// It has worn to 0 and has to be repaired first (`GearWear`).
    case broken
}

/// `discard` is world state, not a soft delete: the row survives with
/// `discardedAt` set (spec: "Ownership and storage"). Discarding an
/// already-discarded copy is idempotent and still returns `.discarded`.
public enum EquipmentDiscardResult: Sendable, Equatable {
    case discarded(EquipmentStatePayload)
    case notFound
}

/// Server-authoritative inventory and loadout. The iPhone or the Watch may
/// request a slot change, but neither invents ownership or calculates
/// progression effects.
public protocol EquipmentStore: Sendable {
    func state(for user: UserID) async throws -> EquipmentStatePayload
    /// `copyID` names which owned copy to equip; `nil` equips the oldest held
    /// copy of `itemID`, so an older client body without `copyID` still works
    /// (spec: "Server interface").
    func update(
        slot: EquipmentSlot,
        itemID: EquipmentItemID?,
        copyID: String?,
        at date: Date,
        for user: UserID
    ) async throws -> EquipmentSlotUpdateResult
    func discard(
        copyID: String,
        at date: Date,
        for user: UserID
    ) async throws -> EquipmentDiscardResult
}
import HevyKit

// `XPKind` and `SkillTotals` moved to `IronroadCore/SkillTotals.swift`
// (S1-projection, Task 3): `Projection.replay` needs the identical struct
// `/skills` has always used, and Core has no dependency on Server to borrow
// it from here, so it moved down rather than being duplicated. Both types
// stay `public` in `IronroadCore` and are used unqualified below exactly as
// before, since every file here already imports `IronroadCore`.

/// One evaluation's newly inserted rows and additional XP removed. Updating
/// an existing partial-day row can remove XP without appending another row.
public struct SkillDecayBatch: Sendable, Equatable {
    public let appendedRowCount: Int
    public let totalXPRemoved: Double

    public init(appendedRowCount: Int, totalXPRemoved: Double) {
        precondition(appendedRowCount >= 0)
        precondition(totalXPRemoved >= 0)
        self.appendedRowCount = appendedRowCount
        self.totalXPRemoved = totalXPRemoved
    }
}

/// Atrophy's decay materialization, beside earned history. Recoverable
/// histories use the chronological scoring fold, including updated partial
/// days; repeating an evaluation at the same instant does not change rows.
/// The legacy evaluator remains available for wholly unadapted histories.
public protocol SkillDecayStore: Sendable {
    @discardableResult
    func evaluate(at now: Date, for user: UserID) async throws -> SkillDecayBatch

    /// Cumulative XP decay has removed, by skill, for `SkillXPStore.totals`
    /// to subtract. A skill decay has never evaluated is absent, not zero.
    func decayedBySkill(for user: UserID) async throws -> [Skill: Double]
}

/// Atrophy's manual pause: one hold on every skill's decay clock at once,
/// capped at the UTC calendar year's allowance
/// (`docs/superpowers/specs/2026-09-15-decay-pause-design.md`). `state` and
/// `end` never fail on their own account -- ending an inactive pause is a
/// no-op that returns the current state; `start` is idempotent while a pause
/// is already open, and throws `DecayPauseError.allowanceExhausted` only when
/// starting a *new* one would have no allowance left, which the route maps
/// to 409.
public protocol DecayPauseStore: Sendable {
    func state(at now: Date, for user: UserID) async throws -> DecayPauseStatePayload
    func start(at now: Date, for user: UserID) async throws -> DecayPauseStatePayload
    func end(at now: Date, for user: UserID) async throws -> DecayPauseStatePayload
}

/// How fast a player's skills fade. `choose` starts a new speed now; choosing
/// the one already in force changes nothing.
public protocol DecaySpeedStore: Sendable {
    func current(at now: Date, for user: UserID) async throws -> DecaySpeedPayload
    func choose(_ speed: SkillDecay.Speed, at now: Date, for user: UserID) async throws -> DecaySpeedPayload
}

public enum DecayPauseError: Error, Equatable, Sendable {
    case allowanceExhausted
}

/// Per-exercise rolling e1RM, needed during server-side ingest.
public protocol RollingBestStore: Sendable {
    func bests(
        forExerciseIDs ids: [String],
        for user: UserID
    ) async throws -> [String: LiftingXP.RollingBest]
    func save(_ bests: [String: LiftingXP.RollingBest], for user: UserID) async throws
}

/// Append-only XP storage. There is intentionally no update or delete API.
public protocol SkillXPStore: Sendable {
    /// Records one award atomically. A workout and kind may be recorded only
    /// once, even if a later call contains a disjoint set of skills.
    func append(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        for user: UserID
    ) async throws

    /// Every skill in fixed grid order, including untrained skills.
    func totals(for user: UserID) async throws -> [SkillTotals]
}

public protocol ExerciseTemplateProviding: Sendable {
    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate]
    /// For a page that is only read: those that are known, without failing or
    /// waiting long for the others when Hevy is down or silent. Scoring never
    /// asks this, because it would pay too little for an exercise left out.
    func knownTemplates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate]
}

extension ExerciseTemplateProviding {
    public func knownTemplates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        try await templates(forIDs: ids)
    }
}

/// Read-only workout history exposed to the app. This is intentionally
/// separate from `SkillXPStore`: clients can navigate the Adventure Log, but
/// there is no API for editing immutable awards.
/// The collection log's read side: every library template as a slot, filled
/// by the immutable workout trace. A projection over data ingest already
/// keeps (`exercise_template`, `workout_log`, `workout_exercise`,
/// `workout_set`); nothing behind this protocol is ever written, and there
/// is no "mark complete" — the spec forbids one.
public protocol CollectionLogStore: Sendable {
    func collectionLog(for user: UserID) async throws -> CollectionLogPayload
}

/// Per-lift records over the scored trace and the counting-only Hevy
/// history (plan 2026-09-27). Nothing here is ever written.
public protocol LiftRecordsStore: Sendable {
    func newBests(workoutIDs: [String], historyEnabled: Bool, for user: UserID) async throws -> [String: [WorkoutNewBestPayload]]
    /// What a set of each exercise has to beat, by template ID.
    func recordMarks(templateIDs: Set<String>, historyEnabled: Bool, for user: UserID) async throws -> [String: LiftRecordMarks]
    /// Every workout that had a working set of the exercise itself, by template
    /// ID and in no order. Empty until all of the older history is read.
    func pastSets(templateIDs: Set<String>, historyEnabled: Bool, for user: UserID) async throws -> [String: [LiftSessionPayload]]
    /// The records of all four kinds each workout set, by workout ID.
    func workoutRecords(workoutIDs: [String], historyEnabled: Bool, for user: UserID) async throws -> [String: [WorkoutRecordPayload]]
    func skillLifts(_ skill: Skill, historyEnabled: Bool, for user: UserID) async throws -> SkillLiftsPayload
    /// Nil when the workout is unknown or deleted. `historyEnabled` must be
    /// the same flag `skillLifts` is called with, or a workout's own count
    /// line can disagree with the lift's lifetime total about whether a
    /// history session counts (review fix ahead of merge, 27 Sep 2026).
    func workoutCounts(workoutID: String, historyEnabled: Bool, for user: UserID) async throws -> WorkoutLiftCountsPayload?
    /// Nil when the skill has no lift keyed `key`. `historyEnabled` must
    /// match `skillLifts`'s, so the history holds exactly the counted sessions.
    func liftSessions(_ skill: Skill, key: String, historyEnabled: Bool, for user: UserID) async throws -> LiftSessionsPayload?
}

public extension LiftRecordsStore {
    func newBests(workoutIDs: [String], historyEnabled: Bool, for user: UserID) async throws -> [String: [WorkoutNewBestPayload]] { [:] }
    func recordMarks(templateIDs: Set<String>, historyEnabled: Bool, for user: UserID) async throws -> [String: LiftRecordMarks] { [:] }
    func pastSets(templateIDs: Set<String>, historyEnabled: Bool, for user: UserID) async throws -> [String: [LiftSessionPayload]] { [:] }
    func workoutRecords(workoutIDs: [String], historyEnabled: Bool, for user: UserID) async throws -> [String: [WorkoutRecordPayload]] { [:] }
}

/// Body mass as of a date. Today the configured constant answers every
/// date; a weigh-in log slots in behind the same shape later, which is why
/// the strength standards evaluator never reads today's mass directly.
public protocol BodyMassProviding: Sendable {
    func bodyMass(on date: Date, for user: UserID) async throws -> BodyMassReading?
}

/// Wraps `ServerConfiguration.bodyMassKilograms(for:)`: the only body mass
/// source that exists today, and always "current" because the operator set
/// it deliberately rather than measuring it.
public struct ConfiguredBodyMass: BodyMassProviding {
    private let kilograms: @Sendable (UserID) -> Double

    public init(kilograms: @escaping @Sendable (UserID) -> Double) {
        self.kilograms = kilograms
    }

    /// Nil when the configured figure is not finite or not strictly
    /// positive: "fail loudly" applies here just as it does at server boot
    /// (`ServerConfiguration` refuses exactly this), so a bad configuration
    /// reads as "no body mass known" rather than a plausible-looking number.
    public func bodyMass(on date: Date, for user: UserID) -> BodyMassReading? {
        let value = kilograms(user)
        guard value.isFinite, value > 0 else { return nil }
        return BodyMassReading(kilograms: value, measuredAt: nil, source: .configured)
    }
}

/// No body mass known for any date. Used as the honest default where a
/// caller has not been given the operator's real configuration — never as a
/// fabricated 0kg reading, which `evaluate` cannot distinguish from a real
/// zero-weight measurement and would silently score as "always achieved".
public struct UnknownBodyMass: BodyMassProviding {
    public init() {}

    public func bodyMass(on date: Date, for user: UserID) -> BodyMassReading? {
        nil
    }
}

/// Read-only strength-standards projection: `GET /strength-standards`. A
/// projection over the exercise template cache and the immutable workout
/// trace, the same shape `CollectionLogStore` already reads; nothing behind
/// this protocol is ever written.
public protocol StrengthStandardsStore: Sendable {
    func strengthStandards(for user: UserID) async throws -> StrengthStandardsPayload
}

/// One Log request for one player. Checking a claimed best is required, while
/// comparisons are optional, so only ask about the rows each step needs.
public struct WorkoutHistoryPage: Sendable {
    public var workouts: [WorkoutSummaryPayload]
    public typealias PreviousTotals = @Sendable (Set<String>) async throws -> [String: Double]
    public let previousTotals: PreviousTotals
    private let classify: @Sendable ([String]) async throws -> Set<String>
    private var checked: Set<String> = []
    private var frozen: Set<String> = []

    public init(workouts: [WorkoutSummaryPayload],
                classify: @escaping @Sendable ([String]) async throws -> Set<String>,
                previousTotals: @escaping PreviousTotals) {
        self.workouts = workouts
        self.classify = classify
        self.previousTotals = previousTotals
    }

    public mutating func frozenWorkoutIDs(among ids: [String]) async throws -> Set<String> {
        let remaining = ids.filter { !checked.contains($0) }
        if !remaining.isEmpty {
            frozen.formUnion(try await classify(remaining))
            checked.formUnion(remaining)
        }
        return frozen.intersection(ids)
    }
}

public protocol WorkoutHistoryStore: Sendable {
    /// The newest `limit` entries, and after them every older one that still has
    /// a drop bundle to open: a bundle never expires, and this list is where the
    /// player opens it.
    func recentWorkouts(
        limit: Int,
        for user: UserID
    ) async throws -> [WorkoutSummaryPayload]
    func workoutHistoryPage(limit: Int, for user: UserID) async throws -> WorkoutHistoryPage
    func workout(id: String, for user: UserID) async throws -> WorkoutDetailPayload?
    func workout(id: String, frozenOriginal: Bool, for user: UserID) async throws -> WorkoutDetailPayload?
    /// Those of `ids` whose normal detail read would say `frozenOriginal`.
    func frozenWorkoutIDs(among ids: [String], for user: UserID) async throws -> Set<String>
    /// Excludes training and replays its progression atomically; source data is retained.
    func removeWorkout(id: String, for user: UserID) async throws -> Bool
}

public enum WorkoutRemovalError: Error { case unavailable }
public extension WorkoutHistoryStore {
    func workoutHistoryPage(limit: Int, for user: UserID) async throws -> WorkoutHistoryPage {
        let rows = try await recentWorkouts(limit: limit, for: user)
        return WorkoutHistoryPage(workouts: rows,
            classify: { try await self.frozenWorkoutIDs(among: $0, for: user) },
            previousTotals: { try await self.previousWorkoutTotals($0, for: user) })
    }

    internal func previousWorkoutTotals(_ ids: Set<String>, for user: UserID) async throws -> [String: Double] {
        var totals: [String: Double] = [:]
        for id in ids { totals[id] = try await workout(id: id, for: user)?.totalXPIncludingMuscleMemory }
        return totals
    }

    func workout(id: String, frozenOriginal: Bool, for user: UserID) async throws -> WorkoutDetailPayload? {
        guard !frozenOriginal else { throw SkillLedgerContinuationError.unsupported }
        return try await workout(id: id, for: user)
    }
    func frozenWorkoutIDs(among ids: [String], for user: UserID) async throws -> Set<String> { [] }
    func removeWorkout(id: String, for user: UserID) async throws -> Bool { throw WorkoutRemovalError.unavailable }
}

/// Read-only insertion-ordered workout Energy debits. The sequence cursor is
/// distinct from each debit's effective date so delayed ingest cannot create a
/// gap for a client that was offline.
public protocol WorkoutEnergyDebitStore: Sendable {
    func debits(
        after sequence: Int64,
        limit: Int,
        for user: UserID
    ) async throws -> RecoveryEnergyWorkoutDebitPagePayload
}

/// The append-only feed of workout cost revisions (rules v2 withdrawn,
/// 14 Oct 2026), paged by revision sequence like the debit feed.
public protocol WorkoutEnergyCostRevisionStore: Sendable {
    func revisions(
        after sequence: Int64,
        limit: Int,
        for user: UserID
    ) async throws -> RecoveryEnergyWorkoutCostRevisionPagePayload
}

/// Result of a scoped, idempotent derived Energy snapshot upload.
public enum RecoveryEnergySnapshotStoreResult: Sendable, Equatable {
    case stored(RecoveryEnergySnapshotReceiptPayload)
    case duplicate(RecoveryEnergySnapshotReceiptPayload)
    case conflict
    /// Another ledger keeps this player's Energy and this one may not take
    /// over yet, or carried on from a reading that is no longer the newest.
    case keptElsewhere
    /// A fixed, privacy-safe reason; never request content or an identifier.
    case invalid(String)
}

public protocol RecoveryEnergySnapshotStore: Sendable {
    func store(_ payload: RecoveryEnergySnapshotUploadPayload, body: Data, receivedAt: Date,
               for user: UserID) async throws -> RecoveryEnergySnapshotStoreResult
    /// Who keeps this player's Energy, and the reading to carry on from.
    func reading(for user: UserID) async throws -> RecoveryEnergyReadingPayload
}

/// Result of the narrow, idempotent Energy-XP write boundary.
public enum WorkoutEnergyXPApplyResult: Sendable, Equatable {
    case applied(RecoveryEnergyXPOutcomePayload)
    case duplicate(RecoveryEnergyXPOutcomePayload)
    /// Recovery evidence was unavailable before the server-owned deadline.
    /// The durable outcome is deliberately still pending.
    case pending(RecoveryEnergyXPOutcomePayload)
    case conflict
    case stale
    case invalid
    case notFound
}

/// Server-owned pending challenges and finalized multiplier outcomes. The
/// client can submit only a bounded derived Energy attestation; raw health data
/// has no API or storage path here.
public protocol WorkoutEnergyXPStore: Sendable {
    func pendingChallenges(limit: Int, for user: UserID) async throws
        -> RecoveryEnergyXPChallengeListPayload

    func apply(
        _ attestation: RecoveryEnergyXPAttestationPayload,
        for user: UserID
    ) async throws -> WorkoutEnergyXPApplyResult
}

/// Result of one bounded server-side deadline sweep. The scanner needs only a
/// count and continuation bit; workout identifiers and all device evidence stay
/// out of service logs.
public struct WorkoutEnergyXPTimeoutBatch: Sendable, Equatable {
    public let finalizedCount: Int
    public let hasMore: Bool

    public init(finalizedCount: Int, hasMore: Bool) {
        precondition(finalizedCount >= 0)
        self.finalizedCount = finalizedCount
        self.hasMore = hasMore
    }
}

/// Narrow lifecycle boundary for server-owned neutral fallback. Keeping this
/// separate from the phone write protocol lets route fakes remain read/write
/// focused and makes it impossible for a client payload to drive a sweep.
/// Deliberately not user-scoped. This is a background sweep that must
/// finalise every expired outcome regardless of whose it is; scoping it to one
/// account would leave other accounts pending forever.
public protocol WorkoutEnergyXPTimeoutStore: Sendable {
    func finalizeExpired(
        at now: Date,
        limit: Int
    ) async throws -> WorkoutEnergyXPTimeoutBatch
}

/// Stable position in one finite pass. Rows added after upperRowID wait for
/// the next cadence; unchanged and failed rows still advance afterRowID.
public struct RecoveryEnergyCheckCursor: Sendable, Equatable {
    public let afterRowID: Int64
    public let upperRowID: Int64
    public init(afterRowID: Int64, upperRowID: Int64) {
        self.afterRowID = afterRowID
        self.upperRowID = upperRowID
    }
}

public struct RecoveryEnergyCheckBatch: Sendable, Equatable {
    public let attemptedCount: Int
    public let changedCount: Int
    public let continuation: RecoveryEnergyCheckCursor?
    public init(attemptedCount: Int, changedCount: Int, continuation: RecoveryEnergyCheckCursor?) {
        precondition(attemptedCount >= 0 && changedCount >= 0 && changedCount <= attemptedCount)
        self.attemptedCount = attemptedCount
        self.changedCount = changedCount
        self.continuation = continuation
    }
}

/// All accounts are scanned; each individual mutation remains account scoped.
/// Continuation measures attempts, never changed tiers, so inert rows cannot
/// repeatedly occupy the first page.
public protocol RecoveryEnergyCheckSweepStore: Sendable {
    func reestimateOpen(at now: Date, limit: Int, cursor: RecoveryEnergyCheckCursor?) async throws -> RecoveryEnergyCheckBatch
}

/// Retain the server-facing name while sharing the saved wire policy with clients.
public typealias WorkoutXPFinalizationPolicy = IronroadCore.WorkoutXPFinalizationPolicy

public struct WorkoutEnergyXPDeadlinePolicy: Sendable, Equatable {
    public let gracePeriodSeconds: TimeInterval
    public let scanInterval: Duration
    public let scanBatchLimit: Int

    public init(
        gracePeriodSeconds: TimeInterval = 24 * 60 * 60,
        scanInterval: Duration = .seconds(5 * 60),
        scanBatchLimit: Int = 100
    ) {
        precondition(
            gracePeriodSeconds.isFinite && gracePeriodSeconds > 0,
            "Energy XP grace period must be finite and positive."
        )
        precondition(
            scanInterval > .zero,
            "Energy XP timeout scan interval must be positive."
        )
        precondition(
            (1...100).contains(scanBatchLimit),
            "Energy XP timeout batch limit must be between 1 and 100."
        )
        self.gracePeriodSeconds = gracePeriodSeconds
        self.scanInterval = scanInterval
        self.scanBatchLimit = scanBatchLimit
    }

    public static let `default` = WorkoutEnergyXPDeadlinePolicy()
}

public struct WorkoutEnergyXPConstants: Sendable, Equatable {
    public let defaultLimit: Int
    public let maximumLimit: Int
    public let maximumBodyBytes: Int

    public init(
        defaultLimit: Int = 50,
        maximumLimit: Int = 100,
        maximumBodyBytes: Int = 8 * 1024
    ) {
        precondition(defaultLimit > 0)
        precondition(maximumLimit >= defaultLimit && maximumLimit <= 100)
        precondition(maximumBodyBytes >= 1_024 && maximumBodyBytes <= 64 * 1024)
        self.defaultLimit = defaultLimit
        self.maximumLimit = maximumLimit
        self.maximumBodyBytes = maximumBodyBytes
    }

    public static let `default` = WorkoutEnergyXPConstants()
}

public struct WorkoutEnergyDebitConstants: Sendable, Equatable {
    public let defaultLimit: Int
    public let maximumLimit: Int

    public init(defaultLimit: Int = 50, maximumLimit: Int = 100) {
        precondition(defaultLimit > 0)
        precondition(maximumLimit >= defaultLimit)
        precondition(maximumLimit <= 100)
        self.defaultLimit = defaultLimit
        self.maximumLimit = maximumLimit
    }

    public static let `default` = WorkoutEnergyDebitConstants()
}

/// One bounded page from the append-only XP ledger. The bound counts awards,
/// not rendered rows: all exercise occurrences from a selected workout remain
/// together, so a response never cuts an immutable trace in half.
public struct SkillLedgerPage: Sendable, Equatable {
    public let entries: [SkillLedgerEntryPayload]
    public let hasMore: Bool
    public let nextCursor: String?
    public let weeklyXP: [WeeklyXPPayload]?
    public let todayXP: Double?
    public init(entries: [SkillLedgerEntryPayload], hasMore: Bool, nextCursor: String? = nil,
                weeklyXP: [WeeklyXPPayload]? = nil, todayXP: Double? = nil) {
        self.entries = entries; self.hasMore = hasMore; self.nextCursor = nextCursor
        self.weeklyXP = weeklyXP; self.todayXP = todayXP
    }
}

public enum SkillLedgerContinuationError: Error { case invalidCursor, unsupported }

/// Read-only skill history, kept separate from the append-only write protocol.
///
/// `includeDecayEvents` is the ledger's own capability gate
/// (`nt-decay-warning-ux`, blocker fix): an older client that has never
/// heard of a decay row, and never sends the opt-in header, must keep
/// getting exactly the awards it always got — never a `"decay"`-kind row it
/// has no rendering for. The route, not the store, decides this from the
/// request header, the same shape as `X-Ironroad-Decay-Forecast` on `/skills`.
public protocol SkillLedgerStore: Sendable {
    func entries(for skill: Skill, awardLimit: Int, includeDecayEvents: Bool, user: UserID) async throws -> SkillLedgerPage
    func entries(for skill: Skill, awardLimit: Int, includeDecayEvents: Bool, after: String?, user: UserID) async throws -> SkillLedgerPage
}
public extension SkillLedgerStore {
    func entries(for skill: Skill, awardLimit: Int, includeDecayEvents: Bool, after: String?, user: UserID) async throws -> SkillLedgerPage {
        guard after == nil else { throw SkillLedgerContinuationError.unsupported }
        return try await entries(for: skill, awardLimit: awardLimit, includeDecayEvents: includeDecayEvents, user: user)
    }
}

public struct SkillLedgerConstants: Sendable, Equatable {
    public var defaultAwardLimit: Int
    public var maximumAwardLimit: Int

    public init(defaultAwardLimit: Int = 50, maximumAwardLimit: Int = 100) {
        precondition(defaultAwardLimit > 0)
        precondition(maximumAwardLimit >= defaultAwardLimit)
        self.defaultAwardLimit = defaultAwardLimit
        self.maximumAwardLimit = maximumAwardLimit
    }

    public static let `default` = SkillLedgerConstants()
}

/// Tunable bounds and numeric tolerance at the workout-history boundary.
public struct WorkoutHistoryConstants: Sendable, Equatable {
    public var recentWorkoutLimit: Int
    public var maximumWorkoutIDLength: Int
    public var reconciliationAbsoluteTolerance: Double
    public var reconciliationRelativeTolerance: Double

    public init(
        recentWorkoutLimit: Int = 50,
        maximumWorkoutIDLength: Int = 256,
        reconciliationAbsoluteTolerance: Double = 1e-8,
        reconciliationRelativeTolerance: Double = 1e-12
    ) {
        self.recentWorkoutLimit = recentWorkoutLimit
        self.maximumWorkoutIDLength = maximumWorkoutIDLength
        self.reconciliationAbsoluteTolerance = reconciliationAbsoluteTolerance
        self.reconciliationRelativeTolerance = reconciliationRelativeTolerance
    }

    public static let `default` = WorkoutHistoryConstants()

    public func reconciles(_ first: Double, _ second: Double) -> Bool {
        let permitted = max(
            reconciliationAbsoluteTolerance,
            max(abs(first), abs(second)) * reconciliationRelativeTolerance
        )
        return abs(first - second) <= permitted
    }
}

public struct DuplicateXPAppend: Error, Equatable, CustomStringConvertible {
    public let workoutID: String
    public let kind: XPKind

    public init(workoutID: String, kind: XPKind) {
        self.workoutID = workoutID
        self.kind = kind
    }

    public var description: String {
        "XP for workout \(workoutID) (\(kind.rawValue)) has already been recorded."
    }
}

/// Rejected before any append is recorded. SQLite implementations should call
/// the same validator as the in-memory store so test and production boundaries
/// cannot drift.
public struct InvalidXPAppend: Error, Equatable, CustomStringConvertible {
    public let skill: Skill
    public let xp: Double

    public init(skill: Skill, xp: Double) {
        self.skill = skill
        self.xp = xp
    }

    public var description: String {
        "XP for \(skill.displayName) must be finite and non-negative; received \(xp)."
    }
}

/// Validate values before an append-only boundary is crossed.
public func validateXPForAppend(_ xpBySkill: [Skill: Double]) throws {
    for skill in Skill.allCases {
        guard let xp = xpBySkill[skill] else { continue }
        guard xp.isFinite, xp >= 0 else {
            throw InvalidXPAppend(skill: skill, xp: xp)
        }
    }
}

/// Result of one attempted spend against the append-only journey log.
public enum JourneySpendResult: Sendable, Equatable {
    /// `JourneySpendResponsePayload`, not `JourneyStatePayload`: this route's
    /// success shape now also carries `arrivals` (Decision 6 of
    /// `docs/superpowers/plans/2026-09-06-node-behaviours.md`), while every
    /// field the old shape carried is kept under the same name.
    case spent(JourneySpendResponsePayload)
    /// `ordinal` was not exactly one past the log's last entry: either a
    /// retry of an already-recorded spend, or a client got out of sequence.
    /// Or `fromLeg` was not where the traveller stands: the client has not
    /// heard of a knock-out.
    case wrongOrdinal
    case insufficientMovePoints
    case unknownRegion
    /// `toLeg` was not strictly ahead of the current position, or past the
    /// region's authored leg count. Or the walk goes into a fork without saying
    /// which way, or down one that is closed.
    case invalidLeg
    /// A fight is open, and the road is closed until it is won, lost or fled.
    case fightOpen
}

/// The map's read model and its one genuinely new persisted state: an
/// append-only spend log. Move Points and position are both projections —
/// the first derived from finalised XP awards and the spend log, the second
/// from the spend log, campfire rests and knock-outs — so deleting this
/// store's rows loses no skill level and no earned XP.
public protocol JourneyStore: Sendable {
    /// Makes the region that the player's last boss has earned them, if it is
    /// not there yet. The win does not wait for it, so whatever asks about the
    /// road calls this first.
    func openNextRegion(for user: UserID) async throws

    func state(for user: UserID) async throws -> JourneyStatePayload

    /// The region the player is in, as the world contract writes one down
    /// (Appendix B): the text whose hash is `state`'s `regionDocument.sha256`.
    func regionDocument(for user: UserID) async throws -> String

    /// `fromLeg` is the leg the client priced the walk from, or nil from one
    /// that does not say. `shortcuts` are the ids of the short cuts it takes,
    /// and `ways` those of the way at each fork it is the first walk into. That
    /// closes the other for good.
    func spend(
        regionID: String,
        fromLeg: Int?,
        toLeg: Int,
        by shortcuts: [String],
        through ways: [String],
        ordinal: Int64,
        at date: Date,
        for user: UserID
    ) async throws -> JourneySpendResult

    /// The kinds of country the player has walked a leg of, on every road of
    /// theirs: `WorldBiome` ids.
    func walkedBiomes(for user: UserID) async throws -> Set<String>
}

/// The outcome of one `POST /awards/derived` attempt, keyed on the client's
/// `awardID`. `.duplicate` and `.recorded` both carry the affected skill's
/// totals *after* the append, so the route can build `skillAfter` without a
/// second read, and the base XP the award was paid. A `.duplicate` of 0 is a
/// sitting other awards already cover, or a day already at its limit; it, like
/// `.conflict`, writes nothing.
public enum DerivedAwardRecordResult: Sendable, Equatable {
    case recorded(SkillTotals, xp: Double)
    case duplicate(SkillTotals, xp: Double)
    case conflict
}

/// Records a HealthKit-derived award the way a scored Hevy workout is
/// recorded — an `xp_award` marker, a `workout_log` row and one `earned`
/// `xp_event` row — so every existing projection (`/skills`, the Adventure
/// Log, Atrophy's grace, muscle memory) is already correct for it. `source`
/// is the registry entry `DerivedAwards.validate` already resolved, so the
/// store never has to re-look it up or re-trust client-supplied text.
public protocol DerivedAwardStore: Sendable {
    func record(
        _ request: DerivedAwardRequest,
        source: DerivedAwardSource,
        receivedAt: Date,
        for user: UserID
    ) async throws -> DerivedAwardRecordResult

    /// `v23-scoring-version`: production also stamps the version this award
    /// was recorded under (`derived_award.scoring_version` and
    /// `workout_log.scoring_version`), so a later replay (S1) can score it
    /// under exactly those rules. A store predating this — every existing
    /// test double — keeps its original four-argument implementation
    /// unchanged; the default below discards the version and calls through
    /// to it.
    func record(
        _ request: DerivedAwardRequest,
        source: DerivedAwardSource,
        receivedAt: Date,
        scoringVersion: Int,
        for user: UserID
    ) async throws -> DerivedAwardRecordResult
}

public extension DerivedAwardStore {
    func record(
        _ request: DerivedAwardRequest,
        source: DerivedAwardSource,
        receivedAt: Date,
        scoringVersion _: Int,
        for user: UserID
    ) async throws -> DerivedAwardRecordResult {
        try await record(request, source: source, receivedAt: receivedAt, for: user)
    }
}

/// The outcome of one Health activity submission. Stage 3: founds the activity
/// and credits its XP now, but rolls no one-off reward — stage 4 settles every
/// activity once, from order-free inputs, so the loot is the same whichever
/// app's record arrives first (owner decision 2, 27 September 2026).
///
/// `duplicate` is an outing already recorded, under this `submissionID` or by
/// another device under its own; the receipt names the one that was sent.
/// `conflict` is a different outing under an ID already used.
public enum HealthActivityRecordResult: Sendable, Equatable {
    case recorded(HealthActivityReceiptPayload)
    case duplicate(HealthActivityReceiptPayload)
    case conflict
}

public protocol HealthActivityStore: Sendable {
    func record(
        _ submission: HealthActivitySubmission,
        record: ActivityRecord,
        receivedAt: Date,
        for user: UserID
    ) async throws -> HealthActivityRecordResult
}

/// `POST /activities/questions/{recordID}/answer` (stage 4 Task 7). Mirrors
/// persistence's own internal `ActivityAnswerOutcome` one-for-one; kept as a
/// separate public type here because `IronroadServer` may not depend on
/// `IronroadPersistence` — the concrete store translates between the two.
public enum ActivityAnswerOutcome: Sendable, Equatable {
    case answered(ActivityAnswerReceiptPayload)
    case duplicate(ActivityAnswerReceiptPayload)
    case conflict
    case notFound
}

public protocol ActivityAnswerStore: Sendable {
    func answer(
        recordID: String,
        _ request: ActivityAnswerRequest,
        answeredAt: Date,
        for user: UserID
    ) async throws -> ActivityAnswerOutcome
}

/// The settlement sweep's store seam (stage 4 Task 5): periodically settles
/// every activity that has become complete or reached its own deadline and
/// that no in-transaction link or answer has already settled inline.
public protocol ActivitySettlementStore: Sendable {
    func settleDue(now: Date, for user: UserID) async throws -> Int
}

/// Read-only skill-pet projection: `GET /pets`. A pet is won by the roll
/// `WorkoutScoreStore`'s pet-rolling `commit` overload persists beside a
/// scored workout's award; nothing behind this protocol is ever written, and
/// like the collection log and strength standards, there is no "mark
/// complete" affordance — a pet, once won, is never removed or updated.
public protocol SkillPetStore: Sendable {
    func pets(for user: UserID) async throws -> SkillPetsPayload
}

/// `POST /drops/{workoutID}/open`'s outcome.
public enum SessionDropOpenResult: Sendable, Equatable {
    /// Includes the no-op case of a workout that rolled nothing at all
    /// (`items` empty, `duplicate` false) and a repeat open of an
    /// already-credited bundle (`duplicate` true).
    case opened(OpenDropsResponse)
    /// The workout's Energy XP outcome is not yet terminal.
    case pending
    /// No such workout for this user — unknown, or another user's.
    case unknownWorkout
}

/// Read and open side of the session loot table `it-drop-table` rolls beside
/// every scored workout's award (`WorkoutScoreStore`'s `sessionDrops:`
/// commit parameter). Nothing behind this protocol ever rolls anything; it
/// only reads what was written and, on open, credits the bag.
public protocol SessionDropStore: Sendable {
    func list(for user: UserID) async throws -> SessionDropsPayload

    func open(
        workoutID: String,
        at date: Date,
        for user: UserID
    ) async throws -> SessionDropOpenResult
}

/// Why a replay ran, stamped on the `projection_run` row (`v23-scoring-version`,
/// Decision 2). The CHECK constraint on `projection_run.reason` names these
/// raw values, and `rescore`'s raw value is its own case name —
/// there is no separate literal to keep in step with the constraint.
public enum ProjectionReason: String, Sendable, Equatable, CaseIterable {
    case hevyImport = "hevy_import"
    case derivedAward = "derived_award"
    case hevyEdit = "hevy_edit"
    case hevyDelete = "hevy_delete"
    case weighIn = "weigh_in"
    case rescore
    case devReplay = "dev_replay"
    case energyFinalized = "energy_finalized"
    case decayEvaluation = "decay_evaluation"
    /// Stage 4: linking or answering "Same activity?" re-prices an activity
    /// under its stamped rules and replays from its own time (D5).
    case activityRevision = "activity_revision"
    /// Stage 4: an activity's loot is rolled exactly once, at settlement.
    case activitySettlement = "activity_settlement"
}

/// What one `ProjectionStore.replay` call did. `levelsChanged` carries only
/// the skills whose level actually moved between the totals read just before
/// the rewrite and just after it, in the same transaction.
///
/// `Equatable` is hand-written rather than synthesized: `[Skill: (before:
/// Int, after: Int)]`'s value is a bare tuple, which never conforms to
/// `Equatable` as a protocol (only ever gaining the free-standing `==`
/// operator for its arity), so `Dictionary`'s own conditional conformance —
/// which needs `Value: Equatable` — cannot apply and the compiler has
/// nothing to synthesize from.
public struct ProjectionRunReceipt: Sendable, Equatable {
    public let runID: Int64
    public let workoutsReplayed: Int
    public let levelsChanged: [Skill: (before: Int, after: Int)]

    public init(
        runID: Int64,
        workoutsReplayed: Int,
        levelsChanged: [Skill: (before: Int, after: Int)]
    ) {
        self.runID = runID
        self.workoutsReplayed = workoutsReplayed
        self.levelsChanged = levelsChanged
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        guard lhs.runID == rhs.runID, lhs.workoutsReplayed == rhs.workoutsReplayed,
              lhs.levelsChanged.count == rhs.levelsChanged.count
        else { return false }
        for (skill, value) in lhs.levelsChanged {
            guard let other = rhs.levelsChanged[skill],
                  other.before == value.before, other.after == value.after
            else { return false }
        }
        return true
    }
}

/// The materialiser: turns `Projection.replay`'s pure fold into the rows
/// every read path already trusts (`xp_event`, `muscle_memory_event`,
/// `workout_set_xp`, `skill_decay_event`, `rolling_best`), rewriting only
/// from the anchor forward and leaving every world-state table — journeys,
/// fights, the bag, the shop, pets, drops — untouched
/// (`SQLiteProjectionStoreTests.worldStateNeverReplays`, Decision 4).
public protocol ProjectionStore: Sendable {
    func replay(
        fromDate anchor: Date?,
        reason: ProjectionReason,
        now: Date,
        for user: UserID
    ) async throws -> ProjectionRunReceipt

    func rescore(toScoringVersion: Int, operationID: String, now: Date, for user: UserID) async throws -> ProjectionRunReceipt
}

public enum ProjectionOperationError: Error, Equatable, Sendable {
    case invalidOperationID
    case operationConflict
    case unavailable
}

/// Also called by the administrative CLI before it opens a database.
public enum ProjectionOperations {
    public static func validateRescore(toScoringVersion: Int, operationID: String) throws {
        guard ScoringVersion.supported(id: toScoringVersion) != nil else {
            throw Projection.Error.unsupportedScoringVersion(toScoringVersion)
        }
        guard isValidOperationID(operationID) else { throw ProjectionOperationError.invalidOperationID }
    }

    /// 1–128 ASCII letters, digits, `.`, `_` and `-`: the one shape every
    /// named operator operation takes.
    public static func isValidOperationID(_ operationID: String) -> Bool {
        let characters = Array(operationID.utf8)
        return (1...128).contains(characters.count) && characters.allSatisfy {
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
                || $0 == 45 || $0 == 46 || $0 == 95
        }
    }
}

public extension ProjectionStore {
    func rescore(toScoringVersion: Int, operationID: String, now: Date, for user: UserID) async throws -> ProjectionRunReceipt {
        throw ProjectionOperationError.unavailable
    }
}

public actor InMemoryRollingBestStore: RollingBestStore {
    // Keyed by user rather than flattened, so a test that leaks across users
    // fails here rather than passing because there happens to be only one.
    private var storage: [UserID: [String: LiftingXP.RollingBest]] = [:]

    public init() {}

    public func bests(
        forExerciseIDs ids: [String],
        for user: UserID
    ) -> [String: LiftingXP.RollingBest] {
        let requested = Set(ids)
        return (storage[user] ?? [:]).filter { requested.contains($0.key) }
    }

    public func save(_ bests: [String: LiftingXP.RollingBest], for user: UserID) {
        for (id, best) in bests {
            storage[user, default: [:]][id] = best
        }
    }
}

public actor InMemorySkillXPStore: SkillXPStore {
    private struct Entry: Sendable {
        let user: UserID
        let skill: Skill
        let xp: Double
        let kind: XPKind
    }

    private struct AwardKey: Hashable, Sendable {
        let user: UserID
        let workoutID: String
        let kind: XPKind
    }

    private var entries: [Entry] = []
    private var recordedAwards: Set<AwardKey> = []

    public init() {}

    public func append(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        for user: UserID
    ) throws {
        try validateXPForAppend(xpBySkill)

        // Ensure adding individually valid values cannot overflow a total and
        // later make the API's JSON encoding fail.
        for (skill, xp) in xpBySkill {
            let existing = entries.lazy
                .filter { $0.user == user && $0.skill == skill }
                .reduce(0.0) { $0 + $1.xp }
            guard (existing + xp).isFinite else {
                throw InvalidXPAppend(skill: skill, xp: xp)
            }
        }

        let key = AwardKey(user: user, workoutID: workoutID, kind: kind)
        guard recordedAwards.insert(key).inserted else {
            throw DuplicateXPAppend(workoutID: workoutID, kind: kind)
        }

        for (skill, xp) in xpBySkill {
            entries.append(Entry(user: user, skill: skill, xp: xp, kind: kind))
        }
    }

    public func totals(for user: UserID) -> [SkillTotals] {
        Skill.allCases.map { skill in
            let skillEntries = entries.filter { $0.user == user && $0.skill == skill }
            return SkillTotals(
                skill: skill,
                earned: skillEntries
                    .filter { $0.kind == .earned }
                    .reduce(0) { $0 + $1.xp },
                granted: skillEntries
                    .filter { $0.kind == .granted }
                    .reduce(0) { $0 + $1.xp }
            )
        }
    }
}
