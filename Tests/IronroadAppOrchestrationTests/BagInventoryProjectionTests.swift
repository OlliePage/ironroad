import IronroadCore
import Testing
@testable import IronroadAppOrchestration

struct BagInventoryProjectionTests {
    @Test func rewardStacksKeepQuantityAndStableIdentity() throws {
        let payload = BagPayload(stacks: [
            .init(itemID: "roadwarden_boots", quantity: 1),
            .init(itemID: "lamp_lesser", quantity: 3)
        ], worn: [], coins: 0)
        let rows = try BagInventoryProjection.rows(payload)
        #expect(rows.map(\.id) == ["bag:lamp_lesser", "bag:roadwarden_boots"])
        #expect(rows.first?.stack.quantity == 3)
        #expect(try BagInventoryProjection.rows(.empty).isEmpty)
    }

    /// Coins are retired (Ollie, 24 Sep): the Kinetics wallet is already its
    /// own bag slot, so a leftover "coins" stack (historical data, still
    /// possible until every environment has run the removal migration)
    /// must never appear as a second, dead currency slot beside it.
    @Test func coinsAreNeverShownAsABagStackEvenWhenHeld() throws {
        let payload = BagPayload(stacks: [
            .init(itemID: ItemCatalog.coins, quantity: 250),
            .init(itemID: "roadwarden_boots", quantity: 1)
        ], worn: [], coins: 250)
        let rows = try BagInventoryProjection.rows(payload)
        #expect(rows.map(\.id) == ["bag:roadwarden_boots"])
        #expect(!rows.contains { $0.stack.itemID == ItemCatalog.coins })
    }

    @Test func malformedCountsAndDuplicateStacksCannotBecomeInventory() {
        for payload in [
            BagPayload(stacks: [.init(itemID: "lamp_lesser", quantity: -1)], worn: [], coins: 0),
            BagPayload(stacks: [.init(itemID: "lamp_lesser", quantity: 1), .init(itemID: "lamp_lesser", quantity: 2)], worn: [], coins: 0),
            BagPayload(stacks: [], worn: [], coins: -1)
        ] {
            #expect(throws: BagInventoryProjection.InvalidPayload.self) { try BagInventoryProjection.rows(payload) }
        }
    }
}

extension BagInventoryProjectionTests {
    @Test func wornPiecesLeaveBagWhileSpareCopiesAndLampsRemain() throws {
        let payload = BagPayload(stacks: [
            .init(itemID: "roadwarden_boots", quantity: 2), .init(itemID: "lamp_lesser", quantity: 3)
        ], worn: [.init(slot: "feet", itemID: "roadwarden_boots")], coins: 0)
        let rows = try BagInventoryProjection.rows(payload)
        #expect(rows.map(\.stack) == [.init(itemID: "lamp_lesser", quantity: 3), .init(itemID: "roadwarden_boots", quantity: 1)])
        #expect(try BagInventoryProjection.rows(.init(stacks: [.init(itemID: "roadwarden_boots", quantity: 1)],
            worn: [.init(slot: "feet", itemID: "roadwarden_boots")], coins: 0)).isEmpty)
    }

    @Test func wornReferencesMustHaveUniqueSlotsAndEnoughOwnedCopies() {
        for payload in [
            BagPayload(stacks: [.init(itemID: "roadwarden_boots", quantity: 2)],
                worn: [.init(slot: "feet", itemID: "roadwarden_boots"), .init(slot: "feet", itemID: "roadwarden_boots")], coins: 0),
            BagPayload(stacks: [], worn: [.init(slot: "feet", itemID: "roadwarden_boots")], coins: 0),
            BagPayload(stacks: [.init(itemID: "roadwarden_boots", quantity: 1)],
                worn: [.init(slot: "feet", itemID: "roadwarden_boots"), .init(slot: "head", itemID: "roadwarden_boots")], coins: 0)
        ] {
            #expect(throws: BagInventoryProjection.InvalidPayload.self) { try BagInventoryProjection.rows(payload) }
        }
    }
}

extension BagInventoryProjectionTests {
    @Test func wornMapIsKeyedBySlotAndDropsUnknownSlots() {
        let payload = BagPayload(stacks: [
            .init(itemID: "wayfarer_boots", quantity: 1), .init(itemID: "plate_flail", quantity: 1)
        ], worn: [
            .init(slot: "feet", itemID: "wayfarer_boots"),
            .init(slot: "weapon", itemID: "plate_flail"),
            .init(slot: "tail", itemID: "plate_flail")
        ], coins: 0)
        #expect(BagInventoryProjection.worn(payload) == [.feet: "wayfarer_boots", .weapon: "plate_flail"])
        #expect(BagInventoryProjection.worn(.empty).isEmpty)
    }

    @Test func wearActionNamesTheSlotAndIsNilWithoutOne() {
        let none: [WornSlot: ItemID] = [:]
        #expect(BagWearAction.action(for: "lamp_lesser", worn: none) == nil)
        #expect(BagWearAction.action(for: "bread", worn: none) == nil)
        #expect(BagWearAction.action(for: "wayfarer_boots", worn: none) == .wear(.feet))
        #expect(BagWearAction.action(for: "plate_flail", worn: none) == .wear(.weapon))
    }

    /// The bag grid only shows spare or unworn copies, so a spare of the very
    /// piece in the slot still offers "wear", never "remove".
    @Test func aSpareCopyOfAWornItemStillOffersWear() {
        #expect(BagWearAction.action(for: "wayfarer_boots", worn: [.feet: "wayfarer_boots"]) == .wear(.feet))
    }

    @Test func verbIsWieldForWeaponsWearForOtherSlottedItemsAndNilOtherwise() {
        #expect(BagWearAction.verb(for: "plate_flail") == "Wield")
        #expect(BagWearAction.verb(for: "ironbound_barbell") == "Wield")
        #expect(BagWearAction.verb(for: "wayfarer_boots") == "Wear")
        #expect(BagWearAction.verb(for: "llama_wool_scarf") == "Wear")
        #expect(BagWearAction.verb(for: "bread") == nil)
        #expect(BagWearAction.verb(for: "lamp_lesser") == nil)
        #expect(BagWearAction.verb(for: "no_such_item") == nil)
    }

    /// PC10 guard: an owned item with a slot must always have a way to be worn.
    @Test func everySlottedCatalogueItemOffersAnActionAndVerb() {
        let slotted = ItemCatalog.all.filter { $0.slot != nil }
        #expect(!slotted.isEmpty)
        for item in slotted {
            #expect(BagWearAction.action(for: item.id, worn: [:]) != nil, "\(item.id) has no action")
            #expect(BagWearAction.verb(for: item.id) != nil, "\(item.id) has no verb")
        }
    }
}
