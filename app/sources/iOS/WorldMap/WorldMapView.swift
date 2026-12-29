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
    /// avatar stands (one with a species, on the avatar's own leg) or, when
    /// walking is on, a revealed node ahead to walk to.
    let onSelectNode: (WorldMapNode) -> Void
    /// Revealed nodes ahead take a tap to walk there (wd-journey-phone).
    var allowsWalking: Bool = false
    /// The journey's own field: a beaten boss's stop is ground, not a button.
    var bossDefeated: Bool? = nil
    /// The journey's own field: ground once reached stays drawn and filled
    /// after a knock-out.
    var furthestLeg: Int? = nil
    /// `nil` until Task 4's director and store are wired up in
    /// `PhoneRootScreen`, or while no bundled bake matches the live
    /// appearance -- either way `WorldMapAvatarMarker` falls back to the
    /// pixel-art image.
    var avatarPresentation: AvatarPresentation? = nil
    var avatarBake: LoadedBake? = nil
    /// The director's computed walk duration (design S4), so the camera's
    /// leg-change animation matches the avatar's own walking pace instead of
    /// the fixed 0.45 s ease -- only when there is a real bake to walk.
    var avatarWalkDuration: TimeInterval? = nil
    var avatarShowsApproximateGlyph: Bool = false
    /// Forwarded to `WorldMapAvatarMarker`; see its `onClipComplete` doc.
    var avatarOnClipComplete: () -> Void = {}

    private enum Metrics {
        static let avatarMovementAnimationDuration = 0.45
        static let overlayCameraAnimationDuration = 0.28
    }

    private var focus: MapPoint {
        region.node(atLegIndex: avatarLegIndex)?.position ?? .zero
    }

    private var avatarMovementAnimation: Animation {
        if avatarBake != nil, let avatarWalkDuration, avatarWalkDuration > 0 {
            return .linear(duration: avatarWalkDuration)
        }
        return .easeInOut(duration: Metrics.avatarMovementAnimationDuration)
    }

    private func tapAction(for node: WorldMapNode) -> (() -> Void)? {
        let fightable = node.speciesToFight(bossDefeated: bossDefeated) != nil && node.legIndex == avatarLegIndex
        let walkable = allowsWalking && node.legIndex > avatarLegIndex
        return fightable || walkable ? { onSelectNode(node) } : nil
    }

    private var revealed: [WorldMapNode] {
        WorldMapReveal.revealedNodes(in: region, atLegIndex: avatarLegIndex, furthestLeg: furthestLeg)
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
                // The one painted plate there is.
                if region.id == WorldMapRegion.lowlands.id {
                    Image("WorldMapRegion01")
                        .resizable()
                        .renderingMode(.original)
                        .interpolation(.none)
                        .antialiased(false)
                        .frame(
                            width: CGFloat(region.contentSize.width),
                            height: CGFloat(region.contentSize.height)
                        )
                }

                ForEach(revealed) { node in
                    WorldMapNodeMarker(
                        node: node,
                        isReached: node.legIndex <= max(avatarLegIndex, furthestLeg ?? 0),
                        onTap: tapAction(for: node),
                        tapHint: node.legIndex > avatarLegIndex ? "Walks here" : "Opens the encounter"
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
                WorldMapAvatarMarker(
                    presentation: avatarPresentation,
                    bake: avatarBake,
                    showsApproximateGlyph: avatarShowsApproximateGlyph,
                    onClipComplete: avatarOnClipComplete
                )
                    .position(x: CGFloat(focus.x), y: CGFloat(focus.y))
                    .allowsHitTesting(false)
            }
            .frame(
                width: CGFloat(region.contentSize.width),
                height: CGFloat(region.contentSize.height),
                alignment: .topLeading
            )
            .offset(x: CGFloat(offset.x), y: CGFloat(offset.y))
            .animation(avatarMovementAnimation, value: avatarLegIndex)
            .animation(
                .easeInOut(duration: Metrics.overlayCameraAnimationDuration),
                value: obscuredBottomFraction
            )
        }
        .background(IronroadStyle.background)
        .clipped()
        .containerIdentifier("phone.map.screen")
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
