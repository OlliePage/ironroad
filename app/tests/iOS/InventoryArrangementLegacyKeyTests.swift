import Foundation
import IronroadCore
import Testing
@testable import Ironroad

/// The bag key format changed from an item id ("ironbound_barbell") to a copy
/// id ("ironbound_barbell@w-1") once the same item could be owned more than
/// once (spec: "Copy identifier"). `move(_:to:)` only swaps an id already
/// present in `slots`, so it cannot place a fresh legacy key into a fixture;
/// these build the pre-migration arrangement through its `Codable` form
/// instead, exactly as a build 1838 save would decode.
@Suite("Inventory arrangement legacy equipment keys")
struct InventoryArrangementLegacyKeyTests {
    @Test("The Barbell keeps its bag slot when its key becomes a copy id")
    func legacyKeyKeepsSlot() throws {
        let arrangement = try arrangementWithLegacyKey(at: 5)
        let older = OwnedEquipmentItemPayload(item: EquipmentCatalog.ironboundBarbell, sourceWorkoutID: "w-old",
            acquiredAt: Date(timeIntervalSince1970: 0), isEquipped: false)
        let newer = OwnedEquipmentItemPayload(item: EquipmentCatalog.ironboundBarbell, sourceWorkoutID: "w-new",
            acquiredAt: Date(timeIntervalSince1970: 100), isEquipped: false)
        let mapped = arrangement.mappingLegacyEquipmentKeys(to: [newer, older])
        #expect(mapped.slots[5] == "ironbound_barbell@w-old")
        #expect(!mapped.slots.contains("ironbound_barbell"))
    }

    @Test("A legacy key with no held copy is left for reconcile to clear")
    func legacyKeyWithoutCopy() throws {
        let arrangement = try arrangementWithLegacyKey(at: 2)
        #expect(arrangement.mappingLegacyEquipmentKeys(to: []).slots[2] == "ironbound_barbell")
    }

    /// The Watch's `arrangement` computed property and `move(_:to:)` (in
    /// `app/sources/watchOS/WatchEquipmentScreens.swift`) are private members of a
    /// SwiftUI view and not directly testable, so this exercises the exact
    /// shared, pure path both of them now call:
    /// `includeMissing(availableIDs:resolvingLegacyKeysAgainst:)`. Before the
    /// fix, that path called `includeMissing(availableIDs:)` alone, which
    /// never establishes absence (by design, for a partial reader) and so
    /// never cleared the raw legacy key: the Watch showed the Barbell twice
    /// (its old key plus the newly discovered copy id), and a move persisted
    /// that duplicate into the shared arrangement.
    @Test("The Watch's combined migrate-then-include-missing path resolves the legacy key without duplicating it")
    func watchPathResolvesLegacyKeyWithoutDuplication() throws {
        var arrangement = try arrangementWithLegacyKey(at: 5)
        let older = OwnedEquipmentItemPayload(item: EquipmentCatalog.ironboundBarbell, sourceWorkoutID: "w-old",
            acquiredAt: Date(timeIntervalSince1970: 0), isEquipped: false)
        let newer = OwnedEquipmentItemPayload(item: EquipmentCatalog.ironboundBarbell, sourceWorkoutID: "w-new",
            acquiredAt: Date(timeIntervalSince1970: 100), isEquipped: false)
        arrangement.includeMissing(
            availableIDs: [older.copyID, newer.copyID],
            resolvingLegacyKeysAgainst: [newer, older]
        )
        #expect(arrangement.slots[5] == "ironbound_barbell@w-old")
        #expect(!arrangement.slots.contains("ironbound_barbell"))
        let occupied = arrangement.slots.compactMap { $0 }
        #expect(Set(occupied) == [older.copyID, newer.copyID])
        #expect(occupied.count == 2)
    }

    @Test("A legacy slot whose oldest copy already sits in another slot gets the next-oldest copy")
    func legacyKeySkipsCopyAlreadyPlacedElsewhere() throws {
        let older = OwnedEquipmentItemPayload(item: EquipmentCatalog.ironboundBarbell, sourceWorkoutID: "w-old",
            acquiredAt: Date(timeIntervalSince1970: 0), isEquipped: false)
        let newer = OwnedEquipmentItemPayload(item: EquipmentCatalog.ironboundBarbell, sourceWorkoutID: "w-new",
            acquiredAt: Date(timeIntervalSince1970: 100), isEquipped: false)
        let arrangement = try arrangement(withSlots: [5: "ironbound_barbell", 3: older.copyID])
        let mapped = arrangement.mappingLegacyEquipmentKeys(to: [newer, older])
        #expect(mapped.slots[5] == newer.copyID)
        #expect(mapped.slots[3] == older.copyID)
        #expect(mapped.isValid)
    }

    @Test("A legacy slot whose only copy is already placed elsewhere is cleared, leaving other slots untouched")
    func legacyKeyClearedWhenOnlyCopyAlreadyPlaced() throws {
        let only = OwnedEquipmentItemPayload(item: EquipmentCatalog.ironboundBarbell, sourceWorkoutID: "w-old",
            acquiredAt: Date(timeIntervalSince1970: 0), isEquipped: false)
        let arrangement = try arrangement(withSlots: [5: "ironbound_barbell", 3: only.copyID, 7: "kinetics"])
        let mapped = arrangement.mappingLegacyEquipmentKeys(to: [only])
        #expect(mapped.slots[5] == nil)
        #expect(mapped.slots[3] == only.copyID)
        #expect(mapped.slots[7] == "kinetics")
        #expect(mapped.isValid)
    }

    @Test("Two legacy slots of the same item each resolve to a different copy")
    func twoLegacySlotsOfSameItemGetDifferentCopies() throws {
        let older = OwnedEquipmentItemPayload(item: EquipmentCatalog.ironboundBarbell, sourceWorkoutID: "w-old",
            acquiredAt: Date(timeIntervalSince1970: 0), isEquipped: false)
        let newer = OwnedEquipmentItemPayload(item: EquipmentCatalog.ironboundBarbell, sourceWorkoutID: "w-new",
            acquiredAt: Date(timeIntervalSince1970: 100), isEquipped: false)
        let arrangement = try arrangement(withSlots: [5: "ironbound_barbell", 9: "ironbound_barbell"])
        let mapped = arrangement.mappingLegacyEquipmentKeys(to: [newer, older])
        #expect(mapped.slots[5] == older.copyID)
        #expect(mapped.slots[9] == newer.copyID)
        #expect(mapped.isValid)
    }

    private func arrangementWithLegacyKey(at index: Int) throws -> InventoryArrangement {
        try arrangement(withSlots: [index: "ironbound_barbell"])
    }

    private func arrangement(withSlots mapping: [Int: String]) throws -> InventoryArrangement {
        var slots: [String?] = Array(repeating: nil, count: InventoryArrangement.capacity)
        for (index, value) in mapping { slots[index] = value }
        let json = try JSONEncoder().encode(["slots": slots])
        return try JSONDecoder().decode(InventoryArrangement.self, from: json)
    }
}
