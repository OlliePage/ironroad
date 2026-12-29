import Foundation

/// The three barbells above the Ironbound one. Each raises the XP of some
/// lifting skills in every barbell lift, for as long as it is in your hands.
///
/// The Ironbound keeps its own rule (`EquipmentCatalog`): its lifts are the ones
/// that work the chest first, and nothing here changes what it pays.
///
/// A workout keeps the boosts it arrived with, so new numbers here change new
/// workouts only and need no scoring version of their own.
public enum Barbells {
    struct Barbell: Sendable, Equatable {
        let itemID: ItemID
        let skills: [Skill]
        let percent: Int
    }

    static let all: [Barbell] = [
        Barbell(itemID: "blued_steel_barbell", skills: [.chest, .quads], percent: 10),
        Barbell(itemID: "star_iron_barbell", skills: [.chest, .quads, .back], percent: 20),
        Barbell(itemID: "lodestone_barbell", skills: Skill.lifting, percent: 35)
    ]

    public static let itemIDs = Set(all.map(\.itemID))

    /// Every barbell lift, whatever it works (`EquipmentExerciseTags`).
    public static let exerciseTag = "any_barbell"

    /// What a barbell raises, one entry a skill. Empty for anything else.
    public static func boosts(of itemID: ItemID) -> [EquipmentXPBoost] {
        guard let barbell = all.first(where: { $0.itemID == itemID }) else { return [] }
        return barbell.skills.map {
            EquipmentXPBoost(skill: $0, exerciseTag: exerciseTag, multiplierNumerator: 100 + barbell.percent, multiplierDenominator: 100)
        }
    }

    /// The one of these in the hand, while the player's best-ever level still
    /// allows it (EP13).
    public static func held(worn: [WornSlot: ItemID], levelsBySkill: [Skill: Int]) -> ItemID? {
        guard let held = worn[.weapon], itemIDs.contains(held), let item = ItemCatalog.item(held),
              ItemCatalog.canEquip(item, levelsBySkill: levelsBySkill) else { return nil }
        return held
    }

    public static func boosts(worn: [WornSlot: ItemID], levelsBySkill: [Skill: Int]) -> [EquipmentXPBoost] {
        held(worn: worn, levelsBySkill: levelsBySkill).map(boosts) ?? []
    }

    // MARK: What the app says

    /// "+10% Chest and Quads XP from barbell lifts". Nil for anything else.
    public static func fact(_ itemID: ItemID) -> String? {
        all.first { $0.itemID == itemID }.map { "+\($0.percent)% \(what($0)) XP from barbell lifts" }
    }

    /// While it is in the hand, on the Equipment screen.
    static func worn(_ itemID: ItemID) -> String? {
        all.first { $0.itemID == itemID }.map { "\(what($0)) +\($0.percent)% on barbell lifts" }
    }

    /// On a skill's own page. Nil for a skill it does nothing for.
    static func skillEffect(_ itemID: ItemID, on skill: Skill) -> String? {
        all.first { $0.itemID == itemID && $0.skills.contains(skill) }
            .map { "+\($0.percent)% \(skill.displayName) XP from barbell lifts" }
    }

    private static func what(_ barbell: Barbell) -> String {
        let names = barbell.skills.map(\.displayName)
        guard names.count > 1, let last = names.last, names.count < Skill.lifting.count else {
            return names.count == 1 ? names[0] : "Every lifting skill"
        }
        return names.dropLast().joined(separator: ", ") + " and " + last
    }
}
