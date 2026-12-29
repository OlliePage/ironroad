import Foundation
import IronroadCore
import Testing

@testable import IronroadAppOrchestration

@Suite("Everybody in order")
struct FriendsPresentationTests {
    private static func levels(_ total: Int) -> FriendLevels { FriendLevels(totalLevel: total, skills: []) }

    private static func shown(you: Int, _ friends: [(name: String, total: Int)], name: String? = nil, suggested: String? = nil) -> FriendsPresentation {
        FriendsPresentation(FriendsPayload(name: name, suggestedName: suggested, you: levels(you),
                                           friends: friends.map { FriendPayload(name: $0.name, levels: levels($0.total)) }))
    }

    private static func ranked(you: Int, _ friends: (name: String, total: Int)...) -> [String] {
        shown(you: you, friends).rows.map { "\($0.place) \($0.name) \($0.levels.totalLevel)" }
    }

    @Test("The highest total is first, with the player in their place among them")
    func order() {
        #expect(Self.ranked(you: 200, ("Ro", 150), ("Sam", 310)) == ["1 Sam 310", "2 You 200", "3 Ro 150"])
        #expect(Self.ranked(you: 10, ("Ro", 150)) == ["1 Ro 150", "2 You 10"])
    }

    @Test("With one account the list is only You")
    func alone() {
        #expect(Self.ranked(you: 15) == ["1 You 15"])
    }

    @Test("Equal totals share a place and the next one is left out. The player is first among equals, then A to Z")
    func ties() {
        #expect(Self.ranked(you: 200, ("Sam", 200), ("kit", 200), ("Ro", 300), ("Jo", 100), ("Al 10", 100), ("Al 9", 100))
            == ["1 Ro 300", "2 You 200", "2 kit 200", "2 Sam 200", "5 Al 9 100", "5 Al 10 100", "5 Jo 100"])
    }

    @Test("Players by one name are a row each, told apart by their place in the server's list")
    func sameName() {
        let shown = Self.shown(you: 15, [("New player", 50), ("Ro", 60), ("New player", 50)])
        #expect(shown.rows.map(\.id) == [1, 0, 2, FriendsPresentation.you])
        #expect(shown.rows.map(\.isYou) == [false, false, false, true])
    }

    @Test("Another player's levels open, and the player's own row does not")
    func other() {
        let shown = Self.shown(you: 15, [("Ro", 50)])
        #expect(shown.other(0)?.name == "Ro")
        #expect(shown.other(FriendsPresentation.you) == nil)
        #expect(shown.other(1) == nil, "The list became shorter")
        #expect(shown.other(nil) == nil)
    }

    @Test("The player's own name, and the one suggested to them, are not on the list")
    func ownName() {
        #expect(Self.shown(you: 15, [], suggested: "Sam").suggestedName == "Sam")
        let named = Self.shown(you: 15, [], name: "Sam")
        #expect(named.name == "Sam")
        #expect(named.rows.map(\.name) == ["You"])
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

    @Test("Every way it can fail has words, and none has a dash, a comma or a curly mark that the house face draws badly")
    func words() {
        let words = FriendsProblem.allCases.flatMap { [FriendsCopy.problem($0), FriendsCopy.old($0)] }
            + [FriendsCopy.title, FriendsCopy.whoSees, FriendsCopy.notNow, FriendsCopy.yourName]
        for text in words {
            #expect(!text.isEmpty)
            #expect(!text.contains { "\u{2014},\u{2019}".contains($0) }, "\(text)")
        }
    }
}
