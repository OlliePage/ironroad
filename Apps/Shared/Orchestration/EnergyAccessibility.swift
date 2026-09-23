import Foundation
import IronroadCore

/// What the Energy card, detail screen and Watch show besides colour, and what
/// VoiceOver says for them (rules S and C,
/// docs/superpowers/specs/2026-09-23-accessibility-design.md). VoiceOver names
/// the resource, balance, state and latest change without relying on the boot
/// icon or the ring's colour (docs/product/2026-09-02-energy-and-sleep-recovery.md).
public enum EnergyAccessibility {
    public static func band(_ band: RecoveryEnergyBand) -> StateCue {
        let tone: CueTone = switch band {
        case .energized: .progress
        case .ready: .levelUp
        case .recovering: .lagging
        case .low: .decay
        }
        return StateCue(tone: tone, text: band.displayName.uppercased())
    }

    public static func tier(_ tier: RecoveryEnergyXPTier) -> StateCue {
        let tone: CueTone = switch tier {
        case .freshLegs: .progress
        case .normal: .cream
        case .lowEnergy: .lagging
        case .exhausted: .decay
        }
        return StateCue(tone: tone, text: nextWorkoutHeadline(tier))
    }

    /// The badge under the balance.
    public static func nextWorkoutHeadline(_ tier: RecoveryEnergyXPTier) -> String {
        switch tier {
        case .freshLegs: "FRESH LEGS · 1.10× XP"
        case .normal: "NEXT WORKOUT · FULL XP"
        case .lowEnergy: "LOW ENERGY · 0.75× XP"
        case .exhausted: "EXHAUSTED · 0.25× XP"
        }
    }

    /// A ledger change: green and signed "+" when Energy rises, red and "-"
    /// when it falls, so the sign carries it without the colour.
    public static func change(_ appliedDelta: Int) -> StateCue {
        StateCue(tone: appliedDelta < 0 ? .decayText : .progress, text: signed(appliedDelta))
    }

    public static func signed(_ delta: Int) -> String {
        delta < 0 ? "-\(-delta)" : "+\(delta)"
    }

    /// The badge in words: no "×" or "·" for VoiceOver to spell out, the
    /// multiplier read from the calculator so it cannot drift from the award,
    /// and no "workout", which the app-wide speech rule bans.
    public static func spokenTier(_ tier: RecoveryEnergyXPTier, rules: RecoveryEnergyXPRules = .default) -> String {
        guard tier != .normal else { return "Full XP." }
        let multiplier = RecoveryEnergyXPCalculator.multiplier(for: tier, rules: rules).value
        return "\(tier.displayName): \(String(format: "%g", multiplier)) times XP."
    }

    /// The balance panel: resource, balance, state and the XP it means.
    public static func summary(balance: Int, band: RecoveryEnergyBand, rules: RecoveryEnergyXPRules = .default) -> String {
        let tier = RecoveryEnergyXPCalculator.tier(for: balance, rules: rules)
        return "Energy, \(balance) of 100, \(band.displayName). \(spokenTier(tier, rules: rules))"
    }

    /// The card: the summary and then the latest change, when there is one.
    public static func card(
        balance: Int, band: RecoveryEnergyBand, latest: RecoveryEnergyLedgerEntry?,
        rules: RecoveryEnergyXPRules = .default
    ) -> String {
        let summary = summary(balance: balance, band: band, rules: rules)
        guard let latest else { return summary }
        return summary + " " + latestChange(latest)
    }

    public static func latestChange(_ entry: RecoveryEnergyLedgerEntry) -> String {
        let amount = abs(entry.appliedDelta)
        switch entry.kind {
        case .sleep:
            return entry.isDeepSleepBonus
                ? "\(amount) bonus Energy restored for Deep sleep."
                : "\(amount) Energy restored from sleep."
        case .workout:
            return "\(amount) Energy spent by \(entry.title)."
        case .passiveRest:
            return "\(amount) Energy restored by rest."
        }
    }

    /// One row of recent changes. The title says what it was ("Sleep
    /// recovery", the workout's own name); a Deep sleep bonus says so first.
    public static func ledgerRow(_ entry: RecoveryEnergyLedgerEntry) -> String {
        let delta = entry.appliedDelta
        let change = delta > 0 ? "Restored \(delta) Energy"
            : delta < 0 ? "Spent \(-delta) Energy"
            : "No change"
        let title = entry.isDeepSleepBonus ? "Deep sleep bonus" : entry.title
        return "\(title). \(change), \(entry.balanceBefore) to \(entry.balanceAfter)."
    }
}
