import Foundation
import IronroadCore

/// What one skill does with no training at all, from its best level, at one
/// fading speed. The Settings page draws it, so the figures are worked out by
/// the same rules as the fading itself.
public struct FadingOutlook: Equatable, Sendable {
    public struct Step: Equatable, Sendable {
        public let day: Double
        public let level: Int
    }

    public static let days = 84.0

    public let skill: Skill
    public let best: Int
    /// One entry each time the level changes, the first at day zero.
    public let steps: [Step]
    /// As low as Hard would take the skill in the same time, so the drawing
    /// keeps one scale whichever speed is chosen.
    public let lowest: Int

    public init(skill: Skill, bestXP: Double, speed: SkillDecay.Speed) {
        self.skill = skill
        best = Self.level(skill, bestXP, speed, after: 0)
        var steps = [Step(day: 0, level: best)]
        for half in 1...Int(Self.days * 2) {
            let day = Double(half) / 2, level = Self.level(skill, bestXP, speed, after: day)
            if level != steps[steps.count - 1].level { steps.append(Step(day: day, level: level)) }
        }
        self.steps = steps
        lowest = Self.level(skill, bestXP, .hard, after: Self.days)
    }

    public func level(afterDays day: Double) -> Int { steps.last { $0.day <= day }?.level ?? best }

    /// The player's best lifting skill, or their best of any if they do not lift.
    public static func example(bestXP: [Skill: Double]) -> (skill: Skill, bestXP: Double)? {
        func best(of skills: [Skill]) -> (skill: Skill, bestXP: Double)? {
            skills.compactMap { skill in bestXP[skill].flatMap { $0 > 0 ? (skill, $0) : nil } }
                .reduce(nil) { kept, next in (kept?.1 ?? 0) >= next.1 ? kept : next }
        }
        return best(of: Skill.lifting) ?? best(of: Skill.allCases)
    }

    private static func level(_ skill: Skill, _ bestXP: Double, _ speed: SkillDecay.Speed, after days: Double) -> Int {
        let trained = Date(timeIntervalSince1970: 0)
        let left = SkillDecay.projection(peakXP: bestXP, lastFedAt: trained, evaluatedAt: trained.addingTimeInterval(days * 86_400),
                                         rules: speed.rules(from: ScoringVersion.current.decay.group(for: skill)))
        return LevelCurve.level(forXP: Int(min(left, Double(LevelCurve.xp(forLevel: LevelCurve.maximumLevel)))))
    }
}
