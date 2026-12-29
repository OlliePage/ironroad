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

    // MARK: On the road (fi-wild-encounters)

    /// Written down, not worked out: nothing records a met creature, so a
    /// change to the seed, a leg's id, the rate or the stream would change
    /// what players are said to have met on walks they have already taken.
    @Test("What the Lowlands' road holds on each walk never changes")
    func lowlandsNeverChange() {
        let expected: [Int64: [Int]] = [
            1: [1, 7], 2: [], 3: [2], 4: [], 5: [], 6: [3], 7: [9], 8: [], 9: [], 10: [1], 11: [4, 10], 12: []
        ]
        for (ordinal, legs) in expected {
            let met = (0...12).filter {
                Journey.wildEncounter(regionID: "lowlands", leg: $0, ordinal: ordinal) != nil
            }
            #expect(met == legs, "walk \(ordinal)")
        }
        #expect(Journey.wildEncounter(regionID: "lowlands", leg: 7, ordinal: 1) == "moor_bandit")
    }

    @Test("With every roll landing, the den's road and the boss's stay clear, and a region with no wilds is quiet")
    func densAndBossesHoldTheirOwn() {
        var constants = Journey.Constants.default
        constants.regionWilds["lowlands"]?.encounterPerMille = 1_000
        func met(_ constants: Journey.Constants) -> [Int] {
            (0...12).filter {
                Journey.wildEncounter(regionID: "lowlands", leg: $0, ordinal: 1, constants: constants) != nil
            }
        }
        #expect(met(constants) == [1, 2, 3, 4, 5, 6, 7, 9, 10])
        constants.regionWilds = [:]
        #expect(met(constants) == [])
    }

    /// `wd-shortcuts`: the end of a short cut may lie in other country.
    @Test("A short cut rolls for the country it crosses, not for the end of the road it goes round")
    func aShortcutRollsWhereItIs() {
        var constants = Journey.Constants.default
        constants.regionWilds["lowlands"]?.encounterPerMille = 0
        constants.regionWilds["lowlands"]?.legCountry = [
            4: Journey.Wilds.Country(biome: "lowland_moor", encounterPerMille: 1_000)]
        func met(from stop: Int?) -> SpeciesID? {
            Journey.wildEncounter(regionID: "lowlands", leg: 4, from: stop, ordinal: 1, constants: constants)
        }
        #expect(met(from: nil) != nil && met(from: 3) == met(from: nil))
        #expect(met(from: 1) == nil)
    }

    private static let malformed: [Journey.Wilds] = {
        func spoiled(_ change: (inout Journey.Wilds) -> Void) -> Journey.Wilds {
            var wilds = Journey.Wilds.lowlands
            change(&wilds)
            return wilds
        }
        return [
            spoiled { $0.legIDs[3] = nil },
            spoiled { $0.legIDs[12] = "past_the_end" },
            spoiled { $0.legIDs[3] = "gate_banner" },
            spoiled { $0.encounterPerMille = 1_001 },
            spoiled { $0.biome = "the_moon" }
        ]
    }()

    @Test("A road no roll could use is refused when the server starts", arguments: malformed)
    func malformedWildsAreRejected(wilds: Journey.Wilds) {
        let constants = Journey.Constants(regionWilds: ["lowlands": wilds])
        #expect(throws: Journey.Constants.ValidationError.invalidWilds(regionID: "lowlands")) {
            try constants.validate()
        }
    }
}
