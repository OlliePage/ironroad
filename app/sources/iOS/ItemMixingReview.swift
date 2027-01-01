#if DEBUG
import Foundation
import IronroadCore
import OSLog

/// A bag like the drawings': kit to wear and kit worn, lamps, drinks and
/// fragments, in the order drawn. `--ironroad-kit-review-over` holds more than there are places for.
@MainActor
private enum KitReviewBag {
    private static let drawn: [(ItemID, Int)] = [
        ("lamp_lesser", 3), ("lamp_standard", 2), ("lamp_greater", 5), ("lamp_radiant", 1), ("stack_pin_dirk", 1), ("wood_axe", 1),
        ("leather_hood", 1), ("plate_cuirass", 1), ("whey_shake", 2), ("whey_lump", 6), ("creatine_salts", 4), ("bonus_xp_potion", 1),
        ("fragment_iron_frame", 2), ("fragment_moor_palette", 1), ("wayfarer_boots", 1)]
    private static let more: [(ItemID, Int)] = [
        ("plate_helm", 1), ("plate_gauntlets", 1), ("creatine_shake", 1), ("fragment_ash_icons", 1), ("leather_jerkin", 1),
        ("leather_leggings", 1), ("leather_palm_guards", 1), ("plate_greaves", 1), ("plate_sabatons", 1), ("plate_flail", 1),
        ("fellrunners_spear", 1)]
    static let worn: [WornSlot: ItemID] = CommandLine.arguments.contains("--ironroad-review-equipped") ? [:] : [
        .head: "ironbound_headguard", .neck: "road_amulet", .weapon: "braemar_hammer", .body: "strongmans_harness",
        .shield: "wayfarer_shield", .legs: "quilted_knee_wraps", .hands: "knurled_gauntlets", .feet: "wooden_heeled_boots"]
    private static var stacks: [(ItemID, Int)] {
        CommandLine.arguments.contains("--ironroad-kit-review-over") ? drawn + more : drawn
    }
    /// `--ironroad-kit-review-worn-out`: a hood that is broken, and pieces on the body at 25, 50 and 75.
    static let uses: [ItemID: Int] = CommandLine.arguments.contains("--ironroad-kit-review-worn-out")
        ? ["leather_hood": 20, "strongmans_harness": 15, "ironbound_headguard": 10, "knurled_gauntlets": 5] : [:]
    static var quantities: [ItemID: Int] { Dictionary(uniqueKeysWithValues: stacks) }

    private static var isArranged = false

    /// Saves the slots as drawn, with the gap before the boots. Once: the root page is made again whenever the
    /// settings change, and this changes them, so the page never stood still for long enough to be tapped.
    static func arrange(_ settings: ConnectionSettings) {
        guard !isArranged else { return }
        isArranged = true
        settings.forgetInventoryArrangementForReview()
        var slots = InventoryArrangement()
        slots.includeMissing(availableIDs: [InventoryArrangement.currencyID, "clue:review-scroll", "clue:review-casket",
                                            "ironbound_barbell@preview-workout"] + stacks.map { "bag:\($0.0.rawValue)" })
        if stacks.count == drawn.count { slots.move("bag:wayfarer_boots", to: 19) }
        settings.saveInventoryArrangement(slots)
    }
}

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
        let kit = CommandLine.arguments.contains("--ironroad-kit-review") ? KitReviewBag.self : nil
        let inventory = Inventory(quantities: kit?.quantities ?? ["whey_shake": 1, "creatine_salts": 1, "whey_lump": 1],
                                  worn: kit?.worn ?? [:], countsOutfits: kit != nil, uses: kit?.uses ?? [:])
        kit?.arrange(settings)
        trace("Create fixture store; configured=\(settings.configuration != nil)")
        return PhoneBagStore(settings: settings,
            cache: ReadSnapshotCache<BagPayload>(kind: "mixing-review", rootURL: root) { _ = try BagInventoryProjection.rows($0) },
            fetchBag: { _, _ in try await inventory.read() },
            wearItem: { _, _, _, itemID, slot in try await inventory.wear(itemID, in: slot) },
            repairItem: { _, _, _, request in try await inventory.repair(request) },
            mixItems: { _, _, _, request in try await inventory.mix(request) },
            drinkItem: { _, _, _, request in try await inventory.drink(request) },
            mixStorage: .init(directory: root.appendingPathComponent("intent")))
    }
    private actor Inventory {
        /// Includes what is worn, as the server's stacks do.
        var quantities: [ItemID: Int]
        var worn: [WornSlot: ItemID]
        let countsOutfits: Bool
        var waiting: [ItemID] = []
        var completed: [String: ItemMixResponse] = [:]
        var uses: [ItemID: Int]
        var kinetics: Int64 = 12_000
        private var hasRead = false
        init(quantities: [ItemID: Int], worn: [WornSlot: ItemID], countsOutfits: Bool, uses: [ItemID: Int]) {
            self.uses = uses
            self.quantities = quantities.merging(worn.values.map { ($0, 1) }, uniquingKeysWith: +)
            self.worn = worn
            self.countsOutfits = countsOutfits
        }
        /// `--ironroad-kit-review-offline` answers once, then loses the road.
        func read() throws -> BagPayload {
            defer { hasRead = true }
            if hasRead, CommandLine.arguments.contains("--ironroad-kit-review-offline") { throw URLError(.notConnectedToInternet) }
            return bag()
        }
        func bag() -> BagPayload {
            ItemMixingReview.trace("Read fixture bag; items=\(quantities.count)")
            return BagPayload(stacks: quantities.filter { $0.value > 0 }.map { ItemStack(itemID: $0.key, quantity: $0.value) }
                .sorted { $0.itemID.rawValue < $1.itemID.rawValue },
                worn: worn.map { WornItemPayload(slot: $0.key.rawValue, itemID: $0.value.rawValue) }, coins: 0, mixingAvailable: true,
                liftingXPMultiplier: countsOutfits
                    ? worn.values.compactMap { OutfitLadder.live.multiplier(for: $0) }.reduce(1, *) : nil,
                skillGear: countsOutfits
                    ? SkillGearRules.live.boosts(worn: worn, levelsBySkill: Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, 99) }))
                    : nil,
                waitingDrinks: waiting, gear: gear)
        }
        private var gear: GearPayload? {
            let pieces = uses.keys.sorted { $0.rawValue < $1.rawValue }.compactMap { itemID in
                GearWear.use(of: itemID).flatMap { use in
                    GearWear.repairThousandths(itemID, after: uses[itemID, default: 0]).map {
                        GearConditionPayload(itemID: itemID, left: GearWear.left(after: uses[itemID, default: 0], of: use), repairThousandths: $0)
                    }
                }
            }
            return pieces.isEmpty ? nil : GearPayload(kineticsThousandths: kinetics, pieces: pieces)
        }
        func repair(_ request: GearRepairRequest) async throws -> BagPayload {
            try await Task.sleep(for: .milliseconds(300))
            guard kinetics >= request.thousandths else {
                throw WearRefusal(code: GearRepairRefusal.notEnoughKinetics.rawValue, message: GearWearCopy.refusal(.notEnoughKinetics))
            }
            kinetics -= request.thousandths
            uses[ItemID(rawValue: request.itemID)] = nil
            return bag()
        }
        func wear(_ itemID: ItemID?, in slot: WornSlot) async throws -> BagPayload {
            // About a real server's round trip, so a piece is seen waiting to be on.
            try await Task.sleep(for: .milliseconds(300))
            if CommandLine.arguments.contains("--ironroad-kit-review-refuses") {
                throw WearRefusal(code: "requirements_not_met", message: "Requires any lifting skill at level 55 to equip")
            }
            worn[slot] = itemID
            if let itemID, ItemCatalog.isTwoHanded(itemID) { worn[.shield] = nil }
            if slot == .shield, let weapon = worn[.weapon], ItemCatalog.isTwoHanded(weapon) { worn[.weapon] = nil }
            return bag()
        }
        func drink(_ request: ItemDrinkRequest) throws -> ItemDrinkResponse {
            guard quantities[request.itemID, default: 0] > 0 else { throw ItemMixRefusal(code: "none_left", message: "You have none left.") }
            quantities[request.itemID, default: 0] -= 1
            waiting.append(request.itemID)
            return ItemDrinkResponse(bag: bag(), itemID: request.itemID, message: ItemDrinking.fact(for: request.itemID) ?? "", duplicate: false)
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
