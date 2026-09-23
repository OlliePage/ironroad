import IronroadCore
import SwiftUI

struct FightYourPlate: View {
    let session: FightSession

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("You")
                .font(IronroadStyle.gameFont(size: 16))
                .foregroundStyle(IronroadStyle.levelUp)
            row(symbol: "heart.fill", tint: IronroadStyle.decayText) {
                FightBar(bar: session.hitPoints, tint: IronroadStyle.progress)
                    .frame(width: 92)
                numbers(session.hitPoints)
            }
            row(symbol: "wind", tint: IronroadStyle.fightStamina) {
                HStack(spacing: 2) {
                    ForEach(0..<max(session.stamina.maximum, 1), id: \.self) { index in
                        StaminaPip(cue: FightAccessibility.staminaPip(isFull: index < session.stamina.current))
                    }
                }
                numbers(session.stamina)
            }
            row(symbol: "sparkle", tint: IronroadStyle.fightChi) {
                FightBar(bar: session.chi, tint: IronroadStyle.fightChi)
                    .frame(width: 92)
                numbers(session.chi)
            }
            if session.block > 0 || !session.conditions.isEmpty {
                HStack(spacing: 8) {
                    if session.block > 0 {
                        Label("BLOCK \(session.block)", systemImage: "shield.fill")
                            .foregroundStyle(IronroadStyle.fightGuard)
                    }
                    ForEach(session.conditions, id: \.self) { condition in
                        Label(condition, systemImage: "sun.max.fill")
                            .foregroundStyle(IronroadStyle.fightChi)
                    }
                }
                .font(IronroadStyle.gameFont(size: 10))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 4, seed: 7_200)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityIdentifier("phone.fight.you")
    }

    private func row<Content: View>(symbol: String, tint: Color, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: 14)
            content()
        }
    }

    private func numbers(_ bar: FightSession.Bar) -> some View {
        Text("\(bar.current) / \(bar.maximum)")
            .font(IronroadStyle.gameFont(size: 12))
            .foregroundStyle(IronroadStyle.cream)
            .monospacedDigit()
    }

    private var accessibilityLabel: String { FightAccessibility.yourPlate(session) }
}

/// A full pip is filled; a spent one is an outline, so the count reads
/// without telling blue from grey.
private struct StaminaPip: View {
    let cue: StateCue

    private enum Metrics {
        static let diameter: CGFloat = 7
        static let outlineWidth: CGFloat = 1.2
    }

    var body: some View {
        Group {
            if cue.pattern == .hollow {
                Circle().strokeBorder(IronroadStyle.colour(for: cue.tone), lineWidth: Metrics.outlineWidth)
            } else {
                Circle().fill(IronroadStyle.colour(for: cue.tone))
            }
        }
        .frame(width: Metrics.diameter, height: Metrics.diameter)
    }
}

#Preview("Your plate") {
    FightYourPlate(session: .preview())
        .padding()
        .background(IronroadStyle.background)
}
