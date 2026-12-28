import Foundation
import IronroadCore
import Testing

@testable import IronroadAppOrchestration

@Suite("Friends in order")
struct FriendsPresentationTests {
    private static func levels(_ total: Int) -> FriendLevels { FriendLevels(totalLevel: total, skills: []) }

    private static func ranked(you: Int, _ friends: (name: String, total: Int)...) -> [String] {
        FriendsPresentation(FriendsPayload(
            you: levels(you),
            friends: friends.enumerated().map { FriendPayload(linkID: "link-\($0)", name: $1.name, levels: levels($1.total)) },
            invitations: [])).rows.map { "\($0.place) \($0.name) \($0.levels.totalLevel)" }
    }

    @Test("The highest total is first, with the player in their place among them")
    func order() {
        #expect(Self.ranked(you: 200, ("Ro", 150), ("Sam", 310)) == ["1 Sam 310", "2 You 200", "3 Ro 150"])
        #expect(Self.ranked(you: 15) == ["1 You 15"])
    }

    @Test("Equal totals share a place and the next one is left out. The player is first among equals, then A to Z")
    func ties() {
        #expect(Self.ranked(you: 200, ("Sam", 200), ("kit", 200), ("Ro", 300), ("Jo", 100), ("Al 10", 100), ("Al 9", 100))
            == ["1 Ro 300", "2 You 200", "2 kit 200", "2 Sam 200", "5 Al 9 100", "5 Al 10 100", "5 Jo 100"])
    }

    @Test("Two friends by one name are two rows, in the same order each time")
    func sameName() {
        let friends = ["b", "a"].map { FriendPayload(linkID: $0, name: "Sam", levels: Self.levels(50)) }
        for friends in [friends, friends.reversed()] {
            let rows = FriendsPresentation(FriendsPayload(you: Self.levels(15), friends: friends, invitations: [])).rows
            #expect(rows.map(\.id) == ["a", "b", "you"])
            #expect(rows.map(\.isYou) == [false, false, true])
        }
    }

    @Test("The grid is all fifteen in the Skills page's order, and leaves out a skill this app does not know")
    func grid() {
        let levels = FriendLevels(totalLevel: 99, skills: [.init(skill: "juggling", level: 30), .init(skill: "endurance", level: 12), .init(skill: "chest", level: 40)])
        let tiles = FriendsPresentation.tiles(levels)
        #expect(tiles.map(\.skill) == Skill.allCases)
        #expect(tiles.first { $0.skill == .chest }?.level == 40)
        #expect(tiles.first { $0.skill == .endurance }?.level == 12)
        #expect(tiles.filter { $0.level == 1 }.count == 13)
    }

    @Test("A code is shown in two halves")
    func code() {
        func shown(_ code: String) -> String {
            FriendsPresentation.code(FriendInvitationPayload(requestID: "one", name: "Ro", code: code, expiresAt: Date(timeIntervalSince1970: 0)))
        }
        #expect(shown("K7QF2MXD") == "K7QF-2MXD")
        #expect(shown("a longer code some day") == "a longer code some day")
    }
}
