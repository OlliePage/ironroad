import IronroadCore

/// Canonical bag stacks have their own identity namespace beside equipment.
/// A repeated item ID is invalid, rather than accidentally doubling its count.
public enum BagInventoryProjection {
    /// Every canonical bag stack's slot id is this prefix plus its item id
    /// (`Row.id`), the same convention `ClueScrollBag.idPrefix` uses for its
    /// own bag-only entries. `WatchBagArt` reads both prefixes to tell a real
    /// stack apart from an ordinary owned-equipment copy id or the currency slot.
    public static let idPrefix = "bag:"

    public struct Row: Sendable, Equatable, Identifiable {
        public let stack: ItemStack
        public var id: String { Self.id(for: stack.itemID) }
        public static func id(for itemID: ItemID) -> String { BagInventoryProjection.idPrefix + itemID.rawValue }
    }
    public struct InvalidPayload: Error, Sendable {}

    /// The item id a bag slot's id names, or nil for an id outside this
    /// namespace (an owned-equipment copy id, the currency slot, a clue id).
    public static func stackItemID(fromBagID id: String) -> ItemID? {
        guard id.hasPrefix(idPrefix) else { return nil }
        return ItemID(rawValue: String(id.dropFirst(idPrefix.count)))
    }

    /// Whether `payload` changes what the next workout pays: what is worn, what
    /// the outfit multiplies lifting XP by, or which drink waits. The plan is
    /// priced with all three, so it is read again when one moves. The first
    /// bag changes nothing.
    public static func changesPay(from held: BagPayload?, to payload: BagPayload) -> Bool {
        guard let held else { return false }
        return held.wornBySlot != payload.wornBySlot || held.liftingXPMultiplier != payload.liftingXPMultiplier
            || held.waitingDrinks != payload.waitingDrinks
    }

    public static func rows(_ payload: BagPayload) throws -> [Row] {
        guard payload.coins >= 0, Set(payload.stacks.map(\.itemID)).count == payload.stacks.count,
              payload.stacks.allSatisfy({ !$0.itemID.rawValue.isEmpty && $0.quantity > 0 })
        else { throw InvalidPayload() }
        guard Set(payload.worn.map(\.slot)).count == payload.worn.count else { throw InvalidPayload() }
        var available = Dictionary(uniqueKeysWithValues: payload.stacks.map { ($0.itemID, $0.quantity) })
        for worn in payload.worn {
            let itemID = ItemID(rawValue: worn.itemID)
            guard let slot = WornSlot(rawValue: worn.slot), let count = available[itemID], count > 0,
                  ItemCatalog.item(itemID).map({ $0.slot == slot }) ?? true else { throw InvalidPayload() }
            available[itemID] = count - 1
        }
        return payload.stacks.compactMap { stack -> Row? in
            // Coins are retired (Ollie, 24 Sep): the Kinetics pouch is
            // already its own bag slot (`InventoryArrangement.currencyID`),
            // so a leftover "coins" stack — historical data from before the
            // migration reaches every environment — must never show up
            // beside it as a second, dead currency slot.
            guard stack.itemID != ItemCatalog.coins else { return nil }
            guard let quantity = available[stack.itemID], quantity > 0 else { return nil }
            return Row(stack: .init(itemID: stack.itemID, quantity: quantity))
        }.sorted { $0.id < $1.id }
    }
}

/// What a bag stack offers for its worn slot: every catalogue item with a
/// slot can be put on, so an owned item with a slot always has a way to be
/// worn. The server stays the authority on ownership, level and slot rules.
/// Taking a piece off is the Equipment screen's job; the bag never offers it.
public enum BagWearAction: Equatable, Sendable {
    case wear(WornSlot)

    /// Nil for an item with no worn slot (food, potions, lamps, fragments)
    /// or one this build's catalogue does not know. The bag grid only shows
    /// spare or unworn copies, so a spare of the piece already in the slot
    /// still reads "wear".
    public static func action(for itemID: ItemID) -> BagWearAction? {
        guard let slot = ItemCatalog.item(itemID)?.slot else { return nil }
        return .wear(slot)
    }

    /// "Wield" for a weapon, "Wear" for anything else with a slot, nil when
    /// the item has no slot.
    public static func verb(for itemID: ItemID) -> String? {
        guard let item = ItemCatalog.item(itemID), item.slot != nil else { return nil }
        return item.kind == .weapon ? "Wield" : "Wear"
    }
}
