/// Describes any place on a region's road for the approved camera
/// (`WorldScene`). A region and a place always give the same scene: nothing
/// here reads a clock, a device or a random number of its own.
///
/// Make one for a region and keep it. A scene is cheap enough to ask for every
/// couple of metres of a walk; a tile is dearer and never changes, so ask for
/// each once.
public struct WorldSceneComposer: Sendable {
    public let region: WorldRegion
    let surface: WorldSurface
    let wayside: WorldWayside
    /// Where everything meets the ground, for what grows round it.
    private let feet: [WorldGrowth.Foot]

    public init(region: WorldRegion) throws {
        self.region = region
        let composer = try WorldComposer(region: region)
        surface = WorldSurface(region: region, terrain: composer.terrain)
        wayside = try WorldWayside(composer: composer, surface: surface)
        feet = (wayside.roadside + wayside.staged).map {
            let root = WorldThingSize.rootMM($0.kind, asset: $0.asset, radiusMM: $0.radiusMM, spreadMM: $0.spreadMM)
            return WorldGrowth.Foot(
                x: $0.position.x, z: $0.position.z, radiusMM: root,
                shadeMM: WorldThingSize.shades($0.kind) ? $0.spreadMM - root + WorldGrowth.duskMM : 0)
        }
    }

    /// The scene `sMM` along a leg.
    ///
    /// - Parameters:
    ///   - day: civil days since 1 January 1970 in the player's calendar (§4.6).
    ///   - hour: the player's local hour, 0 to 23.
    ///   - stops: what the player has done at each stop. One not named is untouched.
    ///   - gates: which short cuts are open. One not named is locked.
    ///   - onward: the leg the traveller has chosen at the fork ahead.
    public func scene(
        leg id: String, sMM: Int, day: Int, hour: Int, stops: [WorldNodeState] = [], gates: [String: WorldGate] = [:],
        onward: String? = nil, viewport: WorldViewport = .approved
    ) throws(WorldComposeError) -> WorldScene {
        let leg = try find(id, sMM: sMM)
        let camera = try self.camera(leg: id, sMM: sMM, onward: onward)
        let view = WorldView(camera, viewport)
        let noise = surface.noise
        let weather = region.weather(onDay: day)
        let light = WorldLighting.of(rig: WorldLight.rig(atHour: hour, weather: weather), weather: weather)
        let lands = surface.terrain.legs[leg.ordinal].lands(atS: sMM)
        let traveller = standing(on: leg, sMM: sMM, uMM: 0, aheadMM: 0, noise)
        // 0 to 359 is never empty, so the draw cannot throw.
        let wind = try! WorldStreams(region: region).draw("scene_wind", 0, 359, day)
        return WorldScene(
            region: region.id, leg: id, sMM: sMM, biome: (lands.perMille < 500 ? lands.before : lands.after).id,
            traveller: traveller, pet: standing(on: leg, sMM: sMM, uMM: 350, aheadMM: -900, noise), camera: camera,
            tiles: tiles(in: view, around: traveller.position),
            things: things(
                in: view, traveller: traveller.position, leg: leg, sMM: sMM, onward: onward,
                stops: Dictionary(stops.map { ($0.node, $0) }, uniquingKeysWith: { $1 }), gates: gates),
            light: light,
            air: WorldAir.of(
                weather: weather, light: light, sky: WorldPalette.mixed(lands, \.sky), windToward: WorldFacing(degrees: wind)))
    }

    /// One tile of the ground. The same for good, wherever it is seen from.
    public func tile(_ id: WorldGroundTile.ID) -> WorldGroundTile { surface.tile(id, standing: feet) }

    /// Where the traveller stands `sMM` along a leg: on the drawn ground,
    /// facing down the road. Cheap enough for every frame of a walk.
    public func traveller(leg id: String, sMM: Int) throws(WorldComposeError) -> WorldStanding {
        standing(on: try find(id, sMM: sMM), sMM: sMM, uMM: 0, aheadMM: 0, surface.noise)
    }

    /// The ground as drawn, beside the road or on it.
    public func ground(x: Int, z: Int) -> WorldPoint {
        WorldPoint(x, surface.height(x: x, z: z, noise: surface.noise), z)
    }

    /// Where a traveller at a stop stands: the end of the road that leads to
    /// it, or the start of the first road, for the stop they set out from.
    public func arrival(at stop: String) -> (leg: String, sMM: Int)? {
        guard region.nodes.contains(where: { $0.id == stop }) else { return nil }
        if let leg = region.givingLeg(stop) { return (leg.id, leg.arcMM) }
        return region.outgoing(stop, kind: "road").first.map { ($0.id, 0) }
    }

    private func find(_ id: String, sMM: Int) throws(WorldComposeError) -> WorldRegion.Leg {
        guard let leg = region.legs.first(where: { $0.id == id }) else { throw .unknownLeg(id) }
        guard sMM >= 0, sMM <= leg.arcMM else { throw .offTheLeg(sMM: sMM, arcMM: leg.arcMM) }
        return leg
    }

    /// A place in the traveller's own frame: `uMM` to their left, `aheadMM` in front.
    private func standing(
        on leg: WorldRegion.Leg, sMM: Int, uMM: Int, aheadMM: Int, _ noise: WorldStreams
    ) -> WorldStanding {
        let (origin, left, along) = WorldRoad.frame(samples: leg.samples, arc: leg.arcTable, s: sMM)
        let (u, a) = (Double(uMM), Double(aheadMM))
        let x = WorldMath.mm(Double(origin.x) + u * left.0 + a * along.0)
        let z = WorldMath.mm(Double(origin.z) + u * left.2 + a * along.2)
        return WorldStanding(
            position: WorldPoint(x, surface.height(x: x, z: z, noise: noise), z),
            facing: WorldFacing(xE6: WorldMath.mm(along.0 * 1_000_000), zE6: WorldMath.mm(along.2 * 1_000_000)))
    }

    // MARK: Camera

    /// The approved framing (AD-025), measured from its picture: a traveller
    /// 1.8 metres tall is 97 points of an opening 609 high, their feet three fifths of the
    /// way down it, looked down on at 35 degrees. That shows the road from four
    /// metres behind them to twenty in front.
    private static let eyeBehindMM = 10_200.0
    private static let eyeUpMM = 8_250
    private static let aimUpMM = 1_100
    private static let fovMDeg = 40_000
    /// The camera looks along the road between these two places, not along the
    /// step underfoot, so it turns slowly and never jumps at a stop.
    private static let lookMM = 6_000
    /// The least height over the ground beneath the camera itself.
    private static let eyeClearMM = 3_000

    /// The camera for a place. Cheap enough for every frame of a walk.
    public func camera(leg id: String, sMM: Int, onward: String? = nil) throws(WorldComposeError) -> WorldCamera {
        let leg = try find(id, sMM: sMM)
        let here = place(on: leg, sMM: sMM, onward: onward)
        let behind = place(on: leg, sMM: sMM - Self.lookMM, onward: onward)
        let ahead = place(on: leg, sMM: sMM + Self.lookMM, onward: onward)
        // Twelve metres of a road that turns so gently never closes on itself.
        let (dx, dz) = (Double(ahead.x - behind.x), Double(ahead.z - behind.z))
        let length = (dx * dx + dz * dz).squareRoot()
        let x = WorldMath.mm(Double(here.x) - Self.eyeBehindMM * dx / length)
        let z = WorldMath.mm(Double(here.z) - Self.eyeBehindMM * dz / length)
        let ground = surface.height(x: x, z: z, noise: surface.noise)
        return WorldCamera(
            eye: WorldPoint(x, max(here.y + Self.eyeUpMM, ground + Self.eyeClearMM), z),
            aim: WorldPoint(here.x, here.y + Self.aimUpMM, here.z), verticalFOVMDeg: Self.fovMDeg)
    }

    /// The middle of the road, on over a stop to the next leg and straight on
    /// past either end of the region.
    private func place(on start: WorldRegion.Leg, sMM: Int, onward: String?) -> WorldPoint {
        var (leg, s) = (start, sMM)
        while s > leg.arcMM {
            let roads = region.outgoing(leg.to)
            guard let next = roads.first(where: { $0.id == onward }) ?? roads.first(where: { $0.kind == "road" })
            else { break }
            (leg, s) = (next, s - leg.arcMM)
        }
        while s < 0, let before = region.givingLeg(leg.from) { (leg, s) = (before, s + before.arcMM) }
        return WorldComposer.frame(on: leg, sMM: s).position
    }

    // MARK: Ground in view

    /// As far as there is anything to draw. From this camera even a road that
    /// falls one in ten meets the top of the picture before it.
    static let farMM = 60_000.0

    private func tiles(in view: WorldView, around traveller: WorldPoint) -> [WorldGroundTile.ID] {
        let side = WorldGroundTile.sideMM
        let reach = Int(Self.farMM) + side
        func range(_ middle: Int) -> ClosedRange<Int> {
            WorldMath.floorDiv(middle - reach, side)...WorldMath.floorDiv(middle + reach, side)
        }
        // The camera looks down, so on level ground the picture ends thirty metres
        // off, and two tiles in three beyond that would be drawn and never seen.
        let noise = surface.noise
        var heights: [SIMD2<Int>: WorldPoint] = [:]
        func ground(_ x: Int, _ z: Int) -> WorldPoint {
            if let known = heights[SIMD2(x, z)] { return known }
            let point = WorldPoint(x, WorldMath.mm(surface.corner(x: x, z: z, noise: noise).heightMM), z)
            heights[SIMD2(x, z)] = point
            return point
        }
        func isBelowTheTop(_ x: Int, _ z: Int) -> Bool {
            (0..<9).contains { view.isBelowTheTop(ground(x * side + $0 % 3 * side / 2, z * side + $0 / 3 * side / 2)) }
        }
        var found: [(id: WorldGroundTile.ID, distance: Double)] = []
        for z in range(view.eye.z) {
            for x in range(view.eye.x) {
                let (middleX, middleZ) = (x * side + side / 2, z * side + side / 2)
                // From its middle to a corner, and a metre to walk before the next scene.
                let toCorner = Double(side) * 0.7072 + 1_000
                guard view.seesGround(x: middleX, z: middleZ, reachMM: toCorner, nearY: traveller.y), isBelowTheTop(x, z)
                else { continue }
                found.append((.init(x: x, z: z), WorldMath.squaredLength(middleX - traveller.x, middleZ - traveller.z)))
            }
        }
        return Self.nearestFirst(found.map { ($0.id, $0.distance) })
    }

    /// Of two equally near, the one found first.
    private static func nearestFirst<Found>(_ found: [(Found, distance: Double)]) -> [Found] {
        found.enumerated().sorted { ($0.element.distance, $0.offset) < ($1.element.distance, $1.offset) }.map { $0.element.0 }
    }

    // MARK: Things in view

    // swiftlint:disable:next function_parameter_count
    private func things(
        in view: WorldView, traveller: WorldPoint, leg: WorldRegion.Leg, sMM: Int, onward: String?,
        stops: [String: WorldNodeState], gates: [String: WorldGate]
    ) -> [WorldThing] {
        // What must stay in sight: the traveller, and the road they step on to next.
        let body = [(0, 200), (0, 1_000), (0, 1_750), (350, 1_300), (-350, 1_300)].map { across, up in
            WorldPoint(
                traveller.x + WorldMath.mm(Double(across) * view.right.x), traveller.y + up,
                traveller.z + WorldMath.mm(Double(across) * view.right.z))
        }
        let road = stride(from: 2_000, through: 12_000, by: 2_000).map { place(on: leg, sMM: sMM + $0, onward: onward) }
        let eye = (Double(view.eye.x), Double(view.eye.y), Double(view.eye.z))
        let next = landmark(ahead: sMM, on: leg)

        var seen: [(WorldThing, distance: Double)] = []
        for spot in wayside.roadside + wayside.staged {
            let foot = spot.position
            // A little more than fits, so nothing is missing before the next scene.
            let reach = Double(max(spot.spreadMM, spot.heightMM / 2)) + 2_000
            let stop = spot.node.flatMap { stops[$0] }
            guard Self.isThere(spot.kind, stop),
                view.sees(WorldPoint(foot.x, foot.y + spot.heightMM / 2, foot.z), reachMM: reach)
            else { continue }
            let cylinder = (x: foot.x, z: foot.z, radius: spot.spreadMM, ground: foot.y, height: spot.heightMM)
            // A boss stands in the road on purpose, so only what grew by it
            // gives way to the road behind.
            let kept = spot.node == nil ? body + road : body
            let state: WorldThing.State? = switch spot.kind {
            case .chest: stop?.state == "spent" ? .open : .shut
            // A gate's id is its leg's, then its place.
            case .gate: gates[String(spot.id.prefix { $0 != "/" })] == .open ? .open : .locked
            default: nil
            }
            let thing = WorldThing(
                id: spot.id, kind: spot.kind, asset: spot.asset, position: foot, facing: spot.facing,
                radiusMM: spot.radiusMM, spreadMM: spot.spreadMM, heightMM: spot.heightMM, isLandmark: spot.id == next,
                veils: kept.contains { WorldComposer.hides(cylinder, from: eye, to: $0) }, state: state)
            seen.append((thing, distance: WorldMath.squaredLength(foot.x - traveller.x, foot.z - traveller.z)))
        }
        return Self.nearestFirst(seen)
    }

    /// Whether a thing is there at all just now: not a pile nobody dropped, a
    /// smith with nothing to offer, or a monster already beaten.
    private static func isThere(_ kind: WorldThing.Kind, _ stop: WorldNodeState?) -> Bool {
        switch kind {
        case .smith, .anvil: stop?.upgradeOffered == true
        case .pile: stop?.pile == true
        case .boss, .sentry, .monster: stop?.state != "spent"
        default: true
        }
    }

    /// The next landmark along this leg, or else whatever marks the stop at its end.
    private func landmark(ahead sMM: Int, on leg: WorldRegion.Leg) -> String? {
        var next: (id: String, sMM: Int)?
        for spot in wayside.roadside {
            guard let passed = spot.landmark, passed.leg == leg.ordinal, passed.sMM >= sMM + 4_000 else { continue }
            if passed.sMM < next?.sMM ?? .max { next = (spot.id, passed.sMM) }
        }
        if let next { return next.id }
        let sign = WorldWayside.sign[region.node(leg.to).kind]
        return wayside.staged.first { $0.node == leg.to && $0.kind == sign }?.id
    }
}

// MARK: - What a camera sees

/// A camera and the shape of its picture, ready to answer for a point.
struct WorldView {
    let eye: WorldPoint
    /// Unit vectors: into the picture, across it to the right, and up it.
    let into: (x: Double, y: Double, z: Double)
    let right: (x: Double, z: Double)
    let up: (x: Double, y: Double, z: Double)
    /// Half the picture's height and width, one metre in front of the camera.
    private let halfHeight: Double
    private let halfWidth: Double

    init(_ camera: WorldCamera, _ viewport: WorldViewport) {
        eye = camera.eye
        let dx = Double(camera.aim.x - camera.eye.x)
        let dy = Double(camera.aim.y - camera.eye.y)
        let dz = Double(camera.aim.z - camera.eye.z)
        let length = (dx * dx + dy * dy + dz * dz).squareRoot()
        let level = (dx * dx + dz * dz).squareRoot()
        into = (dx / length, dy / length, dz / length)
        // Facing +Z, left is +X.
        right = (-dz / level, dx / level)
        up = (-right.z * into.y, right.z * into.x - right.x * into.z, right.x * into.y)
        halfHeight = camera.halfHeight
        halfWidth = camera.halfHeight * Double(viewport.width) / Double(max(1, viewport.height))
    }

    /// Across, up and into the picture, in millimetres.
    func inView(_ point: WorldPoint) -> (x: Double, y: Double, depth: Double) {
        let (dx, dy, dz) = (Double(point.x - eye.x), Double(point.y - eye.y), Double(point.z - eye.z))
        return (
            dx * right.x + dz * right.z, dx * up.x + dy * up.y + dz * up.z, dx * into.x + dy * into.y + dz * into.z)
    }

    /// Whether any of a ball around a point is in the picture.
    func sees(_ point: WorldPoint, reachMM: Double) -> Bool {
        let (x, y, depth) = inView(point)
        guard depth > -reachMM, depth < WorldSceneComposer.farMM + reachMM else { return false }
        // The ball reaches past a slanted edge by a little more than its radius.
        let ahead = max(0, depth)
        return abs(x) <= ahead * halfWidth + reachMM * (1 + halfWidth)
            && abs(y) <= ahead * halfHeight + reachMM * (1 + halfHeight)
    }

    /// Whether a point of the ground is lower than the top edge of the picture,
    /// or so little above it that a hollow beside it, or another metre of the
    /// walk, may bring some ground in.
    func isBelowTheTop(_ point: WorldPoint) -> Bool {
        let (_, y, depth) = inView(point)
        return y <= max(0, depth) * halfHeight + 1_200
    }

    /// Whether any of the ground within reach of a point may be in the
    /// picture, whatever hill or hollow it lies in.
    func seesGround(x: Int, z: Int, reachMM: Double, nearY: Int) -> Bool {
        let (dx, dz) = (Double(x - eye.x), Double(z - eye.z))
        let level = (into.x * into.x + into.z * into.z).squareRoot()
        let ahead = (dx * into.x + dz * into.z) / level
        guard ahead > 2_000 - reachMM, ahead < WorldSceneComposer.farMM + reachMM else { return false }
        // The ground in a hollow three metres deep is that much further off.
        let drop = Double(eye.y - nearY) + 3_000
        let depth = max(0, ahead) * level - drop * into.y
        return abs(dx * right.x + dz * right.z) <= depth * halfWidth + reachMM
    }
}

extension WorldCamera {
    /// Half the picture's height, one metre in front of the camera: the
    /// tangent of half the angle, which is a whole number of degrees.
    var halfHeight: Double {
        let half = verticalFOVMDeg / 2_000
        return Double(WorldRegistry.sinE9(half)) / Double(WorldRegistry.cosE9(half))
    }

    /// Where a point falls in a picture of this size, in points from its top
    /// left corner, and how far off it is. Nil for a point behind the camera.
    public func project(_ point: WorldPoint, in viewport: WorldViewport) -> (x: Double, y: Double, depthMM: Double)? {
        let (x, y, depth) = WorldView(self, viewport).inView(point)
        guard depth > 0 else { return nil }
        let scale = Double(viewport.height) / 2 / halfHeight / depth
        return (Double(viewport.width) / 2 + x * scale, Double(viewport.height) / 2 - y * scale, depth)
    }
}
