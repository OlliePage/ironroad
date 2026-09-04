import Testing

@testable import IronroadCore

@Suite("Combat statistics")
struct CombatStatisticsTests {

    static func uniform(_ level: Int) -> [Skill: Int] {
        Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level) })
    }

    @Test("Uniform levels project to that level everywhere", arguments: [1, 30, 60, 99])
    func uniformLevels(level: Int) {
        let rules = CombatRules.default
        let stats = CombatStatistics.project(levelsBySkill: Self.uniform(level))
        #expect(stats.maxHit == level)
        #expect(stats.accuracy == level)
        #expect(stats.defence == level)
        #expect(stats.escape == level)
        #expect(stats.prayer == level)
        let fitness = HeadlineNumbers.fitnessLevel(levelsBySkill: Self.uniform(level))
        #expect(stats.hitPoints == rules.baseHitPoints + rules.hitPointsPerFitnessLevel * fitness)
        #expect(stats.stamina == rules.staminaBase
            + level * rules.staminaPerLevelNumerator / rules.staminaPerLevelDenominator)
        #expect(stats.staminaRegen == rules.staminaRegenBase
            + level * rules.staminaRegenPerLevelNumerator / rules.staminaRegenPerLevelDenominator)
        #expect(stats.chi == rules.chiBase + level * rules.chiPerLevelNumerator / rules.chiPerLevelDenominator)
    }

    @Test("Each statistic reads only its source skills")
    func sources() {
        var levels = Self.uniform(10)
        levels[.core] = 40
        levels[.forearms] = 40
        levels[.conditioning] = 40
        let stats = CombatStatistics.project(levelsBySkill: levels)
        let rules = CombatRules.default
        #expect(stats.accuracy == 40)
        #expect(stats.defence == 10)   // endurance 10, flexibility 10; conditioning is not a defence source
        #expect(stats.escape == 25)    // endurance 10, conditioning 40
        #expect(stats.maxHit == (10 * 9 + 40 * 2) / 11)
        // Stamina reads the same two cardio levels as escape: (10 + 40) / 2 = 25.
        #expect(stats.stamina == rules.staminaBase + 25 * rules.staminaPerLevelNumerator / rules.staminaPerLevelDenominator)
        #expect(stats.staminaRegen == rules.staminaRegenBase
            + 25 * rules.staminaRegenPerLevelNumerator / rules.staminaRegenPerLevelDenominator)
        // Chi reads the prayer level and nothing else.
        #expect(stats.chi == rules.chiBase + 10 * rules.chiPerLevelNumerator / rules.chiPerLevelDenominator)
    }

    @Test("Stamina moves with the cardio levels only, and Chi with prayer only")
    func staminaAndChiInputs() {
        let base = CombatStatistics.project(levelsBySkill: Self.uniform(20))

        var lifting = Self.uniform(20)
        for skill in Skill.lifting { lifting[skill] = 90 }
        let liftingOnly = CombatStatistics.project(levelsBySkill: lifting)
        #expect(liftingOnly.stamina == base.stamina)
        #expect(liftingOnly.staminaRegen == base.staminaRegen)
        #expect(liftingOnly.chi == base.chi)

        var cardio = Self.uniform(20)
        cardio[.endurance] = 90
        cardio[.conditioning] = 90
        let cardioOnly = CombatStatistics.project(levelsBySkill: cardio)
        #expect(cardioOnly.stamina > base.stamina)
        #expect(cardioOnly.staminaRegen >= base.staminaRegen)
        #expect(cardioOnly.chi == base.chi)

        var prayer = Self.uniform(20)
        prayer[.prayer] = 90
        let prayerOnly = CombatStatistics.project(levelsBySkill: prayer)
        #expect(prayerOnly.chi > base.chi)
        #expect(prayerOnly.stamina == base.stamina)
    }

    @Test("Missing skills count as level one, as headline numbers do")
    func missingSkills() {
        let stats = CombatStatistics.project(levelsBySkill: [:])
        #expect(stats.maxHit == 1)
        #expect(stats.prayer == 1)
        #expect(stats.hitPoints == CombatRules.default.baseHitPoints + CombatRules.default.hitPointsPerFitnessLevel)
    }

    @Test("Raising a lifting level never lowers max hit")
    func monotone() {
        var previous = 0
        for level in 1...99 {
            var levels = Self.uniform(1)
            levels[.chest] = level
            let maxHit = CombatStatistics.project(levelsBySkill: levels).maxHit
            #expect(maxHit >= previous)
            previous = maxHit
        }
    }

    @Test("The frozen v2 rules are the default and are looked up by version")
    func frozenRules() {
        #expect(CombatRules.default == CombatRules.v2)
        #expect(CombatRules.default.schemaVersion == 2)
        #expect(CombatRules.supported(schemaVersion: 2) == CombatRules.v2)
        #expect(CombatRules.supported(schemaVersion: 1) == nil)
        #expect(CombatRules.supported(schemaVersion: 3) == nil)
    }
}
