/// Where a region's props stand: §6.1's focal stations and §6.2's stretches.
/// They are placed once for the whole region, so every scene along a road
/// shows the same world; nothing here knows where the traveller is.
///
/// Every draw is taken whether or not its prop is kept, and the order — legs,
/// then a leg's stations, then each stretch's markers, slots and rows — is
/// contract. A port of the placing half of
/// `tools/world/ironroad_world/composer.py`.
struct WorldPlacement {
    typealias Prop = WorldVista.Prop

    static let stretchMM = 20_000
    private static let stationMM = 60_000

    private let region: WorldRegion
    private let terrain: WorldTerrain
    /// The ground each node's stage keeps clear.
    private let stages: [(position: WorldPoint, radiusMM: Int)]
    private let aprons: [Apron]

    /// The strip straight on from one end of the road, 8 m to either side.
    private struct Apron {
        let origin: WorldPoint
        let left: (Double, Double, Double)
        let outward: (x: Double, z: Double)

        init(_ leg: WorldRegion.Leg, atS s: Int, direction: Double) {
            let frame = WorldRoad.frame(samples: leg.samples, arc: leg.arcTable, s: s)
            origin = frame.origin
            left = frame.x
            outward = (direction * frame.z.0, direction * frame.z.2)
        }

        func contains(x: Int, z: Int) -> Bool {
            let (dx, dz) = (Double(x - origin.x), Double(z - origin.z))
            let along = dx * outward.x + dz * outward.z
            return along > 0 && along <= Double(WorldRoad.apronMM) && abs(dx * left.0 + dz * left.2) <= 8_000
        }
    }

    init(region: WorldRegion, terrain: WorldTerrain) throws {
        self.region = region
        self.terrain = terrain
        let boss = WorldRegistry.bosses.first { $0.id == region.boss?.id }
        stages = region.nodes.map { node in
            let own = node.kind == "boss" ? boss?.stageRadiusMM : nil
            return (node.road, own ?? WorldRegistry.stageRadiusMM)
        }
        let ends = try region.endLegs()
        aprons = [Apron(ends.entry, atS: 0, direction: -1), Apron(ends.boss, atS: ends.boss.arcMM, direction: 1)]
    }

    /// A leg is divided into 20 m stretches; the last may be shorter.
    static func stretchCount(_ leg: WorldRegion.Leg) -> Int {
        max(1, (leg.arcMM + stretchMM - 1) / stretchMM)
    }

    /// Every prop in the region, by leg, in placement order.
    func props() throws -> [[Prop]] {
        let streams = WorldStreams(region: region)
        var stretches: [[[Prop]]] = []
        return try region.legs.map { leg in
            let stations = try self.stations(on: leg, streams)
            var placed: [[Prop]] = []
            let count = Self.stretchCount(leg)
            for j in 0..<count {
                // Only what could overlap: this leg's stations, the stretch
                // behind, and any neighbour across a node already placed.
                var around = stations
                if j > 0 {
                    around += placed[j - 1]
                } else if let behind = region.givingLeg(leg.from), behind.ordinal < leg.ordinal {
                    around += stretches[behind.ordinal].last ?? []
                }
                if j == count - 1 {
                    for ahead in region.outgoing(leg.to, kind: "road") where ahead.ordinal < leg.ordinal {
                        around += stretches[ahead.ordinal].first ?? []
                    }
                }
                placed.append(try stretch(j, of: leg, among: around, streams))
            }
            stretches.append(placed)
            return stations + placed.joined()
        }
    }

    // MARK: §6.1 focal stations

    /// A landmark every sixty metres, never refused its place.
    private func stations(on leg: WorldRegion.Leg, _ streams: WorldStreams) throws -> [Prop] {
        let biome = terrain.legs[leg.ordinal].biome
        return try stride(from: Self.stationMM, through: leg.arcMM - 20_000, by: Self.stationMM).enumerated().map { index, s in
            let k = index + 1
            func draw(_ name: String, _ hi: Int) throws -> Int { try streams.draw(name, 0, hi, leg.ordinal, k) }

            let propClass = biome.focal[try draw("focal_class", biome.focal.count - 1)]
            let assets = biome.assets[propClass]!
            let asset = assets[try draw("focal_asset", assets.count - 1)]
            let side = try draw("focal_side", 1)
            let size = WorldRegistry.propClasses[propClass]!
            // The nearest band the class may stand in.
            let nearest = propClass == "ruin" || propClass == "structure" ? 8_000 : 1_200
            let out = max(nearest, 1_200 + size.footprintMM) + (try draw("focal_off", 1500))
            let yaw = try draw("focal_yaw", 359)
            let uMM = side == 0 ? out : -out
            let spot = Self.spot(on: leg, sMM: s, uMM: uMM)
            return Prop(
                kind: .station, band: Self.band(at: out), propClass: propClass, asset: asset, leg: leg.id, stretch: nil,
                station: k, sMM: s, uMM: uMM, footprintMM: size.footprintMM, heightMM: size.heightMM,
                position: WorldPoint(spot.x, terrain.ground(x: spot.x, z: spot.z, noise: streams).heightMM, spot.z),
                yawMDeg: yaw * 1000)
        }
    }

    /// §2.6's band for a distance from the road's centre.
    private static func band(at distance: Int) -> String {
        distance < 8_000 ? "near" : distance < 40_000 ? "mid" : "far"
    }

    // MARK: §6.2 stretches

    private func stretch(
        _ j: Int, of leg: WorldRegion.Leg, among around: [Prop], _ streams: WorldStreams
    ) throws -> [Prop] {
        let biome = try stretchBiome(j, of: leg, streams)
        let start = Self.stretchMM * j
        var placed = around

        func place(_ kind: Prop.Kind, band: String, _ propClass: String, _ asset: String, sMM: Int, uMM: Int, yaw: Int) {
            let size = WorldRegistry.propClasses[propClass]!
            guard let spot = clearGround(
                propClass: propClass, footprintMM: size.footprintMM, leg: leg, sMM: sMM, uMM: uMM, among: placed)
            else { return }
            placed.append(Prop(
                kind: kind, band: band, propClass: propClass, asset: asset, leg: leg.id, stretch: j, station: nil,
                sMM: sMM, uMM: uMM, footprintMM: size.footprintMM, heightMM: size.heightMM,
                position: WorldPoint(spot.x, terrain.ground(x: spot.x, z: spot.z, noise: streams).heightMM, spot.z),
                yawMDeg: yaw * 1000))
        }

        for k in 0..<3 {
            let off = try streams.draw("marker", -1500, 1500, leg.ordinal, j, k)
            let asset = biome.markerAssets[try streams.draw("marker_asset", 0, 2, leg.ordinal, j, k)]
            let yaw = try streams.draw("marker_yaw", 0, 359, leg.ordinal, j, k)
            place(
                .marker, band: "near", "marker", asset, sMM: start + 4_000 + 6_000 * k + off,
                uMM: (j + k) % 2 == 0 ? 1700 : -1700, yaw: yaw)
        }

        for (side, sign) in [(0, 1), (1, -1)] {
            for i in 0..<3 {
                let asset = biome.framing[try streams.draw("frame_asset", 0, biome.framing.count - 1, leg.ordinal, j, side, i)]
                // An asset's id starts with its class.
                let propClass = String(asset.prefix { $0 != "_" })
                let off = try streams.draw("frame_u", 0, 2500, leg.ordinal, j, side, i)
                let yaw = try streams.draw("frame_yaw", 0, 359, leg.ordinal, j, side, i)
                place(
                    .slot, band: "near", propClass, asset, sMM: start + 5_000 + 6_000 * i,
                    uMM: sign * (1500 + WorldRegistry.propClasses[propClass]!.footprintMM + off), yaw: yaw)
            }
        }

        let rows = zip(WorldRegistry.bands, [biome.near, biome.mid, biome.far]).flatMap { band, rows in rows.map { (band, $0) } }
        for (r, (band, row)) in rows.enumerated() {
            // Rounded along the whole leg, so a sparse row still averages out.
            func total(_ stretches: Int) -> Int { (row.per100M * 20 * stretches + 50) / 100 }
            let assets = biome.assets[row.propClass]!
            for i in 0..<(total(j + 1) - total(j)) {
                let along = try streams.draw("prop_s", 0, 19_999, leg.ordinal, j, r, i)
                let out = try streams.draw("prop_u", band.uLoMM, band.uHiMM, leg.ordinal, j, r, i)
                let side = try streams.draw("prop_side", 0, 1, leg.ordinal, j, r, i)
                let yaw = try streams.draw("prop_yaw", 0, 359, leg.ordinal, j, r, i)
                let asset = assets[try streams.draw("prop_asset", 0, assets.count - 1, leg.ordinal, j, r, i)]
                place(.row, band: band.id, row.propClass, asset, sMM: start + along, uMM: side == 0 ? out : -out, yaw: yaw)
            }
        }
        return Array(placed[around.count...])
    }

    /// §6.2 step 1: near a band boundary, either biome, by how near.
    private func stretchBiome(_ j: Int, of leg: WorldRegion.Leg, _ streams: WorldStreams) throws -> WorldBiome {
        let ground = terrain.legs[leg.ordinal]
        guard let blend = ground.blend(atS: Self.stretchMM * j + Self.stretchMM / 2) else { return ground.biome }
        let second = try streams.drawWeighted("blend", [1000 - blend.perMille, blend.perMille], leg.ordinal, j) == 1
        return second ? blend.after : blend.before
    }

    // MARK: §6.2's rejection

    /// Where a prop would stand, or nil if something is in its way: the road,
    /// another prop, a stage or an apron.
    func clearGround(
        propClass: String, footprintMM: Int, leg: WorldRegion.Leg, sMM: Int, uMM: Int, among placed: [Prop]
    ) -> (x: Int, z: Int)? {
        guard sMM >= 0, sMM <= leg.arcMM else { return nil }
        // Wildlife keeps further from the road.
        guard abs(uMM) - footprintMM >= (propClass == "creature" ? 3_000 : 1_200) else { return nil }
        let spot = Self.spot(on: leg, sMM: sMM, uMM: uMM)
        for other in placed {
            let reach = Double(footprintMM + other.footprintMM)
            if WorldMath.squaredLength(spot.x - other.position.x, spot.z - other.position.z) < reach * reach { return nil }
        }
        for (position, radiusMM) in stages {
            let reach = Double(radiusMM)
            if WorldMath.squaredLength(spot.x - position.x, spot.z - position.z) <= reach * reach { return nil }
        }
        return isOnApron(x: spot.x, z: spot.z) ? nil : spot
    }

    func isOnApron(x: Int, z: Int) -> Bool {
        aprons.contains { $0.contains(x: x, z: z) }
    }

    private static func spot(on leg: WorldRegion.Leg, sMM: Int, uMM: Int) -> (x: Int, z: Int) {
        let (origin, left, _) = WorldRoad.frame(samples: leg.samples, arc: leg.arcTable, s: sMM)
        return (
            WorldMath.mm(Double(origin.x) + Double(uMM) * left.0), WorldMath.mm(Double(origin.z) + Double(uMM) * left.2)
        )
    }
}
