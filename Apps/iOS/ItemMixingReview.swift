#if DEBUG
import Foundation
import IronroadCore
import OSLog

/// An explicitly requested, server-free review fixture. Only the bag uses
/// injected reads/writes; no real economy, grant endpoint or drop odds exist.
@MainActor
enum ItemMixingReview {
    static var requested: Bool {
        let arguments = CommandLine.arguments
        return arguments.contains("--ironroad-ui-smoke") && arguments.contains("--ironroad-inventory-review")
            && arguments.contains("--ironroad-mixing-review")
    }
    nonisolated static func trace(_ message: String) {
        Logger(subsystem: "ironroad.mixing.review", category: "fixture").notice("\(message, privacy: .public)")
    }
    static func store(settings: ConnectionSettings) -> PhoneBagStore {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("MixingReview-" + UUID().uuidString)
        let inventory = Inventory()
        trace("Create fixture store; configured=\(settings.configuration != nil)")
        return PhoneBagStore(settings: settings,
            cache: ReadSnapshotCache<BagPayload>(kind: "mixing-review", rootURL: root) { _ = try BagInventoryProjection.rows($0) },
            fetchBag: { _, _ in await inventory.bag() },
            mixItems: { _, _, _, request in try await inventory.mix(request) },
            mixStorage: .init(directory: root.appendingPathComponent("intent")))
    }
    private actor Inventory {
        var quantities: [ItemID: Int] = ["whey_shake": 1, "creatine_salts": 1, "whey_lump": 1]
        var completed: [String: ItemMixResponse] = [:]
        func bag() -> BagPayload {
            ItemMixingReview.trace("Read fixture bag; items=\(quantities.count)")
            return BagPayload(stacks: quantities.filter { $0.value > 0 }.map { ItemStack(itemID: $0.key, quantity: $0.value) }
                .sorted { $0.itemID.rawValue < $1.itemID.rawValue }, worn: [], coins: 0, mixingAvailable: true)
        }
        func mix(_ request: ItemMixRequest) throws -> ItemMixResponse {
            if let original = completed[request.requestID] {
                return ItemMixResponse(bag: bag(), recipeID: original.recipeID, output: original.output,
                    message: original.message, duplicate: true)
            }
            let recipe = ItemRecipeBook.builtIn.recipe(first: request.firstItemID, second: request.secondItemID)
            if let recipe {
                guard recipe.inputs.allSatisfy({ quantities[$0.itemID, default: 0] >= $0.quantity }) else {
                    throw ItemMixRefusal(code: "missing_ingredients", message: "You no longer have enough of those ingredients.")
                }
                for input in recipe.inputs { quantities[input.itemID, default: 0] -= input.quantity }
                quantities[recipe.outputID, default: 0] += recipe.outputQuantity
            }
            let response = ItemMixResponse(bag: bag(), recipeID: recipe?.id,
                output: recipe.map { ItemStack(itemID: $0.outputID, quantity: $0.outputQuantity) },
                message: recipe?.message ?? "Nothing interesting happens.", duplicate: false)
            completed[request.requestID] = response
            return response
        }
    }
}
#endif
