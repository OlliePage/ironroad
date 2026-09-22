import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@Suite("Bag item context menu")
struct PhoneBagItemMenuTests {
    @Test("Equip disables while an update is in flight; Examine and Cancel never do")
    func equipDisablesWhileUpdating() {
        let enabled = Dictionary(uniqueKeysWithValues: PhoneBagItemMenu
            .rows(itemName: "Ironbound Barbell", isUpdating: true).map { ($0.action, $0.isEnabled) })
        #expect(enabled == [.equip: false, .examine: true, .cancel: true])
    }
}

@Suite("Shield slot two-handed block")
struct PhoneShieldSlotBlockTests {
    private func weapon(_ id: ItemID, name: String, acquiredAt: Date = Date(timeIntervalSince1970: 0)) -> OwnedEquipmentItemPayload {
        OwnedEquipmentItemPayload(
            item: EquipmentItemDefinition(
                id: EquipmentItemID(rawValue: id.rawValue)!,
                name: name,
                lore: "",
                slot: .weapon,
                rarity: .common,
                assetName: "Item_\(id.rawValue)",
                xpBoosts: []
            ),
            sourceWorkoutID: "test-workout",
            acquiredAt: acquiredAt,
            isEquipped: true
        )
    }

    @Test("A two-handed equipped weapon blocks the shield slot and names itself")
    func blockedByTwoHandedWeapon() {
        let barbell = weapon("ironbound_barbell", name: "Ironbound Barbell")
        #expect(PhoneShieldSlotBlock.blockingWeaponName(equippedWeapon: barbell) == "Ironbound Barbell")
    }

    @Test("No equipped weapon leaves the shield slot unblocked")
    func unblockedWithNoWeapon() {
        #expect(PhoneShieldSlotBlock.blockingWeaponName(equippedWeapon: nil) == nil)
    }
}
