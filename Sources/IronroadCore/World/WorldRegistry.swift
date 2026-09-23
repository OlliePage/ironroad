/// The world contract's registries, as far as the generator reads them. The
/// values live in `WorldRegistry+Data.swift`, generated from the Python
/// reference's `contract.py`.
public enum WorldRegistry {
    public static let contractVersion = "1.0.0"

    /// §4.4 step 16's integer sine, × 10⁹, for `theta` in degrees, −60...60.
    static func sinE9(_ theta: Int) -> Int64 { sinE9Table[theta + 60] }
    static func cosE9(_ theta: Int) -> Int64 { cosE9Table[theta + 60] }

    static func skillIndex(_ id: String) -> Int {
        guard let index = skillIDs.firstIndex(of: id) else { preconditionFailure("unknown skill \(id)") }
        return index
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
}

/// §2.8: the world's read of the species registry's bosses. The generator
/// reads `id`, `name`, `tier` and `lean`; `weakness` and `art` are carried so
/// W-BOSS-04 can hold the two registries together.
public struct WorldBoss: Sendable, Equatable {
    public let ordinal: Int
    public let id: String
    public let name: String
    public let tier: Int
    public let lean: String
    public let weakness: String
    public let art: String
}

/// Appendix A's per-biome rates, pending generator 1.1.0 (§4.10). Generator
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

    public init() {}

    public static let `default` = WorldGenParams()

    /// The params as their document keys, which are also a region spec's
    /// `params` override keys (§11.2).
    var documentFields: [(String, WorldJSON)] {
        [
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
