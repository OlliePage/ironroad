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
                        Circle()
                            .fill(index < session.stamina.current ? IronroadStyle.fightStamina : IronroadStyle.subdued)
                            .frame(width: 7, height: 7)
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

    private var accessibilityLabel: String {
        var parts = [
            "You: \(session.hitPoints.current) of \(session.hitPoints.maximum) hit points",
            "Stamina \(session.stamina.current) of \(session.stamina.maximum)",
            "Chi \(session.chi.current) of \(session.chi.maximum)"
        ]
        if session.block > 0 { parts.append("Block \(session.block)") }
        parts += session.conditions.map { $0.lowercased() }
        return parts.joined(separator: ", ")
    }
}

#Preview("Your plate") {
    FightYourPlate(session: .preview())
        .padding()
        .background(IronroadStyle.background)
}
