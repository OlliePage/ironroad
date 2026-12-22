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
    private static let boostPromise = "Your next lifting XP is \(boostPercent)% higher."

    private static let boostingItemIDs: Set<ItemID> = ["creatine_shake", "fortified_creatine_shake"]

    /// The line a player reads after a drink; nil for an item that does
    /// nothing when drunk. The plain shakes are among those: no effect is on
    /// record for them, so the server refuses one rather than waste it.
    ///
    /// Every line about the boost calls it lifting XP. Rowing and running pay
    /// muscles too, and the boost waits through both.
    public static func message(for itemID: ItemID) -> String? {
        guard boostingItemIDs.contains(itemID), let name = ItemCatalog.item(itemID)?.name else { return nil }
        return "You drink the \(name.lowercased()). \(boostPromise)"
    }

    /// The line a player reads when a second shake is refused.
    public static let alreadyWaitingMessage =
        "Your next lifting XP is already \(boostPercent)% higher, so this one stays in your bag."

    /// The line a player reads while a boost waits. Nil when none does, or when
    /// a newer server names a drink this build cannot speak for.
    public static func waitingMessage(for drinks: [ItemID]) -> String? {
        drinks.contains(where: boostingItemIDs.contains) ? boostPromise : nil
    }

    /// What the bag's menu calls it.
    public static let menuVerb = "Drink"
    /// The line a player reads when a drink's answer was lost.
    public static let unconfirmedMessage =
        "Couldn't confirm the drink. Trying again is safe: the same one is never drunk twice."
    /// The line a player reads when trying again finds the first try had worked.
    public static let landedMessage = "Your earlier drink had landed."
    /// What follows it when a workout has already used that drink.
    public static let spentMessage = "It has been used, and nothing was drunk this time."

    /// Whether a line a player has been shown says a boost is waiting.
    public static func promisesBoost(_ line: String) -> Bool {
        line.contains(boostPromise) || line == alreadyWaitingMessage
    }

    /// The Log's line for a drink a workout used: its name, and the factor that
    /// workout was paid. Nil for an item this build does not know.
    public static func usedLine(for drink: WorkoutDrinkPayload) -> (name: String, effect: String)? {
        guard let name = ItemCatalog.item(drink.itemID)?.name else { return nil }
        return (name, "\(DiaryFormat.ratio(drink.multiplier))× lifting XP")
    }

    /// Every line above, for the copy scan (`DisplayCopyRegistry`).
    static func sampleStrings() -> [String] {
        let drinks = ItemCatalog.all.map(\.id).filter(boostingItemIDs.contains)
        return drinks.compactMap(message)
            + drinks.compactMap { usedLine(for: WorkoutDrinkPayload(itemID: $0, multiplier: boostMultiplier))?.effect }
            + [boostPromise, alreadyWaitingMessage, menuVerb, unconfirmedMessage, landedMessage, spentMessage]
    }
}

/// A drink a workout used, and the factor its lifting XP was paid.
public struct WorkoutDrinkPayload: Codable, Equatable, Sendable {
    public let itemID: ItemID
    public let multiplier: Double
    public init(itemID: ItemID, multiplier: Double) {
        self.itemID = itemID; self.multiplier = multiplier
    }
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
