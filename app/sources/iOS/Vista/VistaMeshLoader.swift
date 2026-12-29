import Foundation
import IronroadCore
import QuartzCore
import RealityKit
import simd

/// The one way any shape gets into the 3D road. Given the id a scene asks for,
/// it answers with the approved model if there is one, and a plain block of the
/// right size if there is not.
@available(iOS 27.0, *)
@MainActor
final class VistaMeshLoader {
    let register: VistaMeshRegister
    /// Models that were listed but would not load, by asset, for the review screen.
    private(set) var faults: [String: String] = [:]

    @MainActor
    private struct Model {
        let mesh: MeshResource
        let materials: [any RealityKit.Material]
        /// From the file's one part to its foot, and to a height of one metre.
        let toUnit: float4x4
    }

    /// Told how many seconds each model took to be ready, by a measured run.
    var onReady: ((_ asset: String, _ seconds: Double) -> Void)?

    private let bundle: Bundle
    /// Only a measured run gives one: what has no model is then as heavy as its
    /// model will be, and one shape for each, as models are.
    private let load: VistaLoad?
    private var standIns: [String: MeshResource] = [:]
    private var models: [String: Model] = [:]
    private var loading: [String: Task<Model?, Never>] = [:]
    private var blocks: [VistaBlockSize: MeshResource] = [:]
    /// Every loaded model, the longest unused first.
    private var held: [String] = []

    private struct VistaBlockSize: Hashable {
        let halfWidthMM: Int
        let heightMM: Int
        let colour: WorldTint
    }

    init(bundle: Bundle = .main, load: VistaLoad? = nil) {
        self.bundle = bundle
        self.load = load
        // The file is part of the app and a test reads it, so a fault in it is
        // found before it can be shipped; if one were, every thing is a block.
        let manifest = bundle.url(forResource: "WorldMeshes", withExtension: "json").flatMap { try? Data(contentsOf: $0) }
        register = manifest.flatMap { try? VistaMeshRegister(manifest: $0) } ?? .empty
    }

    // MARK: One thing

    func entity(for thing: WorldThing, materials: VistaMaterials) async -> Entity {
        let entity = Entity()
        entity.name = thing.id
        let place = Self.place(thing.position, thing.facing)
        let asset = register.asset(for: thing)
        if let model = await model(asset) {
            entity.components.set(ModelComponent(
                mesh: model.mesh, materials: model.materials.map { materials.model(from: $0, sways: thing.kind.sways) }))
            entity.transform = Transform(matrix: place * Self.scaled(by: Float(thing.heightMM) / 1000) * model.toUnit)
        } else if let load {
            let mesh = standIn(asset, load, colour: VistaBlock.colour(of: thing.kind))
            let (width, height) = (VistaBlock.halfWidth(of: thing), Float(thing.heightMM) / 1000)
            entity.components.set(ModelComponent(mesh: mesh, materials: [materials.plain(sways: thing.kind.sways)]))
            entity.transform = Transform(matrix: place * float4x4(diagonal: SIMD4(width, height, width, 1)))
        } else {
            let mesh = block(
                halfWidth: VistaBlock.halfWidth(of: thing), heightMM: thing.heightMM, colour: VistaBlock.colour(of: thing.kind))
            entity.components.set(ModelComponent(mesh: mesh, materials: [materials.plain(sways: thing.kind.sways)]))
            entity.transform = Transform(matrix: place)
        }
        return entity
    }

    /// One of the road's marks, at its foot and facing onward. Their shapes are
    /// what they say, so without a model each is drawn as itself, not as a block.
    func entity(for mark: VistaMark, materials: VistaMaterials) async throws -> Entity {
        let entity = Entity()
        entity.name = mark.asset
        if let model = await model(mark.asset), let entry = register.entry(for: mark.asset) {
            entity.components.set(ModelComponent(
                mesh: model.mesh, materials: model.materials.map { materials.model(from: $0, sways: false) }))
            entity.transform = Transform(matrix: Self.scaled(by: Float(entry.heightMM) / 1000) * model.toUnit)
        } else {
            entity.components.set(ModelComponent(mesh: try VistaMeshData.mark(mark).resource(), materials: [materials.mark]))
        }
        entity.components.set(DynamicLightShadowComponent(castsShadow: false))
        return entity
    }

    /// Puts a thing already drawn into a new light.
    func redress(
        _ entity: Entity, asset: String, materials: VistaMaterials, sways: Bool = false, plain: CustomMaterial? = nil
    ) {
        guard var model = entity.components[ModelComponent.self] else { return }
        model.materials = models[asset].map { model in model.materials.map { materials.model(from: $0, sways: sways) } }
            ?? [plain ?? materials.plain(sways: sways)]
        entity.components.set(model)
    }

    // MARK: Many of one thing

    /// All the growth of one kind and look, drawn together. A block for growth
    /// is one metre tall and shrunk to size with everything else.
    func growth(_ asset: String, _ places: [WorldGroundTile.Scatter], materials: VistaMaterials) async throws -> Entity? {
        guard let first = places.first else { return nil }
        let model = await model(asset)
        let mesh = model?.mesh
            ?? load.map { standIn(asset, $0, colour: VistaBlock.colour(of: first.kind), halfWidth: VistaBlock.halfWidth(of: first) * 1000 / Float(first.heightMM)) }
            ?? block(halfWidth: VistaBlock.halfWidth(of: first) * 1000 / Float(first.heightMM), heightMM: 1_000,
                     colour: VistaBlock.colour(of: first.kind))
        // Measured from the first of them, so that no number is large.
        let origin = first.position.metres
        let transforms = places.map { place -> float4x4 in
            var matrix = Self.place(place.position, place.facing)
            matrix.columns.3 -= SIMD4(origin, 0)
            return matrix * Self.scaled(by: Float(place.heightMM) / 1000) * (model?.toUnit ?? matrix_identity_float4x4)
        }
        let instances = try LowLevelInstanceData(instanceCount: transforms.count)
        instances.withMutableTransforms { slots in
            for index in transforms.indices { slots[index] = transforms[index] }
        }
        let entity = Entity()
        entity.name = asset
        entity.position = origin
        entity.components.set(ModelComponent(
            mesh: mesh,
            materials: model.map { model in model.materials.map { materials.model(from: $0, sways: first.kind.sways) } }
                ?? [materials.plain(sways: first.kind.sways)]))
        // Room for the widest shrub about the furthest of them.
        let reach = transforms.reduce(BoundingBox.empty) { box, transform in
            let foot = SIMD3(transform.columns.3.x, transform.columns.3.y, transform.columns.3.z)
            return box.union(BoundingBox(min: foot - 1, max: foot + 1))
        }
        entity.components.set(try MeshInstancesComponent(mesh: mesh, instances: instances, bounds: reach))
        // Thousands of blades would cost more in shadow than in light.
        entity.components.set(DynamicLightShadowComponent(castsShadow: false))
        return entity
    }

    // MARK: Models

    private func model(_ asset: String) async -> Model? {
        guard let entry = register.entry(for: asset) else { return nil }
        if let model = models[asset] {
            held.removeAll { $0 == asset }
            held.append(asset)
            return model
        }
        if faults[asset] != nil { return nil }
        // Two things that ask for one model at once wait for one load.
        let task = loading[asset] ?? Task { await read(entry) }
        loading[asset] = task
        let model = await task.value
        loading[asset] = nil
        if model != nil, models[asset] == nil { held.append(asset) }
        models[asset] = model
        return model
    }

    /// Lets go of models nothing in sight uses, all but the most recent few; or
    /// of every one, when the phone is short of memory. What is drawn keeps its own.
    func letGo(inUse: Set<String>, sparingNothing: Bool = false) {
        let gone = register.surplus(
            held: held, inUse: inUse, sparing: sparingNothing ? 0 : VistaMeshRegister.sparedTriangles)
        for asset in gone { models[asset] = nil }
        held.removeAll(where: gone.contains)
        if sparingNothing || blocks.count > 200 { blocks = [:] }
    }

    private func read(_ entry: VistaMeshRegister.Entry) async -> Model? {
        let begun = CACurrentMediaTime()
        defer { onReady?(entry.asset, CACurrentMediaTime() - begun) }
        let name = String(entry.file.dropLast(".usdz".count))
        guard let url = bundle.url(forResource: name, withExtension: "usdz") else {
            faults[entry.asset] = "\(entry.file) is not in the app"
            return nil
        }
        do {
            let root = try await Entity(contentsOf: url)
            let parts = Self.parts(of: root)
            guard parts.count == 1, let model = parts[0].components[ModelComponent.self] else {
                faults[entry.asset] = "\(entry.file) has \(parts.count) parts, not one"
                return nil
            }
            guard model.materials.count == entry.materials else {
                faults[entry.asset] = "\(entry.file) has \(model.materials.count) materials, not \(entry.materials)"
                return nil
            }
            return Model(
                mesh: model.mesh, materials: model.materials,
                toUnit: Self.scaled(by: 1000 / Float(entry.heightMM)) * parts[0].transformMatrix(relativeTo: nil))
        } catch {
            faults[entry.asset] = "\(entry.file): \(error.localizedDescription)"
            return nil
        }
    }

    private static func parts(of entity: Entity) -> [Entity] {
        (entity.components.has(ModelComponent.self) ? [entity] : []) + entity.children.flatMap { parts(of: $0) }
    }

    // MARK: Blocks

    func block(halfWidth: Float, heightMM: Int, colour: WorldTint) -> MeshResource {
        let size = VistaBlockSize(halfWidthMM: Int(halfWidth * 1000), heightMM: heightMM, colour: colour)
        if let mesh = blocks[size] { return mesh }
        let data = VistaMeshData.block(halfWidth: halfWidth, height: Float(heightMM) / 1000, colour: colour)
        // A box of RealityKit's own if the graphics chip has no room for ours.
        let mesh = (try? data.resource()) ?? .generateBox(size: 0.01)
        blocks[size] = mesh
        return mesh
    }

    /// One metre tall, and one to each side unless told otherwise.
    private func standIn(_ asset: String, _ load: VistaLoad, colour: WorldTint, halfWidth: Float = 1) -> MeshResource {
        if let mesh = standIns[asset] { return mesh }
        let begun = CACurrentMediaTime()
        let plain = VistaMeshData.block(halfWidth: halfWidth, height: 1, colour: colour)
        let data = plain.cut(into: load.triangles(for: asset, plain: plain.triangles))
        let mesh = (try? data.resource()) ?? .generateBox(size: 0.01)
        standIns[asset] = mesh
        onReady?(asset, CACurrentMediaTime() - begun)
        return mesh
    }

    // MARK: Places

    static func place(_ position: WorldPoint, _ facing: WorldFacing) -> float4x4 {
        let turn = facing.turn
        return Transform(
            rotation: simd_quatf(ix: 0, iy: turn.y, iz: 0, r: turn.w), translation: position.metres).matrix
    }

    static func place(_ lie: VistaLie) -> float4x4 {
        float4x4(SIMD4(lie.left, 0), SIMD4(lie.up, 0), SIMD4(lie.onward, 0), SIMD4(lie.position, 1))
    }

    private static func scaled(by scale: Float) -> float4x4 {
        float4x4(diagonal: SIMD4(scale, scale, scale, 1))
    }
}
