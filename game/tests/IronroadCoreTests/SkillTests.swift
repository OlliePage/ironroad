import Testing

@testable import IronroadCore

@Suite("Skills")
struct SkillTests {

    @Test("Fifteen skills: eleven lifting, two cardio, two passive")
    func counts() {
        #expect(Skill.allCases.count == 15)
        #expect(Skill.lifting.count == 11)
        #expect(Skill.cardio.count == 2)
        #expect(Skill.allCases.filter { $0.category == .passive }.count == 2)
    }

    @Test("Maximum total level accounts for the fifteenth skill")
    func maximumTotalLevel() {
        // The spec quotes 1,386 for fourteen skills. Adding forearms makes it
        // 1,485. Recorded as a test so the discrepancy is impossible to
        // forget when the header is built.
        #expect(Skill.allCases.count * 99 == 1485)
    }

    @Test("Lifting is fed by Hevy, everything else by HealthKit")
    func sources() {
        for skill in Skill.allCases {
            #expect(skill.source == (skill.isLifting ? .hevy : .healthKit), "\(skill)")
        }
        #expect(Skill.endurance.source == .healthKit)
        #expect(Skill.chest.source == .hevy)
    }

    @Test("The grid is a body: its front on the left, its back on the right, and no muscle on the bottom row")
    func gridOrder() {
        #expect(Skill.gridOrder == [.chest, .conditioning, .back, .biceps, .shoulders, .triceps, .forearms, .core, .glutes,
                                    .quads, .calves, .hamstrings, .prayer, .endurance, .flexibility])
        #expect(Set(Skill.gridOrder) == Set(Skill.allCases))
        // Two across keep the order they are read in; five across lay the body down.
        #expect(Skill.grid(across: 2) == Skill.gridOrder)
        #expect(Skill.grid(across: 5).prefix(5) == [.chest, .biceps, .forearms, .quads, .prayer])
        #expect(Skill.grid(across: 5).suffix(5) == [.back, .triceps, .glutes, .hamstrings, .flexibility])
    }

    @Test("What is stored and sent keeps its order, which starts with the lifting skills")
    func declarationOrder() {
        let firstElevenAreLifting = Skill.allCases.prefix(11).allSatisfy(\.isLifting)
        #expect(firstElevenAreLifting)
        #expect(Skill.allCases.first == .chest)
        #expect(Skill.allCases.last == .prayer)
    }

    @Test("Raw values are stable, since they key stored XP")
    func rawValuesAreStable() {
        // Changing any of these silently orphans stored XP for that skill.
        #expect(Skill.quads.rawValue == "quads")
        #expect(Skill.core.rawValue == "core")
        #expect(Skill.forearms.rawValue == "forearms")
        #expect(Skill(rawValue: "conditioning") == .conditioning)
    }

    @Test("Every skill has a display name")
    func displayNames() {
        for skill in Skill.allCases {
            #expect(!skill.displayName.isEmpty, "\(skill)")
        }
    }
}
