import SwiftUI

/// The player's figure, standing on the trail.
///
/// The glow beneath the feet is what separates the avatar from the scenery at
/// map scale, where the figure itself is only a few dozen pixels tall.
struct WorldMapAvatarMarker: View {
    private enum Metrics {
        static let glowOpacity = 0.35
        static let glowWidth: CGFloat = 46
        static let glowHeight: CGFloat = 16
        static let glowVerticalOffset: CGFloat = 22
        static let glowBlurRadius: CGFloat = 4
        static let avatarFrameWidth: CGFloat = 44
        static let avatarFrameHeight: CGFloat = 52
    }

    var body: some View {
        ZStack {
            Ellipse()
                .fill(FitnessXPStyle.levelUp.opacity(Metrics.glowOpacity))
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
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("You are here")
        .accessibilityIdentifier("phone.map.avatar")
    }
}
