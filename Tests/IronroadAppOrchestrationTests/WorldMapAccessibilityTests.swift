import Foundation
import IronroadCore
import Testing

@testable import IronroadAppOrchestration

@Suite("World map accessibility")
struct WorldMapAccessibilityTests {
    @Test("Every node kind, reached and ahead, has a label and is told apart without its colour")
    func nodes() {
        for kind in WorldMapNode.Kind.allCases {
            let reached = WorldMapAccessibility.nodeLabel(kind, isReached: true)
            let ahead = WorldMapAccessibility.nodeLabel(kind, isReached: false)
            #expect(reached == "\(kind.chartTitle), reached")
            #expect(ahead == "\(kind.chartTitle), ahead")
            for text in [reached, ahead] {
                #expect(DisplayCopyPolicy.violations(in: text).isEmpty, "\(text)")
            }
            let violations = ColourIndependence.violations(element: "map node \(kind)", states: [
                ("reached", WorldMapAccessibility.node(kind, isReached: true)),
                ("ahead", WorldMapAccessibility.node(kind, isReached: false))
            ])
            #expect(violations.isEmpty, "\(violations)")
        }
        #expect(WorldMapAccessibility.nodeLabel(.den, isReached: true) == "Den, reached")
        #expect(WorldMapAccessibility.nodeLabel(.waypoint, isReached: false) == "Waypoint, ahead")
    }

    @Test("Each kind keeps its own glyph, so a node's kind is not its colour either")
    func glyphs() {
        let glyphs = WorldMapNode.Kind.allCases.compactMap(WorldMapAccessibility.glyph)
        #expect(Set(glyphs).count == WorldMapNode.Kind.allCases.count - 1)
        #expect(WorldMapAccessibility.glyph(.waypoint) == nil)
    }

    @Test("The avatar's position names the place, its kind, the region and the legs to the boss")
    func position() throws {
        let region = WorldMapRegion.lowlands
        let hearth = try #require(region.nodes.first { $0.id == "hearth" })
        let boss = try #require(region.nodes.first { $0.kind == .boss })
        let legs = boss.legIndex - hearth.legIndex
        #expect(WorldMapAccessibility.position(region: region, avatarLegIndex: hearth.legIndex)
            == "The Hearth, campfire, in The Lowlands. The boss is \(legs) legs ahead.")
        #expect(WorldMapAccessibility.position(region: region, avatarLegIndex: boss.legIndex - 1)
            .hasSuffix("The boss is 1 leg ahead."))
        #expect(WorldMapAccessibility.position(region: region, avatarLegIndex: boss.legIndex)
            == "The Anvil, boss, in The Lowlands.")
        #expect(WorldMapAccessibility.position(region: region, avatarLegIndex: -1) == "Position unavailable")
        for node in region.nodes {
            let text = WorldMapAccessibility.position(region: region, avatarLegIndex: node.legIndex)
            #expect(DisplayCopyPolicy.violations(in: text).isEmpty, "\(text)")
        }
    }
}
