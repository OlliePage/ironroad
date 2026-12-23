import Foundation

/// Content rows, compiled from the editable item_recipe / item_recipe_input tables.
public struct ItemRecipe: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let inputs: [ItemStack]
    public let outputID: ItemID
    public let outputQuantity: Int
    public let message: String

    public init(id: String, inputs: [ItemStack], outputID: ItemID, outputQuantity: Int = 1, message: String) {
        self.id = id; self.inputs = inputs; self.outputID = outputID
        self.outputQuantity = outputQuantity; self.message = message
    }
}

public struct ItemRecipeBook: Sendable {
    public let recipes: [ItemRecipe]
    public init(recipes: [ItemRecipe]) { self.recipes = recipes }
    public static let builtIn: Self = {
        let document = try! JSONDecoder().decode(ContentDocument.self, from: Data(BuiltInContent.json.utf8))
        return Self(recipes: document.recipes)
    }()
    public func uses(_ id: ItemID) -> Bool { recipes.contains { $0.inputs.contains { $0.itemID == id } } }
    public func recipe(first: ItemID, second: ItemID) -> ItemRecipe? {
        let ids = [first.rawValue, second.rawValue].sorted()
        return recipes.first { $0.inputs.count == 2 && $0.inputs.map(\.itemID.rawValue).sorted() == ids }
    }
    /// Everything mixing takes or makes.
    public var itemIDs: Set<ItemID> { Set(recipes.flatMap { $0.inputs.map(\.itemID) + [$0.outputID] }) }
    /// What the recipes need and none of them makes, so a workout has to supply it.
    public var rawIngredientIDs: Set<ItemID> {
        Set(recipes.flatMap { $0.inputs.map(\.itemID) }).subtracting(recipes.map(\.outputID))
    }
    /// Ingredients must be reachable from concrete workout-drop rows. Outputs
    /// can feed later recipes; no fight, shop or QA grant counts as provenance.
    public func available(workoutItemIDs: Set<ItemID>) -> Bool {
        guard !recipes.isEmpty else { return false }
        var reachable = workoutItemIDs
        var changed = true
        while changed {
            changed = false
            for recipe in recipes where recipe.inputs.allSatisfy({ reachable.contains($0.itemID) }) {
                if reachable.insert(recipe.outputID).inserted { changed = true }
            }
        }
        return recipes.allSatisfy { $0.inputs.allSatisfy { reachable.contains($0.itemID) } }
    }
    public static var workoutIngredientIDs: Set<ItemID> {
        Set(SessionDropTable.default.entries.compactMap(\.itemID)
            + GearDropTable.builtInWithIngredients.entries.map(\.itemID))
    }
    public func problems(items: [ItemDefinition]) -> [String] {
        let registered = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        var ids: Set<String> = []
        var pairs: Set<String> = []
        return recipes.flatMap { recipe -> [String] in
            var issues: [String] = []
            if recipe.id.isEmpty || !ids.insert(recipe.id).inserted { issues.append("Duplicate or empty recipe id") }
            let pair = recipe.inputs.map(\.itemID.rawValue).sorted().joined(separator: "|")
            if recipe.inputs.count != 2 || !pairs.insert(pair).inserted { issues.append("Recipe needs a unique pair of inputs") }
            if Set(recipe.inputs.map(\.itemID)).count != 2 { issues.append("Recipe inputs must be distinct") }
            if recipe.outputQuantity < 1 || recipe.outputQuantity > 1_000_000 || recipe.message.isEmpty { issues.append("Invalid output or result sentence") }
            for input in recipe.inputs where input.quantity < 1 || input.quantity > 1_000_000 { issues.append("Invalid input quantity") }
            for id in recipe.inputs.map(\.itemID) + [recipe.outputID] {
                guard let item = registered[id] else { issues.append("Unknown item \(id.rawValue)"); continue }
                if !item.ledgerSide || item.soldInShop || item.slot != nil { issues.append("Mixing items must be workout-only and not equippable") }
            }
            if recipe.inputs.contains(where: { $0.itemID == recipe.outputID }) { issues.append("Recipe cannot produce its input") }
            return issues.map { "\(recipe.id): \($0)" }
        }
    }
}

public struct ItemMixRequest: Codable, Equatable, Sendable {
    public let requestID: String
    public let firstItemID: ItemID
    public let secondItemID: ItemID
    public init(requestID: String, firstItemID: ItemID, secondItemID: ItemID) {
        self.requestID = requestID; self.firstItemID = firstItemID; self.secondItemID = secondItemID
    }
}

public struct ItemMixResponse: Codable, Equatable, Sendable {
    public let bag: BagPayload
    public let recipeID: String?
    public let output: ItemStack?
    public let message: String
    public let duplicate: Bool
    public init(bag: BagPayload, recipeID: String?, output: ItemStack?, message: String, duplicate: Bool) {
        self.bag = bag; self.recipeID = recipeID; self.output = output; self.message = message; self.duplicate = duplicate
    }
}
