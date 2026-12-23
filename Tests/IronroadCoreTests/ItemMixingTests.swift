import Foundation
import Testing
@testable import IronroadCore

@Suite("Inventory mixing")
struct ItemMixingTests {
    @Test("Approved ingredients and every shake variant have catalogue identities")
    func registeredItems() {
        for id in ["whey_shake", "creatine_shake", "whey_lump", "creatine_salts", "fortified_whey_shake", "fortified_creatine_shake"] {
            #expect(ItemCatalog.item(ItemID(rawValue: id)) != nil, "Missing approved mixing item: \(id)")
        }
    }

    @Test("Four data recipes are commutative and all items are safe workout-only identities")
    func recipes() {
        let book = ItemRecipeBook.builtIn
        #expect(book.recipes.count == 4)
        #expect(book.problems(items: ItemCatalog.all).isEmpty)
        #expect(book.recipe(first: "creatine_salts", second: "whey_shake")?.outputID == "creatine_shake")
        #expect(book.recipe(first: "whey_shake", second: "creatine_salts")?.outputID == "creatine_shake")
        #expect(book.recipe(first: "fortified_whey_shake", second: "whey_lump") == nil)
        #expect(book.recipe(first: "whey_shake", second: "stew") == nil)
    }

    @Test("The raw ingredients are what the recipes need and none of them makes")
    func rawIngredients() {
        #expect(ItemRecipeBook.builtIn.rawIngredientIDs == ["whey_shake", "whey_lump", "creatine_salts"])
        #expect(ItemRecipeBook(recipes: []).rawIngredientIDs.isEmpty)
    }

    @Test("Workout provenance must cover every ingredient through the recipe graph before activation")
    func provenanceGate() {
        let book = ItemRecipeBook.builtIn
        #expect(!book.available(workoutItemIDs: []))
        #expect(!book.available(workoutItemIDs: ["whey_shake", "creatine_salts"]))
        #expect(book.available(workoutItemIDs: ["whey_shake", "creatine_salts", "whey_lump"]))
        // Every ingredient has a workout-drop row now, so only the server's switch holds mixing off.
        #expect(book.available(workoutItemIDs: ItemRecipeBook.workoutIngredientIDs))
    }

    @Test("Old servers do not advertise mixing")
    func oldServer() throws {
        let bag = try APIJSONCoding.decode(BagPayload.self, from: Data(#"{"stacks":[],"worn":[],"coins":0}"#.utf8))
        #expect(!bag.mixingAvailable)
        let encoded = try APIJSONCoding.encode(bag)
        let object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(Set(object.keys) == ["stacks", "worn", "coins"])
        let enabled = bag.withMixingAvailable(true)
        #expect(try APIJSONCoding.decode(BagPayload.self, from: APIJSONCoding.encode(enabled)).mixingAvailable)
    }
    @Test("Content checking refuses duplicate pairs and ingredients that could come from fights or shops")
    func unsafeContent() throws {
        var document = try JSONDecoder().decode(ContentDocument.self, from: Data(BuiltInContent.json.utf8))
        let original = try #require(document.recipes.first)
        document.recipes.append(ItemRecipe(id: "duplicate-pair", inputs: original.inputs, outputID: original.outputID, message: "Duplicate."))
        #expect(ContentChecker.problems(in: document).contains { $0.table == "item_recipe" })
        document.recipes.removeLast()
        let id = try #require(document.items.firstIndex { $0.id == "whey_lump" })
        document.items[id].soldInShop = true
        #expect(ContentChecker.problems(in: document).contains { $0.table == "item_recipe" })
    }
}
