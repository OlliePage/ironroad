import Foundation

/// Pure neglect-bonus maths. No I/O, no state: every entry point takes the
/// totals it needs and returns a value.
///
/// `ironroad-app-spec.md`'s *Bonus XP events* section: "Neglect bonus. Any
/// muscle group more than 10 levels below your lifting average earns at the
/// `P` of that average rather than its own, until it closes the gap." Both
/// sides of the comparison read earned XP only (*The earned / granted
/// ledger*), so a lamp, Atrophy or muscle memory moves neither the average nor
/// the gap. XP closes the gap, not sessions: one that gets there part-way earns
/// at the average's `P` up to that point and at the skill's own `P` after it.
///
/// `WorkoutScoring.grade` applies it, which is what keeps ingest, replay,
/// activity awards and forecasts in agreement. `ScoringVersion.v8` is the first
/// version to carry `Rules`.
public enum NeglectBonus {

    /// The spec's single number for this mechanic.
    public struct Rules: Sendable, Equatable {
        /// A lifting skill is neglected when it stands strictly more than this
        /// many levels below the lifting average. The spec's 10.
        public var levelsBelowAverage: Double

        public init(levelsBelowAverage: Double) {
            self.levelsBelowAverage = levelsBelowAverage
        }

        public static let `default` = Rules(levelsBelowAverage: 10)
    }

    /// Why a multiplier is not the skill's own `P`, so a receipt can name the
    /// reason.
    public struct Grading: Sendable, Equatable {
        /// The lifting average before the session, unrounded.
        public let liftingAverage: Double
        /// The base XP each neglected skill earned at the average's `P`. Less
        /// than the skill's whole base when the session closed the gap
        /// part-way: the rest earned at the skill's own `P`.
        public let baseXPAtAverage: [Skill: Double]

        public init(liftingAverage: Double, baseXPAtAverage: [Skill: Double]) {
            self.liftingAverage = liftingAverage
            self.baseXPAtAverage = baseXPAtAverage
        }
    }

    /// The plain mean of all eleven lifting skills' earned levels, the
    /// neglected ones included. A skill with no totals yet stands at level 1.
    /// Never rounded, so a gap of a fraction over ten levels counts.
    public static func liftingAverage(totals: [Skill: SkillTotals]) -> Double {
        let levels = Skill.lifting.map { earnedLevel(of: $0, totals: totals) }
        return Double(levels.reduce(0, +)) / Double(levels.count)
    }

    /// Whether a skill starts a session far enough behind to earn at the
    /// average's `P`. Only a lifting skill can: Cardio, Flexibility and Prayer
    /// have no lifting average to fall behind.
    ///
    /// This decides only that the bonus starts. Where in the session it stops is
    /// `xpToCloseGap`. Both read nothing but the totals before the session, so
    /// nothing records that a skill was once neglected. A workout and the cardio
    /// logged in it are graded one after the other, each from the totals it
    /// finds, so the first can still move the line for the second.
    public static func isNeglected(
        _ skill: Skill, totals: [Skill: SkillTotals], liftingAverage: Double, rules: Rules
    ) -> Bool {
        skill.isLifting
            && liftingAverage - Double(earnedLevel(of: skill, totals: totals)) > rules.levelsBelowAverage
    }

    /// The earned XP a neglected skill still needs to reach the line: the first
    /// level no longer more than `levelsBelowAverage` below the average, which
    /// stays where it stood before the session. Always more than zero, and nil
    /// for a skill that is not neglected.
    public static func xpToCloseGap(
        _ skill: Skill, totals: [Skill: SkillTotals], liftingAverage: Double, rules: Rules
    ) -> Double? {
        guard isNeglected(skill, totals: totals, liftingAverage: liftingAverage, rules: rules) else { return nil }
        let line = Int((liftingAverage - rules.levelsBelowAverage).rounded(.up))
        return Double(LevelCurve.xp(forLevel: line)) - (totals[skill]?.earned ?? 0)
    }

    /// What the skill page says while the bonus is paying, so a player can see
    /// why a muscle earns more and when that stops. Nil exactly when
    /// `WorkoutScoring.grade` would pay the next session nothing extra: a
    /// version without the rule, a skill that is not neglected, or one a lamp
    /// has already carried to a rate as good as the average's.
    ///
    /// Version 8 says "from lifting", because without outfits an Apple Health
    /// activity is graded under the version the phone sends, and no phone sends
    /// one with the rule yet. An outing logged in Hevy that feeds a lifting skill
    /// (a run, a ride, a row) does earn the bonus, unless Apple Health's record of
    /// the same outing arrived first: an activity keeps the version of the record
    /// that founded it. A server that counts outfits grades every new activity
    /// under its own gear-led version, so that one's line covers them all.
    public static func activeEffect(
        for skill: Skill, totals: [Skill: SkillTotals], version: ScoringVersion
    ) -> SkillActiveEffectPayload? {
        guard let rules = version.neglect, version.skillsTakingLevelMultiplier.contains(skill) else { return nil }
        let average = liftingAverage(totals: totals)
        let own = version.levelMultiplier(for: skill, atLevel: totals[skill]?.level ?? LevelCurve.minimumLevel)
        let atAverage = version.levelMultiplier(for: skill, atAverageLevel: average)
        guard isNeglected(skill, totals: totals, liftingAverage: average, rules: rules), atAverage > own else { return nil }
        // Never "+0%": beside a lamp the bonus can be worth less than half of one.
        let percentage = max(1, Int(((atAverage / own - 1) * 100).rounded()))
        return SkillActiveEffectPayload(
            id: "neglect:\(skill.rawValue)",
            title: "Neglect bonus",
            detail: "+\(percentage)% \(skill.displayName) XP \(version.gearLed == nil ? "from lifting " : "")until it is within "
                + "\(Int(rules.levelsBelowAverage)) levels of your lifting average",
            sourceKind: "bonus",
            effectKind: "neglect_xp_multiplier",
            expiresAt: nil
        )
    }

    private static func earnedLevel(of skill: Skill, totals: [Skill: SkillTotals]) -> Int {
        totals[skill]?.earnedLevel ?? LevelCurve.minimumLevel
    }
}
