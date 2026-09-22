import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@Suite("Bag item context menu")
struct PhoneBagItemMenuTests {
    @Test("Equip and Examine carry the item name in OSRS verb-then-name order; Cancel carries none")
    func rowShape() {
        let rows = PhoneBagItemMenu.rows(itemName: "Ironbound Barbell", isUpdating: false)
        #expect(rows.map(\.action) == [.equip, .examine, .cancel])
        #expect(rows.map(\.verb) == ["Equip", "Examine", "Cancel"])
        #expect(rows[0].itemName == "Ironbound Barbell")
        #expect(rows[1].itemName == "Ironbound Barbell")
        #expect(rows[2].itemName == nil)
        #expect(rows.allSatisfy { $0.isEnabled })
    }

    @Test("Equip disables while an update is in flight; Examine and Cancel never do")
    func equipDisablesWhileUpdating() {
        let rows = PhoneBagItemMenu.rows(itemName: "Ironbound Barbell", isUpdating: true)
        #expect(!rows[0].isEnabled)
        #expect(rows[1].isEnabled)
        #expect(rows[2].isEnabled)
    }

    @Test("Each row carries the identifier and accessibility label the phone screen wires up")
    func identifiersAndLabels() {
        let rows = PhoneBagItemMenu.rows(itemName: "Ironbound Barbell", isUpdating: false)
        #expect(rows[0].accessibilityIdentifier == "phone.inventory.menu.equip")
        #expect(rows[1].accessibilityIdentifier == "phone.inventory.menu.examine")
        #expect(rows[2].accessibilityIdentifier == "phone.inventory.menu.cancel")
        #expect(rows[0].accessibilityLabel == "Equip Ironbound Barbell")
        #expect(rows[1].accessibilityLabel == "Examine Ironbound Barbell")
        #expect(rows[2].accessibilityLabel == "Cancel")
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
