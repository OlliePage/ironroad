/// A region's places and the ways between them, as a chart needs them: roads that may fork, and short cuts. A region that is
/// only a list of stops is the same with one road out of each.
public struct RouteGraph: Sendable, Equatable {
    public struct Place: Sendable, Equatable, Identifiable {
        public let id: String
        public let kind: JourneyNodeKind
        public let name: String
        /// Legs from the entrance, by the longest road.
        public let depth: Int
        /// 0 on the main road, and 1 or −1 on a branch to the right or left of it.
        public let lane: Int
        /// On the region's own chart, from its top left.
        public let spot: PagePoint

        public init(id: String, kind: JourneyNodeKind, name: String, depth: Int, lane: Int = 0, spot: PagePoint) {
            (self.id, self.kind, self.name, self.depth, self.lane, self.spot) = (id, kind, name, depth, lane, spot)
        }
    }

    public struct Leg: Sendable, Equatable, Identifiable {
        /// What a short cut asks for, in the words the walk uses.
        public struct Gate: Sendable, Equatable {
            /// "Haul": how it is crossed.
            public let verb: String
            /// "Back 60"
            public let asks: String
            /// "you have 54", or nothing once it is open.
            public let lack: String?
            public var isOpen: Bool { lack == nil }
            /// As the chart writes it beside the lock.
            public var lines: [String] { [verb, asks] + (lack.map { [$0] } ?? []) }

            public init(verb: String, asks: String, lack: String?) { (self.verb, self.asks, self.lack) = (verb, asks, lack) }

            public init(_ shortcut: JourneyRegionPayload.Shortcut) {
                self.init(verb: shortcut.verb, asks: "\(shortcut.skill.displayName) \(shortcut.level)",
                          lack: shortcut.isOpen ? nil : shortcut.youHave)
            }
        }

        public let id: String
        public let from: String
        public let to: String
        /// In Move Points; nil when nobody has said.
        public let price: Int?
        /// Only a short cut has one.
        public let gate: Gate?
        /// What the way it begins holds: only on the two legs out of a fork
        /// nobody has decided yet.
        public let sign: JourneyRegionPayload.Way?

        public init(id: String, from: String, to: String, price: Int?, gate: Gate? = nil, sign: JourneyRegionPayload.Way? = nil) {
            (self.id, self.from, self.to, self.price, self.gate, self.sign) = (id, from, to, price, gate, sign)
        }
    }

    public let id: String
    public let name: String
    public let width: Double
    public let height: Double
    public let places: [Place]
    public let legs: [Leg]

    public init(id: String, name: String, width: Double, height: Double, places: [Place], legs: [Leg]) {
        (self.id, self.name, self.width, self.height, self.places, self.legs) = (id, name, width, height, places, legs)
    }

    /// Nil for a region that was never laid out on a chart, as the one made by hand was not. `levels` open its gates.
    public init?(_ region: WorldRegion, levels: [Skill: Int] = [:]) {
        guard let size = region.contentSize else { return nil }
        var places: [Place] = []
        for node in region.nodes {
            guard let spot = node.position, let kind = JourneyNodeKind(rawValue: node.kind) else { return nil }
            places.append(Place(id: node.id, kind: kind, name: node.name, depth: node.depth, lane: node.lane,
                                spot: PagePoint(x: Double(spot.x), y: Double(spot.y))))
        }
        self.init(id: region.id, name: region.name, width: Double(size.width), height: Double(size.height), places: places,
                  legs: region.legs.map { leg in
                      Leg(id: leg.id, from: leg.from, to: leg.to, price: leg.costMP, gate: leg.gate.flatMap { gate in
                          Skill(rawValue: gate.skill).map { skill in
                              Leg.Gate(JourneyRegionPayload.Shortcut(id: leg.id, fromLeg: 0, toLeg: 0, cost: leg.costMP, skill: skill,
                                                                     level: gate.level, bestLevel: levels[skill, default: 1]))
                          }
                      })
                  })
    }

    public func place(_ id: String) -> Place? { places.first { $0.id == id } }

    /// Everywhere this many legs from here at most. A short cut counts as one, whether or not it is open.
    func reach(from start: String, legs most: Int, without shut: Set<String> = []) -> Set<String> {
        var seen: Set<String> = [start], edge = seen
        for _ in 0..<max(0, most) {
            edge = Set(legs.filter { edge.contains($0.from) && !shut.contains($0.id) }.map(\.to)).subtracting(seen)
            if edge.isEmpty { break }
            seen.formUnion(edge)
        }
        return seen
    }
}

/// Where somebody has been in a region.
public struct RouteTrail: Sendable, Equatable {
    /// Every place stood on, in the order of time. The last is where they are, and being carried back to a campfire is one more.
    public var stood: [String]
    /// The campfire they would wake at.
    public var camp: String?
    /// Where what they dropped still lies.
    public var pile: String?
    /// Places with nothing left that do not say so by their kind: a beaten boss.
    public var used: Set<String>
    /// How the fights at a den or a boss have ended, where any has.
    public var scores: [String: JourneyStopRecordPayload]

    public init(stood: [String], camp: String? = nil, pile: String? = nil, used: Set<String> = [],
                scores: [String: JourneyStopRecordPayload] = [:]) {
        (self.stood, self.camp, self.pile, self.used, self.scores) = (stood, camp, pile, used, scores)
    }
}
