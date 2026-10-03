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

    /// Audit F34: owned boots and shields sat in the bag with no way to wear
    /// them. Every catalogue item with a worn slot must offer Wear for that
    /// slot, and Remove once the bag reports it worn there, so a new item
    /// with a slot can never again be left without an Equip path.
    @Test func everyCatalogueItemWithASlotCanBeWornAndRemoved() throws {
        let wearable = ItemCatalog.all.filter { $0.slot != nil }
        #expect(wearable.count >= 10, "the scan must actually cover the armour, weapons and cosmetics")
        for item in wearable {
            let slot = try #require(item.slot)
            #expect(BagWearAction.action(for: item.id, worn: [:]) == .wear(slot), "\(item.id.rawValue)")
            let payload = BagPayload(stacks: [.init(itemID: item.id, quantity: 1)],
                                     worn: [.init(slot: slot.rawValue, itemID: item.id.rawValue)], coins: 0)
            let worn = BagInventoryProjection.worn(payload)
            #expect(worn == [slot: item.id], "\(item.id.rawValue)")
            #expect(BagWearAction.action(for: item.id, worn: worn) == .remove(slot), "\(item.id.rawValue)")
        }
    }

    @Test func itemsWithoutASlotOfferNothingToWear() {
        for item in ItemCatalog.all where item.slot == nil {
            #expect(BagWearAction.action(for: item.id, worn: [:]) == nil, "\(item.id.rawValue)")
        }
        #expect(BagWearAction.action(for: "not_a_catalogue_item", worn: [:]) == nil)
    }

    @Test func anotherItemInTheSlotStillOffersWear() {
        let worn: [WornSlot: ItemID] = [.feet: "roadwarden_boots"]
        #expect(BagWearAction.action(for: "wayfarer_boots", worn: worn) == .wear(.feet))
        #expect(BagWearAction.action(for: "roadwarden_boots", worn: worn) == .remove(.feet))
    }

    @Test func levelRefusalNamesTheSkillAndLevel() throws {
        let helm = try #require(ItemCatalog.item("plate_helm"))
        let requirement = try #require(helm.requirement)
        #expect(BagWearAction.refusal(for: helm.id, levelsBySkill: [requirement.skill: requirement.level - 1])
            == "You need \(requirement.skill.displayName) level \(requirement.level) to wear the Plate Helm.")
        #expect(BagWearAction.refusal(for: helm.id, levelsBySkill: [requirement.skill: requirement.level]) == nil)
        #expect(BagWearAction.refusal(for: "wayfarer_boots", levelsBySkill: [:]) == nil)
    }
}
