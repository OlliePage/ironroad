import Foundation

/// Pure muscle-memory maths. No I/O, no state: every entry point takes the
/// totals it needs and returns a number.
///
/// `ironroad-app-spec.md`'s *Atrophy* section: "Muscle memory. XP earned
/// toward a level you've previously held pays 2× until you're back at peak.
/// This isn't a sop — retained myonuclei mean regaining lost mass and
/// strength genuinely is faster than building it the first time, and the
/// mechanic should reflect that."
///
/// The mechanic is expressed as a *bonus* appended beside a session's base
/// XP rather than as a rewrite of the base XP itself, so the ledger keeps the
/// session's real earning intact and the bonus stays auditable as its own
/// line. The skill's peak is `earned + granted` — the bonus is not part of
/// it — which is what stops the bonus from ratcheting its own threshold
/// upwards (see `bonus(baseXP:total:peakLevel:rules:)`).
public enum MuscleMemory {

    /// The spec's single number for this mechanic.
    public struct Rules: Sendable, Equatable {
        /// The factor base XP pays while the skill is below a level it has
        /// held. The spec's 2. A multiplier of exactly 1 switches the
        /// mechanic off.
        public var multiplier: Double

        public init(multiplier: Double) {
            self.multiplier = multiplier
        }

        public static let `default` = Rules(multiplier: 2)
    }

    public enum RulesError: Error, Equatable {
        case invalidMultiplier(Double)
    }

    /// The smallest multiplier that makes sense: 1 pays base XP once, i.e.
    /// the mechanic is off. Anything below it would make regaining a level
    /// *slower* than earning it, which inverts the spec's intent.
    private static let minimumMultiplier: Double = 1

    /// Throws unless `multiplier` is finite and at least `minimumMultiplier`.
    ///
    /// Callers validate once when rules are loaded; `bonus` itself does not
    /// throw, because a stray configuration must degrade to "no bonus"
    /// rather than take down a scoring run.
    public static func validate(_ rules: Rules) throws {
        guard isUsable(rules.multiplier) else {
            throw RulesError.invalidMultiplier(rules.multiplier)
        }
    }

    private static func isUsable(_ multiplier: Double) -> Bool {
        multiplier.isFinite && multiplier >= minimumMultiplier
    }

    /// The bonus XP to append beside a session's base XP for one skill.
    ///
    /// - Parameters:
    ///   - baseXP: The session's XP for the skill before this bonus (already
    ///     after any equipment modifier).
    ///   - total: The skill's current total (earned + granted + earlier
    ///     bonuses − decayed) before this session.
    ///   - peakLevel: The level the skill's earned + granted XP reaches
    ///     ignoring decay. Clamped into the curve's range.
    ///   - rules: Validated by the caller; an invalid multiplier is treated
    ///     as 1 (no bonus) rather than trapping.
    ///
    /// The rule: with `threshold` the XP at which `peakLevel` starts and
    /// `gap = threshold − total`, every unit of base XP counts `multiplier`
    /// units while the total is below the threshold. So the portion of the
    /// session that pays the multiplier is
    ///
    /// ```
    /// doubledBase = min(baseXP, gap / multiplier)
    /// bonus       = (multiplier − 1) × doubledBase
    /// ```
    ///
    /// Consequences worth spelling out. Crediting `baseXP + bonus` never
    /// carries the total past the threshold by more than the undoubled
    /// remainder (`baseXP − doubledBase`), so a big session that crosses
    /// the threshold lands exactly where it would have with the doubled
    /// part filling the gap and the rest paying 1×. And once
    /// `total >= threshold` the gap is zero and the mechanic is silent, so
    /// the bonus can never itself push a skill *beyond* its old peak — the
    /// peak level (earned + granted, bonus excluded) never moves because
    /// of the bonus.
    ///
    /// That is the price worked out here. What is paid is this times the
    /// weekend, comeback, drink and Energy factors (`Projection`), as much as
    /// 3.63 times it, and past twice the gap closes with some left over.
    ///
    /// Returns 0 when the skill is at or above the threshold, when `baseXP`
    /// is not positive or not finite, or when `total` is not finite.
    public static func bonus(
        baseXP: Double,
        total: Double,
        peakLevel: Int,
        rules: Rules = .default
    ) -> Double {
        guard baseXP.isFinite, baseXP > 0, total.isFinite else { return 0 }

        // A multiplier below 1 or non-finite behaves as 1: no bonus.
        let multiplier = isUsable(rules.multiplier) ? rules.multiplier : minimumMultiplier
        guard multiplier > minimumMultiplier else { return 0 }

        // `LevelCurve.xp(forLevel:)` clamps too; clamping here as well keeps
        // this function's contract independent of that detail.
        let clampedLevel = min(max(peakLevel, LevelCurve.minimumLevel), LevelCurve.maximumLevel)
        let threshold = Double(LevelCurve.xp(forLevel: clampedLevel))

        let gap = max(0, threshold - total)
        guard gap > 0 else { return 0 }

        let doubledBase = min(baseXP, gap / multiplier)
        return (multiplier - 1) * doubledBase
    }

    /// `bonus(baseXP:total:peakLevel:rules:)` for every skill in a session,
    /// omitting skills whose bonus is 0 so the caller appends only real
    /// bonus lines. A skill with base XP but no entry in `totals` is treated
    /// as having no history — nothing to regain — and is omitted.
    public static func bonusBySkill(
        baseXPBySkill: [Skill: Double],
        totals: [Skill: (total: Double, peakLevel: Int)],
        rules: Rules = .default
    ) -> [Skill: Double] {
        var result: [Skill: Double] = [:]
        for (skill, baseXP) in baseXPBySkill {
            guard let history = totals[skill] else { continue }
            let amount = bonus(
                baseXP: baseXP, total: history.total, peakLevel: history.peakLevel, rules: rules
            )
            if amount > 0 {
                result[skill] = amount
            }
        }
        return result
    }
}
