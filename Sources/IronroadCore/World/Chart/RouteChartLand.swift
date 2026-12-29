/// The country of one region's chart, in the look of a run's map. It is laid once, round every road the region has, which is
/// slow; after that a chart that shows more of the roads is only a new picture of it, and nothing on the page moves.
public struct RouteChartLand: Sendable {
    public let graph: RouteGraph
    public let page: RouteChartPage
    private let country: MapCountry
    private let seed: UInt64

    public init(_ graph: RouteGraph) {
        let page = RouteChartPage.laid(graph), seed = FNV1a64.hash(graph.id.utf8)
        let lines = [page.entry] + graph.legs.compactMap { page.lines[$0.id] }
        var land = MapLand(way: MapRoad(lines), roads: nil, height: page.height, seed: seed, tip: nil)
        land.kept = Array(page.names.values)
        land.lay([])
        (self.graph, self.page, self.seed, country) = (graph, page, seed, land.country)
    }

    /// The page with only these legs on it.
    public func layout(showing shown: Set<String>) -> InkedMapLayout {
        let legs = graph.legs.filter { shown.contains($0.id) }
        let roads = [page.entry] + legs.filter { $0.gate == nil }.compactMap { page.lines[$0.id] }
        // A short cut is a row of dashes, which the screen draws, but it too may cross a river.
        let seen = roads + legs.filter { $0.gate != nil }.compactMap { page.lines[$0.id] }
        var country = self.country
        // A bridge with no road to it would tell where one goes.
        country.bridges.removeAll { bridge in
            let middle = bridge.start.towards(bridge.end, 0.5)
            return !seen.contains { line in line.contains { $0.distance(to: middle) < MapRoad.half } }
        }
        return InkedMapLayout(page: MapPage(centre: GroundPoint(east: 0, north: 0), metresAcross: MapPage.width, height: page.height),
                              ground: .route, way: MapRoad(roads), roads: roads,
                              patches: InkedMapLayout.patches(roads, height: page.height), country: country, isWhole: true, seed: seed,
                              asked: [])
    }
}

private extension MapRoad {
    /// Several roads, each gone over once and one after another.
    init(_ lines: [[PagePoint]]) {
        let points = lines.flatMap { $0 }
        self.init(points: points, metres: points.indices.map { Double($0) * Self.step }, passes: points.map { _ in 1 }, lines: lines)
    }
}
