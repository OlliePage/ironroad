/// §8.2 value noise, the only noise the contract defines (terrain, §6.3).
/// Bilinear interpolation of four memoised lattice draws under the quintic
/// fade; `+ − × ÷` only, in the order written.
public enum WorldNoise {
    /// `v(i, j) = draw("noise", 0, 65535, i, j) / 65535`, drawn once per corner per call.
    public static func lattice(_ streams: WorldStreams, _ i: Int, _ j: Int) -> Double {
        let corner = WorldStreams.Corner(i: Int64(i), j: Int64(j))
        if let cached = streams.noiseLattice[corner] { return cached }
        // A 0...65535 range is never empty, so the draw cannot throw.
        let value = Double(try! streams.draw("noise", 0, 65535, i, j)) / 65535
        streams.noiseLattice[corner] = value
        return value
    }

    public static func noise2(_ streams: WorldStreams, _ x: Double, _ y: Double) -> Double {
        let (fi, fj) = (x.rounded(.down), y.rounded(.down))
        let (i, j) = (Int(fi), Int(fj))
        let (fx, fy) = (x - fi, y - fj)
        let v00 = lattice(streams, i, j)
        let v10 = lattice(streams, i + 1, j)
        let v01 = lattice(streams, i, j + 1)
        let v11 = lattice(streams, i + 1, j + 1)
        let (qx, qy) = (fade(fx), fade(fy))
        return lerp(lerp(v00, v10, qx), lerp(v01, v11, qx), qy)
    }

    private static func fade(_ t: Double) -> Double { t * t * t * (t * (t * 6 - 15) + 10) }

    private static func lerp(_ a: Double, _ b: Double, _ w: Double) -> Double { a + (b - a) * w }
}
