import Testing
@testable import IronroadCore

@Suite("Fitness level guide")
struct FitnessLevelGuideTests {
    @Test func acceptedExample() {
        let levels: [Skill: Int] = [.chest: 24, .back: 24, .shoulders: 20, .biceps: 22,
            .triceps: 22, .forearms: 1, .core: 18, .quads: 20, .hamstrings: 16,
            .glutes: 10, .calves: 10]
        let guide = FitnessLevelGuide(levelsBySkill: levels)
        #expect(HeadlineNumbers.totalLevel(levelsBySkill: levels) == 191)
        #expect(guide.currentLevel == 5)
        #expect(guide.nextLevel == 6)
        #expect(guide.routes.prefix(3).map(\.skill) == [.forearms, .endurance, .conditioning])
        #expect(guide.routes.prefix(3).map(\.gain) == [4, 5, 5])
    }

    @Test func everyAdviceIsSufficientAndMinimal() {
        for base in [1, 2, 25, 50, 90, 98, 99] {
            let levels = Dictionary(uniqueKeysWithValues: Skill.allCases.enumerated().map {
                ($1, min(99, base + $0 % 7))
            })
            let guide = FitnessLevelGuide(levelsBySkill: levels)
            for route in guide.routes {
                var changed = levels
                changed[route.skill] = route.targetLevel
                #expect(HeadlineNumbers.fitnessLevel(levelsBySkill: changed) > guide.currentLevel)
                changed[route.skill] = route.targetLevel - 1
                #expect(HeadlineNumbers.fitnessLevel(levelsBySkill: changed) == guide.currentLevel)
                #expect(route.targetLevel <= 99)
            }
        }
    }

    @Test func everySkillCountsAndCappedSkillsAreAlreadyIncluded() {
        let starting = FitnessLevelGuide(levelsBySkill: [:])
        #expect(Set(starting.routes.map(\.skill)) == Set(Skill.allCases))
        for skill in Skill.allCases {
            let capped = FitnessLevelGuide(levelsBySkill: [skill: 99])
            #expect(capped.currentLevel > starting.currentLevel)
            #expect(!capped.routes.contains { $0.skill == skill })
        }
        let chestAndPrayer = FitnessLevelGuide(levelsBySkill: [.chest: 99, .prayer: 99])
        #expect(chestAndPrayer.currentLevel == 8)
        #expect(!chestAndPrayer.routes.contains { $0.skill == .chest || $0.skill == .prayer })
    }

    @Test func maximumAndMissingLevels() {
        let maximum = FitnessLevelGuide(levelsBySkill: Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, 99) }))
        #expect(maximum.currentLevel == 99)
        #expect(maximum.nextLevel == nil)
        #expect(maximum.routes.isEmpty)
        #expect(FitnessLevelGuide(levelsBySkill: [:]).currentLevel == 1)
        #expect(FitnessLevelGuide(levelsBySkill: [.chest: -100, .prayer: 500]).routes.allSatisfy { $0.targetLevel <= 99 })
    }
}
