import SwiftUI

/// The parchment strip under the stage: one sentence, the latest.
struct FightTellLine: View {
    let text: String

    var body: some View {
        Text(text.isEmpty ? " " : text)
            .font(.system(size: 14, design: .serif))
            .italic()
            .foregroundStyle(IronroadStyle.darkLabel)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(IronroadStyle.cream)
            .overlay(Rectangle().stroke(IronroadStyle.phoneBevelDark, lineWidth: 1.5))
            .accessibilityLabel(text.isEmpty ? "Your turn" : text)
            .accessibilityIdentifier("phone.fight.tell")
    }
}
