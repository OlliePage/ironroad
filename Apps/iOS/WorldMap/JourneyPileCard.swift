import IronroadCore
import SwiftUI

/// The plate over the road while something of the traveller's lies on it.
struct JourneyPilePlate: View {
    let pile: JourneyPile
    let place: String
    let open: () -> Void

    var body: some View {
        VStack {
            Button(action: open) {
                HStack(spacing: 10) {
                    if let first = pile.items.first {
                        ItemArtwork(itemID: first.itemID, fit: .slot).frame(width: 32, height: 32)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        IronroadStyle.wordsText(JourneyPileCopy.title, size: 16)
                            .foregroundStyle(IronroadStyle.levelUp)
                        IronroadStyle.wordsText("\(place) · \(JourneyPileCopy.distance(pile))", size: 14)
                            .foregroundStyle(IronroadStyle.cream)
                    }
                    .lineLimit(1)
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 48)
                .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 6, seed: 7_970)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("phone.journey.pile")
            Spacer()
        }
        .padding(.top, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// What lies there, how far on it is, and when the road takes the next thing.
struct JourneyPileCard: View {
    let pile: JourneyPile
    let place: String
    /// What beating the region's boss would do to it.
    let warning: String?
    let failure: String?
    let isWorking: Bool
    let pickUp: () -> Void
    let leave: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            IronroadStyle.wordsText(JourneyPileCopy.title, size: IronroadStyle.TypeStyle.title.size)
                .foregroundStyle(IronroadStyle.levelUp)
            words(JourneyPileCopy.place(pile, name: place), IronroadStyle.cream)
            VStack(spacing: 6) {
                ForEach(pile.items, id: \.itemID) { stack in
                    HStack(spacing: 10) {
                        ItemArtwork(itemID: stack.itemID, fit: .slot).frame(width: 32, height: 32)
                        IronroadStyle.wordsText(ItemCatalog.name(of: stack.itemID), size: 15)
                            .foregroundStyle(IronroadStyle.cream)
                        Spacer(minLength: 8)
                        IronroadStyle.numberText("×\(stack.quantity)", size: 15)
                            .foregroundStyle(IronroadStyle.levelUp)
                    }
                }
            }
            words(JourneyPileCopy.nextLoss(pile, now: Date()), IronroadStyle.muted)
            if let warning { words(warning, IronroadStyle.muted) }
            if let failure { words(failure, IronroadStyle.decayText) }
            HStack(spacing: 8) {
                button(pile.isInReach ? JourneyPileCopy.leave : JourneyPileCopy.close, id: "leave", prominent: false, action: leave)
                if pile.isInReach {
                    button(JourneyPileCopy.pickUp, id: "pick-up", prominent: true, action: pickUp)
                }
            }
            .disabled(isWorking)
            .opacity(isWorking ? 0.5 : 1)
        }
        .padding(14)
        .frame(maxWidth: 320)
        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 6, seed: 7_971, shadow: true)
        .containerIdentifier("phone.journey.pile.card")
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func words(_ line: String, _ colour: Color) -> some View {
        IronroadStyle.wordsText(line, size: 14)
            .foregroundStyle(colour)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func button(_ title: String, id: String, prominent: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            IronroadStyle.wordsText(title.uppercased(), size: 15)
                .lineLimit(1)
                .foregroundStyle(prominent ? IronroadStyle.levelUp : IronroadStyle.cream)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .skillTileSurface(
                    colour: prominent ? IronroadStyle.phoneSelectedTile : IronroadStyle.frame,
                    seed: prominent ? 7_972 : 7_973, cornerCut: 7
                )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("phone.journey.pile.\(id)")
    }
}
