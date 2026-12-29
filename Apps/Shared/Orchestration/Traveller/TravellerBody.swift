import Foundation
import IronroadCore

/// What the traveller looks like: the body their levels have made, and what
/// they have on.
struct TravellerDress: Sendable, Hashable {
    let build: TravellerBuild
    /// The model worn in each slot (§2.8). One that nobody has made yet is not
    /// drawn; the traveller goes without rather than not at all.
    let worn: [String: String]
    /// Where the skin is drawn as something else, for want of a garment.
    let painted: [TravellerZone: TravellerStuff]

    init(channels: AvatarChannels, worn: [String: String] = [:], painted: [TravellerZone: TravellerStuff] = [:]) {
        build = TravellerBuild(channels)
        self.worn = worn
        self.painted = painted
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
        /// How dark or light the stuff is at each corner, from 0 to 1, so that
        /// none of it is one flat colour. It keeps its place as the body moves.
        let grain: [Float]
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
    /// How whatever is worn lies on the body, for each thing that bends with it.
    private let layers: [String: TravellerLayers]

    enum Fault: Error, Equatable { case nothingCalled(String), noBody }

    /// What the traveller carries, or sets down beside them, camp by camp.
    static let campThings = ["pack_worn", "pack_ground", "fire", "bedroll"]

    /// - Parameter read: the file with a name, wherever they are kept.
    init(things names: [String], read: (String) throws -> Data) throws {
        let body = try TravellerModel(read("base_body"))
        guard body.pieces.count == 1 else { throw Fault.noBody }
        self.body = body
        rig = try TravellerRig(body: body, movements: TravellerModel(read("clips")))
        let things = try Dictionary(uniqueKeysWithValues: Set(names + Self.campThings).map { ($0, try TravellerModel(read($0))) })
        self.things = things
        let bends = things.filter { thing in thing.value.sockets.isEmpty && thing.value.pieces.allSatisfy { !$0.joints.isEmpty } }
        layers = bends.mapValues { TravellerLayers(body: body.pieces[0], garment: $0.pieces) }
    }

    /// Whether the body has a face. The stand-in has none, and shows it only
    /// from behind. A face comes painted, on a picture laid over the skin.
    var hasFace: Bool { body.materials.contains { $0.picture != nil } }

    /// Whether there is a finished model by this name.
    func has(_ name: String) -> Bool { things[name] != nil }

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
        let laid = self.laid(dress)
        let worn = dress.worn.sorted { $0.key < $1.key }.compactMap { slot, id in things[id].map { (slot: slot, thing: $0) } }
        var soft = skin(dress, laid.skin, hiding: Set(worn.flatMap { $0.thing.hides }))
        var carried: [String: TravellerFigureMesh.Carried] = [:]
        for (slot, thing) in worn {
            if let socket = thing.sockets.first {
                carried[slot] = try hold(thing, at: socket.name, as: slot)
            } else {
                soft += zip(thing.pieces, laid.worn[slot] ?? []).map { piece, layer in
                    Self.part(
                        piece, owner: slot, thing.materials[piece.material], positions: layer.positions, normals: layer.normals,
                        triangles: piece.triangles, joints: layer.joints, weights: layer.weights)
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

    /// The body at this build and, slot by slot, every piece of what bends with
    /// it, each where it lies. In camp and in hand nothing lies on anything.
    func laid(_ dress: TravellerDress) -> (skin: TravellerLayers.Layer, worn: [String: [TravellerLayers.Layer]]) {
        func layer(_ piece: TravellerModel.Piece, out: Float) -> TravellerLayers.Layer {
            let grown = Self.grown(piece, dress.build)
            // Taken before anything is hidden, or the edge of the skin would show at a collar.
            let normals = Self.normals(grown, piece.triangles)
            return TravellerLayers.Layer(piece, positions: zip(grown, normals).map { $0 + $1 * out }, normals: normals)
        }
        var skin = layer(body.pieces[0], out: 0)
        var worn: [String: [TravellerLayers.Layer]] = [:]
        for (slot, id) in dress.worn.sorted(by: { $0.key < $1.key }) {
            guard let thing = things[id], let lies = layers[id] else { continue }
            let out = (Self.standsOut[slot] ?? 0) / 1_000
            var all = [skin] + thing.pieces.map { layer($0, out: out) }
            lies.lay(&all)
            skin = all[0]
            worn[slot] = zip(thing.pieces, all.dropFirst()).map { piece, laid in
                var laid = laid
                // What was lifted faces another way than it did.
                laid.normals = Self.normals(laid.positions, piece.triangles)
                return laid
            }
        }
        return (skin, worn)
    }

    private func hold(_ thing: TravellerModel, at socket: String, as owner: String) throws -> TravellerFigureMesh.Carried {
        guard let joint = rig.sockets[socket].flatMap({ rig.number(of: $0.joint) }) else { throw Fault.nothingCalled(socket) }
        return TravellerFigureMesh.Carried(joint: joint, parts: thing.pieces.map { piece in
            Self.part(
                piece, owner: owner, thing.materials[piece.material], positions: piece.positions,
                normals: Self.normals(piece.positions, piece.triangles), triangles: piece.triangles)
        })
    }

    private enum Finish: Hashable { case skin(marked: Bool), painted(TravellerStuff) }

    /// The body, without what is out of sight beneath the kit.
    private func skin(_ dress: TravellerDress, _ laid: TravellerLayers.Layer, hiding hidden: Set<Int>) -> [TravellerFigureMesh.Part] {
        let piece = body.pieces[0]
        let hem = dress.worn["body"].flatMap { layers[$0]?.hem }
        var triangles: [Finish: [UInt32]] = [:]
        for at in stride(from: 0, to: piece.triangles.count, by: 3) {
            let corners = piece.triangles[at..<(at + 3)]
            if !hidden.isEmpty, corners.allSatisfy({ hidden.contains(Int($0)) }) { continue }
            let middle = corners.reduce(SIMD3<Double>.zero) { $0 + SIMD3<Double>(piece.positions[Int($1)]) } / 3
            let stuff = TravellerZone.at(middle, among: dress.painted.keys, beneath: hem).flatMap { dress.painted[$0] }
            let finish = stuff.map(Finish.painted) ?? .skin(marked: Self.isMarked(middle, dress.build.weathering))
            triangles[finish, default: []] += corners
        }
        let finishes: [Finish] = [.skin(marked: false), .skin(marked: true)] + TravellerStuff.allCases.map(Finish.painted)
        return finishes.compactMap { finish in
            triangles[finish].map { corners in
                let material = switch finish {
                case .skin(let marked): dress.build.skin(marked: marked, under: body.materials[piece.material].picture)
                case .painted(let stuff): stuff.paint
                }
                // Skin painted as something else shows the grain of that, and not a picture of skin.
                return Self.part(
                    piece, owner: "body", material, positions: laid.positions, normals: laid.normals, triangles: corners,
                    hasPicture: material.picture != nil, joints: laid.joints, weights: laid.weights)
            }
        }
    }

    /// Where the weather has marked the skin: patches a few centimetres across,
    /// more of them the more there has been (§3.7). They are taken from where the
    /// skin rests, so they stay where they are as the traveller moves and grows.
    private static func isMarked(_ middle: SIMD3<Double>, _ weathering: Double) -> Bool {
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

    /// Soft patches a hand's breadth across with finer ones over them.
    static func grain(at place: SIMD3<Float>) -> Float {
        0.6 * patches(place / 0.07) + 0.4 * patches(place / 0.028 + SIMD3(repeating: 7))
    }

    /// Smooth between random numbers, one to each corner of a grid one unit across.
    private static func patches(_ place: SIMD3<Float>) -> Float {
        let cell = place.rounded(.down)
        let part = place - cell
        let slope: SIMD3<Float> = SIMD3(repeating: 3) - part * 2
        let ease: SIMD3<Float> = part * part * slope
        let rest: SIMD3<Float> = SIMD3(repeating: 1) - ease
        return (0..<8).reduce(Float(0)) { sum, corner in
            let step = SIMD3<Float>(Float(corner & 1), Float((corner >> 1) & 1), Float(corner >> 2))
            let near = rest.replacing(with: ease, where: step .== 1)
            let at = SIMD3<Int32>(cell + step)
            var hash = UInt32(bitPattern: at.x) &* 0x9E37_79B1
            hash ^= UInt32(bitPattern: at.y) &* 0x85EB_CA77
            hash ^= UInt32(bitPattern: at.z) &* 0xC2B2_AE3D
            hash = (hash ^ (hash >> 15)) &* 0x2C1B_3C6D
            hash ^= hash >> 12
            return sum + near.x * near.y * near.z * Float(hash & 0xFFFF) / 65_535
        }
    }

    /// Only the corners these triangles use, numbered afresh. They move as the
    /// piece says, unless something lies on them.
    static func part(
        _ piece: TravellerModel.Piece, owner: String, _ material: TravellerModel.Material,
        positions: [SIMD3<Float>], normals: [SIMD3<Float>], triangles: [UInt32], hasPicture: Bool = true,
        joints: [SIMD4<UInt16>]? = nil, weights: [SIMD4<Float>]? = nil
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
            normals: kept.map { normals[$0] },
            onPicture: piece.onPicture.isEmpty || !hasPicture ? [] : kept.map { piece.onPicture[$0] },
            grain: kept.map { Self.grain(at: piece.positions[$0]) },
            joints: piece.joints.isEmpty ? [] : kept.map { (joints ?? piece.joints)[$0] },
            weights: piece.weights.isEmpty ? [] : kept.map { (weights ?? piece.weights)[$0] }, triangles: renumbered)
    }
}
