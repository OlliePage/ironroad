import Foundation

/// The numbers a character brings to a fight, read from levels and nothing
/// else. Never trained directly; never stored. Hit points, Stamina and Chi
/// are the three bars; the rest are the legible statistics behind them.
public struct CombatStatistics: Codable, Sendable, Equatable {
    public let maxHit: Int
    public let accuracy: Int
    public let defence: Int
    public let hitPoints: Int
    /// Maximum Stamina, full at every fight's start.
    public let stamina: Int
    /// Stamina returned at the start of every turn after the first.
    public let staminaRegen: Int
    public let escape: Int
    public let prayer: Int
    /// The Chi pool, full at every fight's start and never refilled during it.
    public let chi: Int

    public init(
        maxHit: Int, accuracy: Int, defence: Int, hitPoints: Int,
        stamina: Int, staminaRegen: Int, escape: Int, prayer: Int, chi: Int
    ) {
        self.maxHit = maxHit
        self.accuracy = accuracy
        self.defence = defence
        self.hitPoints = hitPoints
        self.stamina = stamina
        self.staminaRegen = staminaRegen
        self.escape = escape
        self.prayer = prayer
        self.chi = chi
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
        let cardio = mean([.endurance, .conditioning])
        let clampedLevels = Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level($0)) })
        let fitness = HeadlineNumbers.legacyCombatLevel(levelsBySkill: clampedLevels)

        return CombatStatistics(
            maxHit: mean(Skill.lifting),
            accuracy: mean([.core, .forearms, .conditioning]),
            defence: mean([.endurance, .flexibility]),
            hitPoints: rules.baseHitPoints + rules.hitPointsPerFitnessLevel * fitness,
            stamina: rules.staminaBase
                + cardio * rules.staminaPerLevelNumerator / rules.staminaPerLevelDenominator,
            staminaRegen: rules.staminaRegenBase
                + cardio * rules.staminaRegenPerLevelNumerator / rules.staminaRegenPerLevelDenominator,
            escape: cardio,
            prayer: prayer,
            chi: rules.chiBase + prayer * rules.chiPerLevelNumerator / rules.chiPerLevelDenominator
        )
    }
}
