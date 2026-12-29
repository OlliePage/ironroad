import IronroadCore
import SwiftUI

/// The plate over the road while the traveller stands at a campfire.
struct JourneyCampPlate: View {
    let name: String
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                Image(systemName: "flame.fill").font(.system(size: 22)).foregroundStyle(IronroadStyle.levelUp)
                    .frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 2) {
                    IronroadStyle.wordsText(name, size: 16).foregroundStyle(IronroadStyle.levelUp)
                    IronroadStyle.wordsText(JourneyCampCopy.open, size: 14).foregroundStyle(IronroadStyle.cream)
                }
                .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 48)
            .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 6, seed: 7_980)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("phone.journey.camp.open")
    }
}

/// The page at a campfire (`JourneyCamp`).
struct JourneyCampPage: View {
    @ObservedObject var bag: PhoneBagStore
    let leg: Int
    let state: JourneyStatePayload?
    let region: WorldMapRegion
    /// Pays the price shown; returns the sentence to show when it did not happen.
    let repair: @MainActor (ItemID, Int64) async -> String?
    let leave: () -> Void
    /// The piece whose repair is being answered, and what the last one came to.
    @State private var repairing: ItemID?
    @State private var said: (line: String, isRefusal: Bool)?

    private var camp: JourneyCamp {
        JourneyCamp(leg: leg, state: state, region: region, carried: bag.ready ? bag.items : nil, worn: bag.gear)
    }

    var body: some View {
        let camp = self.camp
        VStack(spacing: 12) {
            IronroadStyle.wordsText(camp.title, size: IronroadStyle.TypeStyle.title.size)
                .foregroundStyle(IronroadStyle.levelUp)
            // As tall as what it has to say, until the road's window is full.
            ViewThatFits(in: .vertical) {
                sections(camp)
                ScrollView { sections(camp) }.scrollIndicators(.hidden)
            }
            Button(action: leave) {
                IronroadStyle.wordsText(JourneyWalkCopy.carryOn.uppercased(), size: 15)
                    .foregroundStyle(IronroadStyle.levelUp)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .skillTileSurface(colour: IronroadStyle.phoneSelectedTile, seed: 7_982, cornerCut: 7)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("phone.journey.camp.carry-on")
        }
        .padding(14)
        .frame(maxWidth: 340)
        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 6, seed: 7_981, shadow: true)
        .containerIdentifier("phone.journey.camp")
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { await bag.refresh() }
    }

    private func sections(_ camp: JourneyCamp) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(camp.rest, id: \.self) { words($0) }
            heading(JourneyCampCopy.food)
            if let food = camp.food {
                words(JourneyCampCopy.carried(food), IronroadStyle.muted)
                ForEach(food) { food in
                    row(food.id) {
                        words(food.title, size: 16)
                        words(JourneyCampCopy.heals(food), IronroadStyle.levelUp, size: 15).fixedSize()
                    }
                }
            } else if bag.isLoading {
                ProgressView().tint(IronroadStyle.cream).frame(maxWidth: .infinity)
            } else {
                words(JourneyCampCopy.bagUnread, IronroadStyle.muted)
            }
            if camp.food != nil { gear(camp) }
        }
    }

    @ViewBuilder
    private func gear(_ camp: JourneyCamp) -> some View {
        heading(JourneyCampCopy.gear)
        // A piece that costs more than that says so itself.
        if camp.gear.allSatisfy(\.canAfford) {
            words(camp.kineticsThousandths.map(GearWearCopy.holding) ?? JourneyCampCopy.nothingWorn, IronroadStyle.muted)
        }
        if let said {
            words(said.line, said.isRefusal ? IronroadStyle.decayText : IronroadStyle.cream)
                .accessibilityIdentifier("phone.journey.camp.repair.said")
        }
        ForEach(camp.gear) { piece in
            row(piece.id, isBroken: piece.isBroken) {
                VStack(alignment: .leading, spacing: 6) {
                    words(piece.title, GearWear.isLow(piece.left) ? IronroadStyle.lagging : IronroadStyle.cream, size: 16)
                    if piece.isBroken { words(GearWearCopy.broken, IronroadStyle.muted, size: 14) }
                    if let short = piece.shortfall { words(short, IronroadStyle.decayText, size: 14) }
                    button(for: piece)
                }
            }
        }
    }

    private func button(for piece: JourneyCamp.Piece) -> some View {
        let isOn = piece.canAfford && repairing == nil && !bag.isUpdating
        return Button { pay(for: piece) } label: {
            Text(repairing == piece.id ? GearWearCopy.repairing : GearWearCopy.repair(for: piece.thousandths))
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .buttonStyle(CelebrationButtonStyle())
        .disabled(!isOn)
        .opacity(isOn ? 1 : 0.45)
        .accessibilityIdentifier("phone.journey.camp.repair.\(piece.id.rawValue)")
    }

    private func pay(for piece: JourneyCamp.Piece) {
        guard repairing == nil else { return }
        repairing = piece.id
        said = nil
        Task {
            let refusal = await repair(piece.id, piece.thousandths)
            repairing = nil
            if let refusal {
                said = (line: refusal, isRefusal: true)
            } else if bag.gear?.condition(of: piece.id) == nil {
                said = (line: JourneyCampCopy.repaired(piece), isRefusal: false)
            }
        }
    }

    private func heading(_ title: String) -> some View {
        IronroadStyle.wordsText(title, size: 18).foregroundStyle(IronroadStyle.levelUp).padding(.top, 4)
    }

    private func row(_ id: ItemID, isBroken: Bool = false, @ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 10) {
            ItemArtwork(itemID: id, fit: .slot).gearLeft(isBroken ? 0 : nil, size: 0).frame(width: 40, height: 40)
            content()
        }
        .padding(6)
        .modifier(PhonePanelCell())
        .containerIdentifier("phone.journey.camp.item.\(id.rawValue)")
    }

    private func words(_ line: String, _ colour: Color = IronroadStyle.cream, size: CGFloat = 15) -> some View {
        IronroadStyle.wordsText(line, size: size)
            .foregroundStyle(colour)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
