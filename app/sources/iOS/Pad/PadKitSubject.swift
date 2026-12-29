import IronroadCore
import SwiftUI

/// Something the item pane offers to do. The words and rules are the ones the bag's own menu has.
struct PadKitVerb {
    let title: String
    let isEnabled: Bool
    let identifier: String
    let act: @MainActor () -> Void
}

/// What stands in the item pane.
@MainActor
enum PadKitSubject {
    case nothing
    case stack(ItemStack, worn: WornSlot?)
    case equipment(OwnedEquipmentItemPayload, worn: WornSlot?)
    case clue(ClueScrollBag.Entry)
    case moreItems
    case lampCheck

    init(bag: InventoryBag, lampSpends: PhoneLampSpendBook) {
        let place = bag.place
        if place.showsLampRecovery { self = .lampCheck }
        else if place.showsOverflow { self = place.overflowChoice.flatMap { Self.held($0, in: bag) } ?? .moreItems }
        else {
            switch place.choice {
            case .held(let id): self = Self.held(id, in: bag) ?? .nothing
            case .worn(let slot): self = Self.worn(slot, in: bag) ?? .nothing
            case nil: self = .nothing
            }
        }
    }

    private static func held(_ id: String, in bag: InventoryBag) -> PadKitSubject? {
        if let item = bag.equipment(id) { return .equipment(item, worn: nil) }
        if let stack = bag.stack(id) { return .stack(stack, worn: nil) }
        if let clue = bag.clue(id) { return .clue(clue) }
        return nil
    }

    private static func worn(_ slot: WornSlot, in bag: InventoryBag) -> PadKitSubject? {
        switch bag.loadout.bySlot[slot] {
        case .barbell(let item): .equipment(item, worn: slot)
        case .bagItem(let itemID): .stack(ItemStack(itemID: itemID, quantity: 1), worn: slot)
        case nil: nil
        }
    }

    /// The menu's verbs, in its order. Examine is left out because the pane is
    /// what Examine shows, and Cancel because nothing is open to cancel.
    func verbs(_ bag: InventoryBag) -> [PadKitVerb] {
        let id: String
        switch self {
        case .stack(let stack, nil): id = "bag:\(stack.itemID.rawValue)"
        case .equipment(let item, nil): id = item.id
        case .stack(_, let slot?), .equipment(_, let slot?):
            return [PadKitVerb(title: "Remove", isEnabled: !bag.isChangingKit, identifier: "pad.kit.verb.remove") {
                bag.takeOff(slot)
            }] + [repair(bag)].compactMap { $0 }
        case .lampCheck: return [Self.lampVerb(bag)].compactMap { $0 }
        case .nothing, .clue, .moreItems: return []
        }
        let verbs = (bag.menuContent(for: id)?.rows ?? []).filter { ![.examine, .cancel, .repair].contains($0.action) }.map { row in
            PadKitVerb(title: row.verb, isEnabled: row.isEnabled, identifier: "pad.kit.verb.\(row.action)") {
                // A piece put on from the list is worn, not one of the more items.
                if row.action == .wear || row.action == .equip || row.action == .rub, bag.place.showsOverflow {
                    bag.place.showsOverflow = false
                    bag.place.choose(.held(id))
                }
                switch row.action {
                case .wear, .equip: bag.wear(id, swapping: true)
                default: bag.perform(row.action, on: id) { _ in }
                }
            }
        }
        // First for a broken piece, which can do nothing else, and after Wear for the rest.
        guard let repair = repair(bag) else { return verbs }
        let isBroken = bag.gearLeft(id) == 0
        return isBroken ? [repair] + verbs : Array(verbs.prefix(1)) + [repair] + verbs.dropFirst()
    }

    /// The piece itself, for one that can wear out.
    var itemID: ItemID? {
        switch self {
        case .stack(let stack, _): stack.itemID
        case .equipment(let item, _): item.kindID
        case .nothing, .clue, .moreItems, .lampCheck: nil
        }
    }

    private func repair(_ bag: InventoryBag) -> PadKitVerb? { itemID.flatMap(bag.repairVerb) }

    private static func lampVerb(_ bag: InventoryBag) -> PadKitVerb? {
        let book = bag.lampSpends
        if book.isStorageBlocked {
            return PadKitVerb(title: PhoneLampRecoveryPanel.reload, isEnabled: true, identifier: "phone.lamp.recovery.reload") {
                book.reload()
            }
        }
        guard book.pendingRequest != nil else { return nil }
        return PadKitVerb(title: PhoneLampRecoveryPanel.check, isEnabled: !book.isSpending,
                          identifier: "phone.lamp.recovery.retry") {
            Task { await book.retry(); await bag.onBagChanged() }
        }
    }
}

extension OwnedEquipmentItemPayload {
    /// What it is a copy of, as the bag counts things.
    var kindID: ItemID { ItemID(rawValue: item.id.rawValue) }
}
