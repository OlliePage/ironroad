import Foundation

extension WorldRegion {
    /// The first region as a road to walk. It was made by hand, before the
    /// generator, and has only a list of stops (`WorldMapRegion.lowlands`), so
    /// the generator's own steps lay a road through them: the same one for
    /// everybody. `LowlandsRoadTests` holds the two lists together.
    ///
    /// Only a server asks for this. The app draws the document it is sent, as
    /// it does any other region's (`WorldRegion(document:)`).
    public static let lowlands: WorldRegion = {
        let stops: [(id: String, kind: JourneyNodeKind)] = [
            ("gate", .waypoint), ("banner", .waypoint), ("hearth", .campfire), ("pedlar", .merchant),
            ("crossing", .gather), ("cache", .treasure), ("cairn", .event), ("scarp", .waypoint),
            ("moor", .den), ("shallows", .campfire), ("causeway", .gather), ("anvil", .boss),
        ]
        // Only an unknown skill or an empty range could throw, and there is neither.
        var region = try! WorldGenerator.road(
            id: "lowlands", name: "The Lowlands", seed: FNV1a64.hash("lowlands".utf8), biome: "lowland_moor",
            boss: "anvil", legMetres: 120, stops: stops.map { ($0.id, $0.kind.rawValue, "The \($0.id.capitalized)") })
        let grows = ["crossing": "orchard", "causeway": "spring"]
        for index in region.nodes.indices {
            region.nodes[index].gatherTableID = grows[region.nodes[index].id]
            if region.nodes[index].id == "moor" { region.nodes[index].speciesID = "moor_bandit" }
        }
        return region
    }()
}
