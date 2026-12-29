import SwiftUI

/// What the opponent is about to do, small enough to stand beside it: the line
/// under the stage has the rest. `FightCopy.intentText` owns every word and
/// symbol, so the no-number rule is tested where they are made.
struct FightIntentPanel: View {
    let panel: FightSession.IntentPanel

    var body: some View {
        let text = FightCopy.intentText(for: panel)
        VStack(spacing: 3) {
            Image(systemName: text.symbol)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(panel == .staggered ? IronroadStyle.levelUp : IronroadStyle.decayText)
            Text(text.plaque)
                .font(IronroadStyle.gameFont(size: 11))
                .foregroundStyle(IronroadStyle.cream)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .padding(5)
        .frame(width: 74)
        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 4, seed: 7_300)
        .allowsHitTesting(false)
        .containerIdentifier("phone.fight.intent")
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
