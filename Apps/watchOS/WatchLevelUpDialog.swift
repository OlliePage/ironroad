import IronroadCore
import SwiftUI
import WatchKit

/// The canonical raised-skill message retains its receipt identity and native
/// dismissal. Only the illustration, light and text hierarchy have changed.
struct WatchLevelUpDialog: View {
    let gain: WatchLevelUpGain
    private var compact: Bool { WKInterfaceDevice.current().screenBounds.width < 185 }

    var body: some View {
        facts
            .padding(.horizontal, 4).padding(.vertical, 5)
            .frame(maxWidth: .infinity)
            .background(Color.black)
            .accessibilityIdentifier("watch.outcome.level-up.\(gain.subject.rawValue)")

    }

    var facts: some View {
        VStack(spacing: 4) {
            WatchLevelUpIllustration(subject: gain.subject)
            Text(gain.subject.displayName)
                .font(IronroadStyle.gameFont(size: compact ? 17 : 19))
                .foregroundStyle(WatchMasterStyle.cream)
            Text("Level Up!")
                .font(IronroadStyle.gameFont(size: compact ? 21 : 23))
                .foregroundStyle(WatchMasterStyle.gold)
                .accessibilityAddTraits(.isHeader)
            Text("You are now level \(gain.after).")
                .font(IronroadStyle.gameFont(size: compact ? 13 : 15))
                .foregroundStyle(WatchMasterStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(gain.congratulations) \(gain.newLevel)")
    }
}

struct WatchLevelUpIllustration: View {
    let subject: LevelUpSubject
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    private var reduceMotion: Bool {
        #if DEBUG
        if WatchMasterProof.screen != nil && ProcessInfo.processInfo.arguments.contains("--watch-proof-reduce-motion") { return true }
        #endif
        return systemReduceMotion
    }
    @ScaledMetric(relativeTo: .title2) private var iconSide: CGFloat = 65
    @State private var illuminated = false
    private var compact: Bool { WKInterfaceDevice.current().screenBounds.width < 185 }

    var body: some View {
            ZStack {
                WatchLevelUpRays()
                    .fill(WatchMasterStyle.gold.opacity(0.50))
                    .blur(radius: 1.4)
                    .mask(RadialGradient(colors: [.white, .white.opacity(0.8), .clear],
                                        center: .center, startRadius: 9, endRadius: 77))
                    .opacity(reduceMotion || illuminated ? 1 : 0.15)
                Circle().fill(RadialGradient(colors: [WatchMasterStyle.gold.opacity(0.32), .clear],
                                            center: .center, startRadius: 0, endRadius: compact ? 31.5 : 43))
                LevelUpSubjectIcon(subject: subject)
                    .frame(width: min(iconSide, compact ? 48 : 60), height: min(iconSide, compact ? 48 : 60))
                    .shadow(color: WatchMasterStyle.gold.opacity(0.3), radius: 8)
            }
            .frame(height: min(iconSide, compact ? 48 : 60) + (compact ? 15 : 26))
            .accessibilityHidden(true)
            .onAppear {
                guard !reduceMotion else { illuminated = true; return }
                withAnimation(.easeOut(duration: 0.9)) { illuminated = true }
            }
    }
}

private struct WatchLevelUpRays: Shape {
    func path(in rect: CGRect) -> Path {
        let centre = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) * 0.72
        var path = Path()
        for index in 0..<8 {
            let angle = Double(index) * .pi / 4 + 0.16
            let spread = 0.025
            path.move(to: centre)
            path.addLine(to: CGPoint(x: centre.x + cos(angle - spread) * radius,
                                    y: centre.y + sin(angle - spread) * radius))
            path.addLine(to: CGPoint(x: centre.x + cos(angle + spread) * radius,
                                    y: centre.y + sin(angle + spread) * radius))
            path.closeSubpath()
        }
        return path
    }
}
