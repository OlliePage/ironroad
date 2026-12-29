import Foundation

/// The Pokémon tall grass, keyed to the spend log so replay reproduces it.
/// The stream is `("encounter:<leg id>", spend ordinal)` on the region seed,
/// the world contract's own shape for a named stream.
public enum WildEncounter {
    public static let streamName = "encounter"

    public static func roll(
        regionSeed: UInt64,
        legID: String,
        spendOrdinal: Int64,
        biome: String,
        regionTier: Int,
        ratePerMille: Int,
        registry: [Species] = SpeciesRegistry.lesser
    ) -> SpeciesID? {
        var stream = SeededStream(seed: regionSeed, name: "\(streamName):\(legID)", ordinals: [spendOrdinal])
        guard stream.passes(perMille: ratePerMille) else { return nil }
        let eligible = registry.filter {
            !$0.isBoss && $0.biomes.contains(biome) && $0.tier <= regionTier
        }
        guard !eligible.isEmpty else { return nil }
        return eligible[stream.draw(0, eligible.count - 1)].id
    }
}
