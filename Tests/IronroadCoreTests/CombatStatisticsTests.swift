import Testing

@testable import IronroadCore

@Suite("Combat statistics")
struct CombatStatisticsTests {

    static func uniform(_ level: Int) -> [Skill: Int] {
        Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level) })
    }

    @Test("Uniform levels project to that level everywhere", arguments: [1, 30, 60, 99])
    func uniformProjection(level: Int) {
        let stats = CombatStatistics.project(levelsBySkill: Self.uniform(level))
        let rules = CombatRules.default
        #expect(stats.maxHit == level)
        #expect(stats.accuracy == level)
        #expect(stats.defence == level)
        #expect(stats.escape == level)
        #expect(stats.prayer == level)
        // Through the spec's own composite rather than assuming it equals the
        // level: 0.5 + 0.4 + 0.1 is not exactly 1 in floating point.
        let fitness = HeadlineNumbers.fitnessLevel(levelsBySkill: Self.uniform(level))
        #expect(stats.hitPoints == rules.baseHitPoints + rules.hitPointsPerFitnessLevel * fitness)
        #expect(stats.prayerPool == rules.prayerPoolBase
            + level * rules.prayerPoolPerLevelNumerator / rules.prayerPoolPerLevelDenominator)
    }

    @Test("Each statistic reads only its source skills")
    func sources() {
        var levels = Self.uniform(10)
        levels[.core] = 40
        levels[.forearms] = 40
        levels[.conditioning] = 40
        let stats = CombatStatistics.project(levelsBySkill: levels)
        #expect(stats.accuracy == 40)
        #expect(stats.defence == 10)   // endurance 10, flexibility 10; conditioning is not a defence source
        #expect(stats.escape == 25)    // endurance 10, conditioning 40
        #expect(stats.maxHit == (10 * 9 + 40 * 2) / 11)
    }

    @Test("Missing skills count as level one, as headline numbers do")
    func missingSkills() {
        let stats = CombatStatistics.project(levelsBySkill: [:])
        #expect(stats.maxHit == 1)
        #expect(stats.prayer == 1)
        #expect(stats.hitPoints == CombatRules.default.baseHitPoints + CombatRules.default.hitPointsPerFitnessLevel)
    }

    @Test("Raising a lifting level never lowers max hit")
    func monotoneMaxHit() {
        var previous = 0
        for level in 1...99 {
            var levels = Self.uniform(10)
            levels[.back] = level
            let maxHit = CombatStatistics.project(levelsBySkill: levels).maxHit
            #expect(maxHit >= previous)
            previous = maxHit
        }
    }

    @Test("The frozen v1 rules are the default and are looked up by version")
    func frozenRules() {
        #expect(CombatRules.default == CombatRules.v1)
        #expect(CombatRules.supported(schemaVersion: 1) == CombatRules.v1)
        #expect(CombatRules.supported(schemaVersion: 2) == nil)
    }
}
