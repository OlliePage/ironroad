import Foundation

/// The item content. Weapons name a lifting skill because they feed max hit;
/// armour names endurance or flexibility because it feeds defence. That is
/// RuneScape's own mapping, and `ItemCatalogTests` holds both it and the
/// spread rule.
public enum ItemCatalog {
    public static let coins: ItemID = "coins"
    public static let maximumWeaponRequirementSharePercent = 25
    /// A weapon's first attack is its cheap one and its second its dear one.
    public static let firstMoveStaminaCost = 1
    public static let secondMoveStaminaCost = 2

    private static func weapon(
        _ id: ItemID, _ name: String, _ skill: Skill, _ level: Int,
        _ type: DamageType, _ first: (String, Int), _ second: (String, Int),
        staggerPercent: Int = 0, sell: Int, ledgerSide: Bool = false, twoHanded: Bool = false
    ) -> ItemDefinition {
        ItemDefinition(
            id: id, name: name, kind: .weapon, slot: .weapon,
            requirement: EquipRequirement(skill: skill, level: level),
            moves: [
                WeaponMove(name: first.0, power: first.1, type: type, staminaCost: firstMoveStaminaCost),
                WeaponMove(name: second.0, power: second.1, type: type,
                           staminaCost: secondMoveStaminaCost, staggerPercent: staggerPercent)
            ],
            sellPrice: sell, ledgerSide: ledgerSide, assetName: ItemArt.catalogueAssetName(for: id), twoHanded: twoHanded
        )
    }

    private static func armour(
        _ id: ItemID, _ name: String, _ slot: WornSlot, _ set: String,
        _ skill: Skill, _ level: Int, defence: Int, sell: Int
    ) -> ItemDefinition {
        ItemDefinition(
            id: id, name: name, kind: .armour, slot: slot,
            requirement: EquipRequirement(skill: skill, level: level), setID: set,
            defence: defence, sellPrice: sell, assetName: ItemArt.catalogueAssetName(for: id)
        )
    }

    private static func food(_ id: ItemID, _ name: String, heals: Int, sell: Int) -> ItemDefinition {
        ItemDefinition(id: id, name: name, kind: .food, heals: heals, sellPrice: sell,
                       assetName: ItemArt.catalogueAssetName(for: id))
    }

    private static func potion(
        _ id: ItemID, _ name: String, _ effect: PotionEffect, percent: Int, sell: Int
    ) -> ItemDefinition {
        ItemDefinition(id: id, name: name, kind: .potion, potion: effect,
                       potionPercent: percent, sellPrice: sell, assetName: ItemArt.catalogueAssetName(for: id))
    }

    /// A ledger-side potion the session drop table awards: no fight-side
    /// effect, so `potion` stays nil and `FightHand.cards` never turns it
    /// into a card. Spending one is `it-lamps`.
    private static func ledgerSidePotion(_ id: ItemID, _ name: String) -> ItemDefinition {
        ItemDefinition(id: id, name: name, kind: .potion, sellPrice: 0, ledgerSide: true,
                       assetName: ItemArt.catalogueAssetName(for: id))
    }

    /// A lamp is XP, not coins: `sellPrice` is 0 so it never inflates the
    /// bag's sell-price ordering on death.
    private static func lamp(_ id: ItemID, _ name: String) -> ItemDefinition {
        ItemDefinition(id: id, name: name, kind: .lamp, sellPrice: 0, ledgerSide: true,
                       assetName: ItemArt.catalogueAssetName(for: id))
    }

    /// The fragment→set mapping lives once, in `FragmentSets`; the item
    /// itself carries no `setID` (`ItemDefinition.setID` is armour's own set
    /// grouping, a different mechanism).
    private static func fragment(_ id: ItemID, _ name: String) -> ItemDefinition {
        ItemDefinition(id: id, name: name, kind: .fragment, sellPrice: 1,
                       ledgerSide: true, assetName: ItemArt.catalogueAssetName(for: id))
    }

    /// A visitor's or a diary's signature cosmetic (`it-random-events`,
    /// `it-diaries`): no requirement, no defence, a nominal sell price. Most
    /// sit in slots no armour uses; armour exists only in the head, body and
    /// legs slots, so wearing the Willow Wreath, Summit Hood, Knurled Tabard
    /// or Mile-Eater's Leggings takes that slot's armour off — a cosmetic
    /// worn there trades the armour's defence for the look, it does not
    /// layer over it (F10 correction, it-diaries, 2026-09-23).
    private static func cosmetic(_ id: ItemID, _ name: String, _ slot: WornSlot) -> ItemDefinition {
        ItemDefinition(id: id, name: name, kind: .cosmetic, slot: slot, sellPrice: 3,
                       assetName: ItemArt.catalogueAssetName(for: id))
    }

    public static let all: [ItemDefinition] = [
        // Weapons, tier one.
        weapon("moor_cudgel", "Moor Cudgel", .back, 1, .crush, ("Clout", 8), ("Heavy Clout", 10), sell: 12),
        weapon("rusted_dirk", "Rusted Dirk", .forearms, 1, .pierce, ("Stab", 7), ("Lunge", 9), sell: 10),
        weapon("wood_axe", "Woodcutter's Axe", .shoulders, 5, .slash, ("Chop", 9), ("Cleave", 11), sell: 14),
        weapon("pitch_torch", "Pitch Torch", .triceps, 5, .fire, ("Scorch", 7), ("Flare", 9), sell: 10),
        // Weapons, tier two.
        weapon("iron_maul", "Iron Maul", .back, 25, .crush, ("Heavy Blow", 16), ("Stagger", 12), staggerPercent: 25, sell: 60),
        weapon("ash_spear", "Ash Spear", .chest, 20, .pierce, ("Thrust", 14), ("Lunge", 17), sell: 55),
        weapon("quarry_blade", "Quarry Blade", .biceps, 25, .slash, ("Slash", 15), ("Riposte", 13), sell: 60),
        weapon("ember_brand", "Ember Brand", .shoulders, 30, .fire, ("Sear", 15), ("Blaze", 18), sell: 65),
        // Weapons, tier three.
        weapon("reeve_hammer", "Reeve's Hammer", .quads, 55, .crush, ("Crush", 24), ("Earthshaker", 28), staggerPercent: 25, sell: 220),
        weapon("hart_spear", "Hart Spear", .glutes, 50, .pierce, ("Pierce", 22), ("Impale", 26), sell: 210),
        weapon("abbot_blade", "Abbot's Blade", .hamstrings, 55, .slash, ("Rend", 23), ("Sunder", 27), sell: 220),
        weapon("ash_king_brand", "Ash King's Brand", .calves, 60, .fire, ("Immolate", 24), ("Conflagration", 28), sell: 240),
        // The first vertical slice's weapon, bridged. Its XP boost lives on
        // `EquipmentCatalog`; here it is a crush weapon anyone can wield.
        weapon("ironbound_barbell", "Ironbound Barbell", .chest, 1, .crush, ("Press", 9), ("Slam", 11), sell: 40, ledgerSide: true, twoHanded: true),
        // Armour: leather, chain, plate. Bare "plate"/"plates" are ordinary
        // English (coordinator ruling on this task's report — the same
        // reasoning as row/raise/press/lunge/thrust/slam), so these three
        // names need no rewording.
        armour("leather_jerkin", "Leather Jerkin", .body, "leather", .endurance, 1, defence: 6, sell: 8),
        armour("leather_hood", "Leather Hood", .head, "leather", .flexibility, 1, defence: 3, sell: 5),
        armour("leather_leggings", "Leather Leggings", .legs, "leather", .flexibility, 5, defence: 4, sell: 6),
        armour("chain_hauberk", "Chain Hauberk", .body, "chain", .endurance, 25, defence: 14, sell: 50),
        armour("chain_coif", "Chain Coif", .head, "chain", .flexibility, 20, defence: 7, sell: 30),
        armour("chain_leggings", "Chain Leggings", .legs, "chain", .flexibility, 30, defence: 10, sell: 40),
        armour("plate_cuirass", "Plate Cuirass", .body, "plate", .endurance, 55, defence: 24, sell: 200),
        armour("plate_helm", "Plate Helm", .head, "plate", .flexibility, 50, defence: 12, sell: 120),
        armour("plate_greaves", "Plate Greaves", .legs, "plate", .flexibility, 60, defence: 18, sell: 160),
        // The approved equipment pilot fills three unused worn slots. Its
        // artwork id and game item id coincide except for the amulet's
        // compact icon revision, which remains the same gameplay item.
        ItemDefinition(id: "wayfarer_boots", name: "Wayfarer's Boots", kind: .armour,
                       slot: .feet, defence: 2, sellPrice: 8, assetName: ItemArt.catalogueAssetName(for: "wayfarer_boots")),
        ItemDefinition(id: "wayfarer_shield", name: "Wayfarer's Shield", kind: .armour,
                       slot: .shield, defence: 5, sellPrice: 16, assetName: ItemArt.catalogueAssetName(for: "wayfarer_shield")),
        ItemDefinition(id: "road_amulet", name: "Road Amulet", kind: .armour,
                       slot: .neck, defence: 2, sellPrice: 12, assetName: ItemArt.catalogueAssetName(for: "road_amulet")),
        // Food.
        food("bread", "Bread", heals: 12, sell: 2),
        food("stew", "Stew", heals: 30, sell: 6),
        food("pie", "Pie", heals: 60, sell: 15),
        // Potions, fight-side only.
        potion("strength_draught", "Strength Draught", .strength, percent: 20, sell: 8),
        potion("hawkeye_tonic", "Hawkeye Tonic", .accuracy, percent: 15, sell: 8),
        potion("stoneskin_draught", "Stoneskin Draught", .defence, percent: 20, sell: 8),
        // Coins and one cosmetic.
        ItemDefinition(id: coins, name: "Coins", kind: .coin, sellPrice: 1, assetName: ItemArt.catalogueAssetName(for: coins)),
        ItemDefinition(id: "tattered_cape", name: "Tattered Cape", kind: .cosmetic, slot: .cape,
                       sellPrice: 3, assetName: ItemArt.catalogueAssetName(for: "tattered_cape")),
        // The session drop table's content (`it-drop-table`), all ledger-side:
        // never a fight drop, never a hand card. Lamps are rubbed into
        // granted XP (`LampSpend`); the Bonus XP and Preservation potions
        // are the ledger-side potions the spec names; fragments collect into
        // `FragmentSets`.
        ledgerSidePotion("preservation_potion", "Preservation Potion"),
        ledgerSidePotion("bonus_xp_potion", "Bonus XP Potion"),
        lamp("lamp_lesser", "Lesser Lamp"),
        lamp("lamp_standard", "Standard Lamp"),
        lamp("lamp_greater", "Greater Lamp"),
        lamp("lamp_radiant", "Radiant Lamp"),
        fragment("fragment_iron_frame", "Iron Frame Fragment"),
        fragment("fragment_ash_icons", "Ash Icon Fragment"),
        fragment("fragment_moor_palette", "Moor Palette Fragment"),
        // The six random-event visitors' signature cosmetics
        // (`RandomEventVisitors`, `it-random-events`): paid once each, on a
        // completed visit, never rolled by any drop table.
        cosmetic("llama_wool_scarf", "Llama Wool Scarf", .neck),
        cosmetic("roadwarden_boots", "Roadwarden's Boots", .feet),
        cosmetic("stoker_gauntlets", "Stoker's Gauntlets", .hands),
        cosmetic("quarryman_ring", "Quarryman's Ring", .ring),
        cosmetic("ironbelly_sash", "Ironbelly Sash", .cape),
        cosmetic("willow_wreath", "Willow Wreath", .head),
        // The seven achievement diaries' Elite cosmetics (`it-diaries`, the
        // content file's `diary_reward` table): paid once each, on claiming
        // a diary's Elite tier, never rolled by any drop table. Placeholder
        // names; art is owed to `it-cosmetics` as every catalogue item's is.
        cosmetic("knurled_tabard", "Knurled Tabard", .body),
        cosmetic("twinbell_bracers", "Twinbell Bracers", .hands),
        cosmetic("chalked_cape", "Chalked Cape", .cape),
        cosmetic("mile_eaters_leggings", "Mile-Eater's Leggings", .legs),
        cosmetic("summit_hood", "Summit Hood", .head),
        cosmetic("tidewater_amulet", "Tidewater Amulet", .neck),
        cosmetic("lotus_band", "Lotus Band", .ring)
    ]

    private static let byID: [ItemID: ItemDefinition] =
        Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    public static func item(_ id: ItemID) -> ItemDefinition? {
        byID[id]
    }

    /// False for an unknown id, matching `ItemDefinition.twoHanded`'s own
    /// default. The phone bridges an `EquipmentItemID`'s raw string straight
    /// into an `ItemID` to call this (see `ItemCatalogTests.barbellBridge`).
    public static func isTwoHanded(_ id: ItemID) -> Bool {
        item(id)?.twoHanded ?? false
    }

    /// Punch and Kick, every character's attacks. Kick costs more and can stagger.
    public static func unarmedMoves(rules: CombatRules) -> [WeaponMove] {
        [
            WeaponMove(name: "Punch", power: rules.unarmedPower, type: .crush,
                       staminaCost: rules.punchStaminaCost),
            WeaponMove(name: "Kick", power: rules.unarmedPower, type: .crush,
                       staminaCost: rules.kickStaminaCost, staggerPercent: rules.kickStaggerChancePercent)
        ]
    }

    /// True when the item has no requirement or the named skill is at least
    /// the named level. A missing skill counts as level one.
    public static func canEquip(_ item: ItemDefinition, levelsBySkill: [Skill: Int]) -> Bool {
        guard let requirement = item.requirement else { return true }
        return (levelsBySkill[requirement.skill] ?? LevelCurve.minimumLevel) >= requirement.level
    }
}
