import Foundation

/// The neutral, descriptive state attached to a whole-number Energy balance.
public enum RecoveryEnergyBand: String, Codable, Sendable, Equatable, CaseIterable {
    case energized
    case ready
    case recovering
    case low

    public var displayName: String {
        switch self {
        case .energized: "Energized"
        case .ready: "Ready"
        case .recovering: "Recovering"
        case .low: "Low"
        }
    }
}

/// Versioned constants for Energy calculations.
///
/// Keeping these in one value makes a future formula change explicit. A
/// workout debit always retains the formula version that produced it, so old
/// workouts are never recalculated under newer constants.
public struct RecoveryEnergyRules: Sendable, Equatable {
    public let schemaVersion: Int
    public let workoutFormulaVersion: Int
    public let minimumBalance: Int
    public let maximumBalance: Int
    public let initialBalance: Int
    public let fallbackWorkoutCost: Int
    public let minimumWorkoutCost: Int
    public let maximumWorkoutCost: Int
    public let passiveInterval: TimeInterval
    public let passivePointsPerInterval: Int
    public let sleepDurationTarget: TimeInterval
    public let sleepDurationMaximumPoints: Int
    public let sleepContinuityMaximumPoints: Int
    public let deepSleepBonusThreshold: TimeInterval
    public let deepSleepBonusMultiplierNumerator: Int
    public let deepSleepBonusMultiplierDenominator: Int
    /// Effort cost (formula v2): a workout whose effort equals the player's
    /// recent median costs this many points. `nil` keeps the duration formula.
    public let effortReferenceCost: Int?
    /// The reference median uses at most this many previous sessions...
    public let effortReferenceSessionCount: Int
    /// ...started within this window before the workout...
    public let effortReferenceWindow: TimeInterval
    /// ...and needs at least this many of them, otherwise v1 duration cost.
    public let effortReferenceMinimumSessions: Int
    /// Points credited by the "standard night" each local 07:00 while Sleep
    /// recovery is off. Zero means the era has no standard night (v1, v2).
    public let assumedNightPoints: Int

    public init(
        schemaVersion: Int = 1,
        workoutFormulaVersion: Int = 1,
        minimumBalance: Int = 0,
        maximumBalance: Int = 100,
        initialBalance: Int = 100,
        fallbackWorkoutCost: Int = 15,
        minimumWorkoutCost: Int = 8,
        maximumWorkoutCost: Int = 35,
        passiveInterval: TimeInterval = 3 * 60 * 60,
        passivePointsPerInterval: Int = 1,
        sleepDurationTarget: TimeInterval = 8 * 60 * 60,
        sleepDurationMaximumPoints: Int = 24,
        sleepContinuityMaximumPoints: Int = 4,
        deepSleepBonusThreshold: TimeInterval = 90 * 60,
        deepSleepBonusMultiplierNumerator: Int = 11,
        deepSleepBonusMultiplierDenominator: Int = 10,
        effortReferenceCost: Int? = nil,
        effortReferenceSessionCount: Int = 10,
        effortReferenceWindow: TimeInterval = 42 * 86_400,
        effortReferenceMinimumSessions: Int = 3,
        assumedNightPoints: Int = 0
    ) {
        precondition(schemaVersion > 0)
        precondition(workoutFormulaVersion > 0)
        // v1 is bounded 0...100. Later versions may allow a small debt below
        // zero and, with effort cost, a single debit larger than the range.
        precondition(minimumBalance <= 0 && maximumBalance == 100)
        precondition(minimumBalance == 0 || schemaVersion > 1)
        precondition((0...maximumBalance).contains(initialBalance))
        precondition(minimumWorkoutCost >= 0)
        precondition(maximumWorkoutCost >= minimumWorkoutCost)
        precondition(
            maximumWorkoutCost <= maximumBalance
                || (effortReferenceCost != nil && maximumWorkoutCost <= 2 * maximumBalance)
        )
        precondition(effortReferenceCost.map { $0 > 0 } ?? true)
        precondition(effortReferenceSessionCount > 0)
        precondition(effortReferenceWindow.isFinite && effortReferenceWindow > 0)
        precondition((1...effortReferenceSessionCount).contains(effortReferenceMinimumSessions))
        precondition((minimumWorkoutCost...maximumWorkoutCost).contains(fallbackWorkoutCost))
        precondition(passiveInterval.isFinite && passiveInterval > 0)
        precondition(passivePointsPerInterval > 0)
        precondition(passivePointsPerInterval <= maximumBalance)
        precondition(sleepDurationTarget.isFinite && sleepDurationTarget > 0)
        precondition(sleepDurationMaximumPoints > 0)
        precondition(sleepContinuityMaximumPoints >= 0)
        // Only v3 onward may credit a night nobody measured; v1 and v2 never did.
        precondition(
            assumedNightPoints == 0
                || (schemaVersion >= 3
                    && assumedNightPoints <= sleepDurationMaximumPoints + sleepContinuityMaximumPoints)
        )
        precondition(deepSleepBonusThreshold.isFinite && deepSleepBonusThreshold > 0)
        precondition(deepSleepBonusMultiplierDenominator > 0)
        precondition(
            deepSleepBonusMultiplierNumerator
                >= deepSleepBonusMultiplierDenominator
        )
        precondition(
            sleepDurationMaximumPoints + sleepContinuityMaximumPoints
                <= maximumBalance
        )

        self.schemaVersion = schemaVersion
        self.workoutFormulaVersion = workoutFormulaVersion
        self.minimumBalance = minimumBalance
        self.maximumBalance = maximumBalance
        self.initialBalance = initialBalance
        self.fallbackWorkoutCost = fallbackWorkoutCost
        self.minimumWorkoutCost = minimumWorkoutCost
        self.maximumWorkoutCost = maximumWorkoutCost
        self.passiveInterval = passiveInterval
        self.passivePointsPerInterval = passivePointsPerInterval
        self.sleepDurationTarget = sleepDurationTarget
        self.sleepDurationMaximumPoints = sleepDurationMaximumPoints
        self.sleepContinuityMaximumPoints = sleepContinuityMaximumPoints
        self.deepSleepBonusThreshold = deepSleepBonusThreshold
        self.deepSleepBonusMultiplierNumerator = deepSleepBonusMultiplierNumerator
        self.deepSleepBonusMultiplierDenominator = deepSleepBonusMultiplierDenominator
        self.effortReferenceCost = effortReferenceCost
        self.effortReferenceSessionCount = effortReferenceSessionCount
        self.effortReferenceWindow = effortReferenceWindow
        self.effortReferenceMinimumSessions = effortReferenceMinimumSessions
        self.assumedNightPoints = assumedNightPoints
    }

    /// Frozen rules used by every schema-v1 ledger. Keep this value available
    /// after a future default changes so an in-flight v1 workout can still be
    /// replayed under the rules the server issued with its challenge.
    public static let v1 = RecoveryEnergyRules(
        schemaVersion: 1,
        workoutFormulaVersion: 1
    )

    /// Rules v2 (TestFlight feedback of 8 Oct 2026; Ollie's decisions of
    /// 10 Oct 2026): effort-based workout cost relative to the player's own
    /// median, Energy debt down to -25, and one passive point per six hours.
    /// Sleep, tiers and XP multipliers are unchanged.
    public static let v2 = RecoveryEnergyRules(
        schemaVersion: 2,
        workoutFormulaVersion: 2,
        minimumBalance: -25,
        minimumWorkoutCost: 2,
        maximumWorkoutCost: 150,
        passiveInterval: 6 * 60 * 60,
        effortReferenceCost: 110
    )

    /// Rules v3 (Ollie, 14 Oct 2026): v2's heavy effort drain punished split
    /// routines, so workout cost and passive recovery return to v1's duration
    /// price and one point per three hours. The -25 floor stays so stored
    /// balances need no migration. A night nobody measured counts as a
    /// standard 8 hours: `sleepRestoration` gives 24 for 8 h with unknown
    /// awake time.
    public static let v3 = RecoveryEnergyRules(
        schemaVersion: 3,
        workoutFormulaVersion: 1,
        minimumBalance: -25,
        assumedNightPoints: 24
    )

    /// The wire and storage default for payloads that omit a version. Which
    /// rules apply at a moment is decided by `RecoveryEnergyRulesSchedule`.
    public static let `default` = v1

    public static let allSupported = [v1, v2, v3]

    public static func supported(schemaVersion: Int) -> Self? {
        allSupported.first { $0.schemaVersion == schemaVersion }
    }

    public static func supported(workoutFormulaVersion: Int) -> Self? {
        // v3 reuses formula 1, so the earliest rules win and v1 stays the answer.
        allSupported.first { $0.workoutFormulaVersion == workoutFormulaVersion }
    }

    /// Every balance any supported version can produce. Durable boundaries
    /// (snapshots, attestations, the Watch replica, server columns) accept
    /// this range so a ledger can cross a rules switch in either direction.
    public static let supportedBalanceRange: ClosedRange<Int> =
        allSupported.map(\.minimumBalance).min()!...allSupported.map(\.maximumBalance).max()!

    /// The largest workout debit any supported formula can request.
    public static let supportedMaximumWorkoutCost =
        allSupported.map { max($0.maximumWorkoutCost, $0.maximumBalance) }.max()!

    /// Validation bounds for ledger rows whose era is unknown, such as the
    /// Watch replica: a superset of every supported version's bounds.
    static let widestEventBounds = RecoveryEnergyRules.v2

    var maximumWorkoutDebit: Int {
        max(maximumBalance - minimumBalance, maximumWorkoutCost)
    }

    public var passiveDetail: String {
        switch passiveInterval {
        case 3 * 60 * 60: "Three hours elapsed"
        case 6 * 60 * 60: "Six hours elapsed"
        default: "\(Int(passiveInterval / 3_600)) hours elapsed"
        }
    }
}

/// Validation failures at a durable Energy boundary.
public enum RecoveryEnergyValidationError: Error, Sendable, Equatable {
    case unsupportedSchemaVersion(Int)
    case invalidEventID
    case invalidEventDate
    case invalidEventTitle
    case invalidRequestedDelta(id: String)
    case invalidSleepDuration(id: String)
    case contradictoryImmutableEvent(id: String)
    case sleepCorrectionRequiresSleep
    case invalidWorkoutID
    case unknownWorkout(String)
    case invalidWorkoutDate
    case invalidWorkoutTitle
    case invalidWorkoutCost(Int)
    case invalidFormulaVersion(Int)
    case invalidSequence(Int64)
    case invalidCursor(Int64)
    case nonAscendingSequence
    case cursorDoesNotMatchPage
}

/// An immutable, server-authored workout debit intent.
///
/// This stores the requested cost, not a balance change. Only the iPhone has
/// the local recovery events needed to calculate how much of the request can
/// actually be applied after clamping.
public struct RecoveryEnergyWorkoutDebit: Codable, Sendable, Equatable, Identifiable {
    public let workoutID: String
    /// The authoritative Hevy start boundary used for pre-workout XP. Legacy
    /// debits may omit it; those workouts must finalize neutrally.
    public let startedAt: Date?
    public let occurredAt: Date
    public let title: String
    public let cost: Int
    public let formulaVersion: Int
    /// Formula v2 audit fields: this workout's pre-modifier XP and the median
    /// of the reference sessions. Absent for v1 and duration fallbacks.
    public let effortXP: Double?
    public let effortReferenceXP: Double?

    public var id: String { "workout:\(workoutID)" }

    public init(
        workoutID: String,
        startedAt: Date? = nil,
        occurredAt: Date,
        title: String,
        cost: Int,
        formulaVersion: Int,
        effortXP: Double? = nil,
        effortReferenceXP: Double? = nil
    ) {
        self.workoutID = workoutID
        self.startedAt = startedAt
        self.occurredAt = occurredAt
        self.title = title
        self.cost = cost
        self.formulaVersion = formulaVersion
        self.effortXP = effortXP
        self.effortReferenceXP = effortReferenceXP
    }

    public var event: RecoveryEnergyEvent {
        RecoveryEnergyEvent(
            id: id,
            kind: .workout,
            effectiveAt: occurredAt,
            requestedDelta: -cost,
            title: title,
            detail: nil,
            sleepDurationSeconds: nil
        )
    }

    @discardableResult
    public func validated() throws -> Self {
        let trimmedID = workoutID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedID.isEmpty, workoutID.utf8.count <= 256 else {
            throw RecoveryEnergyValidationError.invalidWorkoutID
        }
        guard occurredAt.timeIntervalSince1970.isFinite else {
            throw RecoveryEnergyValidationError.invalidWorkoutDate
        }
        guard startedAt?.timeIntervalSince1970.isFinite != false,
              startedAt.map({ $0 <= occurredAt }) != false else {
            throw RecoveryEnergyValidationError.invalidWorkoutDate
        }
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw RecoveryEnergyValidationError.invalidWorkoutTitle
        }
        let maximumCost = formulaVersion <= RecoveryEnergyRules.v1.workoutFormulaVersion
            ? RecoveryEnergyRules.v1.maximumBalance
            : RecoveryEnergyRules.supportedMaximumWorkoutCost
        guard (0...maximumCost).contains(cost) else {
            throw RecoveryEnergyValidationError.invalidWorkoutCost(cost)
        }
        guard effortXP.map({ $0.isFinite && $0 >= 0 }) != false,
              effortReferenceXP.map({ $0.isFinite && $0 > 0 }) != false else {
            throw RecoveryEnergyValidationError.invalidWorkoutCost(cost)
        }
        guard formulaVersion > 0 else {
            throw RecoveryEnergyValidationError.invalidFormulaVersion(
                formulaVersion
            )
        }
        return self
    }
}

/// One durable Energy source fact. Balances are deliberately absent and are
/// always derived by replay.
public struct RecoveryEnergyEvent: Codable, Sendable, Equatable, Identifiable {
    public enum Kind: String, Codable, Sendable, Equatable, CaseIterable {
        case workout
        case sleep
        case passiveRest
    }

    public let id: String
    public let kind: Kind
    public let effectiveAt: Date
    public let requestedDelta: Int
    public let title: String
    public let detail: String?
    /// A derived total only. Raw sleep intervals and stages never belong here.
    public let sleepDurationSeconds: Int?

    public var isDeepSleepBonus: Bool {
        kind == .sleep && id.hasSuffix(":deep-bonus")
    }

    /// A standard night credited while Sleep recovery is off. It carries no
    /// measured duration and is never a Deep-sleep bonus.
    public var isAssumedNight: Bool {
        kind == .sleep && id.hasPrefix(RecoveryEnergyEvent.assumedNightIDPrefix)
    }

    public static let assumedNightIDPrefix = "sleep:assumed:"

    public init(
        id: String,
        kind: Kind,
        effectiveAt: Date,
        requestedDelta: Int,
        title: String,
        detail: String?,
        sleepDurationSeconds: Int?
    ) {
        self.id = id
        self.kind = kind
        self.effectiveAt = effectiveAt
        self.requestedDelta = requestedDelta
        self.title = title
        self.detail = detail
        self.sleepDurationSeconds = sleepDurationSeconds
    }

    @discardableResult
    public func validated(
        rules: RecoveryEnergyRules = .default
    ) throws -> Self {
        guard !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw RecoveryEnergyValidationError.invalidEventID
        }
        guard effectiveAt.timeIntervalSince1970.isFinite else {
            throw RecoveryEnergyValidationError.invalidEventDate
        }
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw RecoveryEnergyValidationError.invalidEventTitle
        }

        let maximumMagnitude = rules.maximumBalance - rules.minimumBalance
        switch kind {
        case .workout:
            guard requestedDelta <= 0,
                  requestedDelta >= -rules.maximumWorkoutDebit,
                  sleepDurationSeconds == nil
            else {
                throw RecoveryEnergyValidationError.invalidRequestedDelta(id: id)
            }
        case .sleep:
            guard requestedDelta > 0, requestedDelta <= maximumMagnitude else {
                throw RecoveryEnergyValidationError.invalidRequestedDelta(id: id)
            }
            if let sleepDurationSeconds, sleepDurationSeconds <= 0 {
                throw RecoveryEnergyValidationError.invalidSleepDuration(id: id)
            }
        case .passiveRest:
            guard requestedDelta > 0,
                  requestedDelta <= maximumMagnitude,
                  sleepDurationSeconds == nil
            else {
                throw RecoveryEnergyValidationError.invalidRequestedDelta(id: id)
            }
        }
        return self
    }
}

/// A replayed ledger row with the post-clamp change the user actually sees.
public struct RecoveryEnergyLedgerEntry: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let kind: RecoveryEnergyEvent.Kind
    public let effectiveAt: Date
    public let requestedDelta: Int
    public let appliedDelta: Int
    public let balanceBefore: Int
    public let balanceAfter: Int
    public let title: String
    public let detail: String?
    public let sleepDurationSeconds: Int?

    public var isDeepSleepBonus: Bool {
        kind == .sleep && id.hasSuffix(":deep-bonus")
    }

    public var isAssumedNight: Bool {
        kind == .sleep && id.hasPrefix(RecoveryEnergyEvent.assumedNightIDPrefix)
    }

    public init(
        event: RecoveryEnergyEvent,
        balanceBefore: Int,
        appliedDelta: Int,
        balanceAfter: Int
    ) {
        id = event.id
        kind = event.kind
        effectiveAt = event.effectiveAt
        requestedDelta = event.requestedDelta
        self.appliedDelta = appliedDelta
        self.balanceBefore = balanceBefore
        self.balanceAfter = balanceAfter
        title = event.title
        detail = event.detail
        sleepDurationSeconds = event.sleepDurationSeconds
    }

    public var event: RecoveryEnergyEvent {
        RecoveryEnergyEvent(
            id: id,
            kind: kind,
            effectiveAt: effectiveAt,
            requestedDelta: requestedDelta,
            title: title,
            detail: detail,
            sleepDurationSeconds: sleepDurationSeconds
        )
    }
}

/// The complete deterministic projection of a set of Energy source events.
public struct RecoveryEnergySnapshot: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let balance: Int
    public let band: RecoveryEnergyBand
    /// Chronological rows. Presentation surfaces may take a bounded suffix and
    /// reverse it without changing the canonical replay order.
    public let entries: [RecoveryEnergyLedgerEntry]

    public init(
        schemaVersion: Int = RecoveryEnergyRules.default.schemaVersion,
        balance: Int,
        band: RecoveryEnergyBand,
        entries: [RecoveryEnergyLedgerEntry]
    ) {
        self.schemaVersion = schemaVersion
        self.balance = balance
        self.band = band
        self.entries = entries
    }

    public var latestEntry: RecoveryEnergyLedgerEntry? { entries.last }
}

/// Pure, dependency-free Energy formulae shared by server and Apple clients.
public enum RecoveryEnergyCalculator {
    public static func clampedBalance(
        _ balance: Int,
        rules: RecoveryEnergyRules = .default
    ) -> Int {
        min(max(balance, rules.minimumBalance), rules.maximumBalance)
    }

    public static func band(
        for balance: Int,
        rules: RecoveryEnergyRules = .default
    ) -> RecoveryEnergyBand {
        switch clampedBalance(balance, rules: rules) {
        case 80...rules.maximumBalance: .energized
        case 60...79: .ready
        case 30...59: .recovering
        default: .low
        }
    }

    /// Formula v1: `8 + round(durationMinutes / 5)`, clamped to `8...35`.
    public static func workoutCost(
        startedAt: Date?,
        endedAt: Date?,
        rules: RecoveryEnergyRules = .default
    ) -> Int {
        guard let startedAt, let endedAt else {
            return rules.fallbackWorkoutCost
        }
        let start = startedAt.timeIntervalSince1970
        let end = endedAt.timeIntervalSince1970
        let duration = end - start
        guard start.isFinite, end.isFinite, duration.isFinite, duration > 0 else {
            return rules.fallbackWorkoutCost
        }

        let durationMinutes = duration / 60
        let durationPoints = (durationMinutes / 5).rounded(
            .toNearestOrAwayFromZero
        )
        let bounded = min(
            Double(rules.maximumWorkoutCost),
            max(
                Double(rules.minimumWorkoutCost),
                Double(rules.minimumWorkoutCost) + durationPoints
            )
        )
        return Int(bounded)
    }

    /// The cost under `rules`. Formula v2 is `round(reference x E / Eref)`,
    /// clamped, where `Eref` is the median of `referenceEfforts`; with no
    /// usable effort or fewer reference sessions than the rules require it
    /// falls back to the frozen v1 duration cost. v1 ignores effort entirely.
    public static func workoutCost(
        effortXP: Double?,
        referenceEfforts: [Double],
        startedAt: Date?,
        endedAt: Date?,
        rules: RecoveryEnergyRules = .default
    ) -> (cost: Int, reference: Double?) {
        guard let referenceCost = rules.effortReferenceCost else {
            return (workoutCost(startedAt: startedAt, endedAt: endedAt, rules: rules), nil)
        }
        let references = referenceEfforts.filter { $0.isFinite && $0 > 0 }
        guard let effortXP, effortXP.isFinite, effortXP > 0,
              references.count >= rules.effortReferenceMinimumSessions,
              let reference = median(references), reference > 0
        else {
            return (workoutCost(startedAt: startedAt, endedAt: endedAt, rules: .v1), nil)
        }
        let scaled = (Double(referenceCost) * effortXP / reference)
            .rounded(.toNearestOrAwayFromZero)
        let bounded = min(Double(rules.maximumWorkoutCost), max(Double(rules.minimumWorkoutCost), scaled))
        return (Int(bounded), reference)
    }

    /// The previous sessions a v2 cost is measured against: at most the
    /// rules' session count, newest first, started strictly before `before`
    /// and within the window, with positive effort only.
    public static func effortReferenceSample(
        history: [RecoveryEnergyEffortSample],
        before: Date,
        rules: RecoveryEnergyRules
    ) -> [Double] {
        let earliest = before.addingTimeInterval(-rules.effortReferenceWindow)
        return history
            .filter {
                $0.startedAt < before && $0.startedAt >= earliest
                    && $0.effortXP.isFinite && $0.effortXP > 0
            }
            .sorted { $0.startedAt > $1.startedAt }
            .prefix(rules.effortReferenceSessionCount)
            .map(\.effortXP)
    }

    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2)
            ? (sorted[middle - 1] + sorted[middle]) / 2
            : sorted[middle]
    }

    public static func workoutDebit(
        workoutID: String,
        title: String,
        startedAt: Date?,
        endedAt: Date?,
        effortXP: Double?,
        referenceEfforts: [Double],
        rules: RecoveryEnergyRules
    ) -> RecoveryEnergyWorkoutDebit {
        let duration = workoutDebit(workoutID: workoutID, title: title, startedAt: startedAt,
                                    endedAt: endedAt, rules: .v1)
        let priced = workoutCost(effortXP: effortXP, referenceEfforts: referenceEfforts,
                                 startedAt: duration.startedAt, endedAt: endedAt.flatMap {
                                     $0.timeIntervalSince1970.isFinite ? $0 : nil
                                 }, rules: rules)
        let usesEffort = rules.effortReferenceCost != nil
        return RecoveryEnergyWorkoutDebit(
            workoutID: workoutID,
            startedAt: duration.startedAt,
            occurredAt: duration.occurredAt,
            title: title,
            cost: priced.cost,
            formulaVersion: rules.workoutFormulaVersion,
            effortXP: usesEffort ? effortXP.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil } : nil,
            effortReferenceXP: priced.reference
        )
    }

    public static func workoutDebit(
        workoutID: String,
        title: String,
        startedAt: Date?,
        endedAt: Date?,
        rules: RecoveryEnergyRules = .default
    ) -> RecoveryEnergyWorkoutDebit {
        let validEnd = endedAt.flatMap {
            $0.timeIntervalSince1970.isFinite ? $0 : nil
        }
        let validStart = startedAt.flatMap {
            $0.timeIntervalSince1970.isFinite ? $0 : nil
        }
        let occurredAt = validEnd ?? validStart ?? Date(timeIntervalSince1970: 0)
        // A provider start later than its end cannot be used as an XP
        // boundary. Preserve feed continuity with a nil start, which forces
        // neutral finalisation, instead of persisting a poison debit row.
        let normalizedStart = validStart.flatMap { $0 <= occurredAt ? $0 : nil }
        return RecoveryEnergyWorkoutDebit(
            workoutID: workoutID,
            startedAt: normalizedStart,
            // The scoring boundary already requires one valid timestamp. This
            // deterministic fallback keeps the pure helper total for tests and
            // malformed callers without consulting the clock.
            occurredAt: occurredAt,
            title: title,
            cost: workoutCost(
                startedAt: normalizedStart,
                endedAt: validEnd,
                rules: rules
            ),
            formulaVersion: rules.workoutFormulaVersion
        )
    }

    /// Materialises each complete passive interval after the supplied
    /// watermark. A backwards clock produces no event and does not require a
    /// new watermark.
    public static func passiveEvents(
        activationAt: Date,
        after lastMaterializedIntervalIndex: Int?,
        through now: Date,
        rules: RecoveryEnergyRules = .default
    ) -> [RecoveryEnergyEvent] {
        let activation = activationAt.timeIntervalSince1970
        let current = now.timeIntervalSince1970
        guard activation.isFinite, current.isFinite, current >= activation else {
            return []
        }

        let completeIntervals = floor((current - activation) / rules.passiveInterval)
        guard completeIntervals >= 1,
              completeIntervals <= Double(Int.max)
        else { return [] }

        let lastAvailable = Int(completeIntervals) - 1
        let previous = lastMaterializedIntervalIndex ?? -1
        guard previous >= -1, lastAvailable > previous else { return [] }

        let activationToken = String(activation.bitPattern, radix: 16)
        return ((previous + 1)...lastAvailable).map { index in
            RecoveryEnergyEvent(
                id: "passive:v1:\(activationToken):\(index)",
                kind: .passiveRest,
                effectiveAt: activationAt.addingTimeInterval(
                    Double(index + 1) * rules.passiveInterval
                ),
                requestedDelta: rules.passivePointsPerInterval,
                title: "Passive recovery",
                detail: "Three hours elapsed",
                sleepDurationSeconds: nil
            )
        }
    }

    /// Sleep formula v1. `nil` awake time means continuity is unavailable and
    /// contributes no points; it is not treated as perfect continuity.
    public static func sleepRestoration(
        asleepSeconds: TimeInterval,
        awakeSeconds: TimeInterval?,
        rules: RecoveryEnergyRules = .default
    ) -> Int {
        guard asleepSeconds.isFinite, asleepSeconds > 0 else { return 0 }

        let durationRatio = min(asleepSeconds / rules.sleepDurationTarget, 1)
        let durationPoints = (
            Double(rules.sleepDurationMaximumPoints) * durationRatio
        ).rounded(.toNearestOrAwayFromZero)

        var continuityPoints = 0.0
        if let awakeSeconds,
           awakeSeconds.isFinite,
           awakeSeconds >= 0
        {
            let total = asleepSeconds + awakeSeconds
            if total.isFinite, total > 0 {
                let efficiency = asleepSeconds / total
                continuityPoints = min(
                    Double(rules.sleepContinuityMaximumPoints),
                    max(
                        0,
                        Double(rules.sleepContinuityMaximumPoints)
                            * (efficiency - 0.75) / 0.20
                    )
                ).rounded(.toNearestOrAwayFromZero)
            }
        }

        let requested = Int(durationPoints + continuityPoints)
        return min(
            rules.sleepDurationMaximumPoints
                + rules.sleepContinuityMaximumPoints,
            max(1, requested)
        )
    }

    /// A deliberately small, same-night top-up. The caller supplies only
    /// unioned, unambiguous Deep intervals from the already-selected source.
    /// Missing stage data and sub-threshold nights are neutral.
    public static func deepSleepBonus(
        baseRestoration: Int,
        deepSleepSeconds: TimeInterval?,
        rules: RecoveryEnergyRules = .default
    ) -> Int {
        guard baseRestoration > 0,
              let deepSleepSeconds,
              deepSleepSeconds.isFinite,
              deepSleepSeconds >= rules.deepSleepBonusThreshold
        else { return 0 }

        let numerator = rules.deepSleepBonusMultiplierNumerator
        let denominator = rules.deepSleepBonusMultiplierDenominator
        let boosted = (
            baseRestoration * numerator + denominator / 2
        ) / denominator
        return max(0, boosted - baseRestoration)
    }
}

/// Mutation and deterministic replay operations for the local event ledger.
public enum RecoveryEnergyLedger {
    public static func replay(
        _ events: [RecoveryEnergyEvent],
        rules: RecoveryEnergyRules = .default
    ) throws -> RecoveryEnergySnapshot {
        try replay(events, rules: rules, startingBalance: rules.initialBalance)
    }

    /// Replays a suffix from a validated balance, retaining the same IDs,
    /// ordering and per-event clamping as a complete ledger replay.
    public static func replay(
        _ events: [RecoveryEnergyEvent],
        rules: RecoveryEnergyRules = .default,
        startingBalance: Int
    ) throws -> RecoveryEnergySnapshot {
        try replay(events, schedule: RecoveryEnergyRulesSchedule(base: rules),
                   startingBalance: startingBalance)
    }

    /// Replays under the rules in force at each event's own time, so a v1
    /// history keeps its v1 clamps after a later switch to v2.
    public static func replay(
        _ events: [RecoveryEnergyEvent],
        schedule: RecoveryEnergyRulesSchedule,
        startingBalance: Int? = nil
    ) throws -> RecoveryEnergySnapshot {
        let startingBalance = startingBalance ?? schedule.base.initialBalance
        guard schedule.balanceRange.contains(startingBalance) else {
            throw RecoveryEnergySnapshotValidationError.invalidBalance(startingBalance)
        }
        let events = try canonicalEvents(events, schedule: schedule)
        var balance = startingBalance
        var entries: [RecoveryEnergyLedgerEntry] = []
        entries.reserveCapacity(events.count)

        for event in events {
            let rules = schedule.rules(at: event.effectiveAt)
            let before = balance
            // `max(0, ...)` keeps a carried balance that is already outside
            // this era's bounds (debt from v2 meeting a floor-zero era) from
            // being moved by the clamp itself: a debit can never raise it.
            if event.requestedDelta >= 0 {
                balance += min(
                    event.requestedDelta,
                    max(0, rules.maximumBalance - balance)
                )
            } else {
                balance -= min(-event.requestedDelta, max(0, balance - rules.minimumBalance))
            }
            entries.append(RecoveryEnergyLedgerEntry(
                event: event,
                balanceBefore: before,
                appliedDelta: balance - before,
                balanceAfter: balance
            ))
        }

        let finalRules = events.last.map { schedule.rules(at: $0.effectiveAt) } ?? schedule.base
        return RecoveryEnergySnapshot(
            schemaVersion: finalRules.schemaVersion,
            balance: balance,
            band: RecoveryEnergyCalculator.band(for: balance, rules: finalRules),
            entries: entries
        )
    }

    /// Returns the ledger with one workout's cost replaced, so a replay gives
    /// the balance it would have had if the workout had been priced that way
    /// from the start. Events are source facts, so this is the only sanctioned
    /// way to change one; it is idempotent and refuses an unknown workout.
    public static func revisingWorkoutCost(
        workoutID: String,
        to newCost: Int,
        formulaVersion: Int,
        in events: [RecoveryEnergyEvent],
        schedule: RecoveryEnergyRulesSchedule
    ) throws -> [RecoveryEnergyEvent] {
        let id = "workout:\(workoutID)"
        var canonical = try canonicalEvents(events, schedule: schedule)
        guard let index = canonical.firstIndex(where: { $0.id == id && $0.kind == .workout }) else {
            throw RecoveryEnergyValidationError.unknownWorkout(workoutID)
        }
        let old = canonical[index]
        try RecoveryEnergyWorkoutDebit(
            workoutID: workoutID, occurredAt: old.effectiveAt, title: old.title,
            cost: newCost, formulaVersion: formulaVersion
        ).validated()
        let revised = RecoveryEnergyWorkoutDebit(
            workoutID: workoutID, occurredAt: old.effectiveAt, title: old.title,
            cost: newCost, formulaVersion: formulaVersion
        ).event
        try revised.validated(rules: schedule.rules(at: revised.effectiveAt))
        canonical[index] = revised
        return canonical
    }

    /// Inserts an immutable source fact. Re-delivering the byte-equivalent
    /// value is a no-op; a changed value with the same ID is corruption.
    public static func inserting(
        _ event: RecoveryEnergyEvent,
        into events: [RecoveryEnergyEvent],
        rules: RecoveryEnergyRules = .default
    ) throws -> [RecoveryEnergyEvent] {
        try inserting(event, into: events, schedule: RecoveryEnergyRulesSchedule(base: rules))
    }

    public static func inserting(
        _ event: RecoveryEnergyEvent,
        into events: [RecoveryEnergyEvent],
        schedule: RecoveryEnergyRulesSchedule
    ) throws -> [RecoveryEnergyEvent] {
        var canonical = try canonicalEvents(events, schedule: schedule)
        try event.validated(rules: schedule.rules(at: event.effectiveAt))
        if let existing = canonical.first(where: { $0.id == event.id }) {
            guard existing == event else {
                throw RecoveryEnergyValidationError.contradictoryImmutableEvent(
                    id: event.id
                )
            }
            return canonical
        }
        canonical.append(event)
        return sorted(canonical)
    }

    /// Explicitly inserts or replaces one locally-derived sleep fact. Workout
    /// and passive source facts remain immutable under every API.
    public static func upsertingSleepEvent(
        _ event: RecoveryEnergyEvent,
        in events: [RecoveryEnergyEvent],
        rules: RecoveryEnergyRules = .default
    ) throws -> [RecoveryEnergyEvent] {
        try upsertingSleepEvent(event, in: events, schedule: RecoveryEnergyRulesSchedule(base: rules))
    }

    public static func upsertingSleepEvent(
        _ event: RecoveryEnergyEvent,
        in events: [RecoveryEnergyEvent],
        schedule: RecoveryEnergyRulesSchedule
    ) throws -> [RecoveryEnergyEvent] {
        guard event.kind == .sleep else {
            throw RecoveryEnergyValidationError.sleepCorrectionRequiresSleep
        }
        try event.validated(rules: schedule.rules(at: event.effectiveAt))
        var canonical = try canonicalEvents(events, schedule: schedule)
        if let index = canonical.firstIndex(where: { $0.id == event.id }) {
            guard canonical[index].kind == .sleep else {
                throw RecoveryEnergyValidationError.contradictoryImmutableEvent(
                    id: event.id
                )
            }
            canonical[index] = event
        } else {
            canonical.append(event)
        }
        return sorted(canonical)
    }

    private static func canonicalEvents(
        _ events: [RecoveryEnergyEvent],
        schedule: RecoveryEnergyRulesSchedule
    ) throws -> [RecoveryEnergyEvent] {
        var byID: [String: RecoveryEnergyEvent] = [:]
        for event in events {
            try event.validated(rules: schedule.rules(at: event.effectiveAt))
            if let existing = byID[event.id], existing != event {
                throw RecoveryEnergyValidationError.contradictoryImmutableEvent(
                    id: event.id
                )
            }
            byID[event.id] = event
        }
        return sorted(Array(byID.values))
    }

    private static func sorted(
        _ events: [RecoveryEnergyEvent]
    ) -> [RecoveryEnergyEvent] {
        events.sorted { lhs, rhs in
            if lhs.effectiveAt != rhs.effectiveAt {
                return lhs.effectiveAt < rhs.effectiveAt
            }
            return lhs.id < rhs.id
        }
    }
}
