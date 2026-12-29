import Foundation
import Testing

@testable import IronroadCore

/// `wd-shortcuts`: the way a walk goes, which the phone prices it by and the
/// server charges it by.
@Suite("Short cuts")
struct JourneyShortcutsTests {
    private typealias Shortcut = JourneyRegionPayload.Shortcut

    private static func shortcut(_ id: String, _ fromLeg: Int, _ toLeg: Int, cost: Int, isOpen: Bool = true) -> Shortcut {
        Shortcut(id: id, fromLeg: fromLeg, toLeg: toLeg, cost: cost, skill: .back, level: 60, bestLevel: isOpen ? 60 : 54)
    }

    /// At 4 Move Points a leg: three legs for 5, and two for 4.
    private let road = [Self.shortcut("rope", 2, 5, cost: 5), Self.shortcut("beam", 6, 8, cost: 4)]

    @Test("A walk takes every open short cut on its way, pays for that and misses only the stops it goes round")
    func theWholeRoad() {
        let route = JourneyRoute(from: 1, to: 9, on: road)
        #expect(route.shortcuts.map(\.id) == ["rope", "beam"])
        #expect(route.cost(movePointsPerLeg: 4) == 4 + 5 + 4 + 4 + 4)
        #expect(route.arrivals == [2, 5, 6, 8, 9])
        #expect(route.skippedLegs == [3, 4, 7])
    }

    @Test("One that is locked, already begun or longer than the walk is left alone", arguments: [(2, 4), (3, 6), (7, 9)])
    func notOnTheWay(fromLeg: Int, toLeg: Int) {
        let route = JourneyRoute(from: fromLeg, to: toLeg, on: road)
        #expect(route.shortcuts.isEmpty && route.cost(movePointsPerLeg: 4) == (toLeg - fromLeg) * 4)
        let locked = JourneyRoute(from: 1, to: 6, on: [Self.shortcut("rope", 2, 5, cost: 5, isOpen: false)])
        #expect(locked.arrivals == [2, 3, 4, 5, 6] && locked.cost(movePointsPerLeg: 4) == 20)
    }

    @Test("A walk is what was asked for: the road alone if none is named, and nothing at all if one cannot be taken")
    func whatWasAskedFor() throws {
        let byRoad = try #require(JourneyRoute(from: 1, to: 9, on: road, taking: []))
        #expect(byRoad.arrivals == Array(2...9) && byRoad.cost(movePointsPerLeg: 4) == 32)
        #expect(JourneyRoute(from: 1, to: 9, on: road, taking: ["beam"])?.skippedLegs == [7])
        let locked = [Self.shortcut("rope", 2, 5, cost: 5, isOpen: false)]
        #expect(JourneyRoute(from: 1, to: 9, on: locked, taking: ["rope"]) == nil)
        for ids in [["elsewhere"], ["rope", "rope"], ["rope", "elsewhere"]] {
            #expect(JourneyRoute(from: 1, to: 9, on: road, taking: ids) == nil, "\(ids)")
        }
        #expect(JourneyRoute(from: 3, to: 9, on: road, taking: ["rope"]) == nil, "it starts behind the walk")
    }

    @Test("A gate opens at its level, and says how it is crossed, what opens it and what is missing")
    func gates() {
        let region = JourneyRegionPayload(
            index: 1, name: "The Moor", width: 1, height: 1, stops: [],
            shortcuts: [Self.shortcut("rope", 2, 5, cost: 5, isOpen: false)])
        func gate(_ levels: [Skill: Int]) -> Shortcut? { region.opened(by: levels).shortcuts?.first }
        #expect(gate([.back: 60])?.isOpen == true && gate([.back: 60])?.shortfall == nil)
        #expect(gate([.back: 59, .core: 99])?.shortfall == "Back 60, you have 59")
        #expect(gate([:])?.shortfall == "Back 60, you have 1", "nothing trained yet")
        #expect(region.shortcuts?.first?.gate == "Haul · Back 60")
        for skill in Skill.allCases {
            #expect(WorldRegistry.gateVerbs[skill.rawValue] != nil, "\(skill)")
        }
    }
}
