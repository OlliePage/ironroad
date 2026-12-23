import Testing

@testable import IronroadCore

/// Each skill at a level it earned, or shown at one level having `earned` another.
private func payload(_ levels: [(String, Int)], earned: [Skill: Int] = [:]) -> SkillsPayload {
    SkillsPayload(
        skills: levels.map { name, level in
            SkillPayload(
                skill: name,
                displayName: name.capitalized,
                level: level,
                earnedXP: Double(LevelCurve.xp(forLevel: Skill(rawValue: name).flatMap { earned[$0] } ?? level)),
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
        let states = HeadlineNumbers.displayStates(from: payload(Skill.allCases.map { ($0.rawValue, 50) }))
        #expect(states.map(\.skill) == Skill.allCases)
    }

    @Test("A skill missing from the payload appears at level 1")
    func missingSkillAppears() {
        let states = HeadlineNumbers.displayStates(from: payload([("chest", 50)]))
        #expect(states.count == Skill.allCases.count)
        #expect(states.first { $0.skill == .back }?.level == 1)
    }

    @Test("A skill the app does not know is ignored")
    func unknownSkillIgnored() {
        let states = HeadlineNumbers.displayStates(from: payload([("chest", 50), ("newthing", 70)]))
        #expect(states.count == Skill.allCases.count)
    }

    @Test("A lifting skill far below the lifting average is identified")
    func laggingFlag() {
        let levels = Skill.lifting
            .filter { $0 != .calves }
            .map { ($0.rawValue, 50) }
            + [("calves", 20)]
        let states = HeadlineNumbers.displayStates(from: payload(levels))
        #expect(states.first { $0.skill == .calves }?.isLagging == true)
        #expect(states.first { $0.skill == .chest }?.isLagging == false)
    }

    @Test("Cardio and passive skills are never identified as lagging")
    func onlyLiftingLags() {
        let levels = Skill.allCases.map { ($0.rawValue, $0 == .prayer ? 5 : 60) }
        let states = HeadlineNumbers.displayStates(from: payload(levels))
        #expect(states.first { $0.skill == .prayer }?.isLagging == false)
    }

    @Test("Lagging follows the neglect bonus's own rule: more than ten levels behind, on what was earned")
    func laggingIsTheNeglectRule() {
        func calves(_ level: Int, earned: Int? = nil, others: Int) -> Bool? {
            let levels = Skill.lifting.map { ($0.rawValue, $0 == .calves ? level : others) }
            return HeadlineNumbers.displayStates(from: payload(levels, earned: earned.map { [.calves: $0] } ?? [:]))
                .first { $0.skill == .calves }?.isLagging
        }
        // (10 × 50 + 39) / 11 = 49, exactly ten above, and (10 × 50 + 38) / 11 = 48.9.
        #expect(calves(39, others: 50) == false)
        #expect(calves(38, others: 50) == true)
        // A lamp shows calves at 50, but only 20 was earned; Atrophy shows them
        // at 20, but 50 was.
        #expect(calves(50, earned: 20, others: 50) == true)
        #expect(calves(20, earned: 50, others: 50) == false)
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
