import IronroadCore

extension RouteGraph {
    /// A region the journey can walk: a list of stops, one after another. The names are the ones the walk uses.
    public init(road region: WorldMapRegion, price: Int?) {
        let stops = region.nodes.sorted { $0.legIndex < $1.legIndex }, names = ParchmentMapProjection(region: region, avatarLegIndex: 0)
        self.init(
            id: region.id, name: region.name, width: region.contentSize.width, height: region.contentSize.height,
            places: stops.map { node in
                Place(id: node.id, kind: JourneyNodeKind(rawValue: node.kind.rawValue) ?? .waypoint, name: names.title(for: node),
                      depth: node.legIndex, spot: PagePoint(x: node.position.x, y: node.position.y))
            },
            legs: zip(stops, stops.dropFirst()).map { from, to in
                Leg(id: "\(from.id)_\(to.id)", from: from.id, to: to.id, price: price)
            })
    }
}

extension RouteChart {
    /// The chart of the region somebody is in, from what the server last said. Where they have been is every stop as far as the
    /// one they stand on: the journey does not say how far they had got before a fight sent them back. While the server has them
    /// in another region than this one, nothing is shown. `pile` is the leg where what they dropped still lies.
    public init(of region: WorldMapRegion, at leg: Int, state: JourneyStatePayload?, pile: Int? = nil) {
        let isElsewhere = state.map { $0.regionID != region.id } ?? false
        let said = isElsewhere ? nil : state
        let stops = region.nodes.filter { $0.legIndex <= leg }.sorted { $0.legIndex < $1.legIndex }
        self.init(
            graph: RouteGraph(road: region, price: said?.movePointsPerLeg),
            trail: RouteTrail(stood: isElsewhere || region.node(atLegIndex: leg) == nil ? [] : stops.map(\.id),
                              camp: said?.respawnLeg.flatMap(region.node(atLegIndex:))?.id,
                              pile: pile.flatMap(region.node(atLegIndex:))?.id,
                              used: said?.bossDefeated == true ? Set(region.nodes.filter { $0.kind == .boss }.map(\.id)) : []),
            sight: WorldMapReveal.defaultRevealLegs)
    }

    /// What is said of a place: what it is, and how far off.
    public func detail(of place: RouteGraph.Place) -> String {
        guard let here else { return "Position unavailable" }
        let beaten = place.kind == .boss && mark(of: place) == .used ? "Boss beaten" : nil
        if place.id == here.id { return "You are here · \(beaten ?? graph.name)" }
        let kind = beaten ?? WorldMapNode.Kind(rawValue: place.kind.rawValue)?.chartTitle ?? place.name
        let ahead = ways(to: place.id).first?.legs.count
        let legs = ahead ?? here.depth - place.depth
        guard legs > 0 else { return kind }
        return "\(kind) · \(legs) \(legs == 1 ? "leg" : "legs") \(ahead == nil ? "behind" : "ahead")"
    }
}

/// What the chart asks before anybody sets out.
public struct RouteChartOffer: Sendable, Equatable {
    public let way: RouteChart.Way
    /// "8 Move Points", or nothing where no price is known.
    public let price: String?
    /// Set when there are too few Move Points for it.
    public let shortfall: String?

    /// `purse` is the Move Points in hand, nil while nobody has said.
    public init(_ way: RouteChart.Way, purse: Int?) {
        self.way = way
        price = way.price.map { "\($0) Move \($0 == 1 ? "Point" : "Points")" }
        shortfall = way.price.flatMap { cost in purse.flatMap { $0 < cost ? "You have \(max(0, $0))" : nil } }
    }

    /// One for each way there. Where there is a choice each is told by the first place that only it goes through.
    public static func all(to place: String, on chart: RouteChart, purse: Int?) -> [(offer: RouteChartOffer, by: String?)] {
        let ways = chart.ways(to: place)
        return ways.map { way in
            (RouteChartOffer(way, purse: purse), ways.count > 1 ? chart.landmark(of: way, among: ways).map { "By \($0.name)" } ?? "Straight on" : nil)
        }
    }
}
