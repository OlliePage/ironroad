/// An integer point in world millimetres.
public struct WorldPoint: Hashable, Sendable {
    public var x: Int
    public var y: Int
    public var z: Int

    public init(_ x: Int, _ y: Int, _ z: Int) {
        self.x = x
        self.y = y
        self.z = z
    }
}

/// The road of world contract §1.3 and §4.4: the Barry–Goldman sampler, the
/// arc table, the road frame, and the two helpers §4.4 names.
///
/// Every float operation is `+ − × ÷` or `sqrt`, evaluated in the order the
/// contract writes it; these are correctly rounded under IEEE 754 on every
/// platform, which is what lets this agree with the Python reference to the
/// millimetre. Integer operands are converted to `Double` exactly where
/// Python's mixed int/float arithmetic converts them.
public enum WorldRoad {
    static let samplesPerSegment = 64
    /// How far the road runs straight on past the entrance and the boss (§6).
    static let apronMM = 12_000

    /// The road polyline through a leg's integer control points (`n ≥ 2`).
    /// A later segment starts at `i = 1`, so a joint is never emitted twice.
    public static func samples(_ control: [WorldPoint]) -> [WorldPoint] {
        precondition(control.count >= 2, "samples: control_mm needs at least 2 points")
        let n = control.count
        let steps = Double(samplesPerSegment)
        if n == 2 {
            let (a, b) = (control[0], control[1])
            return (0...samplesPerSegment).map { i in
                let w = Double(i) / steps
                return WorldPoint(lerp(a.x, b.x, w), lerp(a.y, b.y, w), lerp(a.z, b.z, w))
            }
        }

        let phantomPre = WorldPoint(
            2 * control[0].x - control[1].x, 2 * control[0].y - control[1].y, 2 * control[0].z - control[1].z)
        let phantomPost = WorldPoint(
            2 * control[n - 1].x - control[n - 2].x, 2 * control[n - 1].y - control[n - 2].y,
            2 * control[n - 1].z - control[n - 2].z)
        func point(_ index: Int) -> WorldPoint {
            index == -1 ? phantomPre : index == n ? phantomPost : control[index]
        }

        // Knot parameters t[-1] ... t[n], stored offset by one.
        var t = [Double](repeating: 0, count: n + 2)
        func knot(_ index: Int) -> Double { t[index + 1] }
        for i in 0..<(n - 1) {
            t[i + 2] = t[i + 1] + knotDistance(point(i), point(i + 1))
        }
        t[0] = 0.0 - knotDistance(point(-1), point(0))
        t[n + 1] = t[n] + knotDistance(point(n - 1), point(n))

        var out: [WorldPoint] = []
        out.reserveCapacity((n - 1) * samplesPerSegment + 1)
        for k in 0..<(n - 1) {
            let (p0, p1, p2, p3) = (point(k - 1), point(k), point(k + 1), point(k + 2))
            let (t0, t1, t2, t3) = (knot(k - 1), knot(k), knot(k + 1), knot(k + 2))
            for i in (k == 0 ? 0 : 1)...samplesPerSegment {
                let tt = knot(k) + (knot(k + 1) - knot(k)) * (Double(i) / steps)
                out.append(WorldPoint(
                    WorldMath.mm(barryGoldman(p0.x, p1.x, p2.x, p3.x, t0, t1, t2, t3, tt)),
                    WorldMath.mm(barryGoldman(p0.y, p1.y, p2.y, p3.y, t0, t1, t2, t3, tt)),
                    WorldMath.mm(barryGoldman(p0.z, p1.z, p2.z, p3.z, t0, t1, t2, t3, tt))))
            }
        }
        return out
    }

    private static func lerp(_ a: Int, _ b: Int, _ w: Double) -> Int {
        WorldMath.mm(Double(a) + Double(b - a) * w)
    }

    /// `sqrt(sqrt(dx² + dy² + dz²))`: centripetal parameterisation, no `pow`.
    private static func knotDistance(_ a: WorldPoint, _ b: WorldPoint) -> Double {
        let dx = Double(b.x - a.x), dy = Double(b.y - a.y), dz = Double(b.z - a.z)
        return (dx * dx + dy * dy + dz * dz).squareRoot().squareRoot()
    }

    // swiftlint:disable:next function_parameter_count
    private static func barryGoldman(
        _ p0: Int, _ p1: Int, _ p2: Int, _ p3: Int,
        _ t0: Double, _ t1: Double, _ t2: Double, _ t3: Double, _ t: Double
    ) -> Double {
        let (q0, q1, q2, q3) = (Double(p0), Double(p1), Double(p2), Double(p3))
        let a1 = ((t1 - t) / (t1 - t0)) * q0 + ((t - t0) / (t1 - t0)) * q1
        let a2 = ((t2 - t) / (t2 - t1)) * q1 + ((t - t1) / (t2 - t1)) * q2
        let a3 = ((t3 - t) / (t3 - t2)) * q2 + ((t - t2) / (t3 - t2)) * q3
        let b1 = ((t2 - t) / (t2 - t0)) * a1 + ((t - t0) / (t2 - t0)) * a2
        let b2 = ((t3 - t) / (t3 - t1)) * a2 + ((t - t1) / (t3 - t1)) * a3
        return ((t2 - t) / (t2 - t1)) * b1 + ((t - t1) / (t2 - t1)) * b2
    }

    /// Cumulative chord length; each chord is `mm(sqrt(dx² + dy² + dz²))`
    /// with the sum of squares in integers. The last entry is the leg's `arc_mm`.
    public static func arcTable(_ samples: [WorldPoint]) -> [Int] {
        var table = [0]
        table.reserveCapacity(samples.count)
        for i in 1..<samples.count {
            let (a, b) = (samples[i - 1], samples[i])
            let (dx, dy, dz) = (b.x - a.x, b.y - a.y, b.z - a.z)
            table.append(table[i - 1] + WorldMath.mm(Double(dx * dx + dy * dy + dz * dz).squareRoot()))
        }
        return table
    }

    /// The unit left-perpendicular `(dz/len, 0, −dx/len)` of the XZ chord `a → b`.
    static func leftPerp(_ a: WorldPoint, _ b: WorldPoint) -> (x: Double, y: Double, z: Double) {
        let dx = Double(b.x - a.x)
        let dz = Double(b.z - a.z)
        let length = (dx * dx + dz * dz).squareRoot()
        return (dz / length, 0.0, -dx / length)
    }

    /// §4.4 step 16's integer heading walk over the committed trig tables.
    /// `//` floors, including for a negative numerator, as the contract writes it.
    static func headingStep(x: Int, z: Int, lengthMM: Int, theta: Int) -> (x: Int, z: Int) {
        let sin = WorldRegistry.sinE9(theta)
        let cos = WorldRegistry.cosE9(theta)
        let sign: Int64 = sin < 0 ? -1 : sin > 0 ? 1 : 0
        let length = Int64(lengthMM)
        let dx = WorldMath.floorDiv(length * sin + sign * 500_000_000, 1_000_000_000)
        let dz = WorldMath.floorDiv(length * cos + 500_000_000, 1_000_000_000)
        return (x + Int(dx), z + Int(dz))
    }

    /// `frame(leg, s)` (§1.3): the road position at arc distance `s` and the
    /// horizontal road frame there. `+Z` is the horizontal tangent, `+Y` is
    /// world up and `+X = Y × Z`.
    public static func frame(samples: [WorldPoint], arc: [Int], s: Int)
        -> (origin: WorldPoint, x: (Double, Double, Double), z: (Double, Double, Double))
    {
        let length = arc[arc.count - 1]
        precondition(s >= 0 && s <= length, "frame: s outside [0, \(length)]")
        let index = (0..<(arc.count - 1)).first { arc[$0 + 1] >= s } ?? arc.count - 2
        let (a, b) = (samples[index], samples[index + 1])
        let (sa, sb) = (arc[index], arc[index + 1])
        let origin: WorldPoint
        if sb == sa {
            origin = a
        } else {
            let frac = Double(s - sa) / Double(sb - sa)
            origin = WorldPoint(lerp(a.x, b.x, frac), lerp(a.y, b.y, frac), lerp(a.z, b.z, frac))
        }
        let (tx, tz) = (b.x - a.x, b.z - a.z)
        let horizontal = Double(tx * tx + tz * tz).squareRoot()
        let th = (Double(tx) / horizontal, 0.0, Double(tz) / horizontal)
        return (origin, (th.2, 0.0, -th.0), th)
    }
}
