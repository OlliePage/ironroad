import Foundation

/// SplitMix64 exactly as the world contract §8.1 writes it. The fight uses it
/// so that a later Swift port of the world generator shares one generator
/// with the engine, and so both reproduce the same golden files.
public struct SplitMix64: Sendable, Equatable {
    public private(set) var state: UInt64

    public init(state: UInt64) {
        self.state = state
    }

    // The gamma, the two multipliers and the shifts below are the published
    // SplitMix64 algorithm exactly as the world contract §8.1 writes it, not
    // tunable values — they are deliberately left inline rather than named,
    // because naming them would imply they can move.
    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// FNV-1a 64, the contract's stream-seeding hash.
public enum FNV1a64 {
    public static let offsetBasis: UInt64 = 0xCBF2_9CE4_8422_2325
    public static let prime: UInt64 = 0x0000_0100_0000_01B3

    public static func hash<Bytes: Sequence>(_ bytes: Bytes) -> UInt64
    where Bytes.Element == UInt8 {
        var hash = offsetBasis
        for byte in bytes {
            hash = (hash ^ UInt64(byte)) &* prime
        }
        return hash
    }
}

/// A named stream: its initial state is `fnv1a64(seed ‖ name ‖ ordinals)`
/// with the seed and every ordinal as eight big-endian bytes, and seeding
/// consumes no draw. `draw` is `lo + next() mod (hi − lo + 1)`; modulo bias is
/// accepted, as the contract accepts it.
public struct SeededStream: Sendable, Equatable {
    /// The denominator `passes(percent:)` draws against.
    public static let percentDenominator = 100
    /// The denominator `passes(perMille:)` draws against.
    public static let perMilleDenominator = 1_000

    private var generator: SplitMix64

    public init(seed: UInt64, name: String, ordinals: [Int64] = []) {
        var bytes: [UInt8] = []
        bytes.append(contentsOf: Self.bigEndian(seed))
        bytes.append(contentsOf: Array(name.utf8))
        for ordinal in ordinals {
            bytes.append(contentsOf: Self.bigEndian(UInt64(bitPattern: ordinal)))
        }
        generator = SplitMix64(state: FNV1a64.hash(bytes))
    }

    public mutating func next() -> UInt64 {
        generator.next()
    }

    public mutating func draw(_ lo: Int, _ hi: Int) -> Int {
        precondition(lo <= hi, "draw requires lo <= hi")
        let span = UInt64(hi - lo) + 1
        return lo + Int(next() % span)
    }

    /// A unit roll in `[0, 1)` from the top 53 bits of the next value: every
    /// stored loot roll is drawn this way, so a replay can redraw it exactly.
    public mutating func nextUnit() -> Double {
        Double(next() >> 11) / 9_007_199_254_740_992
    }

    /// True with probability `percent` in a hundred. Out-of-range values clamp.
    public mutating func passes(percent: Int) -> Bool {
        draw(1, Self.percentDenominator) <= max(0, min(Self.percentDenominator, percent))
    }

    /// True with probability `perMille` in a thousand. Out-of-range values clamp.
    public mutating func passes(perMille: Int) -> Bool {
        draw(1, Self.perMilleDenominator) <= max(0, min(Self.perMilleDenominator, perMille))
    }

    private static func bigEndian(_ value: UInt64) -> [UInt8] {
        (0..<8).map { UInt8(truncatingIfNeeded: value >> (56 - 8 * UInt64($0))) }
    }
}
