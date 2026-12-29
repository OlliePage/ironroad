@testable import IronroadAppOrchestration
import IronroadCore
import Testing

@Suite("Parchment chart")
struct ParchmentMapProjectionTests {
    @Test("The chart follows the journey position and reveal horizon", arguments: [0, 3, 8, 11])
    func sharesJourneyState(_ leg: Int) {
        let region = WorldMapRegion.lowlands
        let chart = ParchmentMapProjection(region: region, avatarLegIndex: leg)
        #expect(chart.currentNode == region.node(atLegIndex: leg))
        #expect(chart.revealedNodes == WorldMapReveal.revealedNodes(in: region, atLegIndex: leg))
        for node in chart.revealedNodes {
            let p = chart.position(for: node)
            #expect((0...900).contains(p.x))
            #expect((0...1200).contains(p.y))
        }
        #expect(chart.detail(for: chart.currentNode!) == "You are here · The Lowlands")
    }

    @Test("The first chart does not disclose distant treasure or the boss")
    func respectsReveal() {
        let chart = ParchmentMapProjection(region: .lowlands, avatarLegIndex: 0)
        #expect(chart.revealedNodes.map(\.id) == ["gate", "banner", "hearth", "pedlar"])
        #expect(chart.detail(for: WorldMapRegion.lowlands.node(atLegIndex: 2)!) == "Campfire · 2 legs ahead")
        let later = ParchmentMapProjection(region: .lowlands, avatarLegIndex: 3)
        #expect(later.detail(for: WorldMapRegion.lowlands.node(atLegIndex: 2)!) == "Campfire · 1 leg behind")
    }

    @Test("The chart says when the region's boss is beaten, and nothing else changes")
    func namesABeatenBoss() throws {
        let region = WorldMapRegion.lowlands
        let boss = try #require(region.nodes.first { $0.kind == .boss })
        func detail(_ node: WorldMapNode, from leg: Int, beaten: Bool?) -> String {
            ParchmentMapProjection(region: region, avatarLegIndex: leg, bossDefeated: beaten).detail(for: node)
        }
        #expect(detail(boss, from: boss.legIndex, beaten: true) == "You are here · Boss beaten")
        #expect(detail(boss, from: boss.legIndex - 1, beaten: true) == "Boss beaten · 1 leg ahead")
        for beaten in [false, nil] {
            #expect(detail(boss, from: boss.legIndex, beaten: beaten) == "You are here · The Lowlands")
            #expect(detail(boss, from: boss.legIndex - 1, beaten: beaten) == "Boss · 1 leg ahead")
        }
        for node in region.nodes where node.kind != .boss {
            #expect(detail(node, from: 5, beaten: true) == detail(node, from: 5, beaten: false))
        }
    }

    @Test("After a knock-out the chart keeps the road already reached, and closes what lies short of the campfire")
    func afterAKnockOut() {
        let region = WorldMapRegion.lowlands
        let chart = ParchmentMapProjection(region: region, avatarLegIndex: 2, furthestLeg: 8, checkpointLeg: 2)
        #expect(chart.revealedNodes.map(\.legIndex) == Array(0...8))
        #expect(chart.detail(for: region.node(atLegIndex: 1)!) == "Waypoint · behind you for good")
        #expect(chart.detail(for: region.node(atLegIndex: 3)!) == "Merchant · 1 leg ahead")
        // Past the campfire the ground can still be lost, so it is not closed.
        let onward = ParchmentMapProjection(region: region, avatarLegIndex: 5, furthestLeg: 8, checkpointLeg: 2)
        #expect(onward.detail(for: region.node(atLegIndex: 3)!) == "Merchant · 2 legs behind")
    }

    // MARK: Short cuts (`wd-shortcuts`)

    /// Nine stops up the middle of the chart, with a short cut from the third
    /// to the sixth, and the campfire that no road is drawn without.
    private func moor(best: Int) throws -> WorldMapRegion {
        let stops = (0..<9).map { leg in
            JourneyRegionPayload.Stop(
                id: "stop\(leg)", name: "Stop \(leg)", kind: leg == 8 ? "boss" : leg == 1 ? "campfire" : "waypoint", x: 50, y: 90 - leg * 10,
                speciesID: leg == 8 ? "moss_witch" : nil)
        }
        let rope = JourneyRegionPayload.Shortcut(
            id: "rope", fromLeg: 2, toLeg: 5, cost: 5, skill: .back, level: 60, bestLevel: best)
        return try #require(WorldMapRegion(opened: JourneyStatePayload(
            balance: 9, position: 0, regionID: "moor", spendable: 2, movePointsPerLeg: 4, bossDefeated: false,
            region: JourneyRegionPayload(
                index: 1, name: "The Moor", width: 100, height: 100, stops: stops, shortcuts: [rope]))))
    }

    @Test("A short cut is drawn once both its ends can be seen, clear of the road, with its gate on it")
    func aShortcutIsDrawn() throws {
        let region = try moor(best: 54)
        let chart = ParchmentMapProjection(region: region, avatarLegIndex: 0)
        let way = try #require(chart.ways.first)
        let (from, to) = (try #require(region.node(atLegIndex: 2)), try #require(region.node(atLegIndex: 5)))
        #expect(way.start == chart.position(for: from) && way.end == chart.position(for: to))
        #expect(way.gate.x < way.start.x - 60 && way.gate.y < way.start.y && way.gate.y > way.end.y)
        // Half way along the curve that is drawn.
        #expect((way.start.x + 2 * way.bend.x + way.end.x) / 4 == way.gate.x)
        #expect((way.start.y + 2 * way.bend.y + way.end.y) / 4 == way.gate.y)
        // Gone by on the road, it stays on the chart.
        #expect(ParchmentMapProjection(region: region, avatarLegIndex: 3).ways.count == 1)
        #expect(ParchmentMapProjection(region: .lowlands, avatarLegIndex: 5).ways.isEmpty)
    }

    @Test("A locked gate says what is missing, an open one what it costs, and one gone by says nothing on the chart")
    func whatAGateSays() throws {
        func gate(best: Int, from leg: Int) throws -> (words: [String], detail: String) {
            let chart = ParchmentMapProjection(region: try moor(best: best), avatarLegIndex: leg)
            let shortcut = try #require(chart.ways.first).shortcut
            return (chart.words(at: shortcut), chart.detail(for: shortcut))
        }
        let locked = try gate(best: 54, from: 1), opened = try gate(best: 60, from: 1)
        #expect(locked.words == ["Haul · Back 60", "you have 54"])
        #expect(locked.detail == "Short cut · Back 60, you have 54")
        #expect(opened.words == ["Haul · Back 60"])
        #expect(opened.detail == "Short cut · open · 5 Move Points")
        #expect(try gate(best: 54, from: 3).words.isEmpty)
    }

    @Test("The traveller's own words go below them only while a gate stands above", arguments: [
        (1, false), (2, true), (3, true), (4, false), (7, false)
    ])
    func aGateAboveTheTraveller(leg: Int, isAbove: Bool) throws {
        let chart = ParchmentMapProjection(region: try moor(best: 54), avatarLegIndex: leg)
        #expect(chart.hasGateAboveTraveller == isAbove)
    }

    @Test("An invalid position never invents a player marker", arguments: [-1, 12, Int.max])
    func invalidPosition(_ leg: Int) {
        let chart = ParchmentMapProjection(region: .lowlands, avatarLegIndex: leg)
        #expect(chart.currentNode == nil)
        #expect(chart.revealedNodes.isEmpty)
    }
}
