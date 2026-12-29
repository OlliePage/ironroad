import Foundation
import IronroadCore

// What moves in a scene that is otherwise still: things seen through as the
// camera passes them, wind, sparks, firelight and rain. All of it is worked out
// from the scene and the seconds since the view opened. It has no random
// numbers of the world's or of a fight's, and nothing reads it back.

/// What stands between the camera and what must be seen.
///
/// The scene says so too, for the place it was made for. This answers for every
/// frame between, by the same rule.
enum VistaSight {
    /// Enough of a thing is left to know it is there.
    static let seenThrough: Float = 0.3
    /// This near to a thing the camera is as good as inside it.
    static let nearest: Float = 0.4

    /// The traveller from the feet to above the head and across the shoulders,
    /// `right` being level and to the picture's right.
    static func body(at foot: SIMD3<Float>, right: SIMD3<Float>) -> [SIMD3<Float>] {
        let points: [(across: Float, up: Float)] = [(0, 0.2), (0, 1), (0, 1.75), (0.35, 1.3), (-0.35, 1.3)]
        return points.map { foot + right * $0.across + SIMD3<Float>(0, $0.up, 0) }
    }

    /// 1 for a thing in nobody's way, less for one that is to be seen through.
    static func opacity(
        of thing: WorldThing, from eye: SIMD3<Float>, body: [SIMD3<Float>], road: [SIMD3<Float>]
    ) -> Float {
        let foot = thing.position.metres
        let (radius, height) = (Float(thing.spreadMM) / 1000, Float(thing.heightMM) / 1000)
        let (dx, dz) = (eye.x - foot.x, eye.z - foot.z)
        let clear = radius + nearest
        if dx * dx + dz * dz < clear * clear, eye.y < foot.y + height + nearest { return 0 }
        // What belongs to a stop may stand in the road on purpose.
        let kept = thing.kind.growsByTheRoad ? body + road : body
        return kept.contains { hides(foot: foot, radius: radius, height: height, from: eye, to: $0) } ? seenThrough : 1
    }

    /// Whether an upright cylinder stands between two points.
    static func hides(
        foot: SIMD3<Float>, radius: Float, height: Float, from eye: SIMD3<Float>, to point: SIMD3<Float>
    ) -> Bool {
        let way = point - eye
        let (fx, fz) = (eye.x - foot.x, eye.z - foot.z)
        let a = way.x * way.x + way.z * way.z
        let b = 2 * (fx * way.x + fz * way.z)
        let c = fx * fx + fz * fz - radius * radius
        // How much of the line, from 0 at the camera to 1 at the point, is over
        // the ground the cylinder stands on.
        var (enters, leaves): (Float, Float) = (0, 1)
        if a == 0 {
            if c > 0 { return false }
        } else {
            let within = b * b - 4 * a * c
            guard within >= 0 else { return false }
            enters = max(0, (-b - within.squareRoot()) / (2 * a))
            leaves = min(1, (-b + within.squareRoot()) / (2 * a))
            guard enters <= leaves else { return false }
        }
        let (first, last) = (eye.y + way.y * enters, eye.y + way.y * leaves)
        return max(first, last) >= foot.y && min(first, last) <= foot.y + height
    }
}

extension WorldThing.Kind {
    /// Set out along the road, and not a part of any stop.
    var growsByTheRoad: Bool {
        switch self {
        case .tree, .rock, .ruin, .structure, .marker, .light, .creature: true
        default: false
        }
    }

    /// Leaves and branches give in the wind; nothing else does.
    var sways: Bool { self == .tree }
    /// It throws a light of its own.
    var burns: Bool { self == .fire || self == .light }
}

extension WorldGroundTile.Scatter.Kind {
    var sways: Bool { self != .pebble }
}

/// How plainly each thing is seen just now, on its way to how it should be.
struct VistaFades: Sendable, Equatable {
    /// From nothing to all of it.
    static let seconds: Float = 0.35

    private(set) var shown: [String: Float] = [:]

    /// One step towards what is wanted, which names every thing there is.
    /// Answers with those that changed. What was not there before grows out of
    /// nothing, unless the whole picture is new, when all of it is simply there.
    mutating func advance(to wanted: [String: Float], seconds: Float) -> [String: Float] {
        let isNew = shown.isEmpty
        let step = seconds / Self.seconds
        var changed: [String: Float] = [:]
        for (id, target) in wanted {
            let now = shown[id]
            let next = isNew ? target : (now ?? 0) < target ? min(target, (now ?? 0) + step) : max(target, (now ?? 0) - step)
            if next != now { changed[id] = next }
        }
        shown = shown.filter { wanted[$0.key] != nil }.merging(changed) { $1 }
        return changed
    }

    /// The next picture is a new one: after a cut, nothing fades in.
    mutating func startAfresh() { shown = [:] }
}

/// The light of a fire, never still and never far from what it was.
enum VistaFirelight {
    static let dimmest: Float = 0.78
    /// More than this at once cost more than they show.
    static let most = 2

    /// 0.78 to 1. Each fire keeps its own time, by where it stands.
    static func strength(at seconds: Double, of place: WorldPoint) -> Float {
        let own = Double(((place.x &* 31 &+ place.z) % 997 + 997) % 997) / 997 * 40
        let t = seconds + own
        let wave = sin(t * 7.3) * 0.5 + sin(t * 12.1 + 1) * 0.3 + sin(t * 3.1 + 2) * 0.2
        return dimmest + (1 - dimmest) * Float((wave + 1) / 2)
    }

    /// The nearest few that burn.
    static func lit(_ things: [WorldThing], most: Int = VistaFirelight.most) -> [WorldThing] {
        Array(things.filter { $0.kind.burns }.prefix(most))
    }
}

/// Rain over the part of the road that can be seen.
struct VistaRain: Sendable, Equatable {
    /// As many in the air at once as a phone is asked to draw.
    static let most: Float = 500
    static let fallMetresPerSecond: Float = 9
    /// From above the top of the picture to the ground.
    static let dropMetres: Float = 7
    /// Wide enough for the picture whichever way the road runs.
    static let spread = SIMD3<Float>(17, 0.1, 17)

    let dropsPerSecond: Float
    let lifeSeconds: Double
    /// Down, and with the wind.
    let velocity: SIMD3<Float>

    /// Nil on a dry day. `share` is how many of the drops are drawn.
    init?(_ air: WorldAir, share: Float = 1) {
        guard air.rainPerMille > 0 else { return nil }
        lifeSeconds = Double(Self.dropMetres / Self.fallMetresPerSecond)
        dropsPerSecond = Self.most * share * Float(min(air.rainPerMille, 1000)) / 1000 / Float(lifeSeconds)
        // A drop leans with the wind and never blows level.
        let drift = min(Float(air.windMMPerSecond) / 1000, Self.fallMetresPerSecond / 2)
        velocity = SIMD3(
            Float(air.windToward.xE6) / 1_000_000 * drift, -Self.fallMetresPerSecond,
            Float(air.windToward.zE6) / 1_000_000 * drift)
    }
}

extension WorldAir {
    /// How wet it makes whoever stands in it, from 0 to 1, in quarters: their
    /// surfaces are made anew for each.
    var wetness: Float { (Float(min(max(rainPerMille, 0), 1000)) / 250).rounded() / 4 }
}

/// What days without a workout leave on the traveller and on all they wear.
enum VistaDust {
    /// As much each day as the one before, from none on the day itself to all of
    /// it after three weeks. From then on the days come off the body instead:
    /// that is when the levels of the muscles begin to go. It is dust and not
    /// rust, because rest never wears gear.
    static let days = CampState.camped.thresholdDays

    static func lies(after idleDays: Int) -> Float { Float(min(max(idleDays, 0), days)) / Float(days) }
}

extension VistaMeshRegister {
    /// How much of the models no longer in sight is kept for the next time.
    static let sparedTriangles = 60_000

    /// Which models to let go of. `held` is every loaded one, the longest
    /// unused first; those in use stay whatever they come to.
    func surplus(held: [String], inUse: Set<String>, sparing limit: Int = sparedTriangles) -> [String] {
        var spare = held.filter { !inUse.contains($0) }.reduce(0) { $0 + (entry(for: $1)?.triangles ?? 0) }
        return held.filter { asset in
            guard !inUse.contains(asset), spare > limit else { return false }
            spare -= entry(for: asset)?.triangles ?? 0
            return true
        }
    }
}
