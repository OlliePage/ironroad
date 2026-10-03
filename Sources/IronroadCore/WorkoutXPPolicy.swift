import Foundation

/// One row of the published multiplier table: the Energy balances a tier
/// covers and what the server pays a workout started there, under the policy
/// the deployment runs now.
public struct WorkoutXPPolicyTierPayload: Codable, Sendable, Equatable {
    public let tier: RecoveryEnergyXPTier
    public let minimumBalance: Int
    public let maximumBalance: Int
    public let multiplier: RecoveryEnergyXPMultiplier

    public init(
        tier: RecoveryEnergyXPTier,
        minimumBalance: Int,
        maximumBalance: Int,
        multiplier: RecoveryEnergyXPMultiplier
    ) {
        self.tier = tier
        self.minimumBalance = minimumBalance
        self.maximumBalance = maximumBalance
        self.multiplier = multiplier
    }
}

/// The server's current workout XP finalisation policy and the multiplier
/// table it implies (audit F05/F15, card PC7). The server publishes this on
/// `GET /workouts` so every Energy surface renders what the server will pay,
/// never a table the app hard-codes: under `immediateNeutral` every row is
/// 1.00×, so no balance can promise a bonus or a reduction.
///
/// Optional on the wire. An older server omits it, and the app then falls
/// back to the newest stored workout's own policy (the `sh-first-run-truth`
/// design); with neither it promises nothing.
public struct WorkoutXPPolicyPayload: Codable, Sendable, Equatable {
    public let finalizationPolicy: WorkoutXPFinalizationPolicy
    public let formulaVersion: Int
    /// Highest balances first. Together the rows cover every balance from
    /// `RecoveryEnergyRules.minimumBalance` to `maximumBalance` exactly once.
    public let tiers: [WorkoutXPPolicyTierPayload]

    public init(
        finalizationPolicy: WorkoutXPFinalizationPolicy,
        formulaVersion: Int,
        tiers: [WorkoutXPPolicyTierPayload]
    ) {
        self.finalizationPolicy = finalizationPolicy
        self.formulaVersion = formulaVersion
        self.tiers = tiers
    }

    /// The table a deployment running `policy` publishes. Built from the same
    /// rules `RecoveryEnergyXPCalculator` scores with, so the published table
    /// and the awarded XP cannot drift apart.
    public static func published(
        policy: WorkoutXPFinalizationPolicy,
        rules: RecoveryEnergyXPRules = .default,
        energyRules: RecoveryEnergyRules = .default
    ) -> Self {
        let ranges: [(RecoveryEnergyXPTier, Int, Int)] = [
            (.freshLegs, rules.freshLegsBalance, energyRules.maximumBalance),
            (.normal, rules.lowEnergyUpperBound + 1, rules.freshLegsBalance - 1),
            (.lowEnergy, rules.exhaustedUpperBound + 1, rules.lowEnergyUpperBound),
            (.exhausted, energyRules.minimumBalance, rules.exhaustedUpperBound)
        ]
        return WorkoutXPPolicyPayload(
            finalizationPolicy: policy,
            formulaVersion: rules.formulaVersion,
            tiers: ranges.map { tier, minimum, maximum in
                WorkoutXPPolicyTierPayload(
                    tier: tier,
                    minimumBalance: minimum,
                    maximumBalance: maximum,
                    multiplier: policy == .immediateNeutral
                        ? rules.normalMultiplier
                        : RecoveryEnergyXPCalculator.multiplier(for: tier, rules: rules)
                )
            }
        )
    }

    /// The row covering `balance`, after clamping it to the Energy range.
    public func row(forBalance balance: Int) -> WorkoutXPPolicyTierPayload? {
        let clamped = RecoveryEnergyCalculator.clampedBalance(balance)
        return tiers.first { $0.minimumBalance <= clamped && clamped <= $0.maximumBalance }
    }

    /// True when no balance changes a workout's XP: every row pays full XP.
    public var isNeutral: Bool {
        tiers.allSatisfy { $0.multiplier.isFull }
    }

    /// A decoded table is trusted only when every balance falls in exactly
    /// one row and every multiplier is a sane rational. Anything else is
    /// treated as absent, so a malformed or future table can never make a
    /// screen promise a multiplier the server did not state.
    public var isValid: Bool {
        guard formulaVersion > 0, !tiers.isEmpty else { return false }
        guard tiers.allSatisfy({
            $0.minimumBalance <= $0.maximumBalance
                && $0.multiplier.numerator >= 0
                && $0.multiplier.denominator > 0
                && $0.multiplier.denominator <= 1_000_000
                && $0.multiplier.numerator <= $0.multiplier.denominator * 100
        }) else { return false }
        let rules = RecoveryEnergyRules.default
        for balance in rules.minimumBalance...rules.maximumBalance {
            let covering = tiers.filter {
                $0.minimumBalance <= balance && balance <= $0.maximumBalance
            }
            guard covering.count == 1 else { return false }
        }
        return true
    }

    /// What every Energy surface renders from: the server's published table
    /// when it sent a valid one; otherwise the policy saved on the newest
    /// stored workout (an older server); otherwise nothing.
    public static func resolved(
        published: Self?,
        newestSavedPolicy: WorkoutXPFinalizationPolicy?
    ) -> Self? {
        if let published, published.isValid { return published }
        return newestSavedPolicy.map { Self.published(policy: $0) }
    }
}

public extension RecoveryEnergyXPMultiplier {
    /// Exactly 1×, whatever the fraction's spelling (1/1, 2/2, ...).
    var isFull: Bool { numerator == denominator }

    /// Two decimal places from integer arithmetic ("1.10", "0.75", "0.25"),
    /// so the text never depends on a platform's `String(format:)`.
    var displayText: String {
        let hundredths = (numerator * 100 + denominator / 2) / denominator
        let fraction = hundredths % 100
        return "\(hundredths / 100).\(fraction < 10 ? "0" : "")\(fraction)"
    }
}

public extension RecoveryEnergyXPTier {
    /// The upper-case label the Energy surfaces pair with a multiplier.
    var forecastLabel: String {
        switch self {
        case .freshLegs: "FRESH LEGS"
        case .normal: "NORMAL ENERGY"
        case .lowEnergy: "LOW ENERGY"
        case .exhausted: "EXHAUSTED"
        }
    }
}

/// What the Energy card and its detail promise for the next workout, read
/// from the published policy rather than the balance alone.
public struct RecoveryEnergyForecast: Sendable, Equatable {
    /// Nil when the policy is unknown; the forecast then promises nothing.
    public let multiplier: RecoveryEnergyXPMultiplier?
    /// The tier whose multiplier changes the award. Nil when the next workout
    /// earns full XP (including every balance under a neutral policy), so
    /// surfaces colour it as an ordinary award.
    public let effectiveTier: RecoveryEnergyXPTier?
    /// Nil when nothing is known about the policy.
    public let headline: String?

    public static let fullXPHeadline = "NEXT WORKOUT · FULL XP"

    public init(balance: Int, policy: WorkoutXPPolicyPayload?) {
        guard let policy, let row = policy.row(forBalance: balance) else {
            multiplier = nil
            effectiveTier = nil
            headline = nil
            return
        }
        multiplier = row.multiplier
        if row.multiplier.isFull {
            effectiveTier = nil
            headline = Self.fullXPHeadline
        } else {
            effectiveTier = row.tier
            headline = "\(row.tier.forecastLabel) · \(row.multiplier.displayText)× XP"
        }
    }

    /// The "How Energy works" paragraph. The multiplier sentence is written
    /// from the published table, so it says "switched off" when every row
    /// pays full XP and never quotes a number the server does not pay.
    public static func explainer(policy: WorkoutXPPolicyPayload?) -> String {
        let base = "Completed workouts spend Energy. Every three complete hours restores one point, and connected Apple Health sleep can restore more from duration and continuity. A canonical night with at least 1h 30m of automatic Deep sleep earns a separate top-up of about 10% of that night’s recovery (for example, +27 then +3)."
        let close = "Energy never blocks a workout."
        guard let policy else {
            // Nothing known yet: describe the bonuses as conditional, the
            // `sh-first-run-truth` wording, rather than promise them.
            let table = tableSentence(.published(policy: .energyEvidence))
            return "When Energy bonuses are on: \(base) Starting Energy sets the XP: \(table) \(close)"
        }
        if policy.isNeutral {
            return "\(base) Energy bonuses are switched off, so every workout earns full XP. \(close)"
        }
        return "\(base) Starting Energy sets the XP: \(tableSentence(policy)) \(close)"
    }

    private static func tableSentence(_ policy: WorkoutXPPolicyPayload) -> String {
        let rows = policy.tiers.sorted { $0.maximumBalance > $1.maximumBalance }
        let parts = rows.map { row -> String in
            let range: String
            if row.minimumBalance == row.maximumBalance {
                range = "\(row.minimumBalance)"
            } else if row.minimumBalance <= RecoveryEnergyRules.default.minimumBalance {
                range = "below \(row.maximumBalance + 1)"
            } else {
                range = "\(row.minimumBalance)–\(row.maximumBalance)"
            }
            let effect = row.multiplier.isFull
                ? "full XP"
                : "\(row.multiplier.displayText)× XP"
            return "\(range) earns \(effect)"
        }
        guard parts.count > 1, let last = parts.last else {
            return (parts.first ?? "") + "."
        }
        return parts.dropLast().joined(separator: "; ") + "; and " + last + "."
    }
}

/// The one outcome copy Home, the Adventure Log and both workout details
/// show for a workout's Energy result.
public struct RecoveryEnergyXPOutcomeCopy: Sendable, Equatable {
    public let headline: String
    public let explanation: String
    /// Shown in place of the skill split while base XP waits; nil otherwise.
    public let pendingHistoryExplanation: String?
    /// True when the outcome reads as an ordinary award with no Energy
    /// effect, so surfaces show it without an Energy cost panel.
    public let isNeutral: Bool

    public init(
        headline: String,
        explanation: String,
        pendingHistoryExplanation: String?,
        isNeutral: Bool
    ) {
        self.headline = headline
        self.explanation = explanation
        self.pendingHistoryExplanation = pendingHistoryExplanation
        self.isNeutral = isNeutral
    }
}

public extension RecoveryEnergyXPOutcomePayload {
    /// The outcome's copy, given the policy the deployment runs now.
    ///
    /// An applied outcome always reads as what it paid: its own stored tier
    /// and multiplier. An outcome that never applied a multiplier reads as an
    /// ordinary award when it was saved under `immediateNeutral` or when the
    /// deployment is neutral now. The second case normalises legacy rows:
    /// rows written before migration v33 default to `energyEvidence` and
    /// expired to `neutralUnavailable`, and "Energy unavailable" beside a card
    /// that says Energy bonuses are off contradicts it (audit F15/F42). Their
    /// XP is identical either way, base XP at 1.00×.
    func copy(currentPolicy: WorkoutXPFinalizationPolicy?) -> RecoveryEnergyXPOutcomeCopy {
        let reportsNeutral = status != .applied
            && (finalizationPolicy == .immediateNeutral || currentPolicy == .immediateNeutral)
        if reportsNeutral {
            if status == .pending {
                return RecoveryEnergyXPOutcomeCopy(
                    headline: "WORKOUT XP PROCESSING",
                    explanation: "Your workout is being processed.",
                    pendingHistoryExplanation: "Your workout is being processed.",
                    isNeutral: true
                )
            }
            return RecoveryEnergyXPOutcomeCopy(
                headline: "WORKOUT XP RECORDED",
                explanation: "XP was added when this workout arrived.",
                pendingHistoryExplanation: nil,
                isNeutral: true
            )
        }
        switch status {
        case .pending:
            return RecoveryEnergyXPOutcomeCopy(
                headline: "ENERGY XP PENDING",
                explanation: "Base XP is safe while the iPhone verifies pre-workout Energy.",
                pendingHistoryExplanation: "Base XP is recorded while Energy finalisation is pending.",
                isNeutral: false
            )
        case .neutralUnavailable:
            return RecoveryEnergyXPOutcomeCopy(
                headline: "ENERGY UNAVAILABLE · BASE XP",
                explanation: "Recovery evidence was incomplete, so no bonus or reduction was applied.",
                pendingHistoryExplanation: nil,
                isNeutral: false
            )
        case .applied:
            let headline = tier.map {
                "\($0.forecastLabel) · \(multiplier.displayText)× XP"
            } ?? "ENERGY XP"
            let balance = preWorkoutBalance ?? 0
            return RecoveryEnergyXPOutcomeCopy(
                headline: headline,
                explanation: "Started at \(balance)/100 Energy · \(Self.wholeXP(baseXP)) → \(Self.wholeXP(awardedXP)) XP",
                pendingHistoryExplanation: nil,
                isNeutral: false
            )
        }
    }

    private static func wholeXP(_ value: Double) -> String {
        guard value.isFinite else { return "0" }
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        formatter.minimumFractionDigits = 0
        formatter.usesGroupingSeparator = true
        formatter.roundingMode = .halfEven
        return formatter.string(from: NSNumber(value: value)) ?? "\(value.rounded())"
    }
}
