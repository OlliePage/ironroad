import Foundation

/// One cosmetic set the session drop table's fragment entry collects toward.
/// `itemID` is the one stacking fragment item `ItemCatalog` carries for this
/// set; there is no separate "set piece" item to unlock yet, only the
/// fragment count `GET /drops` projects against `bag_item`.
public struct FragmentSet: Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let itemID: ItemID

    public init(id: String, name: String, itemID: ItemID) {
        self.id = id
        self.name = name
        self.itemID = itemID
    }
}

/// The three cosmetic sets a rolled fragment can belong to. `it-drop-table`'s
/// fragment entry picks one of these, equal thirds, with its own unit roll;
/// none is rarer than another.
public enum FragmentSets {
    public static let ironFrame = FragmentSet(
        id: "iron_frame", name: "Iron Frame", itemID: "fragment_iron_frame"
    )
    public static let ashIcons = FragmentSet(
        id: "ash_icons", name: "Ash Icons", itemID: "fragment_ash_icons"
    )
    public static let moorPalette = FragmentSet(
        id: "moor_palette", name: "Moor Palette", itemID: "fragment_moor_palette"
    )

    /// Fixed order: also the order the fragment entry's set-pick roll reads.
    public static let all: [FragmentSet] = [ironFrame, ashIcons, moorPalette]

    /// **Assumption**: the spec says only "collect enough of a set"; this is
    /// the number chosen to make that concrete. Ollie may want to tune it.
    public static let fragmentsToUnlock = 5
}
