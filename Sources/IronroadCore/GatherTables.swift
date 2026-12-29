import Foundation

/// One gather node's yield table: entries roll `DropRoll`'s way — every entry
/// independently at its own rate, no coins, no guaranteed pick — over a
/// stream keyed to the arrival, so replay reproduces it and the projection
/// rule holds. Decision 3 of
/// `docs/superpowers/plans/2026-09-06-gathering-nodes.md`.
public struct GatherTable: Sendable, Equatable {
    public let id: String
    public let name: String
    public let entries: [DropEntry]

    public init(id: String, name: String, entries: [DropEntry]) {
        self.id = id
        self.name = name
        self.entries = entries
    }
}

/// The registry of gather tables, and the one way anything rolls one.
///
/// **Assumption** (Decision 3, per the plan): all four tables, every
/// quantity and weight. The items themselves are existing catalogue
/// content — nothing new is authored here.
///
/// A roll takes its numbers in the order of the entries, so a new one goes at
/// the end, where it changes nothing an arrival would have found before it.
public enum GatherTables {
    /// Any gathering may turn up what somebody left behind: about one in six
    /// leaves a piece of junk.
    private static let junk = WildFinds.junk.map { DropEntry(itemID: $0, minimum: 1, maximum: 1, perMille: 18) }

    public static let all: [String: GatherTable] = {
        var tables: [String: GatherTable] = [:]
        for table in [orchard, spring, herbPatch, warren] {
            tables[table.id] = table
        }
        return tables
    }()

    public static let orchard = GatherTable(
        id: "orchard", name: "Orchard",
        entries: [
            DropEntry(itemID: "bread", minimum: 1, maximum: 3, perMille: 600),
            DropEntry(itemID: "pie", minimum: 1, maximum: 1, perMille: 250),
            DropEntry(itemID: "stew", minimum: 1, maximum: 1, perMille: 150),
            DropEntry(itemID: "mug_of_raw_eggs", minimum: 1, maximum: 1, perMille: 333)
        ] + junk
    )

    public static let spring = GatherTable(
        id: "spring", name: "Spring",
        entries: [
            DropEntry(itemID: "stoneskin_draught", minimum: 1, maximum: 1, perMille: 450),
            DropEntry(itemID: "hawkeye_tonic", minimum: 1, maximum: 1, perMille: 350),
            DropEntry(itemID: "stew", minimum: 1, maximum: 1, perMille: 200),
            DropEntry(itemID: "kipper", minimum: 1, maximum: 1, perMille: 333)
        ] + junk
    )

    public static let herbPatch = GatherTable(
        id: "herb_patch", name: "Herb Patch",
        entries: [
            DropEntry(itemID: "strength_draught", minimum: 1, maximum: 1, perMille: 500),
            DropEntry(itemID: "hawkeye_tonic", minimum: 1, maximum: 1, perMille: 300),
            DropEntry(itemID: "bread", minimum: 1, maximum: 2, perMille: 200),
            DropEntry(itemID: "bowl_of_porridge", minimum: 1, maximum: 1, perMille: 333)
        ] + junk
    )

    public static let warren = GatherTable(
        id: "warren", name: "Warren",
        entries: [
            DropEntry(itemID: "stew", minimum: 1, maximum: 2, perMille: 600),
            DropEntry(itemID: "pie", minimum: 1, maximum: 1, perMille: 250),
            DropEntry(itemID: "tattered_cape", minimum: 1, maximum: 1, perMille: 150)
        ] + junk
    )

    public static func table(_ id: String) -> GatherTable? {
        all[id]
    }

    /// `"gather:<region>:<nodeID>"` — the design's (region seed, node id,
    /// arrival ordinal) with `nodeID` the server's leg number, the one
    /// identity `SQLiteJourneyStore` holds for a node (it does not carry
    /// `WorldMapNode`'s own string ids). The arrival ordinal is the stream's
    /// own `ordinals`, not part of the name, so a later arrival at the same
    /// leg draws independently.
    public static func streamName(regionID: String, nodeID: Int) -> String {
        "gather:\(regionID):\(nodeID)"
    }

    /// Every entry independently at its own rate, quantity drawn in its own
    /// range, no coins — `DropRoll`'s shape applied to a table with
    /// `coinsMaximum: 0`. A roll that yields nothing is still a valid gather:
    /// an empty array, not an error.
    public static func roll(tableID: String, stream: inout SeededStream) -> [ItemStack] {
        guard let table = table(tableID) else { return [] }
        let dropTable = DropTable(coinsMinimum: 0, coinsMaximum: 0, entries: table.entries)
        return DropRoll.roll(table: dropTable, stream: &stream)
    }
}
