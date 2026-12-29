import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

/// One traveller, drawn twice: by the bake for a still, and here for the road
/// and the fight. These hold the second to the first.
@Suite("The live traveller is the bake's traveller")
struct TravellerMeshTests {
    typealias Bake = TravellerModels.Bake

    /// Nobody sees a hundredth of a millimetre.
    private static let hair = 0.000_01

    static let appearances = (try? TravellerModels.bake.get().appearances) ?? []

    @Test("The rig, its sockets and its movements are the contract's")
    func rig() throws {
        let bake = try TravellerModels.bake.get()
        #expect(bake.appearances.count == 4)
        for file in ["base_body", "clips", "cuirass_iron"] {
            let joints = try TravellerModel(TravellerModels.data(file)).joints
            #expect(joints.map(\.name) == bake.joints.map(\.name), "\(file)")
            #expect(joints.map { $0.parent.map { joints[$0].name } } == bake.joints.map(\.parent), "\(file)")
            #expect(zip(joints, bake.joints).allSatisfy { $0.rest.apart(from: SIMD3($1.rest)) < Self.hair }, "\(file)")
        }
        let rig = try TravellerModels.wardrobe.get().rig
        #expect(Set(rig.sockets.keys) == Set(bake.sockets.map(\.name)))
        for socket in bake.sockets {
            let ours = try #require(rig.sockets[socket.name])
            #expect(ours.joint == socket.joint)
            #expect(ours.rest.apart(from: SIMD3(socket.rest)) < Self.hair, "\(socket.name)")
        }
        for (movement, frames) in bake.movements { #expect(try rig.frames(in: movement) == frames) }
        #expect(TravellerWardrobe.standsOut == bake.standsOut)
    }

    @Test("Levels grow the body and the kit as the bake grows them", arguments: appearances)
    func growth(_ appearance: Bake.Appearance) throws {
        let dress = appearance.dress
        for shape in appearance.shapes {
            let piece = try #require(try appearance.piece(shape.owner, shape.name))
            let grown = TravellerWardrobe.grown(piece, dress.build)
            let normals = TravellerWardrobe.normals(grown, piece.triangles)
            for (index, corner) in shape.corners.enumerated() {
                #expect(SIMD3<Double>(grown[corner]).apart(from: SIMD3(shape.positions[index])) < Self.hair, "\(shape.name) \(corner)")
                #expect(SIMD3<Double>(normals[corner]).apart(from: SIMD3(shape.normals[index])) < 0.002, "\(shape.name) \(corner)")
            }
        }
        #expect(abs(try TravellerModels.wardrobe.get().rig.stride(dress.build) - appearance.stride) < Self.hair)
    }

    @Test("Every movement holds the body as the bake holds it", arguments: appearances)
    func movements(_ appearance: Bake.Appearance) throws {
        let rig = try TravellerModels.wardrobe.get().rig
        let build = appearance.dress.build
        #expect(appearance.moments.count == 6)
        for moment in appearance.moments {
            let pose = try rig.pose(moment.movement, frame: Double(moment.frame), loops: true, build: build)
            let stance = rig.stance(pose)
            let at = "\(moment.movement) \(moment.frame)"
            for (joint, place) in zip(rig.joints.indices, moment.places) {
                #expect(stance.places[joint].apart(from: SIMD3(place)) < Self.hair, "\(at) \(rig.joints[joint].name)")
                // Turned the same way: a hand's breadth away lands in the same place.
                let theirs = TravellerTurn(x: moment.turns[joint][0], y: moment.turns[joint][1], z: moment.turns[joint][2], w: moment.turns[joint][3])
                let hand = SIMD3(0.1, 0.1, 0.1)
                #expect(stance.turns[joint].turning(hand).apart(from: theirs.turning(hand)) < Self.hair, "\(at) \(rig.joints[joint].name)")
            }
            for (socket, place) in moment.sockets {
                let ours = try #require(rig.place(of: socket, in: stance))
                #expect(ours.apart(from: SIMD3(place)) < Self.hair, "\(at) \(socket)")
            }
            for (skinned, shape) in zip(moment.skinned, appearance.shapes) {
                let piece = try #require(try appearance.piece(shape.owner, shape.name))
                let grown = TravellerWardrobe.grown(piece, build)
                for (corner, place) in zip(shape.corners, skinned.positions) {
                    let ours = stance.carry(grown[corner], joints: piece.joints[corner], weights: piece.weights[corner])
                    #expect(ours.apart(from: SIMD3(place)) < Self.hair, "\(at) \(shape.name) \(corner)")
                }
            }
        }
    }

    @Test("Skin under the kit is left out, and the weather marks as much of it as in the bake", arguments: appearances)
    func skin(_ appearance: Bake.Appearance) throws {
        let figure = try TravellerModels.wardrobe.get().figure(appearance.dress)
        let skin = figure.soft.filter { $0.owner == "body" && $0.name == "body" }
        #expect(skin.map { $0.triangles.count / 3 }.reduce(0, +) == appearance.bodyTriangles)
        #expect(skin.filter { $0.material.name == "skin_marked" }.map { $0.triangles.count / 3 }.reduce(0, +) == appearance.markedTriangles)
        #expect(Set(figure.carried.keys) == Set(TravellerWardrobe.campThings).union(appearance.worn["weapon"] == nil ? [] : ["weapon"]))
        for part in figure.soft {
            #expect(part.triangles.allSatisfy { Int($0) < part.positions.count }, "\(part.name)")
            #expect(Set(part.triangles).count == part.positions.count, "\(part.name)")
            #expect(part.normals.count == part.positions.count && part.joints.count == part.positions.count, "\(part.name)")
            #expect(part.weights.allSatisfy { abs($0.sum() - 1) < 0.001 }, "\(part.name)")
            #expect(part.joints.allSatisfy { $0.max() < 26 }, "\(part.name)")
        }
    }
}

@Suite("The live traveller's own rules")
struct TravellerRuleTests {
    private func dress(_ level: Int, _ worn: [String: String] = [:]) -> TravellerDress {
        TravellerDress(channels: AvatarChannels(levels: Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level) })), worn: worn)
    }

    @Test("Training shows: a finished body is broader than a beginner's, in the kit as out of it")
    func training() throws {
        let wardrobe = try TravellerModels.wardrobe.get()
        func breadth(_ level: Int, _ worn: [String: String]) throws -> Float {
            // Across the chest, clear of the arms.
            let across = try wardrobe.figure(dress(level, worn)).soft.flatMap(\.positions).filter { (1.2...1.35).contains($0.y) && abs($0.x) < 0.25 }
            return try #require(across.map(\.z).max()) - #require(across.map(\.z).min())
        }
        for worn in [[:], ["body": "tunic_linen"], ["body": "cuirass_iron"]] {
            #expect(try breadth(99, worn) > breadth(1, worn) + 0.02)
        }
    }

    @Test("A walk comes round without a jump, and falls between its frames in between")
    func walk() throws {
        let rig = try TravellerModels.wardrobe.get().rig
        let build = dress(40).build
        func foot(_ frame: Double, loops: Bool = true) throws -> SIMD3<Double> {
            rig.stance(try rig.pose("walk", frame: frame, loops: loops, build: build)).places[try #require(rig.number(of: "foot_L"))]
        }
        #expect(try foot(32).apart(from: foot(0)) < 1e-9)
        #expect(try foot(-1).apart(from: foot(31)) < 1e-9)
        #expect(try foot(31.99).apart(from: foot(0)) < 0.002)
        let (before, between, after) = (try foot(5), try foot(5.5), try foot(6))
        #expect(between.apart(from: (before + after) / 2) < 0.002)
        // Something done once stays done.
        #expect(try foot(500, loops: false).apart(from: foot(31)) < 1e-9)
        #expect(throws: TravellerRig.Fault.noMovement("fly")) { try rig.pose("fly", frame: 0, loops: true, build: build) }
    }

    @Test("Two appearances with one key have one body")
    func quantised() {
        func build(_ channel: Int) -> TravellerBuild {
            TravellerBuild(AvatarChannels(massUpper: channel, massLower: channel, lean: channel, bearing: channel, weathering: channel, prayer: 0))
        }
        #expect(build(475) == build(499))
        #expect(build(475) != build(500))
    }

    @Test("What nobody has made yet is not drawn, and a covered head hides the halo")
    func unmade() throws {
        let wardrobe = try TravellerModels.wardrobe.get()
        let plain = try wardrobe.figure(dress(20))
        let hatted = try wardrobe.figure(dress(20, ["head": "iron_helm"]))
        #expect(hatted.soft.map(\.positions) == plain.soft.map(\.positions))
        #expect(plain.showsHalo)
        #expect(!hatted.showsHalo)
        // A cape falls where the pack would be.
        #expect(try wardrobe.figure(dress(20, ["cape": "road_cloak"])).carried["pack_worn"] == nil)
    }

    @Test("What is marked for a picture and carries none is read as if it had no marks; what carries one keeps its places",
          arguments: TravellerModels.all)
    func places(_ name: String) throws {
        let file = try TravellerModels.data(name)
        let model = try TravellerModel(file), bare = try TravellerModel(Self.unmarked(file))
        #expect(model.pieces.count == bare.pieces.count)
        for (piece, plain) in zip(model.pieces, bare.pieces) {
            #expect(plain.onPicture.isEmpty)
            if model.materials[piece.material].picture == nil {
                // Anything here would be drawn as the grain of the stuff, and
                // rust would run down one side of it.
                #expect(piece == plain, "\(piece.name)")
            } else {
                #expect(piece.onPicture.count == piece.positions.count, "\(piece.name)")
            }
        }
    }

    /// The same file with its places on a picture under a name that nobody reads, as long as the old one.
    private static func unmarked(_ file: Data) -> Data {
        var file = file
        while let mark = file.range(of: Data("TEXCOORD_0".utf8)) { file.replaceSubrange(mark, with: Data("_UNMARKED_".utf8)) }
        return file
    }

    @Test("A damaged file is refused, never drawn", arguments: ["base_body", "clips", "tunic_linen", "spear_ash"])
    func damage(_ name: String) throws {
        let whole = try TravellerModels.data(name)
        for part in [0, 11, 19, 27, 2_000, whole.count / 2, whole.count - 1] {
            #expect(throws: (any Error).self) { try TravellerModel(whole.prefix(part)) }
        }
        var other = whole
        other[0] = 0
        #expect(throws: TravellerModel.Fault.unreadable("not a glTF file")) { try TravellerModel(other) }
        // One cut from the middle of something larger reads the same.
        #expect(try TravellerModel((Data([1, 2, 3]) + whole).dropFirst(3)) == TravellerModel(whole))
    }
}
