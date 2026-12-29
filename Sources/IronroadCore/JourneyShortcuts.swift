extension JourneyRegionPayload {
    /// A way round one or two stops of the road (`wd-shortcuts`). It opens for
    /// a player whose best level in `skill` has reached `level`, and stays open
    /// when the skill fades, in this region and every later one. It never goes
    /// round anything but plain waypoints, and no two share a stop
    /// (the world contract, 2.2).
    public struct Shortcut: Codable, Sendable, Equatable {
        public let id: String
        public let fromLeg: Int
        public let toLeg: Int
        /// In Move Points: less than the road it goes round.
        public let cost: Int
        public let skill: Skill
        public let level: Int
        /// The best this player has ever reached in `skill`.
        public let bestLevel: Int
        public var isOpen: Bool { bestLevel >= level }

        public init(id: String, fromLeg: Int, toLeg: Int, cost: Int, skill: Skill, level: Int, bestLevel: Int) {
            self.id = id
            self.fromLeg = fromLeg
            self.toLeg = toLeg
            self.cost = cost
            self.skill = skill
            self.level = level
            self.bestLevel = bestLevel
        }

        /// The stops it goes round.
        var skippedLegs: Range<Int> { fromLeg + 1..<toLeg }

        /// What its gate says, "Haul · Back 60": how it is crossed, and what
        /// opens it.
        public var gate: String { "\(verb) · \(skill.displayName) \(level)" }
        /// What a locked one wants and what the player brings, "Back 60, you
        /// have 54". Nil once it is open.
        public var shortfall: String? { isOpen ? nil : "\(skill.displayName) \(level), \(youHave)" }
        public var youHave: String { "you have \(bestLevel)" }
        public var verb: String { WorldRegistry.gateVerbs[skill.rawValue] ?? skill.displayName }
    }

    /// This road with its gates as they stand for a player whose best level in
    /// each skill is in `peakLevels`. Nothing is stored: a skill that fades keeps
    /// its best level, so its gates stay open.
    public func opened(by peakLevels: [Skill: Int]) -> Self {
        Self(
            index: index, name: name, width: width, height: height, stops: stops,
            shortcuts: shortcuts?.map {
                Shortcut(
                    id: $0.id, fromLeg: $0.fromLeg, toLeg: $0.toLeg, cost: $0.cost, skill: $0.skill, level: $0.level,
                    bestLevel: peakLevels[$0.skill, default: 1]
                )
            }
        )
    }
}

/// The way one walk goes: along the road, but for the short cuts it takes. The
/// phone prices a walk with this and the server charges for it with this, so
/// the two cannot disagree.
public struct JourneyRoute: Sendable, Equatable {
    public typealias Shortcut = JourneyRegionPayload.Shortcut

    public let fromLeg: Int
    public let toLeg: Int
    /// In the order they are met.
    public let shortcuts: [Shortcut]

    /// The cheapest way: every open short cut that lies wholly on it.
    public init(from fromLeg: Int, to toLeg: Int, on road: [Shortcut]) {
        self.init(from: fromLeg, to: toLeg, taking: Self.along(road, from: fromLeg, to: toLeg).filter(\.isOpen))
    }

    /// The way a phone asked for. Nil if one of `ids` is not an open short cut
    /// that lies wholly on it, or is named twice.
    public init?(from fromLeg: Int, to toLeg: Int, on road: [Shortcut], taking ids: [String]) {
        let taken = Self.along(road, from: fromLeg, to: toLeg).filter { $0.isOpen && ids.contains($0.id) }
        guard taken.count == ids.count else { return nil }
        self.init(from: fromLeg, to: toLeg, taking: taken)
    }

    private init(from fromLeg: Int, to toLeg: Int, taking shortcuts: [Shortcut]) {
        self.fromLeg = fromLeg
        self.toLeg = toLeg
        self.shortcuts = shortcuts
    }

    /// Those of `road` that lie wholly between two legs, open or not.
    public static func along(_ road: [Shortcut], from fromLeg: Int, to toLeg: Int) -> [Shortcut] {
        road.filter { $0.fromLeg >= fromLeg && $0.toLeg <= toLeg }.sorted { $0.fromLeg < $1.fromLeg }
    }

    public func cost(movePointsPerLeg price: Int) -> Int {
        let byRoad = (toLeg - fromLeg - skippedLegs.count - shortcuts.count) * price
        return shortcuts.reduce(byRoad) { $0 + $1.cost }
    }

    public var skippedLegs: [Int] { shortcuts.flatMap(\.skippedLegs) }

    /// From one stop to the next it comes to: a leg of the road, or a short cut.
    public struct Step: Sendable, Equatable {
        public let from: Int
        public let to: Int
    }

    public var steps: [Step] { Self.steps(from: fromLeg, to: toLeg, goingRound: skippedLegs) }

    /// Every stop it comes to, in order.
    public var arrivals: [Int] { steps.map(\.to) }

    /// The steps of a walk from the log, which keeps what it went round.
    public static func steps(from fromLeg: Int, to toLeg: Int, goingRound skippedLegs: [Int]) -> [Step] {
        let stops = Journey.arrivals(from: fromLeg, to: toLeg).filter { !skippedLegs.contains($0) }
        return zip([fromLeg] + stops, stops).map { Step(from: $0, to: $1) }
    }
}
