import Foundation

public enum MachineKind: String, Codable, Sendable, CaseIterable { case rowing, cycling, running, skiing }

public enum MachinePhase: String, Codable, Sendable { case ready, moving, resting, finished, unknown }

/// What a gym machine said. Nil means that it did not say, which is never nought.
public struct MachineReading: Equatable, Sendable {
    public var kind: MachineKind?
    public var phase: MachinePhase
    /// The machine's own total, which may have begun before this workout.
    public var metres: Double?
    public var machineSeconds: Double?
    public var metresPerSecond: Double?
    /// Strokes or turns a minute.
    public var cadence: Double?
    public var watts: Double?
    public var averageWatts: Double?
    public var beatsPerMinute: Int?

    public init(kind: MachineKind? = nil, phase: MachinePhase = .unknown, metres: Double? = nil, machineSeconds: Double? = nil,
                metresPerSecond: Double? = nil, cadence: Double? = nil, watts: Double? = nil, averageWatts: Double? = nil,
                beatsPerMinute: Int? = nil) {
        self.kind = kind
        self.phase = phase
        self.metres = metres
        self.machineSeconds = machineSeconds
        self.metresPerSecond = metresPerSecond
        self.cadence = cadence
        self.watts = watts
        self.averageWatts = averageWatts
        self.beatsPerMinute = beatsPerMinute
    }

    /// Only Concept2 sends a phase. Any other machine moves when its speed says so, or its turns
    /// or watts: some bikes send no speed, and some a speed that is always 0.
    public var isMoving: Bool {
        phase == .moving || phase == .unknown && ((metresPerSecond ?? 0) > 0.1 || (cadence ?? 0) > 0 || (watts ?? 0) > 0)
    }

    /// Its own figures, and `other`'s where it has none.
    fileprivate func filled(from other: MachineReading) -> MachineReading {
        MachineReading(
            kind: kind ?? other.kind, phase: phase == .unknown ? other.phase : phase, metres: metres ?? other.metres,
            machineSeconds: machineSeconds ?? other.machineSeconds, metresPerSecond: metresPerSecond ?? other.metresPerSecond,
            cadence: cadence ?? other.cadence, watts: watts ?? other.watts, averageWatts: averageWatts ?? other.averageWatts,
            beatsPerMinute: beatsPerMinute ?? other.beatsPerMinute)
    }
}

/// The messages Ironroad listens to.
public enum MachineCharacteristic: String, Codable, Sendable {
    /// Concept2's `CE060031`, `CE060032` and `CE060033`.
    case pm5General, pm5Status1, pm5Status2
    /// `2AD1`, `2ACD` and `2AD2` of the common standard.
    case rowerData, treadmillData, bikeData
}

public struct MachinePacket: Equatable, Sendable {
    public let from: MachineCharacteristic
    public let bytes: [UInt8]

    public init(from: MachineCharacteristic, bytes: [UInt8]) {
        self.from = from
        self.bytes = bytes
    }
}

public enum MachineByteError: Error, Equatable { case tooShort(expected: Int, got: Int) }

extension [UInt8] {
    /// A whole number, low byte first, as both formats send them.
    func number(_ places: Range<Int>) -> Int { self[places].reversed().reduce(0) { $0 << 8 | Int($1) } }

    /// The same in two bytes, which may be below nought.
    func signedNumber(_ places: Range<Int>) -> Int { Int(Int16(truncatingIfNeeded: number(places))) }
}

/// A machine sends its figures in several messages. This makes one reading each
/// time a distance arrives, with what the others said in the last three seconds.
public struct MachineMerger: Sendable {
    private static let freshSeconds = 3.0
    /// The parts with no distance, newest first.
    private var others: [(part: MachineReading, at: Date)] = []

    public init() {}

    public mutating func take(_ part: MachineReading, at now: Date) -> MachineReading? {
        // Either way round: a phone's clock can be put back.
        others.removeAll { abs(now.timeIntervalSince($0.at)) >= Self.freshSeconds }
        guard part.metres != nil else {
            others.insert((part, now), at: 0)
            return nil
        }
        return others.reduce(part) { $0.filled(from: $1.part) }
    }
}
