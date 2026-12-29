/// What stands in a region, placed once for the approved camera and set down
/// on the drawn ground.
///
/// The contract's own places (§5, §6.2) are kept, with four differences. A
/// ruin or a building that the road leads past stands at its edge: the
/// contract puts it eight metres off, and the approved picture is five metres
/// wide. The growth it would stand in is cleared. Nothing stands on any road,
/// where the contract looks only at the road a thing belongs to and so lets a
/// tree grow in the other branch of a fork. And a cairn or a place to gather
/// leaves the middle of the road free, because the traveller walks on past it.
struct WorldWayside: Sendable {
    struct Spot: Sendable {
        let id: String
        let kind: WorldThing.Kind
        let asset: String
        var position: WorldPoint
        let facing: WorldFacing
        let radiusMM: Int
        let spreadMM: Int
        let heightMM: Int
        /// Where the road passes it, for a landmark; nil for anything else.
        var landmark: (leg: Int, sMM: Int)?
        /// The stop whose stage it is on, or whose short cut it closes.
        var node: String?
    }

    /// By the road, landmarks first.
    let roadside: [Spot]
    /// On the stops' stages, and at the short cuts' gates.
    let staged: [Spot]

    /// How far from the road's edge a landmark's near side stands. Any further
    /// and, where the road bends, one in fifteen never comes into the picture.
    private static let vergeMM = 300
    /// Room for the traveller to walk by, from the middle of the road.
    private static let passingMM = 600

    init(composer: WorldComposer, surface: WorldSurface) throws {
        let noise = surface.noise
        func setDown(_ spot: Spot) -> Spot {
            var spot = spot
            spot.position.y = surface.foot(
                x: spot.position.x, z: spot.position.z, radiusMM: spot.radiusMM, noise: noise)
            return spot
        }
        roadside = try Self.roadside(composer, surface, noise).map(setDown)
        staged = Self.staged(composer, surface, noise).map(setDown)
    }

    // MARK: By the road

    private static func roadside(
        _ composer: WorldComposer, _ surface: WorldSurface, _ noise: WorldStreams
    ) throws -> [Spot] {
        let sizes = WorldStreams(region: composer.region)
        let edgeMM = Int(WorldSurface.carriagewayMM)
        func isClear(x: Int, z: Int, radiusMM: Int) -> Bool {
            WorldSurface.fromMiddle(surface.terrain.column(x: x, z: z, noise: noise)) >= Double(edgeMM + radiusMM)
        }

        var landmarks: [Spot] = []
        var growth: [Spot] = []
        for leg in composer.region.legs {
            for (index, prop) in composer.props[leg.ordinal].enumerated() {
                let kind = WorldThing.Kind(rawValue: prop.propClass)!
                let size = WorldThingSize.of(kind, asset: prop.asset)
                let scale = try WorldThingSize.isBuilt(prop.asset)
                    ? 1000 : sizes.draw("scene_size", 750, 1000, leg.ordinal, index)
                let isLandmark = prop.kind == .station

                var (x, z, uMM) = (prop.position.x, prop.position.z, prop.uMM)
                if isLandmark, abs(uMM) >= 8_000 {
                    // A fifth of the contract's own scatter, so they do not stand in a row.
                    let near = (abs(uMM) - 8_000) / 5 + edgeMM + vergeMM + size.spreadMM
                    let (origin, left, _) = WorldRoad.frame(samples: leg.samples, arc: leg.arcTable, s: prop.sMM)
                    // On its own side, or across the road from there where another
                    // road comes too close, as one does before it joins this one.
                    for u in uMM < 0 ? [-near, near] : [near, -near] {
                        let nearX = WorldMath.mm(Double(origin.x) + Double(u) * left.0)
                        let nearZ = WorldMath.mm(Double(origin.z) + Double(u) * left.2)
                        guard isClear(x: nearX, z: nearZ, radiusMM: size.spreadMM) else { continue }
                        (x, z, uMM) = (nearX, nearZ, u)
                        break
                    }
                }
                guard isClear(x: x, z: z, radiusMM: prop.footprintMM) else { continue }

                // Branches may hang over the road. Stone may not.
                let whole = size.spreadMM * scale / 1000
                let spreadMM = kind == .tree ? whole : max(prop.footprintMM, min(whole, abs(uMM) - edgeMM))
                let spot = Spot(
                    id: "\(leg.id)/\(index)", kind: kind, asset: prop.asset, position: WorldPoint(x, 0, z),
                    facing: WorldFacing(degrees: prop.yawMDeg / 1000), radiusMM: prop.footprintMM, spreadMM: spreadMM,
                    heightMM: size.heightMM * scale / 1000, landmark: isLandmark ? (leg: leg.ordinal, sMM: prop.sMM) : nil)
                if isLandmark { landmarks.append(spot) } else { growth.append(spot) }
            }
        }
        growth.removeAll { spot in
            landmarks.contains { landmark in
                let reach = Double(landmark.spreadMM + spot.radiusMM)
                return WorldMath.squaredLength(
                    spot.position.x - landmark.position.x, spot.position.z - landmark.position.z) < reach * reach
            }
        }
        return landmarks + growth
    }

    // MARK: On the stops' stages (§5)

    private static func staged(
        _ composer: WorldComposer, _ surface: WorldSurface, _ noise: WorldStreams
    ) -> [Spot] {
        let bossArt = WorldRegistry.bosses.first { $0.id == composer.region.boss?.id }?.art
        var spots: [Spot] = []
        for node in composer.region.nodes {
            func add(_ sockets: [String: WorldVista.Socket], _ frame: WorldVista.Frame, owner: String) {
                let road = WorldFacing(xE6: frame.tangentXE6, zE6: frame.tangentZE6)
                for (name, socket) in sockets.sorted(by: { $0.key < $1.key }) {
                    guard let kind = Self.kind(of: name, at: node.kind) else { continue }
                    let size = WorldThingSize.of(kind)
                    let asset: String? = switch kind {
                    case .boss: bossArt
                    case .monster: node.speciesID
                    case .yield: node.gatherTableID
                    default: nil
                    }
                    var position = socket.position
                    if kind == .cairn || kind == .yield {
                        stepAside(&position, from: frame, road, clearMM: passingMM + size.radiusMM, surface, noise)
                    }
                    spots.append(Spot(
                        id: "\(owner)/\(name)", kind: kind, asset: asset ?? kind.rawValue, position: position,
                        facing: road.turned(degrees: socket.yawMDeg / 1000), radiusMM: size.radiusMM,
                        spreadMM: size.spreadMM, heightMM: size.heightMM, node: node.id))
                }
            }
            let stage = composer.stage(at: node.id)
            add(stage.sockets, stage.frame, owner: node.id)
            for gate in composer.shortcutStages(at: node.id, gates: [:]) { add(gate.sockets, gate.frame, owner: gate.leg) }
        }
        return spots
    }

    /// Moves a place across the road, away from its middle, until the way on is
    /// clear of it: the road may bend at the stop. One in the very middle goes
    /// to the left.
    private static func stepAside(
        _ position: inout WorldPoint, from frame: WorldVista.Frame, _ road: WorldFacing, clearMM: Int,
        _ surface: WorldSurface, _ noise: WorldStreams
    ) {
        // The traveller's left, where +Z is ahead, is (tz, −tx).
        let (leftX, leftZ) = (Double(road.zE6) / 1_000_000, -Double(road.xE6) / 1_000_000)
        let u = Double(position.x - frame.position.x) * leftX + Double(position.z - frame.position.z) * leftZ
        let step = u < -1 ? -100.0 : 100.0
        for _ in 0..<40 {
            let column = surface.terrain.column(x: position.x, z: position.z, noise: noise)
            if WorldSurface.fromMiddle(column) >= Double(clearMM) { return }
            position.x += WorldMath.mm(step * leftX)
            position.z += WorldMath.mm(step * leftZ)
        }
    }

    /// What goes on each of §5's places; nothing on the traveller's and the pet's.
    private static func kind(of socket: String, at node: String) -> WorldThing.Kind? {
        switch socket {
        case "marker": return .trailStone
        case "npc": return node == "merchant" ? .pedlar : node == "campfire" ? .smith : .pilgrim
        case "boss_mark": return .boss
        case "monster_mark": return .monster
        case "yield_mark": return .yield
        case "pile_mark": return .pile
        default: return WorldThing.Kind(rawValue: socket)
        }
    }

    /// The thing a stop is known by from down the road.
    static let sign: [String: WorldThing.Kind] = [
        "waypoint": .trailStone, "campfire": .fire, "merchant": .stall, "treasure": .chest, "event": .cairn,
        "boss": .boss, "den": .monster, "gather": .yield,
    ]
}
