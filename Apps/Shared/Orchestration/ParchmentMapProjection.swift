import Foundation
import IronroadCore

/// The chart and journey read the same region, position and reveal policy.
/// Authored chart coordinates describe the parchment artwork, never progress.
public struct ParchmentMapProjection: Sendable {
    public static let contentSize = MapSize(width: 900, height: 1200)
    public let region: WorldMapRegion
    public let avatarLegIndex: Int
    /// The journey's own field, nil from a server that does not send it.
    public let bossDefeated: Bool?
    /// The journey's `furthestLeg`: ground once reached stays on the chart.
    public let furthestLeg: Int?
    /// The journey's `respawnLeg`. The road short of it is closed: no
    /// knock-out goes back that far.
    public let checkpointLeg: Int?

    public init(
        region: WorldMapRegion, avatarLegIndex: Int, bossDefeated: Bool? = nil, furthestLeg: Int? = nil,
        checkpointLeg: Int? = nil
    ) {
        self.region = region
        self.avatarLegIndex = avatarLegIndex
        self.bossDefeated = bossDefeated
        self.furthestLeg = furthestLeg
        self.checkpointLeg = checkpointLeg
    }

    public var currentNode: WorldMapNode? { region.node(atLegIndex: avatarLegIndex) }
    public var revealedNodes: [WorldMapNode] {
        guard currentNode != nil else { return [] }
        return WorldMapReveal.revealedNodes(in: region, atLegIndex: avatarLegIndex, furthestLeg: furthestLeg)
    }

    /// A short cut as the chart draws it: a bow to the left of the road, whose
    /// stops' names are on the right, with its gate half way along.
    public struct Way: Sendable, Equatable, Identifiable {
        public let shortcut: JourneyRegionPayload.Shortcut
        public let start: MapPoint
        /// Where a curve with one control point has it, to pass through `gate`.
        public let bend: MapPoint
        public let gate: MapPoint
        public let end: MapPoint
        public var id: String { shortcut.id }
    }

    /// How far left of the road a gate stands: clear of a traveller on it, with
    /// room for its words when the whole chart is on an iPhone.
    private static let gateDistance = 78.0

    /// Every short cut with both ends on the chart, locked or open.
    public var ways: [Way] {
        let shown = revealedNodes
        return region.shortcuts.compactMap { shortcut in
            let stops = shown.filter { (shortcut.fromLeg...shortcut.toLeg).contains($0.legIndex) }.map(position(for:))
            guard stops.count == shortcut.toLeg - shortcut.fromLeg + 1,
                  let start = stops.first, let end = stops.last, let left = stops.map(\.x).min() else { return nil }
            let gate = MapPoint(x: left - Self.gateDistance, y: (start.y + end.y) / 2)
            let bend = MapPoint(x: 2 * gate.x - (start.x + end.x) / 2, y: gate.y)
            return Way(shortcut: shortcut, start: start, bend: bend, gate: gate, end: end)
        }
    }

    /// Whether a gate stands so close above the traveller that the words over
    /// them would hide it.
    public var hasGateAboveTraveller: Bool {
        guard let here = currentNode.map(position(for:)) else { return false }
        return ways.contains { $0.shortcut.fromLeg <= avatarLegIndex && $0.gate.y < here.y }
    }

    /// What is written at a gate, a line at a time. Nothing once the traveller
    /// is past where it leaves the road.
    public func words(at shortcut: JourneyRegionPayload.Shortcut) -> [String] {
        guard shortcut.fromLeg >= avatarLegIndex else { return [] }
        return shortcut.isOpen ? [shortcut.gate] : [shortcut.gate, shortcut.youHave]
    }

    public func detail(for shortcut: JourneyRegionPayload.Shortcut) -> String {
        let price = "\(shortcut.cost) Move \(shortcut.cost == 1 ? "Point" : "Points")"
        return "Short cut · \(shortcut.shortfall ?? "open · \(price)")"
    }

    public func position(for node: WorldMapNode) -> MapPoint {
        if region.id == WorldMapRegion.lowlands.id, let point = Self.lowlandsPositions[node.id] {
            return point
        }
        return MapPoint(
            x: node.position.x / max(1, region.contentSize.width) * Self.contentSize.width,
            y: node.position.y / max(1, region.contentSize.height) * Self.contentSize.height
        )
    }

    public func title(for node: WorldMapNode) -> String {
        node.name ?? Self.lowlandsTitles[node.id] ?? node.id.replacingOccurrences(of: "_", with: " ").capitalized
    }

    public func detail(for node: WorldMapNode) -> String {
        guard currentNode != nil else { return "Position unavailable" }
        let beaten = node.kind == .boss && bossDefeated == true ? "Boss beaten" : nil
        if node.legIndex == avatarLegIndex { return "You are here · \(beaten ?? region.name)" }
        if node.legIndex < min(checkpointLeg ?? 0, avatarLegIndex) {
            return "\(node.kind.chartTitle) · behind you for good"
        }
        let distance = abs(node.legIndex - avatarLegIndex)
        return "\(beaten ?? node.kind.chartTitle) · \(distance) \(distance == 1 ? "leg" : "legs") \(node.legIndex > avatarLegIndex ? "ahead" : "behind")"
    }

    private static let lowlandsPositions: [String: MapPoint] = [
        "gate": MapPoint(x: 432, y: 1080), "banner": MapPoint(x: 423, y: 978),
        "hearth": MapPoint(x: 420, y: 811), "pedlar": MapPoint(x: 486, y: 686),
        "crossing": MapPoint(x: 473, y: 570), "cache": MapPoint(x: 428, y: 487),
        "cairn": MapPoint(x: 422, y: 415), "scarp": MapPoint(x: 463, y: 336),
        "moor": MapPoint(x: 467, y: 290), "shallows": MapPoint(x: 423, y: 241),
        "causeway": MapPoint(x: 459, y: 193), "anvil": MapPoint(x: 476, y: 139)
    ]
    private static let lowlandsTitles = [
        "gate": "The Gate", "banner": "The Banner", "hearth": "The Hearth",
        "pedlar": "The Pedlar", "crossing": "The Crossing", "cache": "The Cache",
        "cairn": "The Cairn", "scarp": "The Scarp", "moor": "The Moor",
        "shallows": "The Shallows", "causeway": "The Causeway", "anvil": "The Anvil"
    ]
}

extension WorldMapNode.Kind {
    public var chartTitle: String {
        switch self {
        case .waypoint: "Waypoint"
        case .campfire: "Campfire"
        case .merchant: "Merchant"
        case .treasure: "Treasure"
        case .event: "Landmark"
        case .boss: "Boss"
        case .den: "Den"
        case .gather: "Gathering place"
        }
    }
}
