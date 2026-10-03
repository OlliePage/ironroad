import Foundation

public enum EquipmentItemID: String, Codable, CaseIterable, Sendable {
    case ironboundBarbell = "ironbound_barbell"

    /// The same item as an `ItemCatalog` id: the raw strings coincide by
    /// design (`ItemCatalogTests.barbellBridge`), so art and the generic
    /// catalogue are looked up through this, never through a second table.
    public var itemID: ItemID { ItemID(rawValue: rawValue) }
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

    /// One owned copy. Derived from facts every payload already carries, so
    /// older servers' responses name copies identically (spec: "Copy identifier").
    public var copyID: String { "\(item.id.rawValue)@\(sourceWorkoutID)" }
    public var id: String { copyID }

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

/// `itemID == nil` deliberately means unequip the slot. `copyID` names which
/// owned copy to equip once the same item can be owned more than once; a body
/// that omits it (an older client, or an unequip) is still accepted.
public struct EquipmentSlotUpdateRequest: Codable, Sendable, Equatable {
    public let itemID: EquipmentItemID?
    public let copyID: String?

    public init(itemID: EquipmentItemID?, copyID: String? = nil) {
        self.itemID = itemID
        self.copyID = copyID
    }

    private enum CodingKeys: String, CodingKey {
        case itemID
        case copyID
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
        copyID = try container.decodeIfPresent(String.self, forKey: .copyID)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let itemID {
            try container.encode(itemID, forKey: .itemID)
        } else {
            try container.encodeNil(forKey: .itemID)
        }
        if let copyID {
            try container.encode(copyID, forKey: .copyID)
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

/// One worn item's XP boost as the Equipment screen lists it, built from the
/// catalogue's `xpBoosts` so no screen hard-codes an item's numbers (audit
/// F36): a new boost or a new item gets its row with no screen change.
public struct EquipmentBoostLine: Sendable, Equatable {
    public let itemName: String
    public let skill: Skill
    public let exerciseTag: String
    /// The boost in whole per cent, rounded: 105/100 is 5.
    public let percentage: Int

    public init(itemName: String, skill: Skill, exerciseTag: String, percentage: Int) {
        self.itemName = itemName
        self.skill = skill
        self.exerciseTag = exerciseTag
        self.percentage = percentage
    }

    /// "+5% CHEST XP · BARBELL EXERCISES"
    public var badgeText: String {
        "+\(percentage)% \(skill.displayName.uppercased()) XP · \(exerciseTag.uppercased()) EXERCISES"
    }

    /// "Ironbound Barbell adds 5 per cent Chest XP to barbell exercises."
    public var sentence: String {
        "\(itemName) adds \(percentage) per cent \(skill.displayName) XP to \(exerciseTag) exercises."
    }
}

public enum EquipmentBoostSummary {
    public static let noBoost = "—"

    /// Every boost the given items carry, in catalogue order.
    public static func lines(for items: [EquipmentItemDefinition]) -> [EquipmentBoostLine] {
        items.flatMap { item in
            item.xpBoosts.map { boost in
                EquipmentBoostLine(
                    itemName: item.name,
                    skill: boost.skill,
                    exerciseTag: boost.exerciseTag,
                    percentage: Int(((boost.multiplier - 1) * 100).rounded())
                )
            }
        }
    }

    /// The per cent a skill's row shows, summed over every line for it; nil
    /// when nothing boosts the skill.
    public static func percentage(for skill: Skill, in lines: [EquipmentBoostLine]) -> Int? {
        let matching = lines.filter { $0.skill == skill }
        guard !matching.isEmpty else { return nil }
        return matching.reduce(0) { $0 + $1.percentage }
    }

    /// A skill row's value: "+5%", or a dash when nothing boosts the skill.
    public static func rowText(for skill: Skill, in lines: [EquipmentBoostLine]) -> String {
        percentage(for: skill, in: lines).map { "+\($0)%" } ?? noBoost
    }

    /// The spoken summary of every active boost.
    public static func accessibilitySummary(_ lines: [EquipmentBoostLine]) -> String {
        guard !lines.isEmpty else { return "Equipment bonuses. No modifiers are active." }
        return "Equipment bonuses. " + lines.map(\.sentence).joined(separator: " ")
    }
}

/// One point `(baseWorkoutXP, chance)` on an `EquipmentDropEntry`'s curve.
public struct EquipmentDropPoint: Sendable, Equatable {
    public let baseWorkoutXP: Double
    public let chance: Double
    public init(baseWorkoutXP: Double, chance: Double) {
        self.baseWorkoutXP = baseWorkoutXP
        self.chance = chance
    }
}

public struct EquipmentDropEntry: Sendable, Equatable {
    public let itemID: EquipmentItemID
    public let curve: [EquipmentDropPoint]
    public init(itemID: EquipmentItemID, curve: [EquipmentDropPoint]) {
        self.itemID = itemID
        self.curve = curve
    }
}

/// Equipment rows roll exactly like `SessionDropTable`: one unit roll per
/// entry, in entry order, each independent, no pity (accepted design EP2).
/// Owning an item never changes its odds (Ollie, 2026-09-22). A win is
/// keyed by item id, never by row position, so inserting a row cannot turn
/// an old recorded win into a different item.
public struct EquipmentDropTable: Sendable, Equatable {
    public let entries: [EquipmentDropEntry]
    public init(entries: [EquipmentDropEntry]) { self.entries = entries }

    /// Ollie, 2026-09-23: a normal session (about 20,000 base XP) earns
    /// 15 %, bigger sessions a little more, capped at 20 % from 40,000;
    /// about one drop a fortnight at four sessions a week.
    public static let `default` = EquipmentDropTable(entries: [
        EquipmentDropEntry(itemID: .ironboundBarbell, curve: [
            .init(baseWorkoutXP: 20_000, chance: 0.15),
            .init(baseWorkoutXP: 30_000, chance: 0.175),
            .init(baseWorkoutXP: 40_000, chance: 0.20)
        ])
    ])

    public func chance(for itemID: EquipmentItemID, baseWorkoutXP: Double) -> Double {
        guard let entry = entries.first(where: { $0.itemID == itemID }) else { return 0 }
        return Self.chance(entry: entry, baseWorkoutXP: baseWorkoutXP)
    }

    /// Linear interpolation from `(0, 0)` through each curve point in
    /// order, flat at the last point's chance beyond it.
    static func chance(entry: EquipmentDropEntry, baseWorkoutXP: Double) -> Double {
        guard baseWorkoutXP.isFinite, baseWorkoutXP > 0 else { return 0 }
        var lowerXP = 0.0
        var lowerChance = 0.0
        for point in entry.curve {
            if baseWorkoutXP <= point.baseWorkoutXP {
                guard point.baseWorkoutXP > lowerXP else { return point.chance }
                let fraction = (baseWorkoutXP - lowerXP) / (point.baseWorkoutXP - lowerXP)
                return lowerChance + fraction * (point.chance - lowerChance)
            }
            lowerXP = point.baseWorkoutXP
            lowerChance = point.chance
        }
        return lowerChance
    }

    public func roll(baseWorkoutXP: Double, unitRolls: [Double], acquiredAt: Date) -> [WorkoutEquipmentDrop] {
        guard unitRolls.count == entries.count,
              unitRolls.allSatisfy({ $0.isFinite && (0..<1).contains($0) })
        else { return [] }
        return zip(entries, unitRolls).compactMap { entry, roll in
            let chance = Self.chance(entry: entry, baseWorkoutXP: baseWorkoutXP)
            guard chance > 0, roll < chance else { return nil }
            return WorkoutEquipmentDrop(itemID: entry.itemID, slot: EquipmentCatalog.item(entry.itemID).slot,
                baseWorkoutXP: baseWorkoutXP, roll: roll, chance: chance, acquiredAt: acquiredAt)
        }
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
