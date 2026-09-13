import Foundation

/// Read-only advice derived from the same earned levels and formula as Fitness.
/// Each route is independently sufficient, and is the smallest gain for that skill.
public struct FitnessLevelGuide: Sendable, Equatable {
    public struct Route: Sendable, Equatable, Identifiable {
        public let skill: Skill
        public let currentLevel: Int
        public let targetLevel: Int
        public var gain: Int { targetLevel - currentLevel }
        public var id: Skill { skill }
    }

    public let currentLevel: Int
    public let nextLevel: Int?
    public let routes: [Route]

    public init(levelsBySkill: [Skill: Int]) {
        let levels = Dictionary(uniqueKeysWithValues: Skill.allCases.map {
            ($0, min(99, max(1, levelsBySkill[$0] ?? 1)))
        })
        let current = HeadlineNumbers.fitnessLevel(levelsBySkill: levels)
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
                if HeadlineNumbers.fitnessLevel(levelsBySkill: proposed) > current {
                    candidates.append(Route(skill: skill, currentLevel: starting, targetLevel: target))
                    break
                }
            }
        }
        let order = Dictionary(uniqueKeysWithValues: Skill.allCases.enumerated().map { ($1, $0) })
        routes = candidates.sorted {
            $0.gain == $1.gain ? order[$0.skill]! < order[$1.skill]! : $0.gain < $1.gain
        }
    }
}
