import Foundation

/// The server's own copy of `WorldMapNode.Kind`'s cases and raw values.
/// `IronroadCore` cannot import `IronroadAppOrchestration`, where that type
/// lives, so this is a second, independent declaration rather than a shared
/// one — exactly the situation `Journey.Constants.regionLegCounts` is
/// already in for `WorldMapRegion.lowlands.legCount`.
/// `WorldMapRegionTests.journeyMirrorsTheNodeKinds` is the one place both
/// are visible, and pins that every raw value here matches
/// `WorldMapNode.Kind`'s.
public enum JourneyNodeKind: String, Sendable, Equatable, Codable, CaseIterable {
    case waypoint
    case campfire
    case merchant
    case treasure
    case event
    case boss
    case den
    case gather
}

/// The one calibrated number a node behaviour needs beyond the treasure
/// tables themselves: how often an event node pays a lamp rather than
/// rolling for a clue scroll.
///
/// Decision 3 of `docs/superpowers/plans/2026-09-06-node-behaviours.md`.
public struct JourneyNodeRules: Sendable, Equatable {
    /// Chance, in a thousand, that an event node pays a lamp outright rather
    /// than rolling the clue-scroll seam. **Assumption**, per the plan.
    public var eventLampPerMille: Int
    /// How many past gathers `GET /journey`'s `recentGathers` reports,
    /// newest first (fixer item 8 of the gathering-nodes plan) — read-side
    /// recovery for a client that lost a spend response. **Assumption**: 20.
    public var maximumRecentGathersListed: Int

    public init(eventLampPerMille: Int = 500, maximumRecentGathersListed: Int = 20) {
        self.eventLampPerMille = eventLampPerMille
        self.maximumRecentGathersListed = maximumRecentGathersListed
    }

    public static let `default` = JourneyNodeRules()

    public enum ValidationError: Error, Sendable, Equatable {
        case invalidEventLampPerMille
        case invalidMaximumRecentGathersListed
    }

    /// Refuses a rules value whose `eventLampPerMille` sits outside
    /// `0...1,000` — the same denominator `SeededStream.passes(perMille:)`
    /// draws against, so a value outside it could never be reached exactly
    /// as written — or whose `maximumRecentGathersListed` is not positive,
    /// which would report an always-empty list.
    public func validate() throws(ValidationError) {
        guard eventLampPerMille >= 0, eventLampPerMille <= SeededStream.perMilleDenominator else {
            throw .invalidEventLampPerMille
        }
        guard maximumRecentGathersListed >= 1 else {
            throw .invalidMaximumRecentGathersListed
        }
    }
}

/// The treasure and event nodes' loot tables: a single guaranteed weighted
/// pick, never `DropRoll`'s independent per-entry rolls — a treasure or
/// event node always pays exactly one item, never zero.
///
/// Decision 3 of `docs/superpowers/plans/2026-09-06-node-behaviours.md`.
public enum TreasureTable {
    /// One weighted choice. `perMille` entries need not sum to 1,000 —
    /// `pick` draws across the supplied entries' own total, which is the
    /// "normalise the weights" the plan calls for.
    public struct Entry: Sendable, Equatable {
        public let itemID: ItemID
        public let perMille: Int

        public init(itemID: ItemID, perMille: Int) {
            self.itemID = itemID
            self.perMille = perMille
        }
    }

    /// The treasure node's table. **Assumption**, per the plan.
    public static let `default`: [Entry] = [
        Entry(itemID: "lamp_standard", perMille: 400),
        Entry(itemID: "lamp_greater", perMille: 150),
        Entry(itemID: "lamp_radiant", perMille: 50),
        Entry(itemID: "stew", perMille: 200),
        Entry(itemID: "pie", perMille: 200)
    ]

    /// The event node's lamp grade, drawn when the node pays a lamp rather
    /// than a clue scroll. **Assumption**, per the plan.
    public static let lampWeights: [Entry] = [
        Entry(itemID: "lamp_lesser", perMille: 500),
        Entry(itemID: "lamp_standard", perMille: 300),
        Entry(itemID: "lamp_greater", perMille: 150),
        Entry(itemID: "lamp_radiant", perMille: 50)
    ]

    /// A single guaranteed pick, quantity 1: draws `1...total` over
    /// `entries`' own `perMille` sum and walks the cumulative weight,
    /// `DropRoll`'s style of draw applied to one guaranteed item instead of
    /// several independent chances.
    public static func pick(stream: inout SeededStream, entries: [Entry] = `default`) -> ItemStack {
        let total = entries.reduce(0) { $0 + $1.perMille }
        precondition(total > 0, "TreasureTable.pick requires at least one positively weighted entry")
        let roll = stream.draw(1, total)
        var cumulative = 0
        for entry in entries {
            cumulative += entry.perMille
            if roll <= cumulative {
                return ItemStack(itemID: entry.itemID, quantity: 1)
            }
        }
        // Unreachable while `cumulative` reaches `total` at the last entry
        // and `roll` never exceeds it; kept as a defined fallback rather
        // than a forced unwrap.
        return ItemStack(itemID: entries[entries.count - 1].itemID, quantity: 1)
    }
}
