import Testing

@testable import FitnessXPCore

private func payload(_ levels: [(String, Int)]) -> SkillsPayload {
    SkillsPayload(
        skills: levels.map { name, level in
            SkillPayload(
                skill: name,
                displayName: name.capitalized,
                level: level,
                earnedXP: 0,
                grantedXP: 0,
                totalXP: 0,
                xpToNextLevel: 1,
                progress: 0.5
            )
        },
        totalLevel: levels.reduce(0) { $0 + $1.1 }
    )
}

@Suite("Snapshot mapping")
struct SnapshotMappingTests {

    @Test("Every known skill maps to a display state in grid order")
    func mapsInGridOrder() {
        let states = HeadlineNumbers.displayStates(
            from: payload(Skill.allCases.map { ($0.rawValue, 50) }),
            laggingThreshold: 10
        )
        #expect(states.map(\.skill) == Skill.allCases)
    }

    @Test("A skill missing from the payload appears at level 1")
    func missingSkillAppears() {
        let states = HeadlineNumbers.displayStates(
            from: payload([("chest", 50)]),
            laggingThreshold: 10
        )
        #expect(states.count == Skill.allCases.count)
        #expect(states.first { $0.skill == .back }?.level == 1)
    }

    @Test("A skill the app does not know is ignored")
    func unknownSkillIgnored() {
        let states = HeadlineNumbers.displayStates(
            from: payload([("chest", 50), ("newthing", 70)]),
            laggingThreshold: 10
        )
        #expect(states.count == Skill.allCases.count)
    }

    @Test("A lifting skill far below the lifting average is identified")
    func laggingFlag() {
        let levels = Skill.lifting
            .filter { $0 != .calves }
            .map { ($0.rawValue, 50) }
            + [("calves", 20)]
        let states = HeadlineNumbers.displayStates(
            from: payload(levels),
            laggingThreshold: 10
        )
        #expect(states.first { $0.skill == .calves }?.isLagging == true)
        #expect(states.first { $0.skill == .chest }?.isLagging == false)
    }

    @Test("Cardio and passive skills are never identified as lagging")
    func onlyLiftingLags() {
        let levels = Skill.allCases.map { ($0.rawValue, $0 == .prayer ? 5 : 60) }
        let states = HeadlineNumbers.displayStates(from: payload(levels), laggingThreshold: 10)
        #expect(states.first { $0.skill == .prayer }?.isLagging == false)
    }

    @Test("Untrusted level and progress values are clamped for display")
    func clampsDisplayValues() {
        let input = SkillsPayload(
            skills: [
                SkillPayload(
                    skill: "chest", displayName: "Chest", level: 120,
                    earnedXP: 0, grantedXP: 0, totalXP: 0,
                    xpToNextLevel: nil, progress: 1.4
                ),
                SkillPayload(
                    skill: "back", displayName: "Back", level: -4,
                    earnedXP: 0, grantedXP: 0, totalXP: 0,
                    xpToNextLevel: 1, progress: -0.2
                )
            ],
            totalLevel: 116
        )
        let states = HeadlineNumbers.displayStates(from: input)
        #expect(states.first { $0.skill == .chest }?.level == 99)
        #expect(states.first { $0.skill == .chest }?.progress == 1)
        #expect(states.first { $0.skill == .back }?.level == 1)
        #expect(states.first { $0.skill == .back }?.progress == 0)
    }
}
