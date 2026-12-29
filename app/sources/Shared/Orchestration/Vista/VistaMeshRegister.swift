import Foundation
import IronroadCore

/// The approved models there are, by asset id, and what to draw for one there
/// is not. Art arrives by adding a file and a row to `WorldMeshes/WorldMeshes.json`;
/// no code changes. A row that is wrong is left out and named, never guessed at.
struct VistaMeshRegister: Sendable, Equatable {
    struct Entry: Codable, Sendable, Equatable {
        /// The id a `WorldThing` or a growth asks for, such as `tree_moor_02`.
        let asset: String
        /// Its file in the same folder.
        let file: String
        /// How tall the model is as made, in millimetres. It is scaled evenly
        /// from this to the height of the thing it stands for.
        let heightMM: Int
        let triangles: Int
        /// How many separate materials, each of which is drawn on its own.
        let materials: Int
        /// Where the decision to use it is written down.
        let approvedIn: String
    }

    private struct File: Codable {
        let version: Int
        let meshes: [Entry]
    }

    enum Fault: Error, Equatable {
        case unreadable
        case version(Int)
    }

    static let version = 1
    private let entries: [String: Entry]
    /// Rows left out, and why, for the review screen and the tests.
    let refused: [String]

    static let empty = VistaMeshRegister(entries: [])

    init(manifest: Data) throws(Fault) {
        guard let file = try? JSONDecoder().decode(File.self, from: manifest) else { throw .unreadable }
        guard file.version == Self.version else { throw .version(file.version) }
        self.init(entries: file.meshes)
    }

    private init(entries rows: [Entry]) {
        var entries: [String: Entry] = [:]
        var refused: [String] = []
        for row in rows {
            if let reason = Self.fault(in: row, isRepeat: entries[row.asset] != nil) {
                refused.append("\(row.asset): \(reason)")
            } else {
                entries[row.asset] = row
            }
        }
        self.entries = entries
        self.refused = refused
    }

    var count: Int { entries.count }
    var files: [String] { entries.values.map(\.file) }
    func entry(for asset: String) -> Entry? { entries[asset] }

    /// The model for a thing as it is just now. One that has been opened has its
    /// own, such as `chest_open`, and is drawn shut until somebody makes it.
    func asset(for thing: WorldThing) -> String {
        let open = "\(thing.asset)_open"
        return thing.state == .open && entries[open] != nil ? open : thing.asset
    }

    private static func fault(in row: Entry, isRepeat: Bool) -> String? {
        if isRepeat { return "listed twice" }
        if row.approvedIn.isEmpty { return "no decision named" }
        if row.heightMM <= 0 { return "no height" }
        // A file name, never a path out of the folder.
        if row.file.contains("/") || !row.file.hasSuffix(".usdz") { return "not a usdz file in the folder" }
        if row.materials < 1 || row.materials > 3 { return "\(row.materials) materials" }
        guard let limit = triangleLimit(asset: row.asset) else { return "nothing asks for it" }
        if row.triangles < 1 || row.triangles > limit { return "\(row.triangles) triangles, limit \(limit)" }
        return nil
    }

    /// The most triangles each kind may have: the world contract's number for a
    /// kind it names, and for growth, of which there are thousands, a handful.
    static func triangleLimit(asset: String) -> Int? {
        let growth = WorldGroundTile.Scatter.Kind.allCases.map(\.rawValue)
        if growth.contains(where: { asset.hasPrefix($0 + "_") }) { return 24 }
        if asset.hasPrefix("boss_") { return 6_000 }
        if VistaMark.allCases.contains(where: { $0.asset == asset }) { return 300 }
        // Before the species: the smith's anvil shares its name with a boss,
        // whose model is `boss_anvil`.
        if let kind = WorldThing.Kind(rawValue: asset) { return triangleLimit(kind) }
        // A monster and what grows at a stop are asked for by their own names.
        if SpeciesRegistry.species(SpeciesID(rawValue: asset)) != nil { return triangleLimit(.monster) }
        if GatherTables.table(asset) != nil { return triangleLimit(.yield) }
        let word = asset.prefix { $0 != "_" }
        return WorldThing.Kind(rawValue: String(word)).map(triangleLimit)
    }

    static func triangleLimit(_ kind: WorldThing.Kind) -> Int {
        switch kind {
        case .tree: 1_500
        case .rock: 800
        case .ruin: 4_000
        case .structure, .stall, .gate, .anvil: 3_000
        case .marker, .trailStone: 200
        case .light: 300
        case .fire, .bedroll, .chest, .cairn, .pile, .yield: 600
        case .creature, .monster, .smith, .pedlar, .pilgrim, .sentry: 1_200
        case .boss: 6_000
        }
    }
}

extension WorldGroundTile.Scatter {
    /// The model this asks for: `grass_0` to `pebble_2`.
    var asset: String { "\(kind.rawValue)_\(look)" }
}

/// What a plain block stands in for, told by its colour alone.
enum VistaBlock {
    static func colour(of kind: WorldThing.Kind) -> WorldTint {
        switch kind {
        case .tree: WorldTint(58, 84, 52)
        case .rock, .cairn: WorldTint(122, 120, 114)
        case .ruin: WorldTint(134, 124, 108)
        case .structure, .stall, .gate: WorldTint(112, 82, 52)
        case .marker, .trailStone: WorldTint(150, 138, 112)
        case .light, .fire: WorldTint(226, 142, 58)
        case .bedroll, .chest, .pile, .yield: WorldTint(140, 104, 62)
        case .anvil: WorldTint(74, 78, 84)
        case .creature, .monster, .boss: WorldTint(118, 58, 50)
        case .smith, .pedlar, .pilgrim, .sentry: WorldTint(92, 96, 128)
        }
    }

    static func colour(of kind: WorldGroundTile.Scatter.Kind) -> WorldTint {
        switch kind {
        case .grass: WorldTint(108, 122, 66)
        case .flower: WorldTint(206, 176, 84)
        case .shrub: WorldTint(76, 98, 56)
        case .pebble: WorldTint(136, 130, 118)
        }
    }

    /// Half as wide as the thing reaches.
    static func halfWidth(of thing: WorldThing) -> Float { Float(max(thing.radiusMM, thing.spreadMM)) / 1000 }

    static func halfWidth(of growth: WorldGroundTile.Scatter) -> Float {
        let part: Float = switch growth.kind {
        case .grass: 0.12
        case .flower: 0.1
        case .shrub: 0.5
        case .pebble: 0.6
        }
        return Float(growth.heightMM) / 1000 * part
    }
}
