import Foundation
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
        let stats = CombatStatistics.project(levelsBySkill: Self.uniform(level), weapon: nil)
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
        let stats = CombatStatistics.project(levelsBySkill: levels, weapon: nil)
        let rules = CombatRules.default
        #expect(stats.accuracy == 40)
        #expect(stats.defence == 10)   // endurance 10, flexibility 10; conditioning is not a defence source
        // Decision 10a: under v4 (the default) escape is endurance alone, not
        // the cardio mean, so the two cardio skills have distinct jobs.
        #expect(stats.escape == 10)
        #expect(stats.maxHit == (10 * 9 + 40 * 2) / 11)
        // Stamina still reads both cardio levels: (10 + 40) / 2 = 25.
        #expect(stats.stamina == rules.staminaBase + 25 * rules.staminaPerLevelNumerator / rules.staminaPerLevelDenominator)
        #expect(stats.staminaRegen == rules.staminaRegenBase
            + 25 * rules.staminaRegenPerLevelNumerator / rules.staminaRegenPerLevelDenominator)
        // Chi reads the prayer level and nothing else.
        #expect(stats.chi == rules.chiBase + 10 * rules.chiPerLevelNumerator / rules.chiPerLevelDenominator)

        // v2 and the frozen v3 keep the older combined escape statistic.
        #expect(CombatStatistics.project(levelsBySkill: levels, weapon: nil, rules: .v2).escape == 25)
        #expect(CombatStatistics.project(levelsBySkill: levels, weapon: nil, rules: .v3).escape == 25)
    }

    @Test("Stamina moves with the cardio levels only, and Chi with prayer only")
    func staminaAndChiInputs() {
        let base = CombatStatistics.project(levelsBySkill: Self.uniform(20), weapon: nil)

        var lifting = Self.uniform(20)
        for skill in Skill.lifting { lifting[skill] = 90 }
        let liftingOnly = CombatStatistics.project(levelsBySkill: lifting, weapon: nil)
        #expect(liftingOnly.stamina == base.stamina)
        #expect(liftingOnly.staminaRegen == base.staminaRegen)
        #expect(liftingOnly.chi == base.chi)

        var cardio = Self.uniform(20)
        cardio[.endurance] = 90
        cardio[.conditioning] = 90
        let cardioOnly = CombatStatistics.project(levelsBySkill: cardio, weapon: nil)
        #expect(cardioOnly.stamina > base.stamina)
        #expect(cardioOnly.staminaRegen >= base.staminaRegen)
        #expect(cardioOnly.chi == base.chi)

        var prayer = Self.uniform(20)
        prayer[.prayer] = 90
        let prayerOnly = CombatStatistics.project(levelsBySkill: prayer, weapon: nil)
        #expect(prayerOnly.chi > base.chi)
        #expect(prayerOnly.stamina == base.stamina)
    }

    @Test("Missing skills count as level one, as headline numbers do")
    func missingSkills() {
        let stats = CombatStatistics.project(levelsBySkill: [:], weapon: nil)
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
            let maxHit = CombatStatistics.project(levelsBySkill: levels, weapon: nil).maxHit
            #expect(maxHit >= previous)
            previous = maxHit
        }
    }

    @Test("v6 is the default for new fights; v2 to v7 are looked up by version. v3 is frozen exactly as shipped 27 September: only v4 changes Flee")
    func frozenRules() {
        #expect(CombatRules.default == CombatRules.v6)
        #expect(CombatRules.v2.schemaVersion == 2)
        #expect(CombatRules.v3.schemaVersion == 3)
        #expect(CombatRules.v4.schemaVersion == 4)
        #expect(!CombatRules.v2.damageFromWeaponSkills)
        #expect(CombatRules.v3.damageFromWeaponSkills)
        #expect(CombatRules.v4.damageFromWeaponSkills)
        // v3 is exactly its released definition: damage from weapon skills
        // and nothing else. A regression here would mean a real, already-open
        // v3 fight stops replaying to the same result.
        #expect(CombatRules.v3 == CombatRules(schemaVersion: 3, damageFromWeaponSkills: true))
        #expect(!CombatRules.v3.fleeIsEnduranceGamble)
        #expect(CombatRules.v3.fleeStaminaCost == 0)
        #expect(!CombatRules.v2.fleeIsEnduranceGamble)
        #expect(CombatRules.v4.fleeIsEnduranceGamble)
        // Ollie, 28 September 2026: unlock at Endurance 50; 5 Stamina per attempt.
        #expect(CombatRules.v4.fleeUnlockEnduranceLevel == 50)
        #expect(CombatRules.v4.fleeStaminaCost == 5)
        #expect(CombatRules.supported(schemaVersion: 2) == CombatRules.v2)
        #expect(CombatRules.supported(schemaVersion: 3) == CombatRules.v3)
        #expect(CombatRules.supported(schemaVersion: 4) == CombatRules.v4)
        #expect(CombatRules.supported(schemaVersion: 1) == nil)
        #expect(CombatRules.supported(schemaVersion: 5) == CombatRules.v5)
        #expect(CombatRules.supported(schemaVersion: 6) == CombatRules.v6)
        // v7 can be played but no fight opens under it: `FightDifficultyTests`
        // has to pass first.
        #expect(CombatRules.supported(schemaVersion: 7) == CombatRules.v7)
        #expect(CombatRules.supported(schemaVersion: 8) == nil)
        // v5 is v4 plus hit points from lifting and body mass, and nothing else.
        #expect(!CombatRules.v4.hitPointsFromLiftingAndMass)
        #expect(CombatRules.v5.hitPointsFromLiftingAndMass)
        #expect(CombatRules(
            schemaVersion: 5, damageFromWeaponSkills: true,
            escapePerPointPercent: 1, minimumEscapePercent: 15, maximumEscapePercent: 90,
            fleeIsEnduranceGamble: true, fleeUnlockEnduranceLevel: 50, fleeStaminaCost: 5,
            hitPointsFromLiftingAndMass: true
        ) == CombatRules.v5)
        // v6 is v5 plus the prayers as cards, and nothing else.
        #expect(!CombatRules.v5.prayersAreCards)
        #expect(CombatRules(
            schemaVersion: 6, damageFromWeaponSkills: true,
            escapePerPointPercent: 1, minimumEscapePercent: 15, maximumEscapePercent: 90,
            fleeIsEnduranceGamble: true, fleeUnlockEnduranceLevel: 50, fleeStaminaCost: 5,
            hitPointsFromLiftingAndMass: true, prayersAreCards: true
        ) == CombatRules.v6)
        #expect(CombatRules(
            schemaVersion: 4, damageFromWeaponSkills: true,
            escapePerPointPercent: 1, minimumEscapePercent: 15, maximumEscapePercent: 90,
            fleeIsEnduranceGamble: true, fleeUnlockEnduranceLevel: 50, fleeStaminaCost: 5
        ) == CombatRules.v4)
    }

    @Test("A client gets the newest rules it can play; one that names none gets v2, all phones knew before v3; a v3-max client still gets v3")
    func rulesForClient() {
        #expect(CombatRules.forClient(maximumVersion: nil) == CombatRules.v2)
        #expect(CombatRules.forClient(maximumVersion: 2) == CombatRules.v2)
        #expect(CombatRules.forClient(maximumVersion: 3) == CombatRules.v3)
        #expect(CombatRules.forClient(maximumVersion: 4) == CombatRules.v4)
        #expect(CombatRules.forClient(maximumVersion: 5) == CombatRules.v5)
        #expect(CombatRules.forClient(maximumVersion: 6) == CombatRules.v6)
        #expect(CombatRules.forClient(maximumVersion: 9) == CombatRules.v6)
        #expect(CombatRules.forClient(maximumVersion: 1) == nil)
    }

    @Test("Under v3 each attack's max hit is the mean of the skills it reads")
    func maxHitByAttack() {
        var levels = Self.uniform(10)
        levels[.back] = 60
        levels[.shoulders] = 41
        levels[.chest] = 30
        levels[.triceps] = 21
        levels[.quads] = 50
        levels[.glutes] = 70

        let maul = CombatStatistics.project(levelsBySkill: levels, weapon: "iron_maul", rules: .v3)
        #expect(maul.maxHitByAttack == [50, 50])      // (60 + 41) / 2, truncated
        let hands = CombatStatistics.project(levelsBySkill: levels, weapon: nil, rules: .v3)
        #expect(hands.maxHitByAttack == [25, 60])     // Punch (30 + 21) / 2, Kick (50 + 70) / 2
        let blade = CombatStatistics.project(levelsBySkill: levels, weapon: "quarry_blade", rules: .v3)
        #expect(blade.maxHitByAttack == [15, 15])     // forearms 10, triceps 21

        var forearmsOnly = levels
        forearmsOnly[.forearms] = 99
        #expect(CombatStatistics.project(levelsBySkill: forearmsOnly, weapon: "iron_maul", rules: .v3).maxHitByAttack
            == maul.maxHitByAttack, "a skill the maul does not read moved its damage")
        #expect(maul.maxHit == CombatStatistics.project(levelsBySkill: levels, weapon: nil, rules: .v2).maxHit)
    }

    @Test("Under v2 there are no per-attack figures, and the snapshot keeps its v2 keys")
    func v2SnapshotUnchanged() throws {
        let stats = CombatStatistics.project(levelsBySkill: Self.uniform(30), weapon: "iron_maul", rules: .v2)
        #expect(stats.maxHitByAttack == nil)
        let object = try #require(
            try JSONSerialization.jsonObject(with: try APIJSONCoding.encode(stats)) as? [String: Any]
        )
        #expect(Set(object.keys) == [
            "maxHit", "accuracy", "defence", "hitPoints", "stamina", "staminaRegen", "escape", "prayer", "chi"
        ])
    }

    @Test("Only v6 snapshots the highest lifting level; v3 to v5 keep their keys", arguments: [3, 4, 5, 6])
    func highestLiftingIsV6Only(version: Int) throws {
        let rules = try #require(CombatRules.supported(schemaVersion: version))
        var levels = Self.uniform(30)
        levels[.back] = 71
        // Neither is a lifting skill, however high it stands.
        levels[.endurance] = 90
        levels[.prayer] = 99
        let stats = CombatStatistics.project(levelsBySkill: levels, weapon: "iron_maul", rules: rules)
        #expect(stats.highestLifting == (version == 6 ? 71 : nil))
        let object = try #require(
            try JSONSerialization.jsonObject(with: try APIJSONCoding.encode(stats)) as? [String: Any]
        )
        let keys: Set<String> = [
            "maxHit", "accuracy", "defence", "hitPoints", "stamina", "staminaRegen", "escape", "prayer", "chi",
            "maxHitByAttack"
        ]
        #expect(Set(object.keys) == (version == 6 ? keys.union(["highestLifting"]) : keys))
    }

    // Decision 19 and Assumption A7: hit points = 20 + floor(4 × mean(lifting)
    // × √(body mass / 80 kg)), body mass the seven-day average (decision 35).

    static func lifting(_ level: Int, others: Int = 1) -> [Skill: Int] {
        Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, Skill.lifting.contains($0) ? level : others) })
    }

    @Test("Under v5 hit points follow mean lifting and body mass: the worked figures",
          arguments: [(50, 60.0, 193), (50, 80.0, 220), (50, 120.0, 264), (1, 80.0, 24), (99, 160.0, 580)])
    func liftingAndMass(lifting: Int, kilograms: Double, expected: Int) {
        let stats = CombatStatistics.project(
            levelsBySkill: Self.lifting(lifting), weapon: nil, bodyMassKilograms: kilograms, rules: .v5)
        #expect(stats.hitPoints == expected)
    }

    @Test("Under v5 body mass is held between 40 and 160 kg, and an unknown mass reads as 80 kg")
    func massClampAndFallback() {
        func hitPoints(_ kilograms: Double?) -> Int {
            CombatStatistics.project(
                levelsBySkill: Self.lifting(50), weapon: nil, bodyMassKilograms: kilograms, rules: .v5).hitPoints
        }
        #expect(hitPoints(30) == hitPoints(40))
        #expect(hitPoints(250) == hitPoints(160))
        #expect(hitPoints(nil) == hitPoints(80))
        #expect(hitPoints(nil) == 220)
    }

    @Test("Under v5 a balanced 80 kg character keeps the hit points v4 gave it", arguments: [1, 10, 25, 50, 75, 99])
    func balancedUnchanged(level: Int) {
        let v4 = CombatStatistics.project(levelsBySkill: Self.uniform(level), weapon: nil, rules: .v4)
        let v5 = CombatStatistics.project(
            levelsBySkill: Self.uniform(level), weapon: nil, bodyMassKilograms: 80, rules: .v5)
        #expect(v5.hitPoints == v4.hitPoints)
    }

    @Test("Under v5 cardio and the passive skills no longer move hit points; under v4 they still do")
    func cardioDoesNotMoveHitPoints() {
        var cardio = Self.lifting(30, others: 30)
        cardio[.endurance] = 99
        cardio[.conditioning] = 99
        cardio[.flexibility] = 99
        cardio[.prayer] = 99
        let plain = Self.lifting(30, others: 30)
        #expect(CombatStatistics.project(levelsBySkill: cardio, weapon: nil, bodyMassKilograms: 80, rules: .v5).hitPoints
            == CombatStatistics.project(levelsBySkill: plain, weapon: nil, bodyMassKilograms: 80, rules: .v5).hitPoints)
        #expect(CombatStatistics.project(levelsBySkill: cardio, weapon: nil, rules: .v4).hitPoints
            > CombatStatistics.project(levelsBySkill: plain, weapon: nil, rules: .v4).hitPoints)
    }

    @Test("v4 and earlier ignore body mass")
    func olderRulesIgnoreMass() {
        for rules in [CombatRules.v2, .v3, .v4] {
            let light = CombatStatistics.project(
                levelsBySkill: Self.lifting(50), weapon: nil, bodyMassKilograms: 50, rules: rules)
            let heavy = CombatStatistics.project(
                levelsBySkill: Self.lifting(50), weapon: nil, bodyMassKilograms: 150, rules: rules)
            #expect(light.hitPoints == heavy.hitPoints)
        }
    }
}
