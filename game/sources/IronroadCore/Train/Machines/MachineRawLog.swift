import Foundation

/// What a machine sent during one workout, for the trial record, so that a fault
/// in the gym can be played again at a desk. One line for each message:
///
///     {"t":12.25,"c":"pm5General","h":"504600…"}
///
/// It keeps one of each kind a second, and every one where the machine changed
/// what it was doing or its distance fell. No name, no serial number, and no
/// heart rate, which is blanked before anything is written.
public struct MachineRawLog: Sendable {
    public static let mostBytes = 2_000_000
    private static let everySeconds = 1.0

    private struct Last {
        var writtenAt: Double?
        var phase = MachinePhase.unknown
        var metres: Double?
    }

    private var lasts: [MachineCharacteristic: Last] = [:]
    private var bytes: Int

    /// - Parameter bytes: how much of this workout's file is written already.
    public init(bytes: Int = 0) { self.bytes = bytes }

    /// The line to add to the file, its line break and all, or nil when there is nothing to add.
    /// - Parameter seconds: since START.
    public mutating func line(_ packet: MachinePacket, at seconds: Double) -> Data? {
        var last = lasts[packet.from] ?? Last()
        defer { lasts[packet.from] = last }
        var isTelling = false
        if let reading = try? PM5Parser.read(packet) {
            isTelling = reading.phase != last.phase || (reading.metres ?? .infinity) < (last.metres ?? 0)
            last.phase = reading.phase
            last.metres = reading.metres ?? last.metres
        }
        let isDue = last.writtenAt.map { abs(seconds - $0) >= Self.everySeconds } ?? true
        guard isTelling || isDue, seconds.isFinite else { return nil }
        let hex = Self.withoutHeart(packet).map { String(format: "%02x", $0) }.joined()
        let line = Data(#"{"t":\#((seconds * 100).rounded() / 100),"c":"\#(packet.from.rawValue)","h":"\#(hex)"}\#n"#.utf8)
        guard bytes + line.count <= Self.mostBytes else { return nil }
        bytes += line.count
        last.writtenAt = seconds
        return line
    }

    static func withoutHeart(_ packet: MachinePacket) -> [UInt8] {
        var bytes = packet.bytes
        switch packet.from {
        case .pm5General, .pm5Status2: break
        case .pm5Status1:
            if bytes.count > PM5Parser.beatsPlace { bytes[PM5Parser.beatsPlace] = PM5Parser.noBeats }
        case .rowerData, .treadmillData, .bikeData:
            guard let fields = FitnessMachineParser.fields(of: packet.from), let walk = try? FitnessMachineParser.walk(fields, in: bytes) else { break }
            if let place = walk.places[.beats] {
                bytes[place.lowerBound] = 0
            } else if walk.promised.contains(.beats) {
                // It is in there somewhere, so nothing after the last figure
                // that could be placed is kept.
                bytes.removeSubrange(walk.end...)
            }
        }
        return bytes
    }
}
