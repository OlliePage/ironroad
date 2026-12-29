import IronroadCore

/// Everything the traveller has on, drawn from the two places the phone learns
/// it: the Barbell's own equipment record and the bag's worn list.
struct WornLoadout: Equatable {
    enum Occupant: Equatable {
        case barbell(OwnedEquipmentItemPayload)
        case bagItem(ItemID)

        var itemID: ItemID {
            switch self {
            case .barbell(let owned): ItemID(rawValue: owned.item.id.rawValue)
            case .bagItem(let itemID): itemID
            }
        }
    }

    let bySlot: [WornSlot: Occupant]
    /// `BagPayload.liftingXPMultiplier`.
    private let liftingXPMultiplier: Double?
    /// `BagPayload.skillGear`.
    private let skillGear: [SkillGearBoost]?

    /// The bag's worn weapon wins over the Barbell record if both claim the slot: the server
    /// clears the Barbell when a bag weapon goes on, and a stale equipment read must not resurrect it.
    init(equipment: EquipmentStatePayload?, bagWorn: [WornSlot: ItemID], liftingXPMultiplier: Double? = nil,
         skillGear: [SkillGearBoost]? = nil) {
        var bySlot: [WornSlot: Occupant] = [:]
        if let barbell = equipment?.equippedItem(in: .weapon) { bySlot[.weapon] = .barbell(barbell) }
        for (slot, itemID) in bagWorn { bySlot[slot] = .bagItem(itemID) }
        // Putting a shield on takes a two-handed weapon off server-side, so a two-handed Barbell
        // record beside a worn bag shield is the stale one, as with a bag weapon above.
        if bagWorn[.shield] != nil, case .barbell(let owned)? = bySlot[.weapon],
           ItemCatalog.isTwoHanded(ItemID(rawValue: owned.item.id.rawValue)) {
            bySlot[.weapon] = nil
        }
        self.bySlot = bySlot
        self.liftingXPMultiplier = liftingXPMultiplier
        self.skillGear = skillGear
    }

    var totalDefence: Int {
        bySlot.values.reduce(0) { total, occupant in
            guard case .bagItem(let itemID) = occupant else { return total }
            return total + (ItemCatalog.item(itemID)?.defence ?? 0)
        }
    }

    /// Use the resolved loadout so stale equipment hidden by worn bag kit
    /// contributes no advertised XP effect.
    var xpBoostRows: [EquipmentBoostSummary.Row] {
        EquipmentBoostSummary.rows(equippedItems: bySlot.values.compactMap { occupant in
            guard case .barbell(let owned) = occupant else { return nil }
            return owned.item
        }, liftingXPMultiplier: liftingXPMultiplier, skillGear: skillGear, barbell: countedBarbell)
    }

    /// The bag's own barbell in the hand. A server that counts outfits counts
    /// it too, and lets nobody hold one their best level does not allow.
    private var countedBarbell: ItemID? {
        guard liftingXPMultiplier != nil, case .bagItem(let itemID)? = bySlot[.weapon] else { return nil }
        return itemID
    }

    /// The XP boosts follow what is drawn in the hand, so a Barbell record hidden as stale earns none.
    var wieldsIronboundBarbell: Bool {
        guard case .barbell(let owned)? = bySlot[.weapon] else { return false }
        return owned.item.id == .ironboundBarbell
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
