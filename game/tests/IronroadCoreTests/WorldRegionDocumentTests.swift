import Testing

@testable import IronroadCore

/// What a phone is sent is what was made, to the millimetre: the scene draws
/// from sampled roads and keys its streams on ordinals, and neither is in the
/// document.
@Suite("A region read back from its document")
struct WorldRegionDocumentTests {
    private func isTheSame(_ made: WorldRegion) throws -> Bool {
        let read = try WorldRegion(document: WorldJSON.parse(made.document.committedText))
        return read == made && read.nodes == made.nodes && read.legs == made.legs
            && read.legs.map(\.arcTable) == made.legs.map(\.arcTable) && read.params == made.params
            && read.canonicalSHA256 == made.canonicalSHA256
    }

    @Test("Every road comes back as it was made, the first region's and those with forks too",
          arguments: ["1.0.0", "1.1.0"])
    func roundTrip(version: String) throws {
        #expect(try isTheSame(.lowlands))
        for index in 1...6 {
            #expect(try isTheSame(WorldRegionOpening.region(index: index, for: .owner, levels: [:])), "region \(index)")
        }
        // Without forks one road in four has a short cut.
        var shortcuts = 0, params = WorldRegionOpening.params(regionIndex: 1)
        params.forksMax = 0
        for seed in UInt64(1)...40 where shortcuts == 0 {
            guard let made = try? WorldGenerator.generate(
                seed: seed, levels: WorldRegistry.skillIDs.map { _ in 40 }, params: params) else { continue }
            shortcuts += made.legs.count(where: { $0.kind == "shortcut" })
            #expect(try isTheSame(made), "seed \(seed)")
        }
        #expect(shortcuts > 0, "a short cut and its gate come back with the rest")
        var forks = 0
        for seed in UInt64(1)...12 {
            // A seed can be refused, which is the generator's business.
            guard let made = try? WorldGenerator.generate(
                version: version, seed: seed, levels: WorldRegistry.skillIDs.map { _ in 40 },
                params: WorldGenParams(generator: version)) else { continue }
            forks += made.forks().count
            #expect(try isTheSame(made), "seed \(seed)")
        }
        #expect(forks > 0)
    }

    @Test("A document this build cannot draw exactly is refused, not drawn wrong", arguments: [
        ("\"generator\":\"1.1.0\"", "\"generator\":\"9.0.0\""),
        ("\"biome\":\"lowland_moor\"", "\"biome\":\"the_moon\""),
        ("\"kind\":\"campfire\"", "\"kind\":\"casino\""),
        ("\"to\":\"banner\"", "\"to\":\"nowhere\""),
        ("\"arc_mm\":", "\"arc_mm\":1"),
        ("\"id\":\"banner\"", "\"id\":\"gate\""),
        ("\"nodes\":", "\"stops\":")
    ])
    func refused(from: String, to: String) throws {
        let whole = String(decoding: WorldRegion.lowlands.document.canonicalBytes, as: UTF8.self)
        let damaged = whole.replacing(from, with: to)
        #expect(damaged != whole)
        #expect(throws: (any Error).self) { try WorldRegion(document: WorldJSON.parse(damaged)) }
    }
}
