import Foundation
import Testing

@testable import IronroadCore

@Suite("What the road's creatures leave besides their own drops")
struct WildFindsTests {
    private static func species(_ id: SpeciesID) throws -> Species { try #require(SpeciesRegistry.species(id)) }

    @Test("Every find is a real item with a rarity, and none is ledger-side or anything that raises XP")
    func realItems() throws {
        for id in WildFinds.itemIDs {
            let item = try #require(ItemCatalog.item(id), "\(id.rawValue)")
            #expect(ItemCatalog.rarity(of: id) != nil && !item.ledgerSide, "\(id.rawValue)")
        }
        #expect(WildFinds.itemIDs.isDisjoint(with: Barbells.itemIDs.union(SkillCapes.itemIDs)))
        #expect(WildFinds.itemIDs.isDisjoint(with: SkillGearRules.live.itemIDs.union(OutfitLadder.live.itemIDs)))
    }

    /// Ollie's rule for the ladder, and the one a species table may not break:
    /// the phone rolls those from the copy it was built with.
    @Test("No creature's own table names one of them")
    func notInTheTables() {
        for species in SpeciesRegistry.all {
            #expect(WildFinds.itemIDs.isDisjoint(with: species.drops.entries.map(\.itemID)), "\(species.name)")
        }
    }

    @Test("Each piece of gear falls in the country that suits its level, and somewhere")
    func tiers() throws {
        func leaves(_ id: SpeciesID) throws -> Set<ItemID> {
            Set(WildFinds.finds(from: try Self.species(id)).flatMap(\.itemIDs))
        }
        let (moor, quarry, high) = (try leaves("moor_bandit"), try leaves("quarry_ghoul"), try leaves("iron_golem"))
        #expect(moor.contains("sandbag_cosh") && !quarry.contains("sandbag_cosh") && !high.contains("sandbag_cosh"))
        #expect(quarry.contains("hex_bar_halberd") && !moor.contains("hex_bar_halberd"))
        #expect(high.contains("basalt_tower_shield") && !quarry.contains("basalt_tower_shield"))
        #expect(moor.contains("belted_plaid") && quarry.contains("belted_plaid") && high.contains("belted_plaid"))
        let everywhere = Set(SpeciesRegistry.all.flatMap { WildFinds.finds(from: $0) }.flatMap(\.itemIDs))
        #expect(everywhere == WildFinds.itemIDs)
    }

    @Test("A boss carries its own piece far more often than the road does, and only once in its list")
    func bosses() throws {
        let warden = WildFinds.finds(from: try Self.species("warden")).filter { $0.itemIDs.contains("tidewrack_greatsword") }
        #expect(warden == [WildFind(itemIDs: ["tidewrack_greatsword"], oneIn: 8)])
        let golem = WildFinds.finds(from: try Self.species("iron_golem")).filter { $0.itemIDs.contains("tidewrack_greatsword") }
        #expect(golem.map(\.oneIn) == [3_000])
        let axle = SpeciesRegistry.all.filter { WildFinds.finds(from: $0).contains { $0.itemIDs == ["wheelwrights_axle"] } }
        #expect(axle.map(\.id) == ["quarry_king"])
    }

    @Test("One in N is exactly that, each find has its own roll, and junk takes one more to say which")
    func rolls() throws {
        let bandit = try Self.species("moor_bandit")
        let finds = WildFinds.finds(from: bandit)
        #expect(finds.last == WildFind(itemIDs: WildFinds.junk, oneIn: 4))

        #expect(WildFinds.roll(from: bandit) { 0 } == finds.dropLast().flatMap(\.itemIDs) + ["bent_collar_clip"])
        #expect(WildFinds.roll(from: bandit) { 0.999 }.isEmpty)
        // A quarter is not under a quarter, and a sixtieth is not under a sixtieth.
        #expect(WildFinds.roll(from: bandit) { 0.25 }.isEmpty)

        var drawn = 0
        let last = WildFinds.roll(from: bandit) {
            drawn += 1
            return drawn < finds.count ? 0.999 : drawn == finds.count ? 0.24 : 0.999
        }
        #expect(last == ["drowned_hymnal"] && drawn == finds.count + 1)
    }

    @Test("Rarer things fall less often")
    func order() {
        for odds in [WildFinds.gearOneIn, WildFinds.suppliesOneIn] {
            let inOrder = [ItemRarity.common, .uncommon, .rare, .epic].compactMap { odds[$0] }
            #expect(inOrder == inOrder.sorted() && Set(inOrder).count == inOrder.count)
        }
    }

    @Test("A creature's card says them only once it is fully known, and only where gear counts")
    func card() throws {
        func card(won: Int, outfits: OutfitLadder?) throws -> SpeciesCardPayload {
            let built = Compendium.build(
                records: [.init(speciesID: "moor_bandit", fought: won, killed: won, killedYou: 0, dropsSeen: [])], outfits: outfits)
            let sent = try APIJSONCoding.decode(CompendiumPayload.self, from: APIJSONCoding.encode(built))
            return try #require(sent.records.first { $0.speciesID == "moor_bandit" }?.card)
        }
        #expect(try card(won: 5, outfits: .live).finds == WildFinds.finds(from: try Self.species("moor_bandit")))
        #expect(try card(won: 1, outfits: .live).finds == nil)
        #expect(try card(won: 5, outfits: nil).finds == nil)
    }
}
