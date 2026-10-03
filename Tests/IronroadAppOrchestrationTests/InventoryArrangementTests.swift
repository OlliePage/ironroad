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

    /// App audit F27: the Kinetics count was drawn over its pouch art. The
    /// badge box is sized from the face's widest glyph, so if it clears the
    /// art, the drawn count does too. Phone slots are about 76 × 51pt (30pt
    /// rows at the smallest); Watch slots are 40 to 94pt wide, 48 or 64 tall.
    @Test("A four-digit Kinetics count never overlaps its pouch, on any slot size")
    func kineticsCountClearsTheArt() {
        let cells: [(Double, Double)] = [(76, 51), (70, 30), (90, 60), (40, 48), (60, 48), (94, 64), (40, 64)]
        for (width, height) in cells {
            for balance: Int64 in [1, 59, 249, 2_547, 9_999, 10_000, 999_999] {
                let stage = KineticsInventoryStage(balance: balance)
                let available = min(width, height)
                // The phone's enlarged pouch (`artScale` 1.3), the largest art asked for.
                let desired = min(available * 0.9 * 1.3 * stage.relativeWidth, available * 0.98)
                let count = InventoryQuantity.text(balance)
                let layout = KineticsInventoryLayout(cellWidth: width, cellHeight: height,
                                                     count: count, desiredArtSide: desired)
                #expect(!layout.badge.intersects(layout.art), "\(count) in \(width)×\(height): \(layout)")
                #expect(layout.art.x >= 0 && layout.art.y >= 0, "\(layout)")
                #expect(layout.art.maxX <= width + 1e-9 && layout.art.maxY <= height + 1e-9, "\(layout)")
                #expect(layout.badge.maxX <= width && layout.badge.maxY <= height, "\(layout)")
                #expect(layout.art.width <= desired + 1e-9)
            }
        }

        // The phone's own slot with the audit's 2,547 Kinetics: the box holds
        // four of the widest glyphs, and the pouch keeps most of the slot.
        let phone = KineticsInventoryLayout(cellWidth: 76, cellHeight: 51, count: "2547", desiredArtSide: 50)
        #expect(phone.badge.width >= 4 * KineticsInventoryLayout.glyphAdvance * KineticsInventoryLayout.countFontSize)
        #expect(phone.badge.height >= KineticsInventoryLayout.lineHeight * KineticsInventoryLayout.countFontSize)
        #expect(phone.art.width >= 40)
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
