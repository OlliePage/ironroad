import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@Suite("Bag item context menu")
struct PhoneBagItemMenuTests {
    @Test("The menu offers Equip, Drop, Examine and Cancel, and Drop disables while updating")
    func dropRow() {
        let rows = PhoneBagItemMenu.rows(itemName: "Ironbound Barbell", isUpdating: true)
        #expect(rows.map(\.action) == [.equip, .drop, .examine, .cancel])
        let enabled = Dictionary(uniqueKeysWithValues: rows.map { ($0.action, $0.isEnabled) })
        #expect(enabled == [.equip: false, .drop: false, .examine: true, .cancel: true])
    }

    @Test("A lamp's menu offers Rub, Examine and Cancel, each named for the lamp")
    func lampRows() {
        let rows = PhoneBagItemMenu.lampRows(lampName: "Greater Lamp")
        #expect(rows.map(\.action) == [.rub, .examine, .cancel])
        #expect(rows.map(\.accessibilityLabel) == ["Rub Greater Lamp", "Examine Greater Lamp", "Cancel"])
        let allEnabled = rows.allSatisfy { $0.isEnabled }
        #expect(allEnabled)
    }

    @Test("The popup is as tall as the rows it shows, so the equipment menu keeps its size")
    func popupFollowsRows() {
        let equipment = PhoneBagItemMenu.rows(itemName: "Ironbound Barbell", isUpdating: false).count
        let lamp = PhoneBagItemMenu.lampRows(lampName: "Greater Lamp").count
        #expect(equipment == PhoneBagItemMenu.equipmentRowCount)
        #expect(PhoneBagItemMenu.popupHeight(rowCount: equipment) - PhoneBagItemMenu.popupHeight(rowCount: lamp)
            == PhoneBagItemMenu.rowHeight + 1)
        let slot = CGRect(x: 0, y: 0, width: 80, height: 60)
        let container = CGSize(width: 348, height: 467)
        #expect(PhoneBagItemMenu.placement(for: slot, in: container, rowCount: lamp).frame.height
            == PhoneBagItemMenu.popupHeight(rowCount: lamp))
    }

    /// The 28 slot frames `PhoneInventoryScreen` lays out for a bag of this
    /// size: four columns 6pt apart, seven rows sharing the height left after
    /// the summary line.
    private func slotFrames(width: CGFloat, height: CGFloat) -> [CGRect] {
        let spacing: CGFloat = 6
        let rowHeight = max(30, (height - 40 - 36) / 7)
        let slotWidth = (width - spacing * 3) / 4
        return (0..<28).map { index in
            CGRect(x: CGFloat(index % 4) * (slotWidth + spacing), y: CGFloat(index / 4) * (rowHeight + spacing),
                   width: slotWidth, height: rowHeight)
        }
    }

    // Ollie's iPhone 17 Pro, measured from his 2026-09-23 screenshot: the bag
    // grid is 348pt wide and, with the summary line, 467pt tall.
    private let iPhone17Pro = CGSize(width: 348, height: 467)

    @Test("On an iPhone 17 Pro every slot opens the menu full width above or below, clear of the item")
    func fullWidthOnIPhone17Pro() {
        for slot in slotFrames(width: iPhone17Pro.width, height: iPhone17Pro.height) {
            let placement = PhoneBagItemMenu.placement(for: slot, in: iPhone17Pro)
            #expect(placement.frame.minX == 0 && placement.frame.width == iPhone17Pro.width)
            #expect(placement.pointerEdge == .top || placement.pointerEdge == .bottom)
            #expect(!placement.frame.intersects(slot), "menu covers slot at \(slot)")
            #expect(placement.frame.minY >= 0 && placement.frame.maxY <= iPhone17Pro.height)
        }
    }

    @Test("Top rows open below the item and bottom rows above it, with the pointer on the item")
    func opensTowardTheRoom() {
        let slots = slotFrames(width: iPhone17Pro.width, height: iPhone17Pro.height)
        let top = PhoneBagItemMenu.placement(for: slots[1], in: iPhone17Pro)
        #expect(top.pointerEdge == .top)
        #expect(top.frame.minY > slots[1].maxY)
        #expect(abs(top.pointer.midX - slots[1].midX) < 0.001)
        #expect(top.pointer.minY > slots[1].maxY && top.pointer.maxY > top.frame.minY)

        let bottom = PhoneBagItemMenu.placement(for: slots[25], in: iPhone17Pro)
        #expect(bottom.pointerEdge == .bottom)
        #expect(bottom.frame.maxY < slots[25].minY)
        #expect(abs(bottom.pointer.midX - slots[25].midX) < 0.001)
        #expect(bottom.pointer.maxY < slots[25].minY && bottom.pointer.minY < bottom.frame.maxY)
    }

    @Test("When the bag is too short above and below, the menu opens beside the item instead")
    func besideWhenShort() {
        let short = CGSize(width: 348, height: 380)
        let middle = slotFrames(width: short.width, height: short.height)[13]
        let placement = PhoneBagItemMenu.placement(for: middle, in: short)
        #expect(placement.pointerEdge == .leading)
        #expect(placement.frame.minX > middle.maxX)
        #expect(abs(placement.pointer.midY - middle.midY) < 0.001)
    }

    @Test("On any phone-sized bag, no slot's menu covers the item or leaves the bag")
    func neverCoversTheItem() {
        for width in [320.0, 348, 390] as [CGFloat] {
            for height in [300.0, 380, 467, 540] as [CGFloat] {
                let container = CGSize(width: width, height: height)
                for slot in slotFrames(width: width, height: height) {
                    let placement = PhoneBagItemMenu.placement(for: slot, in: container)
                    #expect(!placement.frame.intersects(slot), "\(container): menu covers slot at \(slot)")
                    #expect(!placement.pointer.intersects(slot), "\(container): pointer covers slot at \(slot)")
                    #expect(placement.frame.minX >= 0 && placement.frame.maxX <= width)
                    #expect(placement.frame.minY >= 0 && placement.frame.maxY <= height)
                }
            }
        }
    }
}

/// Audit F34: owned boots and a shield sat in the bag with no way to wear
/// them; only the Barbell's legacy copy had Equip. These run over the whole
/// catalogue, so a new item with a slot fails here until it can be worn.
@Suite("Every owned item with a slot has an Equip path")
struct PhoneBagWearPathTests {
    private var wearable: [ItemDefinition] { ItemCatalog.all.filter { $0.slot != nil } }

    @Test("Every catalogue item with a slot opens a menu offering Wear, enabled")
    func everyItemWithASlotCanBeWorn() throws {
        #expect(wearable.count >= 10)
        for item in wearable {
            let menu = try #require(
                PhoneBagItemMenu.stackMenu(for: .init(itemID: item.id, quantity: 1), worn: [:], isUpdating: false),
                "\(item.id.rawValue) has no bag menu")
            #expect(menu.title == item.name)
            #expect(menu.rows.map(\.action) == [.wear, .examine, .cancel], "\(item.id.rawValue)")
            #expect(menu.rows.first?.isEnabled == true)
            #expect(menu.rows.first?.accessibilityLabel == "Wear \(item.name)")
        }
    }

    @Test("A worn item's spare copy offers Remove, and both disable while a wear is in flight")
    func wornItemOffersRemove() throws {
        for item in wearable {
            let slot = try #require(item.slot)
            let menu = try #require(PhoneBagItemMenu.stackMenu(
                for: .init(itemID: item.id, quantity: 2), worn: [slot: item.id], isUpdating: true))
            #expect(menu.rows.map(\.action) == [.remove, .examine, .cancel], "\(item.id.rawValue)")
            #expect(menu.rows.first?.isEnabled == false)
        }
    }

    @Test("Lamps keep their Rub menu; food, potions and fragments open their detail")
    func otherStacks() {
        let lamp = PhoneBagItemMenu.stackMenu(for: .init(itemID: "lamp_greater", quantity: 1), worn: [:], isUpdating: false)
        #expect(lamp?.rows.map(\.action) == [.rub, .examine, .cancel])
        for item in ItemCatalog.all where item.slot == nil && LampGrade(itemID: item.id) == nil {
            #expect(PhoneBagItemMenu.stackMenu(for: .init(itemID: item.id, quantity: 1), worn: [:], isUpdating: false) == nil,
                    "\(item.id.rawValue)")
        }
    }

    @Test("Every item the bag reports worn fills its slot on the worn equipment screen")
    func everyWornItemFillsItsSlot() throws {
        for item in wearable {
            let slot = try #require(item.slot)
            let contents = PhoneWornSlotContent.resolve(legacyWeapon: nil, worn: [slot: item.id])
            #expect(contents == [slot: .catalogue(item)], "\(item.id.rawValue)")
        }
        // An entry naming the wrong slot or an unknown item draws nothing.
        #expect(PhoneWornSlotContent.resolve(legacyWeapon: nil, worn: [.head: "wayfarer_boots"]).isEmpty)
        #expect(PhoneWornSlotContent.resolve(legacyWeapon: nil, worn: [.head: "not_an_item"]).isEmpty)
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

    @Test("A one-handed bag weapon leaves the shield slot open")
    func unblockedByOneHandedWornWeapon() throws {
        let axe = try #require(ItemCatalog.item("wood_axe"))
        #expect(PhoneShieldSlotBlock.blockingWeaponName(equippedWeapon: nil, wornWeapon: .catalogue(axe)) == nil)
    }

    @Test("No equipped weapon leaves the shield slot unblocked")
    func unblockedWithNoWeapon() {
        #expect(PhoneShieldSlotBlock.blockingWeaponName(equippedWeapon: nil) == nil)
    }
}
