import IronroadCore
import Testing

@testable import IronroadAppOrchestration

/// The first region has two lists of its stops: the map's, and the road the
/// 3D world lays through them.
@Suite("The Lowlands' road")
struct LowlandsRoadTests {
    @Test("The road leads through the map's stops, in the map's order")
    func theSameStops() {
        let map = WorldMapRegion.lowlands.nodes.sorted { $0.legIndex < $1.legIndex }
        let road = WorldRegion.lowlands
        #expect(road.nodes.map(\.id) == map.map(\.id))
        #expect(road.nodes.map(\.kind) == map.map(\.kind.rawValue))
        #expect(road.boss?.id == map.last?.speciesID)
        #expect(road.nodes.dropLast().map(\.speciesID) == map.dropLast().map(\.speciesID))
        #expect(road.nodes.map(\.gatherTableID) == map.map(\.gatherTableID))
        #expect(road.legs.map(\.from) == map.dropLast().map(\.id))
        #expect(road.legs.map(\.to) == map.dropFirst().map(\.id))
    }
}
