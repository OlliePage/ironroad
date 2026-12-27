import Foundation

/// The server-authored workout XP state associated with one Energy balance.
public enum RecoveryEnergyXPTier: String, Codable, Sendable, Equatable, CaseIterable {
    case freshLegs
    case normal
    case lowEnergy
    case exhausted

    public var displayName: String {
        switch self {
        case .freshLegs: "Fresh legs"
        case .normal: "Normal"
        case .lowEnergy: "Low Energy"
        case .exhausted: "Exhausted"
        }
    }
}

/// A versioned rational multiplier. Keeping the settled fractions exact avoids
/// a client/server threshold or floating-point constant drifting over time.
public struct RecoveryEnergyXPMultiplier: Codable, Sendable, Equatable {
    public let numerator: Int
    public let denominator: Int

    public init(numerator: Int, denominator: Int) {
        precondition(numerator >= 0)
        precondition(denominator > 0)
        self.numerator = numerator
        self.denominator = denominator
    }

    public var value: Double {
        Double(numerator) / Double(denominator)
    }

    public func applying(to baseXP: Double) -> Double {
        guard baseXP.isFinite, baseXP >= 0 else { return 0 }
        return baseXP * value
    }
}

/// Formula v1 is intentionally narrow: only a balance of exactly 100 earns
/// the return-to-training bonus, while the dramatic reduction starts below 10.
public struct RecoveryEnergyXPRules: Sendable, Equatable {
    public let schemaVersion: Int
    public let formulaVersion: Int
    public let evidenceVersion: Int
    public let freshLegsBalance: Int
    public let lowEnergyUpperBound: Int
    public let exhaustedUpperBound: Int
    public let freshLegsMultiplier: RecoveryEnergyXPMultiplier
    public let normalMultiplier: RecoveryEnergyXPMultiplier
    public let lowEnergyMultiplier: RecoveryEnergyXPMultiplier
    public let exhaustedMultiplier: RecoveryEnergyXPMultiplier

    public init(
        schemaVersion: Int = 1,
        formulaVersion: Int = 1,
        evidenceVersion: Int = 1,
        freshLegsBalance: Int = 100,
        lowEnergyUpperBound: Int = 29,
        exhaustedUpperBound: Int = 9,
        freshLegsMultiplier: RecoveryEnergyXPMultiplier = .init(
            numerator: 11,
            denominator: 10
        ),
        normalMultiplier: RecoveryEnergyXPMultiplier = .init(
            numerator: 1,
            denominator: 1
        ),
        lowEnergyMultiplier: RecoveryEnergyXPMultiplier = .init(
            numerator: 3,
            denominator: 4
        ),
        exhaustedMultiplier: RecoveryEnergyXPMultiplier = .init(
            numerator: 1,
            denominator: 4
        )
    ) {
        precondition(schemaVersion > 0)
        precondition(formulaVersion > 0)
        precondition(evidenceVersion > 0)
        precondition(freshLegsBalance == RecoveryEnergyRules.default.maximumBalance)
        precondition(exhaustedUpperBound >= RecoveryEnergyRules.default.minimumBalance)
        precondition(lowEnergyUpperBound > exhaustedUpperBound)
        precondition(lowEnergyUpperBound < freshLegsBalance)
        precondition(freshLegsMultiplier.value > 1)
        precondition(normalMultiplier == .init(numerator: 1, denominator: 1))
        precondition(lowEnergyMultiplier.value > 0 && lowEnergyMultiplier.value < 1)
        precondition(exhaustedMultiplier.value > 0)
        precondition(exhaustedMultiplier.value < lowEnergyMultiplier.value)

        self.schemaVersion = schemaVersion
        self.formulaVersion = formulaVersion
        self.evidenceVersion = evidenceVersion
        self.freshLegsBalance = freshLegsBalance
        self.lowEnergyUpperBound = lowEnergyUpperBound
        self.exhaustedUpperBound = exhaustedUpperBound
        self.freshLegsMultiplier = freshLegsMultiplier
        self.normalMultiplier = normalMultiplier
        self.lowEnergyMultiplier = lowEnergyMultiplier
        self.exhaustedMultiplier = exhaustedMultiplier
    }

    /// Frozen formula/evidence v1. Decoder fallbacks refer to this value, not
    /// `default`, so a future release cannot silently relabel a legacy wire
    /// payload that omitted the version fields.
    public static let v1 = RecoveryEnergyXPRules(
        schemaVersion: 1,
        formulaVersion: 1,
        evidenceVersion: 1
    )

    public static let `default` = v1

    public static func supported(
        formulaVersion: Int,
        evidenceVersion: Int
    ) -> Self? {
        switch (formulaVersion, evidenceVersion) {
        case (v1.formulaVersion, v1.evidenceVersion): v1
        default: nil
        }
    }

    public static func supported(formulaVersion: Int) -> Self? {
        switch formulaVersion {
        case v1.formulaVersion: v1
        default: nil
        }
    }
}

public enum RecoveryEnergyXPStatus: String, Codable, Sendable, Equatable {
    case pending
    case applied
    case neutralUnavailable
}

/// Whether the iPhone could establish a complete, scoped Energy projection at
/// the workout boundary. Uncertainty is always neutral on the server.
public enum RecoveryEnergyXPEvidenceStatus: String, Codable, Sendable, Equatable {
    case complete
    case recoveryUnavailable
}

public enum RecoveryEnergyXPValidationError: Error, Sendable, Equatable {
    case unsupportedSchemaVersion(Int)
    case invalidWorkoutID
    case invalidChallenge
    case invalidDebitSequence(Int64)
    case invalidWorkoutStart
    case invalidDeadline
    case invalidBalance(Int)
    case invalidEnergyRulesVersion(Int)
    case invalidEvidenceVersion(Int)
    case invalidStoreInstanceID
    case invalidLedgerRevision(Int64)
    case invalidComputedAt
    case inconsistentEvidence
    case invalidXP
    case inconsistentOutcome
}

/// A read-key-protected, server-issued request for the iPhone's bounded Energy
/// attestation. It contains no HealthKit sample, stage, source or anchor data.
public struct RecoveryEnergyXPChallengePayload: Codable, Sendable, Equatable, Identifiable {
    public let workoutID: String
    public let challenge: String
    public let debitSequence: Int64
    /// Server debit high-water mark observed with this challenge list.
    public let requiredDebitCursor: Int64
    public let formulaVersion: Int
    public let energyRulesVersion: Int
    public let evidenceVersion: Int
    public let startedAt: Date?
    /// Informational server deadline for this pending claim. The server's
    /// durable clock remains authoritative; clients cannot extend it.
    public let deadlineAt: Date?

    public var id: String { workoutID }

    public init(
        workoutID: String,
        challenge: String,
        debitSequence: Int64,
        requiredDebitCursor: Int64? = nil,
        formulaVersion: Int = RecoveryEnergyXPRules.default.formulaVersion,
        energyRulesVersion: Int = RecoveryEnergyRules.default.schemaVersion,
        evidenceVersion: Int = RecoveryEnergyXPRules.default.evidenceVersion,
        startedAt: Date?,
        deadlineAt: Date? = nil
    ) {
        self.workoutID = workoutID
        self.challenge = challenge
        self.debitSequence = debitSequence
        self.requiredDebitCursor = requiredDebitCursor ?? debitSequence
        self.formulaVersion = formulaVersion
        self.energyRulesVersion = energyRulesVersion
        self.evidenceVersion = evidenceVersion
        self.startedAt = startedAt
        self.deadlineAt = deadlineAt
    }

    private enum CodingKeys: String, CodingKey {
        case workoutID
        case challenge
        case debitSequence
        case requiredDebitCursor
        case formulaVersion
        case energyRulesVersion
        case evidenceVersion
        case startedAt
        case deadlineAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        workoutID = try container.decode(String.self, forKey: .workoutID)
        challenge = try container.decode(String.self, forKey: .challenge)
        debitSequence = try container.decode(Int64.self, forKey: .debitSequence)
        // During a rolling server/app update, an older server may not yet
        // include the list high-water. Its own debit sequence is the only safe
        // compatible lower bound; the server still rejects a stale claim.
        requiredDebitCursor = try container.decodeIfPresent(
            Int64.self,
            forKey: .requiredDebitCursor
        ) ?? debitSequence
        formulaVersion = try container.decodeIfPresent(
            Int.self,
            forKey: .formulaVersion
        ) ?? RecoveryEnergyXPRules.v1.formulaVersion
        energyRulesVersion = try container.decodeIfPresent(
            Int.self,
            forKey: .energyRulesVersion
        ) ?? RecoveryEnergyRules.v1.schemaVersion
        evidenceVersion = try container.decodeIfPresent(
            Int.self,
            forKey: .evidenceVersion
        ) ?? RecoveryEnergyXPRules.v1.evidenceVersion
        startedAt = try container.decodeIfPresent(Date.self, forKey: .startedAt)
        deadlineAt = try container.decodeIfPresent(Date.self, forKey: .deadlineAt)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(workoutID, forKey: .workoutID)
        try container.encode(challenge, forKey: .challenge)
        try container.encode(debitSequence, forKey: .debitSequence)
        try container.encode(requiredDebitCursor, forKey: .requiredDebitCursor)
        try container.encode(formulaVersion, forKey: .formulaVersion)
        try container.encode(energyRulesVersion, forKey: .energyRulesVersion)
        try container.encode(evidenceVersion, forKey: .evidenceVersion)
        try container.encodeIfPresent(startedAt, forKey: .startedAt)
        try container.encodeIfPresent(deadlineAt, forKey: .deadlineAt)
    }

    @discardableResult
    public func validated() throws -> Self {
        guard !workoutID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              workoutID.utf8.count <= 256 else {
            throw RecoveryEnergyXPValidationError.invalidWorkoutID
        }
        guard !challenge.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              challenge.utf8.count <= 256 else {
            throw RecoveryEnergyXPValidationError.invalidChallenge
        }
        guard debitSequence > 0 else {
            throw RecoveryEnergyXPValidationError.invalidDebitSequence(debitSequence)
        }
        guard requiredDebitCursor >= debitSequence else {
            throw RecoveryEnergyXPValidationError.invalidDebitSequence(
                requiredDebitCursor
            )
        }
        guard formulaVersion > 0 else {
            throw RecoveryEnergyXPValidationError.invalidXP
        }
        guard energyRulesVersion > 0 else {
            throw RecoveryEnergyXPValidationError.invalidEnergyRulesVersion(
                energyRulesVersion
            )
        }
        guard evidenceVersion > 0 else {
            throw RecoveryEnergyXPValidationError.invalidEvidenceVersion(
                evidenceVersion
            )
        }
        guard startedAt?.timeIntervalSince1970.isFinite != false else {
            throw RecoveryEnergyXPValidationError.invalidWorkoutStart
        }
        guard deadlineAt?.timeIntervalSince1970.isFinite != false else {
            throw RecoveryEnergyXPValidationError.invalidDeadline
        }
        return self
    }
}

public struct RecoveryEnergyXPChallengeListPayload: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let challenges: [RecoveryEnergyXPChallengePayload]

    public init(
        schemaVersion: Int = RecoveryEnergyXPRules.default.schemaVersion,
        challenges: [RecoveryEnergyXPChallengePayload]
    ) {
        self.schemaVersion = schemaVersion
        self.challenges = challenges
    }

    @discardableResult
    public func validated() throws -> Self {
        guard schemaVersion == RecoveryEnergyXPRules.default.schemaVersion else {
            throw RecoveryEnergyXPValidationError.unsupportedSchemaVersion(schemaVersion)
        }
        var workoutIDs = Set<String>()
        var challengesSeen = Set<String>()
        for challenge in challenges {
            try challenge.validated()
            guard workoutIDs.insert(challenge.workoutID).inserted,
                  challengesSeen.insert(challenge.challenge).inserted else {
                throw RecoveryEnergyXPValidationError.invalidChallenge
            }
        }
        return self
    }
}

/// The only Energy information written from iPhone to server. Exact sleep and
/// HealthKit facts deliberately have no representation in this wire type.
public struct RecoveryEnergyXPAttestationPayload: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let formulaVersion: Int
    public let evidenceVersion: Int
    public let workoutID: String
    public let challenge: String
    public let preWorkoutBalance: Int?
    public let energyRulesVersion: Int
    public let storeInstanceID: String
    public let ledgerRevision: Int64
    /// Complete insertion cursor drained before the balance was replayed.
    public let workoutCursor: Int64
    public let computedAt: Date
    public let evidenceStatus: RecoveryEnergyXPEvidenceStatus

    public init(
        schemaVersion: Int = RecoveryEnergyXPRules.default.schemaVersion,
        formulaVersion: Int = RecoveryEnergyXPRules.default.formulaVersion,
        evidenceVersion: Int = RecoveryEnergyXPRules.default.evidenceVersion,
        workoutID: String,
        challenge: String,
        preWorkoutBalance: Int?,
        energyRulesVersion: Int,
        storeInstanceID: String,
        ledgerRevision: Int64,
        workoutCursor: Int64,
        computedAt: Date,
        evidenceStatus: RecoveryEnergyXPEvidenceStatus
    ) {
        self.schemaVersion = schemaVersion
        self.formulaVersion = formulaVersion
        self.evidenceVersion = evidenceVersion
        self.workoutID = workoutID
        self.challenge = challenge
        self.preWorkoutBalance = preWorkoutBalance
        self.energyRulesVersion = energyRulesVersion
        self.storeInstanceID = storeInstanceID
        self.ledgerRevision = ledgerRevision
        self.workoutCursor = workoutCursor
        self.computedAt = computedAt
        self.evidenceStatus = evidenceStatus
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case formulaVersion
        case evidenceVersion
        case workoutID
        case challenge
        case preWorkoutBalance
        case energyRulesVersion
        case storeInstanceID
        case ledgerRevision
        case workoutCursor
        case computedAt
        case evidenceStatus
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        formulaVersion = try container.decodeIfPresent(
            Int.self,
            forKey: .formulaVersion
        ) ?? RecoveryEnergyXPRules.v1.formulaVersion
        // Version 1 existed briefly without a separate evidence marker. It is
        // semantically v1, so mixed app/server rollout remains decodable.
        evidenceVersion = try container.decodeIfPresent(
            Int.self,
            forKey: .evidenceVersion
        ) ?? RecoveryEnergyXPRules.v1.evidenceVersion
        workoutID = try container.decode(String.self, forKey: .workoutID)
        challenge = try container.decode(String.self, forKey: .challenge)
        preWorkoutBalance = try container.decodeIfPresent(
            Int.self,
            forKey: .preWorkoutBalance
        )
        energyRulesVersion = try container.decode(
            Int.self,
            forKey: .energyRulesVersion
        )
        storeInstanceID = try container.decode(String.self, forKey: .storeInstanceID)
        ledgerRevision = try container.decode(Int64.self, forKey: .ledgerRevision)
        workoutCursor = try container.decode(Int64.self, forKey: .workoutCursor)
        computedAt = try container.decode(Date.self, forKey: .computedAt)
        evidenceStatus = try container.decode(
            RecoveryEnergyXPEvidenceStatus.self,
            forKey: .evidenceStatus
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(formulaVersion, forKey: .formulaVersion)
        try container.encode(evidenceVersion, forKey: .evidenceVersion)
        try container.encode(workoutID, forKey: .workoutID)
        try container.encode(challenge, forKey: .challenge)
        try container.encodeIfPresent(
            preWorkoutBalance,
            forKey: .preWorkoutBalance
        )
        try container.encode(energyRulesVersion, forKey: .energyRulesVersion)
        try container.encode(storeInstanceID, forKey: .storeInstanceID)
        try container.encode(ledgerRevision, forKey: .ledgerRevision)
        try container.encode(workoutCursor, forKey: .workoutCursor)
        try container.encode(computedAt, forKey: .computedAt)
        try container.encode(evidenceStatus, forKey: .evidenceStatus)
    }

    @discardableResult
    public func validated() throws -> Self {
        guard schemaVersion == RecoveryEnergyXPRules.default.schemaVersion else {
            throw RecoveryEnergyXPValidationError.unsupportedSchemaVersion(schemaVersion)
        }
        guard evidenceVersion > 0 else {
            throw RecoveryEnergyXPValidationError.invalidEvidenceVersion(
                evidenceVersion
            )
        }
        guard formulaVersion > 0 else {
            throw RecoveryEnergyXPValidationError.invalidXP
        }
        guard !workoutID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              workoutID.utf8.count <= 256 else {
            throw RecoveryEnergyXPValidationError.invalidWorkoutID
        }
        guard !challenge.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              challenge.utf8.count <= 256 else {
            throw RecoveryEnergyXPValidationError.invalidChallenge
        }
        guard energyRulesVersion > 0 else {
            throw RecoveryEnergyXPValidationError.invalidEnergyRulesVersion(
                energyRulesVersion
            )
        }
        guard !storeInstanceID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              storeInstanceID.utf8.count <= 256 else {
            throw RecoveryEnergyXPValidationError.invalidStoreInstanceID
        }
        guard ledgerRevision >= 0 else {
            throw RecoveryEnergyXPValidationError.invalidLedgerRevision(ledgerRevision)
        }
        guard workoutCursor >= 0 else {
            throw RecoveryEnergyXPValidationError.invalidDebitSequence(
                workoutCursor
            )
        }
        guard computedAt.timeIntervalSince1970.isFinite else {
            throw RecoveryEnergyXPValidationError.invalidComputedAt
        }
        switch evidenceStatus {
        case .complete:
            guard let preWorkoutBalance,
                  RecoveryEnergyRules.supportedBalanceRange.contains(preWorkoutBalance) else {
                throw RecoveryEnergyXPValidationError.inconsistentEvidence
            }
        case .recoveryUnavailable:
            guard preWorkoutBalance == nil else {
                throw RecoveryEnergyXPValidationError.inconsistentEvidence
            }
        }
        return self
    }
}

/// The typed outcome embedded in workout history. Legacy workouts decode a
/// missing context as nil; pending/unavailable workouts remain neutral.
/// Saved when a workout commits. Changing deployment policy affects future
/// scores; history and clients use the policy saved for the original workout.
public enum WorkoutXPFinalizationPolicy: String, Codable, Sendable, Equatable, CaseIterable {
    case energyEvidence
    case immediateNeutral

    public static let `default`: Self = .energyEvidence
}

public struct RecoveryEnergyXPOutcomePayload: Codable, Sendable, Equatable {
    public let status: RecoveryEnergyXPStatus
    public let preWorkoutBalance: Int?
    public let tier: RecoveryEnergyXPTier?
    public let multiplier: RecoveryEnergyXPMultiplier
    public let formulaVersion: Int
    public let baseXP: Double
    public let awardedXP: Double
    /// The policy saved for this workout. Older cached responses omit it;
    /// consumers must not infer it from the current app experience or settings.
    public let finalizationPolicy: WorkoutXPFinalizationPolicy?
    /// Optional raw source keeps older and future clients compatible.
    public let evidenceSource: String?
    public let energyChecks: [RecoveryEnergyCheckPayload]?
    /// Optional server classification, derived from persisted settlement facts.
    /// Unknown/older outcomes do not imply a missed deadline.
    public let neutralReason: String?

    public init(
        status: RecoveryEnergyXPStatus,
        preWorkoutBalance: Int?,
        tier: RecoveryEnergyXPTier?,
        multiplier: RecoveryEnergyXPMultiplier,
        formulaVersion: Int,
        baseXP: Double,
        awardedXP: Double,
        finalizationPolicy: WorkoutXPFinalizationPolicy? = nil,
        evidenceSource: String? = nil,
        energyChecks: [RecoveryEnergyCheckPayload]? = nil,
        neutralReason: String? = nil
    ) {
        self.status = status
        self.preWorkoutBalance = preWorkoutBalance
        self.tier = tier
        self.multiplier = multiplier
        self.formulaVersion = formulaVersion
        self.baseXP = baseXP
        self.awardedXP = awardedXP
        self.finalizationPolicy = finalizationPolicy
        self.evidenceSource = evidenceSource
        self.energyChecks = energyChecks
        self.neutralReason = neutralReason
    }

    @discardableResult
    public func validated() throws -> Self {
        if finalizationPolicy == .immediateNeutral, status == .applied {
            throw RecoveryEnergyXPValidationError.inconsistentOutcome
        }
        guard formulaVersion > 0,
              baseXP.isFinite, baseXP >= 0,
              awardedXP.isFinite, awardedXP >= 0 else {
            throw RecoveryEnergyXPValidationError.invalidXP
        }
        guard let rules = RecoveryEnergyXPRules.supported(
            formulaVersion: formulaVersion
        ) else {
            throw RecoveryEnergyXPValidationError.invalidXP
        }
        let expected = multiplier.applying(to: baseXP)
        let tolerance = max(1e-9, abs(expected) * 1e-12)
        guard abs(awardedXP - expected) <= tolerance else {
            throw RecoveryEnergyXPValidationError.inconsistentOutcome
        }
        switch status {
        case .applied:
            guard let preWorkoutBalance, let tier,
                  RecoveryEnergyXPCalculator.tier(
                    for: preWorkoutBalance,
                    rules: rules
                  ) == tier,
                  RecoveryEnergyXPCalculator.multiplier(
                    for: tier,
                    rules: rules
                  ) == multiplier else {
                throw RecoveryEnergyXPValidationError.inconsistentOutcome
            }
        case .pending, .neutralUnavailable:
            guard preWorkoutBalance == nil, tier == nil,
                  multiplier == rules.normalMultiplier else {
                throw RecoveryEnergyXPValidationError.inconsistentOutcome
            }
        }
        return self
    }
}

public enum RecoveryEnergyXPCalculator {
    public static func tier(
        for balance: Int,
        rules: RecoveryEnergyXPRules = .default
    ) -> RecoveryEnergyXPTier {
        let balance = RecoveryEnergyCalculator.clampedBalance(balance)
        if balance == rules.freshLegsBalance { return .freshLegs }
        if balance <= rules.exhaustedUpperBound { return .exhausted }
        if balance <= rules.lowEnergyUpperBound { return .lowEnergy }
        return .normal
    }

    public static func multiplier(
        for tier: RecoveryEnergyXPTier,
        rules: RecoveryEnergyXPRules = .default
    ) -> RecoveryEnergyXPMultiplier {
        switch tier {
        case .freshLegs: rules.freshLegsMultiplier
        case .normal: rules.normalMultiplier
        case .lowEnergy: rules.lowEnergyMultiplier
        case .exhausted: rules.exhaustedMultiplier
        }
    }
}

public extension RecoveryEnergyLedger {
    /// Replays only facts that were effective strictly before a workout began.
    /// The target workout is excluded defensively even if a malformed/legacy
    /// debit used the start timestamp instead of the settled end timestamp.
    static func replayImmediatelyBeforeWorkout(
        startedAt: Date,
        excludingWorkoutID workoutID: String,
        events: [RecoveryEnergyEvent],
        rules: RecoveryEnergyRules = .default
    ) throws -> RecoveryEnergySnapshot {
        try replayImmediatelyBeforeWorkout(startedAt: startedAt, excludingWorkoutID: workoutID,
                                           events: events, schedule: RecoveryEnergyRulesSchedule(base: rules))
    }

    static func replayImmediatelyBeforeWorkout(
        startedAt: Date,
        excludingWorkoutID workoutID: String,
        events: [RecoveryEnergyEvent],
        schedule: RecoveryEnergyRulesSchedule,
        startingBalance: Int? = nil
    ) throws -> RecoveryEnergySnapshot {
        guard startedAt.timeIntervalSince1970.isFinite else {
            throw RecoveryEnergyXPValidationError.invalidWorkoutStart
        }
        let targetEventID = "workout:\(workoutID)"
        return try replay(
            events.filter {
                $0.id != targetEventID && $0.effectiveAt < startedAt
            },
            schedule: schedule,
            startingBalance: startingBalance
        )
    }
}

/// A stored check's net effect, including its real floor and later progression.
public struct RecoveryEnergyCheckPayload: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let checkedAt: Date
    public let source: String
    public let fromTier: RecoveryEnergyXPTier?
    public let toTier: RecoveryEnergyXPTier
    public let fromBalance: Int?
    public let fromProvisional: Bool?
    public let toBalance: Int
    public let xpChange: Double
    public let levelKept: Bool
    public let includesLaterProgression: Bool?

    public init(id: String, checkedAt: Date, source: String, fromTier: RecoveryEnergyXPTier?,
                toTier: RecoveryEnergyXPTier, fromBalance: Int? = nil, fromProvisional: Bool? = nil,
                toBalance: Int, xpChange: Double, levelKept: Bool, includesLaterProgression: Bool? = nil) {
        self.id = id; self.checkedAt = checkedAt; self.source = source
        self.fromTier = fromTier; self.toTier = toTier; self.fromBalance = fromBalance
        self.fromProvisional = fromProvisional; self.toBalance = toBalance; self.xpChange = xpChange
        self.levelKept = levelKept; self.includesLaterProgression = includesLaterProgression
    }
}

public struct WorkoutHistoryAdjustmentPayload: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let occurredAt: Date
    public let kind: String
    public let xpChange: Double
    public init(id: String, occurredAt: Date, kind: String, xpChange: Double) {
        self.id = id; self.occurredAt = occurredAt; self.kind = kind; self.xpChange = xpChange
    }
}

extension RecoveryEnergyCheckPayload {
    public var historyComparison: String {
        // A rules correction replaces an exact figure with another exact one,
        // so neither side is an estimate.
        if source == "rulesRevision" {
            var text = "Energy rules corrected: started at \(toBalance)"
            if let fromBalance { text += ", not \(fromBalance)" }
            return text
        }
        var text = "started at \(source == "serverReestimate" ? "about " : "")\(toBalance)"
        if let fromBalance { text += ", not about \(fromBalance)" }
        return text
    }
}
