import Foundation

/// What drinking an item from the bag does ("Mixing the whey and creatine" in
/// the approved armoury balance draft, "the next session doubled" in the
/// product pitch). Only the two creatine shakes and the Bonus XP Potion do
/// anything: a drink leaves one boost waiting, and the next newly scored
/// workout with any lifting XP spends it on all the lifting XP it earns. No
/// drink pauses or changes decay.
public enum ItemDrinking {
    /// The approved 110/100. It multiplies with worn gear and a bonus weekend.
    public static let boostMultiplier = 1.1
    /// The Bonus XP Potion's. It multiplies with everything a shake does but
    /// the comeback bonus: see `WorkoutDrinkPayload.isUsed`.
    public static let potionMultiplier = 2.0

    private static let multipliers: [ItemID: Double] = [
        "creatine_shake": boostMultiplier, "fortified_creatine_shake": boostMultiplier, "bonus_xp_potion": potionMultiplier
    ]

    /// What a drink multiplies the next lifting XP by; nil for an item that
    /// does nothing when drunk.
    public static func multiplier(for itemID: ItemID) -> Double? { multipliers[itemID] }

    /// "10% higher", or "doubled".
    private static func effect(of itemID: ItemID) -> String? {
        multiplier(for: itemID).map { $0 == 2 ? "doubled" : "\(Int((($0 - 1) * 100).rounded()))% higher" }
    }

    private static func promise(_ effect: String) -> String { "Your next lifting XP is \(effect)." }

    /// The line a player reads after a drink; nil for an item that does
    /// nothing when drunk. The plain shakes are among those: no effect is on
    /// record for them, so the server refuses one rather than waste it.
    ///
    /// Every line about the boost calls it lifting XP. Rowing and running pay
    /// muscles too, and the boost waits through both.
    public static func message(for itemID: ItemID) -> String? {
        guard let effect = effect(of: itemID), let name = ItemCatalog.item(itemID)?.name else { return nil }
        // "XP" stays in capitals mid-sentence.
        let words = name.split(separator: " ").map { $0 == $0.uppercased() ? String($0) : $0.lowercased() }
        return "You drink the \(words.joined(separator: " ")). \(promise(effect))"
    }

    /// The line a player reads when a second drink is refused, about the one
    /// that already waits. A newer server may have let something else wait.
    public static func alreadyWaitingMessage(for waiting: ItemID) -> String {
        "Your next lifting XP is already \(effect(of: waiting) ?? "higher"), so this one stays in your bag."
    }

    /// The line a player reads while a boost waits. Nil when none does, or when
    /// a newer server names a drink this build cannot speak for.
    public static func waitingMessage(for drinks: [ItemID]) -> String? {
        drinks.lazy.compactMap(effect).first.map(promise)
    }

    /// What the item's own page says before it is drunk; nil for an item that
    /// does nothing when drunk.
    public static func fact(for itemID: ItemID) -> String? {
        effect(of: itemID).map { "Drink it and your next lifting XP is \($0)." }
    }

    /// The app guide's paragraphs.
    public static let guide = [
        "Choose Drink on a creatine shake and your next lifting XP is \(effect(of: "creatine_shake")!). A Bonus XP Potion doubles it.",
        "The drink waits until that XP arrives, and only one can wait at a time. A potion also waits out a comeback bonus, so no XP is doubled twice."
    ]

    /// What the bag's menu calls it.
    public static let menuVerb = "Drink"
    /// The line a player reads when a drink's answer was lost.
    public static let unconfirmedMessage =
        "Couldn't confirm the drink. Trying again is safe: the same one is never drunk twice."
    /// The line a player reads when trying again finds the first try had worked.
    public static let landedMessage = "Your earlier drink had landed."
    /// What follows it when a workout has already used that drink.
    public static let spentMessage = "It has been used, and nothing was drunk this time."

    /// The Log's line for a drink a workout used: its name, and the factor that
    /// workout was paid. Nil for an item this build does not know.
    public static func usedLine(for drink: WorkoutDrinkPayload) -> (name: String, effect: String)? {
        guard let name = ItemCatalog.item(drink.itemID)?.name else { return nil }
        return (name, "\(DiaryFormat.ratio(drink.multiplier))× lifting XP")
    }

    /// Every line above, for the copy scan (`DisplayCopyRegistry`).
    static func sampleStrings() -> [String] {
        multipliers.sorted { $0.key.rawValue < $1.key.rawValue }.flatMap { item, multiplier in
            [fact(for: item), message(for: item), waitingMessage(for: [item]), alreadyWaitingMessage(for: item),
             usedLine(for: WorkoutDrinkPayload(itemID: item, multiplier: multiplier))?.effect].compactMap { $0 }
        } + guide + [menuVerb, unconfirmedMessage, landedMessage, spentMessage]
    }
}

/// A drink a workout used, and the factor its lifting XP was paid.
public struct WorkoutDrinkPayload: Codable, Equatable, Sendable {
    public let itemID: ItemID
    public let multiplier: Double
    public init(itemID: ItemID, multiplier: Double) {
        self.itemID = itemID; self.multiplier = multiplier
    }

    /// Whether a workout with lifting XP uses this drink up. No workout is
    /// doubled twice: a potion waits for one the comeback bonus is not already
    /// doubling. Both together on a bonus weekend with fresh legs would pay 6.6
    /// times, and decision 2 keeps weekends at 1.5 because skipping training to
    /// earn the comeback bonus pays at that figure.
    public func isUsed(withComeback comebackMultiplier: Double) -> Bool {
        multiplier < 2 || comebackMultiplier <= 1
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
