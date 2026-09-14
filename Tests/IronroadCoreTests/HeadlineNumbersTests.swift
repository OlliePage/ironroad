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

    @Test("Fitness level applies the specification's weighting")
    func fitnessLevelWeighting() {
        var levelsBySkill = levels(50)
        levelsBySkill[.endurance] = 60
        levelsBySkill[.conditioning] = 40
        levelsBySkill[.flexibility] = 30
        levelsBySkill[.prayer] = 30

        #expect(HeadlineNumbers.fitnessLevel(levelsBySkill: levelsBySkill) == 48)
    }

    @Test("A progression snapshot reports the Fitness change with the same formula")
    func snapshotFitnessChange() {
        let unchanged = WorkoutOutcomeProgressionSnapshot(asOf: .init(timeIntervalSince1970: 0), skills: Skill.allCases.map {
            .init(skill: $0, totalXPBefore: 0, totalXPAfter: 10, levelBefore: 1, levelAfter: 1)
        })
        #expect(unchanged.fitnessLevelChange == .init(before: 1, after: 1))
        #expect(unchanged.fitnessLevelIncrease == nil)
        // Chest alone from 1 to 60 lifts the derived Fitness level from 1 to 2.
        let raised = WorkoutOutcomeProgressionSnapshot(asOf: .init(timeIntervalSince1970: 0), skills: Skill.allCases.map {
            .init(skill: $0, totalXPBefore: 0, totalXPAfter: $0 == .chest ? Double(LevelCurve.xp(forLevel: 60)) : 0,
                  levelBefore: 1, levelAfter: $0 == .chest ? 60 : 1)
        })
        var after = levels(1)
        after[.chest] = 60
        #expect(raised.fitnessLevelChange == .init(before: 1, after: HeadlineNumbers.fitnessLevel(levelsBySkill: after)))
        #expect(raised.fitnessLevelIncrease == WorkoutOutcomeFitnessLevelChange(before: 1, after: 2))
        #expect(raised.fitnessLevelIncrease?.change == 1)
    }

    @Test("The worst lifting skill drags fitness level down")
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
}
