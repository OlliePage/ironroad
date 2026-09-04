import SwiftUI

/// The player's figure, standing on the trail.
///
/// With a baked sprite (`presentation` and `bake` both non-nil), animates the
/// current clip's sampled frames at the yaw nearest `presentation.yawDegrees`
/// -- the pool glow lives in the sprite itself (design §6), so there is no
/// separate glow layer. Without one -- true today, since plan A has not
/// produced real bakes yet -- draws the same pixel-art image and glow
/// ellipse as before, so the map never regresses while the bake pipeline is
/// still in progress.
struct WorldMapAvatarMarker: View {
    let presentation: AvatarPresentation?
    let bake: LoadedBake?
    /// DEBUG-only: the resolved bake id is not the one the live appearance
    /// key/index lookup asked for (a miss fell back to the store's
    /// default), so a stale bundle is never mistaken for the real thing
    /// (design "Bake selection").
    let showsApproximateGlyph: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var animator = AvatarAnimator()

    private enum Metrics {
        static let glowOpacity = 0.35
        static let glowWidth: CGFloat = 62
        static let glowHeight: CGFloat = 18
        static let glowVerticalOffset: CGFloat = 39
        static let glowBlurRadius: CGFloat = 4.5
        static let avatarFrameWidth: CGFloat = 64
        static let avatarFrameHeight: CGFloat = 96
        // 30 fps ceiling on the timeline tick; AvatarAnimator itself only
        // actually advances a frame every `stride / clip.fps` seconds.
        static let tickInterval: TimeInterval = 1.0 / 30.0
    }

    init(
        presentation: AvatarPresentation? = nil,
        bake: LoadedBake? = nil,
        showsApproximateGlyph: Bool = false
    ) {
        self.presentation = presentation
        self.bake = bake
        self.showsApproximateGlyph = showsApproximateGlyph
    }

    var body: some View {
        Group {
            if let presentation, let bake {
                animated(presentation: presentation, bake: bake)
            } else {
                fallback
            }
        }
        .overlay(alignment: .topTrailing) {
            #if DEBUG
                if showsApproximateGlyph, bake != nil {
                    Text("\u{2248}") // "≈"
                        .font(.system(size: 6, weight: .bold))
                        .foregroundStyle(IronroadStyle.header)
                        .accessibilityHidden(true)
                }
            #endif
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("You are here")
        .accessibilityIdentifier("phone.map.avatar")
    }

    private func animated(presentation: AvatarPresentation, bake: LoadedBake) -> some View {
        TimelineView(.periodic(from: .now, by: Metrics.tickInterval)) { timeline in
            Group {
                if let sprite = bakedSprite(presentation: presentation, bake: bake) {
                    AvatarSpriteView(
                        sheet: bake.sheet,
                        rect: sprite.rect,
                        groundX: sprite.ground.x,
                        groundY: sprite.ground.y
                    )
                } else {
                    fallback
                }
            }
            .onChange(of: timeline.date) { _, date in
                animator.tick(now: date)
            }
        }
        .onAppear { configure(presentation: presentation, bake: bake) }
        .onChange(of: presentation.clip) { _, _ in configure(presentation: presentation, bake: bake) }
        .onChange(of: reduceMotion) { _, _ in configure(presentation: presentation, bake: bake) }
    }

    private func configure(presentation: AvatarPresentation, bake: LoadedBake) {
        guard let clip = bake.atlas.clip(named: presentation.clip) else { return }
        animator.play(clip: clip, stride: clip.stride, reduceMotion: reduceMotion)
    }

    private var fallback: some View {
        ZStack {
            Ellipse()
                .fill(IronroadStyle.levelUp.opacity(Metrics.glowOpacity))
                .frame(
                    width: Metrics.glowWidth,
                    height: Metrics.glowHeight
                )
                .offset(y: Metrics.glowVerticalOffset)
                .blur(radius: Metrics.glowBlurRadius)
                .accessibilityHidden(true)

            Image("WorldMapAvatar")
                .resizable()
                .renderingMode(.original)
                .interpolation(.none)
                .antialiased(false)
                .scaledToFit()
                .frame(
                    width: Metrics.avatarFrameWidth,
                    height: Metrics.avatarFrameHeight
                )
                .accessibilityHidden(true)
        }
    }

    private func bakedSprite(
        presentation: AvatarPresentation,
        bake: LoadedBake
    ) -> (rect: BakeAtlas.SpriteRect, ground: (x: Double, y: Double))? {
        let yaw = bake.atlas.nearestYaw(toDegrees: presentation.yawDegrees)
        guard let ground = bake.atlas.ground(yaw: yaw) else { return nil }
        let frames = bake.atlas.frames(clip: presentation.clip, yaw: yaw)
        guard !frames.isEmpty else { return nil }
        let index = min(animator.frameIndex, frames.count - 1)
        guard let rect = frames[index].character else { return nil }
        return (rect, ground)
    }
}
