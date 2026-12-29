import Foundation

/// One of the traveller's files as it was built: the body, the movements, or a
/// thing worn or carried.
///
/// These are the very `.glb` files the bake reads (`design/assets/character`), carried
/// in the app as they are. Nothing is converted on the way, so the traveller on
/// the road, the one in a fight and the one in a still are the same shape
/// because they are the same bytes (decision 37).
struct TravellerModel: Sendable, Equatable {
    /// One surface of it, in one material. Metres; the front is +Z.
    struct Piece: Sendable, Equatable {
        let name: String
        let positions: [SIMD3<Float>]
        /// Where each corner is on the material's picture; empty with none, even
        /// where the file marks the places for one.
        let onPicture: [SIMD2<Float>]
        /// The joints each corner moves with, and how much with each. Empty for
        /// a thing carried whole.
        let joints: [SIMD4<UInt16>]
        let weights: [SIMD4<Float>]
        /// How far each corner has moved when the body has fully grown one way.
        let growth: [String: [SIMD3<Float>]]
        let triangles: [UInt32]
        let material: Int
    }

    struct Material: Sendable, Equatable {
        let name: String
        /// Red, green and blue as they are meant to be seen, 0 to 1.
        let colour: SIMD3<Float>
        let metallic: Float
        let roughness: Float
        /// A PNG laid over it, tinted by the colour.
        let picture: Data?
    }

    struct Joint: Sendable, Equatable {
        let name: String
        /// Always earlier in the list.
        let parent: Int?
        /// Where it is when the body stands at rest, in metres.
        let rest: SIMD3<Double>
    }

    /// A point that a thing is held at.
    struct Socket: Sendable, Equatable {
        let name: String
        let joint: String
        let rest: SIMD3<Double>
    }

    struct Movement: Sendable, Equatable {
        /// Thirty to the second.
        let frames: Int
        /// By joint, a turn for every frame. A joint that is not here keeps still.
        let turns: [String: [TravellerTurn]]
        /// How far the hips are from where they rest, every frame; empty when they stay.
        let hips: [SIMD3<Double>]
        /// How far once through it carries the traveller along the road, in metres.
        let stride: Double

        static let framesPerSecond = 30.0
    }

    let pieces: [Piece]
    let materials: [Material]
    let joints: [Joint]
    let sockets: [Socket]
    let movements: [String: Movement]
    /// What the body need not show where this covers it: its corners, by number.
    let hides: [Int]
    /// Other things this keeps from sight. Only `halo` so far.
    let occludes: [String]

    enum Fault: Error, Equatable { case unreadable(String) }

    init(_ data: Data) throws {
        let file = try GLB(data)
        let marks = file.json.nodes.map { $0.extras?.ironroad }
        let parents = file.parents()

        // The rig is the skin's, or in the file of movements, which has nothing
        // to skin, the nodes marked as joints.
        let bones = file.json.skins?.first?.joints ?? marks.indices.filter { marks[$0]?.role == "joint" }
        var numbers: [Int: Int] = [:]
        var rig: [Joint] = []
        for node in bones {
            let parent = parents[node].flatMap { numbers[$0] }
            guard rig.isEmpty || parent != nil else { throw Fault.unreadable("a joint before its parent") }
            numbers[node] = rig.count
            rig.append(Joint(name: file.json.nodes[node].name ?? "", parent: parent, rest: try file.place(of: node, parents)))
        }
        joints = rig
        sockets = try marks.indices.filter { marks[$0]?.role == "socket" }.map { node in
            Socket(
                name: file.json.nodes[node].name ?? "", joint: marks[node]?.parent ?? "",
                rest: try file.place(of: node, parents))
        }
        materials = try (file.json.materials ?? []).map { source in
            let look = source.pbrMetallicRoughness
            let colour = look?.baseColorFactor ?? [1, 1, 1, 1]
            guard colour.count == 4 else { throw Fault.unreadable("a material's colour") }
            return Material(
                name: source.name ?? "", colour: SIMD3(colour[0], colour[1], colour[2]),
                metallic: look?.metallicFactor ?? 1, roughness: look?.roughnessFactor ?? 1,
                picture: try look?.baseColorTexture.map { try file.picture($0.index) })
        }
        pieces = try file.json.nodes.flatMap { node -> [Piece] in
            guard let number = node.mesh else { return [] }
            guard let mesh = file.json.meshes?[safe: number], !node.isMoved else { throw Fault.unreadable("a mesh") }
            return try mesh.primitives.map { try file.piece($0, name: node.name ?? "", keys: mesh.extras?.targetNames ?? []) }
        }
        let names = file.json.nodes.map { $0.name ?? "" }
        var hipsRest = SIMD3<Double>.zero
        if let hips = rig.first(where: { $0.name == "hips" }) {
            hipsRest = hips.rest - (hips.parent.map { rig[$0].rest } ?? .zero)
        }
        var movements: [String: Movement] = [:]
        for source in file.json.animations ?? [] {
            movements[source.name] = try file.movement(source, names: names, hipsRest: hipsRest)
        }
        self.movements = movements
        // A thing's own facts are written one level further in than the body's.
        let facts = file.json.asset.extras?.ironroad?.ironroad
        hides = facts?.hidden_vertices ?? []
        occludes = facts?.occludes ?? []
        guard pieces.allSatisfy({ $0.material < materials.count }),
              pieces.allSatisfy({ piece in piece.triangles.allSatisfy { Int($0) < piece.positions.count } })
        else { throw Fault.unreadable("a number out of range") }
    }
}

// MARK: - The file itself

/// As much of glTF 2.0's binary form as `tools/character` writes (§1.5): one
/// buffer inside the file, whole triangles, nothing packed or sparse.
private struct GLB {
    typealias Fault = TravellerModel.Fault

    struct JSON: Decodable {
        struct Asset: Decodable {
            struct Extras: Decodable { let ironroad: Outer? }
            struct Outer: Decodable { let ironroad: Facts? }
            struct Facts: Decodable { let hidden_vertices: [Int]?, occludes: [String]? }
            let extras: Extras?
        }
        struct Node: Decodable {
            struct Extras: Decodable { let ironroad: Mark? }
            struct Mark: Decodable { let role: String?, parent: String? }
            let name: String?, children: [Int]?, mesh: Int?, extras: Extras?
            let translation: [Double]?, rotation: [Double]?, scale: [Double]?, matrix: [Double]?

            var isTurned: Bool {
                matrix != nil || (rotation ?? [0, 0, 0, 1]) != [0, 0, 0, 1] || (scale ?? [1, 1, 1]) != [1, 1, 1]
            }
            var isMoved: Bool { isTurned || (translation ?? [0, 0, 0]) != [0, 0, 0] }
        }
        struct Mesh: Decodable {
            struct Extras: Decodable { let targetNames: [String]? }
            let primitives: [Primitive], extras: Extras?
        }
        struct Primitive: Decodable {
            let attributes: [String: Int], indices: Int, material: Int?, mode: Int?, targets: [[String: Int]]?
        }
        struct Material: Decodable {
            struct Look: Decodable {
                let baseColorFactor: [Float]?, metallicFactor: Float?, roughnessFactor: Float?, baseColorTexture: Reference?
            }
            struct Reference: Decodable { let index: Int }
            let name: String?, pbrMetallicRoughness: Look?
        }
        struct Texture: Decodable { let source: Int }
        struct Image: Decodable { let bufferView: Int }
        struct Skin: Decodable { let joints: [Int] }
        struct Animation: Decodable {
            struct Channel: Decodable { let sampler: Int, target: Target }
            struct Target: Decodable { let node: Int, path: String }
            struct Sampler: Decodable { let input: Int, output: Int, interpolation: String? }
            let name: String, channels: [Channel], samplers: [Sampler]
        }
        struct Accessor: Decodable {
            struct Sparse: Decodable { let count: Int }
            let bufferView: Int, byteOffset: Int?, componentType: Int, count: Int, type: String
            let normalized: Bool?, sparse: Sparse?
        }
        struct View: Decodable { let byteOffset: Int?, byteLength: Int, byteStride: Int? }

        let asset: Asset, nodes: [Node], meshes: [Mesh]?, materials: [Material]?, textures: [Texture]?, images: [Image]?
        let skins: [Skin]?, animations: [Animation]?, accessors: [Accessor], bufferViews: [View]
    }

    let json: JSON
    private let binary: Data

    init(_ data: Data) throws {
        // Counted from nought, whatever it was cut from.
        let data = Data(data)
        func number(_ at: Int) -> Int {
            data.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: at, as: UInt32.self))) }
        }
        guard data.count >= 28, number(0) == 0x4654_6C67, number(4) == 2, number(8) == data.count,
              number(16) == 0x4E4F_534A
        else { throw Fault.unreadable("not a glTF file") }
        let end = 20 + number(12)
        guard end + 8 <= data.count, number(end + 4) == 0x004E_4942, end + 8 + number(end) <= data.count else {
            throw Fault.unreadable("cut short")
        }
        json = try JSONDecoder().decode(JSON.self, from: data[20..<end])
        binary = Data(data[(end + 8)..<(end + 8 + number(end))])
        var named: [Int] = json.nodes.flatMap { $0.children ?? [] }
        for skin in json.skins ?? [] { named += skin.joints }
        for animation in json.animations ?? [] { named += animation.channels.map(\.target.node) }
        guard named.allSatisfy(json.nodes.indices.contains) else { throw Fault.unreadable("a node that is not there") }
    }

    func parents() -> [Int?] {
        var parents = [Int?](repeating: nil, count: json.nodes.count)
        for (index, node) in json.nodes.enumerated() { for child in node.children ?? [] { parents[child] = index } }
        return parents
    }

    /// Where a joint or socket is at rest. Every one stands square to the world
    /// (§1.3) but the shield's socket, whose own turn moves nothing below it.
    func place(of node: Int, _ parents: [Int?]) throws -> SIMD3<Double> {
        var place = SIMD3<Double>.zero
        var next: Int? = node
        var steps = 0
        while let index = next {
            let source = json.nodes[index]
            steps += 1
            guard index == node || !source.isTurned, source.matrix == nil, steps <= json.nodes.count else {
                throw Fault.unreadable("a joint that does not rest square")
            }
            if let move = source.translation {
                guard move.count == 3 else { throw Fault.unreadable("a place") }
                place += SIMD3(move[0], move[1], move[2])
            }
            next = parents[index]
        }
        return place
    }

    func piece(_ source: JSON.Primitive, name: String, keys: [String]) throws -> TravellerModel.Piece {
        guard (source.mode ?? 4) == 4, let place = source.attributes["POSITION"] else { throw Fault.unreadable("a surface") }
        let positions = try vectors(place)
        // Most things worn are marked for a picture that has not been painted.
        // Until it is, the grain of the stuff goes where a place on it would, and
        // a place would be taken for grain: rust down one whole side of a cuirass.
        let material = source.material ?? 0
        let picture = json.materials?[safe: material]?.pbrMetallicRoughness?.baseColorTexture
        let places = picture == nil ? nil : source.attributes["TEXCOORD_0"]
        let onPicture = try places.map { try floats($0, "VEC2") } ?? []
        let joints = try source.attributes["JOINTS_0"].map { try wholes($0, "VEC4") } ?? []
        let weights = try source.attributes["WEIGHTS_0"].map { try floats($0, "VEC4") } ?? []
        let targets = source.targets ?? []
        let triangles = try wholes(source.indices, "SCALAR")
        guard targets.count == keys.count, joints.count == weights.count, triangles.count.isMultiple(of: 3),
              onPicture.isEmpty || onPicture.count == positions.count * 2,
              joints.isEmpty || joints.count == positions.count * 4
        else { throw Fault.unreadable("a surface") }
        let growth = try zip(keys, targets).map { key, target in
            guard let moves = target["POSITION"] else { throw Fault.unreadable("a way of growing") }
            return (key, try vectors(moves))
        }
        guard growth.allSatisfy({ $0.1.count == positions.count }) else { throw Fault.unreadable("a way of growing") }
        // Each on its own, with its type said: an Intel Mac's compiler gives up on them in one expression.
        let pictured: [SIMD2<Float>] = stride(from: 0, to: onPicture.count, by: 2).map { (at: Int) -> SIMD2<Float> in
            SIMD2<Float>(onPicture[at], onPicture[at + 1])
        }
        let jointed: [SIMD4<UInt16>] = stride(from: 0, to: joints.count, by: 4).map { (at: Int) -> SIMD4<UInt16> in
            SIMD4<UInt16>(UInt16(joints[at]), UInt16(joints[at + 1]), UInt16(joints[at + 2]), UInt16(joints[at + 3]))
        }
        let weighted: [SIMD4<Float>] = stride(from: 0, to: weights.count, by: 4).map { (at: Int) -> SIMD4<Float> in
            SIMD4<Float>(weights[at], weights[at + 1], weights[at + 2], weights[at + 3])
        }
        let grown: [String: [SIMD3<Float>]] = Dictionary(growth, uniquingKeysWith: { first, _ in first })
        return TravellerModel.Piece(name: name, positions: positions, onPicture: pictured, joints: jointed, weights: weighted,
                                    growth: grown, triangles: triangles, material: material)
    }

    func picture(_ texture: Int) throws -> Data {
        guard let image = json.textures?[safe: texture]?.source, let view = json.images?[safe: image]?.bufferView,
              let bytes = json.bufferViews[safe: view], (bytes.byteOffset ?? 0) + bytes.byteLength <= binary.count
        else { throw Fault.unreadable("a picture") }
        return Data(binary[(bytes.byteOffset ?? 0)..<((bytes.byteOffset ?? 0) + bytes.byteLength)])
    }

    func movement(_ source: JSON.Animation, names: [String], hipsRest: SIMD3<Double>) throws -> TravellerModel.Movement {
        var turns: [String: [TravellerTurn]] = [:]
        var hips: [SIMD3<Double>] = []
        var road: [SIMD3<Double>] = []
        var frames = 0
        for channel in source.channels {
            guard let sampler = source.samplers[safe: channel.sampler], (sampler.interpolation ?? "LINEAR") == "LINEAR" else {
                throw Fault.unreadable("a movement")
            }
            let joint = names[channel.target.node]
            switch (channel.target.path, joint) {
            case ("rotation", _):
                let numbers = try floats(sampler.output, "VEC4").map(Double.init)
                turns[joint] = stride(from: 0, to: numbers.count, by: 4).map { at in
                    TravellerTurn(x: numbers[at], y: numbers[at + 1], z: numbers[at + 2], w: numbers[at + 3]).tidied
                }
                frames = max(frames, numbers.count / 4)
            case ("translation", "hips"):
                hips = try vectors(sampler.output).map { SIMD3<Double>($0) - hipsRest }
            case ("translation", "root"):
                road = try vectors(sampler.output).map { SIMD3<Double>($0) }
            default:
                throw Fault.unreadable("a movement of \(joint)")
            }
        }
        guard frames > 1, turns.values.allSatisfy({ $0.count == frames }), hips.isEmpty || hips.count == frames,
              road.isEmpty || road.count == frames
        else { throw Fault.unreadable("a movement") }
        // The last frame is one short of the whole way round.
        let once = (road.last?.z ?? 0) * Double(frames) / Double(frames - 1)
        return TravellerModel.Movement(frames: frames, turns: turns, hips: hips, stride: once)
    }

    // MARK: Numbers

    private static let widths = ["SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4]
    private static let sizes = [5121: 1, 5123: 2, 5125: 4, 5126: 4]

    private struct Span {
        /// The first byte of it, how many numbers are in it and what kind they are.
        let from: Int, count: Int, kind: Int
    }

    private func span(_ index: Int, _ type: String) throws -> Span {
        guard let list = json.accessors[safe: index], list.type == type, list.sparse == nil, list.normalized != true,
              let width = Self.widths[type], let size = Self.sizes[list.componentType],
              let view = json.bufferViews[safe: list.bufferView], view.byteStride == nil, list.count >= 0
        else { throw Fault.unreadable("a list of numbers") }
        let from = (view.byteOffset ?? 0) + (list.byteOffset ?? 0)
        guard from >= 0, from + list.count * width * size <= binary.count else { throw Fault.unreadable("a list cut short") }
        return Span(from: from, count: list.count * width, kind: list.componentType)
    }

    private func floats(_ index: Int, _ type: String) throws -> [Float] {
        let span = try self.span(index, type)
        guard span.kind == 5126 else { throw Fault.unreadable("a list of numbers") }
        return binary.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> [Float] in
            (0..<span.count).map { at in
                Float(bitPattern: UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: span.from + at * 4, as: UInt32.self)))
            }
        }
    }

    private func vectors(_ index: Int) throws -> [SIMD3<Float>] {
        let numbers = try floats(index, "VEC3")
        return stride(from: 0, to: numbers.count, by: 3).map { SIMD3(numbers[$0], numbers[$0 + 1], numbers[$0 + 2]) }
    }

    private func wholes(_ index: Int, _ type: String) throws -> [UInt32] {
        let span = try self.span(index, type)
        guard span.kind != 5126 else { throw Fault.unreadable("a list of whole numbers") }
        return binary.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> [UInt32] in
            (0..<span.count).map { at in
                switch span.kind {
                case 5121: UInt32(bytes[span.from + at])
                case 5123: UInt32(UInt16(littleEndian: bytes.loadUnaligned(fromByteOffset: span.from + at * 2, as: UInt16.self)))
                default: UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: span.from + at * 4, as: UInt32.self))
                }
            }
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
