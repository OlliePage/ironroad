import Foundation
import GRDB
import IronroadCore
import IronroadServer

public enum SQLiteItemMixStoreError: Error { case invalidRequest, invalidRecipes }

/// One writer transaction owns both debits, the output and its retry receipt.
/// It has no XP, Kinetics, drop-roll or decay dependency.
public struct SQLiteItemMixStore: ItemMixStore {
    private let database: IronroadDatabase
    private let recipes: ItemRecipeBook
    public init(database: IronroadDatabase, recipes: ItemRecipeBook = .builtIn) {
        self.database = database; self.recipes = recipes
    }
    public func mix(_ request: ItemMixRequest, at date: Date, for user: UserID) async throws -> ItemMixResult {
        guard UUID(uuidString: request.requestID) != nil, date.timeIntervalSince1970.isFinite,
              [request.firstItemID, request.secondItemID].allSatisfy({ !$0.rawValue.isEmpty && $0.rawValue.utf8.count <= 128 })
        else { throw SQLiteItemMixStoreError.invalidRequest }
        guard recipes.problems(items: ItemCatalog.all).isEmpty else { throw SQLiteItemMixStoreError.invalidRecipes }
        let pair = [request.firstItemID.rawValue, request.secondItemID.rawValue].sorted()
        let operationID = request.requestID.lowercased()
        return try await database.writer.write { db in
            if let row = try Row.fetchOne(db, sql: "SELECT * FROM item_mix_operation WHERE user_id = ? AND request_id = ?",
                                         arguments: [user.rawValue, operationID]) {
                guard row["first_item_id"] as String == pair[0], row["second_item_id"] as String == pair[1] else { return .requestConflict }
                let original = try APIJSONCoding.decode(ItemMixResponse.self, from: Data((row["response_json"] as String).utf8))
                return .mixed(ItemMixResponse(bag: try bagReadBag(db, for: user), recipeID: original.recipeID,
                    output: original.output, message: original.message, duplicate: true))
            }
            let recipe = recipes.recipe(first: request.firstItemID, second: request.secondItemID)
            if let recipe {
                for input in recipe.inputs {
                    let held = try Int.fetchOne(db, sql: "SELECT quantity FROM bag_item WHERE user_id = ? AND item_id = ?",
                                                arguments: [user.rawValue, input.itemID.rawValue]) ?? 0
                    guard held >= input.quantity else { return .insufficientIngredients }
                }
                for input in recipe.inputs {
                    try bagAdjust(db, item: input.itemID, by: -input.quantity, at: date, for: user)
                }
                try bagAdjust(db, item: recipe.outputID, by: recipe.outputQuantity, at: date, for: user)
            }
            let response = ItemMixResponse(bag: try bagReadBag(db, for: user), recipeID: recipe?.id,
                output: recipe.map { ItemStack(itemID: $0.outputID, quantity: $0.outputQuantity) },
                message: recipe?.message ?? "Nothing interesting happens.", duplicate: false)
            let json = String(decoding: try APIJSONCoding.encode(response), as: UTF8.self)
            try db.execute(sql: """
                INSERT INTO item_mix_operation (user_id, request_id, first_item_id, second_item_id, response_json, mixed_at)
                VALUES (?, ?, ?, ?, ?, ?)
                """, arguments: [user.rawValue, operationID, pair[0], pair[1], json, date.timeIntervalSince1970])
            return .mixed(response)
        }
    }
}
