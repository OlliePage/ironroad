import Foundation

/// What drinking an item from the bag does ("Mixing the whey and creatine" in
/// the approved armoury balance draft). Only the two creatine shakes do
/// anything: a drink leaves one boost waiting, and the next newly scored
/// workout with any lifting XP spends it on all the lifting XP it earns. No
/// drink pauses or changes decay.
public enum ItemDrinking {
    /// The approved 110/100. It multiplies with worn gear and a bonus weekend.
    public static let boostMultiplier = 1.1
    private static let boostPercent = Int(((boostMultiplier - 1) * 100).rounded())

    private static let boostingItemIDs: Set<ItemID> = ["creatine_shake", "fortified_creatine_shake"]

    /// The line a player reads after a drink; nil for an item that does
    /// nothing when drunk. The plain shakes are among those: no effect is on
    /// record for them, so the server refuses one rather than waste it.
    ///
    /// Every line about the boost calls it lifting XP. Rowing and running pay
    /// muscles too, and the boost waits through both.
    public static func message(for itemID: ItemID) -> String? {
        guard boostingItemIDs.contains(itemID), let name = ItemCatalog.item(itemID)?.name else { return nil }
        return "You drink the \(name.lowercased()). Your next lifting XP is \(boostPercent)% higher."
    }

    /// The line a player reads when a second shake is refused.
    public static let alreadyWaitingMessage =
        "Your next lifting XP is already \(boostPercent)% higher, so this one stays in your bag."
}

public struct ItemDrinkRequest: Codable, Equatable, Sendable {
    public let requestID: String
    public let itemID: ItemID
    public init(requestID: String, itemID: ItemID) {
        self.requestID = requestID; self.itemID = itemID
    }
}

public struct ItemDrinkResponse: Codable, Equatable, Sendable {
    public let bag: BagPayload
    public let itemID: ItemID
    public let message: String
    public let duplicate: Bool
    public init(bag: BagPayload, itemID: ItemID, message: String, duplicate: Bool) {
        self.bag = bag; self.itemID = itemID; self.message = message; self.duplicate = duplicate
    }
}
