import Foundation

/// What the stops of a region are called, on the road and on its chart.
public struct ParchmentMapProjection: Sendable {
    public let region: WorldMapRegion
    public let avatarLegIndex: Int

    public init(region: WorldMapRegion, avatarLegIndex: Int) {
        self.region = region
        self.avatarLegIndex = avatarLegIndex
    }

    public func title(for node: WorldMapNode) -> String {
        node.name ?? Self.lowlandsTitles[node.id] ?? node.id.replacingOccurrences(of: "_", with: " ").capitalized
    }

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
