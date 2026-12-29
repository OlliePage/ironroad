import IronroadCore

extension RouteGraph {
    /// A region the journey can walk: a list of stops, one after another, with its short cuts, and both ways of each fork that is
    /// still open. The names are the ones the walk uses.
    public init(road region: WorldMapRegion, price: Int?) {
        let main = region.nodes.sorted { $0.legIndex < $1.legIndex }, names = ParchmentMapProjection(region: region, avatarLegIndex: 0)
        var places: [Place] = [], road: [Leg] = []
        func add(_ stops: [WorldMapNode], isBranch: Bool = false) {
            places += stops.map { node in
                // Its side of the road, by the stop as far along it.
                let isRight = node.position.x > region.node(atLegIndex: node.legIndex)?.position.x ?? 0
                return Place(id: node.id, kind: JourneyNodeKind(rawValue: node.kind.rawValue) ?? .waypoint, name: names.title(for: node),
                             depth: node.legIndex, lane: !isBranch ? 0 : isRight ? 1 : -1, spot: PagePoint(x: node.position.x, y: node.position.y))
            }
        }
        func join(_ stops: [WorldMapNode]) {
            road += zip(stops, stops.dropFirst()).map { from, to in
                let fork = region.forks.first { $0.isOpen && $0.fromLeg == from.legIndex }
                return Leg(id: "\(from.id)_\(to.id)", from: from.id, to: to.id, price: price, sign: fork?.ways.first { $0.id == to.id })
            }
        }
        add(main)
        join(main)
        for fork in region.forks {
            guard let from = region.node(atLegIndex: fork.fromLeg), let to = region.node(atLegIndex: fork.toLeg) else { continue }
            for way in fork.ways.dropFirst() {
                let stops = way.stops.compactMap { region.stop($0.id) }
                add(stops, isBranch: true)
                join([from] + stops + [to])
            }
        }
        let shortcuts = region.shortcuts.compactMap { shortcut -> Leg? in
            guard let from = region.node(atLegIndex: shortcut.fromLeg), let to = region.node(atLegIndex: shortcut.toLeg) else { return nil }
            return Leg(id: shortcut.id, from: from.id, to: to.id, price: price == nil ? nil : shortcut.cost, gate: Leg.Gate(shortcut))
        }
        self.init(
            id: region.id, name: region.name, width: region.contentSize.width, height: region.contentSize.height,
            places: places, legs: road + shortcuts)
    }
}

extension RouteChart {
    /// The chart of the region somebody is in, from what the server last said. A lost fight that sent them back hides nothing
    /// they had reached. While the server has them in another region than this one, nothing is shown. `pile` is the leg where
    /// what they dropped still lies.
    public init(of region: WorldMapRegion, at leg: Int, state: JourneyStatePayload?, pile: Int? = nil) {
        let isElsewhere = state.map { $0.regionID != region.id } ?? false
        let said = isElsewhere ? nil : state
        func place(_ leg: Int?) -> String? { leg.flatMap(region.node(atLegIndex:))?.id }
        let furthest = max(leg, said?.furthestLeg ?? leg), goneRound = Set(said?.goneRoundLegs ?? [])
        var stood = region.nodes.filter { $0.legIndex <= furthest && !goneRound.contains($0.legIndex) }
            .sorted { $0.legIndex < $1.legIndex }.map(\.id)
        // Being sent back is one more place stood on.
        if let here = place(leg), stood.last != here { stood.append(here) }
        // As far by either way of a fork as by the other.
        let horizon = WorldMapReveal.revealedNodes(in: region, atLegIndex: leg, furthestLeg: said?.furthestLeg).last?.legIndex ?? -1
        let graph = RouteGraph(road: region, price: said?.movePointsPerLeg)
        self.init(
            graph: graph,
            trail: RouteTrail(
                stood: isElsewhere || place(leg) == nil ? [] : stood, camp: place(said?.respawnLeg), pile: place(pile),
                used: said?.bossDefeated == true ? Set(region.nodes.filter { $0.kind == .boss }.map(\.id)) : [],
                scores: Dictionary((said?.stopRecords ?? []).compactMap { score in place(score.leg).map { ($0, score) } }) { $1 }),
            sight: 0, known: Set(graph.places.filter { $0.depth <= horizon }.map(\.id)))
    }

    /// What is said of a place: what it is, and how far off.
    public func detail(of place: RouteGraph.Place) -> String {
        guard let here else { return "Position unavailable" }
        let beaten = place.kind == .boss && mark(of: place) == .used ? "Boss beaten" : nil
        if place.id == here.id { return "You are here · \(beaten ?? graph.name)" }
        let kind = beaten ?? WorldMapNode.Kind(rawValue: place.kind.rawValue)?.chartTitle ?? place.name
        if isClosed(place) { return "\(kind) · behind you for good" }
        let ahead = ways(to: place.id).first?.legs.count
        let legs = ahead ?? here.depth - place.depth
        guard legs > 0 else { return kind }
        return "\(kind) · \(legs) \(legs == 1 ? "leg" : "legs") \(ahead == nil ? "behind" : "ahead")"
    }

    /// What is said of a short cut: what it still asks, or that it is open and what it costs.
    public func detail(of gate: RouteGraph.Leg.Gate, price: Int?) -> String {
        if let lack = gate.lack { return "Short cut · \(gate.asks), \(lack)" }
        return "Short cut · open" + (price.map { " · \(RouteChartOffer.movePoints($0))" } ?? "")
    }

    /// The score with whatever lives at a place, or nil before the first fight there has ended.
    public func score(at place: RouteGraph.Place) -> String? {
        guard let score = trail.scores[place.id] else { return nil }
        func times(_ count: Int) -> String { count == 1 ? "once" : count == 2 ? "twice" : "\(count) times" }
        let won = score.won > 0 ? "You have beaten it \(times(score.won))." : "You have never beaten it."
        return score.lost > 0 ? "It has beaten you \(times(score.lost)). \(won)" : won
    }
}

/// What the chart asks before anybody sets out.
public struct RouteChartOffer: Sendable, Equatable {
    public let way: RouteChart.Way
    /// "8 Move Points", or nothing where no price is known.
    public let price: String?
    /// Set when there are too few Move Points for it.
    public let shortfall: String?
    /// What each way it would take at a fork holds, "Encounter 66% · Spoils ×3".
    public let odds: [String]
    /// What setting out on it does to the other way, and whether it is the harder.
    public let warning: String?

    /// `purse` is the Move Points in hand, nil while nobody has said.
    public init(_ way: RouteChart.Way, purse: Int?) {
        self.way = way
        price = way.price.map(Self.movePoints)
        shortfall = way.price.flatMap { cost in purse.flatMap { $0 < cost ? "You have \($0)" : nil } }
        odds = way.signs.map { "Encounter \(($0.encounterPerMille + 5) / 10)% · Spoils ×\($0.spoils)" }
        switch way.signs.count {
        case 0: warning = nil
        case 1: warning = (way.signs[0].isHarder ? "The harder way. " : "") + "Walk it and the other closes for good."
        default: warning = "Walk it and the others close for good."
        }
    }

    static func movePoints(_ count: Int) -> String { "\(count) Move \(count == 1 ? "Point" : "Points")" }

    /// One for each way there, or with no place asked for, for each way out of the fork they stand at. Where there is a choice each
    /// is told by the first place on its side of a fork and by how the short cut on it is crossed, or else by the first place that
    /// only it goes through.
    public static func all(to place: String?, on chart: RouteChart, purse: Int?) -> [(offer: RouteChartOffer, by: String?)] {
        let ways = place.map(chart.ways(to:)) ?? chart.choices
        return ways.map { way in
            let sides = way.signs.compactMap { chart.graph.place($0.id)?.name }.joined(separator: " and ")
            let told = (sides.isEmpty ? [] : ["By \(sides)"]) + way.legs.compactMap(\.gate?.verb)
            let by = told.isEmpty ? chart.landmark(of: way, among: ways).map { "By \($0.name)" } ?? "By the road" : told.joined(separator: ", ")
            return (RouteChartOffer(way, purse: purse), ways.count > 1 ? by : nil)
        }
    }
}
