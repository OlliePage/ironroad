import SwiftUI

/// The world map, which is the app's base layer and is never dismissed.
///
/// The camera follows the avatar rather than the avatar moving inside a fixed
/// frame, so there is always travelled ground behind and unrevealed route
/// ahead. When an overlay covers the lower part of the screen the camera lifts
/// the avatar into the strip that is still visible.
struct WorldMapView: View {
    let region: WorldMapRegion
    let avatarLegIndex: Int
    let obscuredBottomFraction: Double
    /// Called when the player taps a node that can be fought from where the
    /// avatar stands: one with a species, on the avatar's own leg.
    let onSelectNode: (WorldMapNode) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Metrics {
        static let avatarMovementAnimationDuration = 0.45
        static let overlayCameraAnimationDuration = 0.28
    }

    private var focus: MapPoint {
        region.node(atLegIndex: avatarLegIndex)?.position ?? .zero
    }

    private var revealed: [WorldMapNode] {
        WorldMapReveal.revealedNodes(in: region, atLegIndex: avatarLegIndex)
    }

    var body: some View {
        GeometryReader { proxy in
            let camera = WorldMapCamera(
                content: region.contentSize,
                viewport: MapSize(
                    width: Double(proxy.size.width),
                    height: Double(proxy.size.height)
                ),
                obscuredBottomFraction: obscuredBottomFraction
            )
            let offset = camera.offset(focusing: focus)

            ZStack(alignment: .topLeading) {
                Image("WorldMapRegion01")
                    .resizable()
                    .renderingMode(.original)
                    .interpolation(.none)
                    .antialiased(false)
                    .frame(
                        width: CGFloat(region.contentSize.width),
                        height: CGFloat(region.contentSize.height)
                    )
                    .accessibilityHidden(true)

                ForEach(revealed) { node in
                    WorldMapNodeMarker(
                        node: node,
                        isReached: node.legIndex <= avatarLegIndex,
                        onTap: node.speciesID != nil && node.legIndex == avatarLegIndex
                            ? { onSelectNode(node) } : nil
                    )
                    .position(
                        x: CGFloat(node.position.x),
                        y: CGFloat(node.position.y)
                    )
                }

                // The avatar stands on the node it has reached, which is the
                // only node that can be fought, so it must never take the
                // tap meant for that node. Found by the first fight played
                // on a phone (2026-09-06): the den under the avatar was
                // unreachable.
                WorldMapAvatarMarker()
                    .position(x: CGFloat(focus.x), y: CGFloat(focus.y))
                    .allowsHitTesting(false)
            }
            .frame(
                width: CGFloat(region.contentSize.width),
                height: CGFloat(region.contentSize.height),
                alignment: .topLeading
            )
            .offset(x: CGFloat(offset.x), y: CGFloat(offset.y))
            .animation(
                reduceMotion
                    ? nil
                    : .easeInOut(
                        duration: Metrics.avatarMovementAnimationDuration
                    ),
                value: avatarLegIndex
            )
            .animation(
                reduceMotion
                    ? nil
                    : .easeInOut(
                        duration: Metrics.overlayCameraAnimationDuration
                    ),
                value: obscuredBottomFraction
            )
        }
        .background(IronroadStyle.background)
        .clipped()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("phone.map.screen")
    }
}

#Preview {
    WorldMapView(
        region: .lowlands,
        avatarLegIndex: 4,
        obscuredBottomFraction: 0,
        onSelectNode: { _ in }
    )
    .preferredColorScheme(.dark)
}
