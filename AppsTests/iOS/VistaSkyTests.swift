import IronroadCore
import Metal
import RealityKit
import XCTest
@testable import Ironroad

/// What RealityKit makes of the light the road asks for. Apple's pages say
/// neither which way round a sky picture is wrapped nor how bright a lux is, so
/// a white box under the road's own day answers both. The numbers it prints are
/// the ones `tools/world/ironroad_props/light.py` has to guess (`LUX`, `PROBE`).
@available(iOS 27.0, *)
@MainActor
final class VistaSkyTests: XCTestCase {
    func testTheDaysLightIsWarmFromTheSunsSideAndSixTimesTheShade() async throws {
        let composer = try WorldSceneComposer(region: .lowlands)
        // 29 December 2026, a clear day.
        let scene = try composer.scene(leg: "gate_banner", sMM: 30_000, day: 20_816 + 1, hour: 12)
        XCTAssertEqual(scene.air.weather, "clear")
        let look = VistaLook(light: scene.light, air: scene.air)
        let bench = try Bench()

        // The sky alone, on the box's four sides. +X is the traveller's left, where the day's sun is.
        try await bench.sky(look)
        var warmth: [String: Float] = [:]
        for (name, way) in [("left", SIMD3<Float>(1, 0, 0)), ("right", SIMD3(-1, 0, 0)), ("ahead", SIMD3(0, 0, 1)), ("behind", SIMD3(0, 0, -1))] {
            let seen = try await bench.face(way)
            print("VISTA-LIGHT sky \(name) \(seen)")
            warmth[name] = seen.x / max(seen.z, 0.0001)
        }
        XCTAssertGreaterThan(try XCTUnwrap(warmth["left"]), try XCTUnwrap(warmth["right"]) * 1.2, "the sky is wrapped the other way round")

        // A level face, in the shade and in the sun.
        let shade = try await bench.face(SIMD3(0, 1, 0))
        bench.sun(look, times: 1)
        let sun = try await bench.face(SIMD3(0, 1, 0))
        print("VISTA-LIGHT level shade \(shade) sun \(sun)")
        XCTAssertGreaterThan(sun.y, shade.y * 3)
        XCTAssertLessThan(sun.y, shade.y * 12)

        // The curve, from nearly nothing to more than white.
        bench.film(VistaLook.film)
        for step in -8...2 {
            bench.sun(look, times: pow(2, Float(step)))
            print("VISTA-LIGHT film \(step) \(try await bench.face(SIMD3(0, 1, 0)))")
        }
    }

    /// A white box, looked at squarely from one side at a time.
    @MainActor private final class Bench {
        private let renderer: RealityRenderer
        private let camera = Entity()
        private let sun = Entity()
        private let commands: any MTLCommandQueue
        private let target: any MTLTexture
        private let copy: any MTLBuffer
        private static let side = 32

        enum Fault: Error { case noPicture }

        init() throws {
            let form = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba16Float, width: Self.side, height: Self.side, mipmapped: false)
            form.usage = [.renderTarget, .shaderRead]
            form.storageMode = .private
            guard let device = MTLCreateSystemDefaultDevice(), let commands = device.makeCommandQueue(),
                  let target = device.makeTexture(descriptor: form),
                  let copy = device.makeBuffer(length: Self.side * Self.side * 8, options: .storageModeShared)
            else { throw Fault.noPicture }
            (self.commands, self.target, self.copy) = (commands, target, copy)
            renderer = try RealityRenderer()
            renderer.cameraSettings.isToneMappingEnabled = false
            var white = PhysicallyBasedMaterial()
            white.baseColor = .init(tint: .white)
            white.roughness = .init(floatLiteral: 1)
            white.metallic = .init(floatLiteral: 0)
            white.specular = .init(floatLiteral: 0)
            camera.components.set(PerspectiveCameraComponent(near: 0.05, far: 20, fieldOfViewInDegrees: 10))
            renderer.entities.append(contentsOf: [ModelEntity(mesh: .generateBox(size: 1), materials: [white]), camera, sun])
            renderer.activeCamera = camera
        }

        func sky(_ look: VistaLook) async throws {
            renderer.lighting.resource = try await EnvironmentResource(equirectangular: look.skyPicture(), options: .init())
            renderer.lighting.intensityExponent = look.skyExponent
        }

        func sun(_ look: VistaLook, times: Float) {
            var light = DirectionalLightComponent()
            light.color = UIColor(cgColor: look.keyColour.cgColor)
            light.intensity = look.keyLux * times
            sun.components.set(light)
            sun.look(at: look.keyDirection, from: .zero, relativeTo: nil)
        }

        func film(_ curve: ToneMappingComponent) {
            renderer.cameraSettings.isToneMappingEnabled = true
            camera.components.set(curve)
        }

        /// The middle of the box's face on this side, in linear light.
        func face(_ way: SIMD3<Float>) async throws -> SIMD3<Float> {
            camera.look(at: .zero, from: way * 3, upVector: abs(way.y) > 0.5 ? SIMD3(0, 0, 1) : SIMD3(0, 1, 0), relativeTo: nil)
            // Until its shaders are ready what it draws is missing.
            var last = SIMD3<Float>(repeating: -1)
            for _ in 0..<30 {
                for _ in 0..<4 { try await frame() }
                let new = try read()
                if new == last, new.max() > 0 { return new }
                last = new
            }
            throw Fault.noPicture
        }

        private func frame() async throws {
            let output = try RealityRenderer.CameraOutput(.singleProjection(colorTexture: target))
            try await withCheckedThrowingContinuation { (drawn: CheckedContinuation<Void, any Error>) in
                do {
                    try renderer.updateAndRender(deltaTime: 1.0 / 60, cameraOutput: output, onComplete: { _ in drawn.resume() })
                } catch {
                    drawn.resume(throwing: error)
                }
            }
        }

        private func read() throws -> SIMD3<Float> {
            let side = Self.side
            guard let work = commands.makeCommandBuffer(), let step = work.makeBlitCommandEncoder() else { throw Fault.noPicture }
            step.copy(
                from: target, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                sourceSize: MTLSize(width: side, height: side, depth: 1),
                to: copy, destinationOffset: 0, destinationBytesPerRow: side * 8, destinationBytesPerImage: side * side * 8)
            step.endEncoding()
            work.commit()
            work.waitUntilCompleted()
            let middle = copy.contents().advanced(by: (side / 2 * side + side / 2) * 8).loadUnaligned(as: SIMD4<Float16>.self)
            return SIMD3(Float(middle.x), Float(middle.y), Float(middle.z))
        }
    }
}
