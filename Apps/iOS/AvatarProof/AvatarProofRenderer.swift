#if DEBUG
import Combine
import Metal
import RealityKit
import SwiftUI
import UIKit

enum AvatarProofError: LocalizedError {
    case invalid(String)
    var errorDescription: String? {
        switch self { case let .invalid(message): return message }
    }
}

@MainActor
enum AvatarProofAssets {
    static func models(in entity: Entity) -> [ModelEntity] {
        ((entity as? ModelEntity).map { [$0] } ?? []) + entity.children.flatMap { models(in: $0) }
    }

    static func load(_ kind: String) async throws -> Entity {
        guard let url = Bundle.main.url(forResource: "AvatarProof" + kind, withExtension: "usdz") else {
            throw AvatarProofError.invalid("Missing derived \(kind) asset. Regenerate the Xcode project.")
        }
        let entity = try await Entity(contentsOf: url)
        let meshes = models(in: entity)
        guard !meshes.isEmpty, !entity.availableAnimations.isEmpty else {
            throw AvatarProofError.invalid("\(kind): RealityKit imported no meshes or animation.")
        }
        for mesh in meshes {
            guard mesh.jointNames.count == 26 else {
                throw AvatarProofError.invalid("\(kind)/\(mesh.name): expected 26 imported joints, got \(mesh.jointNames.count).")
            }
            if kind != "Weapon", let model = mesh.model {
                let component = BlendShapeWeightsComponent(weightsMapping: BlendShapeWeightsMapping(meshResource: model.mesh))
                let names = Set(component.weightSet.flatMap(\.weightNames))
                guard Set(AvatarProofConfiguration.growthNames).isSubset(of: names) else {
                    throw AvatarProofError.invalid("\(kind)/\(mesh.name): the five growth keys did not import (\(names.sorted())).")
                }
                mesh.components.set(component)
            }
        }
        return entity
    }

    static func applyGrowth(_ weights: [String: Float], to root: Entity) {
        for mesh in models(in: root) {
            guard var component = mesh.components[BlendShapeWeightsComponent.self] else { continue }
            for index in component.weightSet.indices {
                var data = component.weightSet[index]
                for (offset, name) in data.weightNames.enumerated() {
                    data.weights[offset] = weights[name] ?? 0
                }
                component.weightSet[index] = data
            }
            mesh.components.set(component)
        }
    }
}

@MainActor
final class AvatarProofRenderer: ObservableObject {
    @Published private(set) var status = "Loading canonical mesh…"
    @Published private(set) var ready = false
    @Published private(set) var failed = false
    @Published private(set) var verification = ""
    @Published private(set) var checking = false
    private(set) var view: ARView?
    private var roots: [Entity] = []
    private let camera = Entity()
    private var controllers: [AnimationPlaybackController] = []
    private var frames: (any Cancellable)?
    private var playhead: TimeInterval = 0
    private var clipDuration: TimeInterval = 4
    private var last: AvatarProofConfiguration?
    private var loading: Task<Void, Never>?
    private var library: MTLLibrary?
    private var worldMaterials: [ObjectIdentifier: [any RealityKit.Material]] = [:]
    private var fightMaterials: [ObjectIdentifier: [any RealityKit.Material]] = [:]
    private var active = false
    private var reduceMotion = false

    func attach(_ view: ARView) {
        self.view = view
        view.environment.background = .color(UIColor(red: 0.055, green: 0.075, blue: 0.08, alpha: 1))
        let anchor = AnchorEntity(world: .zero)
        anchor.addChild(camera)
        let ground = ModelEntity(mesh: .generatePlane(width: 80, depth: 80), materials: [
            SimpleMaterial(color: UIColor(red: 0.17, green: 0.20, blue: 0.18, alpha: 1), roughness: 0.95, isMetallic: false)
        ])
        ground.position.y = -0.015
        anchor.addChild(ground)
        let key = DirectionalLight()
        key.light.color = UIColor(red: 1, green: 0.87, blue: 0.69, alpha: 1)
        key.light.intensity = 3500
        key.shadow = DirectionalLightComponent.Shadow(maximumDistance: 15, depthBias: 1)
        key.look(at: [0, 0, 0], from: [-3, 5, 4], relativeTo: nil)
        anchor.addChild(key)
        let fill = PointLight()
        fill.light.color = UIColor(red: 0.63, green: 0.75, blue: 1, alpha: 1)
        fill.light.intensity = 400
        fill.light.attenuationRadius = 10
        fill.position = [2, 3, -2]
        anchor.addChild(fill)
        view.scene.addAnchor(anchor)
        frames = view.scene.subscribe(to: SceneEvents.Update.self) { [weak self] event in
            self?.advance(by: event.deltaTime)
        }
        library = MTLCreateSystemDefaultDevice()?.makeDefaultLibrary()
        loading = Task { [weak self, weak anchor] in
            guard let self, let anchor else { return }
            do {
                for kind in ["Body", "Armour", "Weapon"] {
                    let root = try await AvatarProofAssets.load(kind)
                    try Task.checkCancellation()
                    root.name = kind
                    anchor.addChild(root)
                    self.roots.append(root)
                }
                guard self.library != nil else {
                    throw AvatarProofError.invalid("Fight surface shader library is missing.")
                }
                try self.prepareMaterials()
                self.ready = true
                self.status = "Live mesh · 26 joints · 5 growth keys · 2 clips"
                let configuration = self.last ?? AvatarProofConfiguration()
                self.last = nil
                self.update(configuration, active: self.active, reduceMotion: self.reduceMotion)
            } catch is CancellationError {
                // Closing the lab during import is an ordinary lifecycle event.
            } catch {
                self.failed = true
                self.status = error.localizedDescription
            }
        }
    }

    func update(_ configuration: AvatarProofConfiguration, active: Bool, reduceMotion: Bool) {
        self.active = active
        self.reduceMotion = reduceMotion
        guard ready else { last = configuration; return }
        if last?.growthWeights != configuration.growthWeights {
            for root in roots { AvatarProofAssets.applyGrowth(configuration.growthWeights, to: root) }
        }
        roots[1].isEnabled = configuration.armour
        roots[2].isEnabled = configuration.weapon
        if last?.treatment != configuration.treatment || last?.turned != configuration.turned {
            configureCamera(configuration)
            configureMaterials(configuration.treatment)
        }
        if last?.motion != configuration.motion {
            do { try play(configuration.motion) }
            catch { status = error.localizedDescription; failed = true }
        }
        view?.isHidden = !active
        last = configuration
    }

    private func advance(by delta: TimeInterval) {
        guard ready, let configuration = last, active else { return }
        if configuration.shouldAnimate(active: active, reduceMotion: reduceMotion) {
            playhead = (playhead + min(0.1, max(0, delta))).truncatingRemainder(dividingBy: clipDuration)
        }
        // One presentation clock, three derived asset instances. Independent
        // playback clocks drifted when hidden equipment was enabled on device.
        // Paused controllers sample the SAME time; RealityKit still evaluates
        // the authored skeletal animation and skinning. Never touches game time.
        for controller in controllers { controller.time = playhead }
    }

    /// Samples actual imported components while the scene runs. This is runtime
    /// evidence, not a frame-rate benchmark or automatic visual-art approval.
    func verifyLiveState() async {
        guard ready, !checking, let configuration = last else { return }
        checking = true
        verification = "Sampling live rig…"
        defer { checking = false }
        try? await Task.sleep(for: .milliseconds(250)) // allow the 0.2 s clip blend
        guard let body = roots.first.flatMap({ AvatarProofAssets.models(in: $0).first }) else { return }
        let before = jointValues(body)
        try? await Task.sleep(for: .milliseconds(650))
        guard last == configuration, active, !Task.isCancelled else {
            verification = "Changed during check; try again."
            return
        }
        let after = jointValues(body)
        let delta = zip(before, after).map { abs($0 - $1) }.max() ?? 0
        let expectedMotion = configuration.shouldAnimate(active: active, reduceMotion: reduceMotion)
        let motionOK = expectedMotion ? delta > 0.000001 : delta < 0.000001
        var weightsOK = true
        var kitDelta: Float = 0
        var measured: [[String: Any]] = []
        for root in roots {
            for mesh in AvatarProofAssets.models(in: root) {
                var actual: [String: Float] = [:]
                if let component = mesh.components[BlendShapeWeightsComponent.self] {
                    for data in component.weightSet {
                        for (index, name) in data.weightNames.enumerated() { actual[name] = data.weights[index] }
                    }
                    weightsOK = weightsOK && actual == configuration.growthWeights
                }
                if root.isEnabled {
                    kitDelta = max(kitDelta, zip(after, jointValues(mesh)).map { abs($0 - $1) }.max() ?? 0)
                }
                measured.append(["asset": root.name, "part": mesh.name, "enabled": root.isEnabled,
                                 "jointCount": mesh.jointNames.count, "weights": actual])
            }
        }
        let passed = motionOK && weightsOK && kitDelta < 0.0001
        verification = passed ? "PASS · \(expectedMotion ? "moving" : "still") rig + growth + kit" : "FAIL · inspect runtime evidence"
        let evidence: [String: Any] = [
            "kind": "technical-runtime-proof", "passed": passed,
            "capturedAt": ISO8601DateFormatter().string(from: Date()),
            "device": UIDevice.current.model, "os": UIDevice.current.systemVersion,
            "appearanceKey": configuration.appearanceKey, "treatment": configuration.treatment.rawValue,
            "motion": configuration.motion.rawValue, "expectedMotion": expectedMotion,
            "sampledJointDelta": delta, "maximumKitJointDelta": kitDelta,
            "weightsMatch": weightsOK, "parts": measured
        ]
        do {
            let data = try JSONSerialization.data(withJSONObject: evidence, options: [.prettyPrinted, .sortedKeys])
            let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("avatar-proof-latest.json")
            try data.write(to: url, options: .atomic)
            let named = url.deletingLastPathComponent().appendingPathComponent(
                "avatar-proof-\(configuration.treatment.rawValue.lowercased())-\(expectedMotion ? "moving" : "still").json"
            )
            try data.write(to: named, options: .atomic)
        } catch { verification += " · could not save evidence" }
    }

    private func jointValues(_ model: ModelEntity) -> [Float] {
        model.jointTransforms.flatMap { transform in
            [transform.rotation.real, transform.rotation.imag.x, transform.rotation.imag.y,
             transform.rotation.imag.z, transform.translation.x, transform.translation.y, transform.translation.z]
        }
    }

    private func configureCamera(_ configuration: AvatarProofConfiguration) {
        let turn: Float = configuration.turned ? -1 : 1
        if configuration.treatment == .map {
            camera.components.remove(OrthographicCameraComponent.self)
            camera.components.set(PerspectiveCameraComponent(near: 0.05, far: 50, fieldOfViewInDegrees: 38))
            camera.look(at: [0, 0.7, 0], from: [3.1 * turn, 4.0, 4.8 * turn], relativeTo: nil)
        } else {
            camera.components.remove(PerspectiveCameraComponent.self)
            var lens = OrthographicCameraComponent()
            lens.near = 0.05
            lens.far = 50
            lens.scale = 1.45 // orthographic half-height, in metres
            lens.scaleDirection = .vertical
            camera.components.set(lens)
            camera.look(at: [0, 0.95, 0], from: [-2.5 * turn, 2.6, -4 * turn], relativeTo: nil)
        }
    }

    private func prepareMaterials() throws {
        guard let library else { throw AvatarProofError.invalid("Missing fight shader") }
        for root in roots {
            for mesh in AvatarProofAssets.models(in: root) {
                guard let model = mesh.model else { continue }
                var world: [any RealityKit.Material] = []
                var fight: [any RealityKit.Material] = []
                // RealityKit combines an asset's parts into one skinned model.
                // Preserve EACH imported material slot and classify by its USD
                // material name, not the now-combined entity name "Avatar".
                for source in model.materials {
                    guard let name = source.name?.lowercased(), !name.isEmpty else {
                        throw AvatarProofError.invalid("\(root.name): imported material lost its source name")
                    }
                    let metal = name.contains("rigid") || name.contains("weapon_head")
                    let color: UIColor
                    if root.name == "Body" { color = UIColor(red: 0.63, green: 0.46, blue: 0.34, alpha: 1) }
                    else if metal { color = UIColor(red: 0.42, green: 0.49, blue: 0.53, alpha: 1) }
                    else { color = UIColor(red: 0.34, green: 0.23, blue: 0.13, alpha: 1) }
                    world.append(SimpleMaterial(color: color, roughness: metal ? 0.38 : 0.8, isMetallic: metal))
                    var material = try CustomMaterial(
                        from: UnlitMaterial(color: color),
                        surfaceShader: .init(named: "avatar_proof_bands", in: library)
                    )
                    material.baseColor = .init(tint: color)
                    fight.append(material)
                }
                worldMaterials[ObjectIdentifier(mesh)] = world
                fightMaterials[ObjectIdentifier(mesh)] = fight
            }
        }
    }

    private func configureMaterials(_ treatment: AvatarProofConfiguration.Treatment) {
        for root in roots {
            for mesh in AvatarProofAssets.models(in: root) {
                guard var model = mesh.model,
                      let materials = (treatment == .map ? worldMaterials : fightMaterials)[ObjectIdentifier(mesh)] else { continue }
                model.materials = materials
                mesh.model = model
            }
        }
    }

    private func play(_ motion: AvatarProofConfiguration.Motion) throws {
        controllers.forEach { $0.stop() }
        controllers.removeAll()
        playhead = 0
        clipDuration = motion == .idle ? 4 : 32.0 / 30
        for root in roots {
            guard let source = root.availableAnimations.first else { throw AvatarProofError.invalid("Missing motion") }
            // Timings are versioned in AvatarProofManifest.json; clips share one
            // imported timeline. Runtime body-shape weights are not animated.
            let slice = AnimationView(
                source: source.definition, name: motion.rawValue,
                trimStart: motion == .idle ? 0 : 121.0 / 30,
                trimDuration: motion == .idle ? 4 : 32.0 / 30
            )
            let animation = try AnimationResource.generate(with: slice).repeat()
            controllers.append(root.playAnimation(animation, transitionDuration: 0.2, startsPaused: true))
        }
    }

    func detach() {
        loading?.cancel()
        loading = nil
        frames?.cancel()
        frames = nil
        controllers.forEach { $0.stop() }
        controllers.removeAll()
        roots.removeAll()
        worldMaterials.removeAll()
        fightMaterials.removeAll()
        view?.scene.anchors.removeAll()
        view = nil
    }
}

struct AvatarProofViewport: UIViewRepresentable {
    @ObservedObject var renderer: AvatarProofRenderer
    var configuration: AvatarProofConfiguration
    var active: Bool
    var reduceMotion: Bool

    func makeUIView(context: Context) -> ARView {
        let view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        view.accessibilityLabel = "Live technical avatar, \(configuration.treatment.rawValue) camera"
        renderer.attach(view)
        return view
    }
    func updateUIView(_ uiView: ARView, context: Context) {
        renderer.update(configuration, active: active, reduceMotion: reduceMotion)
        uiView.accessibilityLabel = "Live technical avatar, \(configuration.treatment.rawValue) camera"
    }
    func makeCoordinator() -> AvatarProofRenderer { renderer }
    static func dismantleUIView(_ uiView: ARView, coordinator: AvatarProofRenderer) { coordinator.detach() }
}
#endif
