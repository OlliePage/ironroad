import Foundation
import Testing

@testable import IronroadCore

/// `wd-route-forks`: what a fork is, what taking a way does to the road, and how the two ways differ.
@Suite("Forks in the road")
struct JourneyForksTests {
    /// Twelve stops. By the mill or by the cave from the third to the sixth, and by the inn or by the well from the seventh to
    /// the ninth. The cave's way and the well's are off the main road.
    private static func road(changing old: String = "", to new: String = "") throws -> OpenedRegion {
        let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/world/forked-road.json")
        let text = try String(contentsOf: file, encoding: .utf8)
        if !old.isEmpty { try #require(text.contains(old)) }
        return try OpenedRegion(document: WorldJSON.parse(old.isEmpty ? text : text.replacingOccurrences(of: old, with: new)))
    }

    private func ids(_ road: OpenedRegion?) -> [String]? { road?.payload.stops.map(\.id) }

    @Test("While nobody has chosen the road has both ways, and the first is the one its stops are by")
    func undecided() throws {
        let road = try Self.road().payload, forks = try #require(road.forks)
        #expect(forks.map { [$0.fromLeg, $0.toLeg] } == [[3, 6], [7, 9]])
        #expect(forks.map { $0.ways.map(\.id) } == [["mill", "cave"], ["inn", "well"]])
        #expect(forks[0].ways.map { $0.stops.map(\.id) } == [["mill", "bridge"], ["cave", "garden"]])
        #expect(road.stops[4...5].map(\.id) == ["mill", "bridge"] && road.stops.count == 12)
    }

    @Test("A way taken is the road, the other is gone from it, and a fork further on is still open")
    func taken() throws {
        let road = try #require(try Self.road().taking(["cave"], to: 4))
        #expect(ids(road)?[4...6] == ["cave", "garden", "ford"] && road.payload.stops[4].speciesID == "moor_bandit")
        #expect(road.payload.forks?.map { $0.ways.map(\.id) } == [["cave"], ["inn", "well"]])
        let sent = String(decoding: try APIJSONCoding.encode(road.payload), as: UTF8.self)
        #expect(!sent.contains("mill") && !sent.contains("bridge"))
        // Nothing takes it back.
        #expect(road.taking(["mill"], to: 5) == nil && road.taking(["cave"], to: 5) == nil && road.taking([], to: 7) == road)
        let both = try Self.road().taking(["well", "cave"], to: 11)
        #expect(ids(both)?[3...9] == ["hearth", "cave", "garden", "ford", "toll", "well", "pedlar"])
    }

    @Test("A walk names one way at every fork it goes into, and none besides", arguments: [
        ([], 4), (["cave"], 3), (["mill", "cave"], 4), (["cave", "cave"], 4), (["cave", "well"], 7), (["cave"], 8),
        (["garden"], 5), (["elsewhere"], 4), (["cave", "elsewhere"], 4)
    ] as [([String], Int)])
    func notAWalk(ways: [String], leg: Int) throws {
        #expect(try Self.road().taking(ways, to: leg) == nil)
        #expect(try Self.road().taking([], to: 3) == Self.road(), "the road up to a fork is one road")
    }

    @Test("Read from the walks, a fork is decided by the way one named, or by the main road where none did")
    func fromTheLog() throws {
        let road = try Self.road()
        #expect(road.walked(to: 3, by: []) == road)
        #expect(ids(road.walked(to: 4, by: ["cave"]))?[4] == "cave" && ids(road.walked(to: 4, by: []))?[4] == "mill")
        let far = road.walked(to: 11, by: ["cave"])
        #expect(far.payload.forks?.map { $0.ways.map(\.id) } == [["cave"], ["inn"]])
    }

    @Test("The harder way has three times the encounters and pays three times, and each way says its own odds")
    func odds() throws {
        let forks = try #require(try Self.road().payload.forks)
        // Three legs at one in ten; and of the cave's, the two that do not end at a den, at three in ten.
        #expect(forks[0].ways.map(\.encounterPerMille) == [271, 510] && forks[0].ways.map(\.spoils) == [1, 3])
        #expect(forks[1].ways.map(\.encounterPerMille) == [190, 510] && forks[1].ways.map(\.isHarder) == [false, true])
    }

    @Test("The way with more dens is the harder, wherever it lies, and where nothing lives neither is without one")
    func whichIsHarder() throws {
        func ways(_ main: [String], _ branch: [String], in biome: String, tier: Int = 1) -> [JourneyRegionPayload.Way] {
            func stops(_ kinds: [String], _ name: String) -> [JourneyRegionPayload.Stop] {
                kinds.enumerated().map { .init(id: "\(name)\($0)", name: name, kind: $1, x: 0, y: 0) }
            }
            return HarderWay.rated(
                main: stops(main, "main"), branch: stops(branch, "branch"),
                country: Array(repeating: .init(biome: biome, encounterPerMille: 100), count: main.count + 1), tier: tier)
        }
        #expect(ways(["den", "event"], ["event", "waypoint"], in: "lowland_moor").map(\.spoils) == [3, 1])
        #expect(ways(["den"], ["den"], in: "lowland_moor").map(\.spoils) == [1, 3])
        // Nothing of the first tier lives in a quarry, so only a den can make a way through one harder.
        let quarry = ways(["event"], ["treasure"], in: "basalt_quarry")
        #expect(quarry.map(\.spoils) == [1, 1] && quarry.map(\.encounterPerMille) == [0, 0])
        #expect(ways(["event"], ["den"], in: "basalt_quarry").map(\.spoils) == [1, 3])
        #expect(ways(["event"], ["treasure"], in: "basalt_quarry", tier: 2).map(\.isHarder) == [false, true])
    }

    @Test("The server walks the way taken: its own stops, its own legs, its own creature, and what it pays as far as the ford",
          arguments: [("mill", 100, 1), ("cave", 300, 3)])
    func constants(way: String, rate: Int, spoils: Int) throws {
        let road = try #require(try Self.road().taking([way], to: 6)), constants = road.constants(from: .default)
        try constants.validate()
        let wilds = try #require(constants.regionWilds[road.id])
        #expect(wilds.legIDs[4] == "hearth_\(way)" && wilds.legIDs[6] == (way == "cave" ? "garden_ford" : "bridge_ford"))
        #expect((1...11).map { wilds.country(onLeg: $0).encounterPerMille } == [100, 100, 100, rate, rate, rate, 100, 100, 100, 100, 100])
        #expect((1...11).map { constants.spoils(regionID: road.id, leg: $0) } == [1, 1, 1, spoils, spoils, spoils, 1, 1, 1, 1, 1])
        #expect(constants.resident(regionID: road.id, leg: 4) == (way == "cave" ? "moor_bandit" : nil))
        #expect(constants.gatherTableID(regionID: road.id, leg: 5) == (way == "cave" ? "herb_patch" : nil))
    }

    @Test("While a fork is open its main road stands in for both, at the main road's rate, and nothing is paid over")
    func constantsUndecided() throws {
        let road = try Self.road(), constants = road.constants(from: .default)
        try constants.validate()
        #expect(constants.regionWilds[road.id]?.country(onLeg: 5).encounterPerMille == 100)
        #expect((1...11).allSatisfy { constants.spoils(regionID: road.id, leg: $0) == 1 })
        #expect(constants.spoils(regionID: "lowlands", leg: 8) == 1)
    }

    @Test("A former self stands only where everybody comes, whichever way was taken")
    func formerSelf() throws {
        let road = try Self.road()
        for taken in [road, try #require(road.taking(["cave", "well"], to: 11))] {
            let constants = taken.constants(from: .default)
            #expect(constants.formerSelfLeg(for: road.id) == 10)
            #expect([4, 5, 8].allSatisfy { leg in constants.formerSelfLeg(for: road.id, after: leg - 1, isOwed: true) != leg })
        }
    }

    @Test("A road with a short cut on one way of a fork is refused, for another to be tried")
    func shortcutOnAWay() throws {
        #expect(try Self.road().payload.shortcuts?.map(\.id) == ["stile_hearth_short"])
        #expect(throws: WorldSpecError.self) {
            try Self.road(changing: #""kind": "shortcut", "to": "hearth""#, to: #""kind": "shortcut", "to": "bridge""#)
        }
    }

    @Test("A region and a walk from before there were forks still decode, and an older phone's walk has no word of them")
    func older() throws {
        let region = try APIJSONCoding.decode(JourneyRegionPayload.self, from: Data(
            #"{"index":1,"name":"The Moor","width":1,"height":1,"stops":[]}"#.utf8))
        #expect(region.forks == nil && region.taking([], to: 1) == region && region.taking(["cave"], to: 1) == nil)
        let walk = String(decoding: try APIJSONCoding.encode(JourneySpendRequest(regionID: "moor", toLeg: 2, ordinal: 1)), as: UTF8.self)
        #expect(!walk.contains("ways"))
    }
}
