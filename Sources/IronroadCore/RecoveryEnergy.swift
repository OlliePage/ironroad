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
        deepSleepBonusMultiplierDenominator: Int = 10
    ) {
        precondition(schemaVersion > 0)
        precondition(workoutFormulaVersion > 0)
        precondition(minimumBalance == 0 && maximumBalance == 100)
        precondition((minimumBalance...maximumBalance).contains(initialBalance))
        precondition(minimumWorkoutCost >= 0)
        precondition(maximumWorkoutCost >= minimumWorkoutCost)
        precondition(maximumWorkoutCost <= maximumBalance)
        precondition((minimumWorkoutCost...maximumWorkoutCost).contains(fallbackWorkoutCost))
        precondition(passiveInterval.isFinite && passiveInterval > 0)
        precondition(passivePointsPerInterval > 0)
        precondition(passivePointsPerInterval <= maximumBalance)
        precondition(sleepDurationTarget.isFinite && sleepDurationTarget > 0)
        precondition(sleepDurationMaximumPoints > 0)
        precondition(sleepContinuityMaximumPoints >= 0)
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
    }

    /// Frozen rules used by every schema-v1 ledger. Keep this value available
    /// after a future default changes so an in-flight v1 workout can still be
    /// replayed under the rules the server issued with its challenge.
    public static let v1 = RecoveryEnergyRules(
        schemaVersion: 1,
        workoutFormulaVersion: 1
    )

    public static let `default` = v1

    public static func supported(schemaVersion: Int) -> Self? {
        switch schemaVersion {
        case v1.schemaVersion: v1
        default: nil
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

    public var id: String { "workout:\(workoutID)" }

    public init(
        workoutID: String,
        startedAt: Date? = nil,
        occurredAt: Date,
        title: String,
        cost: Int,
        formulaVersion: Int
    ) {
        self.workoutID = workoutID
        self.startedAt = startedAt
        self.occurredAt = occurredAt
        self.title = title
        self.cost = cost
        self.formulaVersion = formulaVersion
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
        guard (0...RecoveryEnergyRules.default.maximumBalance).contains(cost) else {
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
                  requestedDelta >= -maximumMagnitude,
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
        guard (rules.minimumBalance...rules.maximumBalance).contains(startingBalance) else {
            throw RecoveryEnergySnapshotValidationError.invalidBalance(startingBalance)
        }
        let events = try canonicalEvents(events, rules: rules)
        var balance = startingBalance
        var entries: [RecoveryEnergyLedgerEntry] = []
        entries.reserveCapacity(events.count)

        for event in events {
            let before = balance
            if event.requestedDelta >= 0 {
                balance += min(
                    event.requestedDelta,
                    rules.maximumBalance - balance
                )
            } else {
                balance -= min(-event.requestedDelta, balance - rules.minimumBalance)
            }
            entries.append(RecoveryEnergyLedgerEntry(
                event: event,
                balanceBefore: before,
                appliedDelta: balance - before,
                balanceAfter: balance
            ))
        }

        return RecoveryEnergySnapshot(
            schemaVersion: rules.schemaVersion,
            balance: balance,
            band: RecoveryEnergyCalculator.band(for: balance, rules: rules),
            entries: entries
        )
    }

    /// Inserts an immutable source fact. Re-delivering the byte-equivalent
    /// value is a no-op; a changed value with the same ID is corruption.
    public static func inserting(
        _ event: RecoveryEnergyEvent,
        into events: [RecoveryEnergyEvent],
        rules: RecoveryEnergyRules = .default
    ) throws -> [RecoveryEnergyEvent] {
        var canonical = try canonicalEvents(events, rules: rules)
        try event.validated(rules: rules)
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
        guard event.kind == .sleep else {
            throw RecoveryEnergyValidationError.sleepCorrectionRequiresSleep
        }
        try event.validated(rules: rules)
        var canonical = try canonicalEvents(events, rules: rules)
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
        rules: RecoveryEnergyRules
    ) throws -> [RecoveryEnergyEvent] {
        var byID: [String: RecoveryEnergyEvent] = [:]
        for event in events {
            try event.validated(rules: rules)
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
