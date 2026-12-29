import Foundation
import IronroadCore

/// A scene's light and air as the renderer's own numbers.
struct VistaLook: Sendable, Equatable {
    /// The way the key light travels.
    let keyDirection: SIMD3<Float>
    let keyColour: WorldTint
    let keyLux: Float
    /// Under heavy cloud nothing throws a shadow worth its cost.
    let castsShadows: Bool
    /// The whole sky's light: from overhead, from the edge of the world, and
    /// what comes back up off the ground.
    let zenith: WorldTint
    let horizon: WorldTint
    let bounce: WorldTint
    /// Each step doubles the sky's light; 0 is a clear midday's.
    let skyExponent: Float
    let haze: Haze

    /// Laid out as the shaders read it: groups of four numbers.
    struct Haze: Sendable, Equatable {
        /// Linear red, green and blue, and how much it hides at its thickest.
        var colour: SIMD4<Float>
        /// Where it begins and where it is thickest, in metres from the camera;
        /// how wet the ground is, 0 to 1; and nothing.
        var reach: SIMD4<Float>
        /// The way the wind blows, level, along x and z; its speed in metres a
        /// second; and nothing.
        var wind: SIMD4<Float>
        /// The way to the sun, and how strongly it edges things: 0 for not at
        /// all, as by night, under cloud and in rain.
        var sun: SIMD4<Float>
    }

    /// A clear midday sun as the tone curve expects it. Real sunlight is thirty
    /// times this; the camera here has no exposure of its own to bring it down.
    static let middayLux: Float = 3_200
    private static let middaySkyPerMille: Float = 500
    /// Every land's soil and growth, roughly: what light picks up off the ground.
    private static let earth = WorldTint(92, 88, 62)
    /// How far the edge of the world on the sun's side is turned to the sun's
    /// own colour, 0 to 1. It warms what faces the sun even in the shade.
    static let warmSide: Float = 0.75
    /// The bright edge of leaves and stones towards a clear sun; 0 is none.
    /// `vista_finish` adds it, and it costs a few sums for each pixel.
    static let edgeLight: Float = 0.80

    init(light: WorldLighting, air: WorldAir) {
        keyDirection = SIMD3(Float(light.toward.x), Float(light.toward.y), Float(light.toward.z)) / 1_000_000
        keyColour = light.key
        keyLux = Self.middayLux * Float(light.keyPerMille) / 1000
        castsShadows = light.shadowPerMille >= 200
        zenith = light.sky
        horizon = air.haze
        bounce = air.haze.mixed(with: Self.earth, perMille: 700)
        skyExponent = log2(max(Float(light.skyPerMille), 1) / Self.middaySkyPerMille)
        let colour = air.haze.linear
        haze = Haze(
            colour: SIMD4(colour.x, colour.y, colour.z, Float(air.hazePerMille) / 1000),
            reach: SIMD4(
                Float(air.hazeFromMM) / 1000, Float(max(air.hazeToMM, air.hazeFromMM + 1)) / 1000,
                Float(air.rainPerMille) / 1000, 0),
            wind: SIMD4(
                Float(air.windToward.xE6) / 1_000_000, Float(air.windToward.zE6) / 1_000_000,
                Float(air.windMMPerSecond) / 1000, 0),
            sun: SIMD4(
                -keyDirection, castsShadows && light.rig != "night" && air.rainPerMille == 0
                    ? Self.edgeLight * min(1, Float(light.keyPerMille) / 1000) : 0))
    }

    /// The sky's colour along a unit vector: overhead, at the edge of the world,
    /// where it is warm on the sun's side, or underfoot.
    func sky(toward way: SIMD3<Float>) -> WorldTint {
        let level = SIMD2(-keyDirection.x, -keyDirection.z)
        let length = max((level * level).sum().squareRoot(), 0.001)
        let side = max(0, (SIMD2(way.x, way.z) * level).sum() / length)
        let warm = horizon.mixed(with: keyColour, perMille: Int((side * side * Self.warmSide * 1000).rounded()))
        return warm.mixed(with: way.y >= 0 ? zenith : bounce, perMille: Int((min(1, abs(way.y)) * 1000).rounded()))
    }
}

// MARK: - What to draw

/// What the view has drawn and what it should change to show the next scene.
/// Everything in the world is fixed, so what is already there is never redrawn.
struct VistaChange<ID: Hashable & Sendable>: Sendable, Equatable {
    /// In the order wanted, nearest first.
    let add: [ID]
    let remove: Set<ID>

    var isNothing: Bool { add.isEmpty && remove.isEmpty }

    init(from drawn: Set<ID>, to wanted: [ID]) {
        add = wanted.filter { !drawn.contains($0) }
        remove = drawn.subtracting(wanted)
    }
}

/// How much a scene costs to draw, counted before a phone ever sees it. The
/// real test is `qa-live-render-budget`, on a phone, warm.
struct VistaCost: Sendable, Equatable {
    var triangles = 0
    /// Separate things the processor hands to the graphics chip, each frame.
    var draws = 0
    var meshBytes = 0

    /// What one scene may come to with every tile and thing in view at once,
    /// which the camera never quite sees.
    static let limit = VistaCost(triangles: 180_000, draws: 260, meshBytes: 24_000_000)

    func fits(_ limit: VistaCost) -> Bool {
        triangles <= limit.triangles && draws <= limit.draws && meshBytes <= limit.meshBytes
    }

    /// A tile is one mesh of land and at most one of water. Growth is one draw
    /// for each of its models, however many of it there are; a thing is its own.
    /// With a `load`, what has no model yet counts as the stand-in for it.
    static func of(
        things: [WorldThing], tiles: [WorldGroundTile], register: VistaMeshRegister, load: VistaLoad? = nil
    ) -> VistaCost {
        var cost = VistaCost()
        let (corner, index) = (MemoryLayout<VistaMeshData.Vertex>.stride, MemoryLayout<UInt32>.stride)
        func add(_ mesh: VistaMeshData) {
            cost.triangles += mesh.triangles
            cost.draws += 1
            cost.meshBytes += mesh.vertices.count * corner + mesh.indices.count * index
        }
        for tile in tiles {
            add(.ground(tile))
            if let water = VistaMeshData.water(tile) { add(water) }
        }
        let block = VistaMeshData.block(halfWidth: 1, height: 1, colour: WorldTint(0, 0, 0)).triangles
        for thing in things {
            let asset = register.asset(for: thing)
            let entry = register.entry(for: asset)
            cost.triangles += entry?.triangles ?? load?.triangles(for: asset, plain: block) ?? block
            cost.draws += entry?.materials ?? 1
        }
        let growth = Dictionary(grouping: tiles.flatMap(\.scatter), by: \.asset)
        for (asset, places) in growth {
            let entry = register.entry(for: asset)
            cost.triangles += (entry?.triangles ?? load?.triangles(for: asset, plain: block) ?? block) * places.count
            cost.draws += entry?.materials ?? 1
            cost.meshBytes += places.count * MemoryLayout<SIMD16<Float>>.stride
        }
        return cost
    }
}

/// How heavy to make the stand-in for a model nobody has made yet, so that a
/// phone can be tried with the art it will one day carry. Players never see it.
struct VistaLoad: Sendable, Equatable {
    /// 0 is a plain block, 1 the most triangles a model of the kind may have.
    let share: Double

    func triangles(for asset: String, plain: Int) -> Int {
        guard let most = VistaMeshRegister.triangleLimit(asset: asset), most > plain else { return plain }
        return plain + Int((Double(most - plain) * share).rounded(.down))
    }

    /// As much as a scene may have in all, or every model at its own limit if
    /// that is less. `plain` and `full` are the scene with blocks and with those.
    static func filling(plain: VistaCost, full: VistaCost, limit: VistaCost = .limit) -> VistaLoad {
        guard full.triangles > plain.triangles else { return VistaLoad(share: 1) }
        let part = Double(limit.triangles - plain.triangles) / Double(full.triangles - plain.triangles)
        return VistaLoad(share: min(1, max(0, part)))
    }
}
