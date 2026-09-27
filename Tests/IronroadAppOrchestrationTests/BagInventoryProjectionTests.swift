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
