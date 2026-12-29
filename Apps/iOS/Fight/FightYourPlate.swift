import IronroadCore
import SwiftUI

/// Hit points, Stamina and Chi in one row under the stage, where nothing of the
/// fight is behind them.
struct FightYourPlate: View {
    let session: FightSession
    /// As many as the stage has shown.
    let hitPoints: Int

    var body: some View {
        HStack(spacing: 10) {
            row(symbol: "heart.fill", tint: IronroadStyle.decayText) {
                let bar = FightSession.Bar(current: hitPoints, maximum: session.hitPoints.maximum)
                FightBar(bar: bar, tint: IronroadStyle.progress)
                numbers(bar)
            }
            // A pip for each point would push the others off at a high level.
            row(symbol: "wind", tint: IronroadStyle.fightStamina) { numbers(session.stamina) }
            row(symbol: "sparkle", tint: IronroadStyle.fightChi) {
                FightBar(bar: session.chi, tint: IronroadStyle.fightChi)
                    .frame(width: 34)
                numbers(session.chi)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 4, seed: 7_200)
        .accessibilityIdentifier("phone.fight.you")
    }

    private func row<Content: View>(symbol: String, tint: Color, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 4) {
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
            .fixedSize()
    }
}

/// What is on the player for now: the guard they have raised, and whatever they
/// drank. In the corner of the stage where neither fighter goes.
struct FightConditions: View {
    let session: FightSession
    let block: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if block > 0 {
                Text("BLOCK \(block)")
                    .foregroundStyle(IronroadStyle.fightGuard)
            }
            ForEach(session.conditions, id: \.self) { condition in
                Label(condition, systemImage: "sun.max.fill")
                    .foregroundStyle(IronroadStyle.fightChi)
            }
        }
        .font(IronroadStyle.gameFont(size: 10))
        .shadow(color: .black.opacity(0.9), radius: 1, x: 1, y: 1)
        .allowsHitTesting(false)
    }
}

#Preview("Your plate") {
    FightYourPlate(session: .preview(), hitPoints: 20)
        .padding()
        .background(IronroadStyle.background)
}
