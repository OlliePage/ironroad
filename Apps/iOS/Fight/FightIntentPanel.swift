import SwiftUI

struct FightIntentPanel: View {
    let panel: FightSession.IntentPanel

    var body: some View {
        VStack(spacing: 4) {
            Text("INTENT")
                .font(IronroadStyle.gameFont(size: 11))
                .tracking(1)
                .foregroundStyle(IronroadStyle.header)
            if let tell {
                Text(tell)
                    .font(.system(size: 12, design: .serif))
                    .italic()
                    .foregroundStyle(IronroadStyle.cream)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            switch panel {
            case .staggered:
                Image(systemName: "sparkles")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(IronroadStyle.levelUp)
                Text("Staggered")
                    .font(IronroadStyle.gameFont(size: 12))
                    .foregroundStyle(IronroadStyle.cream)
            case .unknown:
                Text("?")
                    .font(IronroadStyle.gameFont(size: 30))
                    .foregroundStyle(IronroadStyle.cream)
                Text("Unknown")
                    .font(IronroadStyle.gameFont(size: 12))
                    .foregroundStyle(IronroadStyle.muted)
            case .revealed(let move, let gloss, _):
                Label(move, systemImage: "bolt.fill")
                    .font(IronroadStyle.gameFont(size: 13))
                    .foregroundStyle(IronroadStyle.decayText)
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
        .accessibilityLabel(accessibilityLabel)
        .accessibilityIdentifier("phone.fight.intent")
    }

    private var tell: String? {
        switch panel {
        case .staggered: nil
        case .unknown(let tell): tell
        case .revealed(_, _, let tell): tell
        }
    }

    private var accessibilityLabel: String {
        switch panel {
        case .staggered: "Intent: staggered, it makes no move"
        case .unknown(let tell): "Intent unknown" + (tell.map { ". \($0)" } ?? "")
        case .revealed(let move, let gloss, let tell): "Intent: \(move). \(gloss)" + (tell.map { " \($0)" } ?? "")
        }
    }
}

#Preview("Intent") {
    VStack {
        FightIntentPanel(panel: .unknown(tell: "The Anvil rears up."))
        FightIntentPanel(panel: .revealed(move: "Hammerfall", gloss: "Big damage, unless blocked.", tell: "The Anvil rears up."))
        FightIntentPanel(panel: .staggered)
    }
    .padding()
    .background(IronroadStyle.background)
}
