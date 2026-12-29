import Foundation
import Testing

@testable import IronroadCore

/// `fi-progression-loot-sources`: the odds are a proposal, so these hold what
/// must stay true of any table put in its place, and not its numbers.
@Suite("What a won fight may leave of the outfits")
struct FightGearTests {
    private static func species(_ id: SpeciesID) throws -> Species { try #require(SpeciesRegistry.species(id)) }

    @Test("Every creature has odds, and never likelier for the better grade")
    func everyCreature() {
        for species in SpeciesRegistry.all {
            let odds = FightGearOdds.proposed.grades(for: species).map(\.perMille)
            #expect(!odds.isEmpty && odds.allSatisfy { $0 > 0 } && odds.reduce(0, +) <= 1_000, "\(species.name)")
            #expect(odds == odds.sorted(by: >), "\(species.name)")
        }
    }

    @Test("One roll says whether there is a piece and its grade, and the other which piece")
    func rolls() throws {
        let odds = FightGearOdds(rows: [.init(isBoss: true, tier: 1, perMille: [.early: 80, .mid: 20])])
        let (anvil, bandit) = (try Self.species("anvil"), try Self.species("moor_bandit"))
        func find(_ findRoll: Double, _ pickRoll: Double) -> ItemID? {
            odds.find(from: anvil, in: .live, findRoll: findRoll, pickRoll: pickRoll)
        }
        #expect(find(0, 0) == "leather_hood")
        #expect(find(0.079, 0.999) == "wayfarer_boots")
        #expect(find(0.081, 0) == "ironbound_headguard")
        #expect(find(0.099, 0.5) == "quilted_knee_wraps")
        #expect(find(0.101, 0) == nil)
        #expect(odds.find(from: bandit, in: .live, findRoll: 0, pickRoll: 0) == nil)
    }

    /// Prayer and Endurance gear comes only from its own kind of workout, and
    /// nothing that pays XP by itself may come from a fight.
    @Test("Nothing else that touches real-life XP comes from a creature")
    func outfitsAlone() {
        for species in SpeciesRegistry.all {
            let table = Set(species.drops.entries.map(\.itemID))
            #expect(table.isDisjoint(with: SkillGearRules.live.itemIDs), "\(species.name)")
            #expect(table.allSatisfy { ItemCatalog.item($0)?.ledgerSide == false }, "\(species.name)")
        }
    }

    @Test("The road holds what stepped out on that leg, what lives at the den, and the region's boss")
    func road() throws {
        let (bandit, anvil) = (try Self.species("moor_bandit"), try Self.species("anvil"))
        let (wolf, warden) = (try Self.species("fell_wolf"), try Self.species("warden"))
        func holds(_ species: Species, _ leg: Int, walk: Int64 = 1, in region: String = "lowlands") -> Bool {
            Journey.roadHolds(species, regionID: region, leg: leg, ordinal: walk)
        }
        // The Lowlands' first walk meets a bandit on leg 7. The den is leg 8.
        #expect(holds(bandit, 7) && holds(bandit, 8) && holds(anvil, 11))
        #expect(!holds(bandit, 7, walk: 2), "nothing steps out on the second walk")
        #expect(!holds(bandit, 6) && !holds(bandit, 11) && !holds(anvil, 8) && !holds(bandit, 12))
        #expect(!holds(wolf, 8), "no wolf lives on this moor")
        #expect(!holds(warden, 11), "another region's boss")
        #expect(!holds(anvil, 11, in: "nowhere"))
    }

    @Test("A creature's card shows what a win really leaves")
    func card() throws {
        let golem = try Self.species("iron_golem")
        func card(won: Int, outfits: OutfitLadder?) throws -> SpeciesCardPayload {
            let built = Compendium.build(
                records: [.init(speciesID: golem.id, fought: won, killed: won, killedYou: 0, dropsSeen: [])], outfits: outfits)
            let sent = try APIJSONCoding.decode(CompendiumPayload.self, from: APIJSONCoding.encode(built))
            return try #require(sent.records.first { $0.speciesID == golem.id.rawValue }?.card)
        }
        let old = try card(won: 5, outfits: nil)
        #expect(old.dropTable == golem.drops && old.gear == nil)
        #expect(golem.drops.entries.contains { $0.itemID == "plate_helm" })

        let known = try card(won: 5, outfits: .live)
        #expect(known.dropTable?.entries == golem.drops.entries.filter { $0.itemID != "plate_helm" })
        #expect(known.gear?.map(\.grade) == ["Plate"])
        #expect(known.gear?.first?.itemIDs == OutfitLadder.live.pieces(in: .late).map(\.id))
        #expect(try card(won: 1, outfits: .live).gear == nil, "not before everything else is known")
    }
}
