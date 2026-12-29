import IronroadCore
import Metal
import QuartzCore
import RealityKit
import SwiftUI

/// The same road, drawn as often as it is told and no oftener, for a device
/// that is hot (`VistaEase`).
///
/// `RealityView` has no public way to draw fewer pictures. `RealityRenderer`
/// draws one whenever it is asked, and a display link asks: Apple's own way to
/// hold a game to thirty. While nobody asks, the last picture stays.
@available(iOS 27.0, *)
struct VistaCanvas: UIViewRepresentable {
    let stage: VistaStage
    let ease: VistaEase
    let isPaused: Bool

    func makeUIView(context: Context) -> VistaPane { VistaPane(stage) }

    func updateUIView(_ pane: VistaPane, context: Context) { pane.turn(to: ease, isPaused: isPaused) }
}

@available(iOS 27.0, *)
final class VistaPane: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }

    private let stage: VistaStage
    private var easel: Easel?
    private var link: CADisplayLink?
    private var last: Double?
    private var ease = VistaEase.simpler
    private var isPaused = true
    /// Pictures asked for that are not on the screen yet.
    private var inHand = 0

    /// What draws, and what it draws on. The picture is made on a sheet of our
    /// own and then laid on the screen; `turn` keeps the two in order.
    private struct Easel {
        let renderer: RealityRenderer
        let commands: any MTLCommandQueue
        let turn: any MTLEvent
        var turns: UInt64 = 0
        var sheet: (any MTLTexture)?
    }

    init(_ stage: VistaStage) {
        self.stage = stage
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        do { easel = try prepare() } catch { stage.failed(error) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    private enum Fault: Error { case noGraphics }

    private func prepare() throws -> Easel {
        guard let device = MTLCreateSystemDefaultDevice(), let commands = device.makeCommandQueue(), let turn = device.makeEvent(),
              let layer = layer as? CAMetalLayer
        else { throw Fault.noGraphics }
        layer.device = device
        layer.pixelFormat = .bgra8Unorm_srgb
        layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        // Each picture is copied into it.
        layer.framebufferOnly = false
        layer.isOpaque = true

        let renderer = try RealityRenderer()
        renderer.entities.append(stage.root)
        renderer.activeCamera = stage.camera
        // As a view on the screen does.
        renderer.cameraSettings.isToneMappingEnabled = true
        renderer.cameraSettings.antialiasing = .multisample4X
        renderer.cameraSettings.colorBackground = .color(UIColor.black.cgColor)
        return Easel(renderer: renderer, commands: commands, turn: turn)
    }

    // MARK: When

    func turn(to ease: VistaEase, isPaused: Bool) {
        (self.ease, self.isPaused) = (ease, isPaused)
        pace()
        size()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        link?.invalidate()
        link = nil
        if window != nil {
            // It holds on to this view until it is told to stop, which leaving the window does.
            link = CADisplayLink(target: self, selector: #selector(drawNext))
            link?.add(to: .main, forMode: .common)
        }
        pace()
        size()
    }

    private func pace() {
        guard let link else { return }
        let pictures = Float(ease.picturesPerSecond)
        link.preferredFrameRateRange = CAFrameRateRange(minimum: pictures, maximum: pictures, preferred: pictures)
        if isPaused, !link.isPaused { last = nil }
        link.isPaused = isPaused
    }

    @objc private func drawNext(_ link: CADisplayLink) {
        let seconds = last.map { link.targetTimestamp - $0 } ?? 0
        last = link.targetTimestamp
        stage.tick(seconds)
        autoreleasepool {
            do { try paint(seconds) } catch { stage.failed(error) }
        }
    }

    // MARK: The picture

    override func layoutSubviews() {
        super.layoutSubviews()
        size()
    }

    /// Fewer points than the screen has; the layer spreads them out.
    private func size() {
        let points = traitCollection.displayScale * ease.sharpness
        guard let layer = layer as? CAMetalLayer, points > 0, bounds.width >= 1, bounds.height >= 1 else { return }
        let size = CGSize(width: (bounds.width * points).rounded(), height: (bounds.height * points).rounded())
        if layer.drawableSize != size { layer.drawableSize = size }
    }

    private func sheet(for size: CGSize) -> (any MTLTexture)? {
        let (width, height) = (Int(size.width), Int(size.height))
        if let sheet = easel?.sheet, sheet.width == width, sheet.height == height { return sheet }
        guard width > 0, height > 0 else { return nil }
        let form = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: width, height: height, mipmapped: false)
        form.usage = [.renderTarget, .shaderRead]
        form.storageMode = .private
        let sheet = easel?.commands.device.makeTexture(descriptor: form)
        easel?.sheet = sheet
        return sheet
    }

    private func paint(_ seconds: Double) throws {
        guard inHand < 2, let layer = layer as? CAMetalLayer, let sheet = sheet(for: layer.drawableSize), let easel else { return }
        let output = try RealityRenderer.CameraOutput(.singleProjection(colorTexture: sheet))
        let (isDrawn, isLaid) = (easel.turns + 1, easel.turns + 2)
        guard let work = easel.commands.makeCommandBuffer() else { return }
        try easel.renderer.updateAndRender(
            deltaTime: min(max(seconds, 0), 0.1), cameraOutput: output,
            // Not before the last one has been taken off the sheet.
            actionsBeforeRender: easel.turns == 0 ? [] : [.wait(for: easel.turn, value: easel.turns)],
            actionsAfterRender: [.signal(easel.turn, value: isDrawn)])
        work.encodeWaitForEvent(easel.turn, value: isDrawn)
        if let drawable = layer.nextDrawable(), drawable.texture.width == sheet.width, drawable.texture.height == sheet.height,
           let copy = work.makeBlitCommandEncoder() {
            copy.copy(from: sheet, to: drawable.texture)
            copy.endEncoding()
            work.present(drawable)
        }
        work.encodeSignalEvent(easel.turn, value: isLaid)
        work.addCompletedHandler { [weak self] _ in
            Task { @MainActor [weak self] in self?.inHand -= 1 }
        }
        inHand += 1
        work.commit()
        self.easel?.turns = isLaid
    }
}

@available(iOS 27.0, *)
extension VistaDome {
    @MainActor
    static func resource() throws -> MeshResource {
        var form = MeshDescriptor(name: "sky")
        form.positions = MeshBuffers.Positions(mesh.positions)
        // RealityKit counts up from the bottom of a picture.
        form.textureCoordinates = MeshBuffers.TextureCoordinates(mesh.onPicture.map { SIMD2($0.x, 1 - $0.y) })
        form.primitives = .triangles(mesh.triangles)
        return try .generate(from: [form])
    }

    @MainActor
    static func material(_ picture: CGImage) throws -> UnlitMaterial {
        var material = UnlitMaterial()
        material.color = .init(texture: .init(try TextureResource(image: picture, options: .init(semantic: .color))))
        return material
    }
}
