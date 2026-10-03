import IronroadCore
import SwiftUI
import UIKit

/// Approved appearance assets and DEBUG review candidates; no ownership or gameplay rules.
enum EquipmentArtAsset: String, CaseIterable, Identifiable {
    case woodAxe = "wood_axe"
    case leatherHood = "leather_hood"
    case plateCuirass = "plate_cuirass"
    case wayfarerBoots = "wayfarer_boots"
    case wayfarerShield = "wayfarer_shield"
    case roadAmulet = "road_amulet"
    #if DEBUG
    case roadAmuletCompact = "road_amulet_compact"
    #endif

    var id: String { rawValue }
    var assetName: String { self == .roadAmulet ? "Item_road_amulet_compact" : "Item_\(rawValue)" }
    var itemID: ItemID { ItemID(rawValue: rawValue) }
    var name: String {
        switch self {
        case .woodAxe: "Woodcutter's Axe"
        case .leatherHood: "Leather Hood"
        case .plateCuirass: "Plate Cuirass"
        case .wayfarerBoots: "Wayfarer's Boots"
        case .wayfarerShield: "Wayfarer's Shield"
        case .roadAmulet: "Road Amulet"
        #if DEBUG
        case .roadAmuletCompact: "Compact amulet reference"
        #endif
        }
    }
}

/// The phone's and Watch's one item-art lookup. The item-to-picture table is
/// `ItemArt` in IronroadCore, where `CatalogueArtTests` checks every name
/// against the imagesets on disk; this adds only the DEBUG art proof's review
/// candidates (`EquipmentArtAsset`) and the per-device "is it in this app's
/// catalogue" check (the lamps' and Roadwarden boots' renders are iOS-only).
enum ItemArtworkAsset {
    static func name(for itemID: ItemID, imageExists: (String) -> Bool) -> String? {
        guard let name = ItemArt.assetName(for: itemID)
                ?? EquipmentArtAsset(rawValue: itemID.rawValue)?.assetName,
              imageExists(name)
        else { return nil }
        return name
    }
}

extension EquipmentItemDefinition {
    /// The same table's name for an owned equipment item, for the Watch's
    /// views that take an asset name rather than an item id. Empty when the
    /// item has no picture yet, never a name derived from its id.
    var artworkAssetName: String { ItemArt.assetName(for: id.itemID) ?? "" }
}

/// The same contained artwork serves real bag rows, item details and art proofs.
/// Its caller supplies ownership, quantities and accessible item descriptions.
struct ItemArtwork: View {
    enum Fit {
        /// The whole picture, margins included: reveals, details and proofs.
        case contained
        /// Trimmed to the visible item and inset evenly: inventory slots.
        case slot
    }

    let itemID: ItemID
    var fit: Fit = .contained
    /// Slot fit only: pixel-art grids pass `.none`, as `ItemSlotArtwork` takes.
    var interpolation: Image.Interpolation = .high

    var body: some View {
        Group {
            if let name = ItemArtworkAsset.name(for: itemID, imageExists: { UIImage(named: $0) != nil }) {
                switch fit {
                case .contained: Image(name).resizable().renderingMode(.original).scaledToFit()
                case .slot: ItemSlotArtwork(assetName: name, interpolation: interpolation)
                }
            } else {
                Image(systemName: "shippingbox.fill").resizable().scaledToFit()
                    .foregroundStyle(IronroadStyle.phoneBronze).padding(8)
            }
        }
        .accessibilityHidden(true)
    }
}
