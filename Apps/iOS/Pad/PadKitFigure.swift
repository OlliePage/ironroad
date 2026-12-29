import IronroadCore
import SwiftUI

/// The worn figure: what it adds, then its eleven places. A piece opens beside
/// it on a tap, and one carried here from the bag shows where it will go.
struct PadKitFigure<Drag: Gesture>: View {
    let bag: InventoryBag
    let layout: KitPageLayout
    let lift: PadKitLift?
    let choose: (WornSlot) -> Void
    let drag: (WornSlot, String) -> Drag

    var body: some View {
        let loadout = bag.loadout
        let inset: CGFloat = layout.isThreeAcross ? 0 : 14
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 10) {
                    PhoneEquipmentBonusSummary(boostRows: loadout.xpBoostRows, totalDefence: loadout.totalDefence,
                                               rowSize: PadPanes.Size.caption, countSize: 14)
                    GeometryReader { space in
                        lattice(loadout, in: space.size)
                            .position(x: space.size.width / 2, y: space.size.height / 2)
                    }
                    .frame(minHeight: KitPageLayout.smallestLattice)
                    if let message = bag.viewModel.errorMessage, !SkillsAPIError.isNotConfiguredMessage(message) {
                        Text(message)
                            .font(IronroadStyle.gameFont(size: PadPanes.Size.small))
                            .foregroundStyle(IronroadStyle.decayText)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(inset)
                .frame(minHeight: proxy.size.height)
            }
            .contentMargins(.bottom, 0, for: .scrollContent)
            .scrollIndicators(.hidden)
            .refreshable { await bag.onRefresh() }
        }
        .containerIdentifier("phone.equipment.screen")
        .placed(layout.figure)
    }

    private func lattice(_ loadout: WornLoadout, in room: CGSize) -> some View {
        let lattice = KitPageLayout.lattice(in: room)
        return ZStack {
            EquipmentRailLayer(segments: PhoneWornSlot.railSegments)
            ForEach(PhoneWornSlot.allCases) { slot in
                socket(slot, loadout: loadout, side: lattice.socket)
                    .frame(width: lattice.socket, height: lattice.socket)
                    .position(x: lattice.size.width * slot.position.x, y: lattice.size.height * slot.position.y)
            }
        }
        .frame(width: lattice.size.width, height: lattice.size.height)
        // The grey pictures come in three sizes. This asks for the one that
        // fills its socket pixel for pixel on an iPad.
        .environment(\.displayScale, lattice.socket > 70 ? 3 : 2)
    }

    @ViewBuilder
    private func socket(_ slot: PhoneWornSlot, loadout: WornLoadout, side: CGFloat) -> some View {
        let core = slot.core
        let pending = core.flatMap { core in bag.place.pending.flatMap { $0.slot == core ? $0 : nil } }
        let occupant = pending.flatMap { occupant(named: $0.id) } ?? core.flatMap { loadout.bySlot[$0] }
        let isAway = core.map { lift?.origin == .worn($0) } ?? false
        let isLit = core != nil && core == landingSlot
        let card = PhoneWornSlotCard(
            slot: slot, occupant: occupant,
            blockedByWeaponName: slot == .shield ? PhoneShieldSlotBlock.blockingWeaponName(loadout: loadout) : nil,
            left: occupant.flatMap { GearWear.left($0.itemID, in: bag.gear) },
            pieceInset: side > 70 ? 8 : 6, emptyInset: side > 70 ? 5 : 8,
            pieceOpacity: isAway ? 0.2 : pending == nil ? 1 : 0.45,
            onTakeOff: { _ in if let core { choose(core) } }
        )
        .overlay {
            if isLit {
                RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(IronroadStyle.figure, lineWidth: 2)
                    .padding(-4)
                    .shadow(color: IronroadStyle.figure.opacity(0.5), radius: 7)
                    .allowsHitTesting(false)
            } else if let core, bag.place.choice == .worn(core), !bag.place.showsOverflow, !bag.place.showsLampRecovery {
                RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(PadPanes.outline, lineWidth: PadPanes.outlineWidth)
                    .padding(-4)
                    .allowsHitTesting(false)
            }
        }
        .background {
            GeometryReader { proxy in
                Color.clear.preference(key: PadKitSocketFrames.self,
                                       value: core.map { [$0: proxy.frame(in: .named(PadKitPage.space))] } ?? [:])
            }
        }
        if let core, let id = bag.wornID(in: core), pending == nil {
            card.padHover(cornerRadius: 9).highPriorityGesture(drag(core, id))
        } else {
            card
        }
    }

    /// The one place the piece in the player's hand goes. It lights as soon as
    /// the piece is lifted, and stays dark for one that cannot be worn.
    private var landingSlot: WornSlot? {
        guard let lift, case .bag = lift.origin, !lift.isGoingBack, !bag.isChangingKit else { return nil }
        return bag.slotToWear(lift.id)
    }

    private func occupant(named id: String) -> WornLoadout.Occupant? {
        if id.hasPrefix("bag:") { return .bagItem(ItemID(rawValue: String(id.dropFirst(4)))) }
        return bag.viewModel.item(copyID: id).map(WornLoadout.Occupant.barbell)
    }
}
