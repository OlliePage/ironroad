import Foundation
import IronroadCore
import Testing

/// Items moved from a Swift literal into the content file on 14 Oct 2026.
/// This proves the move lost nothing: the catalogue equals the frozen copy,
/// apart from items added since and names changed since, listed here by id.
@Suite("Item catalogue matches its frozen copy")
struct ItemCatalogFixtureTests {
    static let addedSinceFreeze: Set<String> = [
        "stack_pin_dirk", "plate_flail", "braemar_hammer", "fellrunners_spear",
        "whey_shake", "creatine_shake", "whey_lump", "creatine_salts",
        "fortified_whey_shake", "fortified_creatine_shake"
    ]

    /// The seven diary rewards given plainer names on 22 Dec 2026. Only the
    /// name moved, so every other field of theirs is still held to the copy.
    static let renamedSinceFreeze = [
        "knurled_tabard": "Barbell Vest", "twinbell_bracers": "Twin Bell Gloves", "chalked_cape": "Chalk Cape",
        "mile_eaters_leggings": "Marathon Leggings", "summit_hood": "Mountain Hood",
        "tidewater_amulet": "Sea Glass Necklace", "lotus_band": "Lotus Ring"
    ]

    private static func frozenRows() throws -> [[String: Any]] {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/item-catalog-2026-10-14.json")
        return try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [[String: Any]])
    }

    @Test func catalogueMatchesFrozenCopy() throws {
        let renamed = try Self.frozenRows().map { row in
            guard let id = row["id"] as? String, let name = Self.renamedSinceFreeze[id] else { return row }
            return row.merging(["name": name]) { $1 }
        }
        let frozen = try JSONDecoder().decode(
            [ItemDefinition].self, from: JSONSerialization.data(withJSONObject: renamed))
        let current = ItemCatalog.all.filter { !Self.addedSinceFreeze.contains($0.id.rawValue) }
        #expect(current == frozen)
    }

    @Test("Every renamed item has left its old name behind, shares its new one with nothing, and passes both word lists")
    func renamedItems() throws {
        let names = ItemCatalog.all.map { $0.name.lowercased() }
        #expect(Set(names).count == names.count)

        let old = try Self.frozenRows().filter { Self.renamedSinceFreeze[$0["id"] as? String ?? ""] != nil }
            .compactMap { ($0["name"] as? String)?.lowercased() }
        #expect(old.count == Self.renamedSinceFreeze.count)
        #expect(old.filter(names.contains) == [])

        for name in Self.renamedSinceFreeze.values {
            #expect(DisplayCopyPolicy.violations(in: name, tier: .instruction) == [])
            #expect(FightSurfaceStyle.violations(in: name) == [])
        }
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
