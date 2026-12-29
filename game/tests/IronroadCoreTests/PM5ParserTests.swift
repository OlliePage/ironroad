import Foundation
import Testing
@testable import IronroadCore

@Suite("A Concept2 monitor's own messages")
struct PM5ParserTests {
    private static let general = "50 46 00 0E 1C 00 05 00 0C 00 01 00 00 00 50 46 00 00 7C"
    private static let status1 = "50 46 00 EE 0F 16 FF 16 30 F7 30 00 00 00 00 00 00"
    private static let status2 = "60 EA 00 00 C9 00 B4 00 00 00 00 00 00 00 00 00 00 00 00 00"

    private func read(_ from: MachineCharacteristic, _ hex: String) throws -> MachineReading {
        try PM5Parser.read(MachinePacket(from: from, bytes: hexBytes(hex)))
    }

    @Test("Time, distance and what it is doing")
    func general() throws {
        #expect(try read(.pm5General, Self.general) == MachineReading(phase: .finished, metres: 718.2, machineSeconds: 180))
    }

    @Test("Speed, strokes and the kind of machine, with no heart rate as none and never as nought")
    func status1() throws {
        #expect(try read(.pm5Status1, Self.status1) == MachineReading(kind: .rowing, metresPerSecond: 4.078, cadence: 22))
        #expect(try read(.pm5Status1, "50 46 00 EE 0F 16 8D 16 30 F7 30 00 00 00 00 00 80")
                == MachineReading(kind: .skiing, metresPerSecond: 4.078, cadence: 22, beatsPerMinute: 141))
    }

    @Test("Average watts")
    func status2() throws {
        #expect(try read(.pm5Status2, Self.status2) == MachineReading(averageWatts: 201))
    }

    @Test("Every state and every type of machine in Concept2's list", arguments: 0...255 as ClosedRange<UInt8>)
    func lists(value: UInt8) throws {
        var general = hexBytes(Self.general), status = hexBytes(Self.status1)
        (general[8], status[16]) = (value, value)
        let phases: [MachinePhase: [UInt8]] = [.ready: [0, 13], .moving: [1, 4, 5], .resting: [2, 3, 6, 7, 8, 9], .finished: [10, 11, 12]]
        let kinds: [MachineKind: [UInt8]] = [.rowing: [0, 1, 2, 3, 4, 5, 6, 7, 8, 16, 17, 18, 19, 20, 32, 224], .skiing: [128, 143, 225],
                                             .cycling: [192, 193, 194, 207, 226]]
        let phase = phases.first { $0.value.contains(value) }?.key ?? .unknown
        let kind = kinds.first { $0.value.contains(value) }?.key
        #expect(try PM5Parser.read(MachinePacket(from: .pm5General, bytes: general)).phase == phase)
        #expect(try PM5Parser.read(MachinePacket(from: .pm5Status1, bytes: status)).kind == kind)
    }

    @Test("Every message of a real piece is read, and agrees with the file's own figures")
    func recording() throws {
        let recording = try MachineRecording()
        let general = try recording.readings(.pm5General), status = try recording.readings(.pm5Status1)
        #expect(recording.lines.count == 457 && general.count == 154 && status.count == 153)
        for (line, reading) in general {
            #expect(reading.machineSeconds == line.elapsed_s && reading.metres == line.distance_m)
        }
        for (line, reading) in status {
            #expect(reading.metresPerSecond == line.speed_mps && reading.cadence == line.sr && reading.kind == .rowing)
        }
    }

    @Test("A monitor of 2015, which does not say what sort of machine it is on, is read as well")
    func beforeTheType() throws {
        #expect(try read(.pm5Status1, String(Self.status1.dropLast(3))) == MachineReading(metresPerSecond: 4.078, cadence: 22))
    }

    @Test("A message cut short is refused whole, and a longer one is read")
    func lengths() throws {
        #expect(throws: MachineByteError.tooShort(expected: 19, got: 18)) { try read(.pm5General, String(Self.general.dropLast(3))) }
        #expect(throws: MachineByteError.tooShort(expected: 16, got: 15)) { try read(.pm5Status1, String(Self.status1.dropLast(6))) }
        #expect(throws: MachineByteError.tooShort(expected: 20, got: 19)) { try read(.pm5Status2, String(Self.status2.dropLast(3))) }
        #expect(try read(.pm5General, Self.general + " 01") == read(.pm5General, Self.general))
    }
}
