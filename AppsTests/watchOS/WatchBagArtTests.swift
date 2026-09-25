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

    @MainActor
    @Test("A slot showing unowned bag art renders differently from the plain reserved placeholder — this covers only WatchInventoryCell's own rendering branch (built directly here, with unownedArt: supplied by the test itself); it does not exercise WatchInventoryScreen.cell(id:index:), which is what actually has to forward WatchBagArt.entry(forUnownedBagID:) into the cell, and no test covers that call site")
    func unownedArtChangesTheRenderedCell() throws {
        let entry = try #require(WatchBagArt.entry(forUnownedBagID: ClueScrollBag.idPrefix + "abc123"))
        func pixels(unownedArt: WatchBagArt.Entry?) throws -> Data {
            let renderer = ImageRenderer(content: WatchInventoryCell(item: nil, balance: nil, index: 0,
                large: false, reserved: true, unownedArt: unownedArt).frame(width: 60))
            let image = try #require(renderer.cgImage)
            let data = try #require(image.dataProvider?.data)
            return Data(bytes: try #require(CFDataGetBytePtr(data)), count: CFDataGetLength(data))
        }
        #expect(try pixels(unownedArt: entry) != pixels(unownedArt: nil))
    }
}
