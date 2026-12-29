/// The world contract's registries, as far as the generator and the composer
/// read them. The values live in `WorldRegistry+Data.swift`, generated from
/// the Python reference's `contract.py`.
public enum WorldRegistry {
    /// §4.4 step 16's integer sine, × 10⁹, for `theta` in degrees, −60...60.
    static func sinE9(_ theta: Int) -> Int64 { sinE9Table[theta + 60] }
    static func cosE9(_ theta: Int) -> Int64 { cosE9Table[theta + 60] }

    static func skillIndex(_ id: String) -> Int {
        guard let index = skillIDs.firstIndex(of: id) else { preconditionFailure("unknown skill \(id)") }
        return index
    }

    /// §4.10: the lesser species living in `biome` at `tier` or below, in
    /// registry order, of those the generator version shipped with.
    static func eligibleSpecies(biome: String, tier: Int, generator: String) -> [WorldSpecies] {
        species.prefix(speciesCounts[generator] ?? 0).filter { !$0.isBoss && $0.tier <= tier && $0.biomes.contains(biome) }
    }

    /// §4.10 step 14b: the gather tables a biome's draw indexes.
    static func gatherTables(biome id: String) -> [String] {
        guard let rates = biomeRates.first(where: { $0.biome == id }) else { preconditionFailure("unknown biome \(id)") }
        return rates.gatherTables
    }

    static func biome(_ id: String) -> WorldBiome {
        guard let biome = biomes.first(where: { $0.id == id }) else { preconditionFailure("unknown biome \(id)") }
        return biome
    }
}

public struct WorldBiome: Sendable, Equatable {
    public let ordinal: Int
    public let id: String
    /// Skill ids whose levels raise this biome's weight (§4.3 step 12).
    public let affinity: [String]
    public let floorPermille: Int
    public let heads: [String]
    public let tails: [String]

    // What the composer reads (§6, Appendix E).

    /// How far the ground rises and falls either side of `baseMM`, itself
    /// measured from the road (§6.3).
    public let amplitudeMM: Int
    public let baseMM: Int
    /// The water's height against the road; nil where the biome has none.
    public let waterMM: Int?
    /// `none`, `both`, or `right`: the side of the road the water lies on.
    public let waterSide: String
    public let near: [WorldPropRow]
    public let mid: [WorldPropRow]
    public let far: [WorldPropRow]
    /// The assets a framing slot draws from (§6.2 step 2).
    public let framing: [String]
    /// The classes a focal station draws from (§6.1).
    public let focal: [String]
    /// Each class's assets, copied and never derived: the contract gives no
    /// rule for the word inside an asset id.
    public let assets: [String: [String]]
    public let markerAssets: [String]
}

/// One row of a biome's Appendix E prop table.
public struct WorldPropRow: Sendable, Equatable {
    public let propClass: String
    /// How many stand along each hundred metres of road.
    public let per100M: Int

    init(_ propClass: String, per100M: Int) {
        self.propClass = propClass
        self.per100M = per100M
    }
}

/// §2.6: a strip either side of the road, by distance from its centre.
public struct WorldBand: Sendable, Equatable {
    public let id: String
    public let uLoMM: Int
    public let uHiMM: Int
    /// The most table-row props one scene shows in this band (W-COMP-05).
    public let rowBudget: Int
}

public struct WorldPropClass: Sendable, Equatable {
    /// The radius the class stands on.
    public let footprintMM: Int
    public let heightMM: Int
}

/// §5: one place on a node's stage, in the stage's own frame.
public struct WorldStageSocket: Sendable, Equatable {
    public let stage: String
    public let socket: String
    public let xMM: Int
    public let yMM: Int
    public let zMM: Int
    public let yawDeg: Int
}

/// §2.8: the world's read of the species registry's bosses. The generator
/// reads `id`, `name`, `tier` and `lean`, and the composer `stageRadiusMM`;
/// `weakness` and `art` are carried so W-BOSS-04 can hold the two registries
/// together.
public struct WorldBoss: Sendable, Equatable {
    public let ordinal: Int
    public let id: String
    public let name: String
    public let tier: Int
    public let lean: String
    public let weakness: String
    /// The ground its stage keeps clear of props (§5).
    public let stageRadiusMM: Int
    public let art: String
}

/// §4.10: the world's read of the species registry, which a den's draw
/// indexes. `SpeciesRegistryTests` holds the two together (W-BOSS-04).
public struct WorldSpecies: Sendable, Equatable {
    public let id: String
    public let tier: Int
    public let biomes: [String]
    public let isBoss: Bool
}

/// Appendix A's per-biome rates, from generator 1.1.0 (§4.10). Generator
/// 1.0.0 reads none of them.
public struct WorldBiomeRates: Sendable, Equatable {
    public let biome: String
    /// The chance, in a thousand, that one wild-encounter roll on a leg of
    /// this biome lands.
    public let encounterPerMille: Int
    /// `GatherTables` ids, in the order a gather node's draw indexes them.
    public let gatherTables: [String]
}

/// Appendix A. Every field is part of the stored region document, so the
/// defaults are contract, not tuning.
public struct WorldGenParams: Sendable, Equatable {
    public var regionIndex = 0
    public var legsMin = 9
    public var legsMax = 15
    public var forksMax = 2
    public var shortcutsMax = 2
    public var legCostMin = 8
    public var legCostMax = 15
    public var metresPerMP = 12
    public var largestSingleSpend = 18
    public var revealLegs = 4
    public var gateLadder = [30, 40, 50, 60, 70, 80, 90]
    /// One weight per skill, in `WorldRegistry.skillIDs` order.
    public var gateWeights = [1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 3, 1, 3, 3, 3]
    public var affinityGain = 1000
    public var campGapMax = 5
    public var campFirstMax = 3
    /// Appendix A's second table; nil for generator 1.0.0, which neither
    /// reads nor records it.
    public var stops: Stops?

    /// From generator 1.1.0 (§4.10): dens, gathers, and how near a boss the
    /// last campfire may stand.
    public struct Stops: Sendable, Equatable {
        /// Road legs.
        public var bossCampGapMin = 3
        public var denMin = 1
        public var denMax = 2
        public var gatherMin = 1
        public var gatherMax = 2

        public init() {}
    }

    /// The Appendix A defaults of one generator version, holding exactly the
    /// parameters that version records.
    public init(generator version: String) {
        if version != "1.0.0" { stops = Stops() }
    }

    public static let `default` = WorldGenParams(generator: WorldGenerator.version)

    /// The region's tier, which its boss's is (§4.5 step 21).
    var tier: Int { min(3, 1 + WorldMath.floorDiv(regionIndex, 3)) }

    /// The params as their document keys, which are also a region spec's
    /// `params` override keys (§11.2).
    var documentFields: [(String, WorldJSON)] {
        let later: [(String, WorldJSON)] = stops.map {
            [
                ("boss_camp_gap_min", .int($0.bossCampGapMin)), ("den_min", .int($0.denMin)),
                ("den_max", .int($0.denMax)), ("gather_min", .int($0.gatherMin)),
                ("gather_max", .int($0.gatherMax)),
            ]
        } ?? []
        return later + [
            ("region_index", .int(regionIndex)), ("legs_min", .int(legsMin)), ("legs_max", .int(legsMax)),
            ("forks_max", .int(forksMax)), ("shortcuts_max", .int(shortcutsMax)),
            ("leg_cost_min", .int(legCostMin)), ("leg_cost_max", .int(legCostMax)),
            ("metres_per_mp", .int(metresPerMP)), ("largest_single_spend", .int(largestSingleSpend)),
            ("reveal_legs", .int(revealLegs)), ("gate_ladder", .array(gateLadder.map(WorldJSON.int))),
            ("gate_weights", .array(gateWeights.map(WorldJSON.int))), ("affinity_gain", .int(affinityGain)),
            ("camp_gap_max", .int(campGapMax)), ("camp_first_max", .int(campFirstMax)),
        ]
    }

    /// Applies a region spec's `params` overrides (§11.2); an unknown key is
    /// an error rather than silently ignored.
    public mutating func apply(overrides: [String: WorldJSON]) throws {
        for (key, value) in overrides {
            switch (key, value) {
            case ("region_index", .int(let v)): regionIndex = v
            case ("legs_min", .int(let v)): legsMin = v
            case ("legs_max", .int(let v)): legsMax = v
            case ("forks_max", .int(let v)): forksMax = v
            case ("shortcuts_max", .int(let v)): shortcutsMax = v
            case ("leg_cost_min", .int(let v)): legCostMin = v
            case ("leg_cost_max", .int(let v)): legCostMax = v
            case ("metres_per_mp", .int(let v)): metresPerMP = v
            case ("largest_single_spend", .int(let v)): largestSingleSpend = v
            case ("reveal_legs", .int(let v)): revealLegs = v
            case ("affinity_gain", .int(let v)): affinityGain = v
            case ("camp_gap_max", .int(let v)): campGapMax = v
            case ("camp_first_max", .int(let v)): campFirstMax = v
            case ("boss_camp_gap_min", .int(let v)) where stops != nil: stops?.bossCampGapMin = v
            case ("den_min", .int(let v)) where stops != nil: stops?.denMin = v
            case ("den_max", .int(let v)) where stops != nil: stops?.denMax = v
            case ("gather_min", .int(let v)) where stops != nil: stops?.gatherMin = v
            case ("gather_max", .int(let v)) where stops != nil: stops?.gatherMax = v
            case ("gate_ladder", .array(let items)): gateLadder = try items.map(Self.int)
            case ("gate_weights", .array(let items)): gateWeights = try items.map(Self.int)
            default: throw WorldSpecError.badParam(key)
            }
        }
    }

    private static func int(_ value: WorldJSON) throws -> Int {
        guard case .int(let v) = value else { throw WorldSpecError.badParam("\(value)") }
        return v
    }
}

public enum WorldSpecError: Error, Equatable {
    case badParam(String)
    case malformed(String)
}
