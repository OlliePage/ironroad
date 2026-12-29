#if DEBUG
import IronroadCore
import Metal
import RealityKit
import SwiftUI

/// One traveller on the road and in a fight, at the same size (decision 37, and
/// render C of the art brief). The fight's own stage draws both from one mesh,
/// so whatever differs between them is light and line, and nothing else.
@MainActor
final class TravellerSheet {
    enum Lens {
        /// The one a fight is seen through.
        case fight
        /// From the same side, as the road is seen: 40 mm on a frame 36 mm high.
        case road
    }

    enum Fault: Error { case noFigure, noPicture }

    /// The brief's own traveller: years of work above, and the legs left out.
    static let looks = body(above: 85, below: 12)
    /// The Anvil's colour.
    static let ember = SIMD3<Float>(1, 0.45, 0.12)
    /// Two hundred points of traveller, as in a fight.
    static let size = (width: 640, height: 1_200)

    static func body(above: Int, below: Int) -> TravellerLooks {
        var levels = Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, 50) })
        for skill in [Skill.chest, .back, .shoulders, .biceps, .triceps, .forearms, .core] { levels[skill] = above }
        for skill in [Skill.quads, .hamstrings, .glutes, .calves] { levels[skill] = below }
        return TravellerLooks(
            channels: AvatarChannels(levels: levels),
            equipped: ["plate_cuirass", "leather_palm_guards", "wayfarer_boots", "ash_spear"])
    }

    private let stage = FightTravellerStage()
    private let renderer: RealityRenderer
    private let cameras: [Lens: Entity]
    private let commands: any MTLCommandQueue
    private let target: any MTLTexture
    private let copy: any MTLBuffer

    init(
        _ looks: TravellerLooks = TravellerSheet.looks,
        on ground: UIColor = UIColor(red: 0.46, green: 0.40, blue: 0.33, alpha: 1)
    ) async throws {
        let (width, height) = TravellerSheet.size
        let form = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm_srgb, width: width, height: height, mipmapped: false)
        form.usage = [.renderTarget, .shaderRead]
        form.storageMode = .private
        guard let device = MTLCreateSystemDefaultDevice(), let commands = device.makeCommandQueue(),
              let target = device.makeTexture(descriptor: form),
              let copy = device.makeBuffer(length: width * height * 4, options: .storageModeShared),
              let fight = stage.root.children.first(where: { $0.components.has(OrthographicCameraComponent.self) }),
              let lens = fight.components[OrthographicCameraComponent.self]
        else { throw Fault.noPicture }
        self.commands = commands
        self.target = target
        self.copy = copy

        // Drawn back along the way the fight is seen until the traveller, who
        // stands at the middle, is as tall in the one as in the other.
        let ahead = -SIMD3<Float>(fight.transform.matrix.columns.2.x, fight.transform.matrix.columns.2.y, fight.transform.matrix.columns.2.z)
        let across = SIMD2(ahead.x, ahead.z)
        let reach = -(SIMD2(fight.position.x, fight.position.z) * across).sum() / (across * across).sum()
        let half: Float = 18.0 / 40
        let road = Entity()
        road.components.set(PerspectiveCameraComponent(
            near: 0.05, far: 50, fieldOfViewInDegrees: 2 * atan(half) * 180 / .pi, fieldOfViewOrientation: .vertical))
        road.orientation = fight.orientation
        road.position = fight.position + ahead * (reach - lens.scale / half)
        stage.root.addChild(road)
        cameras = [.fight: fight, .road: road]

        // An afternoon, from the side a fight is lit from. Nothing in a fight answers it.
        let sun = Entity()
        var light = DirectionalLightComponent()
        light.color = UIColor(red: 1, green: 0.95, blue: 0.86, alpha: 1)
        light.intensity = 3_200
        sun.components.set(light)
        sun.look(at: .zero, from: SIMD3(0.62, 0.55, -0.48), relativeTo: nil)
        stage.root.addChild(sun)

        renderer = try RealityRenderer()
        renderer.entities.append(stage.root)
        // As a view on the screen does.
        renderer.cameraSettings.isToneMappingEnabled = true
        renderer.cameraSettings.colorBackground = .color(ground.cgColor)
        let sky = try await EnvironmentResource(equirectangular: TravellerSheet.sky())
        renderer.lighting.resource = sky
        try await wear(looks)
    }

    func wear(_ looks: TravellerLooks) async throws {
        await stage.show(looks, rim: Self.ember)
        guard stage.isReady else { throw Fault.noFigure }
    }

    func draw(_ treatment: TravellerTreatment, through lens: Lens = .fight) async throws -> CGImage {
        guard let figure = stage.figure else { throw Fault.noFigure }
        figure.treatment = treatment
        renderer.activeCamera = cameras[lens]
        // Shaders take a few frames to be ready, and until then what they draw is
        // missing. The picture is done when there is something in it and it stays the same.
        var last = Data()
        for _ in 0..<30 {
            for _ in 0..<5 { try await frame() }
            let new = try read()
            if new == last, new.dropFirst(4) != new.dropLast(4) { return try picture(new) }
            last = new
        }
        guard last.dropFirst(4) != last.dropLast(4) else { throw Fault.noPicture }
        return try picture(last)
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

    private func read() throws -> Data {
        let (width, height) = Self.size
        guard let work = commands.makeCommandBuffer(), let step = work.makeBlitCommandEncoder() else { throw Fault.noPicture }
        step.copy(
            from: target, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
            sourceSize: MTLSize(width: width, height: height, depth: 1),
            to: copy, destinationOffset: 0, destinationBytesPerRow: width * 4, destinationBytesPerImage: width * height * 4)
        step.endEncoding()
        work.commit()
        work.waitUntilCompleted()
        return Data(bytes: copy.contents(), count: copy.length)
    }

    private func picture(_ bytes: Data) throws -> CGImage {
        let (width, height) = Self.size
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let data = CGDataProvider(data: bytes as CFData),
              let image = CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { throw Fault.noPicture }
        return image
    }

    /// A pale sky over brown earth.
    private static func sky() throws -> CGImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        let made = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 32), format: format).image { context in
            UIColor(red: 0.68, green: 0.75, blue: 0.84, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 16))
            UIColor(red: 0.44, green: 0.40, blue: 0.32, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 16, width: 64, height: 16))
        }
        guard let image = made.cgImage else { throw Fault.noPicture }
        return image
    }
}

/// The sheet by itself: `--ironroad-traveller-sheet`.
struct TravellerSheetReview: View {
    static let argument = "--ironroad-traveller-sheet"

    @State private var road: CGImage?
    @State private var fight: CGImage?
    @State private var fault: String?

    var body: some View {
        ZStack {
            IronroadStyle.background.ignoresSafeArea()
            HStack(spacing: 0) {
                half("On the road", road)
                half("In a fight", fight)
            }
            if let fault { Text(fault).ironroadText(.body).foregroundStyle(IronroadStyle.figure) }
        }
        .preferredColorScheme(.dark)
        .task {
            do {
                let sheet = try await TravellerSheet()
                road = try await sheet.draw(.world(wet: 0), through: .road)
                fight = try await sheet.draw(.fight(rim: TravellerSheet.ember))
            } catch {
                fault = "\(error)"
            }
        }
    }

    private func half(_ name: String, _ picture: CGImage?) -> some View {
        VStack(spacing: 8) {
            if let picture { Image(uiImage: UIImage(cgImage: picture)).resizable().scaledToFit() }
            Text(name).ironroadText(.body).foregroundStyle(IronroadStyle.figure)
        }
        .frame(maxWidth: .infinity)
    }
}
#endif
