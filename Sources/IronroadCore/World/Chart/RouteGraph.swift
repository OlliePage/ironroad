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
        /// What a short cut asks for: the skill, and its level.
        public struct Gate: Sendable, Equatable {
            public let skill: String
            public let level: Int

            public init(skill: String, level: Int) { (self.skill, self.level) = (skill, level) }

            /// "Climb · 70": what is done there and the level it wants, never the skill's own name (§9.3).
            public var words: String { "\(Self.verbs[skill] ?? "Pass") · \(level)" }

            /// World contract §2.9.
            private static let verbs = [
                "quads": "Climb", "calves": "Climb", "back": "Haul", "biceps": "Haul", "chest": "Force", "triceps": "Force",
                "shoulders": "Hoist", "glutes": "Leap", "hamstrings": "Leap", "core": "Balance", "forearms": "Grip",
                "endurance": "Cross", "conditioning": "Sprint", "flexibility": "Squeeze", "prayer": "Walk on water",
            ]
        }

        public let id: String
        public let from: String
        public let to: String
        /// In Move Points; nil when nobody has said.
        public let price: Int?
        /// Only a short cut has one.
        public let gate: Gate?

        public init(id: String, from: String, to: String, price: Int?, gate: Gate? = nil) {
            (self.id, self.from, self.to, self.price, self.gate) = (id, from, to, price, gate)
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

    /// Nil for a region that was never laid out on a chart, as the one made by hand was not.
    public init?(_ region: WorldRegion) {
        guard let size = region.contentSize else { return nil }
        var places: [Place] = []
        for node in region.nodes {
            guard let spot = node.position, let kind = JourneyNodeKind(rawValue: node.kind) else { return nil }
            places.append(Place(id: node.id, kind: kind, name: node.name, depth: node.depth, lane: node.lane,
                                spot: PagePoint(x: Double(spot.x), y: Double(spot.y))))
        }
        self.init(id: region.id, name: region.name, width: Double(size.width), height: Double(size.height), places: places,
                  legs: region.legs.map { leg in
                      Leg(id: leg.id, from: leg.from, to: leg.to, price: leg.costMP,
                          gate: leg.gate.map { Leg.Gate(skill: $0.skill, level: $0.level) })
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
    /// The short cuts they have the level for.
    public var open: Set<String>
    /// Places with nothing left that do not say so by their kind: a beaten boss.
    public var used: Set<String>

    public init(stood: [String], camp: String? = nil, pile: String? = nil, open: Set<String> = [], used: Set<String> = []) {
        (self.stood, self.camp, self.pile, self.open, self.used) = (stood, camp, pile, open, used)
    }
}
