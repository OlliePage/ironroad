import Foundation

/// What a map node shows besides colour, what VoiceOver says for it, and where
/// VoiceOver says the avatar stands (rules S and C,
/// docs/superpowers/specs/2026-09-23-accessibility-design.md).
public enum WorldMapAccessibility {
    public static func glyph(_ kind: WorldMapNode.Kind) -> String? {
        switch kind {
        case .waypoint: nil
        case .campfire: "flame.fill"
        case .merchant: "cart.fill"
        case .treasure: "shippingbox.fill"
        case .event: "questionmark.diamond.fill"
        case .boss: "crown.fill"
        case .den: "pawprint.fill"
        case .gather: "leaf.fill"
        }
    }

    /// Reached ground is lit gold with a solid outline; ground ahead is dull
    /// with a dashed one, so the road behind reads without its colour.
    public static func node(_ kind: WorldMapNode.Kind, isReached: Bool) -> StateCue {
        StateCue(
            tone: isReached ? .levelUp : .subdued,
            glyph: glyph(kind),
            pattern: isReached ? .solidOutline : .dashedOutline
        )
    }

    /// The parchment chart's kind names, so both maps say the same word.
    /// [ASSUMPTION] A3.
    public static func nodeLabel(_ kind: WorldMapNode.Kind, isReached: Bool) -> String {
        "\(kind.chartTitle), \(isReached ? "reached" : "ahead")"
    }

    /// The value under the avatar's "You are here": where, what, and how far
    /// the region's end lies. [ASSUMPTION] A4.
    public static func position(region: WorldMapRegion, avatarLegIndex: Int) -> String {
        guard let node = region.node(atLegIndex: avatarLegIndex) else { return "Position unavailable" }
        let chart = ParchmentMapProjection(region: region, avatarLegIndex: avatarLegIndex)
        var value = "\(chart.title(for: node)), \(node.kind.chartTitle.lowercased()), in \(region.name)."
        if let boss = region.nodes.first(where: { $0.kind == .boss }), boss.legIndex > avatarLegIndex {
            let legs = boss.legIndex - avatarLegIndex
            value += " The boss is \(legs) \(legs == 1 ? "leg" : "legs") ahead."
        }
        return value
    }
}
