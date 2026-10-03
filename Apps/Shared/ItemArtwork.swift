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

enum ItemArtworkAsset {
    static func name(for itemID: ItemID, imageExists: (String) -> Bool) -> String? {
        let name: String?
        switch itemID.rawValue {
        case "ironbound_barbell": name = "EquipmentIronboundBarbell"
        case "roadwarden_boots": name = "RoadwardenBoots"
        case "road_amulet": name = EquipmentArtAsset.roadAmulet.assetName
        case "lamp_lesser": name = "RoadwardenLampLesser"
        case "lamp_standard": name = "RoadwardenLampStandard"
        case "lamp_greater": name = "RoadwardenLampGreater"
        case "lamp_radiant": name = "RoadwardenLampRadiant"
        default:
            name = ItemCatalog.item(itemID)?.assetName
                ?? EquipmentArtAsset(rawValue: itemID.rawValue)?.assetName
        }
        guard let name, imageExists(name) else { return nil }
        return name
    }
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

    var body: some View {
        Group {
            if let name = ItemArtworkAsset.name(for: itemID, imageExists: { UIImage(named: $0) != nil }) {
                switch fit {
                case .contained: Image(name).resizable().renderingMode(.original).scaledToFit()
                case .slot: ItemSlotArtwork(assetName: name)
                }
            } else {
                Image(systemName: "shippingbox.fill").resizable().scaledToFit()
                    .foregroundStyle(IronroadStyle.phoneBronze).padding(8)
            }
        }
        .accessibilityHidden(true)
    }
}
