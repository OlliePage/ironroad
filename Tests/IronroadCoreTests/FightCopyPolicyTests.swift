import Testing

@testable import IronroadCore

@Suite("Fight copy policy")
struct FightCopyPolicyTests {

    @Test("Whole words only, case-insensitively")
    func wholeWords() {
        #expect(FightCopyPolicy.violations(in: "The Anvil rears up.").isEmpty)
        #expect(FightCopyPolicy.violations(in: "The Anvil draws back.") == ["back"])
        #expect(FightCopyPolicy.violations(in: "A Backstab lands.").isEmpty)
        #expect(FightCopyPolicy.violations(in: "Chest of gold") == ["chest"])
        #expect(FightCopyPolicy.violations(in: "rest day") == ["rest day"])
        #expect(FightCopyPolicy.violations(in: "The chest's lid creaks.") == ["chest"])
        #expect(FightCopyPolicy.violations(in: "The chest\u{2019}s lid creaks.") == ["chest"])
        #expect(FightCopyPolicy.violations(in: "Woodcutter's Axe").isEmpty)
    }

    @Test("Every display string in every registry is clear of the banned vocabulary")
    func registriesAreClean() {
        for (context, text) in FightCopyPolicy.allDisplayStrings() {
            let violations = FightCopyPolicy.violations(in: text)
            #expect(violations.isEmpty, "\(context): \"\(text)\" contains \(violations)")
        }
        #expect(FightCopyPolicy.allDisplayStrings().count > 100)
    }

    @Test("The list contains every skill id and the contract's words")
    func listContents() {
        for skill in Skill.allCases {
            #expect(FightCopyPolicy.bannedWords.contains(skill.rawValue))
        }
        for word in ["muscle", "cardio", "lift", "workout", "session", "set", "rep", "gym", "rest day"] {
            #expect(FightCopyPolicy.bannedWords.contains(word))
        }
    }
}
