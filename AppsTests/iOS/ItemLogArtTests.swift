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
    /// Shrink this list as art lands.
    private static let noArtYet: Set<String> = [
        "moor_cudgel", "rusted_dirk", "pitch_torch", "iron_maul", "ash_spear", "quarry_blade",
        "ember_brand", "reeve_hammer", "hart_spear", "abbot_blade", "ash_king_brand",
        "leather_jerkin", "leather_leggings", "chain_hauberk", "chain_coif", "chain_leggings",
        "plate_helm", "plate_greaves", "bread", "stew", "pie", "strength_draught",
        "hawkeye_tonic", "stoneskin_draught", "tattered_cape",
        "preservation_potion", "bonus_xp_potion", "knurled_tabard", "twinbell_bracers",
        "chalked_cape", "mile_eaters_leggings", "summit_hood", "tidewater_amulet", "lotus_band",
        "llama_wool_scarf", "stoker_gauntlets", "quarryman_ring", "ironbelly_sash", "willow_wreath"
    ]

    @Test("Every item slot draws from its item id, and has a real picture unless it is a known gap",
          arguments: itemSlots)
    func slotResolvesThroughItemArtwork(slot: ItemLogSlot) throws {
        let itemID = try #require(PhoneItemLogArt.artworkItemID(forSlotID: slot.id))
        let name = ItemArtworkAsset.name(for: itemID, imageExists: Self.imageExists(_:))
        if Self.noArtYet.contains(slot.id) {
            #expect(name == nil, "\(slot.id) now has art; remove it from noArtYet")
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
