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

    /// The plan on Home prices what is worn and a shake already drunk, so it is
    /// read again when either changes, and not for every item that drops.
    @Test func onlyWhatThePlanPaysForAsksForItAgain() {
        func bag(boots: Int = 1, worn: [WornItemPayload] = [], outfit: Double? = 1, gear: [SkillGearBoost]? = nil,
                 waiting: [ItemID] = []) -> BagPayload {
            BagPayload(stacks: [.init(itemID: "roadwarden_boots", quantity: boots)], worn: worn, coins: 0,
                       liftingXPMultiplier: outfit, skillGear: gear, waitingDrinks: waiting)
        }
        let boots = WornItemPayload(slot: "feet", itemID: "roadwarden_boots")
        #expect(BagInventoryProjection.changesPay(from: bag(), to: bag(worn: [boots])))
        #expect(BagInventoryProjection.changesPay(from: bag(worn: [boots]), to: bag()))
        #expect(BagInventoryProjection.changesPay(from: bag(), to: bag(waiting: ["creatine_shake"])))
        #expect(BagInventoryProjection.changesPay(from: bag(waiting: ["creatine_shake"]), to: bag()))
        // The same clothes pay differently once outfits count, or stop counting.
        #expect(BagInventoryProjection.changesPay(from: bag(worn: [boots], outfit: nil), to: bag(worn: [boots], outfit: 1.2)))
        // A level gained can bring a worn robe into play.
        let robe = SkillGearBoost(skill: .prayer, activity: nil, multiplier: 1.05)
        #expect(BagInventoryProjection.changesPay(from: bag(worn: [boots], gear: []), to: bag(worn: [boots], gear: [robe])))
        #expect(!BagInventoryProjection.changesPay(from: bag(worn: [boots], gear: [robe]), to: bag(worn: [boots], gear: [robe])))
        #expect(!BagInventoryProjection.changesPay(from: bag(), to: bag(boots: 2)))
        let helmet = WornItemPayload(slot: "head", itemID: "roadwarden_helmet")
        #expect(!BagInventoryProjection.changesPay(from: bag(worn: [boots, helmet]), to: bag(worn: [helmet, boots])))
        // The first bag of all is no change: Home is reading its plan for the first time then too.
        #expect(!BagInventoryProjection.changesPay(from: nil, to: bag(worn: [boots], waiting: ["creatine_shake"])))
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
        #expect(payload.wornBySlot == [.feet: "wayfarer_boots", .weapon: "plate_flail"])
        #expect(BagPayload.empty.wornBySlot.isEmpty)
    }

    @Test func wearActionNamesTheSlotAndIsNilWithoutOne() {
        #expect(BagWearAction.action(for: "lamp_lesser") == nil)
        #expect(BagWearAction.action(for: "bread") == nil)
        #expect(BagWearAction.action(for: "wayfarer_boots") == .wear(.feet))
        #expect(BagWearAction.action(for: "plate_flail") == .wear(.weapon))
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
            #expect(BagWearAction.action(for: item.id) != nil, "\(item.id) has no action")
            #expect(BagWearAction.verb(for: item.id) != nil, "\(item.id) has no verb")
        }
    }
}
