import IronroadCore
import SwiftUI

/// A native, compact parchment dialog. Existing pixel skill art and the bundled
/// typeface carry the game identity; the border and paper are drawn at runtime.
struct PhoneLevelUpDialog: View {
    let page: PhoneLevelUpSequence.Page
    let recordedAt: Date
    let continueAction: () -> Void

    private let ink = Color(red: 0.12, green: 0.10, blue: 0.08)
    private let blue = Color(red: 0.08, green: 0.08, blue: 0.62)

    var body: some View {
        VStack(spacing: 14) {
            if page.count > 1 {
                Text("Level-up \(page.number) of \(page.count)")
                    .font(IronroadStyle.gameFont(size: 18))
                    .foregroundStyle(IronroadStyle.cream)
                    .accessibilityIdentifier("phone.outcome.level-up.page")
            }

            HStack(spacing: 12) {
                SkillIcon(skill: page.gain.skill)
                    .frame(width: 58, height: 68)

                VStack(spacing: 14) {
                    VStack(spacing: 14) {
                        Text(page.gain.congratulations)
                            .foregroundStyle(blue)
                        Text(page.gain.newLevel)
                            .foregroundStyle(ink)
                    }
                    .font(IronroadStyle.gameFont(size: 22))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)

                    Button(action: continueAction) {
                        Text("Tap here to continue")
                            .font(IronroadStyle.gameFont(size: 22))
                            .foregroundStyle(blue)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Continue")
                    .accessibilityIdentifier("phone.outcome.level-up.continue")
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 24)
            .background { PhoneLevelUpParchment() }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("phone.outcome.level-up.dialog")

            VStack(spacing: 3) {
                Text("Stats at recorded update")
                Text(recordedAt, format: .dateTime.day().month(.abbreviated).year().hour().minute())
            }
            .font(.system(size: 12))
            .foregroundStyle(IronroadStyle.muted)
        }
        .frame(maxWidth: 620)
        .padding(.horizontal, 14)
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity)
    }
}

private struct PhoneLevelUpParchment: View {
    var body: some View {
        Canvas { context, size in
            let bounds = CGRect(origin: .zero, size: size)
            func rectangle(_ inset: CGFloat, _ color: Color) {
                context.fill(Path(bounds.insetBy(dx: inset, dy: inset)), with: .color(color))
            }
            rectangle(0, Color(red: 0.11, green: 0.10, blue: 0.08))
            rectangle(1, Color(red: 0.53, green: 0.51, blue: 0.44))
            rectangle(3, Color(red: 0.28, green: 0.27, blue: 0.23))
            rectangle(6, Color(red: 0.73, green: 0.69, blue: 0.57))
            let paper = bounds.insetBy(dx: 9, dy: 9)
            context.fill(Path(paper), with: .linearGradient(
                Gradient(colors: [Color(red: 0.77, green: 0.73, blue: 0.61),
                                  Color(red: 0.84, green: 0.80, blue: 0.68),
                                  Color(red: 0.77, green: 0.73, blue: 0.61)]),
                startPoint: paper.origin, endPoint: CGPoint(x: paper.maxX, y: paper.maxY)))

            // Directional bevels, with square corners like the reference.
            for (inset, color) in [(CGFloat(2), Color.white.opacity(0.30)),
                                    (CGFloat(7), Color.black.opacity(0.28))] {
                let r = bounds.insetBy(dx: inset, dy: inset)
                var highlight = Path()
                highlight.move(to: CGPoint(x: r.minX, y: r.maxY))
                highlight.addLine(to: r.origin)
                highlight.addLine(to: CGPoint(x: r.maxX, y: r.minY))
                context.stroke(highlight, with: .color(color), lineWidth: 1)
                var shade = Path()
                shade.move(to: CGPoint(x: r.minX, y: r.maxY))
                shade.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
                shade.addLine(to: CGPoint(x: r.maxX, y: r.minY))
                context.stroke(shade, with: .color(.black.opacity(0.35)), lineWidth: 1)
            }

            // Low-contrast, deterministic paper grain; no bitmap asset.
            var seed: UInt64 = 0x1A0AD
            for _ in 0..<Int(size.width * size.height / 45) {
                seed = seed &* 6364136223846793005 &+ 1
                let x = paper.minX + CGFloat(seed % 10_000) / 10_000 * paper.width
                seed = seed &* 6364136223846793005 &+ 1
                let y = paper.minY + CGFloat(seed % 10_000) / 10_000 * paper.height
                context.fill(Path(CGRect(x: x, y: y, width: 1, height: 1)), with: .color(.black.opacity(0.045)))
            }
        }
        .shadow(color: .black.opacity(0.4), radius: 12, y: 5)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
