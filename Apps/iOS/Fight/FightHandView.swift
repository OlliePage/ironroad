import IronroadCore
import SwiftUI

/// The fixed hand, one row, scrolling sideways only if it must.
struct FightHandView: View {
    let entries: [FightSession.HandEntry]
    let play: (CardID) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(entries) { entry in
                    FightCardView(entry: entry) { play(entry.card.id) }
                }
            }
            .padding(.horizontal, 4)
        }
        .scrollIndicators(.hidden)
        .frame(height: 150)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Your hand")
        .accessibilityIdentifier("phone.fight.hand")
    }
}
