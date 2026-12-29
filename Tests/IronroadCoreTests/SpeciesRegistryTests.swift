import Testing

@testable import IronroadCore

@Suite("Species registry")
struct SpeciesRegistryTests {

    @Test("Nine bosses keep the world contract's ids, tiers, leans and weaknesses")
    func bossesMatchTheContract() {
        let expected: [(String, Int, Lean, DamageType)] = [
            ("anvil", 1, .maxHit, .crush), ("warden", 1, .defence, .pierce),
            ("ash_king", 2, .accuracy, .fire), ("cairn_wight", 2, .defence, .crush),
            ("reeve", 3, .maxHit, .slash), ("pale_hart", 3, .accuracy, .pierce),
            ("moss_witch", 1, .accuracy, .fire), ("quarry_king", 2, .maxHit, .slash),
            ("drowned_abbot", 3, .defence, .crush)
        ]
        let bosses = SpeciesRegistry.bosses
        #expect(bosses.count == 9)
        for (index, row) in expected.enumerated() {
            #expect(bosses[index].id.rawValue == row.0)
            #expect(bosses[index].tier == row.1)
            #expect(bosses[index].lean == row.2)
            #expect(bosses[index].weakness == row.3)
            #expect(bosses[index].isBoss)
        }
    }

    /// W-BOSS-04. `WorldRegistry.bosses` is emitted from the world contract's
    /// §2.8 table, which the world generator picks each region's boss from;
    /// the fight reads this registry. A drift between them would put a boss on
    /// the road that fights as a different creature.
    @Test("The world contract's bosses are the registry's bosses, field for field")
    func worldBossesAreRegistryBosses() {
        #expect(SpeciesRegistry.bosses.map(\.id.rawValue) == WorldRegistry.bosses.map(\.id))
        for (world, species) in zip(WorldRegistry.bosses, SpeciesRegistry.bosses) {
            #expect(species.name == world.name, "\(world.id)")
            #expect(species.tier == world.tier, "\(world.id)")
            #expect(species.lean.rawValue == world.lean, "\(world.id)")
            #expect(species.weakness?.rawValue == world.weakness, "\(world.id)")
            #expect(species.art == world.art, "\(world.id)")
        }
    }

    /// W-BOSS-04's other half. A den's species is drawn by its place in this
    /// list (§4.10), so a species added or moved here needs a new generator
    /// version: change `contract.py` and rerun `emit_swift_registry.py`.
    @Test("The world contract's species are the registry's, in its order")
    func worldSpeciesAreRegistrySpecies() {
        #expect(SpeciesRegistry.all.map {
            WorldSpecies(id: $0.id.rawValue, tier: $0.tier, biomes: $0.biomes, isBoss: $0.isBoss)
        } == WorldRegistry.species)
    }

    @Test("Every tier's bosses cover all three leans")
    func tiersCoverLeans() {
        for tier in 1...3 {
            let leans = Set(SpeciesRegistry.bosses.filter { $0.tier == tier }.map(\.lean))
            #expect(leans == Set(Lean.allCases), "tier \(tier)")
        }
    }

    @Test("A species leans on its highest statistic and never resists its weakness",
          arguments: SpeciesRegistry.all)
    func leanIsHighest(species: Species) {
        let highest: Lean
        if species.maxHit >= species.accuracy && species.maxHit >= species.defence {
            highest = .maxHit
        } else if species.accuracy >= species.defence {
            highest = .accuracy
        } else {
            highest = .defence
        }
        #expect(species.lean == highest)
        #expect(species.weakness.map { species.resistances.contains($0) } == false)
        // Only a former self wears armour or lends a move a figure of its own.
        #expect(species.armourDefence == nil && species.moves.allSatisfy { $0.maxHit == nil })
        #expect(species.hitPoints > 0 && (2...3).contains(species.moves.count))
        #expect(species.escapeThreshold >= 0)
    }

    @Test("Every boss's heaviest move carries a tell, and no tell contains a digit",
          arguments: SpeciesRegistry.all)
    func tells(species: Species) {
        let heaviest = species.moves.max { $0.power < $1.power }!
        if species.isBoss {
            #expect(heaviest.tell != nil, "\(species.id.rawValue)")
        }
        for move in species.moves {
            if let tell = move.tell {
                let hasDigit = tell.contains(where: \.isNumber)
                #expect(!hasDigit, "\(tell)")
                #expect(tell.hasSuffix("."), "\(tell)")
            }
        }
    }

    @Test("Lesser species name biomes; bosses name none; every biome has something to meet")
    func biomes() {
        for species in SpeciesRegistry.lesser {
            #expect(!species.biomes.isEmpty, "\(species.id.rawValue)")
        }
        for boss in SpeciesRegistry.bosses {
            #expect(boss.biomes.isEmpty, "\(boss.id.rawValue)")
        }
        for biome in ["lowland_moor", "basalt_quarry", "pine_scarp", "flooded_causeway",
                      "shingle_coast", "still_grove", "forge_road", "high_fell"] {
            #expect(!SpeciesRegistry.eligible(biome: biome, maximumTier: 3).isEmpty, "\(biome)")
        }
        #expect(SpeciesRegistry.eligible(biome: "lowland_moor", maximumTier: 1).allSatisfy { $0.tier == 1 })
    }

    @Test("Every drop names a catalogue item and every id is unique")
    func drops() {
        let ids = SpeciesRegistry.all.map(\.id)
        #expect(Set(ids).count == ids.count)
        for species in SpeciesRegistry.all {
            #expect(species.drops.coinsMinimum <= species.drops.coinsMaximum)
            for entry in species.drops.entries {
                #expect(ItemCatalog.item(entry.itemID) != nil, "\(species.id.rawValue) drops \(entry.itemID.rawValue)")
                #expect(entry.minimum >= 1 && entry.minimum <= entry.maximum)
                #expect((1...1_000).contains(entry.perMille))
            }
        }
    }
}
