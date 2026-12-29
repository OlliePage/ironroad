import Foundation
import Testing

@testable import IronroadCore

@Suite("Friends")
struct FriendsTests {
    @Test("A name is trimmed, and may be 1 to 40 characters on one line. An email address is not one", arguments: [
        ("Rowan", "Rowan"), ("  Rowan \n", "Rowan"), ("Rowan & Sandy", "Rowan & Sandy"), ("👩🏽‍🚀", "👩🏽‍🚀"), ("Zoë", "Zoë"), ("ر", "ر"),
        ("", nil), (" \n\t ", nil), ("Row\nan", nil), ("Row\u{2028}an", nil), ("Row\u{0}an", nil), ("rowan@example.com", nil), ("@rowan", nil),
        (String(repeating: "é", count: 40), String(repeating: "é", count: 40)), (String(repeating: "x", count: 41), nil)
    ] as [(String, String?)])
    func names(typed: String, kept: String?) {
        #expect(FriendName.kept(typed) == kept)
    }

    /// SQLite's `length` counts them, and its rule must refuse nothing that this lets through.
    @Test("A name's length is counted in Unicode scalars")
    func nameLength() {
        let family = "👨‍👩‍👧‍👦"
        #expect(family.unicodeScalars.count == 7)
        #expect(FriendName.kept(String(repeating: family, count: 5)) != nil)
        #expect(FriendName.kept(String(repeating: family, count: 6)) == nil)
    }

    @Test("A player's levels are all fifteen, in the grid's order, and add up to the total")
    func levels() {
        let levels = FriendLevels(levelsBySkill: [.chest: 40, .endurance: 12])
        #expect(levels.skills.map(\.skill) == Skill.allCases.map(\.rawValue))
        #expect(levels.skills.first { $0.skill == "chest" }?.level == 40)
        #expect(levels.skills.filter { $0.level == 1 }.count == Skill.allCases.count - 2)
        #expect(levels.totalLevel == levels.skills.map(\.level).reduce(0, +))
        #expect(levels.totalLevel == 40 + 12 + 13)
    }

    /// An app that has not been updated since a skill was added.
    @Test("A skill this app has never heard of is still read")
    func unknownSkill() throws {
        let data = Data(#"{"totalLevel":17,"skills":[{"skill":"chest","level":1},{"skill":"juggling","level":16}]}"#.utf8)
        let levels = try JSONDecoder().decode(FriendLevels.self, from: data)
        #expect(levels.skills.last == FriendSkillLevel(skill: "juggling", level: 16))
        #expect(levels.totalLevel == 17)
    }
}
