import Foundation

/// Nine bosses, in the world contract §2.8's order with its ids, tiers,
/// leans and weaknesses, and nine lesser species. Statistics per tier are
/// calibration; the lean is always the highest of the three, and every
/// boss's heaviest move carries a tell.
public enum SpeciesRegistry {
    private static func drop(_ id: ItemID, _ perMille: Int, _ minimum: Int = 1, _ maximum: Int = 1) -> DropEntry {
        DropEntry(itemID: id, minimum: minimum, maximum: maximum, perMille: perMille)
    }

    public static let all: [Species] = [
        // Bosses.
        Species(
            id: "anvil", name: "The Anvil", kind: "Construct", tier: 1, biomes: [],
            lean: .maxHit, weakness: .crush, resistances: [.slash, .pierce],
            maxHit: 34, accuracy: 20, defence: 24, hitPoints: 120,
            moves: [EnemyMove(name: "Chain Lash", power: 9),
                    EnemyMove(name: "Hammerfall", power: 14, tell: "The Anvil rears up.")],
            pattern: .heaviestEvery(rounds: 3), escapeThreshold: 30, art: "boss_anvil",
            drops: DropTable(coinsMinimum: 40, coinsMaximum: 90, entries: [
                drop("iron_maul", 250), drop("chain_hauberk", 200), drop("stew", 600, 1, 3),
                drop("strength_draught", 300), drop("tattered_cape", 100)
            ]),
            isBoss: true
        ),
        Species(
            id: "warden", name: "The Drowned Warden", kind: "Revenant", tier: 1, biomes: [],
            lean: .defence, weakness: .pierce, resistances: [.crush, .fire],
            maxHit: 20, accuracy: 22, defence: 36, hitPoints: 140,
            moves: [EnemyMove(name: "Drowned Grip", power: 9),
                    EnemyMove(name: "Tidal Slam", power: 13, tell: "The Warden rises from the water.")],
            pattern: .heaviestEvery(rounds: 3), escapeThreshold: 30, art: "boss_warden",
            drops: DropTable(coinsMinimum: 40, coinsMaximum: 90, entries: [
                drop("ash_spear", 250), drop("chain_coif", 200), drop("stew", 600, 1, 3),
                drop("stoneskin_draught", 300)
            ]),
            isBoss: true
        ),
        Species(
            id: "ash_king", name: "The Ash King", kind: "Sovereign", tier: 2, biomes: [],
            lean: .accuracy, weakness: .fire, resistances: [.crush],
            maxHit: 36, accuracy: 52, defence: 38, hitPoints: 220,
            moves: [EnemyMove(name: "Cinder", power: 14, tell: "The Ash King's eyes flare."),
                    EnemyMove(name: "Ashfall", power: 20, tell: "The Ash King spreads his cloak.")],
            pattern: .heaviestEvery(rounds: 3), escapeThreshold: 50, art: "boss_ash_king",
            drops: DropTable(coinsMinimum: 90, coinsMaximum: 180, entries: [
                drop("ash_king_brand", 120), drop("ember_brand", 250), drop("chain_leggings", 250),
                drop("pie", 500, 1, 2), drop("hawkeye_tonic", 300)
            ]),
            isBoss: true
        ),
        Species(
            id: "cairn_wight", name: "The Cairn Wight", kind: "Wight", tier: 2, biomes: [],
            lean: .defence, weakness: .crush, resistances: [.pierce, .slash],
            maxHit: 38, accuracy: 34, defence: 54, hitPoints: 240,
            moves: [EnemyMove(name: "Chill", power: 13, tell: "The Cairn Wight's breath frosts the air."),
                    EnemyMove(name: "Cairn Crush", power: 19, tell: "The Cairn Wight gathers the cold.")],
            pattern: .heaviestEvery(rounds: 3), escapeThreshold: 50, art: "boss_cairn_wight",
            drops: DropTable(coinsMinimum: 90, coinsMaximum: 180, entries: [
                drop("iron_maul", 250), drop("chain_hauberk", 250), drop("pie", 500, 1, 2),
                drop("stoneskin_draught", 300)
            ]),
            isBoss: true
        ),
        Species(
            id: "reeve", name: "The Iron Reeve", kind: "Knight", tier: 3, biomes: [],
            lean: .maxHit, weakness: .slash, resistances: [.pierce, .fire],
            maxHit: 70, accuracy: 50, defence: 56, hitPoints: 360,
            moves: [EnemyMove(name: "Iron Stroke", power: 20, tell: "The Reeve plants his stance."),
                    EnemyMove(name: "Judgement", power: 30, tell: "The Reeve raises the great blade.")],
            pattern: .heaviestEvery(rounds: 3), escapeThreshold: 70, art: "boss_reeve",
            drops: DropTable(coinsMinimum: 200, coinsMaximum: 400, entries: [
                drop("reeve_hammer", 120), drop("plate_cuirass", 150), drop("abbot_blade", 60),
                drop("pie", 700, 2, 4), drop("strength_draught", 400, 1, 2)
            ]),
            isBoss: true
        ),
        Species(
            id: "pale_hart", name: "The Pale Hart", kind: "Beast", tier: 3, biomes: [],
            lean: .accuracy, weakness: .pierce, resistances: [.slash],
            maxHit: 52, accuracy: 72, defence: 50, hitPoints: 280,
            moves: [EnemyMove(name: "Antler", power: 19),
                    EnemyMove(name: "Pale Charge", power: 28, tell: "The Hart lowers its crown.")],
            pattern: .heaviestEvery(rounds: 2), escapeThreshold: 70, art: "boss_pale_hart",
            drops: DropTable(coinsMinimum: 200, coinsMaximum: 400, entries: [
                drop("hart_spear", 120), drop("plate_helm", 150), drop("pie", 700, 2, 4),
                drop("hawkeye_tonic", 400, 1, 2)
            ]),
            isBoss: true
        ),
        Species(
            id: "moss_witch", name: "The Moss Witch", kind: "Witch", tier: 1, biomes: [],
            lean: .accuracy, weakness: .fire, resistances: [.pierce],
            maxHit: 18, accuracy: 34, defence: 20, hitPoints: 110,
            moves: [EnemyMove(name: "Thorn", power: 8),
                    EnemyMove(name: "Blight", power: 12, tell: "The Witch's eyes go white.")],
            pattern: .heaviestEvery(rounds: 3), escapeThreshold: 30, art: "boss_moss_witch",
            drops: DropTable(coinsMinimum: 40, coinsMaximum: 90, entries: [
                drop("pitch_torch", 300), drop("leather_hood", 250), drop("stew", 600, 1, 3),
                drop("hawkeye_tonic", 300)
            ]),
            isBoss: true
        ),
        Species(
            id: "quarry_king", name: "The Quarry King", kind: "Giant", tier: 2, biomes: [],
            lean: .maxHit, weakness: .slash, resistances: [.crush],
            maxHit: 54, accuracy: 36, defence: 40, hitPoints: 230,
            moves: [EnemyMove(name: "Hew", power: 15, tell: "The Quarry King squares up."),
                    EnemyMove(name: "Quarry Fall", power: 22, tell: "The Quarry King hoists a boulder.")],
            pattern: .heaviestEvery(rounds: 3), escapeThreshold: 50, art: "boss_quarry_king",
            drops: DropTable(coinsMinimum: 90, coinsMaximum: 180, entries: [
                drop("quarry_blade", 250), drop("chain_hauberk", 250), drop("pie", 500, 1, 2),
                drop("strength_draught", 300)
            ]),
            isBoss: true
        ),
        Species(
            id: "drowned_abbot", name: "The Drowned Abbot", kind: "Revenant", tier: 3, biomes: [],
            lean: .defence, weakness: .crush, resistances: [.pierce, .fire],
            maxHit: 50, accuracy: 54, defence: 74, hitPoints: 380,
            moves: [EnemyMove(name: "Litany", power: 18, tell: "The Abbot begins his litany."),
                    EnemyMove(name: "Drowning Bell", power: 27, tell: "The Abbot tolls the bell.")],
            pattern: .heaviestEvery(rounds: 3), escapeThreshold: 70, art: "boss_drowned_abbot",
            drops: DropTable(coinsMinimum: 200, coinsMaximum: 400, entries: [
                drop("reeve_hammer", 100), drop("plate_greaves", 150), drop("pie", 700, 2, 4),
                drop("stoneskin_draught", 400, 1, 2)
            ]),
            isBoss: true
        ),
        // Lesser species, tier one.
        Species(
            id: "moor_bandit", name: "Moor Bandit", kind: "Bandit", tier: 1,
            biomes: ["lowland_moor", "shingle_coast"],
            lean: .accuracy, weakness: .crush, resistances: [.slash],
            maxHit: 8, accuracy: 14, defence: 8, hitPoints: 45,
            moves: [EnemyMove(name: "Cut", power: 6),
                    EnemyMove(name: "Lunge", power: 9, tell: "The bandit crouches low.")],
            pattern: .uniform, escapeThreshold: 5, art: "species_moor_bandit",
            drops: DropTable(coinsMinimum: 2, coinsMaximum: 8, entries: [
                drop("bread", 350, 1, 2), drop("rusted_dirk", 60), drop("moor_cudgel", 60),
                drop("leather_jerkin", 40), drop("strength_draught", 30)
            ]),
            isBoss: false
        ),
        Species(
            id: "bog_zombie", name: "Bog Zombie", kind: "Zombie", tier: 1,
            biomes: ["flooded_causeway", "shingle_coast"],
            lean: .maxHit, weakness: .fire, resistances: [.pierce],
            maxHit: 14, accuracy: 6, defence: 8, hitPoints: 36,
            moves: [EnemyMove(name: "Grasp", power: 7),
                    EnemyMove(name: "Slam", power: 11, tell: "The zombie lurches forward.")],
            pattern: .cycle, escapeThreshold: 5, art: "species_bog_zombie",
            drops: DropTable(coinsMinimum: 1, coinsMaximum: 6, entries: [
                drop("bread", 300, 1, 2), drop("pitch_torch", 60), drop("leather_leggings", 40),
                drop("stoneskin_draught", 30)
            ]),
            isBoss: false
        ),
        Species(
            id: "grove_sprite", name: "Grove Sprite", kind: "Sprite", tier: 1,
            biomes: ["still_grove", "pine_scarp"],
            lean: .defence, weakness: .slash, resistances: [.crush],
            maxHit: 6, accuracy: 9, defence: 14, hitPoints: 28,
            moves: [EnemyMove(name: "Prick", power: 5),
                    EnemyMove(name: "Hex", power: 8, tell: "The sprite's light flares.")],
            pattern: .uniform, escapeThreshold: 8, art: "species_grove_sprite",
            drops: DropTable(coinsMinimum: 2, coinsMaximum: 9, entries: [
                drop("bread", 300, 1, 2), drop("wood_axe", 60), drop("leather_hood", 40),
                drop("hawkeye_tonic", 30)
            ]),
            isBoss: false
        ),
        // Lesser species, tier two.
        Species(
            id: "quarry_ghoul", name: "Quarry Ghoul", kind: "Ghoul", tier: 2,
            biomes: ["basalt_quarry", "pine_scarp"],
            lean: .maxHit, weakness: .pierce, resistances: [.crush],
            maxHit: 24, accuracy: 14, defence: 16, hitPoints: 60,
            moves: [EnemyMove(name: "Claw", power: 12),
                    EnemyMove(name: "Maul", power: 18, tell: "The ghoul's jaw unhinges.")],
            pattern: .heaviestEvery(rounds: 3), escapeThreshold: 20, art: "species_quarry_ghoul",
            drops: DropTable(coinsMinimum: 8, coinsMaximum: 24, entries: [
                drop("stew", 300, 1, 2), drop("ash_spear", 40), drop("chain_coif", 30),
                drop("strength_draught", 60)
            ]),
            isBoss: false
        ),
        Species(
            id: "dark_wizard", name: "Dark Wizard", kind: "Wizard", tier: 2,
            biomes: ["forge_road", "high_fell", "still_grove"],
            lean: .accuracy, weakness: .pierce, resistances: [.fire],
            maxHit: 14, accuracy: 26, defence: 12, hitPoints: 60,
            moves: [EnemyMove(name: "Bolt", power: 11),
                    EnemyMove(name: "Curse", power: 16, tell: "The wizard raises a hand.")],
            pattern: .uniform, escapeThreshold: 22, art: "species_dark_wizard",
            drops: DropTable(coinsMinimum: 10, coinsMaximum: 30, entries: [
                drop("stew", 300, 1, 2), drop("ember_brand", 40), drop("chain_leggings", 30),
                drop("hawkeye_tonic", 60)
            ]),
            isBoss: false
        ),
        Species(
            id: "fell_wolf", name: "Fell Wolf", kind: "Wolf", tier: 2,
            biomes: ["pine_scarp", "high_fell", "lowland_moor"],
            lean: .accuracy, weakness: .fire, resistances: [.slash],
            maxHit: 18, accuracy: 22, defence: 14, hitPoints: 64,
            moves: [EnemyMove(name: "Bite", power: 12),
                    EnemyMove(name: "Pounce", power: 17, tell: "The wolf drops its haunches.")],
            pattern: .cycle, escapeThreshold: 25, art: "species_fell_wolf",
            drops: DropTable(coinsMinimum: 6, coinsMaximum: 20, entries: [
                drop("stew", 300, 1, 2), drop("quarry_blade", 40), drop("chain_hauberk", 30),
                drop("stoneskin_draught", 60)
            ]),
            isBoss: false
        ),
        // Lesser species, tier three.
        Species(
            id: "iron_golem", name: "Iron Golem", kind: "Golem", tier: 3,
            biomes: ["forge_road", "basalt_quarry"],
            lean: .defence, weakness: .fire, resistances: [.slash, .pierce],
            maxHit: 30, accuracy: 20, defence: 40, hitPoints: 120,
            moves: [EnemyMove(name: "Pound", power: 18),
                    EnemyMove(name: "Quake", power: 26, tell: "The golem winds up.")],
            pattern: .heaviestEvery(rounds: 3), escapeThreshold: 40, art: "species_iron_golem",
            drops: DropTable(coinsMinimum: 20, coinsMaximum: 60, entries: [
                drop("pie", 300), drop("ash_king_brand", 20), drop("plate_helm", 25),
                drop("strength_draught", 100)
            ]),
            isBoss: false
        ),
        Species(
            id: "drowned_knight", name: "Drowned Knight", kind: "Knight", tier: 3,
            biomes: ["flooded_causeway", "shingle_coast"],
            lean: .defence, weakness: .crush, resistances: [.slash],
            maxHit: 32, accuracy: 26, defence: 36, hitPoints: 110,
            moves: [EnemyMove(name: "Thrust", power: 17),
                    EnemyMove(name: "Overhead", power: 25, tell: "The knight raises its blade.")],
            pattern: .heaviestEvery(rounds: 2), escapeThreshold: 42, art: "species_drowned_knight",
            drops: DropTable(coinsMinimum: 20, coinsMaximum: 60, entries: [
                drop("pie", 300), drop("reeve_hammer", 20), drop("plate_greaves", 25),
                drop("stoneskin_draught", 100)
            ]),
            isBoss: false
        ),
        Species(
            id: "hart_stalker", name: "Hart Stalker", kind: "Stalker", tier: 3,
            biomes: ["still_grove", "high_fell"],
            lean: .accuracy, weakness: .slash, resistances: [.pierce],
            maxHit: 28, accuracy: 38, defence: 22, hitPoints: 100,
            moves: [EnemyMove(name: "Gore", power: 16),
                    EnemyMove(name: "Charge", power: 24, tell: "The stalker lowers its antlers.")],
            pattern: .uniform, escapeThreshold: 40, art: "species_hart_stalker",
            drops: DropTable(coinsMinimum: 20, coinsMaximum: 60, entries: [
                drop("pie", 300), drop("hart_spear", 20), drop("plate_cuirass", 25),
                drop("hawkeye_tonic", 100)
            ]),
            isBoss: false
        )
    ]

    public static let bosses: [Species] = all.filter(\.isBoss)
    public static let lesser: [Species] = all.filter { !$0.isBoss }

    private static let byID: [SpeciesID: Species] =
        Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    public static func species(_ id: SpeciesID) -> Species? {
        byID[id]
    }

    /// Lesser species that live in `biome` at or below `maximumTier`, in
    /// registry order.
    public static func eligible(biome: String, maximumTier: Int) -> [Species] {
        lesser.filter { $0.biomes.contains(biome) && $0.tier <= maximumTier }
    }
}
