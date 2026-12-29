import Foundation
import Testing

@testable import IronroadCore

/// The Swift world generator against the Python reference (W-DET-02,
/// `wd-generator-swift`), for every generator version: its three committed
/// golden regions byte for byte, and the regions of
/// `design/assets/world/parity/<version>/`, exported from the reference by
/// `tools/world/parity_sweep.py`. A single bit of
/// floating-point drift in the road sampler moves a sample by a millimetre,
/// which changes the region's hash, so each sweep row checks a whole document.
@Suite("World generator parity")
struct WorldGeneratorParityTests {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private static func text(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    static let versions = ["1.0.0", "1.1.0"]

    private static let sweeps: [String: WorldJSON] = Dictionary(uniqueKeysWithValues: versions.map {
        // A missing or malformed fixture fails every test that reads it.
        ($0, (try? WorldJSON.parse(text("design/assets/world/parity/\($0)/generator-sweep.json"))) ?? .null)
    })

    private static func seed(_ hex: String) -> UInt64 { UInt64(hex, radix: 16)! }

    private static func params(_ overrides: WorldJSON?, _ version: String) throws -> WorldGenParams {
        var params = WorldGenParams(generator: version)
        if case .object(let fields) = overrides { try params.apply(overrides: fields) }
        return params
    }

    /// So the sweep below is also the proof for the roads players walk.
    @Test("The sweep's opened roads are the ones a beaten boss opens", arguments: [0, 1, 2, 3, 4, 9])
    func sweptRoadsAreTheOpenedOnes(index: Int) throws {
        let profile = try #require(Self.sweeps["1.1.0"]?["profiles"]?["opened_\(index)"])
        #expect(try Self.params(profile, "1.1.0") == WorldRegionOpening.params(regionIndex: index))
    }

    // MARK: Golden regions

    static let goldenSpecs = ["moor_seed_42", "quarry_seed_7", "causeway_seed_9"]

    @Test("A golden region of generator 1.0.0 regenerates byte for byte", arguments: goldenSpecs)
    func goldenRegion(_ name: String) throws {
        let spec = try WorldJSON.parse(Self.text("design/assets/world/specs/regions/\(name).spec.json"))
        let region = try WorldGenerator.generate(
            version: "1.0.0", seed: Self.seed(try #require(spec["seed"]?.stringValue)),
            levels: try #require(spec["levels"]?.arrayValue).compactMap(\.intValue),
            params: Self.params(spec["params"], "1.0.0"))
        let committed = try Self.text("design/assets/world/regions/1.0.0/\(name).region.json")

        #expect(region.document.canonicalBytes == (try WorldJSON.parse(committed)).canonicalBytes)
        #expect(region.document.committedText == committed)
        // The reference's manifest records the hash of the file it wrote.
        let manifest = try WorldJSON.parse(Self.text("design/assets/world/regions/1.0.0/\(name).manifest.json"))
        let recorded = try #require(manifest["outputs"]?.arrayValue?.first?["sha256"]?.stringValue)
        #expect(SHA256.hexDigest(Array(region.document.committedText.utf8)) == recorded)
    }

    @Test("A golden region of generator 1.1.0 regenerates byte for byte", arguments: goldenSpecs)
    func goldenRegionWithDens(_ name: String) throws {
        let spec = try WorldJSON.parse(Self.text("design/assets/world/specs/regions/1.1.0/\(name).spec.json"))
        // No version named: this is what a new region is made with.
        let region = try WorldGenerator.generate(
            seed: Self.seed(try #require(spec["seed"]?.stringValue)),
            levels: try #require(spec["levels"]?.arrayValue).compactMap(\.intValue),
            params: Self.params(spec["params"], "1.1.0"))
        #expect(region.document.committedText == (try Self.text("design/assets/world/regions/1.1.0/\(name).region.json")))
    }

    // MARK: The sweep

    @Test("The generator reads the same registries as the reference", arguments: versions)
    func registries(_ version: String) throws {
        let registry = try #require(Self.sweeps[version]?["registry"])
        #expect(registry["skill_ids"] == .array(WorldRegistry.skillIDs.map(WorldJSON.string)))
        let biomes = try #require(registry["biomes"]?.arrayValue)
        #expect(biomes.count == WorldRegistry.biomes.count)
        for (expected, biome) in zip(biomes, WorldRegistry.biomes) {
            #expect(expected["id"]?.stringValue == biome.id)
            #expect(expected["affinity"] == .array(biome.affinity.map(WorldJSON.string)))
            #expect(expected["floor_permille"]?.intValue == biome.floorPermille)
            #expect(expected["heads"] == .array(biome.heads.map(WorldJSON.string)))
            #expect(expected["tails"] == .array(biome.tails.map(WorldJSON.string)))
        }
        let bosses = try #require(registry["bosses"]?.arrayValue)
        #expect(bosses == WorldRegistry.bosses.map {
            .object(["id": .string($0.id), "name": .string($0.name), "tier": .int($0.tier), "lean": .string($0.lean)])
        })
        #expect(registry["leans"] == .array(WorldRegistry.leans.map(WorldJSON.string)))
        // Generator 1.0.0 places no den, so its sweep names no tails for one.
        let tails = WorldRegistry.kindTails.filter { version != "1.0.0" || $0.key != "den" }
        #expect(registry["kind_tails"] == .object(tails.mapValues { .array($0.map(WorldJSON.string)) }))
        #expect(registry["weather"] == .array(WorldRegistry.weatherStates.map(WorldJSON.string)))
        #expect(registry["sin_e9"] == .array(WorldRegistry.sinE9Table.map { .int(Int($0)) }))
        #expect(registry["cos_e9"] == .array(WorldRegistry.cosE9Table.map { .int(Int($0)) }))
        let defaults = WorldGenParams(generator: version).documentFields
        #expect(registry["params_default"] == .object(Dictionary(uniqueKeysWithValues: defaults)))
        guard version != "1.0.0" else { return }
        #expect(registry["gather_names"] == .object(WorldRegistry.gatherNames.mapValues(WorldJSON.string)))
        #expect(registry["species"] == .array(WorldRegistry.species.map {
            .object([
                "id": .string($0.id), "tier": .int($0.tier), "biomes": .array($0.biomes.map(WorldJSON.string)),
                "boss": .bool($0.isBoss),
            ])
        }))
        #expect(WorldRegistry.speciesCounts[version] == WorldRegistry.species.count)
    }

    @Test("Every sweep region matches the reference, refusals included", arguments: versions)
    func sweepCases(_ version: String) throws {
        let sweep = try #require(Self.sweeps[version])
        let cases = try #require(sweep["cases"]?.arrayValue)
        let levels = try #require(sweep["level_vectors"])
        let profiles = try #require(sweep["profiles"])
        #expect(cases.count > (version == "1.0.0" ? 600 : 190))
        var mismatches: [String] = []
        for entry in cases {
            let label = "\(entry["levels"]!.stringValue!)/\(entry["profile"]!.stringValue!)/\(entry["seed"]!.stringValue!)"
            let vector = try #require(levels[entry["levels"]!.stringValue!]?.arrayValue).compactMap(\.intValue)
            let params = try Self.params(profiles[entry["profile"]!.stringValue!], version)
            let outcome: String
            do {
                let region = try WorldGenerator.generate(
                    version: version, seed: Self.seed(entry["seed"]!.stringValue!), levels: vector, params: params)
                outcome = region.canonicalSHA256
            } catch WorldGenerationError.checksFailed(_, let failures) {
                outcome = "refused " + Set(failures.map(\.id)).sorted().joined(separator: ",")
            }
            let expected = entry["sha256"]?.stringValue
                ?? "refused " + (entry["refused"]?.arrayValue ?? []).compactMap(\.stringValue).joined(separator: ",")
            if outcome != expected { mismatches.append("\(label): expected \(expected), got \(outcome)") }
        }
        #expect(mismatches.isEmpty, "\(mismatches.count) of \(cases.count) differ:\n\(mismatches.prefix(10).joined(separator: "\n"))")
    }

    @Test("The road frame matches the reference to the bit")
    func frames() throws {
        var legs: [String: WorldRegion.Leg] = [:]
        for name in Self.goldenSpecs {
            let doc = try WorldJSON.parse(Self.text("design/assets/world/regions/1.0.0/\(name).region.json"))
            for leg in try #require(doc["legs"]?.arrayValue) {
                let control = try #require(leg["control_mm"]?.arrayValue).map { point -> WorldPoint in
                    let c = point.arrayValue!.compactMap(\.intValue)
                    return WorldPoint(c[0], c[1], c[2])
                }
                var parsed = WorldRegion.Leg(
                    ordinal: 0, id: leg["id"]!.stringValue!, from: "", to: "", kind: "", costMP: 0, lengthM: 0,
                    control: control)
                parsed.sample()
                #expect(parsed.arcMM == leg["arc_mm"]?.intValue)
                legs["\(name)/\(parsed.id)"] = parsed
            }
        }
        let frames = try #require(Self.sweeps["1.0.0"]?["frames"]?.arrayValue)
        #expect(frames.count > 100)
        for entry in frames {
            let leg = try #require(legs["\(entry["region"]!.stringValue!)/\(entry["leg"]!.stringValue!)"])
            let frame = WorldRoad.frame(samples: leg.samples, arc: leg.arcTable, s: entry["s_mm"]!.intValue!)
            let origin = entry["origin"]!.arrayValue!.compactMap(\.intValue)
            #expect([frame.origin.x, frame.origin.y, frame.origin.z] == origin)
            func bits(_ v: (Double, Double, Double)) -> [Int] {
                [v.0, v.1, v.2].map { Int(Int64(bitPattern: $0.bitPattern)) }
            }
            #expect(bits(frame.x) == entry["x_bits"]!.arrayValue!.compactMap(\.intValue))
            #expect(bits(frame.z) == entry["z_bits"]!.arrayValue!.compactMap(\.intValue))
        }
    }

    // MARK: Noise, versions, serialisation

    private struct NoiseGolden: Decodable {
        struct Corner: Decodable { let i: Int, j: Int, v: Double }
        struct Sample: Decodable { let x: Double, y: Double, value: Double }
        let seed: UInt64
        let lattice: [Corner]
        let samples: [Sample]
    }

    /// Read with `JSONDecoder`, never `JSONSerialization`: on Linux,
    /// swift-corelibs-foundation's `JSONSerialization` rounds a 17-digit
    /// decimal to a neighbouring `Double` (0.6688792248416876 reads as
    /// …878), which would fail a generator that is exact on every platform.
    @Test("Noise reproduces the W-NOISE-01 golden lattice and samples")
    func noise() throws {
        let data = try Data(contentsOf: Self.root.appendingPathComponent("design/assets/world/noise/1.0.0.json"))
        let golden = try JSONDecoder().decode(NoiseGolden.self, from: data)
        for corner in golden.lattice {
            #expect(WorldNoise.lattice(WorldStreams(seed: golden.seed), corner.i, corner.j) == corner.v)
        }
        let streams = WorldStreams(seed: golden.seed)
        for sample in golden.samples {
            #expect(WorldNoise.noise2(streams, sample.x, sample.y) == sample.value)
        }
    }

    @Test("Replay refuses a generator version this build does not carry")
    func unsupportedVersion() {
        #expect(throws: WorldGenerationError.self) {
            try WorldGenerator.generate(version: "2.0.0", seed: 1, levels: Array(repeating: 1, count: 15))
        }
        // Another version's parameters would be recorded in a document that
        // version never writes.
        for (version, other) in [("1.0.0", "1.1.0"), ("1.1.0", "1.0.0")] {
            #expect(throws: WorldGenerationError.self) {
                try WorldGenerator.generate(
                    version: version, seed: 1, levels: Array(repeating: 1, count: 15), params: WorldGenParams(generator: other))
            }
        }
    }

    @Test("W-GRAPH-04: two hundred seeds in a row keep generator 1.1.0's rules on every path")
    func densGathersAndTheWalkBack() throws {
        let levels = [12, 9, 11, 8, 8, 5, 6, 4, 7, 3, 10, 22, 14, 6, 30]
        var neither = 0
        for seed in 0..<200 {
            var params = WorldGenParams(generator: "1.1.0")
            params.regionIndex = seed % 9
            // `generate` throws if any W-* rule fails; what follows reads the
            // region itself, against the app's own registries.
            let region = try WorldGenerator.generate(seed: UInt64(seed), levels: levels, params: params)
            for path in try region.paths() {
                let camps = path.indices.filter { region.node(path[$0]).kind == "campfire" }
                let first = try #require(camps.first), last = try #require(camps.last)
                #expect(first <= 3, "seed \(seed)")
                #expect(path.count - 1 - last >= 3, "seed \(seed)")
            }
            let dens = region.nodes.filter { $0.kind == "den" }
            let gathers = region.nodes.filter { $0.kind == "gather" }
            #expect(dens.count <= 2 && gathers.count <= 2, "seed \(seed)")
            if dens.isEmpty && gathers.isEmpty { neither += 1 }
            for den in dens {
                let homes = SpeciesRegistry.eligible(biome: region.biome(atDepth: den.depth).id, maximumTier: 1 + params.regionIndex / 3)
                #expect(homes.contains { $0.id.rawValue == den.speciesID }, "seed \(seed)")
            }
            for gather in gathers {
                let table = try #require(GatherTables.table(gather.gatherTableID ?? ""), "seed \(seed)")
                #expect(gather.name.hasSuffix(table.name), "seed \(seed)")
            }
        }
        #expect(neither <= 6)
    }

    @Test("W-GEN-02: a refused first attempt reseeds to a region that regenerates from its own seed")
    func reseedOnRefusal() throws {
        let levels = [12, 9, 11, 8, 8, 5, 6, 4, 7, 3, 10, 22, 14, 6, 30]
        var params = WorldGenParams(generator: "1.0.0")
        params.regionIndex = 6
        let input: UInt64 = 0xE698_4080_BAB1_2A02
        #expect(throws: WorldGenerationError.self) { try WorldGenerator.attempt(version: "1.0.0", seed: input, levels: levels, params: params) }
        let region = try WorldGenerator.generate(version: "1.0.0", seed: input, levels: levels, params: params)
        #expect(UInt64(region.seed, radix: 16) == WorldGenerator.reseed(input, 1))
        let again = try WorldGenerator.generate(
            version: "1.0.0", seed: WorldGenerator.reseed(input, 1), levels: levels, params: params)
        #expect(again.document.canonicalBytes == region.document.canonicalBytes)
    }

    @Test("A malformed level vector or region index is an error, not a crash")
    func badInputs() {
        #expect(throws: WorldGenerationError.self) { try WorldGenerator.generate(seed: 1, levels: [1, 2, 3]) }
        var params = WorldGenParams(generator: "1.1.0")
        params.regionIndex = -1
        #expect(throws: WorldGenerationError.self) {
            try WorldGenerator.generate(seed: 1, levels: Array(repeating: 1, count: 15), params: params)
        }
    }

    @Test("A stream continues where its last draw stopped; seeding draws nothing")
    func streams() throws {
        let a = WorldStreams(seed: 7)
        let first = try a.draw("x", 0, 1_000_000, 3)
        let second = try a.draw("x", 0, 1_000_000, 3)
        let fresh = WorldStreams(seed: 7)
        _ = try fresh.draw("other", 0, 10)
        #expect(try fresh.draw("x", 0, 1_000_000, 3) == first)
        #expect(try fresh.draw("x", 0, 1_000_000, 3) == second)
        #expect(throws: WorldDrawError.self) { try a.draw("x", 2, 1) }
    }

    @Test("Canonical and committed JSON escape exactly as Python's ensure_ascii does")
    func escaping() {
        let doc: WorldJSON = .object(["é": .string("😀\"\\\n\u{7F}"), "a": .array([]), "b": .object([:])])
        #expect(String(decoding: doc.canonicalBytes, as: UTF8.self)
            == #"{"a":[],"b":{},"\u00e9":"\ud83d\ude00\"\\\n\u007f"}"#)
        #expect(doc.committedText == "{\n  \"a\": [],\n  \"b\": {},\n  \"\\u00e9\": \"\\ud83d\\ude00\\\"\\\\\\n\\u007f\"\n}\n")
    }
}
