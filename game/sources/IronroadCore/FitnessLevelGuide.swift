import Foundation

/// Read-only advice derived from the same earned levels and formula as Power.
/// Each route is independently sufficient, is the smallest gain for that skill,
/// and routes are ranked by the experience they need, least first.
public struct FitnessLevelGuide: Sendable, Equatable {
    public struct Route: Sendable, Equatable, Identifiable {
        public let skill: Skill
        public let currentLevel: Int
        public let targetLevel: Int
        /// Experience still to earn in this skill to reach `targetLevel`.
        public let xpNeeded: Int
        public var gain: Int { targetLevel - currentLevel }
        public var id: Skill { skill }
    }

    public let currentLevel: Int
    public let nextLevel: Int?
    public let routes: [Route]

    public init(levelsBySkill: [Skill: Int], totalXPBySkill: [Skill: Double]? = nil) {
        let levels = Dictionary(uniqueKeysWithValues: Skill.allCases.map {
            ($0, min(99, max(1, levelsBySkill[$0] ?? 1)))
        })
        let current = HeadlineNumbers.powerLevel(levelsBySkill: levels)
        currentLevel = current
        nextLevel = current < 99 ? current + 1 : nil
        guard current < 99 else { routes = []; return }
        var candidates: [Route] = []
        for skill in Skill.allCases {
            let starting = levels[skill]!
            guard starting < 99 else { continue }
            for target in (starting + 1)...99 {
                var proposed = levels
                proposed[skill] = target
                if HeadlineNumbers.powerLevel(levelsBySkill: proposed) > current {
                    // Without a known total, the start of the current level keeps the ranking tied to training cost.
                    let total = totalXPBySkill?[skill] ?? Double(LevelCurve.xp(forLevel: starting))
                    let needed = max(0, (Double(LevelCurve.xp(forLevel: target)) - total).rounded(.up))
                    candidates.append(Route(skill: skill, currentLevel: starting, targetLevel: target, xpNeeded: Int(needed)))
                    break
                }
            }
        }
        let order = Dictionary(uniqueKeysWithValues: Skill.allCases.enumerated().map { ($1, $0) })
        routes = candidates.sorted {
            $0.xpNeeded == $1.xpNeeded ? order[$0.skill]! < order[$1.skill]! : $0.xpNeeded < $1.xpNeeded
        }
    }
}
