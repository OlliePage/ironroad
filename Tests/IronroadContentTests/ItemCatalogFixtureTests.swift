import Foundation
import IronroadCore
import Testing

/// Items moved from a Swift literal into the content file on 14 Oct 2026,
/// and the ten added by 22 December. Every one of them must still equal its
/// frozen copy, in the same order. An item added since needs no line here.
@Suite("Item catalogue matches its frozen copies")
struct ItemCatalogFixtureTests {
    static let copies = ["item-catalog-2026-10-14", "item-catalog-2026-12-22"]

    static func frozen(_ copy: String) throws -> [ItemDefinition] {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(copy).json")
        return try JSONDecoder().decode([ItemDefinition].self, from: Data(contentsOf: url))
    }

    @Test(arguments: copies) func catalogueMatchesFrozenCopy(_ copy: String) throws {
        let frozen = try Self.frozen(copy)
        let ids = Set(frozen.map(\.id))
        let current = ItemCatalog.all.filter { ids.contains($0.id) }
        #expect(current == frozen)
    }
}

@Suite("Item catalogue built from rows")
struct ItemCatalogRowTests {
    @Test func rowsBecomeDefinitionsInPositionOrder() {
        let items = [
            ItemRow(id: "b_axe", position: 2, name: "B Axe", kind: "weapon", slot: "weapon",
                    requirementSkill: "back", requirementLevel: 5, sellPrice: 9, soldInShop: false,
                    assetName: "Item_b_axe"),
            ItemRow(id: "a_bread", position: 1, name: "A Bread", kind: "food", heals: 12, sellPrice: 2,
                    assetName: "Item_a_bread")
        ]
        let moves = [
            ItemMoveRow(itemID: "b_axe", position: 2, name: "Cleave", power: 11, damageType: "slash",
                        staminaCost: 2, staggerPercent: 25),
            ItemMoveRow(itemID: "b_axe", position: 1, name: "Chop", power: 9, damageType: "slash", staminaCost: 1)
        ]
        let built = ItemCatalog.definitions(items: items, moves: moves)
        #expect(built.map(\.id.rawValue) == ["a_bread", "b_axe"])
        #expect(built[0].requirement == nil)
        #expect(built[0].soldInShop)
        #expect(built[1].requirement == EquipRequirement(skill: .back, level: 5))
        #expect(built[1].moves.map(\.name) == ["Chop", "Cleave"])
        #expect(built[1].moves[1].staggerPercent == 25)
        #expect(!built[1].soldInShop)
    }

    @Test func halfARequirementIsNoRequirement() {
        let item = ItemRow(id: "odd", position: 1, name: "Odd", kind: "armour", slot: "head",
                           requirementSkill: "back", sellPrice: 1, assetName: "Item_odd")
        #expect(ItemCatalog.definitions(items: [item], moves: [])[0].requirement == nil)
    }

    @Test func catalogueItemIDsAreTheCatalogue() {
        // The checker's id set is read from `all`; they must stay the same ids.
        #expect(ContentChecker.catalogueItemIDs == Set(ItemCatalog.all.map(\.id.rawValue)))
    }

    @Test func missingSoldInShopDecodesAsTrue() throws {
        let json = #"{"id":"x","name":"X","kind":"food","moves":[],"defence":0,"heals":1,"potionPercent":0,"sellPrice":1,"ledgerSide":false,"assetName":"Item_x","twoHanded":false}"#
        let item = try JSONDecoder().decode(ItemDefinition.self, from: Data(json.utf8))
        #expect(item.soldInShop)
    }

    @Test func notSoldInShopSurvivesEncodingAndDecoding() throws {
        let item = ItemDefinition(id: "drop_only", name: "Drop Only", kind: .armour, slot: .head,
                                  sellPrice: 1, assetName: "Item_drop_only", soldInShop: false)
        let decoded = try JSONDecoder().decode(ItemDefinition.self, from: JSONEncoder().encode(item))
        #expect(decoded == item)
        #expect(!decoded.soldInShop)
    }
}
