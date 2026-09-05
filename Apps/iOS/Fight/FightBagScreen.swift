import IronroadCore
import SwiftUI

/// The Bag tile's panel during a fight: food and potions as cards; a tap
/// plays one and closes the bag.
struct FightBagScreen: View {
    @ObservedObject var coordinator: PhoneFightCoordinator
    let onPlayed: () -> Void

    var body: some View {
        ZStack {
            IronroadStyle.background.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 12) {
                Text("BAG")
                    .font(IronroadStyle.gameFont(size: 18))
                    .tracking(1)
                    .foregroundStyle(IronroadStyle.levelUp)
                if let session = coordinator.session, !session.bagCards.isEmpty {
                    Text("Food and potions. A play takes one and ends nothing.")
                        .font(.system(size: 12))
                        .foregroundStyle(IronroadStyle.muted)
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(session.bagCards) { entry in
                                FightCardView(entry: entry) {
                                    coordinator.play(entry.card.id)
                                    onPlayed()
                                }
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                } else {
                    Text("Nothing to eat or drink.")
                        .font(.system(size: 13))
                        .foregroundStyle(IronroadStyle.muted)
                }
                Spacer()
            }
            .padding(14)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("phone.fight.bag")
    }
}
