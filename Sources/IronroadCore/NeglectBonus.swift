import Foundation

/// Pure neglect-bonus maths. No I/O, no state: every entry point takes the
/// totals it needs and returns a value.
///
/// `ironroad-app-spec.md`'s *Bonus XP events* section: "Neglect bonus. Any
/// muscle group more than 10 levels below your lifting average earns at the
/// `P` of that average rather than its own, until it closes the gap." Both
/// sides of the comparison read earned XP only (*The earned / granted
/// ledger*), so a lamp, Atrophy or muscle memory moves neither the average nor
/// the gap.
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
        /// The graded skills that took the average's `P` instead of their own.
        public let skillsAtAverage: Set<Skill>

        public init(liftingAverage: Double, skillsAtAverage: Set<Skill>) {
            self.liftingAverage = liftingAverage
            self.skillsAtAverage = skillsAtAverage
        }
    }

    /// The plain mean of all eleven lifting skills' earned levels, the
    /// neglected ones included. A skill with no totals yet stands at level 1.
    /// Never rounded, so a gap of a fraction over ten levels counts.
    public static func liftingAverage(totals: [Skill: SkillTotals]) -> Double {
        let levels = Skill.lifting.map { earnedLevel(of: $0, totals: totals) }
        return Double(levels.reduce(0, +)) / Double(levels.count)
    }

    /// Whether a skill is far enough behind to earn at the average's `P`. Only
    /// a lifting skill can be: Cardio, Flexibility and Prayer have no lifting
    /// average to fall behind.
    ///
    /// The spec's "until it closes the gap" is read here, and only here, without
    /// memory: a session that starts more than `levelsBelowAverage` behind takes
    /// the bonus, and one that starts within it does not. Nothing records that a
    /// skill was once neglected, so a replay needs no more than the totals.
    public static func isNeglected(
        _ skill: Skill, totals: [Skill: SkillTotals], liftingAverage: Double, rules: Rules
    ) -> Bool {
        skill.isLifting
            && liftingAverage - Double(earnedLevel(of: skill, totals: totals)) > rules.levelsBelowAverage
    }

    private static func earnedLevel(of skill: Skill, totals: [Skill: SkillTotals]) -> Int {
        totals[skill]?.earnedLevel ?? LevelCurve.minimumLevel
    }
}
