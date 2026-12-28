import Foundation
import Testing
@testable import IronroadCore

/// A piece of 3 × 250 m on a real Concept2 monitor, as it was sent, from
/// github.com/john-occasionally-blogs/VirtualPM5 (Apache 2.0, the licence is
/// beside it). The first line is a note. It was not kept whole: about half a
/// minute is missing here and there, as after a dropped link.
struct MachineRecording {
    struct Line: Decodable {
        let char: String
        let hex: String
        /// What the monitor's owner's own app made of the same bytes.
        let elapsed_s: Double?
        let distance_m: Double?
        let speed_mps: Double?
        let sr: Double?

        var packet: MachinePacket {
            get throws {
                let from: MachineCharacteristic = switch char {
                case "CE060031": .pm5General
                case "CE060032": .pm5Status1
                case "FTMS-2AD1": .rowerData
                default: throw CocoaError(.coderInvalidValue)
                }
                return MachinePacket(from: from, bytes: hexBytes(hex))
            }
        }
    }

    let lines: [Line]

    init() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/machines/pm5-piece-250m.jsonl")
        let data = try Data(contentsOf: file)
        #expect(SHA256.hexDigest(Array(data)) == "8b0ab4f2fe77d8e552bdff71c2ba2e594141bba20ceca64e8f562487cbb5034c")
        lines = try data.split(separator: 0x0A).dropFirst().map { try JSONDecoder().decode(Line.self, from: $0) }
    }

    func readings(_ from: MachineCharacteristic) throws -> [(line: Line, reading: MachineReading)] {
        try lines.filter { try $0.packet.from == from }.map { try ($0, PM5Parser.read($0.packet)) }
    }
}

/// "50 46 00" as three bytes.
func hexBytes(_ hex: String) -> [UInt8] { hex.split(separator: " ").compactMap { UInt8($0, radix: 16) } }
