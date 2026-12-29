/// The named streams of world contract §4.0 and §8.1, memoised for the
/// lifetime of one `generate`, `chart` or `compose` call.
///
/// A stream `(name, ordinals…)` starts at `fnv1a64(seed ‖ name ‖ ordinals)`
/// and keeps its SplitMix64 state for every later draw of the same key, so a
/// second draw on one key continues where the first stopped. Seeding consumes
/// no `next()`. Nothing else in the world port draws randomness.
public final class WorldStreams {
    public let seed: UInt64
    private var states: [Key: SplitMix64] = [:]
    /// §8.2: one lattice draw per corner per call, however often `noise2`
    /// samples it.
    var noiseLattice: [Corner: Double] = [:]

    struct Key: Hashable {
        let name: String
        let ordinals: [Int64]
    }

    struct Corner: Hashable {
        let i: Int64
        let j: Int64
    }

    public init(seed: UInt64) {
        self.seed = seed
    }

    /// A finished region's own streams. The generator writes the seed itself,
    /// as sixteen hex digits.
    public convenience init(region: WorldRegion) {
        self.init(seed: UInt64(region.seed, radix: 16)!)
    }

    private func next(_ name: String, _ ordinals: [Int]) -> UInt64 {
        let key = Key(name: name, ordinals: ordinals.map(Int64.init))
        var generator = states[key] ?? SplitMix64(state: Self.initialState(seed: seed, key: key))
        let output = generator.next()
        states[key] = generator
        return output
    }

    static func initialState(seed: UInt64, key: Key) -> UInt64 {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(8 + key.name.utf8.count + 8 * key.ordinals.count)
        appendBigEndian(seed, to: &bytes)
        bytes.append(contentsOf: key.name.utf8)
        for ordinal in key.ordinals {
            appendBigEndian(UInt64(bitPattern: ordinal), to: &bytes)
        }
        return FNV1a64.hash(bytes)
    }

    private static func appendBigEndian(_ value: UInt64, to bytes: inout [UInt8]) {
        for shift in stride(from: 56, through: 0, by: -8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }

    /// `lo + (next() mod (hi − lo + 1))`. Modulo bias is part of the contract.
    public func draw(_ name: String, _ lo: Int, _ hi: Int, _ ordinals: Int...) throws(WorldDrawError) -> Int {
        try draw(name, lo, hi, ordinals: ordinals)
    }

    public func draw(_ name: String, _ lo: Int, _ hi: Int, ordinals: [Int]) throws(WorldDrawError) -> Int {
        guard lo <= hi else { throw WorldDrawError.emptyRange(name: name, lo: lo, hi: hi) }
        let span = UInt64(hi - lo + 1)
        return lo + Int(next(name, ordinals) % span)
    }

    /// The index `i` with `Σ_{j<i} w_j ≤ next() mod Σw < Σ_{j≤i} w_j`.
    public func drawWeighted(_ name: String, _ weights: [Int], _ ordinals: Int...) throws(WorldDrawError) -> Int {
        try drawWeighted(name, weights, ordinals: ordinals)
    }

    public func drawWeighted(_ name: String, _ weights: [Int], ordinals: [Int]) throws(WorldDrawError) -> Int {
        let total = weights.reduce(0, +)
        guard total > 0 else { throw WorldDrawError.zeroWeights(name: name) }
        let r = Int(next(name, ordinals) % UInt64(total))
        var cumulative = 0
        for (index, weight) in weights.enumerated() {
            cumulative += weight
            if r < cumulative { return index }
        }
        preconditionFailure("drawWeighted: r < total by construction")
    }
}

public enum WorldDrawError: Error, Equatable, Sendable {
    case emptyRange(name: String, lo: Int, hi: Int)
    case zeroWeights(name: String)
}

/// §8.2's integer and rounding rules. Python's `//` floors and Swift's `/`
/// truncates, so every contract `//` goes through `floorDiv`.
enum WorldMath {
    /// Half away from zero: `floor(x + 0.5)` for `x ≥ 0`, `−floor(−x + 0.5)` otherwise.
    static func mm(_ x: Double) -> Int {
        x >= 0 ? Int((x + 0.5).rounded(.down)) : -Int((-x + 0.5).rounded(.down))
    }

    /// `dx² + dz²`, exact for anything within a region: a `Double` holds it
    /// where a watch's 32-bit `Int` would not.
    static func squaredLength(_ dx: Int, _ dz: Int) -> Double {
        Double(dx) * Double(dx) + Double(dz) * Double(dz)
    }

    static func floorDiv(_ a: Int, _ b: Int) -> Int {
        let q = a / b
        return (a % b != 0 && (a < 0) != (b < 0)) ? q - 1 : q
    }

    static func floorDiv(_ a: Int64, _ b: Int64) -> Int64 {
        let q = a / b
        return (a % b != 0 && (a < 0) != (b < 0)) ? q - 1 : q
    }
}
