import IronroadCore

/// Canonical bag stacks have their own identity namespace beside equipment.
/// A repeated item ID is invalid, rather than accidentally doubling its count.
public enum BagInventoryProjection {
    public struct Row: Sendable, Equatable, Identifiable {
        public let stack: ItemStack
        public var id: String { "bag:\(stack.itemID.rawValue)" }
    }
    public struct InvalidPayload: Error, Sendable {}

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
            guard let quantity = available[stack.itemID], quantity > 0 else { return nil }
            return Row(stack: .init(itemID: stack.itemID, quantity: quantity))
        }.sorted { $0.id < $1.id }
    }
}
