import Foundation
import IronroadCore
import SwiftUI
import Testing
import UIKit
@testable import Ironroad

/// Pins the Watch inventory's art for a bag slot with no owned-item record
/// (Ollie, 24 Sep, on inventory dragging: "although clue scroll doesnt
/// render on watch , its just a box"). PR #149 (`it-quests-ui`) put
/// the clue scroll in the bag by id, `ClueScrollBag.idPrefix`-prefixed, with
/// no owned `EquipmentStatePayload` item behind it, so `WatchInventoryCell`
/// fell through to the generic "reserved / available on iPhone" box.
///
/// PR #166's own review flagged the same bug for the phone's other kind of
/// bag-only entry — canonical `bag:`-prefixed stacks (lamps first, then
/// fragments and the session table's ledger-side potions) — as untracked;
/// `sh-watch-bag-stack-art` is that follow-up, covered from
/// `everyStackableItemResolvesToRealWatchArt` down.
@Suite("Watch bag art for a slot with no owned-item record")
struct WatchBagArtTests {
    @Test("A clue scroll or casket bag id draws the Quests glyph, the same art the phone reuses for the scroll",
          arguments: ["abc123", "finished-scroll"])
    func clueBagIDMapsToQuestsArt(scrollID: String) {
        // A casket keeps the scroll's own id (`ClueScrollBag.Entry.id`), so a
        // completed clue never needs a second mapping entry of its own; the
        // Watch can't tell scroll and casket ids apart, so both take the
        // same art and the same "Clue" label.
        let id = ClueScrollBag.idPrefix + scrollID
        #expect(WatchBagArt.entry(forUnownedBagID: id) == WatchBagArt.Entry(assetName: "NavQuests", label: "Clue"))
    }

    @Test("The clue scroll's Watch art asset actually exists in the app bundle")
    func clueScrollArtAssetExists() throws {
        let entry = try #require(WatchBagArt.entry(forUnownedBagID: ClueScrollBag.idPrefix + "abc123"))
        #expect(UIImage(named: entry.assetName) != nil, "\(entry.assetName)")
    }

    @Test("An ordinary owned-item id has no unowned-bag art of its own: it draws through the owned item's asset instead")
    func ownedItemIDHasNoUnownedArt() {
        let id = "\(EquipmentItemID.ironboundBarbell.rawValue)@some-workout"
        #expect(!ClueScrollBag.isClueID(id))
        #expect(WatchBagArt.entry(forUnownedBagID: id) == nil)
    }

    @Test("The currency slot's id has no unowned-bag art: it draws through the Kinetics balance view instead")
    func currencyIDHasNoUnownedArt() {
        #expect(WatchBagArt.entry(forUnownedBagID: InventoryArrangement.currencyID) == nil)
    }

    @Test("No item catalog id or asset name collides with the clue scroll's id prefix")
    func noRealItemCollidesWithTheClueIDPrefix() {
        for definition in ItemCatalog.all {
            #expect(!ClueScrollBag.isClueID(definition.assetName))
            #expect(!ClueScrollBag.isClueID(definition.id.rawValue))
        }
    }

    /// Every catalogue item the bag can hold as a `bag:`-prefixed stack: all
    /// but retired coins, which it never lists, and the Ironbound Barbell,
    /// which has a real `OwnedEquipmentItemPayload` instead.
    private static var stackableItems: [ItemDefinition] {
        ItemCatalog.all.filter { ![ItemCatalog.coins, "ironbound_barbell"].contains($0.id) }
    }

    @Test("Every stackable bag item kind the phone can hold resolves to a real Watch image, not the empty reserved box",
          arguments: stackableItems)
    func everyStackableItemResolvesToRealWatchArt(item: ItemDefinition) throws {
        let id = BagInventoryProjection.Row.id(for: item.id)
        let entry = try #require(WatchBagArt.entry(forUnownedBagID: id), "no Watch art mapped for \(item.id.rawValue)")
        #expect(entry.label == item.name)
        if entry.isSystemImage {
            #expect(UIImage(systemName: entry.assetName) != nil, "\(entry.assetName)")
        } else {
            #expect(UIImage(named: entry.assetName) != nil, "\(entry.assetName)")
        }
    }

    /// Gear out of a loot box goes into the bag as a stack, with no owned
    /// record. Two different finds used to be the same grey box here.
    @Test("Gear from a loot box draws the picture the iPhone shows",
          arguments: ["stack_pin_dirk", "leather_hood", "wayfarer_boots", "road_amulet"])
    func foundGearDrawsItsPicture(id: String) throws {
        let itemID = ItemID(rawValue: id)
        let entry = try #require(WatchBagArt.entry(forUnownedBagID: BagInventoryProjection.Row.id(for: itemID)))
        #expect(!entry.isSystemImage)
        #expect(entry.assetName == ItemArtworkAsset.name(for: itemID, imageExists: { UIImage(named: $0) != nil }))
    }

    @Test("Every lamp grade draws its own compact Roadwarden icon, not a shared placeholder")
    func everyLampGradeHasItsOwnDistinctArt() {
        let entries = LampGrade.allCases.map { grade in
            WatchBagArt.entry(forUnownedBagID: BagInventoryProjection.Row.id(for: grade.itemID))
        }
        #expect(entries.allSatisfy { $0 != nil && $0?.isSystemImage == false })
        #expect(Set(entries.compactMap { $0?.assetName }).count == LampGrade.allCases.count)
    }

    /// TestFlight, 14 October 2026: "Artwork needed for potion". The potions
    /// used to draw the shippingbox SF Symbol here as well as on the phone.
    @Test("Both session-drop potions draw their approved pictures, not the shippingbox symbol",
          arguments: ["bonus_xp_potion", "preservation_potion"])
    func potionDrawsApprovedArt(id: String) throws {
        let itemID = ItemID(rawValue: id)
        let entry = try #require(WatchBagArt.entry(forUnownedBagID: BagInventoryProjection.Row.id(for: itemID)))
        #expect(entry == WatchBagArt.Entry(assetName: "Item_\(id)", label: try #require(ItemCatalog.item(itemID)).name))
        #expect(UIImage(named: entry.assetName) != nil, "\(entry.assetName)")
    }

    @Test("The Roadwarden's boots draw the small copy of the iPhone's picture, not the shippingbox symbol")
    func roadwardenBootsDrawTheirPicture() throws {
        let entry = try #require(WatchBagArt.entry(forUnownedBagID: BagInventoryProjection.Row.id(for: "roadwarden_boots")))
        #expect(entry.assetName == "RoadwardenBootsIcon" && !entry.isSystemImage)
        #expect(UIImage(named: entry.assetName) != nil)
    }

    @Test("A ledger-side item with its own worn slot (the Ironbound Barbell) is never treated as a bag stack, even under the bag: prefix")
    func wornLedgerSideItemIsExcludedFromStackArt() {
        #expect(WatchBagArt.entry(forUnownedBagID: BagInventoryProjection.Row.id(for: "ironbound_barbell")) == nil)
    }

    @MainActor
    @Test("A held stack's count renders through WatchInventoryCell's stackQuantity, not silently ignored")
    func stackQuantityChangesTheRenderedCell() throws {
        let entry = try #require(WatchBagArt.entry(forUnownedBagID: BagInventoryProjection.Row.id(for: "lamp_lesser")))
        func pixels(quantity: Int?) throws -> Data {
            let renderer = ImageRenderer(content: WatchInventoryCell(item: nil, balance: nil, index: 0,
                unownedArt: entry, stackQuantity: quantity).frame(width: 60))
            let image = try #require(renderer.cgImage)
            let data = try #require(image.dataProvider?.data)
            return Data(bytes: try #require(CFDataGetBytePtr(data)), count: CFDataGetLength(data))
        }
        #expect(try pixels(quantity: 4) != pixels(quantity: nil))
    }

    @MainActor
    @Test("A slot showing unowned bag art renders differently from the plain reserved placeholder — this covers only WatchInventoryCell's own rendering branch (built directly here, with unownedArt: supplied by the test itself); it does not exercise WatchInventoryScreen.cell(id:index:), which is what actually has to forward WatchBagArt.entry(forUnownedBagID:) into the cell, and no test covers that call site")
    func unownedArtChangesTheRenderedCell() throws {
        let entry = try #require(WatchBagArt.entry(forUnownedBagID: ClueScrollBag.idPrefix + "abc123"))
        func pixels(unownedArt: WatchBagArt.Entry?) throws -> Data {
            let renderer = ImageRenderer(content: WatchInventoryCell(item: nil, balance: nil, index: 0,
                reserved: true, unownedArt: unownedArt).frame(width: 60))
            let image = try #require(renderer.cgImage)
            let data = try #require(image.dataProvider?.data)
            return Data(bytes: try #require(CFDataGetBytePtr(data)), count: CFDataGetLength(data))
        }
        #expect(try pixels(unownedArt: entry) != pixels(unownedArt: nil))
    }
}
