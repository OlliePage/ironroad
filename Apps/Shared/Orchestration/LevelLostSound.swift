import Foundation

/// The sound of a level lost, worked out rather than recorded: a blow on
/// something heavy, and a low bell that drops a fourth and dies.
public enum LevelLostSound {
    public static let rate = 22_050
    public static let seconds = 1.7

    /// A mono 16-bit WAV file.
    public static func wave() -> Data {
        let samples = samples()
        var file = Data()
        func text(_ value: String) { file.append(contentsOf: value.utf8) }
        func number<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { file.append(contentsOf: $0) } }
        text("RIFF"); number(UInt32(36 + samples.count * 2)); text("WAVE")
        text("fmt "); number(UInt32(16)); number(UInt16(1)); number(UInt16(1))
        number(UInt32(rate)); number(UInt32(rate * 2)); number(UInt16(2)); number(UInt16(16))
        text("data"); number(UInt32(samples.count * 2))
        for sample in samples { number(Int16(max(-1, min(1, sample)) * 32_767)) }
        return file
    }

    static func samples() -> [Double] {
        var blow = 0.0
        return (0..<Int(Double(rate) * seconds)).map { index in
            let time = Double(index) / Double(rate)
            // The blow falls from 120 Hz to 45 in a tenth of a second.
            blow += 2 * .pi * (45 + 75 * exp(-time / 0.05)) / Double(rate)
            let struck = 0.5 * sin(blow) * exp(-time / 0.14)
            // A phone's speaker has little below 200 Hz, so the bell is heard by its upper parts.
            let bell = note(110, at: time) + note(82.41, at: time - 0.26)
            return (struck + bell) * min(1, time / 0.004) * min(1, (seconds - time) / 0.1)
        }
    }

    private static func note(_ pitch: Double, at time: Double) -> Double {
        guard time > 0 else { return 0 }
        let parts = [(1.0, 0.16, 0.6), (2.0, 0.13, 0.5), (3.01, 0.08, 0.34), (4.2, 0.03, 0.18)]
        return min(1, time / 0.006) * parts.reduce(0) { $0 + $1.1 * sin(2 * .pi * pitch * $1.0 * time) * exp(-time / $1.2) }
    }
}
