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

    @Test("An invalid position never invents a player marker", arguments: [-1, 12, Int.max])
    func invalidPosition(_ leg: Int) {
        let chart = ParchmentMapProjection(region: .lowlands, avatarLegIndex: leg)
        #expect(chart.currentNode == nil)
        #expect(chart.revealedNodes.isEmpty)
    }
}
