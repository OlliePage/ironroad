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

    private func arrangementWithLegacyKey(at index: Int) throws -> InventoryArrangement {
        var slots: [String?] = Array(repeating: nil, count: InventoryArrangement.capacity)
        slots[index] = "ironbound_barbell"
        let json = try JSONEncoder().encode(["slots": slots])
        return try JSONDecoder().decode(InventoryArrangement.self, from: json)
    }
}
