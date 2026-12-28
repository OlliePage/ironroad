import Foundation
import IronroadCore

/// What the traveller looks like: the body their levels have made, and what
/// they have on.
struct TravellerDress: Sendable, Hashable {
    let build: TravellerBuild
    /// The model worn in each slot (§2.8). One that nobody has made yet is not
    /// drawn; the traveller goes without rather than not at all.
    let worn: [String: String]

    init(channels: AvatarChannels, worn: [String: String] = [:]) {
        build = TravellerBuild(channels)
        self.worn = worn
    }
}

/// The traveller as one dressed shape, before any light falls on it. Both
/// treatments draw this (decision 37): the one for the world and the one for a
/// fight differ in how it is lit, never in what it is.
struct TravellerFigureMesh: Sendable {
    /// One surface, at rest, and only the corners it uses.
    struct Part: Sendable {
        let name: String
        /// What it belongs to: `body`, a slot (§2.8), or a thing in camp (§2.14).
        let owner: String
        let material: TravellerModel.Material
        let positions: [SIMD3<Float>]
        let normals: [SIMD3<Float>]
        /// Counted down from the top of the picture, as the files have it.
        let onPicture: [SIMD2<Float>]
        let joints: [SIMD4<UInt16>]
        let weights: [SIMD4<Float>]
        let triangles: [UInt32]
    }

    /// A thing that keeps its own shape and goes where one joint goes.
    struct Carried: Sendable {
        let joint: Int
        let parts: [Part]
    }

    /// The body and everything that bends with it.
    let soft: [Part]
    /// What is held or carried whole, by slot or by its name in camp.
    let carried: [String: Carried]
    /// Whether the light of a perfect prayer may be seen above the head (§5).
    let showsHalo: Bool
}

/// Every model the traveller is made of, read once.
struct TravellerWardrobe: Sendable {
    let rig: TravellerRig
    private let body: TravellerModel
    private let things: [String: TravellerModel]

    enum Fault: Error, Equatable { case nothingCalled(String), noBody }

    /// What the traveller carries, or sets down beside them, camp by camp.
    static let campThings = ["pack_worn", "pack_ground", "fire", "bedroll"]

    /// - Parameter read: the file with a name, wherever they are kept.
    init(things names: [String], read: (String) throws -> Data) throws {
        body = try TravellerModel(read("base_body"))
        guard body.pieces.count == 1 else { throw Fault.noBody }
        rig = try TravellerRig(body: body, movements: TravellerModel(read("clips")))
        things = try Dictionary(uniqueKeysWithValues: Set(names + Self.campThings).map { ($0, try TravellerModel(read($0))) })
    }

    // MARK: Dressing

    /// Millimetres a thing worn stands out from the body, so that two of them
    /// never share a surface (§2.8, `depth_mm`).
    static let standsOut: [String: Float] = [
        "head": 7, "cape": 9, "neck": 6, "ammunition": 8, "weapon": 11, "body": 2, "shield": 10, "legs": 1, "hands": 4,
        "feet": 3, "ring": 5,
    ]

    /// The whole figure for one appearance. It takes a few milliseconds and
    /// changes only when a level or a piece of kit does: never while a frame waits.
    func figure(_ dress: TravellerDress) throws -> TravellerFigureMesh {
        let worn = dress.worn.sorted { $0.key < $1.key }.compactMap { slot, id in things[id].map { (slot: slot, thing: $0) } }
        var soft = skin(dress.build, hiding: Set(worn.flatMap { $0.thing.hides }))
        var carried: [String: TravellerFigureMesh.Carried] = [:]
        for (slot, thing) in worn {
            if let socket = thing.sockets.first {
                carried[slot] = try hold(thing, at: socket.name, as: slot)
            } else {
                soft += thing.pieces.map { piece in
                    let out = (Self.standsOut[slot] ?? 0) / 1_000
                    let grown = Self.grown(piece, dress.build)
                    let normals = Self.normals(grown, piece.triangles)
                    return Self.part(
                        piece, owner: slot, thing.materials[piece.material],
                        positions: zip(grown, normals).map { $0 + $1 * out }, normals: normals, triangles: piece.triangles)
                }
            }
        }
        for name in Self.campThings {
            // A cape falls where the pack would be (§5).
            guard let thing = things[name], let socket = thing.sockets.first, name != "pack_worn" || dress.worn["cape"] == nil
            else { continue }
            carried[name] = try hold(thing, at: socket.name, as: name)
        }
        let capeHidesHalo = dress.worn["cape"].flatMap { things[$0] }?.occludes.contains("halo") ?? false
        return TravellerFigureMesh(soft: soft, carried: carried, showsHalo: dress.worn["head"] == nil && !capeHidesHalo)
    }

    private func hold(_ thing: TravellerModel, at socket: String, as owner: String) throws -> TravellerFigureMesh.Carried {
        guard let joint = rig.sockets[socket].flatMap({ rig.number(of: $0.joint) }) else { throw Fault.nothingCalled(socket) }
        return TravellerFigureMesh.Carried(joint: joint, parts: thing.pieces.map { piece in
            Self.part(
                piece, owner: owner, thing.materials[piece.material], positions: piece.positions,
                normals: Self.normals(piece.positions, piece.triangles), triangles: piece.triangles)
        })
    }

    /// The body, without what is out of sight beneath the kit.
    private func skin(_ build: TravellerBuild, hiding hidden: Set<Int>) -> [TravellerFigureMesh.Part] {
        let piece = body.pieces[0]
        let grown = Self.grown(piece, build)
        // Taken before anything is hidden, or the edge of the skin would show at a collar.
        let normals = Self.normals(grown, piece.triangles)
        var plain: [UInt32] = [], marked: [UInt32] = []
        for at in stride(from: 0, to: piece.triangles.count, by: 3) {
            let corners = piece.triangles[at..<(at + 3)]
            if !hidden.isEmpty, corners.allSatisfy({ hidden.contains(Int($0)) }) { continue }
            if Self.isMarked(corners.map { piece.positions[Int($0)] }, build.weathering) { marked += corners } else { plain += corners }
        }
        return [(plain, false), (marked, true)].filter { !$0.0.isEmpty }.map { triangles, isMarked in
            Self.part(piece, owner: "body", build.skin(marked: isMarked), positions: grown, normals: normals, triangles: triangles)
        }
    }

    /// Where the weather has marked the skin: patches a few centimetres across,
    /// more of them the more there has been (§3.7). They are taken from where the
    /// skin rests, so they stay where they are as the traveller moves and grows.
    private static func isMarked(_ corners: [SIMD3<Float>], _ weathering: Double) -> Bool {
        let middle = corners.reduce(SIMD3<Double>.zero) { $0 + SIMD3<Double>($1) } / 3
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for axis in 0..<3 {
            let cell = UInt64(bitPattern: Int64((middle[axis] / 0.04).rounded(.down)))
            for shift in stride(from: UInt64(0), to: 64, by: 8) { hash = (hash ^ ((cell >> shift) & 0xFF)) &* 0x100_0000_01B3 }
        }
        return hash % 1_000 < UInt64((weathering * 1_000).rounded())
    }

    // MARK: Shape

    /// A piece as it is on a body of this build (§3.4.2).
    static func grown(_ piece: TravellerModel.Piece, _ build: TravellerBuild) -> [SIMD3<Float>] {
        var positions = piece.positions
        // Always in one order: sums of fractions depend on it.
        for (key, part) in build.growth(of: piece.growth.keys).sorted(by: { $0.key < $1.key }) where part != 0 {
            guard let moves = piece.growth[key] else { continue }
            let part = Float(part)
            for index in positions.indices { positions[index] += moves[index] * part }
        }
        return positions
    }

    /// Which way each corner faces: the way its triangles do, the larger counting for more.
    static func normals(_ positions: [SIMD3<Float>], _ triangles: [UInt32]) -> [SIMD3<Float>] {
        var normals = [SIMD3<Float>](repeating: .zero, count: positions.count)
        for at in stride(from: 0, to: triangles.count, by: 3) {
            let (a, b, c) = (Int(triangles[at]), Int(triangles[at + 1]), Int(triangles[at + 2]))
            let (u, v) = (positions[b] - positions[a], positions[c] - positions[a])
            let x: Float = u.y * v.z - u.z * v.y
            let y: Float = u.z * v.x - u.x * v.z
            let z: Float = u.x * v.y - u.y * v.x
            let face = SIMD3<Float>(x, y, z)
            normals[a] += face
            normals[b] += face
            normals[c] += face
        }
        return normals.map { normal in
            let length = (normal * normal).sum().squareRoot()
            return length > 1e-12 ? normal / length : SIMD3(0, 1, 0)
        }
    }

    /// Only the corners these triangles use, numbered afresh.
    private static func part(
        _ piece: TravellerModel.Piece, owner: String, _ material: TravellerModel.Material,
        positions: [SIMD3<Float>], normals: [SIMD3<Float>], triangles: [UInt32]
    ) -> TravellerFigureMesh.Part {
        var numbers = [UInt32?](repeating: nil, count: positions.count)
        var kept: [Int] = []
        let renumbered = triangles.map { corner -> UInt32 in
            if let number = numbers[Int(corner)] { return number }
            let number = UInt32(kept.count)
            numbers[Int(corner)] = number
            kept.append(Int(corner))
            return number
        }
        return TravellerFigureMesh.Part(
            name: piece.name, owner: owner, material: material, positions: kept.map { positions[$0] },
            normals: kept.map { normals[$0] }, onPicture: piece.onPicture.isEmpty ? [] : kept.map { piece.onPicture[$0] },
            joints: piece.joints.isEmpty ? [] : kept.map { piece.joints[$0] },
            weights: piece.weights.isEmpty ? [] : kept.map { piece.weights[$0] }, triangles: renumbered)
    }
}
