import IronroadCore
import Testing
import UIKit

@testable import Ironroad

/// TestFlight, 8 October 2026: the Adventure Log collection showed blank
/// boxes for the Barbell and the lamps because it guessed an `Item_<id>`
/// asset name instead of asking `ItemArtworkAsset` like Inventory does.
@Suite("Item log artwork")
struct ItemLogArtTests {
    private static func imageExists(_ name: String) -> Bool { UIImage(named: name) != nil }

    private static var itemSlots: [ItemLogSlot] {
        ItemLogCatalogue.all.filter { $0.itemID != nil }
    }

    /// Items with no picture anywhere in the app yet; they show the bronze box.
    /// Shrink the list as art lands. A copy of it comes with these tests.
    private static let gapList = "game/tests/Allowlists/catalogue-art-gaps.txt"
    private static func noArtYet() throws -> Set<String> {
        let file = try #require(Bundle(for: ItemLogArtTestBundle.self).url(forResource: "catalogue-art-gaps", withExtension: "txt"))
        let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: .newlines)
        return Set(lines.map { $0.prefix { $0 != "#" }.trimmingCharacters(in: .whitespaces) }).subtracting([""])
    }

    @Test("Every item slot draws from its item id, and has a real picture unless it is a known gap",
          arguments: itemSlots)
    func slotResolvesThroughItemArtwork(slot: ItemLogSlot) throws {
        let itemID = try #require(PhoneItemLogArt.artworkItemID(forSlotID: slot.id))
        let name = ItemArtworkAsset.name(for: itemID, imageExists: Self.imageExists(_:))
        if try Self.noArtYet().contains(slot.id) {
            #expect(name == nil, "\(slot.id) now has art; take it out of \(Self.gapList)")
        } else {
            #expect(name != nil, "no artwork for \(slot.id)")
        }
    }

    @Test("The Barbell and all four lamps resolve to their real pictures")
    func barbellAndLampsResolve() {
        let expected = [
            "ironbound_barbell": "EquipmentIronboundBarbell",
            "lamp_lesser": "RoadwardenLampLesser", "lamp_standard": "RoadwardenLampStandard",
            "lamp_greater": "RoadwardenLampGreater", "lamp_radiant": "RoadwardenLampRadiant",
            "roadwarden_boots": "RoadwardenBoots"
        ]
        for (id, asset) in expected {
            let itemID = PhoneItemLogArt.artworkItemID(forSlotID: id)
            #expect(itemID != nil)
            #expect(itemID.flatMap { ItemArtworkAsset.name(for: $0, imageExists: Self.imageExists(_:)) } == asset)
            // The old guess, which is what left these tiles blank.
            #expect(UIImage(named: "Item_\(id)") == nil)
        }
    }

    @Test("Pet slots keep their skill icon rather than an item picture")
    func petSlotsHaveNoItemID() {
        for slot in ItemLogCatalogue.all where slot.petSkill != nil {
            #expect(PhoneItemLogArt.artworkItemID(forSlotID: slot.id) == nil)
        }
    }
}

/// Swift Testing has no class of its own for `Bundle(for:)` to find.
private final class ItemLogArtTestBundle {}
