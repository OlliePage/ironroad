import Foundation
import IronroadCore
import RealityKit
import simd

/// A pet as RealityKit draws it: one mesh over its own skeleton, in the same
/// light and by the same surfaces as the traveller.
///
/// Whoever shows it puts `entity` where the pet stands and says each frame how
/// things are. It knows nothing of the road or the camera.
@MainActor
final class PetFigure {
    /// On the ground between its own paws.
    let entity = Entity()
    private let rig: PetRig
    private let body: ModelEntity
    /// For each of RealityKit's joints, which of the rig's it is.
    private let order: [Int]
    private var motion = PetMotion()
    private let materials: TravellerMaterials
    private let surfaces: [TravellerMaterials.Surface]

    /// As wet as the rain has made it, from 0 to 1.
    var wet: Float = 0 {
        didSet { if wet != oldValue, let made = try? skin() { body.model?.materials = made } }
    }

    private func skin() throws -> [any RealityKit.Material] {
        try surfaces.map { try materials.material($0, .world(wet: wet)) }
    }

    /// The pet that goes with a skill, or nil where none has a model yet.
    static func pet(of skill: Skill, in bundle: Bundle = .main) async throws -> PetFigure? {
        guard let approved = PetModels.approved[skill] else { return nil }
        guard let file = bundle.url(forResource: approved.file, withExtension: "glb") else {
            throw TravellerFigure.Fault.noFile(approved.file)
        }
        return try await PetFigure(file: file)
    }

    convenience init(file: URL) async throws {
        let manner = PetModels.manners[file.deletingPathExtension().lastPathComponent] ?? PetManner()
        try self.init(await Task.detached(priority: .userInitiated) { try PetBody(Data(contentsOf: file), manner: manner) }.value)
    }

    init(_ pet: PetBody) throws {
        let rig = pet.rig
        materials = try TravellerMaterials()
        surfaces = try pet.parts.map { try TravellerMaterials.Surface($0.material) }
        let body = ModelEntity(mesh: try .traveller(pet.parts, joints: rig.joints), materials: [])
        // A joint is known by its last name, whatever RealityKit puts before it.
        let order = body.jointNames.compactMap { $0.split(separator: "/").last.flatMap { rig.number(of: String($0)) } }
        guard order.count == rig.joints.count, Set(order).count == order.count else {
            throw TravellerFigure.Fault.differentJoints(body.jointNames)
        }
        body.components.set(GroundingShadowComponent(castsShadow: true))
        self.rig = rig
        self.body = body
        self.order = order
        entity.addChild(body)
        body.model?.materials = try skin()
    }

    /// Whether it is on its feet. The road waits while it gets up.
    var isUp: Bool { motion.isUp }

    /// The next picture has nothing to do with the last.
    func startAfresh() { motion.startAfresh() }

    /// One frame further on.
    func advance(_ moment: PetMotion.Moment) {
        let pose = motion.advance(moment, rig: rig)
        let places = rig.offsets(in: pose)
        body.jointTransforms = order.map {
            Transform(rotation: simd_quatf(pose.turns[$0]), translation: SIMD3<Float>(places[$0]))
        }
    }
}
