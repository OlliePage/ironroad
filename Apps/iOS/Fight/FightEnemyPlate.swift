import IronroadCore
import SwiftUI

struct FightEnemyPlate: View {
    let session: FightSession

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(session.species.name.uppercased())
                    .font(IronroadStyle.gameFont(size: 20))
                    .lineLimit(2)
                    .foregroundStyle(IronroadStyle.levelUp)
                Text("TIER \(session.species.tier)")
                    .font(IronroadStyle.gameFont(size: 11))
                    .foregroundStyle(IronroadStyle.muted)
                Spacer()
            }
            HStack(spacing: 8) {
                FightBar(bar: session.enemyHitPoints, tint: IronroadStyle.decay)
                Text("\(session.enemyHitPoints.current) / \(session.enemyHitPoints.maximum)")
                    .font(IronroadStyle.gameFont(size: 13))
                    .foregroundStyle(IronroadStyle.cream)
                    .monospacedDigit()
            }
            HStack(spacing: 6) {
                Text(traitText)
                    .font(IronroadStyle.gameFont(size: 10))
                    .tracking(0.6)
                    .foregroundStyle(IronroadStyle.header)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer()
                ForEach(session.enemyConditions, id: \.self) { condition in
                    Label(condition, systemImage: "sparkles")
                        .font(IronroadStyle.gameFont(size: 10))
                        .foregroundStyle(IronroadStyle.levelUp)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 4, seed: 7_100)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityIdentifier("phone.fight.enemy")
    }

    private var traitText: String {
        let line = session.traitLine
        let weak = line.weakness.map { "WEAK: \($0.uppercased())" } ?? "WEAK: ?"
        let resists = line.resistances.map { "RESISTS: \($0.map { $0.uppercased() }.joined(separator: ", "))" } ?? "RESISTS: ?"
        return "\(line.lean.uppercased()) • \(weak) • \(resists)"
    }

    private var accessibilityLabel: String {
        var parts = [
            "\(session.species.name), tier \(session.species.tier)",
            "\(session.enemyHitPoints.current) of \(session.enemyHitPoints.maximum) hit points",
            session.traitLine.lean.lowercased()
        ]
        parts.append(session.traitLine.weakness.map { "weak to \($0.lowercased())" } ?? "weakness unknown")
        parts += session.enemyConditions.map { $0.lowercased() }
        return parts.joined(separator: ", ")
    }
}

/// A thin bar in a dark trough, the same at both plates.
struct FightBar: View {
    let bar: FightSession.Bar
    let tint: Color

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Rectangle().fill(IronroadStyle.inset)
                Rectangle()
                    .fill(tint)
                    .frame(width: proxy.size.width * fraction)
            }
            .overlay(Rectangle().stroke(IronroadStyle.phoneBevelDark, lineWidth: 1))
        }
        .frame(height: 10)
        .accessibilityHidden(true)
    }

    private var fraction: CGFloat {
        guard bar.maximum > 0 else { return 0 }
        return CGFloat(max(0, min(bar.current, bar.maximum))) / CGFloat(bar.maximum)
    }
}

#Preview("Enemy plate") {
    FightEnemyPlate(session: .preview())
        .padding()
        .background(IronroadStyle.background)
}
