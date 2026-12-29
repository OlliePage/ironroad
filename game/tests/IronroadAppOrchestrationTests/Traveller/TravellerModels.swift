import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

/// The traveller's files as they are in the repository, and what the bake makes
/// of them (`tools/character/scripts/export_live_traveller.py`).
enum TravellerModels {
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// Whatever has a finished model, so that a new one is tested as it arrives.
    static let garments = made("garments")
    static let props = made("props")
    static let all = ["base_body", "clips"] + garments + props

    private static func made(_ folder: String) -> [String] {
        let folder = root.appendingPathComponent("design/assets/character/\(folder)")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { FileManager.default.fileExists(atPath: folder.appendingPathComponent("\($0)/\($0).glb").path) }.sorted()
    }

    static func data(_ name: String) throws -> Data {
        let folder = garments.contains(name) ? "garments/\(name)" : props.contains(name) ? "props/\(name)" : "body"
        return try Data(contentsOf: root.appendingPathComponent("design/assets/character/\(folder)/\(name).glb"))
    }

    static let wardrobe = Result { try TravellerWardrobe(things: garments + props, read: data) }
    static let bake = Result {
        try JSONDecoder().decode(
            Bake.self, from: Data(contentsOf: root.appendingPathComponent("game/tests/Fixtures/avatar/live-traveller.json")))
    }

    struct Bake: Decodable, Sendable {
        struct Joint: Decodable, Sendable { let name: String, parent: String?, rest: [Double] }
        struct Socket: Decodable, Sendable { let name: String, joint: String, rest: [Double] }
        struct Shape: Decodable, Sendable {
            let owner: String, name: String, corners: [Int], positions: [[Double]], normals: [[Double]]
        }
        struct Moment: Decodable, Sendable {
            struct Skinned: Decodable, Sendable { let owner: String, name: String, positions: [[Double]] }
            let movement: String, frame: Int, turns: [[Double]], places: [[Double]], skinned: [Skinned]
            let sockets: [String: [Double]]
        }
        struct Appearance: Decodable, Sendable, CustomTestStringConvertible {
            let name: String, levels: [String: Int], worn: [String: String], bodyTriangles: Int, markedTriangles: Int
            let stride: Double, shapes: [Shape], moments: [Moment]

            var testDescription: String { name }
            var dress: TravellerDress {
                let known = Dictionary(uniqueKeysWithValues: levels.compactMap { name, level in Skill(rawValue: name).map { ($0, level) } })
                return TravellerDress(channels: AvatarChannels(levels: known), worn: worn)
            }

            /// The mesh a shape was taken from.
            func piece(_ owner: String, _ name: String) throws -> TravellerModel.Piece? {
                let file = owner == "body" && name == "body" ? "base_body" : worn[owner]
                return try file.flatMap { try TravellerModel(data($0)).pieces.first { $0.name == name } }
            }
        }
        struct Seen: Decodable, Sendable { let from: Int, seen: [String] }
        let joints: [Joint], sockets: [Socket], movements: [String: Int], standsOut: [String: Float], corners: Int
        let camp: [String: [Seen]], appearances: [Appearance]
    }
}

extension SIMD3<Double> {
    init(_ numbers: [Double]) { self.init(numbers[0], numbers[1], numbers[2]) }

    /// How far apart two points are along the axis where they differ most.
    func apart(from other: SIMD3<Double>) -> Double {
        let gap = self - other
        return Swift.max(abs(gap.x), abs(gap.y), abs(gap.z))
    }
}
