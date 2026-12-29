import IronroadCore
import RealityKit
import UIKit
import simd

/// A fire that can be seen: the light it throws, and the sparks over it.
@available(iOS 27.0, *)
@MainActor
struct VistaBlaze {
    let thing: WorldThing
    let entity = Entity()

    private static let lumens: Float = 9_000
    private static let colour = CGColor(srgbRed: 1, green: 0.66, blue: 0.34, alpha: 1)

    init(_ thing: WorldThing, wind: SIMD3<Float>, hasSparks: Bool) {
        self.thing = thing
        entity.position = thing.position.metres + SIMD3(0, Float(thing.heightMM) / 1000 * 0.8, 0)
        // A lantern is behind glass.
        if hasSparks, thing.kind == .fire { entity.components.set(Self.sparks(wind: wind)) }
        flicker(at: 0)
    }

    func flicker(at seconds: Double) {
        entity.components.set(PointLightComponent(
            cgColor: Self.colour, intensity: Self.lumens * VistaFirelight.strength(at: seconds, of: thing.position),
            attenuationRadius: 7))
    }

    private static func sparks(wind: SIMD3<Float>) -> ParticleEmitterComponent {
        var emitter = ParticleEmitterComponent()
        emitter.emitterShape = .sphere
        emitter.emitterShapeSize = SIMD3(repeating: 0.16)
        emitter.birthLocation = .volume
        emitter.birthDirection = .world
        emitter.emissionDirection = SIMD3(0, 1, 0)
        emitter.speed = 0.55
        emitter.speedVariation = 0.25
        emitter.mainEmitter.birthRate = 12
        emitter.mainEmitter.lifeSpan = 1.5
        emitter.mainEmitter.lifeSpanVariation = 0.5
        emitter.mainEmitter.size = 0.013
        emitter.mainEmitter.sizeVariation = 0.005
        emitter.mainEmitter.sizeMultiplierAtEndOfLifespan = 0.3
        emitter.mainEmitter.spreadingAngle = 0.35
        emitter.mainEmitter.acceleration = wind * 0.15 + SIMD3(0, 0.15, 0)
        emitter.mainEmitter.noiseStrength = 0.08
        emitter.mainEmitter.opacityCurve = .easeFadeOut
        emitter.mainEmitter.blendMode = .additive
        emitter.mainEmitter.isLightingEnabled = false
        emitter.mainEmitter.color = .evolving(
            start: .single(UIColor(red: 1, green: 0.72, blue: 0.3, alpha: 1)),
            end: .single(UIColor(red: 0.75, green: 0.2, blue: 0.06, alpha: 1)))
        return emitter
    }
}

@available(iOS 27.0, *)
extension VistaRain {
    /// Falls from over the road just ahead of the traveller, wherever its
    /// entity is moved to. Drops already falling stay where they are.
    @MainActor
    func emitter() -> ParticleEmitterComponent {
        let speed = simd_length(velocity)
        var emitter = ParticleEmitterComponent()
        emitter.emitterShape = .box
        emitter.emitterShapeSize = Self.spread
        emitter.birthLocation = .volume
        emitter.birthDirection = .world
        emitter.emissionDirection = velocity / speed
        emitter.speed = speed
        emitter.speedVariation = 0.8
        emitter.particlesInheritTransform = false
        emitter.mainEmitter.birthRate = dropsPerSecond
        emitter.mainEmitter.lifeSpan = lifeSeconds
        emitter.mainEmitter.size = 0.008
        emitter.mainEmitter.stretchFactor = 10
        emitter.mainEmitter.spreadingAngle = 0
        emitter.mainEmitter.acceleration = .zero
        emitter.mainEmitter.opacityCurve = .constant
        emitter.mainEmitter.blendMode = .alpha
        emitter.mainEmitter.isLightingEnabled = false
        emitter.mainEmitter.color = .constant(.single(UIColor(red: 0.8, green: 0.86, blue: 0.9, alpha: 0.35)))
        return emitter
    }
}
