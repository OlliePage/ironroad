extension JourneyRegionPayload {
    /// A stretch where the road is two roads side by side (the world contract, 3.2): as many legs by either, and one road again
    /// before the boss. Whoever walks into one has closed the other for good, and waking short of it opens nothing.
    public struct Fork: Codable, Sendable, Equatable {
        /// The stop the road divides at, and the one where it is one road again.
        public let fromLeg: Int
        public let toLeg: Int
        /// Both while there is still a choice, first the one whose stops the road lists. After it, only the one that was taken.
        public let ways: [Way]
        public var isOpen: Bool { ways.count > 1 }
        /// The stops of either way.
        var legs: Range<Int> { fromLeg + 1..<toLeg }

        public init(fromLeg: Int, toLeg: Int, ways: [Way]) {
            (self.fromLeg, self.toLeg, self.ways) = (fromLeg, toLeg, ways)
        }
    }

    public struct Way: Codable, Sendable, Equatable, Identifiable {
        /// Its first stop's, which nothing else on the road shares.
        public let id: String
        /// Those between its two ends, in order.
        public let stops: [Stop]
        /// The chance, in a thousand, that something steps onto the road somewhere along it.
        public let encounterPerMille: Int
        /// How many times over what is beaten on it pays. Once, on every other stretch of road.
        public let spoils: Int
        public var isHarder: Bool { spoils > 1 }

        public init(id: String, stops: [Stop], encounterPerMille: Int, spoils: Int = 1) {
            (self.id, self.stops, self.encounterPerMille, self.spoils) = (id, stops, encounterPerMille, spoils)
        }
    }

    /// This road once a walk to `leg` has gone by `ids`, or nil when there is no such walk (`taken(by:to:)`).
    public func taking(_ ids: [String], to leg: Int) -> Self? {
        guard let taken = (forks ?? []).taken(by: ids, to: leg) else { return nil }
        var road = self
        road.forks = forks == nil ? nil : taken
        for fork in taken where !fork.isOpen { road.stops.replaceSubrange(fork.legs, with: fork.ways[0].stops) }
        return road
    }
}

extension [JourneyRegionPayload.Fork] {
    /// The same forks once a walk to `leg` has gone by `ids`. Nil unless those name one way at every fork it goes into that is
    /// still open, and nothing else: a way that is closed is not there to be named.
    public func taken(by ids: [String], to leg: Int) -> Self? {
        var left = Set(ids), forks = self
        guard left.count == ids.count else { return nil }
        for (index, fork) in enumerated() where fork.isOpen && fork.fromLeg < leg {
            guard let way = fork.ways.first(where: { left.contains($0.id) }) else { return nil }
            left.remove(way.id)
            forks[index] = JourneyRegionPayload.Fork(fromLeg: fork.fromLeg, toLeg: fork.toLeg, ways: [way])
        }
        return left.isEmpty ? forks : nil
    }
}

/// The two ways of a fork differ in what lives on them and in what it pays, and in nothing else (the world contract, 3.2).
///
/// Nothing about an encounter is stored: it is rolled again whenever it is asked for (`Journey.Wilds`). So these two are for
/// good. Another number needs another generator version, which only regions opened after it are made with.
enum HarderWay {
    /// Times as likely as on the main road that something steps out, on each leg of it.
    static let encounters = 3
    /// Times over that a creature beaten on it pays.
    static let spoils = 3

    /// The two ways, rated. The harder is the one with more dens, and the one off the main road when they have as many.
    /// Through country where nothing lives, and with no more dens, neither is.
    static func rated(
        main: [JourneyRegionPayload.Stop], branch: [JourneyRegionPayload.Stop], country: [Journey.Wilds.Country], tier: Int
    ) -> [JourneyRegionPayload.Way] {
        let dens = [main, branch].map { $0.count { $0.kind == JourneyNodeKind.den.rawValue } }
        let harder = dens[0] > dens[1] ? 0 : 1
        func chance(_ stops: [JourneyRegionPayload.Stop], times: Int) -> Int {
            // The road to a den never rolls. `country` has the leg out of the fork first, and the one back onto the road last.
            let quiet = country.enumerated().reduce(1.0) { quiet, leg in
                let endsAtADen = leg.offset < stops.count && stops[leg.offset].kind == JourneyNodeKind.den.rawValue
                let isLivedIn = !SpeciesRegistry.eligible(biome: leg.element.biome, maximumTier: tier).isEmpty
                return endsAtADen || !isLivedIn ? quiet : quiet * (1 - Double(leg.element.times(times).encounterPerMille) / 1_000)
            }
            return Int((1_000 * (1 - quiet)).rounded())
        }
        let ways = [main, branch], odds = ways.indices.map { chance(ways[$0], times: $0 == harder ? encounters : 1) }
        let isHarder = dens[harder] > dens[1 - harder] || odds[harder] > odds[1 - harder]
        return ways.indices.map { way in
            JourneyRegionPayload.Way(
                id: ways[way][0].id, stops: ways[way], encounterPerMille: odds[way], spoils: isHarder && way == harder ? spoils : 1)
        }
    }
}

extension Journey.Wilds.Country {
    func times(_ count: Int) -> Self {
        Self(biome: biome, encounterPerMille: min(SeededStream.perMilleDenominator, encounterPerMille * count))
    }
}
