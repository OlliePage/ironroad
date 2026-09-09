import Foundation

public enum EquipmentItemID: String, Codable, CaseIterable, Sendable {
    case ironboundBarbell = "ironbound_barbell"
}

public enum EquipmentSlot: String, Codable, CaseIterable, Sendable {
    case weapon
}

public enum EquipmentRarity: String, Codable, Sendable {
    case common
}

/// One catalogue-defined progression effect. The rational multiplier avoids
/// silently changing a released item's value through floating-point literals.
public struct EquipmentXPBoost: Codable, Sendable, Equatable {
    public let skill: Skill
    public let exerciseTag: String
    public let multiplierNumerator: Int
    public let multiplierDenominator: Int

    public init(
        skill: Skill,
        exerciseTag: String,
        multiplierNumerator: Int,
        multiplierDenominator: Int
    ) {
        self.skill = skill
        self.exerciseTag = exerciseTag
        self.multiplierNumerator = multiplierNumerator
        self.multiplierDenominator = multiplierDenominator
    }

    public var multiplier: Double {
        Double(multiplierNumerator) / Double(multiplierDenominator)
    }
}

public struct EquipmentItemDefinition: Codable, Sendable, Equatable, Identifiable {
    public let id: EquipmentItemID
    public let name: String
    public let lore: String
    public let slot: EquipmentSlot
    public let rarity: EquipmentRarity
    public let assetName: String
    public let xpBoosts: [EquipmentXPBoost]

    public init(
        id: EquipmentItemID,
        name: String,
        lore: String,
        slot: EquipmentSlot,
        rarity: EquipmentRarity,
        assetName: String,
        xpBoosts: [EquipmentXPBoost]
    ) {
        self.id = id
        self.name = name
        self.lore = lore
        self.slot = slot
        self.rarity = rarity
        self.assetName = assetName
        self.xpBoosts = xpBoosts
    }
}

public struct OwnedEquipmentItemPayload: Codable, Sendable, Equatable, Identifiable {
    public let item: EquipmentItemDefinition
    public let sourceWorkoutID: String
    public let acquiredAt: Date
    public let isEquipped: Bool

    public var id: EquipmentItemID { item.id }

    public init(
        item: EquipmentItemDefinition,
        sourceWorkoutID: String,
        acquiredAt: Date,
        isEquipped: Bool
    ) {
        self.item = item
        self.sourceWorkoutID = sourceWorkoutID
        self.acquiredAt = acquiredAt
        self.isEquipped = isEquipped
    }
}

public struct EquipmentStatePayload: Codable, Sendable, Equatable {
    public let items: [OwnedEquipmentItemPayload]

    public init(items: [OwnedEquipmentItemPayload]) {
        self.items = items
    }

    public static let empty = EquipmentStatePayload(items: [])

    public var ownedItemIDs: Set<EquipmentItemID> {
        Set(items.map(\.item.id))
    }

    public var equippedItemIDs: Set<EquipmentItemID> {
        Set(items.lazy.filter(\.isEquipped).map(\.item.id))
    }

    public func equippedItem(in slot: EquipmentSlot) -> OwnedEquipmentItemPayload? {
        items.first { $0.isEquipped && $0.item.slot == slot }
    }
}

/// `itemID == nil` deliberately means unequip the slot.
public struct EquipmentSlotUpdateRequest: Codable, Sendable, Equatable {
    public let itemID: EquipmentItemID?

    public init(itemID: EquipmentItemID?) {
        self.itemID = itemID
    }

    private enum CodingKeys: String, CodingKey {
        case itemID
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard container.contains(.itemID) else {
            throw DecodingError.keyNotFound(
                CodingKeys.itemID,
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "An explicit itemID value or null is required."
                )
            )
        }
        itemID = try container.decodeIfPresent(EquipmentItemID.self, forKey: .itemID)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let itemID {
            try container.encode(itemID, forKey: .itemID)
        } else {
            try container.encodeNil(forKey: .itemID)
        }
    }
}

/// An audited roll persisted in the workout score transaction. The item does
/// not become app-visible until that workout's Energy XP outcome is terminal.
public struct WorkoutEquipmentDrop: Sendable, Equatable {
    public let itemID: EquipmentItemID
    public let slot: EquipmentSlot
    public let baseWorkoutXP: Double
    public let roll: Double
    public let chance: Double
    public let acquiredAt: Date

    public init(
        itemID: EquipmentItemID,
        slot: EquipmentSlot,
        baseWorkoutXP: Double,
        roll: Double,
        chance: Double,
        acquiredAt: Date
    ) {
        self.itemID = itemID
        self.slot = slot
        self.baseWorkoutXP = baseWorkoutXP
        self.roll = roll
        self.chance = chance
        self.acquiredAt = acquiredAt
    }
}

public enum EquipmentCatalog {
    public static let ironboundBarbell = EquipmentItemDefinition(
        id: .ironboundBarbell,
        name: "Ironbound Barbell",
        lore: "A plate-loaded weapon wrapped for one more heavy lift.",
        slot: .weapon,
        rarity: .common,
        assetName: "EquipmentIronboundBarbell",
        xpBoosts: [
            EquipmentXPBoost(
                skill: .chest,
                exerciseTag: "barbell",
                multiplierNumerator: 105,
                multiplierDenominator: 100
            )
        ]
    )

    public static let all: [EquipmentItemDefinition] = [ironboundBarbell]

    public static func item(_ id: EquipmentItemID) -> EquipmentItemDefinition {
        switch id {
        case .ironboundBarbell: ironboundBarbell
        }
    }

    public static func activeEffects(
        for skill: Skill,
        equippedItemIDs: Set<EquipmentItemID>
    ) -> [SkillActiveEffectPayload] {
        equippedItemIDs.flatMap { itemID in
            let item = item(itemID)
            return item.xpBoosts.compactMap { boost -> SkillActiveEffectPayload? in
                guard boost.skill == skill else { return nil }
                let percentage = (boost.multiplier - 1) * 100
                return SkillActiveEffectPayload(
                    id: "equipment:\(item.id.rawValue):\(skill.rawValue):\(boost.exerciseTag)",
                    title: item.name,
                    detail: "+\(Int(percentage.rounded()))% \(skill.displayName) XP from \(boost.exerciseTag) exercises",
                    sourceKind: "equipment",
                    effectKind: "exercise_xp_multiplier",
                    expiresAt: nil
                )
            }
        }
        .sorted { $0.id < $1.id }
    }
}

public enum WorkoutDropTable {
    /// A 1,250-XP base workout reaches the cap. Tiny workouts retain a tiny
    /// chance but cannot outperform genuine training volume by repetition.
    public static let maximumIronboundBarbellChance = 0.25
    public static let baseXPPerUnitChance = 5_000.0

    public static func ironboundBarbellChance(baseWorkoutXP: Double) -> Double {
        guard baseWorkoutXP.isFinite, baseWorkoutXP > 0 else { return 0 }
        return min(
            maximumIronboundBarbellChance,
            baseWorkoutXP / baseXPPerUnitChance
        )
    }

    public static func roll(
        baseWorkoutXP: Double,
        unitRoll: Double,
        ownedItemIDs: Set<EquipmentItemID>,
        acquiredAt: Date
    ) -> WorkoutEquipmentDrop? {
        guard unitRoll.isFinite, (0..<1).contains(unitRoll),
              !ownedItemIDs.contains(.ironboundBarbell)
        else { return nil }

        let chance = ironboundBarbellChance(baseWorkoutXP: baseWorkoutXP)
        guard chance > 0, unitRoll < chance else { return nil }
        return WorkoutEquipmentDrop(
            itemID: .ironboundBarbell,
            slot: .weapon,
            baseWorkoutXP: baseWorkoutXP,
            roll: unitRoll,
            chance: chance,
            acquiredAt: acquiredAt
        )
    }
}

/// Applies catalogue effects to the exact immutable set trace. Updating the
/// aggregate by the same delta keeps workout, exercise, set and skill ledgers
/// reconcilable without re-running the lifting formula later.
public enum EquipmentXPModifier {
    public static func modifiers(
        equippedItemIDs: Set<EquipmentItemID>, taggedExerciseIDs: [String: Set<String>]
    ) -> [String: [Skill: Double]] {
        modifiers(boosts: equippedItemIDs.sorted(by: { $0.rawValue < $1.rawValue }).flatMap { EquipmentCatalog.item($0).xpBoosts },
                  taggedExerciseIDs: taggedExerciseIDs)
    }

    public static func modifiers(boosts: [EquipmentXPBoost], taggedExerciseIDs: [String: Set<String>]) -> [String: [Skill: Double]] {
        var result: [String: [Skill: Double]] = [:]
        for boost in boosts {
            for exerciseID in taggedExerciseIDs[boost.exerciseTag] ?? [] {
                result[exerciseID, default: [:]][boost.skill, default: 1] *= boost.multiplier
            }
        }
        return result
    }
    public static func applying(
        equippedItemIDs: Set<EquipmentItemID>,
        taggedExerciseIDs: [String: Set<String>],
        to result: LiftingXP.Result
    ) -> LiftingXP.Result {
        var totals = result.xpBySkill
        var setResults = result.setResults

        for itemID in equippedItemIDs.sorted(by: { $0.rawValue < $1.rawValue }) {
            let item = EquipmentCatalog.item(itemID)
            for boost in item.xpBoosts {
                guard let exerciseIDs = taggedExerciseIDs[boost.exerciseTag],
                      !exerciseIDs.isEmpty else { continue }

                setResults = setResults.map { setResult in
                    guard exerciseIDs.contains(setResult.exerciseID),
                          let baseXP = setResult.xpBySkill[boost.skill]
                    else { return setResult }

                    let boostedXP = baseXP * boost.multiplier
                    var xpBySkill = setResult.xpBySkill
                    xpBySkill[boost.skill] = boostedXP
                    totals[boost.skill, default: 0] += boostedXP - baseXP
                    return LiftingXP.SetResult(
                        exerciseID: setResult.exerciseID,
                        setIndex: setResult.setIndex,
                        xpBySkill: xpBySkill,
                        isScored: setResult.isScored,
                        message: setResult.message
                    )
                }
            }
        }

        return LiftingXP.Result(
            xpBySkill: totals,
            rollingBestsByExerciseID: result.rollingBestsByExerciseID,
            unrecognisedSets: result.unrecognisedSets,
            setResults: setResults
        )
    }
}
