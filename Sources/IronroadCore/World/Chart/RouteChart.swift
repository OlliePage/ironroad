/// What a region's chart shows somebody, by the rules of the world contract: how far they can see (§7), what a fork taken closes
/// (§3.2) and how each place is marked (§2.10). It says nothing of where on the page anything is drawn.
public struct RouteChart: Sendable, Equatable {
    /// The three marks a shown place can have. Each has a shape of its own, so none is told from another by colour alone.
    public enum Mark: Sendable, Equatable { case seen, reached, used }

    public enum LegMark: Sendable, Equatable {
        /// A road that is still to walk.
        case ahead
        /// On the way that led to where they are.
        case walked
        /// A short cut they have the level for, or have not.
        case open, locked
    }

    /// One way to somewhere, leg by leg.
    public struct Way: Sendable, Equatable {
        public let legs: [RouteGraph.Leg]
        /// In Move Points; nil unless every leg has a price.
        public var price: Int? {
            legs.reduce(0) { sum, leg in sum.flatMap { so in leg.price.map { so + $0 } } }
        }
        public var stops: [String] { legs.map(\.to) }
        /// The way it takes at each fork it would decide.
        public var signs: [JourneyRegionPayload.Way] { legs.compactMap(\.sign) }
    }

    public let graph: RouteGraph
    public let trail: RouteTrail
    /// Nil when the trail ends nowhere in this region. Then nothing is shown.
    public let here: RouteGraph.Place?
    public let places: [RouteGraph.Place]
    public let legs: [RouteGraph.Leg]
    /// The way that led here, from the entrance.
    public let walked: [RouteGraph.Leg]

    /// `sight` is how many legs ahead can be seen from each place stood on, and `known` whatever else can be.
    public init(graph: RouteGraph, trail: RouteTrail, sight: Int, known: Set<String> = []) {
        self.graph = graph
        self.trail = trail
        guard let last = trail.stood.last, let here = graph.place(last) else {
            (self.here, places, legs, walked) = (nil, [], [], [])
            return
        }
        self.here = here

        var shut: Set<String> = [], seen: Set<String> = [], way: [RouteGraph.Leg] = [], before: String?
        for stand in trail.stood {
            if let leg = graph.legs.first(where: { $0.from == before && $0.to == stand }) {
                way.append(leg)
                // One road out of a fork taken, and the other is closed for good.
                if leg.gate == nil {
                    shut.formUnion(graph.legs.filter { $0.from == leg.from && $0.gate == nil && $0.id != leg.id }.map(\.id))
                }
            } else {
                // Carried back: the road from here on is to walk again.
                way = Array(way.prefix { $0.from != stand })
            }
            seen.formUnion(graph.reach(from: stand, legs: sight, without: shut))
            before = stand
        }
        // What was seen from further back stays, unless a fork has closed the way to it.
        let shown = seen.intersection(graph.reach(from: last, legs: graph.places.count, without: shut)).union(trail.stood).union(known)
        places = graph.places.filter { shown.contains($0.id) }
        legs = graph.legs.filter { shown.contains($0.from) && shown.contains($0.to) && !shut.contains($0.id) }
        walked = way
    }

    public func mark(of place: RouteGraph.Place) -> Mark {
        // Before anything else: a beaten boss stays beaten for whoever a fight has sent back behind it.
        if trail.used.contains(place.id) { return .used }
        guard trail.stood.contains(place.id) else { return .seen }
        // These give what they have to whoever arrives, once.
        return [.treasure, .event].contains(place.kind) ? .used : .reached
    }

    public func mark(of leg: RouteGraph.Leg) -> LegMark {
        if walked.contains(leg) { return .walked }
        return leg.gate.map { $0.isOpen ? .open : .locked } ?? .ahead
    }

    /// Whether the road there is closed: no lost fight sends anybody back past the campfire they would wake at.
    public func isClosed(_ place: RouteGraph.Place) -> Bool {
        guard let here, let camp = trail.camp.flatMap(graph.place) else { return false }
        return place.depth < min(camp.depth, here.depth)
    }

    /// Whether what a short cut asks still matters: it leaves the road here or further on.
    public func isAhead(_ leg: RouteGraph.Leg) -> Bool {
        guard let here, let start = graph.place(leg.from) else { return false }
        return start.depth >= here.depth
    }

    /// Every way on from here to a shown place, the cheapest first. More than one means there is a fork or a short cut to choose.
    public func ways(to place: String) -> [Way] {
        guard let here, here.id != place else { return [] }
        var found: [Way] = []
        func walk(from: String, _ way: [RouteGraph.Leg]) {
            if from == place { return found.append(Way(legs: way)) }
            for leg in legs where leg.from == from && mark(of: leg) != .locked { walk(from: leg.to, way + [leg]) }
        }
        walk(from: here.id, [])
        return found.enumerated().sorted { a, b in
            (a.element.price ?? 0, a.element.legs.count, a.offset) < (b.element.price ?? 0, b.element.legs.count, b.offset)
        }.map(\.element)
    }

    /// The ways out of the fork they stand at, while nobody has decided it.
    public var choices: [Way] {
        legs.filter { $0.from == here?.id && $0.sign != nil }.map { Way(legs: [$0]) }
    }

    /// The first place that is on this way and not on all of them, which is what tells it from the others.
    public func landmark(of way: Way, among ways: [Way]) -> RouteGraph.Place? {
        way.stops.first { stop in !ways.allSatisfy { $0.stops.contains(stop) } }.flatMap(graph.place)
    }
}
