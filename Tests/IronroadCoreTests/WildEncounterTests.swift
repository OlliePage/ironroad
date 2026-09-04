import Testing

@testable import IronroadCore

@Suite("Wild encounters")
struct WildEncounterTests {

    @Test("The same spend rolls the same encounter")
    func deterministic() {
        let a = WildEncounter.roll(regionSeed: 42, legID: "moor_gate_grey_cairn", spendOrdinal: 3,
                                   biome: "lowland_moor", regionTier: 2, ratePerMille: 1_000)
        let b = WildEncounter.roll(regionSeed: 42, legID: "moor_gate_grey_cairn", spendOrdinal: 3,
                                   biome: "lowland_moor", regionTier: 2, ratePerMille: 1_000)
        #expect(a != nil && a == b)
    }

    @Test("A rate of zero never rolls anything; an unknown biome never does either")
    func nothing() {
        for ordinal in Int64(0)..<200 {
            #expect(WildEncounter.roll(regionSeed: 1, legID: "leg", spendOrdinal: ordinal,
                                       biome: "lowland_moor", regionTier: 3, ratePerMille: 0) == nil)
            #expect(WildEncounter.roll(regionSeed: 1, legID: "leg", spendOrdinal: ordinal,
                                       biome: "the_moon", regionTier: 3, ratePerMille: 1_000) == nil)
        }
    }

    @Test("A certain roll always meets something that lives there at or below the tier")
    func eligibility() {
        for ordinal in Int64(0)..<200 {
            let id = WildEncounter.roll(regionSeed: 9, legID: "leg", spendOrdinal: ordinal,
                                        biome: "pine_scarp", regionTier: 1, ratePerMille: 1_000)
            let species = SpeciesRegistry.species(id!)!
            #expect(species.biomes.contains("pine_scarp"))
            #expect(species.tier <= 1)
            #expect(!species.isBoss)
        }
    }

    @Test("The rate is honoured across many spends")
    func rate() {
        var met = 0
        for ordinal in Int64(0)..<2_000 {
            if WildEncounter.roll(regionSeed: 5, legID: "leg", spendOrdinal: ordinal,
                                  biome: "high_fell", regionTier: 3, ratePerMille: 250) != nil {
                met += 1
            }
        }
        #expect((400...600).contains(met), "met \(met) of 2000 at 250 per mille")
    }
}
