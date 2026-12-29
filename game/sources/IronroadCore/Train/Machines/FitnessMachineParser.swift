/// Reads the common standard for gym machines, the Bluetooth SIG's Fitness
/// Machine Service. Two bytes of flags say which figures follow, and those that
/// do are always in the same order.
///
/// The order, sizes and units of "Rower Data" (`2AD1`), "Treadmill Data"
/// (`2ACD`) and "Indoor Bike Data" (`2AD2`) are the SIG's own, in
/// `rower_data.yaml`, `treadmill_data.yaml` and `indoor_bike_data.yaml` at
/// https://bitbucket.org/bluetooth-SIG/public/src/main/gss/org.bluetooth.characteristic.rower_data.yaml
public enum FitnessMachineParser {
    enum Figure {
        case speed, averageSpeed, cadence, strokes, averageCadence, metres, slope, climb, pace, averagePace, watts, averageWatts
        case resistance, energy, beats, effort, seconds, secondsLeft, force
    }

    struct Field {
        let figure: Figure
        let bit: Int
        /// 0 where makers do not agree on how many. Nothing after it can be placed.
        let bytes: Int
        /// The first bit of the flags means "more to come", so what it stands
        /// for is there when it is 0.
        var isThereWhenClear = false
    }

    static let rowerFields = [
        Field(figure: .cadence, bit: 0, bytes: 1, isThereWhenClear: true),
        Field(figure: .strokes, bit: 0, bytes: 2, isThereWhenClear: true),
        Field(figure: .averageCadence, bit: 1, bytes: 1),
        Field(figure: .metres, bit: 2, bytes: 3),
        Field(figure: .pace, bit: 3, bytes: 2),
        Field(figure: .averagePace, bit: 4, bytes: 2),
        Field(figure: .watts, bit: 5, bytes: 2),
        Field(figure: .averageWatts, bit: 6, bytes: 2),
        // Two bytes in version 1.0 of the service and one in the SIG's list
        // today. Both are met, so the length of the message decides.
        Field(figure: .resistance, bit: 7, bytes: 2),
        Field(figure: .energy, bit: 8, bytes: 5),
        Field(figure: .beats, bit: 9, bytes: 1),
        Field(figure: .effort, bit: 10, bytes: 1),
        Field(figure: .seconds, bit: 11, bytes: 2),
        Field(figure: .secondsLeft, bit: 12, bytes: 2),
    ]

    static let treadmillFields = [
        Field(figure: .speed, bit: 0, bytes: 2, isThereWhenClear: true),
        Field(figure: .averageSpeed, bit: 1, bytes: 2),
        Field(figure: .metres, bit: 2, bytes: 3),
        Field(figure: .slope, bit: 3, bytes: 4),
        Field(figure: .climb, bit: 4, bytes: 4),
        // One byte in version 1.0 of the service and two in the SIG's list today.
        Field(figure: .pace, bit: 5, bytes: 0),
        Field(figure: .averagePace, bit: 6, bytes: 0),
        Field(figure: .energy, bit: 7, bytes: 5),
        Field(figure: .beats, bit: 8, bytes: 1),
        Field(figure: .effort, bit: 9, bytes: 1),
        Field(figure: .seconds, bit: 10, bytes: 2),
        Field(figure: .secondsLeft, bit: 11, bytes: 2),
        Field(figure: .force, bit: 12, bytes: 4),
    ]

    /// The distance is behind another bit here than on the other two.
    static let bikeFields = [
        Field(figure: .speed, bit: 0, bytes: 2, isThereWhenClear: true),
        Field(figure: .averageSpeed, bit: 1, bytes: 2),
        Field(figure: .cadence, bit: 2, bytes: 2),
        Field(figure: .averageCadence, bit: 3, bytes: 2),
        Field(figure: .metres, bit: 4, bytes: 3),
        Field(figure: .resistance, bit: 5, bytes: 2),
        Field(figure: .watts, bit: 6, bytes: 2),
        Field(figure: .averageWatts, bit: 7, bytes: 2),
        Field(figure: .energy, bit: 8, bytes: 5),
        Field(figure: .beats, bit: 9, bytes: 1),
        Field(figure: .effort, bit: 10, bytes: 1),
        Field(figure: .seconds, bit: 11, bytes: 2),
        Field(figure: .secondsLeft, bit: 12, bytes: 2),
    ]

    /// Nil for a message of Concept2's own.
    static func fields(of characteristic: MachineCharacteristic) -> [Field]? {
        switch characteristic {
        case .rowerData: rowerFields
        case .treadmillData: treadmillFields
        case .bikeData: bikeFields
        case .pm5General, .pm5Status1, .pm5Status2: nil
        }
    }

    public static func rower(_ bytes: [UInt8]) throws(MachineByteError) -> MachineReading { try read(rowerFields, of: .rowing, in: bytes) }
    public static func treadmill(_ bytes: [UInt8]) throws(MachineByteError) -> MachineReading { try read(treadmillFields, of: .running, in: bytes) }
    public static func indoorBike(_ bytes: [UInt8]) throws(MachineByteError) -> MachineReading { try read(bikeFields, of: .cycling, in: bytes) }

    private static func read(_ fields: [Field], of kind: MachineKind, in bytes: [UInt8]) throws(MachineByteError) -> MachineReading {
        let places = try walk(fields, in: bytes).places
        func number(_ figure: Figure) -> Double? { places[figure].map { Double(bytes.number($0)) } }
        func signed(_ figure: Figure) -> Double? { places[figure].map { Double(bytes.signedNumber($0)) } }
        return MachineReading(
            kind: kind, metres: number(.metres), machineSeconds: number(.seconds),
            // Hundredths of a kilometre an hour, or a rower's seconds for 500 metres, which are 0 when nobody is rowing.
            metresPerSecond: number(.speed).map { $0 / 360 } ?? number(.pace).map { $0 > 0 ? 500 / $0 : 0 },
            cadence: number(.cadence).map { $0 / 2 }, watts: signed(.watts), averageWatts: signed(.averageWatts),
            beatsPerMinute: places[.beats].map { bytes.number($0) }.flatMap { $0 == 0 ? nil : $0 })
    }

    struct Walk {
        /// Where each figure is that could be found for certain.
        var places: [Figure: Range<Int>] = [:]
        /// Where the walk ended: at the end, or at the first figure it could not place.
        var end = 2
        /// What the flags promise, found or not.
        var promised: Set<Figure> = []
    }

    static func walk(_ fields: [Field], in bytes: [UInt8]) throws(MachineByteError) -> Walk {
        guard bytes.count >= 2 else { throw .tooShort(expected: 2, got: bytes.count) }
        let flags = bytes.number(0..<2)
        let there = fields.filter { flags >> $0.bit & 1 == ($0.isThereWhenClear ? 0 : 1) }
        let missing = there.reduce(2) { $0 + $1.bytes } - bytes.count
        // One byte short is a resistance of one byte. Any shorter, and nothing
        // from the resistance on can be placed.
        let resistanceBytes = missing <= 0 ? 2 : missing == 1 ? 1 : 0
        var walk = Walk(promised: Set(there.map(\.figure)))
        for field in there {
            let length = field.figure == .resistance ? resistanceBytes : field.bytes
            guard length > 0, walk.end + length <= bytes.count else { break }
            walk.places[field.figure] = walk.end..<walk.end + length
            walk.end += length
        }
        return walk
    }
}
