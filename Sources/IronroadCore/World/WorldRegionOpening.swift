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
    /// Seeds tried, each with the generator's own reseeds behind it.
    static let attempts = 4

    public static func legPrice(regionIndex: Int) -> Int {
        legPrices[min(max(regionIndex, 0), legPrices.count - 1)]
    }

    /// No forks and no short cuts until the phone can draw them (§3.1).
    public static func params(regionIndex: Int) -> WorldGenParams {
        let price = legPrice(regionIndex: regionIndex)
        var params = WorldGenParams.default
        params.regionIndex = regionIndex
        params.forksMax = 0
        params.shortcutsMax = 0
        params.legCostMin = price
        params.legCostMax = price
        params.metresPerMP = legMetres / price
        params.largestSingleSpend = min(params.largestSingleSpend, params.revealLegs * price)
        return params
    }

    /// Throws only when every seed was refused.
    public static func region(index: Int, for user: UserID, levels: [Skill: Int]) throws -> WorldRegion {
        let levels = WorldRegistry.skillIDs.map { id in Skill(rawValue: id).flatMap { levels[$0] } ?? 1 }
        var refusal: Error?
        for attempt in 0..<attempts {
            let seed = FNV1a64.hash("region:\(user.rawValue):\(index):\(attempt)".utf8)
            do {
                return try WorldGenerator.generate(seed: seed, levels: levels, params: params(regionIndex: index))
            } catch {
                refusal = error
            }
        }
        throw refusal!
    }
}

/// A region somebody has opened, read back from the document it was stored as.
public struct OpenedRegion: Sendable, Equatable {
    public let id: String
    public let movePointsPerLeg: Int
    public let payload: JourneyRegionPayload
    let wilds: Journey.Wilds

    /// The road has no forks, so a stop's depth is its leg.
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

        let stops = try nodes.map { node -> (depth: Int, stop: JourneyRegionPayload.Stop) in
            guard let depth = node["depth"]?.intValue, let stopID = node["id"]?.stringValue,
                  let stopName = node["name"]?.stringValue, let kind = node["kind"]?.stringValue,
                  let x = node["position"]?["x"]?.intValue, let y = node["position"]?["y"]?.intValue
            else { throw WorldSpecError.malformed("a stop of an opened region lacks a field") }
            return (depth, JourneyRegionPayload.Stop(
                id: stopID, name: stopName, kind: kind, x: x, y: y,
                speciesID: kind == JourneyNodeKind.boss.rawValue ? boss : node["species"]?.stringValue,
                gatherTableID: node["gather_table"]?.stringValue
            ))
        }.sorted { $0.depth < $1.depth }
        guard stops.map(\.depth) == Array(0..<stops.count) else {
            throw WorldSpecError.malformed("an opened region has a fork")
        }

        self.id = id
        movePointsPerLeg = price
        payload = JourneyRegionPayload(
            index: index, name: name, width: width, height: height, stops: stops.map(\.stop)
        )

        // A leg crosses the band of the stop it leaves (§4.3, step 13).
        let country = try bands.map { band -> (until: Int, Journey.Wilds.Country) in
            guard let until = band["to_depth"]?.intValue, let biome = band["biome"]?.stringValue,
                  let rate = WorldRegistry.biomeRates.first(where: { $0.biome == biome })?.encounterPerMille
            else { throw WorldSpecError.malformed("a band of an opened region lacks a field") }
            return (until, Journey.Wilds.Country(biome: biome, encounterPerMille: rate))
        }
        guard let first = country.first?.1 else { throw WorldSpecError.malformed("an opened region has no country") }
        var params = WorldGenParams.default
        params.regionIndex = index
        var wilds = Journey.Wilds(
            seed: seed, biome: first.biome, tier: params.tier, encounterPerMille: first.encounterPerMille, legIDs: [:])
        for leg in 1..<max(1, stops.count) {
            wilds.legIDs[leg] = legs.first { $0["to"]?.stringValue == stops[leg].stop.id }?["id"]?.stringValue
            wilds.legCountry[leg] = country.first { leg - 1 < $0.until }?.1
        }
        self.wilds = wilds
    }

    /// `base` with this region's road in place of the Lowlands'.
    public func constants(from base: Journey.Constants) -> Journey.Constants {
        var kinds: [Int: JourneyNodeKind] = [:]
        var gathers: [Int: String] = [:]
        for (leg, stop) in payload.stops.enumerated() {
            kinds[leg] = JourneyNodeKind(rawValue: stop.kind) ?? .waypoint
            gathers[leg] = stop.gatherTableID
        }
        var road = base
        road.movePointsPerLeg = movePointsPerLeg
        road.regionLegCounts = [id: payload.stops.count]
        road.regionNodeKinds = [id: kinds]
        road.regionGatherTables = [id: gathers]
        road.regionBosses = [:]
        if let boss = payload.stops.last?.speciesID { road.regionBosses = [id: SpeciesID(rawValue: boss)] }
        road.regionWilds = [id: wilds]
        return road
    }
}
