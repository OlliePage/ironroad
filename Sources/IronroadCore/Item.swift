import Foundation

/// A catalogue item id. A struct rather than an enum because the catalogue is
/// content that grows by the dozen; the registry test proves every id resolves.
public struct ItemID: RawRepresentable, Codable, Hashable, Sendable, ExpressibleByStringLiteral {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { self.rawValue = value }
}

public enum ItemKind: String, Codable, Sendable, CaseIterable {
    case weapon
    case armour
    case food
    case potion
    case ingredient
    case coin
    case cosmetic
    /// Good for nothing but its price: what the road's creatures had on them.
    case junk
    /// Ledger-side only: rubbed from the bag into granted XP (`LampSpend`).
    case lamp
    /// Ledger-side only: used on a skill, whose earned XP it doubles (`Whetstone`).
    case whetstone
    /// Ledger-side only: one cosmetic set's collectable piece. `FragmentSets`
    /// is the registry of sets a fragment counts toward.
    case fragment
}

/// One skill and a level. Below it the item can be held, sold and admired,
/// and not worn.
public struct EquipRequirement: Codable, Sendable, Equatable {
    /// The skill that must reach `level`. Nil means any lifting skill, as
    /// outfit pieces ask (EP15).
    public let skill: Skill?
    public let level: Int

    public init(skill: Skill, level: Int) {
        self.skill = skill
        self.level = level
    }

    private init(anyLiftingLevel level: Int) {
        skill = nil
        self.level = level
    }

    public static func anyLifting(level: Int) -> EquipRequirement { .init(anyLiftingLevel: level) }

    /// The content file's `requirement_skill`: a skill, or `any_lifting`.
    public init?(contentSkill: String, level: Int) {
        if contentSkill == "any_lifting" {
            self.init(anyLiftingLevel: level)
        } else if let skill = Skill(rawValue: contentSkill) {
            self.init(skill: skill, level: level)
        } else {
            return nil
        }
    }

    private enum CodingKeys: String, CodingKey { case skill, level, anyLifting }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let anyLifting = try container.decodeIfPresent(Bool.self, forKey: .anyLifting) ?? false
        skill = anyLifting ? nil : try container.decode(Skill.self, forKey: .skill)
        level = try container.decode(Int.self, forKey: .level)
    }

    /// An app from before outfits needs a skill here and ignores the flag, so
    /// it reads "any lifting skill" as Chest instead of failing.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(skill ?? .chest, forKey: .skill)
        try container.encode(level, forKey: .level)
        if skill == nil { try container.encode(true, forKey: .anyLifting) }
    }

    public func isMet(by levelsBySkill: [Skill: Int]) -> Bool {
        (skill.map { [$0] } ?? Skill.lifting).contains { (levelsBySkill[$0] ?? LevelCurve.minimumLevel) >= level }
    }

    /// What the server says when a player tries to wear something too soon.
    public var refusal: String {
        skill.map { "Needs \($0.displayName) \(level)." } ?? "Needs level \(level) in any lifting skill."
    }
}

public struct WeaponMove: Codable, Sendable, Equatable {
    public let name: String
    public let power: Int
    public let type: DamageType
    /// Stamina the card costs to play.
    public let staminaCost: Int
    /// Chance, on a hit, of staggering the enemy so it loses its next move.
    public let staggerPercent: Int

    public init(name: String, power: Int, type: DamageType, staminaCost: Int = 1, staggerPercent: Int = 0) {
        self.name = name
        self.power = power
        self.type = type
        self.staminaCost = staminaCost
        self.staggerPercent = staggerPercent
    }
}

/// What a fight-side potion, or a prayer, does for a few rounds.
public enum PotionEffect: String, Codable, Sendable, Equatable {
    case strength
    case accuracy
    case defence
}

public struct ItemDefinition: Codable, Sendable, Equatable, Identifiable {
    public let id: ItemID
    public let name: String
    public let kind: ItemKind
    public let slot: WornSlot?
    public let requirement: EquipRequirement?
    public let setID: String?
    public let moves: [WeaponMove]
    public let defence: Int
    public let heals: Int
    public let potion: PotionEffect?
    public let potionPercent: Int
    public let sellPrice: Int
    /// True for an item that touches the XP ledger. Such an item never appears
    /// in a fight drop table; Task 11 proves it.
    public let ledgerSide: Bool
    public let assetName: String
    /// True for a weapon that occupies both hands, so the phone's worn
    /// equipment screen blocks the shield slot while it stays equipped. Only
    /// the Ironbound Barbell is two-handed today.
    public let twoHanded: Bool
    /// False keeps a weapon or armour out of the shop's rotating gear stock
    /// (drop-only gear). Decoded as true when absent, so catalogues saved
    /// before the field existed read back unchanged.
    public let soldInShop: Bool

    public init(
        id: ItemID, name: String, kind: ItemKind, slot: WornSlot? = nil,
        requirement: EquipRequirement? = nil, setID: String? = nil,
        moves: [WeaponMove] = [], defence: Int = 0, heals: Int = 0,
        potion: PotionEffect? = nil, potionPercent: Int = 0,
        sellPrice: Int, ledgerSide: Bool = false, assetName: String,
        twoHanded: Bool = false, soldInShop: Bool = true
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.slot = slot
        self.requirement = requirement
        self.setID = setID
        self.moves = moves
        self.defence = defence
        self.heals = heals
        self.potion = potion
        self.potionPercent = potionPercent
        self.sellPrice = sellPrice
        self.ledgerSide = ledgerSide
        self.assetName = assetName
        self.twoHanded = twoHanded
        self.soldInShop = soldInShop
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, kind, slot, requirement, setID, moves, defence, heals, potion, potionPercent
        case sellPrice, ledgerSide, assetName, twoHanded, soldInShop
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(ItemID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        kind = try container.decode(ItemKind.self, forKey: .kind)
        slot = try container.decodeIfPresent(WornSlot.self, forKey: .slot)
        requirement = try container.decodeIfPresent(EquipRequirement.self, forKey: .requirement)
        setID = try container.decodeIfPresent(String.self, forKey: .setID)
        moves = try container.decode([WeaponMove].self, forKey: .moves)
        defence = try container.decode(Int.self, forKey: .defence)
        heals = try container.decode(Int.self, forKey: .heals)
        potion = try container.decodeIfPresent(PotionEffect.self, forKey: .potion)
        potionPercent = try container.decode(Int.self, forKey: .potionPercent)
        sellPrice = try container.decode(Int.self, forKey: .sellPrice)
        ledgerSide = try container.decode(Bool.self, forKey: .ledgerSide)
        assetName = try container.decode(String.self, forKey: .assetName)
        twoHanded = try container.decode(Bool.self, forKey: .twoHanded)
        soldInShop = try container.decodeIfPresent(Bool.self, forKey: .soldInShop) ?? true
    }
}

public struct ItemStack: Codable, Sendable, Equatable, Hashable {
    public let itemID: ItemID
    public let quantity: Int

    public init(itemID: ItemID, quantity: Int) {
        self.itemID = itemID
        self.quantity = quantity
    }
}
