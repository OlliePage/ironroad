import SwiftUI

/// Lays out `FightCopy.intentText`, which owns every word and symbol here so
/// the no-number rule is tested where the strings are made.
struct FightIntentPanel: View {
    let panel: FightSession.IntentPanel

    var body: some View {
        let text = FightCopy.intentText(for: panel)
        let symbol = FightAccessibility.intentSymbol(panel)
        VStack(spacing: 4) {
            Text(text.header)
                .font(IronroadStyle.gameFont(size: 11))
                .tracking(1)
                .foregroundStyle(IronroadStyle.header)
            if let tell = text.tell {
                Text(tell)
                    .font(.system(size: 12, design: .serif))
                    .italic()
                    .foregroundStyle(IronroadStyle.cream)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            Image(systemName: symbol.glyph ?? text.symbol)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(IronroadStyle.colour(for: symbol.tone))
            if let kind = text.kind {
                Text(kind.uppercased())
                    .font(IronroadStyle.gameFont(size: 11))
                    .tracking(1)
                    .foregroundStyle(IronroadStyle.cream)
            }
            Text(text.name)
                .font(IronroadStyle.gameFont(size: isUnknown ? 20 : 13))
                .foregroundStyle(isUnknown ? IronroadStyle.muted : IronroadStyle.cream)
                .multilineTextAlignment(.center)
            if let gloss = text.gloss {
                Text(gloss)
                    .font(.system(size: 11))
                    .foregroundStyle(IronroadStyle.muted)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(8)
        .frame(width: 118)
        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 4, seed: 7_300)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text.accessibilityLabel)
        .accessibilityIdentifier("phone.fight.intent")
    }

    private var isUnknown: Bool {
        if case .unknown = panel { return true }
        return false
    }
}

#Preview("Intent") {
    VStack {
        FightIntentPanel(panel: .unknown(kind: .heavy, tell: "The Anvil rears up."))
        FightIntentPanel(panel: .unknown(kind: .strike, tell: nil))
        FightIntentPanel(panel: .revealed(
            kind: .heavy, move: "Hammerfall", gloss: "Big damage, unless blocked.", tell: "The Anvil rears up."
        ))
        FightIntentPanel(panel: .staggered)
    }
    .padding()
    .background(IronroadStyle.background)
}
