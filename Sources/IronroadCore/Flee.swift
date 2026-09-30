import Foundation

/// `locked(escape, species, rules) → Bool`, `chancePercent(escape, species,
/// rules) → Int`: the two pure functions behind the Flee button, shared by
/// the live fight (`FightState`) and the encounter card's seedless preview,
/// so the two can never drift (decision 10a).
///
/// Under v2 and v3 (v3 frozen, live in production since 27 September), Flee
/// is the older escape-statistic design: locked below each species' own
/// `escapeThreshold`, and the same figure doubles as the roll's pivot. Both
/// replay under it forever; the design below never touches either.
///
/// Under v4, Flee is an endurance gamble: `escape` is endurance alone
/// (`CombatStatistics.project`), the lock is one flat level for every
/// species (`fleeUnlockEnduranceLevel`), and the roll is measured against the
/// species' `pursuitRating` instead:
/// `P(escape) = clamp(0.5 + (endurance − pursuit) × 0.01, 0.15, 0.90)`.
public enum Flee {
    public static func locked(escape: Int, species: Species, rules: CombatRules) -> Bool {
        rules.fleeIsEnduranceGamble
            ? escape < rules.fleeUnlockEnduranceLevel
            : escape < species.escapeThreshold
    }

    public static func chancePercent(escape: Int, species: Species, rules: CombatRules) -> Int {
        let pursuit = rules.fleeIsEnduranceGamble ? species.pursuitRating : species.escapeThreshold
        return max(
            rules.minimumEscapePercent,
            min(
                rules.maximumEscapePercent,
                rules.escapeBasePercent + (escape - pursuit) * rules.escapePerPointPercent
            )
        )
    }

    /// The level the encounter card and the fight's lock line quote: the flat
    /// v4 floor, or v2/v3's per-species threshold.
    public static func unlockLevel(species: Species, rules: CombatRules) -> Int {
        rules.fleeIsEnduranceGamble ? rules.fleeUnlockEnduranceLevel : species.escapeThreshold
    }
}
