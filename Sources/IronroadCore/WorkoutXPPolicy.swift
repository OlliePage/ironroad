import Foundation

/// Current server policy, separate from the policy frozen on each workout.
/// Raw policy and unvalidated fractions let a future/malformed table be ignored
/// without losing the rest of a sync-status response.
public struct WorkoutXPPolicyPayload: Codable, Sendable, Equatable {
    public struct Band: Codable, Sendable, Equatable {
        public let minimumBalance: Int
        public let maximumBalance: Int
        public let tier: RecoveryEnergyXPTier
        public let multiplier: RecoveryEnergyXPMultiplier
    }

    public let schemaVersion: Int
    public let formulaVersion: Int
    public let policy: String
    public let bands: [Band]

    public var finalizationPolicy: WorkoutXPFinalizationPolicy? {
        isValid ? WorkoutXPFinalizationPolicy(rawValue: policy) : nil
    }

    public var isValid: Bool {
        guard schemaVersion == 1, formulaVersion == RecoveryEnergyXPRules.default.formulaVersion,
              let policy = WorkoutXPFinalizationPolicy(rawValue: policy),
              bands.count == RecoveryEnergyXPTier.allCases.count,
              Set(bands.map(\.tier)) == Set(RecoveryEnergyXPTier.allCases) else { return false }
        var next = RecoveryEnergyRules.supportedBalanceRange.lowerBound
        for band in bands {
            guard band.minimumBalance == next, band.maximumBalance >= band.minimumBalance,
                  band.maximumBalance <= RecoveryEnergyRules.supportedBalanceRange.upperBound,
                  band.multiplier.numerator > 0, band.multiplier.denominator > 0,
                  band.multiplier.value.isFinite,
                  policy != .immediateNeutral || band.multiplier.value == 1 else { return false }
            next = band.maximumBalance + 1
        }
        return next == RecoveryEnergyRules.supportedBalanceRange.upperBound + 1
    }

    public static func published(policy: WorkoutXPFinalizationPolicy,
                                 rules: RecoveryEnergyXPRules = .default) -> Self {
        let boundaries: [(Int, Int, RecoveryEnergyXPTier)] = [
            (RecoveryEnergyRules.supportedBalanceRange.lowerBound, rules.exhaustedUpperBound, .exhausted),
            (rules.exhaustedUpperBound + 1, rules.lowEnergyUpperBound, .lowEnergy),
            (rules.lowEnergyUpperBound + 1, rules.freshLegsBalance - 1, .normal),
            (rules.freshLegsBalance, RecoveryEnergyRules.supportedBalanceRange.upperBound, .freshLegs)
        ]
        return Self(schemaVersion: 1, formulaVersion: rules.formulaVersion, policy: policy.rawValue,
            bands: boundaries.map { lower, upper, tier in
                Band(minimumBalance: lower, maximumBalance: upper, tier: tier,
                    multiplier: policy == .immediateNeutral ? .init(numerator: 1, denominator: 1)
                        : RecoveryEnergyXPCalculator.multiplier(for: tier, rules: rules))
            })
    }

    public func forecast(balance: Int) -> Band? {
        guard isValid else { return nil }
        let balance = RecoveryEnergyCalculator.clampedBalance(balance)
        return bands.first { ($0.minimumBalance...$0.maximumBalance).contains(balance) }
    }

    public func forecastHeadline(balance: Int, canWrite: Bool = true) -> String? {
        guard let band = forecast(balance: balance) else { return nil }
        if finalizationPolicy == .immediateNeutral { return "NEXT WORKOUT · FULL XP" }
        if !canWrite { return "FULL XP FOR NOW" }
        if band.multiplier.value == 1 { return "NEXT WORKOUT · FULL XP" }
        return "NEXT WORKOUT · \(band.tier.displayName.uppercased()) · \(band.multiplier.displayValue)× XP"
    }

    public var multiplierExplanation: String? {
        guard isValid else { return nil }
        if finalizationPolicy == .immediateNeutral {
            return "Energy bonuses are switched off, so every workout earns full XP."
        }
        return "For your next workout: " + bands.map { band in
            let range = band.minimumBalance == band.maximumBalance
                ? "\(band.minimumBalance)" : "\(band.minimumBalance) to \(band.maximumBalance)"
            let award = band.multiplier.value == 1 ? "full XP" : "\(band.multiplier.displayValue)× XP"
            return "\(range) Energy earns \(award)"
        }.joined(separator: "; ") + "."
    }
}

public extension RecoveryEnergyXPMultiplier {
    var displayValue: String { String(format: "%.2f", locale: Locale(identifier: "en_GB"), value) }
}

/// Presentation of the saved outcome only. A new live policy cannot rewrite it.
public struct WorkoutEnergyReceiptCopy: Sendable, Equatable {
    public let multiplier: String
    public let explanation: String?
}

public extension RecoveryEnergyXPOutcomePayload {
    var receiptCopy: WorkoutEnergyReceiptCopy {
        let deadlineExplanation: String? = status == .neutralUnavailable
            && finalizationPolicy == .energyEvidence && evidenceSource == nil
            && neutralReason == "readingDeadlinePassed" && (try? validated()) != nil
            ? "Energy timed out. Full XP." : nil
        return WorkoutEnergyReceiptCopy(multiplier: status == .pending ? "×—" : "×" + multiplier.displayValue,
            explanation: status == .pending
                ? (finalizationPolicy == .immediateNeutral ? "Your workout is being processed."
                    : "Base XP is recorded while Energy is checked.") : deadlineExplanation)
    }
}
