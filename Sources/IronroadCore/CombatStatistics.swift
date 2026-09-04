import Foundation

/// The six numbers a character brings to a fight, read from levels and
/// nothing else. Never trained directly; never stored.
public struct CombatStatistics: Codable, Sendable, Equatable {
    public let maxHit: Int
    public let accuracy: Int
    public let defence: Int
    public let hitPoints: Int
    public let escape: Int
    public let prayer: Int
    public let prayerPool: Int

    public init(
        maxHit: Int, accuracy: Int, defence: Int, hitPoints: Int,
        escape: Int, prayer: Int, prayerPool: Int
    ) {
        self.maxHit = maxHit
        self.accuracy = accuracy
        self.defence = defence
        self.hitPoints = hitPoints
        self.escape = escape
        self.prayer = prayer
        self.prayerPool = prayerPool
    }

    public static func project(
        levelsBySkill: [Skill: Int],
        rules: CombatRules = .default
    ) -> CombatStatistics {
        func level(_ skill: Skill) -> Int {
            max(LevelCurve.minimumLevel,
                min(LevelCurve.maximumLevel, levelsBySkill[skill] ?? LevelCurve.minimumLevel))
        }
        func mean(_ skills: [Skill]) -> Int {
            skills.reduce(0) { $0 + level($1) } / skills.count
        }

        let prayer = level(.prayer)
        let clampedLevels = Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level($0)) })
        let fitness = HeadlineNumbers.fitnessLevel(levelsBySkill: clampedLevels)

        return CombatStatistics(
            maxHit: mean(Skill.lifting),
            accuracy: mean([.core, .forearms, .conditioning]),
            defence: mean([.endurance, .flexibility]),
            hitPoints: rules.baseHitPoints + rules.hitPointsPerFitnessLevel * fitness,
            escape: mean([.endurance, .conditioning]),
            prayer: prayer,
            prayerPool: rules.prayerPoolBase
                + prayer * rules.prayerPoolPerLevelNumerator / rules.prayerPoolPerLevelDenominator
        )
    }
}
