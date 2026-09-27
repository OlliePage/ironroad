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
        static let reachedOpacity = 1.0
        static let aheadOpacity = 0.55
    }

    private var cue: StateCue { WorldMapAccessibility.node(node.kind, isReached: isReached) }

    private var diameter: CGFloat {
        switch node.kind {
        case .waypoint: Metrics.waypointDiameter
        case .boss: Metrics.bossDiameter
        default: Metrics.standardDiameter
        }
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
                .fill(IronroadStyle.colour(for: cue.tone))
                .frame(width: diameter, height: diameter)

            if let glyph = cue.glyph {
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
                    style: IronroadStyle.outline(cue.pattern, lineWidth: Metrics.outlineWidth)
                )
        }
        .opacity(isReached ? Metrics.reachedOpacity : Metrics.aheadOpacity)
    }

    private var accessibilityLabel: String { WorldMapAccessibility.nodeLabel(node.kind, isReached: isReached) }
}
