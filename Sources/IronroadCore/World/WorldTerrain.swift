/// The ground of world contract §6.3 and §6.4: its height at any point of a
/// region, and whether that point is water. Both are measured from the
/// nearest road, aprons included, so the ground meets every road level.
///
/// A port of `tools/world/ironroad_world/terrain.py`.
public struct WorldTerrain: Sendable {
    public struct Ground: Sendable, Equatable {
        public let heightMM: Int
        public let isWater: Bool
    }

    private struct Sample {
        let position: WorldPoint
        /// Below zero on the entry apron, past the leg's end on the boss's.
        let sMM: Int
        /// The road's level unit tangent.
        let tangent: (x: Double, z: Double)
    }

    /// Neighbouring samples of one leg and the box around them, which lets a
    /// search pass over samples that are all too far away to matter.
    private struct Strip {
        let leg: Int
        /// A shortcut shapes the ground only this close to it, squared.
        let reach: Double
        let samples: [Sample]
        let x: ClosedRange<Int>
        let z: ClosedRange<Int>
    }

    private static let shortcutReachMM = 8_000.0
    private static let apronStepMM = 2_000

    let legs: [WorldLegGround]
    private let strips: [Strip]

    public init(region: WorldRegion) throws {
        legs = region.legs.map { WorldLegGround($0, in: region) }
        var strips: [Strip] = []
        for leg in region.legs {
            strips += Self.strips(leg.samples.indices.map {
                Sample(position: leg.samples[$0], sMM: leg.arcTable[$0], tangent: Self.tangent(leg.samples, at: $0))
            }, on: leg)
        }
        let (entry, boss) = try region.endLegs()
        strips += Self.strips(Self.apron(of: entry, from: 0, outward: -1), on: entry)
        strips += Self.strips(Self.apron(of: boss, from: boss.samples.count - 1, outward: 1), on: boss)
        self.strips = strips
    }

    /// The ground at `(x, z)`. `noise` remembers what it has drawn, so pass
    /// the same one for every point of a region.
    public func ground(x: Int, z: Int, noise: WorldStreams) -> Ground {
        let made = column(x: x, z: z, noise: noise)
        let land = Double(made.sampleY) + Double(made.baseMM) + made.swellMM * made.ramp
        if let water = made.water, water >= land { return Ground(heightMM: WorldMath.mm(water), isWater: true) }
        return Ground(heightMM: WorldMath.mm(land), isWater: false)
    }

    /// What the ground at one point is made of, before it is added up. The
    /// contract's ground is `ground`; a drawn scene adds the same parts up to
    /// meet the road's edge without a step (`WorldSurface`).
    struct Column {
        let leg: Int
        /// The nearest road sample: how far along its leg, and its height.
        let sMM: Int
        let sampleY: Int
        /// How far from the nearest sample to here along the road, and across
        /// it, positive to the traveller's left.
        let along: Double
        let across: Double
        let baseMM: Int
        /// How far the land itself rises or falls here, once it is clear of
        /// the road, and how much of that shows this near to it (§6.3).
        let swellMM: Double
        let ramp: Double
        /// The water's height, on the side of the road that has any.
        let water: Double?
    }

    func column(x: Int, z: Int, noise: WorldStreams) -> Column {
        let (leg, sample, distance) = nearestRoad(x: x, z: z)
        let numbers = legs[leg].numbers(atS: sample.sMM)
        let ramp = min(max((distance - 1200.0) / 2800.0, 0.0), 1.0)
        let n = WorldNoise.noise2(noise, Double(x) / 18_000.0, Double(z) / 18_000.0)
        let (dx, dz) = (Double(x - sample.position.x), Double(z - sample.position.z))
        // Positive to the traveller's left.
        let u = dx * sample.tangent.z - dz * sample.tangent.x
        let isWaterSide = numbers.waterSide == "both" || (numbers.waterSide == "right" && u < 0)
        return Column(
            leg: leg, sMM: sample.sMM, sampleY: sample.position.y,
            along: dx * sample.tangent.x + dz * sample.tangent.z, across: u,
            baseMM: numbers.baseMM, swellMM: Double(numbers.amplitudeMM) * (2.0 * n - 1.0), ramp: ramp,
            water: isWaterSide ? numbers.waterMM.map { Double(sample.position.y) + Double($0) } : nil)
    }

    /// Of two samples equally near, the first: legs in order, then the entry
    /// apron, then the boss's.
    private func nearestRoad(x: Int, z: Int) -> (leg: Int, sample: Sample, distance: Double) {
        var nearest: (leg: Int, sample: Sample)?
        var best = Double.infinity
        for strip in strips {
            let box = WorldMath.squaredLength(
                x - min(max(x, strip.x.lowerBound), strip.x.upperBound),
                z - min(max(z, strip.z.lowerBound), strip.z.upperBound))
            guard box < best, box <= strip.reach else { continue }
            for sample in strip.samples {
                let d2 = WorldMath.squaredLength(sample.position.x - x, sample.position.z - z)
                if d2 < best, d2 <= strip.reach {
                    best = d2
                    nearest = (strip.leg, sample)
                }
            }
        }
        // Only a shortcut has a reach, and every region has roads.
        return (nearest!.leg, nearest!.sample, best.squareRoot())
    }

    private static func strips(_ samples: [Sample], on leg: WorldRegion.Leg) -> [Strip] {
        stride(from: 0, to: samples.count, by: 32).map { start in
            let run = Array(samples[start..<min(start + 32, samples.count)])
            let (xs, zs) = (run.map(\.position.x), run.map(\.position.z))
            return Strip(
                leg: leg.ordinal,
                reach: leg.kind == "shortcut" ? shortcutReachMM * shortcutReachMM : .infinity,
                samples: run, x: xs.min()!...xs.max()!, z: zs.min()!...zs.max()!)
        }
    }

    /// The straight 12 m past one end of a leg, sampled every two metres.
    private static func apron(of leg: WorldRegion.Leg, from end: Int, outward: Int) -> [Sample] {
        let (point, along) = (leg.samples[end], tangent(leg.samples, at: end))
        return stride(from: apronStepMM, through: WorldRoad.apronMM, by: apronStepMM).map { distance in
            Sample(
                position: WorldPoint(
                    WorldMath.mm(Double(point.x) + Double(outward) * along.x * Double(distance)), point.y,
                    WorldMath.mm(Double(point.z) + Double(outward) * along.z * Double(distance))),
                sMM: leg.arcTable[end] + outward * distance, tangent: along)
        }
    }

    private static func tangent(_ points: [WorldPoint], at index: Int) -> (x: Double, z: Double) {
        let start = min(index, points.count - 2)
        let dx = Double(points[start + 1].x - points[start].x)
        let dz = Double(points[start + 1].z - points[start].z)
        let length = (dx * dx + dz * dz).squareRoot()
        return length > 0 ? (dx / length, dz / length) : (0.0, 1.0)
    }
}

/// The ground's numbers at one place on a road (§6.3), blended where one
/// biome gives way to another (§6.4).
public struct WorldGroundNumbers: Sendable, Equatable {
    /// The leg's own biome, whose water these are.
    public let biome: String
    public let amplitudeMM: Int
    public let baseMM: Int
    public let waterMM: Int?
    public let waterSide: String
}

/// The biome a leg runs through, and how the next one takes over near its
/// ends (§4.3 step 13, §6.4).
struct WorldLegGround: Sendable {
    /// The band biome of the node the leg leaves.
    let biome: WorldBiome
    private let arcMM: Int
    /// A shortcut blends evenly from end to end instead.
    private let shortcutTo: WorldBiome?
    /// The band boundaries this leg touches: the one it runs to, then the one it leaves.
    private var boundaries: [(sMM: Int, before: WorldBiome, after: WorldBiome)] = []

    init(_ leg: WorldRegion.Leg, in region: WorldRegion) {
        let (from, to) = (region.node(leg.from).depth, region.node(leg.to).depth)
        biome = region.biome(atDepth: from)
        arcMM = leg.arcMM
        shortcutTo = leg.kind == "shortcut" ? region.biome(atDepth: to) : nil
        for (sMM, depth) in [(leg.arcMM, to), (0, from)] {
            if region.biomeBands.dropFirst().contains(where: { $0.fromDepth == depth }) {
                boundaries.append((sMM, region.biome(atDepth: depth - 1), region.biome(atDepth: depth)))
            }
        }
    }

    /// The nearest band boundary within 40 m of `s`, and how far its second
    /// biome has taken over by then, in a thousandth.
    func blend(atS s: Int) -> (before: WorldBiome, after: WorldBiome, perMille: Int)? {
        guard let nearest = boundaries.min(by: { abs(s - $0.sMM) < abs(s - $1.sMM) }) else { return nil }
        let past = s - nearest.sMM
        guard abs(past) <= 40_000 else { return nil }
        return (nearest.before, nearest.after, (past + 40_000) * 1000 / 80_000)
    }

    /// The two lands here and how far the second has taken over, in a
    /// thousandth. Away from any boundary both are the leg's own.
    func lands(atS s: Int) -> (before: WorldBiome, after: WorldBiome, perMille: Int) {
        if let shortcutTo { return (biome, shortcutTo, s * 1000 / arcMM) }
        return blend(atS: s) ?? (biome, biome, 0)
    }

    func numbers(atS s: Int) -> WorldGroundNumbers {
        let (before, after, perMille) = lands(atS: s)
        func mix(_ a: Int, _ b: Int) -> Int { a + WorldMath.floorDiv((b - a) * perMille, 1000) }
        return WorldGroundNumbers(
            biome: biome.id, amplitudeMM: mix(before.amplitudeMM, after.amplitudeMM),
            baseMM: mix(before.baseMM, after.baseMM), waterMM: biome.waterMM, waterSide: biome.waterSide)
    }
}
