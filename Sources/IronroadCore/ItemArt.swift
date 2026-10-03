import Foundation

/// The one map from a catalogue item to the picture the apps draw for it
/// (`ItemArtwork(itemID:)` on the phone and Watch). An item is listed here
/// only once its imageset exists in an `Apps/**.xcassets` catalogue;
/// `CatalogueArtTests` checks every name against the folders on disk.
///
/// Nothing is derived from an item id: a guessed `Item_<id>` name for a
/// picture nobody exported made the item log draw blank tiles (F46) and
/// fragments a cardboard box (F31). An item with no approved, exported
/// picture is absent here, its `ItemDefinition.assetName` is empty, and it
/// sits in `Tests/Allowlists/catalogue-art-gaps.txt` until its art lands.
public enum ItemArt {
    /// Every item with real artwork, by the imageset name that holds it.
    /// The names are the catalogues' own: the Barbell kept its first-slice
    /// name, the amulet draws its approved compact revision, and the lamps
    /// and the Roadwarden's boots are the visitor scene's renders.
    static let assetNames: [ItemID: String] = [
        "ironbound_barbell": "EquipmentIronboundBarbell",
        "wood_axe": "Item_wood_axe",
        "leather_hood": "Item_leather_hood",
        "plate_cuirass": "Item_plate_cuirass",
        "wayfarer_boots": "Item_wayfarer_boots",
        "wayfarer_shield": "Item_wayfarer_shield",
        "road_amulet": "Item_road_amulet_compact",
        "roadwarden_boots": "RoadwardenBoots",
        "lamp_lesser": "RoadwardenLampLesser",
        "lamp_standard": "RoadwardenLampStandard",
        "lamp_greater": "RoadwardenLampGreater",
        "lamp_radiant": "RoadwardenLampRadiant"
    ]

    /// The imageset that draws `itemID`, or nil when it has no picture yet.
    public static func assetName(for itemID: ItemID) -> String? {
        assetNames[itemID]
    }

    /// What a catalogue record carries: the real name, or empty for an item
    /// whose art is still owed (the item log's pet slots use the same
    /// empty-name convention).
    static func catalogueAssetName(for itemID: ItemID) -> String {
        assetName(for: itemID) ?? ""
    }
}
