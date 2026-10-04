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
        #expect(guide.currentLevel == 13)
        #expect(guide.nextLevel == 14)
        #expect(guide.routes.prefix(3).map(\.gain) == [4, 4, 4])
    }

    private static let sampleLevels: [Skill: Int] = [.chest: 69, .back: 88, .shoulders: 54, .biceps: 64,
        .triceps: 54, .forearms: 64, .quads: 73, .hamstrings: 76, .glutes: 67, .core: 72,
        .calves: 1, .endurance: 1, .conditioning: 1, .flexibility: 1, .prayer: 1]
    private static let sampleXP: [Skill: Double] = [.chest: 727_017, .back: 4_392_969, .shoulders: 160_439,
        .biceps: 433_878, .triceps: 160_439, .forearms: 433_878, .quads: 1_036_968, .hamstrings: 1_369_895,
        .glutes: 554_913, .core: 918_610, .calves: 0, .endurance: 0, .conditioning: 0, .flexibility: 0, .prayer: 0]

    @Test func routesRankByExperienceNeeded() {
        let guide = FitnessLevelGuide(levelsBySkill: Self.sampleLevels, totalXPBySkill: Self.sampleXP)
        #expect(guide.currentLevel == 49)
        #expect(guide.routes.prefix(5).map(\.skill) == [.endurance, .conditioning, .calves, .flexibility, .prayer])
        #expect(guide.routes.prefix(5).map(\.xpNeeded) == [388, 388, 1_154, 1_154, 1_154])
        #expect(guide.routes.prefix(3).map(\.gain) == [4, 4, 9])
        let chest = guide.routes.first { $0.skill == .chest }
        #expect(chest?.xpNeeded == 265_878)
        #expect(chest?.gain == 4)
        // Fewest-levels ordering is gone: chest has the smallest gain but is not first.
        #expect(guide.routes.first?.skill != .chest)
        #expect(guide.routes.map(\.xpNeeded) == guide.routes.map(\.xpNeeded).sorted())
    }

    @Test func missingTotalsFallBackToStartOfCurrentLevel() {
        let guide = FitnessLevelGuide(levelsBySkill: Self.sampleLevels)
        for route in guide.routes {
            #expect(route.xpNeeded == LevelCurve.xp(forLevel: route.targetLevel) - LevelCurve.xp(forLevel: route.currentLevel))
        }
        #expect(guide.routes.prefix(2).map(\.skill) == [.endurance, .conditioning])
        #expect(guide.routes.map(\.xpNeeded) == guide.routes.map(\.xpNeeded).sorted())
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
        #expect(chestAndPrayer.currentLevel == 14)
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
