import Foundation

/// A rotation, as a unit quaternion. `a * b` turns by `b` first, then by `a`.
struct TravellerTurn: Sendable, Equatable {
    var x: Double
    var y: Double
    var z: Double
    var w: Double

    static let straight = TravellerTurn(x: 0, y: 0, z: 0, w: 1)

    init(x: Double, y: Double, z: Double, w: Double) {
        self.x = x
        self.y = y
        self.z = z
        self.w = w
    }

    /// Right-handed, about an axis of length one.
    init(about axis: SIMD3<Double>, degrees: Double) {
        let half = degrees * .pi / 360
        self.init(x: axis.x * sin(half), y: axis.y * sin(half), z: axis.z * sin(half), w: cos(half))
    }

    static func * (a: TravellerTurn, b: TravellerTurn) -> TravellerTurn {
        let x: Double = a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y
        let y: Double = a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x
        let z: Double = a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w
        let w: Double = a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z
        return TravellerTurn(x: x, y: y, z: z, w: w)
    }

    var inverse: TravellerTurn { TravellerTurn(x: -x, y: -y, z: -z, w: w) }

    /// Length one again, written the way the clips are: `w` never below nought.
    var tidied: TravellerTurn {
        let length = dot(self).squareRoot()
        guard length > 0 else { return .straight }
        let scale = (w < 0 ? -1 : 1) / length
        return TravellerTurn(x: x * scale, y: y * scale, z: z * scale, w: w * scale)
    }

    /// Part of the way to another, by the shorter way round.
    func towards(_ other: TravellerTurn, _ part: Double) -> TravellerTurn {
        let nearness = dot(other)
        let angle = acos(min(1, abs(nearness)))
        let across = sin(angle)
        var mine = 1 - part
        var theirs = part
        if across > 1e-8 {
            mine = sin((1 - part) * angle) / across
            theirs = sin(part * angle) / across
        }
        if nearness < 0 { theirs = -theirs }
        let axis = SIMD4<Double>(x, y, z, w) * mine + SIMD4<Double>(other.x, other.y, other.z, other.w) * theirs
        return TravellerTurn(x: axis.x, y: axis.y, z: axis.z, w: axis.w).tidied
    }

    func turning(_ v: SIMD3<Double>) -> SIMD3<Double> {
        let axis = SIMD3<Double>(x, y, z)
        let t = Self.cross(axis, v) * 2
        return v + t * w + Self.cross(axis, t)
    }

    private func dot(_ other: TravellerTurn) -> Double {
        (SIMD4<Double>(x, y, z, w) * SIMD4<Double>(other.x, other.y, other.z, other.w)).sum()
    }

    private static func cross(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> SIMD3<Double> {
        let x: Double = a.y * b.z - a.z * b.y
        let y: Double = a.z * b.x - a.x * b.z
        let z: Double = a.x * b.y - a.y * b.x
        return SIMD3<Double>(x, y, z)
    }
}
