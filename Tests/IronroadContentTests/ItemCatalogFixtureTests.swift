import Foundation
import IronroadCore
import Testing

/// Items moved from a Swift literal into the content file on 14 Oct 2026,
/// and the ten added by 22 December. Every one of them must still equal its
/// frozen copy, in the same order, apart from what changed on purpose since,
/// listed here by id. An item added since needs no line here.
@Suite("Item catalogue matches its frozen copies")
struct ItemCatalogFixtureTests {
    static let copies = ["item-catalog-2026-10-14", "item-catalog-2026-12-22"]

    /// They asked for Endurance, Flexibility or nothing. Lifting outfits ask
    /// for the same level in any lifting skill (EP15).
    static let nowAskForAnyLifting: Set<String> = [
        "leather_hood", "leather_jerkin", "leather_leggings", "wayfarer_boots",
        "plate_helm", "plate_cuirass", "plate_greaves"
    ]

    /// The seven diary rewards given plainer names on 22 Dec 2026, and the three
    /// visitors' keepsakes that took their givers' new names on 28 Dec 2026. Only
    /// the name moved, so every other field of theirs is still held to the copy.
    static let renamedSinceFreeze = [
        "knurled_tabard": "Barbell Vest", "twinbell_bracers": "Twin Bell Gloves", "chalked_cape": "Chalk Cape",
        "mile_eaters_leggings": "Marathon Leggings", "summit_hood": "Mountain Hood",
        "tidewater_amulet": "Sea Glass Necklace", "lotus_band": "Lotus Ring",
        "quarryman_ring": "Waller's Ring", "ironbelly_sash": "Gatepost Sash", "willow_wreath": "Withy Wreath"
    ]

    private static func frozenRows(_ copy: String) throws -> [[String: Any]] {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(copy).json")
        return try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [[String: Any]])
    }

    /// A copy as it stands today: its rows, with the changes above made.
    static func frozen(_ copy: String) throws -> [ItemDefinition] {
        let rows = try frozenRows(copy).map { row in
            guard let id = row["id"] as? String else { return row }
            var row = row
            if let name = renamedSinceFreeze[id] { row["name"] = name }
            if nowAskForAnyLifting.contains(id) {
                let level = (row["requirement"] as? [String: Any])?["level"] as? Int ?? 1
                row["requirement"] = ["anyLifting": true, "level": level] as [String: Any]
            }
            return row
        }
        return try JSONDecoder().decode([ItemDefinition].self, from: JSONSerialization.data(withJSONObject: rows))
    }

    @Test(arguments: copies) func catalogueMatchesFrozenCopy(_ copy: String) throws {
        let frozen = try Self.frozen(copy)
        let ids = Set(frozen.map(\.id))
        let current = ItemCatalog.all.filter { ids.contains($0.id) }
        #expect(current == frozen)
    }

    @Test("Every renamed item has left its old name behind, shares its new one with nothing, and passes both word lists")
    func renamedItems() throws {
        let names = ItemCatalog.all.map { $0.name.lowercased() }
        #expect(Set(names).count == names.count)

        let old = try Self.frozenRows("item-catalog-2026-10-14").filter { Self.renamedSinceFreeze[$0["id"] as? String ?? ""] != nil }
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

    @Test func aRowCanAskForAnyLiftingSkill() {
        let item = ItemRow(id: "outfit", position: 1, name: "Outfit", kind: "armour", slot: "head",
                           requirementSkill: "any_lifting", requirementLevel: 20, sellPrice: 1, assetName: "Item_outfit")
        #expect(ItemCatalog.definitions(items: [item], moves: [])[0].requirement == .anyLifting(level: 20))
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
