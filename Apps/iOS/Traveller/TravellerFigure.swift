import IronroadCore
import RealityKit
import simd
import UIKit

/// The traveller as RealityKit draws them.
///
/// Whoever shows the traveller puts `entity` where they stand, turns it to face
/// +Z the way they are going, and gives it a pose for every frame. It knows
/// nothing of the road, the camera or the light.
@MainActor
final class TravellerFigure {
    /// On the ground between the traveller's own feet.
    let entity = Entity()
    let wardrobe: TravellerWardrobe
    /// Whether the light of a perfect prayer may be seen above the head.
    private(set) var showsHalo = false

    /// The body and what bends with it: one mesh over one skeleton.
    private(set) var body: ModelEntity?
    /// What is held or carried whole.
    private(set) var carried: [String: ModelEntity] = [:]
    private var joints: [String: Int] = [:]
    /// For each of RealityKit's joints, which of the rig's it is.
    private var order: [Int] = []
    private var pose: TravellerPose?
    private var shown: Set<String> = []
    private var wanted: TravellerDress?

    enum Fault: Error, Equatable { case noFile(String), differentJoints([String]) }

    init(_ wardrobe: TravellerWardrobe) {
        self.wardrobe = wardrobe
    }

    /// Every model there is so far, from the app itself. Reading them takes a
    /// moment, so it is done away from the screen.
    static func wardrobe(in bundle: Bundle = .main) async throws -> TravellerWardrobe {
        try await Task.detached(priority: .userInitiated) {
            try TravellerWardrobe(things: ["tunic_linen", "cuirass_iron", "brigandine_leather", "spear_ash"]) { name in
                guard let file = bundle.url(forResource: name, withExtension: "glb") else { throw Fault.noFile(name) }
                return try Data(contentsOf: file)
            }
        }.value
    }

    // MARK: What they look like

    /// Changes the traveller's build and kit. They keep the look they had until
    /// the new one is ready; of two changes at once, the later one stays.
    func wear(_ dress: TravellerDress) async throws {
        guard dress != wanted else { return }
        wanted = dress
        do {
            let wardrobe = self.wardrobe
            let rig = wardrobe.rig
            let mesh = try await Task.detached(priority: .userInitiated) { try wardrobe.figure(dress) }.value
            guard dress == wanted else { return }
            let body = ModelEntity(mesh: try .traveller(mesh.soft, rig: rig), materials: try mesh.soft.map { try Self.material($0) })
            let names = body.jointNames
            // A joint is known by its last name, whatever RealityKit puts before it.
            let order = names.compactMap { $0.split(separator: "/").last.flatMap { rig.number(of: String($0)) } }
            guard order.count == rig.joints.count, Set(order).count == order.count else { throw Fault.differentJoints(names) }
            let carried = try mesh.carried.mapValues { thing in
                ModelEntity(mesh: try .traveller(thing.parts, rig: nil), materials: try thing.parts.map { try Self.material($0) })
            }

            self.body?.removeFromParent()
            self.carried.values.forEach { $0.removeFromParent() }
            self.body = body
            self.carried = carried
            self.order = order
            joints = mesh.carried.mapValues(\.joint)
            showsHalo = mesh.showsHalo
            entity.addChild(body)
            carried.values.forEach { entity.addChild($0) }
            show(shown)
            hold(try pose ?? rig.pose("idle_stand", frame: 0, loops: true, build: dress.build))
        } catch {
            // Asking again tries again.
            if dress == wanted { wanted = nil }
            throw error
        }
    }

    /// Which of the things carried can be seen: slots, and things in camp.
    func show(_ names: Set<String>) {
        shown = names
        for (name, thing) in carried { thing.isEnabled = names.contains(name) }
    }

    // MARK: How they stand

    func hold(_ pose: TravellerPose) {
        self.pose = pose
        guard let body else { return }
        let rig = wardrobe.rig
        let places = rig.offsets(in: pose)
        body.jointTransforms = order.map { Transform(rotation: simd_quatf(pose.turns[$0]), translation: SIMD3<Float>(places[$0])) }
        let stance = rig.stance(pose)
        for (name, thing) in carried {
            guard let joint = joints[name] else { continue }
            thing.transform = Transform(
                rotation: simd_quatf(stance.turns[joint]), translation: SIMD3<Float>(stance.carry(SIMD3<Double>.zero, with: joint)))
        }
    }

    // MARK: Surfaces

    /// As plain as the bake's: one colour, how rough, how metal. A treatment
    /// says how light falls on them.
    private static func material(_ part: TravellerFigureMesh.Part) throws -> any RealityKit.Material {
        let source = part.material
        let picture = try source.picture.flatMap { UIImage(data: $0)?.cgImage }.map {
            MaterialParameters.Texture(try TextureResource(image: $0, options: .init(semantic: .color)))
        }
        let colour = UIColor(red: CGFloat(source.colour.x), green: CGFloat(source.colour.y), blue: CGFloat(source.colour.z), alpha: 1)
        var made = PhysicallyBasedMaterial()
        made.baseColor = .init(tint: colour, texture: picture)
        made.roughness = .init(floatLiteral: source.roughness)
        made.metallic = .init(floatLiteral: source.metallic)
        return made
    }
}

extension simd_quatf {
    init(_ turn: TravellerTurn) {
        self.init(ix: Float(turn.x), iy: Float(turn.y), iz: Float(turn.z), r: Float(turn.w))
    }
}

extension MeshResource {
    /// One mesh of these parts, each in its own material, in order. With a rig
    /// it bends; without one it keeps its shape.
    @MainActor
    static func traveller(_ parts: [TravellerFigureMesh.Part], rig: TravellerRig?) throws -> MeshResource {
        var contents = Contents()
        contents.models = .init([Model(id: "traveller", parts: parts.enumerated().map { index, source in
            var part = Part(id: "\(index)-\(source.owner)-\(source.name)", materialIndex: index)
            part.positions = MeshBuffers.Positions(source.positions)
            part.normals = MeshBuffers.Normals(source.normals)
            // RealityKit counts up from the bottom of a picture.
            if !source.onPicture.isEmpty { part.textureCoordinates = MeshBuffers.TextureCoordinates(source.onPicture.map { SIMD2($0.x, 1 - $0.y) }) }
            part.triangleIndices = MeshBuffers.TriangleIndices(source.triangles)
            if rig != nil {
                part.skeletonID = "traveller"
                let influences = zip(source.joints, source.weights).flatMap { joints, weights in
                    (0..<4).map { MeshJointInfluence(jointIndex: Int(joints[$0]), weight: weights[$0]) }
                }
                part.jointInfluences = JointInfluences(influences: MeshBuffers.JointInfluences(influences), influencesPerVertex: 4)
            }
            return part
        })])
        contents.instances = .init([Instance(id: "traveller", model: "traveller")])
        if let rig {
            contents.skeletons = .init([Skeleton(id: "traveller", joints: zip(rig.joints, rig.reach).map { joint, reach in
                // Every joint rests square to the world (§1.3): only its place matters.
                Skeleton.Joint(
                    name: joint.name, parentIndex: joint.parent,
                    inverseBindPoseMatrix: Transform(translation: -SIMD3<Float>(joint.rest)).matrix,
                    restPoseTransform: Transform(translation: SIMD3<Float>(reach)))
            })])
        }
        return try .generate(from: contents)
    }
}
