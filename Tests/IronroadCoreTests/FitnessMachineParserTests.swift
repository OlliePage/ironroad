import Foundation
import Testing
@testable import IronroadCore

@Suite("The common standard for gym machines")
struct FitnessMachineParserTests {
    static let whole = "FF 0A 3A 8C 00 00 6F 00 6F 00 FE 00 FB 00 7B 00 71 1F 00"
    static let strokes = "00 01 00 43 00 00 00 00 00 FF"
    /// These two are worked out by hand, until there is a recording of real ones.
    static let treadmill = "0C 05 B0 04 29 09 00 0F 00 09 00 96 BE 02"
    static let bike = "FE 0B A8 0C B8 0B B4 00 B0 00 4C 36 00 0A 00 D4 00 C9 00 2C 01 58 02 0A 94 81 06"

    @Test("Each figure is found by the flags before it")
    func figures() throws {
        #expect(try FitnessMachineParser.rower(hexBytes(Self.whole)) == MachineReading(
            kind: .rowing, metres: 140, machineSeconds: 31, metresPerSecond: 500.0 / 111, watts: 254, averageWatts: 251, beatsPerMinute: 113))
    }

    @Test("The first flag is backwards, and a distance that was not sent is none")
    func strokesAlone() throws {
        #expect(try FitnessMachineParser.rower(hexBytes(Self.strokes)) == MachineReading(kind: .rowing, cadence: 0))
        #expect(try FitnessMachineParser.rower(hexBytes("00 00 2D 43 00")).cadence == 22.5)
    }

    @Test("A resistance of one byte moves nothing after it")
    func shortResistance() throws {
        let whole = try FitnessMachineParser.rower(hexBytes(Self.whole))
        let short = try FitnessMachineParser.rower(hexBytes(Self.whole.replacing("7B 00", with: "7B")))
        #expect(short == whole)
        #expect(short.beatsPerMinute == 113 && short.machineSeconds == 31)
    }

    @Test("A treadmill's speed is hundredths of a kilometre an hour, and nothing after a pace is trusted")
    func treadmill() throws {
        let whole = try FitnessMachineParser.treadmill(hexBytes(Self.treadmill))
        #expect(whole == MachineReading(kind: .running, metres: 2_345, machineSeconds: 702, metresPerSecond: 1_200.0 / 360, beatsPerMinute: 150))
        let withPace = try FitnessMachineParser.treadmill(hexBytes(Self.treadmill.replacing("0C 05", with: "2C 05")))
        #expect(withPace == MachineReading(kind: .running, metres: 2_345, metresPerSecond: 1_200.0 / 360))
    }

    @Test("A bike's watts and heart rate are found whichever width its resistance has")
    func resistanceOneOrTwoBytes() throws {
        let whole = try FitnessMachineParser.indoorBike(hexBytes(Self.bike))
        #expect(whole == MachineReading(kind: .cycling, metres: 13_900, machineSeconds: 1_665, metresPerSecond: 9, cadence: 90, watts: 212,
                                        averageWatts: 201, beatsPerMinute: 148))
        #expect(try FitnessMachineParser.indoorBike(hexBytes(Self.bike.replacing("0A 00", with: "0A"))) == whole)
        let cut = try FitnessMachineParser.indoorBike(Array(hexBytes(Self.bike).prefix(20)))
        #expect(cut == MachineReading(kind: .cycling, metres: 13_900, metresPerSecond: 9, cadence: 90))
    }

    @Test("A message cut short gives what is certain and nothing after it")
    func cutShort() throws {
        let cut = try FitnessMachineParser.rower(Array(hexBytes(Self.whole).prefix(15)))
        #expect(cut == MachineReading(kind: .rowing, metres: 140, metresPerSecond: 500.0 / 111, watts: 254, averageWatts: 251))
        #expect(throws: MachineByteError.tooShort(expected: 2, got: 1)) { try FitnessMachineParser.rower([0xFF]) }
    }

    @Test("Standing still and pulling backwards are read as they are, and no heart rate is none")
    func edges() throws {
        // Pace 0, −5 watts, heart rate 0.
        let still = try FitnessMachineParser.rower(hexBytes("29 02 00 00 FB FF 00"))
        #expect(still == MachineReading(kind: .rowing, metresPerSecond: 0, watts: -5))
        #expect(!still.isMoving)
        #expect(try FitnessMachineParser.rower(hexBytes(Self.whole)).isMoving)
    }

    @Test("Every message of a real piece is read")
    func recording() throws {
        let readings = try MachineRecording().readings(.rowerData).map(\.reading)
        #expect(readings.count == 150 && readings.count { $0.metres != nil } == 75 && readings.count { $0.cadence != nil } == 75)
        #expect(readings.compactMap(\.metres).max() == 253 && readings.compactMap(\.beatsPerMinute).allSatisfy { (80...145).contains($0) })
    }
}

@Suite("One reading from a machine's several messages")
struct MachineMergerTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("A distance is joined to what the others said in the last three seconds", arguments: [(1.0, true), (2.9, true), (4, false)])
    func joins(age: Double, isKept: Bool) throws {
        var merger = MachineMerger()
        #expect(try merger.take(FitnessMachineParser.rower(hexBytes(FitnessMachineParserTests.strokes)), at: start) == nil)
        let whole = try FitnessMachineParser.rower(hexBytes(FitnessMachineParserTests.whole))
        let merged = merger.take(whole, at: start.addingTimeInterval(age))
        let reading = try #require(merged)
        #expect(reading.metres == 140 && reading.watts == 254 && reading.cadence == (isKept ? 0 : nil))
    }

    @Test("A Concept2's three messages make one, by the newest of each")
    func concept2() throws {
        var merger = MachineMerger()
        #expect(merger.take(MachineReading(kind: .rowing, metresPerSecond: 3, cadence: 20), at: start) == nil)
        #expect(merger.take(MachineReading(averageWatts: 180), at: start.addingTimeInterval(0.1)) == nil)
        #expect(merger.take(MachineReading(kind: .rowing, metresPerSecond: 4, cadence: 24), at: start.addingTimeInterval(0.5)) == nil)
        #expect(merger.take(MachineReading(phase: .moving, metres: 12.5, machineSeconds: 4), at: start.addingTimeInterval(0.6))
                == MachineReading(kind: .rowing, phase: .moving, metres: 12.5, machineSeconds: 4, metresPerSecond: 4, cadence: 24, averageWatts: 180))
    }
}
