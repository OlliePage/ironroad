import Foundation

/// The approved icon pilot's gameplay rarity. This is separate from the
/// older XP-boost equipment catalogue and its barbell drop.
public enum EquipmentPilotRarity: String, Codable, Sendable {
    case common
    case uncommon
    case rare
}

public struct EquipmentPilotItem: Sendable, Equatable {
    public let itemID: ItemID
    public let rarity: EquipmentPilotRarity
    public let weight: Double

    fileprivate init(itemID: ItemID, rarity: EquipmentPilotRarity, weight: Double) {
        self.itemID = itemID
        self.rarity = rarity
        self.weight = weight
    }

    /// Every pilot id is a canonical bag item; the fixed catalogue below and
    /// its registry test preserve this invariant.
    public var definition: ItemDefinition { ItemCatalog.item(itemID)! }
}

public enum EquipmentPilotCatalog {
    public static let all: [EquipmentPilotItem] = [
        .init(itemID: "wood_axe", rarity: .common, weight: 1),
        .init(itemID: "leather_hood", rarity: .common, weight: 1),
        .init(itemID: "plate_cuirass", rarity: .rare, weight: 0.35),
        .init(itemID: "wayfarer_boots", rarity: .common, weight: 1),
        .init(itemID: "wayfarer_shield", rarity: .uncommon, weight: 0.7),
        .init(itemID: "road_amulet", rarity: .rare, weight: 0.35)
    ]

    /// The order finds of one workout are shown in: the rarest first, and those
    /// as rare as each other as the catalogue has them.
    public static let rarestFirst: [EquipmentPilotItem] = all.enumerated()
        .sorted { ($0.element.weight, $0.offset) < ($1.element.weight, $1.offset) }.map(\.element)

    public static func item(_ id: ItemID) -> EquipmentPilotItem? {
        all.first { $0.itemID == id }
    }
}

/// One audited pilot row. Losses are retained so a workout's draw can be
/// replayed and checked without manufacturing an award from a missing roll.
public struct EquipmentPilotRoll: Codable, Sendable, Equatable {
    public let itemID: ItemID
    public let roll: Double
    public let chance: Double

    public init(itemID: ItemID, roll: Double, chance: Double) {
        self.itemID = itemID
        self.roll = roll
        self.chance = chance
    }

    public var won: Bool { chance > 0 && roll < chance }
}

/// Six independent Bernoulli rolls, in catalogue order. Their miss
/// probabilities multiply to the aggregate miss probability at each XP.
public enum EquipmentPilotDropTable {
    public static let rulesVersion = 1

    public static func aggregateChance(baseWorkoutXP: Double) -> Double {
        guard baseWorkoutXP.isFinite, baseWorkoutXP > 0 else { return 0 }
        if baseWorkoutXP <= 20_000 {
            return baseWorkoutXP / 20_000 * 0.05
        }
        if baseWorkoutXP <= 40_000 {
            return 0.05 + (baseWorkoutXP - 20_000) / 20_000 * 0.02
        }
        return 0.07
    }

    public static func chance(for itemID: ItemID, baseWorkoutXP: Double) -> Double {
        guard let item = EquipmentPilotCatalog.item(itemID) else { return 0 }
        let aggregate = aggregateChance(baseWorkoutXP: baseWorkoutXP)
        let totalWeight = EquipmentPilotCatalog.all.reduce(0) { $0 + $1.weight }
        return 1 - pow(1 - aggregate, item.weight / totalWeight)
    }

    public static func roll(baseWorkoutXP: Double, unitRolls: [Double]) -> [EquipmentPilotRoll]? {
        guard baseWorkoutXP.isFinite,
              unitRolls.count == EquipmentPilotCatalog.all.count,
              unitRolls.allSatisfy({ $0.isFinite && $0 >= 0 && $0 < 1 })
        else { return nil }
        return zip(EquipmentPilotCatalog.all, unitRolls).map { item, unitRoll in
            EquipmentPilotRoll(itemID: item.itemID, roll: unitRoll,
                               chance: chance(for: item.itemID, baseWorkoutXP: baseWorkoutXP))
        }
    }
}
