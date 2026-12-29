import IronroadCore
import SwiftUI
import WatchKit

/// The canonical raised-skill message retains its receipt identity and native
/// dismissal. Only the illustration, light and text hierarchy have changed.
struct WatchLevelUpDialog: View {
    let gain: WatchLevelUpGain
    var body: some View {
        facts
            .padding(.horizontal, 4).padding(.vertical, 5)
            .frame(maxWidth: .infinity)
            .background(Color.black)
            .accessibilityIdentifier("watch.outcome.level-up.\(gain.subject.rawValue)")

    }

    var facts: some View {
        WatchCelebrationPlate(subject: gain.subject, title: gain.isRegained ? gain.congratulations : "Level Up!",
                              message: gain.isRegained ? gain.newLevel : "You are now level \(gain.after).", isQuiet: gain.isRegained)
    }
}

/// The same medium parchment plate for a canonical outcome and a validated
/// notification. Callers retain their original native actions and receipts.
struct WatchCelebrationPlate: View {
    let subject: LevelUpSubject
    let title: String
    let message: String
    /// A level climbed back to has no rays.
    var isQuiet = false

    var body: some View {
        VStack(spacing: 5) {
            WatchLevelUpIllustration(subject: subject, isQuiet: isQuiet)
            Text(subject.displayName.uppercased())
                .font(IronroadStyle.gameFont(size: 19))
                .lineLimit(2)
                .foregroundStyle(Color(red: 0.22, green: 0.16, blue: 0.08))
            IronroadStyle.wordsText(title, size: 16)
                .font(IronroadStyle.gameFont(size: 16))
                .foregroundStyle(Color(red: 0.32, green: 0.22, blue: 0.08))
            IronroadStyle.wordsText(message, size: 17)
                .font(IronroadStyle.gameFont(size: 17))
                .foregroundStyle(Color(red: 0.12, green: 0.10, blue: 0.08))
                .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 15).padding(.vertical, 14)
        .frame(maxWidth: .infinity)
        .background { LevelUpParchment() }
        .overlay { CelebrationMetalFrame(thickness: 6) }
    }
}

struct WatchLevelUpIllustration: View {
    let subject: LevelUpSubject
    var isQuiet = false
    private let iconSide: CGFloat = 65
    @State private var illuminated = false
    private var compact: Bool { WKInterfaceDevice.current().screenBounds.width < 185 }

    var body: some View {
            ZStack {
                WatchLevelUpRays()
                    .fill(WatchMasterStyle.gold.opacity(0.50))
                    .blur(radius: 1.4)
                    .mask(RadialGradient(colors: [.white, .white.opacity(0.8), .clear],
                                        center: .center, startRadius: 9, endRadius: 77))
                    .opacity(isQuiet ? 0 : illuminated ? 1 : 0.15)
                Circle().fill(RadialGradient(colors: [WatchMasterStyle.gold.opacity(0.32), .clear],
                                            center: .center, startRadius: 0, endRadius: compact ? 31.5 : 43))
                LevelUpSubjectIcon(subject: subject)
                    .frame(width: min(iconSide, compact ? 48 : 60), height: min(iconSide, compact ? 48 : 60))
                    .shadow(color: WatchMasterStyle.gold.opacity(0.3), radius: 8)
                Circle().stroke(WatchMasterStyle.gold, lineWidth: 2)
                    .frame(width: compact ? 58 : 70, height: compact ? 58 : 70)
            }
            .frame(height: min(iconSide, compact ? 48 : 60) + (compact ? 15 : 26))
            .onAppear {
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
