/// Reads the messages of a Concept2 monitor, and hands any other machine's to
/// the reader of the common standard.
///
/// The layouts and the lists of states and types are from "Concept2 Performance
/// Monitor CSAFE Communication Definition", revision 0.34 of 17 July 2025, the
/// attribute table of its "Smart Bluetooth" part and its appendix:
/// https://www.concept2.com/support/software-development
///
/// The same document lays `0032` and `0033` out differently when they come
/// through the one shared message, `0080`. Ironroad never listens to that one.
public enum PM5Parser {
    /// A longer message than expected is read, because newer monitors may add to
    /// the end of one. A shorter one is refused whole.
    public static func read(_ packet: MachinePacket) throws(MachineByteError) -> MachineReading {
        let bytes = packet.bytes
        switch packet.from {
        case .pm5General:
            try need(19, of: bytes)
            return MachineReading(phase: phase(bytes[8]), metres: Double(bytes.number(3..<6)) / 10,
                                  machineSeconds: Double(bytes.number(0..<3)) / 100)
        case .pm5Status1:
            // A monitor that was never brought up to date ends before the sort of machine (Concept2's layout of 2015).
            try need(typePlace, of: bytes)
            return MachineReading(kind: bytes.count > typePlace ? kind(bytes[typePlace]) : nil, metresPerSecond: Double(bytes.number(3..<5)) / 1_000, cadence: Double(bytes[5]),
                                  // Nobody's heart beats 0 times a minute.
                                  beatsPerMinute: [0, noBeats].contains(bytes[beatsPlace]) ? nil : Int(bytes[beatsPlace]))
        case .pm5Status2:
            try need(20, of: bytes)
            return MachineReading(averageWatts: Double(bytes.number(4..<6)))
        case .rowerData:
            // The monitor speaks the common standard too.
            return try FitnessMachineParser.rower(bytes)
        case .treadmillData: return try FitnessMachineParser.treadmill(bytes)
        case .bikeData: return try FitnessMachineParser.indoorBike(bytes)
        }
    }

    /// Where `0032` has the heart rate, and what it says when there is none.
    static let beatsPlace = 6
    static let noBeats: UInt8 = 255
    /// Where `0032` has the sort of machine, last of all.
    private static let typePlace = 16

    private static func need(_ count: Int, of bytes: [UInt8]) throws(MachineByteError) {
        guard bytes.count >= count else { throw .tooShort(expected: count, got: bytes.count) }
    }

    /// `OBJ_WORKOUTSTATE_T`.
    private static func phase(_ state: UInt8) -> MachinePhase {
        switch state {
        case 0, 13: .ready
        case 1, 4, 5: .moving
        case 2, 3, 6...9: .resting
        case 10...12: .finished
        default: .unknown
        }
    }

    /// `OBJ_ERGMACHINETYPE_T`.
    private static func kind(_ type: UInt8) -> MachineKind? {
        switch type {
        case 0...8, 16...20, 32, 224: .rowing
        case 128, 143, 225: .skiing
        case 192...194, 207, 226: .cycling
        default: nil
        }
    }
}
