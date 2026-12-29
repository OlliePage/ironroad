import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@Suite("Bag item context menu")
struct PhoneBagItemMenuTests {
    @Test("The menu offers Equip, Drop, Examine and Cancel, and Drop disables while updating")
    func dropRow() {
        let rows = PhoneBagItemMenu.rows(itemName: "Ironbound Barbell", equipVerb: "Wield", isUpdating: true)
        #expect(rows.map(\.action) == [.equip, .drop, .examine, .cancel])
        let enabled = Dictionary(uniqueKeysWithValues: rows.map { ($0.action, $0.isEnabled) })
        #expect(enabled == [.equip: false, .drop: false, .examine: true, .cancel: true])
    }

    @Test("The Barbell's first row reads Wield, keeping its Equip action and id")
    func barbellWields() {
        let rows = PhoneBagItemMenu.rows(itemName: "Ironbound Barbell", equipVerb: "Wield", isUpdating: false)
        #expect(rows.map(\.verb) == ["Wield", "Drop", "Examine", "Cancel"])
        #expect(rows.first?.action == .equip)
        #expect(rows.map(\.accessibilityIdentifier) == [
            "phone.inventory.menu.equip", "phone.inventory.menu.drop",
            "phone.inventory.menu.examine", "phone.inventory.menu.cancel"])
    }

    @Test("A bag weapon's menu is Wield, Examine, Cancel; boots' is Wear, Examine, Cancel")
    func bagWearRows() throws {
        let weapon = try #require(PhoneBagItemMenu.wearRows(for: "plate_flail", isUpdating: false))
        #expect(weapon.map(\.verb) == ["Wield", "Examine", "Cancel"])
        #expect(weapon.map(\.action) == [.wear, .examine, .cancel])
        #expect(weapon.map(\.accessibilityIdentifier) == [
            "phone.inventory.menu.equip", "phone.inventory.menu.examine", "phone.inventory.menu.cancel"])
        let boots = try #require(PhoneBagItemMenu.wearRows(for: "wayfarer_boots", isUpdating: false))
        #expect(boots.map(\.verb) == ["Wear", "Examine", "Cancel"])
    }

    @Test("A broken piece offers Repair where Wear stood, and opens its page even while the bag is changing")
    func brokenRows() throws {
        let hood = try #require(PhoneBagItemMenu.wearRows(for: "leather_hood", isUpdating: true, isBroken: true))
        #expect(hood.map(\.verb) == ["Repair", "Examine", "Cancel"])
        #expect(hood.map(\.action) == [.repair, .examine, .cancel])
        #expect(hood.map(\.isEnabled) == [true, true, true])
        let barbell = PhoneBagItemMenu.rows(itemName: "Ironbound Barbell", equipVerb: "Wield", isUpdating: false, isBroken: true)
        #expect(barbell.map(\.verb) == ["Repair", "Drop", "Examine", "Cancel"])
    }

    @Test("While repairs are stopped a broken piece's menu does not offer one, and its page has no button")
    @MainActor func brokenWhileRepairsAreStopped() throws {
        let hood = try #require(PhoneBagItemMenu.wearRows(for: "leather_hood", isUpdating: false, isBroken: true, canRepair: false))
        #expect(hood.map(\.action) == [.examine, .cancel])
        let barbell = PhoneBagItemMenu.rows(itemName: "Ironbound Barbell", equipVerb: "Wield", isUpdating: false, isBroken: true, canRepair: false)
        #expect(barbell.map(\.action) == [.drop, .examine, .cancel])

        let settings = ConnectionSettings.preview()
        func button(stopped: Bool?) -> String? {
            var bag = InventoryBag(viewModel: PhoneEquipmentViewModel(settings: settings), skills: SkillGridViewModel(settings: settings),
                                   settings: settings, lampSpends: PhoneLampSpendBook(settings: settings),
                                   clueScrolls: PhoneClueScrollStore(settings: settings), place: KitPlace())
            bag.gear = GearPayload(kineticsThousandths: 9_000, pieces: [
                .init(itemID: "leather_hood", left: 0, repairThousandths: 6_000)], repairsStopped: stopped)
            return bag.repairVerb("leather_hood")?.title
        }
        #expect(button(stopped: nil) == "Repair for 6 Kinetics")
        #expect(button(stopped: true) == nil)
    }

    @Test("Wear disables while a wear is in flight; Examine and Cancel stay available")
    func wearDisablesWhileUpdating() throws {
        let rows = try #require(PhoneBagItemMenu.wearRows(for: "wayfarer_boots", isUpdating: true))
        #expect(rows.map(\.isEnabled) == [false, true, true])
    }

    @Test("A stack with no worn slot gets no menu, so food and fragments keep opening their sheet")
    func noSlotNoMenu() {
        #expect(PhoneBagItemMenu.wearRows(for: "bread", isUpdating: false) == nil)
        #expect(PhoneBagItemMenu.wearRows(for: "no_such_item", isUpdating: false) == nil)
    }

    @Test("A lamp's menu offers Rub, Examine and Cancel, each named for the lamp")
    func lampRows() {
        let rows = PhoneBagItemMenu.lampRows(lampName: "Greater Lamp")
        #expect(rows.map(\.action) == [.rub, .examine, .cancel])
        let allEnabled = rows.allSatisfy { $0.isEnabled }
        #expect(allEnabled)
    }

    @Test("The popup is as tall as the rows it shows, so the equipment menu keeps its size")
    func popupFollowsRows() {
        let equipment = PhoneBagItemMenu.rows(itemName: "Ironbound Barbell", equipVerb: "Wield", isUpdating: false).count
        let lamp = PhoneBagItemMenu.lampRows(lampName: "Greater Lamp").count
        let wear = PhoneBagItemMenu.wearRows(for: "wayfarer_boots", isUpdating: false)?.count
        #expect(wear == lamp)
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

    @Test("A two-handed Barbell blocks the shield slot and names itself")
    func blockedByTwoHandedWeapon() {
        let barbell = weapon("ironbound_barbell", name: "Ironbound Barbell")
        let loadout = WornLoadout(equipment: EquipmentStatePayload(items: [barbell]), bagWorn: [:])
        #expect(PhoneShieldSlotBlock.blockingWeaponName(loadout: loadout) == "Ironbound Barbell")
    }

    @Test("A two-handed weapon from the bag blocks the shield slot too")
    func blockedByTwoHandedBagWeapon() throws {
        let twoHanded = try #require(ItemCatalog.all.first { $0.slot == .weapon && $0.twoHanded })
        let loadout = WornLoadout(equipment: nil, bagWorn: [.weapon: twoHanded.id])
        #expect(PhoneShieldSlotBlock.blockingWeaponName(loadout: loadout) == twoHanded.name)
    }

    @Test("A one-handed weapon, or none, leaves the shield slot unblocked")
    func unblockedWithOneHandedOrNoWeapon() {
        #expect(PhoneShieldSlotBlock.blockingWeaponName(loadout: WornLoadout(equipment: nil, bagWorn: [:])) == nil)
        let axe = WornLoadout(equipment: nil, bagWorn: [.weapon: "wood_axe"])
        #expect(PhoneShieldSlotBlock.blockingWeaponName(loadout: axe) == nil)
    }

    @Test("A shield that is on is never drawn as blocked")
    func wornShieldIsNotBlocked() {
        let barbell = weapon("ironbound_barbell", name: "Ironbound Barbell")
        let loadout = WornLoadout(equipment: EquipmentStatePayload(items: [barbell]),
                                  bagWorn: [.shield: "wayfarer_shield"])
        #expect(PhoneShieldSlotBlock.blockingWeaponName(loadout: loadout) == nil)
        // The stale Barbell record is dropped rather than drawn beside the shield.
        #expect(loadout.bySlot[.weapon] == nil)
    }
}
