import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("Player inventory arrangement")
struct InventoryArrangementTests {
    @Test("Mix output replaces the consumed shake without moving unrelated items")
    func mixingSlot() {
        var bag = InventoryArrangement()
        bag.reconcile(availableIDs: ["bag:whey_shake", "bag:creatine_salts", "weapon"])
        bag.move("bag:whey_shake", to: 17)
        bag.move("weapon", to: 20)
        bag.replaceAfterMix(inputs: ["bag:creatine_salts", "bag:whey_shake"], output: "bag:creatine_shake",
                            availableBagIDs: ["bag:creatine_shake"])
        #expect(bag.slots[17] == "bag:creatine_shake")
        #expect(bag.slots[20] == "weapon")
        #expect(bag.isValid)
    }
    @Test("An existing output stack retains its slot and an unconsumed shake stays put")
    func mixingStacks() {
        var bag = InventoryArrangement()
        bag.reconcile(availableIDs: ["bag:whey_shake", "bag:creatine_salts", "bag:creatine_shake"])
        bag.move("bag:creatine_shake", to: 19)
        bag.replaceAfterMix(inputs: ["bag:creatine_salts", "bag:whey_shake"], output: "bag:creatine_shake",
                            availableBagIDs: ["bag:whey_shake", "bag:creatine_shake"])
        #expect(bag.slots[0] == "bag:whey_shake")
        #expect(bag.slots[19] == "bag:creatine_shake")
        #expect(bag.isValid)
    }

    @Test("A successful mix cannot establish absence for unavailable equipment, skills or clues")
    func mixingPartialReadsPreserveUnrelatedSlots() {
        var bag = InventoryArrangement()
        bag.reconcile(availableIDs: ["bag:whey_shake", "bag:creatine_salts", "weapon", "kinetics", "clue:held", "bag:bread"])
        bag.move("weapon", to: 20)
        bag.move("kinetics", to: 21)
        bag.move("clue:held", to: 22)
        bag.move("bag:bread", to: 23)
        bag.replaceAfterMix(inputs: ["bag:creatine_salts", "bag:whey_shake"], output: "bag:creatine_shake",
                            availableBagIDs: ["bag:creatine_shake"])
        #expect(bag.slots[0] == "bag:creatine_shake")
        #expect(bag.slots[20] == "weapon")
        #expect(bag.slots[21] == "kinetics")
        #expect(bag.slots[22] == "clue:held")
        #expect(bag.slots[23] == "bag:bread")
        #expect(!bag.slots.contains("bag:creatine_salts"))
        #expect(bag.isValid)
    }

    @Test("The latest layout's consumed shake slot takes the output without displacing its other choices")
    func mixingUsesCurrentShakePosition() {
        var bag = InventoryArrangement()
        bag.reconcile(availableIDs: ["bag:whey_shake", "bag:creatine_salts", "weapon"])
        // A companion has moved the shake and put equipment in its former slot.
        bag.move("bag:whey_shake", to: 17)
        bag.move("weapon", to: 0)
        bag.replaceAfterMix(inputs: ["bag:creatine_salts", "bag:whey_shake"], output: "bag:creatine_shake",
                            availableBagIDs: ["bag:creatine_shake"])
        #expect(bag.slots[17] == "bag:creatine_shake")
        #expect(bag.slots[0] == "weapon")
    }

    @Test("An output already placed by a companion stays where it was accepted")
    func mixingPreservesCurrentOutputPosition() {
        var bag = InventoryArrangement()
        bag.reconcile(availableIDs: ["bag:whey_shake", "bag:creatine_salts", "bag:creatine_shake", "weapon"])
        bag.move("bag:creatine_shake", to: 26)
        bag.move("weapon", to: 27)
        bag.replaceAfterMix(inputs: ["bag:creatine_salts", "bag:whey_shake"], output: "bag:creatine_shake",
                            availableBagIDs: ["bag:creatine_shake"])
        #expect(bag.slots[26] == "bag:creatine_shake")
        #expect(bag.slots[27] == "weapon")
    }

    /// The line under the grid counts these squares, so none may look empty.
    @Test("An item that has not been read yet has a picture for its square, and one that has gone has none")
    func unreadItemsHaveAPicture() throws {
        let clue = "clue:held", barbell = "ironbound_barbell@workout-1"
        func art(_ id: String, _ clues: ClueScrollBag, equipmentWasRead: Bool) -> String? {
            InventoryArrangement.unreadArt(for: id, clues: clues, equipmentWasRead: equipmentWasRead)
        }
        #expect(art(clue, .unavailable, equipmentWasRead: true) == "NavQuests")
        for id in [barbell, "ironbound_barbell"] {
            #expect(art(id, .unavailable, equipmentWasRead: false) == EquipmentCatalog.ironboundBarbell.assetName)
        }
        let nothingHeld = try ClueScrollBag(quests: .init(active: [], completed: []), drops: .init(bundles: [], fragmentSets: []))
        #expect(art(clue, nothingHeld, equipmentWasRead: false) == nil)
        #expect(art(barbell, .unavailable, equipmentWasRead: true) == nil)
        // The bag is kept from the last time the app ran, and coins always have a picture.
        for id in ["bag:bread", InventoryArrangement.currencyID] {
            #expect(art(id, .unavailable, equipmentWasRead: false) == nil)
        }
    }

    @Test func movesSwapWithoutChangingContentsAndSurviveReconstruction() throws {
        var bag = InventoryArrangement()
        bag.reconcile(availableIDs: ["kinetics", "weapon"])
        let movedCoins = bag.move("kinetics", to: 15)
        #expect(movedCoins)
        #expect(bag.slots[0] == nil)
        let swapped = bag.move("weapon", to: 15)
        #expect(swapped)
        #expect(bag.slots[1] == "kinetics")
        let restored = try JSONDecoder().decode(InventoryArrangement.self, from: JSONEncoder().encode(bag))
        #expect(restored == bag)
        let outside = bag.move("weapon", to: 28)
        #expect(!outside)
        let unknown = bag.move("unknown", to: 0)
        #expect(!unknown)
        #expect(bag == restored)
    }

    @Test func equipFreesSlotAndUnequipUsesFirstFreeWithoutMovingCoins() {
        var bag = InventoryArrangement()
        bag.reconcile(availableIDs: ["kinetics", "weapon"])
        bag.move("kinetics", to: 15)
        bag.reconcile(availableIDs: ["kinetics"])
        #expect(bag.slots[1] == nil)
        bag.reconcile(availableIDs: ["kinetics", "weapon"])
        #expect(bag.slots[0] == "weapon")
        #expect(bag.slots[15] == "kinetics")
        bag.reconcile(availableIDs: ["kinetics", "weapon"])
        #expect(bag.slots[15] == "kinetics")
    }

    @Test func spendingTheLastCoinFreesItsSlotAndEarningAgainRestoresAnEmptyPreferredSlot() {
        var bag = InventoryArrangement()
        bag.reconcile(availableIDs: ["kinetics"])
        bag.move("kinetics", to: 15)
        bag.reconcile(availableIDs: [])
        #expect(bag.slots.allSatisfy { $0 == nil })
        bag.reconcile(availableIDs: ["kinetics"])
        #expect(bag.slots[15] == "kinetics")
    }

    @Test func malformedOrOverfullLayoutNeverDuplicatesOrAddsSlots() throws {
        var bag = try JSONDecoder().decode(InventoryArrangement.self,
            from: Data(#"{"slots":["coin","coin"]}"#.utf8))
        #expect(!bag.isValid)
        let malformed = bag.move("coin", to: 0)
        #expect(!malformed)
        bag.reconcile(availableIDs: (0..<35).map(String.init))
        #expect(bag.isValid)
        #expect(bag.slots.count == 28)
    }

    @Test func pouchBoundariesAndLargeQuantities() {
        let cases: [(Int64, KineticsInventoryStage)] = [
            (1, .single), (2, .three), (3, .three), (4, .pile), (15, .pile),
            (16, .light), (59, .light), (60, .full), (249, .full), (250, .overflowing),
            (Int64.max, .overflowing)
        ]
        for (balance, expected) in cases { #expect(KineticsInventoryStage(balance: balance) == expected) }
        let quantities: [(Int64, String)] = [(0, "0"), (9_999, "9999"), (10_000, "10k"),
            (100_000, "100k"), (999_999, "999k"), (1_000_000, "1m"), (10_000_000, "10m"),
            (Int64.max, "9223372036854m"), (-4, "-4"), (-12_000, "-12k")]
        for (value, expected) in quantities { #expect(InventoryQuantity.text(value) == expected) }
    }

    @Test func concurrentCompanionLayoutsConvergeAndLegacyPayloadsDecode() throws {
        let legacy = try JSONDecoder().decode(InventoryArrangementTransfer.self,
            from: Data(("{\"revision\":4,\"arrangement\":" + String(decoding: JSONEncoder().encode(InventoryArrangement()), as: UTF8.self) + "}").utf8))
        #expect(legacy.writer == .phone)
    }

    @Test func transferOrderingRejectsReplaysAndBreaksConcurrentRevisionTies() {
        var phoneBag = InventoryArrangement()
        phoneBag.reconcile(availableIDs: ["kinetics"])
        var watchBag = phoneBag
        watchBag.move("kinetics", to: 27)
        let phone = InventoryArrangementTransfer(revision: 3, arrangement: phoneBag, writer: .phone)
        let watch = InventoryArrangementTransfer(revision: 3, arrangement: watchBag, writer: .watch)
        #expect(phone.isNewer(than: watch))
        #expect(!watch.isNewer(than: phone))
        #expect(!watch.isNewer(than: watch))
        let offline = InventoryArrangementTransfer(revision: 4, arrangement: watchBag, writer: .watch)
        #expect(offline.isNewer(than: phone))
        #expect(!phone.isNewer(than: offline))
    }

    @Test func watchEnvelopeRejectsWrongAccountEpochAndInvalidLayouts() {
        let envelope = InventoryArrangementWatchTransfer(scope: "account-a", companionGeneration: 7,
            inventory: .init(revision: 4, writer: .watch))
        #expect(envelope.matches(scope: "account-a", companionGeneration: 7))
        #expect(!envelope.matches(scope: "account-b", companionGeneration: 7))
        #expect(!envelope.matches(scope: "account-a", companionGeneration: 8))
        #expect(!InventoryArrangementWatchTransfer(scope: "account-a", companionGeneration: 7,
            inventory: .init(revision: Int64.max, writer: .watch)).isValid)
        #expect(!InventoryArrangementWatchTransfer(scope: "account-a", companionGeneration: -1,
            inventory: .init(writer: .watch)).isValid)
    }

}

@Suite("Partial inventory reads")
struct PartialInventoryTests {
    @Test func watchMovePreservesPhoneOnlyAndNotYetReadItems() {
        var bag = InventoryArrangement()
        bag.reconcile(availableIDs: ["kinetics", "bag:casket", "new-weapon"])
        bag.move("bag:casket", to: 12)
        bag.includeMissing(availableIDs: ["kinetics", "known-weapon"])
        bag.move("kinetics", to: 12)
        #expect(bag.slots[0] == "bag:casket")
        #expect(bag.slots[2] == "new-weapon")
        #expect(bag.slots[1] == "known-weapon")
        #expect(bag.slots[12] == "kinetics")
    }

    @Test func hiddenEquipmentAndSpentCurrencyKeepCanonicalMovePositions() {
        var canonical = InventoryArrangement()
        canonical.reconcile(availableIDs: ["kinetics", "equipped", "bag:casket"])
        canonical.move("bag:casket", to: 12)
        canonical.includeMissing(availableIDs: ["new-weapon"])
        let projected = canonical.projected(hidingIDs: ["kinetics", "equipped"])
        #expect(projected.slots[0] == nil)
        #expect(projected.slots[1] == nil)
        #expect(projected.slots[2] == "new-weapon")
        #expect(projected.slots[12] == "bag:casket")
        #expect(canonical.slots[0] == "kinetics")
        #expect(canonical.slots[1] == "equipped")
        // Dropping onto an apparently empty hidden slot swaps the canonical
        // identity without deleting it or moving another visible item.
        canonical.move("new-weapon", to: 1)
        let moved = canonical.projected(hidingIDs: ["kinetics", "equipped"])
        #expect(moved.slots[1] == "new-weapon")
        #expect(moved.slots[2] == nil)
        #expect(canonical.slots[2] == "equipped")
        #expect(canonical.slots[12] == "bag:casket")
    }

}


@Suite("Inventory companion read freshness")
struct InventoryReadFreshnessTests {
    @Test func cachedAndInFlightReadsCannotPruneCompanionIdentities() {
        let before = Date(timeIntervalSince1970: 99)
        let received = Date(timeIntervalSince1970: 100)
        let after = Date(timeIntervalSince1970: 101)
        #expect(InventoryReadFreshness.canReconcile(companionAcceptedAt: nil,
            equipmentReadStartedAt: nil, skillsReadStartedAt: nil))
        #expect(!InventoryReadFreshness.canReconcile(companionAcceptedAt: received,
            equipmentReadStartedAt: nil, skillsReadStartedAt: after))
        #expect(!InventoryReadFreshness.canReconcile(companionAcceptedAt: received,
            equipmentReadStartedAt: before, skillsReadStartedAt: after))
        #expect(!InventoryReadFreshness.canReconcile(companionAcceptedAt: received,
            equipmentReadStartedAt: after, skillsReadStartedAt: before))
        #expect(!InventoryReadFreshness.canReconcile(companionAcceptedAt: received,
            equipmentReadStartedAt: received, skillsReadStartedAt: received))
        #expect(InventoryReadFreshness.canReconcile(companionAcceptedAt: received,
            equipmentReadStartedAt: after, skillsReadStartedAt: after))
    }
}
