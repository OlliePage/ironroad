import SwiftUI

/// One landmark on the route.
///
/// Reached nodes are lit gold and unreached ones are dull, so the road behind
/// the player is the visible record of ground covered. The distinction is
/// carried by outline pattern and opacity as well as colour, because state is
/// never communicated by colour alone.
struct WorldMapNodeMarker: View {
    let node: WorldMapNode
    let isReached: Bool
    /// Present only when the node can be fought from where the avatar
    /// stands, or walked to.
    let onTap: (() -> Void)?
    var tapHint = "Opens the encounter"

    private enum Metrics {
        static let waypointDiameter: CGFloat = 14
        static let standardDiameter: CGFloat = 30
        static let bossDiameter: CGFloat = 40
        static let glyphScale: CGFloat = 0.5
        static let outlineWidth: CGFloat = 2
        static let reachedOutlineDash: [CGFloat] = []
        static let aheadOutlineDash: [CGFloat] = [3, 3]
        static let reachedOpacity = 1.0
        static let aheadOpacity = 0.55
    }

    private var glyph: String {
        switch node.kind {
        case .waypoint: "circle.fill"
        case .campfire: "flame.fill"
        case .merchant: "cart.fill"
        case .treasure: "shippingbox.fill"
        case .event: "questionmark.diamond.fill"
        case .boss: "crown.fill"
        case .den: "pawprint.fill"
        case .gather: "leaf.fill"
        }
    }

    private var diameter: CGFloat {
        switch node.kind {
        case .waypoint: Metrics.waypointDiameter
        case .boss: Metrics.bossDiameter
        default: Metrics.standardDiameter
        }
    }

    private var outlineStyle: StrokeStyle {
        StrokeStyle(
            lineWidth: Metrics.outlineWidth,
            dash: isReached
                ? Metrics.reachedOutlineDash
                : Metrics.aheadOutlineDash
        )
    }

    var body: some View {
        Group {
            if let onTap {
                Button(action: onTap) { marker }
                    .buttonStyle(.plain)
                    .accessibilityHint(tapHint)
            } else {
                marker
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(onTap != nil ? .isButton : [])
        .accessibilityIdentifier("phone.map.node.\(node.id)")
    }

    private var marker: some View {
        ZStack {
            Circle()
                .fill(isReached ? IronroadStyle.levelUp : IronroadStyle.subdued)
                .frame(width: diameter, height: diameter)

            if node.kind != .waypoint {
                Image(systemName: glyph)
                    .font(
                        .system(
                            size: diameter * Metrics.glyphScale,
                            weight: .black
                        )
                    )
                    .foregroundStyle(IronroadStyle.darkLabel)
                    .accessibilityHidden(true)
            }
        }
        .overlay {
            Circle()
                .stroke(
                    IronroadStyle.phoneBevelDark,
                    style: outlineStyle
                )
        }
        .opacity(isReached ? Metrics.reachedOpacity : Metrics.aheadOpacity)
    }

    private var accessibilityLabel: String {
        let state = isReached ? "reached" : "ahead"
        return "\(node.kind.rawValue.capitalized), \(state)"
    }
}
