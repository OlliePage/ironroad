import Metal
import RealityKit
import UIKit

/// How light falls on the traveller. Their shape and kit are the same in every
/// treatment (decision 37).
enum TravellerTreatment: Equatable {
    /// On the road: lit by the hour and the weather, as wet as the rain has made
    /// them, and under as much dust as the days have laid on them, each from 0 to 1.
    case world(wet: Float, dust: Float = 0)
    /// An illustrated card, with a line around it and the enemy's colour, red,
    /// green and blue from 0 to 1, along the edge that faces it.
    case fight(rim: SIMD3<Float>)
    /// The same card of whoever stands on the enemy's mark, turned to face the
    /// traveller, under the same light. In shadow the skin is one dark tone and
    /// the kit shows through it: how a body with no face faces anybody.
    case opposite(rim: SIMD3<Float>, inShadow: Bool)

    /// How far round the one opposite is turned, in radians: 162 degrees. They
    /// look down to the left, at the traveller, and past them at the player.
    static let turn: Float = 162 * .pi / 180

    var isFight: Bool {
        switch self {
        case .world: false
        case .fight, .opposite: true
        }
    }

    /// How far round this figure is turned.
    var turned: Float {
        if case .opposite = self { Self.turn } else { 0 }
    }
}

/// The surfaces of the traveller, from `TravellerShaders.metal`.
@MainActor
struct TravellerMaterials {
    /// What one part of the figure is made of, ready to be drawn in any treatment.
    struct Surface {
        let source: TravellerModel.Material
        let picture: TextureResource?

        @MainActor
        init(_ source: TravellerModel.Material) throws {
            self.source = source
            picture = try source.picture.flatMap { UIImage(data: $0)?.cgImage }.map {
                try TextureResource(image: $0, options: .init(semantic: .color))
            }
        }
    }

    private let world: CustomMaterial.SurfaceShader
    private let fight: CustomMaterial.SurfaceShader
    private let ink: CustomMaterial.SurfaceShader
    private let line: CustomMaterial.GeometryModifier

    enum Fault: Error { case noShaders }

    init() throws {
        guard let library = MTLCreateSystemDefaultDevice()?.makeDefaultLibrary() else { throw Fault.noShaders }
        world = .init(named: "traveller_world", in: library)
        fight = .init(named: "traveller_fight", in: library)
        ink = .init(named: "traveller_ink", in: library)
        line = .init(named: "traveller_line", in: library)
    }

    func material(_ surface: Surface, _ treatment: TravellerTreatment) throws -> CustomMaterial {
        let source = surface.source
        var said = SIMD4<Float>.zero
        said.x = Float(TravellerStuff.allCases.firstIndex(of: TravellerStuff(material: source.name)) ?? 0)
        said.z = surface.picture == nil ? 0 : 1
        var material: CustomMaterial
        switch treatment {
        case .world(let wet, let dust):
            material = try CustomMaterial(surfaceShader: world, lightingModel: .lit)
            (said.y, said.w) = (wet, dust)
        case .fight(let rim):
            material = try card(rim)
        case .opposite(let rim, let inShadow):
            material = try card(rim)
            said.y = inShadow ? 1 : 0
        }
        said.w = treatment.turned
        material.baseColor = CustomMaterial.BaseColor(
            PhysicallyBasedMaterial.BaseColor(tint: UIColor(source.colour), texture: surface.picture.map { MaterialParameters.Texture($0) }))
        material.roughness = .init(floatLiteral: source.roughness)
        material.metallic = .init(floatLiteral: source.metallic)
        material.custom.value = said
        return material
    }

    private func card(_ rim: SIMD3<Float>) throws -> CustomMaterial {
        var material = try CustomMaterial(surfaceShader: fight, lightingModel: .unlit)
        material.emissiveColor = .init(color: UIColor(rim))
        return material
    }

    /// The line around the figure in a fight: dark warm brown, never black.
    func outline(_ treatment: TravellerTreatment) throws -> CustomMaterial {
        var material = try CustomMaterial(surfaceShader: ink, geometryModifier: line, lightingModel: .unlit)
        material.custom.value = SIMD4(0, 0, 0, treatment.turned)
        material.emissiveColor = .init(color: UIColor(SIMD3(0.11, 0.05, 0.02)))
        material.faceCulling = .front
        return material
    }
}

private extension UIColor {
    convenience init(_ colour: SIMD3<Float>) {
        self.init(red: CGFloat(colour.x), green: CGFloat(colour.y), blue: CGFloat(colour.z), alpha: 1)
    }
}
