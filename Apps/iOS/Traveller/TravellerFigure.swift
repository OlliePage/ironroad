import IronroadCore
import RealityKit
import simd
import UIKit

/// The traveller as RealityKit draws them.
///
/// Whoever shows the traveller puts `entity` where they stand, turns its +Z the
/// way they face, and says each frame how things stand (`advance` on the road,
/// `stayOnGuard` in a fight). It knows nothing of the road, the camera or the
/// light. In a fight the treatment says which way they are turned.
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
    private var shown: Set = ["pack_worn", "weapon", "shield"]
    private var wanted: TravellerDress?
    private var worn: TravellerDress?
    private var motion = TravellerMotion()
    private let materials: TravellerMaterials
    private var surfaces: [ObjectIdentifier: [TravellerMaterials.Surface]] = [:]
    /// The line drawn around each thing in a fight: the thing itself, once more.
    private var outlines: [ObjectIdentifier: ModelEntity] = [:]
    /// All the shadow there is in a fight: one hard ellipse under their feet.
    private lazy var ellipse: ModelEntity = {
        let ellipse = ModelEntity(
            mesh: .generatePlane(width: 1, depth: 1, cornerRadius: 0.5),
            materials: [UnlitMaterial(color: UIColor(red: 0.10, green: 0.06, blue: 0.04, alpha: 0.6))])
        ellipse.scale = SIMD3(1.1, 1, 0.9)
        ellipse.position = SIMD3(0, 0.002, 0.06)
        return ellipse
    }()

    var treatment = TravellerTreatment.world(wet: 0) {
        didSet { if treatment != oldValue { try? light() } }
    }

    enum Fault: Error, Equatable { case noFile(String), differentJoints([String]) }

    init(_ wardrobe: TravellerWardrobe) throws {
        self.wardrobe = wardrobe
        materials = try TravellerMaterials()
    }

    /// Every model the app carries for something that can be worn. Reading them
    /// takes a moment, so it is done once, away from the screen: a fight met on
    /// the road has what the road has read, and shows the same traveller at once.
    static func wardrobe() async throws -> TravellerWardrobe {
        let reading: Task<TravellerWardrobe, any Error> = Self.reading ?? Task.detached(priority: .userInitiated) { try TravellerFigure.readWardrobe() }
        Self.reading = reading
        do {
            return try await reading.value
        } catch {
            // Asking again tries again.
            Self.reading = nil
            throw error
        }
    }

    /// The files themselves, each time it is asked.
    nonisolated static func readWardrobe() throws -> TravellerWardrobe {
        let bundle = Bundle.main
        let made = TravellerWardrobe.names.filter { bundle.url(forResource: $0, withExtension: "glb") != nil }
        return try TravellerWardrobe(things: Array(made)) { name in
            guard let file = bundle.url(forResource: name, withExtension: "glb") else { throw Fault.noFile(name) }
            return try Data(contentsOf: file)
        }
    }

    private static var reading: Task<TravellerWardrobe, any Error>?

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
            var surfaces: [ObjectIdentifier: [TravellerMaterials.Surface]] = [:]
            func draw(_ parts: [TravellerFigureMesh.Part], rig: TravellerRig?) throws -> ModelEntity {
                let drawn = ModelEntity(mesh: try .traveller(parts, joints: rig?.joints), materials: [])
                surfaces[ObjectIdentifier(drawn)] = try parts.map { try TravellerMaterials.Surface($0.material) }
                return drawn
            }
            let body = try draw(mesh.soft, rig: rig)
            let names = body.jointNames
            // A joint is known by its last name, whatever RealityKit puts before it.
            let order = names.compactMap { $0.split(separator: "/").last.flatMap { rig.number(of: String($0)) } }
            guard order.count == rig.joints.count, Set(order).count == order.count else { throw Fault.differentJoints(names) }
            let carried = try mesh.carried.mapValues { try draw($0.parts, rig: nil) }

            self.body?.removeFromParent()
            self.carried.values.forEach { $0.removeFromParent() }
            self.body = body
            self.carried = carried
            self.order = order
            self.surfaces = surfaces
            outlines = [:]
            try light()
            worn = dress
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

    /// The same figure in whatever light it is in now.
    private func light() throws {
        let isFight = treatment.isFight
        for drawn in [body].compactMap(\.self) + Array(carried.values) {
            let thing = ObjectIdentifier(drawn)
            guard let made = surfaces[thing], let mesh = drawn.model?.mesh else { continue }
            drawn.model?.materials = try made.map { try materials.material($0, treatment) }
            // The ground darkens under them even where the sun casts nothing.
            drawn.components.set(GroundingShadowComponent(castsShadow: !isFight))
            if isFight {
                let ink = try materials.outline(treatment)
                if let outline = outlines[thing] {
                    outline.model?.materials = made.map { _ in ink }
                } else {
                    let outline = ModelEntity(mesh: mesh, materials: made.map { _ in ink })
                    if !drawn.jointNames.isEmpty { outline.jointTransforms = drawn.jointTransforms }
                    drawn.addChild(outline)
                    outlines[thing] = outline
                }
            }
            outlines[thing]?.isEnabled = isFight
        }
        guard isFight else { return ellipse.removeFromParent() }
        entity.addChild(ellipse)
        entity.orientation = simd_quatf(angle: treatment.turned, axis: SIMD3(0, 1, 0))
    }

    // MARK: How they stand

    /// Whether they are on their feet. The road waits while they get up from camp.
    var isUp: Bool { motion.isUp }

    /// They have been in this camp for a while, and are not seen making it.
    func stay(in camp: CampState) { motion = TravellerMotion(in: camp) }

    /// One frame further on: a step along the road, a shift of the weight, or a
    /// little more of the camp.
    func advance(_ moment: TravellerMotion.Moment) throws {
        guard let worn else { return }
        let rig = wardrobe.rig
        hold(try motion.advance(moment, rig: rig, build: worn.build))
        let shows = try motion.shows(rig)
        if shows != shown { show(shows) }
    }

    /// One frame of a fight, so many seconds into it: weapon in hand, and the pack put by.
    func stayOnGuard(at seconds: Double) throws {
        guard let worn else { return }
        hold(try wardrobe.rig.guarding(at: seconds, build: worn.build))
        let hands: Set = ["weapon", "shield"]
        if shown != hands { show(hands) }
    }

    /// A wind across the world, in metres a second, as the traveller feels it
    /// the way they face: `TravellerMotion.Moment.wind`.
    func feels(_ wind: SIMD3<Float>) -> SIMD2<Double> {
        let felt = entity.convert(direction: wind, from: nil)
        return SIMD2(Double(felt.x), Double(felt.z))
    }

    func hold(_ pose: TravellerPose) {
        self.pose = pose
        guard let body else { return }
        let rig = wardrobe.rig
        let places = rig.offsets(in: pose)
        body.jointTransforms = order.map { Transform(rotation: simd_quatf(pose.turns[$0]), translation: SIMD3<Float>(places[$0])) }
        outlines[ObjectIdentifier(body)]?.jointTransforms = body.jointTransforms
        let stance = rig.stance(pose)
        for (name, thing) in carried {
            guard let joint = joints[name] else { continue }
            thing.transform = Transform(
                rotation: simd_quatf(stance.turns[joint]), translation: SIMD3<Float>(stance.carry(SIMD3<Double>.zero, with: joint)))
        }
    }
}

extension simd_quatf {
    init(_ turn: TravellerTurn) {
        self.init(ix: Float(turn.x), iy: Float(turn.y), iz: Float(turn.z), r: Float(turn.w))
    }
}

extension MeshResource {
    /// One mesh of these parts, each in its own material, in order. With joints
    /// it bends; without them it keeps its shape.
    @MainActor
    static func traveller(_ parts: [TravellerFigureMesh.Part], joints: [TravellerModel.Joint]?) throws -> MeshResource {
        var contents = Contents()
        contents.models = .init([Model(id: "traveller", parts: parts.enumerated().map { index, source in
            var part = Part(id: "\(index)-\(source.owner)-\(source.name)", materialIndex: index)
            part.positions = MeshBuffers.Positions(source.positions)
            part.normals = MeshBuffers.Normals(source.normals)
            // RealityKit counts up from the bottom of a picture. With no picture
            // the first number is the grain (`TravellerShaders.metal`).
            part.textureCoordinates = MeshBuffers.TextureCoordinates(
                source.onPicture.isEmpty ? source.grain.map { SIMD2($0, 0) } : source.onPicture.map { SIMD2($0.x, 1 - $0.y) })
            part.triangleIndices = MeshBuffers.TriangleIndices(source.triangles)
            if joints != nil {
                part.skeletonID = "traveller"
                let influences = zip(source.joints, source.weights).flatMap { joints, weights in
                    (0..<4).map { MeshJointInfluence(jointIndex: Int(joints[$0]), weight: weights[$0]) }
                }
                part.jointInfluences = JointInfluences(influences: MeshBuffers.JointInfluences(influences), influencesPerVertex: 4)
            }
            return part
        })])
        contents.instances = .init([Instance(id: "traveller", model: "traveller")])
        if let joints {
            contents.skeletons = .init([Skeleton(id: "traveller", joints: joints.map { joint in
                // Every joint rests square to the world (§1.3): only its place matters.
                let reach = joint.rest - (joint.parent.map { joints[$0].rest } ?? .zero)
                return Skeleton.Joint(
                    name: joint.name, parentIndex: joint.parent,
                    inverseBindPoseMatrix: Transform(translation: -SIMD3<Float>(joint.rest)).matrix,
                    restPoseTransform: Transform(translation: SIMD3<Float>(reach)))
            })])
        }
        return try .generate(from: contents)
    }
}
