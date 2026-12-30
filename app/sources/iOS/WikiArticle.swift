import IronroadCore
import SwiftUI

/// The guide's words, in the order they are read. The iPhone sets them in one
/// column and the iPad in two, so neither can say something the other does not.
enum WikiArticle {
    enum Kind {
        case text
        /// One line an outfit, which a wide page sets as a table.
        case outfits
        case recipes
        case drinks
        /// One line a level of Energy, which a wide page sets as a table.
        case energyTiers
    }

    struct Section: Identifiable {
        var heading: String?
        var paragraphs: [String]
        var kind = Kind.text
        var identifier: String?
        var id: String { heading ?? paragraphs.first ?? "" }
    }

    static let guideTitle = "A guide to Ironroad"

    // MARK: Power & total level

    static let totalLevel = "Total level"
    static let powerLevel = "Power level"
    static let powerIsMadeOf = "Power combines your primary and ancillary skills. Primary skills contribute 70%; ancillary skills contribute 30%. Every skill counts, including skills still at level 1. Total level adds all fifteen levels together."
    static let howPowerIsCalculated = "How your Power is calculated"
    static let howGroupsCombine = "Average the levels within each group. Multiply the primary average by 70% and the ancillary average by 30%, add them, then round once to the nearest whole number. Each primary skill has about 2.67 times the influence of an ancillary skill. If every skill is level 40, Power is 40."
    static let whatPowerIsFor = "Power ranges from 1 to 99. It describes your skill progression; it does not change the XP you earn or your combat stats."
    static let highest = "Power level 99"
    static let highestReached = "You have reached the highest Power level."

    static func title(of group: Skill.PowerGroup) -> String { "\(group.displayName) · \(group.sharePercent)%" }
    static func reach(_ level: Int) -> String { "Reach Power level \(level)" }
    static func routes(isEmpty: Bool) -> String {
        isEmpty
            ? "No single skill can reach the next Power level alone. Keep building several skills together."
            : "These are all the single-skill routes to your next level. Home and the compact guide suggest the three needing the least experience. Smaller gains across several skills also combine; a skill already at 99 still contributes, but cannot gain more levels."
    }

    static func guide(from snapshots: [SkillSnapshot]) -> FitnessLevelGuide {
        FitnessLevelGuide(
            levelsBySkill: Dictionary(uniqueKeysWithValues: snapshots.map { ($0.skill, $0.level) }),
            totalXPBySkill: Dictionary(uniqueKeysWithValues: snapshots.map { ($0.skill, $0.totalXP) }))
    }

    // MARK: Energy

    struct EnergyTier: Identifiable {
        let range: String
        let name: String
        let share: String
        var id: String { range }
    }

    static let energyTiers = [
        EnergyTier(range: "100", name: "Fresh legs", share: "110% of normal XP"),
        EnergyTier(range: "30–99", name: "Normal", share: "100% of normal XP"),
        EnergyTier(range: "10–29", name: "Low Energy", share: "75% of normal XP"),
        EnergyTier(range: "0–9", name: "Exhausted", share: "25% of normal XP")
    ]

    // MARK: Equipment

    static func words(for recipe: ItemRecipe) -> String {
        recipe.inputs.map { ItemCatalog.name(of: $0.itemID) }.joined(separator: " + ")
            + " → " + ItemCatalog.name(of: recipe.outputID)
    }

    // MARK: Every topic but Power, which is built from the player's own levels

    static func sections(of topic: PhoneWikiTopic, showsOutfits: Bool, showsMixing: Bool) -> [Section] {
        switch topic {
        case .fitness: []
        case .skills: [
            Section(paragraphs: [
                "Training earns XP in the skills used by that workout. Open a skill to see the workouts behind its progress and the XP needed for its next level."
            ]),
            Section(heading: "Levels 1–99", paragraphs: [
                "Each new level needs more XP than the last. Total level is the sum of all fifteen skill levels, up to 1,485. Corrections to a workout can also correct its XP."
            ])
        ]
        case .kinetics: [
            Section(paragraphs: [
                "Every 4,000 eligible workout XP forges one Kinetic. Your skill XP stays with your skills, and unfinished forge progress carries into the next workout."
            ]),
            Section(heading: "Kinetics and pouches", paragraphs: [
                "Your Kinetics share one inventory slot. Small balances show a few coins; above 15 they become a light pouch. At 60 the pouch is full, and at 250 it overflows. Drag that slot to arrange your inventory."
            ])
        ]
        case .energy: [
            Section(paragraphs: [
                "Energy runs up to 100 and represents your recovery reserves in Ironroad. Workouts use Energy; time and recorded sleep help restore it. After several long days without rest it can go below zero, down to -25, and rest brings it back. It is a game resource, separate from health and Kinetics."
            ]),
            Section(heading: "How Energy changes workout XP", paragraphs: [
                "Your Energy at the start of a workout sets its XP multiplier. The workout then uses Energy, so the cost of that session does not lower its own starting tier."
            ]),
            Section(paragraphs: [energyTiers.map { "\($0.range) · \($0.name): \($0.share)" }.joined(separator: "\n")],
                    kind: .energyTiers),
            Section(paragraphs: [
                "For example, 1,000 XP before the Energy multiplier becomes 1,100 with Fresh legs, 1,000 at Normal, 750 at Low Energy or 250 at Exhausted. Even at zero Energy, a workout can still earn XP."
            ]),
            Section(heading: "Restoring your Energy", paragraphs: [
                "Energy recovers by one point every three hours, up to 100. When you share sleep through Apple Health, recorded sleep restores more. With Sleep switched off in Settings, or when no sleep has been recorded for about 36 hours, Iron Road counts a standard 8-hour night (+24) each morning instead. Sleep restores Energy; it does not award skill XP.",
                "Longer workouts use more Energy. A workout costs between 8 and 35 points, set by how long it lasts, so a hard day on one muscle group does not hold back training a different one the next day. Below zero counts as Exhausted. Tap the Energy card to see your balance and recovery history. The card shows your reserves now; an earlier workout uses the balance at its own start."
            ]),
            Section(heading: "XP straight away", paragraphs: [
                "When a workout arrives, Ironroad uses the latest Energy information it has to award XP straight away. If it cannot estimate your starting Energy, it awards normal XP provisionally, ready for a later check. If it was counting sleep from Apple Health when you last opened Ironroad on an iPhone or iPad, that includes any workout that starts more than three days later."
            ]),
            Section(heading: "Why XP can change later", paragraphs: [
                "Sleep or workout information can arrive late. An Energy check can then correct the balance you had when you started and adjust the XP up or down. Look for Energy checks in your training history to see those changes.",
                "A downward Energy correction can reduce progress towards your next level, but it protects the skill levels you have already reached. This protection applies to Energy checks; it does not prevent every other kind of XP change."
            ])
        ]
        case .movement: [
            Section(paragraphs: [
                "Move Points are the resource for travelling through the world. They are separate from the Kinetics in your inventory."
            ]),
            Section(heading: "The road ahead", paragraphs: [
                "The map is currently locked. Its dimmed tab means world travel is not yet available."
            ])
        ]
        case .equipment: [
            Section(paragraphs: [
                "Inventory holds the items you carry. Equipped items move out of your inventory and appear in Equipment, where you can inspect their active bonuses."
            ]),
            Section(heading: "Arrange your inventory", paragraphs: [
                "Drag an item to an empty slot to move it. Drop it on another item to swap positions. Your arrangement is saved."
            ])
        ] + (showsOutfits ? [
            Section(heading: "Lifting outfits", paragraphs: OutfitCopy.guide(), kind: .outfits,
                    identifier: "phone.wiki.outfits"),
            Section(heading: "Prayer and Endurance gear", paragraphs: SkillGearCopy.guide(), identifier: "phone.wiki.skill-gear")
        ] : []) + (showsMixing ? [
            Section(heading: "Mixing", paragraphs: [
                "Choose Use on an ingredient, then tap another item in your inventory. Each recipe uses one of each ingredient. Mixing gives no XP or Kinetics, and shakes never pause atrophy."
            ]),
            Section(paragraphs: ItemRecipeBook.builtIn.recipes.map(words), kind: .recipes,
                    identifier: "phone.wiki.mixing.recipes"),
            Section(heading: "Drinks", paragraphs: ItemDrinking.guide, kind: .drinks, identifier: "phone.wiki.drinks")
        ] : [])
        }
    }
}
