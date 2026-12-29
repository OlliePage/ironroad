@testable import IronroadAppOrchestration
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

    @Test("An invalid position never invents a player marker", arguments: [-1, 12, Int.max])
    func invalidPosition(_ leg: Int) {
        let chart = ParchmentMapProjection(region: .lowlands, avatarLegIndex: leg)
        #expect(chart.currentNode == nil)
        #expect(chart.revealedNodes.isEmpty)
    }
}
