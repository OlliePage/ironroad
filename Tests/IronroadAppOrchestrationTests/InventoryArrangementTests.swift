import Foundation
import Testing
@testable import IronroadAppOrchestration

@Suite("Player inventory arrangement")
struct InventoryArrangementTests {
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
            (Int64.max, "9223372036854m")]
        for (value, expected) in quantities { #expect(InventoryQuantity.text(value) == expected) }
    }
}
