import Foundation

/// The headline figures shown above the skill grid.
///
/// These live beside the level curve so the server and both apps use one
/// implementation of the maths.
public enum HeadlineNumbers {

    /// The sum of all fifteen skill levels. A missing skill is untrained and
    /// therefore starts at level 1 rather than level 0.
    public static func totalLevel(levelsBySkill: [Skill: Int]) -> Int {
        Skill.allCases.reduce(0) {
            $0 + (levelsBySkill[$1] ?? LevelCurve.minimumLevel)
        }
    }

    /// The combat-level analogue from the product specification.
    public static func fitnessLevel(levelsBySkill: [Skill: Int]) -> Int {
        func level(_ skill: Skill) -> Double {
            Double(levelsBySkill[skill] ?? LevelCurve.minimumLevel)
        }

        let lifting = Skill.lifting.map(level)
        guard !lifting.isEmpty else { return LevelCurve.minimumLevel }

        let mean = lifting.reduce(0, +) / Double(lifting.count)
        let base = (mean + (lifting.min() ?? Double(LevelCurve.minimumLevel))) / 2
        let cardio = (level(.endurance) + level(.conditioning)) / 2
        let passive = (level(.flexibility) + level(.prayer)) / 2

        return Int((0.5 * base + 0.4 * cardio + 0.1 * passive).rounded(.down))
    }
}

/// Platform-neutral state for one fixed-position grid tile.
public struct SkillDisplayState: Sendable, Equatable {
    public let skill: Skill
    public let level: Int
    public let progress: Double
    /// Eligibility signal for the future neglect mechanic. The MVP UI does
    /// not present this as an active multiplier because ingest does not award
    /// that multiplier yet.
    public let isLagging: Bool

    public init(skill: Skill, level: Int, progress: Double, isLagging: Bool) {
        self.skill = skill
        self.level = level
        self.progress = progress
        self.isLagging = isLagging
    }
}

extension HeadlineNumbers {

    /// Maps a server payload into one state per known skill in fixed grid
    /// order. Missing skills remain visible at level 1; future unknown skills
    /// do not make an older app reject the complete response.
    public static func displayStates(
        from payload: SkillsPayload,
        laggingThreshold: Int = 10
    ) -> [SkillDisplayState] {
        var levels: [Skill: Int] = [:]
        var progress: [Skill: Double] = [:]

        for entry in payload.skills {
            guard let skill = entry.resolvedSkill else { continue }
            levels[skill] = min(
                max(entry.level, LevelCurve.minimumLevel),
                LevelCurve.maximumLevel
            )
            progress[skill] = min(max(entry.progress, 0), 1)
        }

        let liftingLevels = Skill.lifting.map {
            Double(levels[$0] ?? LevelCurve.minimumLevel)
        }
        let liftingAverage = liftingLevels.isEmpty
            ? 0
            : liftingLevels.reduce(0, +) / Double(liftingLevels.count)

        return Skill.allCases.map { skill in
            let level = levels[skill] ?? LevelCurve.minimumLevel
            return SkillDisplayState(
                skill: skill,
                level: level,
                progress: progress[skill] ?? 0,
                isLagging: skill.isLifting
                    && Double(level) < liftingAverage - Double(laggingThreshold)
            )
        }
    }
}
