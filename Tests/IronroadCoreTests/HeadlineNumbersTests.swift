import Foundation
import Testing

@testable import IronroadCore

private func levels(_ value: Int) -> [Skill: Int] {
    Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, value) })
}

@Suite("Headline numbers")
struct HeadlineNumbersTests {

    @Test("Total level sums every skill")
    func totalLevel() {
        #expect(HeadlineNumbers.totalLevel(levelsBySkill: levels(1)) == Skill.allCases.count)
        #expect(HeadlineNumbers.totalLevel(levelsBySkill: levels(10)) == Skill.allCases.count * 10)
    }

    @Test("Maximum total level is 1,485")
    func maximumTotalLevel() {
        #expect(HeadlineNumbers.totalLevel(levelsBySkill: levels(99)) == 1_485)
    }

    @Test("A missing skill counts as level 1, never zero")
    func missingSkillIsLevelOne() {
        #expect(HeadlineNumbers.totalLevel(levelsBySkill: [:]) == Skill.allCases.count)
    }

    @Test("Power combines primary and ancillary averages at 70/30")
    func fitnessLevelWeighting() {
        var levelsBySkill = levels(50)
        levelsBySkill[.endurance] = 60
        levelsBySkill[.conditioning] = 40
        levelsBySkill[.flexibility] = 30
        levelsBySkill[.prayer] = 30

        // Primary changes cancel; two ancillary skills lose 40 × 0.0375 = 1.5.
        #expect(HeadlineNumbers.fitnessLevel(levelsBySkill: levelsBySkill) == 49)
    }

    @Test("A progression snapshot reports the Fitness change with the same formula")
    func snapshotFitnessChange() {
        let unchanged = WorkoutOutcomeProgressionSnapshot(asOf: .init(timeIntervalSince1970: 0), skills: Skill.allCases.map {
            .init(skill: $0, totalXPBefore: 0, totalXPAfter: 10, levelBefore: 1, levelAfter: 1)
        })
        #expect(unchanged.fitnessLevelChange == .init(before: 1, after: 1))
        #expect(unchanged.fitnessLevelIncrease == nil)
        // Chest alone from 1 to 60 lifts Power from 1 to 7.
        let raised = WorkoutOutcomeProgressionSnapshot(asOf: .init(timeIntervalSince1970: 0), skills: Skill.allCases.map {
            .init(skill: $0, totalXPBefore: 0, totalXPAfter: $0 == .chest ? Double(LevelCurve.xp(forLevel: 60)) : 0,
                  levelBefore: 1, levelAfter: $0 == .chest ? 60 : 1)
        })
        var after = levels(1)
        after[.chest] = 60
        #expect(raised.fitnessLevelChange == .init(before: 1, after: HeadlineNumbers.fitnessLevel(levelsBySkill: after)))
        #expect(raised.fitnessLevelIncrease == WorkoutOutcomeFitnessLevelChange(before: 1, after: 7))
        #expect(raised.fitnessLevelIncrease?.change == 6)
    }

    @Test("Power's best is the highest it stood at any one time, not what the skills' own bests would come to")
    func bestPower() {
        let high = Double(LevelCurve.xp(forLevel: 30))
        func best(_ changes: [(day: Double, skill: Skill, xp: Double)]) -> Int {
            HeadlineNumbers.bestsHeld(changes.map { .init(at: Date(timeIntervalSince1970: $0.day * 86_400), skill: $0.skill, xp: $0.xp) }).power
        }
        #expect(best([(1, .chest, high), (2, .chest, -high), (3, .back, high)]) == 4)
        #expect(best([(1, .chest, high), (2, .back, high), (3, .chest, -high)]) == 7)
        #expect(best([(1, .chest, high), (2, .back, high), (2, .chest, -high)]) == 4, "One moment counts as one")
        #expect(best([]) == 1)
    }

    @Test("A skill's best is a level it stood at, and the rules' number is what its XP would come to had none faded")
    func bestHeldAndTheRulesNumber() {
        let changes = [98_500.0, -48_500, 8_000].enumerated().map { day, xp in
            HeadlineNumbers.XPChange(at: Date(timeIntervalSince1970: Double(day) * 86_400), skill: .endurance, xp: xp)
        }
        let now = SkillTotals(skill: .endurance, earned: 106_500, granted: 0, decayed: 48_500)
        #expect(HeadlineNumbers.bestsHeld(changes).level(of: now) == 49)
        #expect(now.peakLevel == 50)
        // Never under where it stands, whatever the changes come to.
        #expect(HeadlineNumbers.BestsHeld(power: 1, levels: [:]).level(of: now) == now.level)
    }

    @Test("Ancillary levels still contribute to Power")
    func worstSkillDrags() {
        var balanced = levels(50)
        balanced[.endurance] = 50
        balanced[.conditioning] = 50

        var lopsided = balanced
        lopsided[.calves] = 10

        #expect(
            HeadlineNumbers.fitnessLevel(levelsBySkill: lopsided)
                < HeadlineNumbers.fitnessLevel(levelsBySkill: balanced)
        )
    }

    @Test("An all-99 profile reaches fitness level 99")
    func maximumFitnessLevel() {
        #expect(HeadlineNumbers.fitnessLevel(levelsBySkill: levels(99)) == 99)
    }
    @Test("September 19 profile is Power 21 without rebalancing combat")
    func screenshotProfile() {
        let profile: [Skill: Int] = [.chest: 33, .back: 45, .shoulders: 28,
            .biceps: 20, .triceps: 24, .forearms: 20, .quads: 24,
            .hamstrings: 26, .glutes: 33, .calves: 1, .core: 12,
            .endurance: 2, .conditioning: 10, .flexibility: 1, .prayer: 1]
        #expect(HeadlineNumbers.totalLevel(levelsBySkill: profile) == 280)
        #expect(HeadlineNumbers.powerLevel(levelsBySkill: profile) == 21)
        #expect(HeadlineNumbers.legacyCombatLevel(levelsBySkill: profile) == 8)
        // Power level never fed combat: under v4 hit points still read the legacy fitness level.
        #expect(CombatStatistics.project(levelsBySkill: profile, weapon: nil, rules: .v4).hitPoints == 52)
        // v5 (decision 19): mean lifting 266 / 11 = 24 at 80 kg, so 20 + 4 × 24 = 116.
        #expect(CombatStatistics.project(levelsBySkill: profile, weapon: nil, bodyMassKilograms: 80, rules: .v5)
            .hitPoints == 116)
    }

    @Test("Every skill contributes at its group weight, rounding only the final result", arguments: Skill.allCases)
    func groupWeightAndBoundary(_ skill: Skill) {
        let primary = skill.powerGroup == .primary
        #expect(HeadlineNumbers.powerLevel(levelsBySkill: [skill: primary ? 5 : 14]) == 1)
        #expect(HeadlineNumbers.powerLevel(levelsBySkill: [skill: primary ? 6 : 15]) == 2)
        #expect(HeadlineNumbers.powerLevel(levelsBySkill: [skill: 99]) == (primary ? 11 : 5))
    }

    @Test("Approved fixed groups cover every skill exactly once without changing scoring categories")
    func approvedGroups() {
        #expect(Skill.PowerGroup.primary.skills == [.chest, .back, .quads, .hamstrings, .glutes, .endurance, .conditioning])
        #expect(Skill.PowerGroup.ancillary.skills == [.shoulders, .biceps, .triceps, .forearms, .calves, .core, .flexibility, .prayer])
        #expect(Set(Skill.PowerGroup.allCases.flatMap(\.skills)) == Set(Skill.allCases))
        #expect(Skill.core.category == .lifting && Skill.endurance.category == .cardio)
        for group in Skill.PowerGroup.allCases {
            let profile = Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, $0.powerGroup == group ? 81 : 1) })
            #expect(HeadlineNumbers.powerLevel(levelsBySkill: profile) == (group == .primary ? 57 : 25))
        }
    }

    @Test("Missing and malformed levels are bounded before arithmetic")
    func powerBounds() {
        #expect(HeadlineNumbers.powerLevel(levelsBySkill: [:]) == 1)
        #expect(HeadlineNumbers.powerLevel(levelsBySkill: levels(Int.min)) == 1)
        #expect(HeadlineNumbers.powerLevel(levelsBySkill: levels(Int.max)) == 99)
        for level in 1...99 {
            #expect(HeadlineNumbers.powerLevel(levelsBySkill: levels(level)) == level)
        }
    }

    @Test("The lowest skill is the one with the lowest current level, wherever it sits in the grid")
    func lowestSkill() {
        #expect(HeadlineNumbers.lowestSkill(levelsBySkill: levels(40)) == .chest)
        for skill in Skill.allCases {
            var profile = levels(40)
            profile[skill] = 12
            #expect(HeadlineNumbers.lowestSkill(levelsBySkill: profile) == skill)
        }
        let profile: [Skill: Int] = [.chest: 33, .back: 45, .shoulders: 28,
            .biceps: 20, .triceps: 24, .forearms: 20, .quads: 24,
            .hamstrings: 26, .glutes: 33, .calves: 3, .core: 12,
            .endurance: 2, .conditioning: 10, .flexibility: 4, .prayer: 5]
        #expect(HeadlineNumbers.lowestSkill(levelsBySkill: profile) == .endurance)
    }

    @Test("Lowest-skill ties go to the earlier skill in the fixed grid order")
    func lowestSkillTies() {
        var profile = levels(50)
        profile[.prayer] = 7
        profile[.calves] = 7
        profile[.biceps] = 9
        #expect(HeadlineNumbers.lowestSkill(levelsBySkill: profile) == .calves)
        profile[.shoulders] = 7
        #expect(HeadlineNumbers.lowestSkill(levelsBySkill: profile) == .shoulders)
    }

    @Test("A missing skill counts as level 1 when choosing the lowest skill")
    func lowestSkillMissing() {
        var profile = levels(30)
        profile[.core] = nil
        #expect(HeadlineNumbers.lowestSkill(levelsBySkill: profile) == .core)
        profile[.chest] = 1
        #expect(HeadlineNumbers.lowestSkill(levelsBySkill: profile) == .chest)
        #expect(HeadlineNumbers.lowestSkill(levelsBySkill: [:]) == .chest)
    }

}
