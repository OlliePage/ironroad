/// The region that beating a boss opens (`wd-region-tiers`), made for one
/// player from what they trained in the ninety days before (`WorldTraining`).
/// The numbers are the rulings of `docs/superpowers/plans/2026-12-22-next-features/tiers.md`.
public enum WorldRegionOpening {
    /// Move Points a leg, by region index. The Lowlands are index 0, and every
    /// region after the last of these costs what it does. A region keeps the
    /// price it opened with. **Assumption**, until question 34 is answered.
    static let legPrices = [1, 2, 4, 7, 10]
    /// How long a leg is, whatever it costs: a length the generator's checks
    /// were proven on.
    static let legMetres = 120
    /// Seeds tried, each with the generator's own reseeds behind it. Of 5,760
    /// seeds one in two gave a fork worth choosing at, and one in ten that and a
    /// short cut. So every player gets a fork, and about nineteen in twenty both.
    static let attempts = 32

    public static func legPrice(regionIndex: Int) -> Int {
        legPrices[min(max(regionIndex, 0), legPrices.count - 1)]
    }

    /// Forks as the contract has them, two at the most (§4.1 step 4).
    /// `shortcutsMax` is how many places are tried: a road rarely has room for
    /// more than one. A leg under the reveal is kept back for it, or no short
    /// cut would pass §4.5 step 20.
    public static func params(regionIndex: Int) -> WorldGenParams {
        let price = legPrice(regionIndex: regionIndex)
        var params = WorldGenParams.default
        params.regionIndex = regionIndex
        params.shortcutsMax = 8
        params.legCostMin = price
        params.legCostMax = price
        params.metresPerMP = legMetres / price
        params.largestSingleSpend = min(params.largestSingleSpend, (params.revealLegs - 1) * price)
        return params
    }

    /// The first road with a fork and a short cut on it. Failing that the first
    /// with a fork, then the first with a short cut, then the first there is. A
    /// fork counts only where one way is harder than the other, and one that
    /// makes no such choice is worse than none. Throws only when every seed was
    /// refused.
    public static func region(index: Int, for user: UserID, levels: [Skill: Int]) throws -> WorldRegion {
        var search = Search(index: index, for: user, levels: levels)
        while search.tryNext() {}
        return try search.found()
    }

    /// The same region, made with a turn for everybody else after each seed. A
    /// server with one processor has one thread for every request, and all the
    /// seeds together can take it a second.
    public static func regionInTurns(index: Int, for user: UserID, levels: [Skill: Int]) async throws -> WorldRegion {
        var search = Search(index: index, for: user, levels: levels)
        while search.tryNext() { await Task.yield() }
        return try search.found()
    }

    private struct Search {
        let index: Int
        let user: UserID
        let levels: [Int]
        var attempt = 0
        var best: (region: WorldRegion, worth: Int)?
        var refusal: (any Error)?

        init(index: Int, for user: UserID, levels: [Skill: Int]) {
            self.index = index
            self.user = user
            self.levels = WorldRegistry.skillIDs.map { id in Skill(rawValue: id).flatMap { levels[$0] } ?? 1 }
        }

        /// False once there is no seed left to try, or no better road to find.
        mutating func tryNext() -> Bool {
            guard attempt < attempts, best?.worth != 3 else { return false }
            let seed = FNV1a64.hash("region:\(user.rawValue):\(index):\(attempt)".utf8)
            attempt += 1
            do {
                let region = try WorldGenerator.generate(seed: seed, levels: levels, params: params(regionIndex: index))
                let worth = try WorldRegionOpening.worth(of: OpenedRegion(document: region.document).payload)
                if worth > best?.worth ?? .min { best = (region, worth) }
            } catch {
                refusal = error
            }
            return true
        }

        func found() throws -> WorldRegion {
            guard let best else { throw refusal! }
            return best.region
        }
    }

    private static func worth(of road: JourneyRegionPayload) -> Int {
        let forks = road.forks ?? []
        guard forks.allSatisfy({ $0.ways.contains(where: \.isHarder) }) else { return -1 }
        return (forks.isEmpty ? 0 : 2) + (road.shortcuts == nil ? 0 : 1)
    }
}

/// A region somebody has opened, read back from the document it was stored as.
public struct OpenedRegion: Sendable, Equatable {
    public let id: String
    public let movePointsPerLeg: Int
    public private(set) var payload: JourneyRegionPayload
    private let seed: UInt64
    private let tier: Int
    /// The country of the leg that leaves each stop.
    private let country: [Journey.Wilds.Country]
    /// The ids of the road's legs, by the stop each leaves and the one it comes to.
    private let legIDs: [String: [String: String]]

    /// Every gate is shut until a player's own levels are held up to it
    /// (`opened(by:)`), and at every fork both ways are open until their walks
    /// are (`walked(to:by:)`).
    public init(document: WorldJSON) throws {
        guard let id = document["id"]?.stringValue, let name = document["name"]?.stringValue,
              let index = document["params"]?["region_index"]?.intValue,
              let price = document["params"]?["leg_cost_min"]?.intValue,
              let width = document["content_size"]?["width"]?.intValue,
              let height = document["content_size"]?["height"]?.intValue,
              let boss = document["boss"]?["id"]?.stringValue,
              let nodes = document["nodes"]?.arrayValue,
              let legs = document["legs"]?.arrayValue, let bands = document["biome_bands"]?.arrayValue,
              let seed = document["seed"]?.stringValue.flatMap({ UInt64($0, radix: 16) })
        else { throw WorldSpecError.malformed("an opened region lacks a field") }

        // The main road's stops by leg, and those on the other way of a fork.
        var main: [Int: JourneyRegionPayload.Stop] = [:], branches: [String: JourneyRegionPayload.Stop] = [:]
        for node in nodes {
            guard let depth = node["depth"]?.intValue, let lane = node["lane"]?.intValue, let stopID = node["id"]?.stringValue,
                  let stopName = node["name"]?.stringValue, let kind = node["kind"]?.stringValue,
                  let x = node["position"]?["x"]?.intValue, let y = node["position"]?["y"]?.intValue
            else { throw WorldSpecError.malformed("a stop of an opened region lacks a field") }
            let stop = JourneyRegionPayload.Stop(
                id: stopID, name: stopName, kind: kind, x: x, y: y,
                speciesID: kind == JourneyNodeKind.boss.rawValue ? boss : node["species"]?.stringValue,
                gatherTableID: node["gather_table"]?.stringValue
            )
            if lane == 0 { main[depth] = stop } else { branches[stopID] = stop }
        }
        let stops = main.sorted { $0.key < $1.key }.map(\.value)
        guard !stops.isEmpty, Set(main.keys) == Set(0..<stops.count), main.count + branches.count == nodes.count else {
            throw WorldSpecError.malformed("an opened region has no main road")
        }
        let depths = Dictionary(uniqueKeysWithValues: main.map { ($0.value.id, $0.key) })

        // A leg crosses the band of the stop it leaves (§4.3, step 13), by
        // either way of a fork.
        let country = try bands.map { band -> (until: Int, Journey.Wilds.Country) in
            guard let until = band["to_depth"]?.intValue, let biome = band["biome"]?.stringValue,
                  let rate = WorldRegistry.biomeRates.first(where: { $0.biome == biome })?.encounterPerMille
            else { throw WorldSpecError.malformed("a band of an opened region lacks a field") }
            return (until, Journey.Wilds.Country(biome: biome, encounterPerMille: rate))
        }
        guard let last = country.last?.1 else { throw WorldSpecError.malformed("an opened region has no country") }
        var params = WorldGenParams.default
        params.regionIndex = index
        self.country = stops.indices.map { depth in country.first { depth < $0.until }?.1 ?? last }
        self.seed = seed
        tier = params.tier

        var roads: [String: [String: String]] = [:]
        for leg in legs where leg["kind"]?.stringValue == "road" {
            guard let legID = leg["id"]?.stringValue, let from = leg["from"]?.stringValue, let to = leg["to"]?.stringValue
            else { throw WorldSpecError.malformed("a road of an opened region lacks a field") }
            roads[from, default: [:]][to] = legID
        }
        legIDs = roads

        var forks: [JourneyRegionPayload.Fork] = []
        for (leg, stop) in stops.enumerated() {
            guard var next = roads[stop.id]?.keys.first(where: { branches[$0] != nil }) else { continue }
            var branch: [JourneyRegionPayload.Stop] = []
            while let stop = branches.removeValue(forKey: next) {
                branch.append(stop)
                next = roads[stop.id]?.keys.first ?? ""
            }
            guard let end = depths[next], !branch.isEmpty, end == leg + branch.count + 1 else {
                throw WorldSpecError.malformed("a fork of an opened region does not meet the road again")
            }
            forks.append(JourneyRegionPayload.Fork(fromLeg: leg, toLeg: end, ways: HarderWay.rated(
                main: Array(stops[leg + 1..<end]), branch: branch, country: Array(self.country[leg..<end]), tier: params.tier)))
        }
        guard branches.isEmpty else { throw WorldSpecError.malformed("an opened region has a way that leaves no road") }

        let shortcuts = try legs.filter { $0["kind"]?.stringValue == "shortcut" }.map { leg in
            guard let legID = leg["id"]?.stringValue, let cost = leg["cost_mp"]?.intValue,
                  let from = leg["from"]?.stringValue.flatMap({ depths[$0] }),
                  let to = leg["to"]?.stringValue.flatMap({ depths[$0] }),
                  let skill = leg["gate"]?["skill"]?.stringValue.flatMap(Skill.init(rawValue:)),
                  let level = leg["gate"]?["level"]?.intValue
            else { throw WorldSpecError.malformed("a short cut of an opened region lacks a field") }
            // It would be there for whoever took that way, and shut to the rest
            // whatever their level. `WorldRegionOpening` tries another seed.
            guard forks.allSatisfy({ !$0.legs.overlaps(from..<to + 1) }) else {
                throw WorldSpecError.malformed("a short cut of an opened region is on one way of a fork")
            }
            return JourneyRegionPayload.Shortcut(
                id: legID, fromLeg: from, toLeg: to, cost: cost, skill: skill, level: level, bestLevel: 1
            )
        }.sorted { $0.fromLeg < $1.fromLeg }

        self.id = id
        movePointsPerLeg = price
        payload = JourneyRegionPayload(
            index: index, name: name, width: width, height: height, stops: stops,
            shortcuts: shortcuts.isEmpty ? nil : shortcuts, forks: forks.isEmpty ? nil : forks
        )
    }

    /// With its gates as a player's best level in each skill leaves them.
    public func opened(by peakLevels: [Skill: Int]) -> Self { with(payload.opened(by: peakLevels)) }

    /// Once a walk to `leg` has gone by `ids`, or nil when there is no such walk.
    public func taking(_ ids: [String], to leg: Int) -> Self? { payload.taking(ids, to: leg).map(with) }

    /// As it is for somebody whose walks have reached `leg` and named these
    /// ways. One from before a walk named its way kept to the main road.
    public func walked(to leg: Int, by named: Set<String>) -> Self {
        let taken = (payload.forks ?? []).filter { $0.isOpen && $0.fromLeg < leg }.compactMap { fork in
            (fork.ways.first { named.contains($0.id) } ?? fork.ways.first)?.id
        }
        return taking(taken, to: leg) ?? self
    }

    private func with(_ payload: JourneyRegionPayload) -> Self {
        var road = self
        road.payload = payload
        return road
    }

    /// `base` with this region's road in place of the Lowlands'. While a fork is
    /// open its first way stands in for both, and nobody is on either.
    public func constants(from base: Journey.Constants) -> Journey.Constants {
        let stops = payload.stops
        var kinds: [Int: JourneyNodeKind] = [:]
        var gathers: [Int: String] = [:]
        var dens: [Int: SpeciesID] = [:]
        for (leg, stop) in stops.enumerated() {
            kinds[leg] = JourneyNodeKind(rawValue: stop.kind) ?? .waypoint
            gathers[leg] = stop.gatherTableID
            if kinds[leg] == .den { dens[leg] = stop.speciesID.map(SpeciesID.init(rawValue:)) }
        }
        var road = base
        road.movePointsPerLeg = movePointsPerLeg
        road.regionLegCounts = [id: stops.count]
        road.regionNodeKinds = [id: kinds]
        road.regionGatherTables = [id: gathers]
        road.regionDens = [id: dens]
        let forks = payload.forks ?? []
        road.regionLegsGoneRound = [id: Set((payload.shortcuts ?? []).flatMap(\.skippedLegs) + forks.flatMap(\.legs))]
        road.regionBosses = [:]
        if let boss = stops.last?.speciesID { road.regionBosses = [id: SpeciesID(rawValue: boss)] }

        // A walk that comes to a stop by a short cut rolls under the road leg's id.
        var wilds = Journey.Wilds(
            seed: seed, biome: country[0].biome, tier: tier, encounterPerMille: country[0].encounterPerMille, legIDs: [:])
        for leg in 1..<max(1, stops.count) {
            wilds.legIDs[leg] = legIDs[stops[leg - 1].id]?[stops[leg].id]
            wilds.legCountry[leg] = country[leg - 1]
        }
        var spoils: [Int: Int] = [:]
        for fork in forks where !fork.isOpen && fork.ways[0].isHarder {
            for leg in fork.fromLeg + 1...fork.toLeg {
                wilds.legCountry[leg] = country[leg - 1].times(HarderWay.encounters)
                spoils[leg] = fork.ways[0].spoils
            }
        }
        road.regionWilds = [id: wilds]
        road.regionSpoils = [id: spoils]
        return road
    }
}
