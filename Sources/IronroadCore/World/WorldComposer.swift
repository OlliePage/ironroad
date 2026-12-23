/// The world composer (world contract §6): from a region and a place on its
/// road, the scene to draw there. The props are placed once, when the composer
/// is made; `compose` only chooses among them, so walking down a road never
/// moves anything in it.
///
/// A port of `tools/world/ironroad_world/composer.py`, and its scenes must
/// match that reference byte for byte (W-DET-02): the six golden scenes under
/// `assets/world/vistas/1.0.0/` and the wider sweep in
/// `assets/world/parity/1.0.0/` are the proof.
public struct WorldComposer: Sendable {
    public let region: WorldRegion
    /// The height and water of the ground anywhere in the region.
    public let terrain: WorldTerrain
    /// The region's props by leg, in placement order.
    let props: [[WorldVista.Prop]]
    var bands = WorldRegistry.bands

    private static let aheadMM = 60_000
    private static let behindMM = 12_000
    private static let framingMM = 15_000

    public init(region: WorldRegion) throws {
        self.region = region
        terrain = try WorldTerrain(region: region)
        props = try WorldPlacement(region: region, terrain: terrain).props()
    }

    /// The scene `sMM` along a leg. `WorldRegion.weather(onDay:)` gives the
    /// weather and `WorldLight.rig(atHour:weather:)` the light. A gate the
    /// caller does not mention is locked.
    public func compose(
        leg id: String, sMM: Int, weather: String, light: String,
        nodeState: WorldNodeState? = nil, gates: [String: WorldGate] = [:]
    ) throws(WorldComposeError) -> WorldVista {
        guard let leg = region.legs.first(where: { $0.id == id }) else { throw .unknownLeg(id) }
        guard sMM >= 0, sMM <= leg.arcMM else { throw .offTheLeg(sMM: sMM, arcMM: leg.arcMM) }
        guard let clearMM = WorldRegistry.weatherVisibilityMM[weather] else { throw .unknownWeather(weather) }
        guard WorldRegistry.lightRigs.contains(light) else { throw .unknownLight(light) }
        // Mist lies thicker at dawn (§2.5).
        let visibilityMM = weather == "mist" && light == "dawn" ? 60_000 : clearMM

        let path = path(from: leg, sMM: sMM, aheadMM: Self.aheadMM)
        // The far band can show further than the road is drawn.
        let farPath = visibilityMM > Self.aheadMM ? self.path(from: leg, sMM: sMM, aheadMM: visibilityMM) : path
        let road = road(along: path)
        let roadToFrame = road.filter { $0.distanceMM > 0 && $0.distanceMM <= Self.framingMM }
        let shown = Self.withinBudget(propsInView(along: farPath, visibilityMM: visibilityMM), bands: bands)
        let node = path.nearestNode(aheadMM: Self.aheadMM, behindMM: Self.behindMM)

        return WorldVista(
            contract: region.contract, generator: region.generator, region: region.id, leg: leg.id, sMM: sMM,
            weather: weather, light: light, nodeState: nodeState, gates: gates,
            road: road.map(\.point), focal: focal(on: leg, sMM: sMM),
            framing: Self.framing(
                shown, from: Self.camera(on: leg, sMM: sMM), keepingInView: roadToFrame.map(\.point.frame.position)),
            props: shown.map(\.prop), stage: node.map(stage),
            shortcutStages: node.map { shortcutStages(at: $0, gates: gates) } ?? [],
            terrain: ground(along: path), visibilityMM: visibilityMM)
    }

    // MARK: The continuation path (§6)

    /// A run of road the traveller can see along: `nearMM` away at `startS`,
    /// going on up the leg if it lies ahead and down it if it lies behind.
    private struct Run {
        let leg: WorldRegion.Leg
        let isApron: Bool
        let startS: Int
        let nearMM: Int
        let farMM: Int
    }

    private struct Path {
        var ahead: [Run] = []
        var behind: [Run] = []
        /// The nodes passed on the way, and how far off each is.
        var nodesAhead: [(id: String, distanceMM: Int)] = []
        var nodesBehind: [(id: String, distanceMM: Int)] = []

        /// How far along the path a place on a leg is, negative if behind; nil
        /// if the path does not reach it. After a rejoin a leg lies on both
        /// branches, and the first counts.
        func distance(to s: Int, on leg: WorldRegion.Leg) -> Int? {
            for run in ahead where !run.isApron && run.leg.ordinal == leg.ordinal {
                if s >= run.startS, s <= run.startS + run.farMM - run.nearMM { return run.nearMM + s - run.startS }
            }
            for run in behind where !run.isApron && run.leg.ordinal == leg.ordinal {
                if s <= run.startS, s >= run.startS - run.farMM + run.nearMM { return -(run.nearMM + run.startS - s) }
            }
            return nil
        }

        /// The legs it touches, in order.
        var legs: [WorldRegion.Leg] {
            var seen: [Int: WorldRegion.Leg] = [:]
            for run in ahead + behind where !run.isApron { seen[run.leg.ordinal] = run.leg }
            return seen.values.sorted { $0.ordinal < $1.ordinal }
        }

        /// The nearest node in reach; of two equally near, the one ahead.
        func nearestNode(aheadMM: Int, behindMM: Int) -> String? {
            let inReach = nodesAhead.filter { $0.distanceMM <= aheadMM } + nodesBehind.filter { $0.distanceMM <= behindMM }
            return inReach.min { $0.distanceMM < $1.distanceMM }?.id
        }
    }

    private func path(from leg: WorldRegion.Leg, sMM: Int, aheadMM: Int) -> Path {
        var path = Path()

        /// Both ways at a fork, the lower-numbered leg first.
        func walk(_ leg: WorldRegion.Leg, from s: Int, nearMM: Int) {
            let farMM = nearMM + leg.arcMM - s
            path.ahead.append(Run(leg: leg, isApron: false, startS: s, nearMM: nearMM, farMM: farMM))
            path.nodesAhead.append((leg.to, farMM))
            guard farMM < aheadMM else { return }
            let onward = region.outgoing(leg.to, kind: "road")
            for next in onward { walk(next, from: 0, nearMM: farMM) }
            // Only the boss has no road onward.
            if onward.isEmpty {
                path.ahead.append(Run(
                    leg: leg, isApron: true, startS: leg.arcMM, nearMM: farMM, farMM: min(farMM + WorldRoad.apronMM, aheadMM)))
            }
        }
        walk(leg, from: sMM, nearMM: 0)

        var (leg, s, nearMM) = (leg, sMM, 0)
        while nearMM < Self.behindMM {
            let farMM = min(nearMM + s, Self.behindMM)
            path.behind.append(Run(leg: leg, isApron: false, startS: s, nearMM: nearMM, farMM: farMM))
            guard farMM == nearMM + s else { break }
            path.nodesBehind.append((leg.from, farMM))
            guard let before = region.givingLeg(leg.from) else {
                path.behind.append(Run(leg: leg, isApron: true, startS: 0, nearMM: farMM, farMM: Self.behindMM))
                break
            }
            (leg, s, nearMM) = (before, before.arcMM, farMM)
        }
        return path
    }

    /// The road frame at `s`, straight on along an apron past either end.
    private static func frame(on leg: WorldRegion.Leg, sMM: Int) -> WorldVista.Frame {
        let end = min(max(sMM, 0), leg.arcMM)
        let (origin, _, along) = WorldRoad.frame(samples: leg.samples, arc: leg.arcTable, s: end)
        let past = Double(sMM - end)
        return WorldVista.Frame(
            position: WorldPoint(
                WorldMath.mm(Double(origin.x) + past * along.0), origin.y, WorldMath.mm(Double(origin.z) + past * along.2)),
            tangentXE6: WorldMath.mm(along.0 * 1_000_000), tangentZE6: WorldMath.mm(along.2 * 1_000_000))
    }

    // MARK: Road and ground (§6.1, §6.3)

    private func road(along path: Path) -> [(point: WorldVista.RoadPoint, distanceMM: Int)] {
        stride(from: -Self.behindMM, through: Self.aheadMM, by: 2_000).flatMap { distance in
            // A run begins where the last one ended, so only the first, where
            // the traveller stands, has its near end to itself.
            let here = distance < 0
                ? path.behind.filter { -distance > $0.nearMM && -distance <= $0.farMM }
                : path.ahead.enumerated().filter { ($0 == 0 || distance > $1.nearMM) && distance <= $1.farMM }.map(\.element)
            // Past a fork, the lower-numbered branch first.
            return here.enumerated().sorted { ($0.1.leg.ordinal, $0.0) < ($1.1.leg.ordinal, $1.0) }.map { _, run in
                let s = run.startS + (distance < 0 ? distance + run.nearMM : distance - run.nearMM)
                return (WorldVista.RoadPoint(leg: run.leg.id, sMM: s, frame: Self.frame(on: run.leg, sMM: s)), distance)
            }
        }
    }

    private func ground(along path: Path) -> [WorldVista.TerrainStretch] {
        path.legs.flatMap { leg in
            (0..<WorldPlacement.stretchCount(leg)).compactMap { j -> (stretch: WorldVista.TerrainStretch, distanceMM: Int)? in
                let start = WorldPlacement.stretchMM * j
                // A short last stretch may have no midpoint, and then no entry.
                let middle = start + WorldPlacement.stretchMM / 2
                guard let distance = path.distance(to: middle, on: leg), distance >= -Self.behindMM, distance <= Self.aheadMM
                else { return nil }
                return (.init(leg: leg.id, fromSMM: start, ground: terrain.legs[leg.ordinal].numbers(atS: middle)), distance)
            }
        }
        .enumerated().sorted { ($0.1.distanceMM, $0.0) < ($1.1.distanceMM, $1.0) }.map(\.element.stretch)
    }

    // MARK: Props (§6.1, §6.5)

    private func propsInView(along path: Path, visibilityMM: Int) -> [(prop: WorldVista.Prop, distanceMM: Int)] {
        let windows = ["near": 15_000, "mid": 60_000, "far": visibilityMM]
        return path.legs.flatMap { leg in
            props[leg.ordinal].compactMap { prop in
                guard let distance = path.distance(to: prop.sMM, on: leg),
                      distance >= -Self.behindMM, distance <= windows[prop.band]!
                else { return nil }
                return (prop, distance)
            }
        }
    }

    /// W-COMP-05: each band keeps only so many of its table rows, and lets the
    /// furthest go first; of two equally far, the one placed later.
    static func withinBudget(
        _ shown: [(prop: WorldVista.Prop, distanceMM: Int)], bands: [WorldBand]
    ) -> [(prop: WorldVista.Prop, distanceMM: Int)] {
        var dropped: Set<Int> = []
        for band in bands {
            let rows = shown.indices.filter { shown[$0].prop.kind == .row && shown[$0].prop.band == band.id }
            let nearestFirst = rows.sorted { (shown[$0].distanceMM, $0) < (shown[$1].distanceMM, $1) }
            dropped.formUnion(nearestFirst.dropFirst(band.rowBudget))
        }
        return shown.indices.filter { !dropped.contains($0) }.map { shown[$0] }
    }

    /// The first station at least 20 m on, or else the stage at the leg's end:
    /// no station on a later leg can be nearer than that stage.
    private func focal(on leg: WorldRegion.Leg, sMM: Int) -> WorldVista.Focal {
        let station = props[leg.ordinal].first { $0.kind == .station && $0.sMM >= sMM + 20_000 }
        return station.map(WorldVista.Focal.station) ?? .stage(node: leg.to)
    }

    // MARK: Framing (§6.1, W-COMP-01)

    /// On each side, the nearest tree or rock by the road that hides none of it.
    static func framing(
        _ shown: [(prop: WorldVista.Prop, distanceMM: Int)], from camera: (Double, Double, Double),
        keepingInView road: [WorldPoint]
    ) -> WorldVista.Framing {
        func nearest(where side: (WorldVista.Prop) -> Bool) -> Int? {
            shown.indices
                .filter { index in
                    let (prop, distance) = shown[index]
                    return side(prop) && (prop.kind == .slot || prop.kind == .row) && prop.band == "near"
                        && (prop.propClass == "tree" || prop.propClass == "rock") && distance > 0 && distance <= framingMM
                }
                .sorted { (shown[$0].distanceMM, $0) < (shown[$1].distanceMM, $1) }
                .first { index in
                    let prop = shown[index].prop
                    let cylinder = (prop.position.x, prop.position.z, prop.footprintMM, prop.position.y, prop.heightMM)
                    return !road.contains { hides(cylinder, from: camera, to: $0) }
                }
        }
        return WorldVista.Framing(left: nearest { $0.uMM > 0 }, right: nearest { $0.uMM <= 0 })
    }

    /// Whether an upright cylinder stands between the camera and a point.
    static func hides(
        _ prop: (x: Int, z: Int, radius: Int, ground: Int, height: Int), from camera: (Double, Double, Double),
        to point: WorldPoint
    ) -> Bool {
        let (dx, dz) = (Double(point.x) - camera.0, Double(point.z) - camera.2)
        let (fx, fz) = (camera.0 - Double(prop.x), camera.2 - Double(prop.z))
        let a = dx * dx + dz * dz
        let b = 2.0 * (fx * dx + fz * dz)
        let c = fx * fx + fz * fz - Double(prop.radius) * Double(prop.radius)
        // How much of the line, from 0 at the camera to 1 at the point, is
        // inside the cylinder seen from above.
        var (enters, leaves) = (0.0, 1.0)
        if a == 0 {
            if c > 0 { return false }
        } else {
            let discriminant = b * b - 4.0 * a * c
            if discriminant < 0 { return false }
            let root = discriminant.squareRoot()
            enters = max(0.0, (-b - root) / (2.0 * a))
            leaves = min(1.0, (-b + root) / (2.0 * a))
            if enters > leaves { return false }
        }
        let rise = Double(point.y) - camera.1
        let (y0, y1) = (camera.1 + rise * enters, camera.1 + rise * leaves)
        return max(y0, y1) >= Double(prop.ground) && min(y0, y1) <= Double(prop.ground + prop.height)
    }

    /// §1.4: five metres behind the traveller and three and a half up.
    static func camera(on leg: WorldRegion.Leg, sMM: Int) -> (Double, Double, Double) {
        let (origin, _, along) = WorldRoad.frame(samples: leg.samples, arc: leg.arcTable, s: sMM)
        return (Double(origin.x) - 5000.0 * along.0, Double(origin.y) + 3500.0, Double(origin.z) - 5000.0 * along.2)
    }

    // MARK: Stages (§5)

    private func stage(at id: String) -> WorldVista.Stage {
        let node = region.node(id)
        // The entrance has no road into it, so it takes the start of the road out.
        let (leg, s) = region.givingLeg(id).map { ($0, $0.arcMM) } ?? (region.outgoing(id, kind: "road")[0], 0)
        return WorldVista.Stage(
            node: id, kind: node.kind, frame: Self.frame(on: leg, sMM: s),
            sockets: Self.sockets(of: ["all", WorldRegistry.nodeStages[node.kind]!], on: leg, sMM: s))
    }

    private func shortcutStages(at node: String, gates: [String: WorldGate]) -> [WorldVista.ShortcutStage] {
        region.outgoing(node, kind: "shortcut").map { leg in
            WorldVista.ShortcutStage(
                leg: leg.id, gate: gates[leg.id] ?? .locked, frame: Self.frame(on: leg, sMM: 0),
                // It stands beside the node's own stage, which has the places
                // every stage shares.
                sockets: Self.sockets(of: ["stage_shortcut"], on: leg, sMM: 0))
        }
    }

    private static func sockets(of stages: [String], on leg: WorldRegion.Leg, sMM: Int) -> [String: WorldVista.Socket] {
        let (origin, left, along) = WorldRoad.frame(samples: leg.samples, arc: leg.arcTable, s: sMM)
        var sockets: [String: WorldVista.Socket] = [:]
        for socket in WorldRegistry.stageSockets where stages.contains(socket.stage) {
            let (x, z) = (Double(socket.xMM), Double(socket.zMM))
            sockets[socket.socket] = WorldVista.Socket(
                position: WorldPoint(
                    WorldMath.mm(Double(origin.x) + x * left.0 + z * along.0), origin.y + socket.yMM,
                    WorldMath.mm(Double(origin.z) + x * left.2 + z * along.2)),
                yawMDeg: socket.yawDeg * 1000)
        }
        return sockets
    }
}

public enum WorldComposeError: Error, Equatable, Sendable {
    case unknownLeg(String)
    case offTheLeg(sMM: Int, arcMM: Int)
    case unknownWeather(String)
    case unknownLight(String)
}
