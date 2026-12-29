/// The ground as it is drawn: the contract's land (§6.3), met by the road
/// without a step and trodden smooth at every stop, on a grid of half-metre
/// corners. Everything that stands in a scene is stood on this grid's
/// triangles, so nothing floats over the picture or sinks into it.
struct WorldSurface: Sendable {
    /// The road is level this far either side of its middle (§1.3).
    static let carriagewayMM = 1_200.0
    /// The bank between the road's edge and the open ground.
    private static let bankMM = 800.0
    /// Over how much ground the road gives way to what grows beside it.
    private static let edgeMM = 1_000.0
    /// How far beyond the road the land takes to reach its full rise or fall.
    /// The contract's 2.8 metres makes an eight-metre hill a cliff at the
    /// road's edge, which the approved camera would look straight down on.
    private static let hillsideMM = 12_000.0
    /// How far feet and wheels have worn the road's middle down, and how much
    /// higher than the road the ground beside it lies. The water of a causeway
    /// or a coast is 50 below the road, so the road may not sink that far.
    private static let wornMM = 40.0
    private static let vergeMM = 75.0

    let terrain: WorldTerrain
    private let region: WorldRegion
    private let stops: [(position: WorldPoint, radiusMM: Double)]

    init(region: WorldRegion, terrain: WorldTerrain) {
        self.region = region
        self.terrain = terrain
        let bossRadius = WorldRegistry.bosses.first { $0.id == region.boss?.id }?.stageRadiusMM
        stops = region.nodes.map { node in
            let own = node.kind == "boss" ? bossRadius : nil
            return (node.road, Double(own ?? WorldRegistry.stageRadiusMM))
        }
    }

    /// One region's draws. Pass the same one for every corner of a tile.
    var noise: WorldStreams { WorldStreams(region: region) }

    struct Corner {
        let heightMM: Double
        let waterMM: Int?
        let roadPerMille: Int
        let acrossMM: Int
        let leg: Int
        let sMM: Int
    }

    // MARK: One corner

    func corner(x: Int, z: Int, noise: WorldStreams) -> Corner {
        let column = terrain.column(x: x, z: z, noise: noise)
        let leg = region.legs[column.leg]
        let fromMiddle = Self.fromMiddle(column)
        // The road climbs between one sample and the next, and the water beside it
        // with it: held level with the sample, it would stand over a road that falls.
        let climb = Self.rise(on: leg, atS: column.sMM) * column.along
        let road = Double(column.sampleY) + climb

        let stop = nearestStop(x: x, z: z)
        // Smooth inside a stop, the land's own again three metres further out.
        let wild = Self.clamp((stop.distance - stop.radius + 1_000) / 3_000)
        let bank = Self.clamp((fromMiddle - Self.carriagewayMM) / Self.bankMM)
        let hill = Self.clamp((fromMiddle - Self.carriagewayMM) / Self.hillsideMM)
        // The trodden middle, with a ragged edge, and the open ground of a
        // stop. A short cut is trodden like any road: a narrower one would end
        // in a hard line where the two meet. The lattice is the ground's own,
        // read far from any region, so no new draw is needed.
        let ragged = WorldNoise.noise2(noise, Double(x) / 1_500 + 4_096, Double(z) / 1_500 + 4_096)
        let trodden = Self.clamp(0.5 - (fromMiddle - 500 - 450 * ragged) / Self.edgeMM)
        let verge = Self.clamp((fromMiddle - 900) / 700)
        let height = road + wild * (
            Double(column.baseMM) * bank + column.swellMM * hill + Self.vergeMM * verge - Self.wornMM * trodden)
        let water = column.water.map { WorldMath.mm($0 + climb) }
        let open = 0.8 * Self.clamp((stop.radius * 0.8 - stop.distance - 600 * ragged) / 1_500)
        return Corner(
            heightMM: height, waterMM: water.flatMap { Double($0) > height ? $0 : nil },
            roadPerMille: WorldMath.mm(max(trodden, open) * 1000),
            acrossMM: WorldMath.mm(column.across < 0 ? -fromMiddle : fromMiddle), leg: column.leg, sMM: column.sMM)
    }

    /// From the middle of the nearest road. Between two samples that is the
    /// distance across; past the last one of an apron, it is all there is.
    static func fromMiddle(_ column: WorldTerrain.Column) -> Double {
        let beyond = max(0, abs(column.along) - 1_100)
        return (column.across * column.across + beyond * beyond).squareRoot()
    }

    /// How much a leg climbs for each millimetre along it.
    private static func rise(on leg: WorldRegion.Leg, atS s: Int) -> Double {
        // The aprons are level.
        guard s >= 0, s < leg.arcMM, let index = leg.arcTable.lastIndex(where: { $0 <= s }) else { return 0 }
        let (a, b) = (leg.samples[index], leg.samples[index + 1])
        let run = WorldMath.squaredLength(b.x - a.x, b.z - a.z).squareRoot()
        return run > 0 ? Double(b.y - a.y) / run : 0
    }

    private func nearestStop(x: Int, z: Int) -> (distance: Double, radius: Double) {
        var nearest = (distance: Double.infinity, radius: 0.0)
        for stop in stops {
            let distance = WorldMath.squaredLength(x - stop.position.x, z - stop.position.z).squareRoot()
            // By how far past its edge, so a boss's wide ground wins over a near neighbour's.
            if distance - stop.radiusMM < nearest.distance - nearest.radius { nearest = (distance, stop.radiusMM) }
        }
        return nearest
    }

    private static func clamp(_ value: Double) -> Double { min(max(value, 0), 1) }

    // MARK: Standing on it

    /// The drawn ground's height under any point.
    func height(x: Int, z: Int, noise: WorldStreams) -> Int {
        let cell = WorldGroundTile.cellMM
        let (column, row) = (WorldMath.floorDiv(x, cell), WorldMath.floorDiv(z, cell))
        func corner(_ right: Int, _ down: Int) -> Int {
            WorldMath.mm(self.corner(x: (column + right) * cell, z: (row + down) * cell, noise: noise).heightMM)
        }
        return Self.height(x: x - column * cell, z: z - row * cell, corner)
    }

    /// The height inside one cell, on whichever of its two triangles is under
    /// the point (`WorldGroundTile.triangles`).
    static func height(x: Int, z: Int, _ corner: (Int, Int) -> Int) -> Int {
        let cell = Double(WorldGroundTile.cellMM)
        let (fx, fz) = (Double(x) / cell, Double(z) / cell)
        let (right, far) = (Double(corner(1, 0)), Double(corner(0, 1)))
        if fx + fz <= 1 {
            let near = Double(corner(0, 0))
            return WorldMath.mm(near + fx * (right - near) + fz * (far - near))
        }
        let last = Double(corner(1, 1))
        return WorldMath.mm(last + (1 - fx) * (far - last) + (1 - fz) * (right - last))
    }

    /// Where to stand something this wide: the lowest ground under it, so its
    /// downhill side is not left in the air.
    func foot(x: Int, z: Int, radiusMM: Int, noise: WorldStreams) -> Int {
        [(0, 0), (radiusMM, 0), (-radiusMM, 0), (0, radiusMM), (0, -radiusMM)]
            .map { height(x: x + $0.0, z: z + $0.1, noise: noise) }.min()!
    }

    // MARK: A tile

    /// `standing` is what growth gathers round: each thing's place and foot.
    func tile(_ id: WorldGroundTile.ID, standing: [WorldGrowth.Foot]) -> WorldGroundTile {
        let noise = self.noise
        let (cell, corners) = (WorldGroundTile.cellMM, WorldGroundTile.corners)
        let (x0, z0) = (id.x * WorldGroundTile.sideMM, id.z * WorldGroundTile.sideMM)
        // One corner more all round, so that a slope at the edge is measured
        // from the same points as the neighbour measures it.
        let wide = corners + 2
        let raw = (0..<wide * wide).map { index in
            corner(x: x0 + (index % wide - 1) * cell, z: z0 + (index / wide - 1) * cell, noise: noise)
        }
        let heights = raw.map { WorldMath.mm($0.heightMM) }
        let (middleX, middleZ) = (x0 + WorldGroundTile.sideMM / 2, z0 + WorldGroundTile.sideMM / 2)
        // All that reach this tile, whichever tile they stand on, so that two tiles agree along their edge.
        let near = standing.filter { foot in
            let reach = WorldGroundTile.sideMM / 2 + foot.radiusMM + max(WorldGrowth.huddleMM, foot.shadeMM)
            return abs(foot.x - middleX) < reach && abs(foot.z - middleZ) < reach
        }

        let grid = (0..<corners * corners).map { index -> WorldGroundTile.Corner in
            let (column, row) = (index % corners, index / corners)
            let here = (row + 1) * wide + column + 1
            let (x, z) = (x0 + column * cell, z0 + row * cell)
            let slope = (
                Double(heights[here - 1] - heights[here + 1]), Double(2 * cell),
                Double(heights[here - wide] - heights[here + wide]))
            let length = (slope.0 * slope.0 + slope.1 * slope.1 + slope.2 * slope.2).squareRoot()
            let lands = terrain.legs[raw[here].leg].lands(atS: raw[here].sMM)
            // Broad patches of lighter and darker growth.
            let patch = WorldNoise.noise2(noise, Double(x) / 5_000 - 4_096, Double(z) / 5_000 - 4_096)
            return WorldGroundTile.Corner(
                position: WorldPoint(x, heights[here], z),
                normal: SIMD3(Float(slope.0 / length), Float(slope.1 / length), Float(slope.2 / length)),
                ground: WorldPalette.mixed(lands, \.ground)
                    .mixed(with: WorldPalette.mixed(lands, \.mid), perMille: WorldMath.mm(patch * 700)),
                earth: WorldPalette.mixed(lands, \.road),
                roadPerMille: raw[here].roadPerMille, acrossMM: raw[here].acrossMM,
                shadePerMille: near.map { $0.shade(x: x, z: z) }.max() ?? 0, waterMM: raw[here].waterMM)
        }
        return WorldGroundTile(
            id: id, grid: grid, scatter: scatter(on: grid, id: id, biome: middleBiome(raw, wide), round: near, noise))
    }

    private func middleBiome(_ raw: [Corner], _ wide: Int) -> WorldBiome {
        let middle = raw[wide * (wide / 2) + wide / 2]
        let lands = terrain.legs[middle.leg].lands(atS: middle.sMM)
        return lands.perMille < 500 ? lands.before : lands.after
    }

    /// One draw for each that might grow, kept or not, so one tile's growth
    /// never depends on another's.
    private func scatter(
        on grid: [WorldGroundTile.Corner], id: WorldGroundTile.ID, biome: WorldBiome, round feet: [WorldGrowth.Foot],
        _ streams: WorldStreams
    ) -> [WorldGroundTile.Scatter] {
        let (corners, cell) = (WorldGroundTile.corners, WorldGroundTile.cellMM)
        return zip(WorldGroundTile.Scatter.Kind.allCases, WorldGrowth.perTile[biome.id] ?? []).enumerated().flatMap { index, row in
            let (kind, count) = row
            return (0..<count).compactMap { n -> WorldGroundTile.Scatter? in
                // One draw, taken apart. The range is never empty, so it cannot throw.
                var left = try! streams.draw("scene_growth", 0, WorldGrowth.drawn - 1, id.x, id.z, index, n)
                func take(_ parts: Int) -> Int {
                    defer { left /= parts }
                    return left % parts
                }
                let (x, z) = (take(WorldGroundTile.sideMM), take(WorldGroundTile.sideMM))
                let (turn, size, keep, look) = (take(360), take(1_001), take(1_000), take(100))
                let near = z / cell * corners + x / cell
                func corner(_ right: Int, _ down: Int) -> WorldGroundTile.Corner { grid[near + down * corners + right] }
                guard ![corner(0, 0), corner(1, 0), corner(0, 1), corner(1, 1)].contains(where: { $0.waterMM != nil })
                else { return nil }
                func here(_ value: (WorldGroundTile.Corner) -> Int) -> Int {
                    Self.height(x: x % cell, z: z % cell) { value(corner($0, $1)) }
                }
                let position = WorldPoint(
                    id.x * WorldGroundTile.sideMM + x, here(\.position.y), id.z * WorldGroundTile.sideMM + z)
                let place = WorldGrowth.Place(
                    roadPerMille: here(\.roadPerMille), fromRoadMM: here { abs($0.acrossMM) },
                    fromThingMM: feet.map { $0.away(x: position.x, z: position.z) }.min(),
                    clump: WorldNoise.noise2(
                        streams, Double(position.x) / 1_700 + Double(8_192 * (index + 1)), Double(position.z) / 1_700 - 8_192))
                guard keep < kind.thickness(at: place) else { return nil }
                // The same kind keeps together, with a few strayed in.
                let patch = WorldNoise.noise2(streams, Double(position.x) / 3_500 - 8_192, Double(position.z) / 3_500 + 8_192)
                let heights = WorldGrowth.heights[kind]!
                return WorldGroundTile.Scatter(
                    kind: kind, look: look < 25 ? look % 3 : min(2, max(0, Int((patch * 5 - 1).rounded(.down)))),
                    position: position, facing: WorldFacing(degrees: turn),
                    heightMM: heights.lowerBound + (heights.upperBound - heights.lowerBound) * size / 1000)
            }
        }
    }
}

extension WorldFacing {
    /// Whole degrees about +Y from +Z towards +X, from the contract's own
    /// integer tables, so that every device agrees to the last digit.
    init(degrees: Int) {
        let turn = degrees - 360 * WorldMath.floorDiv(degrees, 360)
        // The tables reach 60 degrees, and an eighth of a turn needs 45.
        let quarter = (turn + 45) / 90
        let rest = turn - quarter * 90
        let (sin, cos) = (Self.e6(WorldRegistry.sinE9(rest)), Self.e6(WorldRegistry.cosE9(rest)))
        switch quarter % 4 {
        case 0: self.init(xE6: sin, zE6: cos)
        case 1: self.init(xE6: cos, zE6: -sin)
        case 2: self.init(xE6: -sin, zE6: -cos)
        default: self.init(xE6: -cos, zE6: sin)
        }
    }

    private static func e6(_ value: Int64) -> Int { WorldMath.mm(Double(value) / 1000) }

    /// This direction, turned a whole number of degrees further.
    func turned(degrees: Int) -> WorldFacing {
        let turn = WorldFacing(degrees: degrees)
        let (sin, cos) = (Double(turn.xE6) / 1_000_000, Double(turn.zE6) / 1_000_000)
        return WorldFacing(
            xE6: WorldMath.mm(Double(xE6) * cos + Double(zE6) * sin), zE6: WorldMath.mm(Double(zE6) * cos - Double(xE6) * sin))
    }
}
