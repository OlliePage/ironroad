import Foundation

/// One thing a won fight may leave besides the creature's own drops.
public struct WildFind: Codable, Sendable, Equatable {
    /// Any one of these, each as likely as the next. Nearly always one.
    public let itemIDs: [ItemID]
    /// One win in this many leaves it.
    public let oneIn: Int

    public init(itemIDs: [ItemID], oneIn: Int) {
        self.itemIDs = itemIDs
        self.oneIn = oneIn
    }
}

/// What the road's creatures leave besides their own drops: weapons and armour
/// for their tier, food, a draught and junk. The items and how rare each is are
/// Ollie's list of September 2026
/// (`design/concepts/items/2026-09-23-armoury/items.json`).
///
/// They are not in the species' own tables, and must never move there. The
/// phone rolls those itself, from the copy it was built with, and a table that
/// differs would make the server refuse the fight. These are rolled by the
/// server after the win, as `FightGearOdds`' pieces are.
public enum WildFinds {
    /// Weapons and armour, found in the tier of country that suits their level.
    static let gear: [ItemID] = [
        "sandbag_cosh", "chalked_hatchet", "linen_vest", "hobnailed_boots", "linen_wrist_wraps", "bumper_plate_buckler",
        "heather_kilt", "skipping_rope_lash", "hex_bar_halberd", "iron_plate_targe", "larch_caber", "basalt_tower_shield",
        "tidewrack_greatsword"
    ]
    /// Worn for its looks, so it asks for no level and falls anywhere.
    static let looks: [ItemID] = ["belted_plaid"]
    static let supplies: [ItemID] = [
        "mug_of_raw_eggs", "bowl_of_porridge", "kipper", "roast_hen_and_barley", "fell_haggis", "oxblood_draught"
    ]
    public static let junk: [ItemID] = [
        "bent_collar_clip", "frayed_skipping_rope", "cracked_iron_plate", "sweat_stained_towel", "odd_glove",
        "empty_shaker_flask", "bog_iron_lump", "wolf_chewed_boot", "drowned_hymnal"
    ]
    /// What only one boss carries, or carries far more often than the road does.
    static let ofBosses: [SpeciesID: WildFind] = [
        "warden": WildFind(itemIDs: ["tidewrack_greatsword"], oneIn: 8),
        "quarry_king": WildFind(itemIDs: ["wheelwrights_axle"], oneIn: 25)
    ]

    static let gearOneIn: [ItemRarity: Int] = [.common: 60, .uncommon: 200, .rare: 800, .epic: 3_000]
    static let suppliesOneIn: [ItemRarity: Int] = [.common: 8, .uncommon: 25, .rare: 80]
    static let junkOneIn = 4

    /// Everything these rolls can leave.
    public static let itemIDs = Set(gear + looks + supplies + junk + ofBosses.values.flatMap(\.itemIDs))

    /// The tier of country a piece is found in: 1 below level 20, 2 below
    /// level 45, and 3 from there up.
    static func tier(of item: ItemDefinition) -> Int {
        switch item.requirement?.level ?? LevelCurve.minimumLevel {
        case ..<20: 1
        case ..<45: 2
        default: 3
        }
    }

    /// What `species` can leave, in a fixed order: a boss's own, then weapons
    /// and armour, food and draughts, and junk.
    public static func finds(from species: Species) -> [WildFind] {
        let own = ofBosses[species.id]
        func find(_ id: ItemID, _ odds: [ItemRarity: Int]) -> WildFind? {
            guard own?.itemIDs.contains(id) != true, let rarity = ItemCatalog.rarity(of: id) else { return nil }
            return odds[rarity].map { WildFind(itemIDs: [id], oneIn: $0) }
        }
        let pieces = gear.filter { ItemCatalog.item($0).map(tier) == species.tier } + looks
        return (own.map { [$0] } ?? [])
            + pieces.compactMap { find($0, gearOneIn) }
            + supplies.compactMap { find($0, suppliesOneIn) }
            + [WildFind(itemIDs: junk, oneIn: junkOneIn)]
    }

    /// What one win leaves. Each find is its own roll, with no pity: `nextRoll`
    /// gives a number in `0..<1`, and a second only to pick from several.
    public static func roll(from species: Species, nextRoll: () -> Double) -> [ItemID] {
        finds(from: species).compactMap { find in
            guard nextRoll() * Double(find.oneIn) < 1 else { return nil }
            guard find.itemIDs.count > 1 else { return find.itemIDs.first }
            return find.itemIDs[min(find.itemIDs.count - 1, Int(nextRoll() * Double(find.itemIDs.count)))]
        }
    }
}
