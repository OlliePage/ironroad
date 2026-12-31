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

    @Test("The private rival ranks alongside humans but cannot generate a human pass notification")
    func privateRival() throws {
        let levels = Self.levels(150)
        let people = FriendsPayload(name: nil, you: Self.levels(100), friends: [
            FriendPayload(name: "Rook", levels: levels),
            FriendPayload(name: "Kit", levels: Self.levels(90), outfit: FriendOutfit(worn: ["body": "leather_jerkin"]))
        ])
        let mixed = FriendsPresentation(people, rival: ("Rook", levels, ["plate_cuirass"]))
        #expect(mixed.rows.map(\.place) == [1, 1, 3, 4])
        #expect(mixed.order == FriendsPresentation(people).order)
        #expect(mixed.other(0)?.equipped == nil)
        #expect(mixed.other(1)?.figure.worn[.body] == "leather_jerkin")
        let rival = try #require(mixed.other(FriendsPresentation.rival))
        #expect(rival.isRival && rival.figure.worn[.body] == "plate_cuirass")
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

    @Test("Whoever was behind the player and is now ahead has passed them, and nobody else has")
    func passed() {
        func passed(_ now: FriendsPresentation, since before: FriendsPresentation) -> [String] { now.order.passed(since: before.order) }
        let before = Self.shown(you: 100, [("Morgan", 90), ("Robin", 95), ("Kit", 120), ("Jo", 100)])
        #expect(before.order == FriendsOrder(ahead: ["Kit"], behind: ["Jo", "Robin", "Morgan"]))
        #expect(passed(before, since: before) == [])
        #expect(passed(Self.shown(you: 105, [("Morgan", 110), ("Robin", 105), ("Kit", 104), ("Jo", 130)]), since: before) == ["Jo", "Morgan"])
        // Joined with more, left, and passed because the player's own levels fell.
        #expect(passed(Self.shown(you: 92, [("Alex", 300), ("Robin", 95), ("Kit", 120)]), since: before) == ["Robin"])
    }

    @Test("Of two players by one name, only the one who moved has passed")
    func passedByOneName() {
        let before = Self.shown(you: 100, [("New player", 120), ("New player", 50)])
        #expect(Self.shown(you: 100, [("New player", 120), ("New player", 101)]).order.passed(since: before.order) == ["New player"])
        #expect(Self.shown(you: 100, [("New player", 120), ("New player", 50), ("New player", 200)]).order.passed(since: before.order) == [])
    }

    @Test("A place lost is told with the one it was, whether somebody passed or joined above, and a place kept or won is not")
    func fall() {
        let before = Self.shown(you: 100, [("Morgan", 90), ("Kit", 120)]).order
        func fell(_ you: Int, _ friends: [(name: String, total: Int)]) -> String? {
            Self.shown(you: you, friends).order.fall(since: before).map { FriendsCopy.fell(to: $0.place, from: $0.was) }
        }
        #expect(fell(100, [("Morgan", 101), ("Kit", 120)]) == "3rd, was 2nd")
        #expect(fell(100, [("Morgan", 90), ("Kit", 120), ("Alex", 300)]) == "3rd, was 2nd")
        #expect(fell(100, [("Morgan", 110), ("Kit", 90)]) == nil)
        #expect(fell(100, [("Morgan", 100), ("Kit", 120)]) == nil && fell(130, [("Morgan", 90), ("Kit", 120)]) == nil)
        #expect([(4, 1), (12, 11), (22, 13), (21, 3)].map { FriendsCopy.fell(to: $0.0, from: $0.1) }
            == ["4th, was 1st", "12th, was 11th", "22nd, was 13th", "21st, was 3rd"])
    }

    @Test("Who passed is said in one line, however many there are")
    func passedWords() {
        #expect(FriendsCopy.passed([]) == nil)
        #expect(FriendsCopy.passed(["Morgan"]) == "Morgan passed you")
        #expect(FriendsCopy.passed(["Morgan", "Robin"]) == "Morgan and Robin passed you")
        #expect(FriendsCopy.passed(["Morgan", "Robin", "Kit"]) == "Morgan and 2 others passed you")
    }

    @Test("Another player's levels open, and the player's own row does not")
    func other() {
        let shown = Self.shown(you: 15, [("Ro", 50)])
        #expect(shown.other(0)?.name == "Ro")
        #expect(shown.other(FriendsPresentation.you) == nil)
        #expect(shown.other(1) == nil, "The list became shorter")
        #expect(shown.other(nil) == nil)
    }

    @Test("The player's own row has the name they chose, and one only suggested to them is not on the list")
    func ownName() {
        let suggested = Self.shown(you: 15, [], suggested: "Sam")
        #expect(suggested.suggestedName == "Sam" && suggested.rows.map(\.name) == ["You"])
        let named = Self.shown(you: 15, [], name: "Sam")
        #expect(named.name == "Sam")
        #expect(named.rows.map(\.name) == ["Sam"] && named.rows.map(\.isYou) == [true])
    }

    @Test("The grid is all fifteen in the Skills page's order, and leaves out a skill this app does not know")
    func grid() {
        let levels = FriendLevels(totalLevel: 99, skills: [.init(skill: "juggling", level: 30), .init(skill: "endurance", level: 12), .init(skill: "chest", level: 40)])
        let tiles = FriendsPresentation.tiles(levels)
        #expect(tiles.map(\.skill) == Skill.gridOrder)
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
