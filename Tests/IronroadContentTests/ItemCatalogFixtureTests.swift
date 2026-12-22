import Foundation
import IronroadCore
import Testing

/// Items moved from a Swift literal into the content file on 14 Oct 2026.
/// This proves the move lost nothing: the catalogue equals the frozen copy,
/// apart from items added since and outfit pieces that changed what they ask
/// for, all of which must be listed here by name.
@Suite("Item catalogue matches its frozen copy")
struct ItemCatalogFixtureTests {
    static let addedSinceFreeze: Set<String> = [
        "stack_pin_dirk", "plate_flail", "braemar_hammer", "fellrunners_spear",
        "whey_shake", "creatine_shake", "whey_lump", "creatine_salts",
        "fortified_whey_shake", "fortified_creatine_shake",
        "leather_palm_guards", "plate_gauntlets", "plate_sabatons",
        "ironbound_headguard", "strongmans_harness", "quilted_knee_wraps", "knurled_gauntlets", "wooden_heeled_boots",
        "blackiron_helm", "blackiron_cuirass", "blackiron_greaves", "blackiron_gauntlets", "blackiron_sabatons"
    ]
    /// They asked for Endurance, Flexibility or nothing. Lifting outfits ask
    /// for the same level in any lifting skill (EP15).
    static let nowAskForAnyLifting: Set<String> = [
        "leather_hood", "leather_jerkin", "leather_leggings", "wayfarer_boots",
        "plate_helm", "plate_cuirass", "plate_greaves"
    ]

    @Test func catalogueMatchesFrozenCopy() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/item-catalog-2026-10-14.json")
        let frozen = try JSONDecoder().decode([ItemDefinition].self, from: Data(contentsOf: url))
        let current = ItemCatalog.all.filter { !Self.addedSinceFreeze.contains($0.id.rawValue) }
        #expect(current == frozen.map { item in
            guard Self.nowAskForAnyLifting.contains(item.id.rawValue) else { return item }
            return ItemDefinition(
                id: item.id, name: item.name, kind: item.kind, slot: item.slot,
                requirement: .anyLifting(level: item.requirement?.level ?? 1), setID: item.setID, moves: item.moves,
                defence: item.defence, heals: item.heals, potion: item.potion, potionPercent: item.potionPercent,
                sellPrice: item.sellPrice, ledgerSide: item.ledgerSide, assetName: item.assetName,
                twoHanded: item.twoHanded, soldInShop: item.soldInShop)
        })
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
