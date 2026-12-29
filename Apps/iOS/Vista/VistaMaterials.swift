import IronroadCore
import Metal
import RealityKit

/// The surfaces of the 3D road, all in the same air.
@available(iOS 27.0, *)
@MainActor
struct VistaMaterials {
    let land: CustomMaterial
    let water: CustomMaterial
    let block: CustomMaterial
    private let swayingBlock: CustomMaterial
    let mark: CustomMaterial
    private let modelShader: CustomMaterial.SurfaceShader
    private let sway: CustomMaterial.GeometryModifier
    private let leafShader: CustomMaterial.SurfaceShader
    private let haze: VistaLook.Haze

    enum Fault: Error { case noShaders }

    init(haze: VistaLook.Haze) throws {
        guard let library = MTLCreateSystemDefaultDevice()?.makeDefaultLibrary() else { throw Fault.noShaders }
        func shader(_ name: String) -> CustomMaterial.SurfaceShader { .init(named: name, in: library) }
        self.haze = haze
        modelShader = shader("vista_model")
        leafShader = shader("vista_leaf")
        land = Self.inAir(try CustomMaterial(surfaceShader: shader("vista_land"), lightingModel: .lit), haze)
        let sway = CustomMaterial.GeometryModifier(named: "vista_sway", in: library)
        self.sway = sway
        swayingBlock = Self.inAir(
            try CustomMaterial(surfaceShader: shader("vista_block"), geometryModifier: sway, lightingModel: .lit), haze, sways: true)
        block = Self.inAir(try CustomMaterial(surfaceShader: shader("vista_block"), lightingModel: .lit), haze)
        mark = Self.inAir(try CustomMaterial(surfaceShader: shader("vista_mark"), lightingModel: .lit), haze)
        var water = Self.inAir(try CustomMaterial(surfaceShader: shader("vista_water"), lightingModel: .lit), haze)
        water.blending = .transparent(opacity: 1.0)
        self.water = water
    }

    func plain(sways: Bool) -> CustomMaterial { sways ? swayingBlock : block }

    /// A model's own material, brought into the scene's air. One that cannot be
    /// is drawn as it came, clear of the haze, rather than not at all.
    func model(from source: any RealityKit.Material, sways: Bool) -> any RealityKit.Material {
        // A plant's file says that its skin has holes in it.
        let threshold = (source as? PhysicallyBasedMaterial)?.opacityThreshold
        guard var material = try? CustomMaterial(
            from: source, surfaceShader: threshold == nil ? modelShader : leafShader, geometryModifier: sways ? sway : nil)
        else { return source }
        // Given none, it would read as nought.
        if let threshold { material.opacityThreshold = threshold }
        // A card or a blade of grass is seen from both sides, and drawn once for the two.
        // A flame is shells of which only the far wall may be drawn (`cards.py`).
        material.faceCulling = threshold != nil || sways ? .none : .back
        return Self.inAir(Self.glowing(material, as: source), haze, sways: sways)
    }

    /// With the light a model's own material gives off. RealityKit keeps the
    /// strength of it apart, and a custom material has no place for that.
    private static func glowing(_ material: CustomMaterial, as source: any RealityKit.Material) -> CustomMaterial {
        guard let source = source as? PhysicallyBasedMaterial else { return material }
        var material = material
        material.emissiveColor = .init(source.emissiveColor)
        material.custom.value = SIMD4(source.emissiveIntensity, source.emissiveColor.texture == nil ? 0 : 1, 0, 0)
        return material
    }

    private static func inAir(_ material: CustomMaterial, _ haze: VistaLook.Haze, sways: Bool = false) -> CustomMaterial {
        var material = material
        material.withMutableUniforms(ofType: VistaLook.Haze.self, stage: .surfaceShader) { uniforms, _ in uniforms = haze }
        if sways {
            material.withMutableUniforms(ofType: VistaLook.Haze.self, stage: .geometryModifier) { uniforms, _ in uniforms = haze }
        }
        return material
    }
}

@available(iOS 27.0, *)
extension VistaMeshData {
    private static let attributes: [LowLevelMesh.Attribute] = [
        .init(semantic: .position, format: .float3, offset: MemoryLayout<Vertex>.offset(of: \.position)!),
        .init(semantic: .normal, format: .float3, offset: MemoryLayout<Vertex>.offset(of: \.normal)!),
        .init(semantic: .color, format: .float4, offset: MemoryLayout<Vertex>.offset(of: \.colour)!),
        .init(semantic: .uv0, format: .float2, offset: MemoryLayout<Vertex>.offset(of: \.road)!),
        .init(semantic: .uv1, format: .float2, offset: MemoryLayout<Vertex>.offset(of: \.road)! + 8),
    ]

    @MainActor
    func resource() throws -> MeshResource {
        let mesh = try LowLevelMesh(descriptor: .init(
            vertexCapacity: vertices.count, vertexAttributes: Self.attributes,
            vertexLayouts: [.init(bufferIndex: 0, bufferStride: MemoryLayout<Vertex>.stride)],
            indexCapacity: indices.count, indexType: .uint32))
        mesh.withUnsafeMutableBytes(bufferIndex: 0) { bytes in
            vertices.withUnsafeBytes { bytes.copyMemory(from: $0) }
        }
        mesh.withUnsafeMutableIndices { bytes in
            indices.withUnsafeBytes { bytes.copyMemory(from: $0) }
        }
        let bounds = bounds ?? (.zero, .zero)
        mesh.parts.replaceAll([
            LowLevelMesh.Part(
                indexCount: indices.count, topology: .triangle, bounds: BoundingBox(min: bounds.low, max: bounds.high)),
        ])
        return try MeshResource(from: mesh)
    }
}
