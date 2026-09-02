import Testing

@testable import FitnessXPCore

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
