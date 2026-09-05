import IronroadCore
import SwiftUI

struct FightCardView: View {
    let entry: FightSession.HandEntry
    let play: () -> Void

    private var card: Card { entry.card }

    var body: some View {
        Button(action: play) {
            VStack(spacing: 4) {
                HStack {
                    costBadge
                    Spacer()
                    if let count = card.count {
                        Text("×\(count)")
                            .font(IronroadStyle.gameFont(size: 11))
                            .foregroundStyle(IronroadStyle.cream)
                    }
                }
                PixelIcon(rows: FightPixelArt.rows(for: card))
                    .frame(width: 44, height: 44)
                Text(card.name.uppercased())
                    .font(IronroadStyle.gameFont(size: 13))
                    .foregroundStyle(IronroadStyle.cream)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                HStack(spacing: 3) {
                    Text(card.kind.displayName.uppercased())
                    if let type = card.damageType {
                        PixelIcon(rows: FightPixelArt.rows(for: type))
                            .frame(width: 9, height: 9)
                    }
                }
                .font(IronroadStyle.gameFont(size: 9))
                .tracking(0.8)
                .foregroundStyle(tint)
                Text(card.effect)
                    .font(.system(size: 10))
                    .foregroundStyle(IronroadStyle.muted)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
            }
            .padding(6)
            .frame(width: 88, height: 146)
            .stoneSurface(IronroadStyle.well, border: tint.opacity(entry.isPlayable ? 0.9 : 0.35), cornerRadius: 6, seed: seed)
            .opacity(entry.isPlayable ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .disabled(!entry.isPlayable)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(entry.isPlayable ? "" : (entry.isAffordable ? "unavailable this turn" : "unaffordable"))
        .accessibilityHint(card.id == .catchBreath ? "Ends your turn" : "Plays the card")
        .accessibilityIdentifier(FightIdentifiers.card(card.id))
    }

    private var costBadge: some View {
        HStack(spacing: 2) {
            Image(systemName: "wind")
                .font(.system(size: 9, weight: .bold))
            Text("\(card.staminaCost)")
                .font(IronroadStyle.gameFont(size: 12))
        }
        .foregroundStyle(entry.isAffordable ? IronroadStyle.fightStamina : IronroadStyle.decayText)
    }

    private var tint: Color {
        switch card.kind {
        case .attack: IronroadStyle.decayText
        case .guard: IronroadStyle.fightGuard
        case .skill: IronroadStyle.fightSkill
        case .food, .potion: IronroadStyle.progress
        }
    }

    private var seed: UInt64 {
        switch card.id {
        case .attack(let index): 7_400 + UInt64(index)
        case .block: 7_402
        case .catchBreath: 7_403
        case .eat(let item): 7_410 + UInt64(item.rawValue.utf8.count)
        case .drink(let item): 7_430 + UInt64(item.rawValue.utf8.count)
        }
    }

    private var accessibilityLabel: String {
        var parts = ["\(card.name), \(card.kind.displayName.lowercased())"]
        if let type = card.damageType { parts.append(type.cardLabel.lowercased()) }
        parts.append("costs \(card.staminaCost) Stamina")
        parts.append(card.effect)
        if let count = card.count { parts.append("\(count) left") }
        return parts.joined(separator: ", ")
    }
}

#Preview("Cards") {
    HStack {
        ForEach(FightSession.preview().hand) { entry in
            FightCardView(entry: entry) {}
        }
    }
    .padding()
    .background(IronroadStyle.background)
}
