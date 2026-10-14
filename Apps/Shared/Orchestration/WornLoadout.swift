import IronroadCore

/// Everything the traveller has on, drawn from the two places the phone learns
/// it: the Barbell's own equipment record and the bag's worn list.
struct WornLoadout: Equatable {
    enum Occupant: Equatable {
        case barbell(OwnedEquipmentItemPayload)
        case bagItem(ItemID)
    }

    let bySlot: [WornSlot: Occupant]

    /// The bag's worn weapon wins over the Barbell record if both claim the slot: the server
    /// clears the Barbell when a bag weapon goes on, and a stale equipment read must not resurrect it.
    init(equipment: EquipmentStatePayload?, bagWorn: [WornSlot: ItemID]) {
        var bySlot: [WornSlot: Occupant] = [:]
        if let barbell = equipment?.equippedItem(in: .weapon) { bySlot[.weapon] = .barbell(barbell) }
        for (slot, itemID) in bagWorn { bySlot[slot] = .bagItem(itemID) }
        self.bySlot = bySlot
    }

    var totalDefence: Int {
        bySlot.values.reduce(0) { total, occupant in
            guard case .bagItem(let itemID) = occupant else { return total }
            return total + (ItemCatalog.item(itemID)?.defence ?? 0)
        }
    }

    /// The name shown on the blocked shield slot.
    var twoHandedWeaponName: String? {
        switch bySlot[.weapon] {
        case .barbell(let owned)?:
            ItemCatalog.isTwoHanded(ItemID(rawValue: owned.item.id.rawValue)) ? owned.item.name : nil
        case .bagItem(let itemID)?:
            ItemCatalog.isTwoHanded(itemID) ? ItemCatalog.item(itemID)?.name : nil
        case nil:
            nil
        }
    }
}
