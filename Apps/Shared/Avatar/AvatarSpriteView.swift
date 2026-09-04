import Observation
import SwiftUI

/// Pure placement math for `AvatarSpriteView`, factored out so it is
/// testable without rendering: the atlas's `origin` (crop top-left, canvas
/// pixels) and `ground_by_yaw` (root projection, canvas pixels) together
/// say where the crop must sit relative to the character's map position.
public enum AvatarSpriteGeometry {
    public struct Placement: Equatable {
        public let size: CGSize
        public let offset: CGPoint
    }

    /// `size` is the sprite at `scale` points per sheet pixel; `offset`
    /// shifts it so canvas point `(groundX, groundY)` lands at the view's
    /// local origin -- the point a parent then `.position()`s onto the
    /// character's map spot (design: `draw_at = map_pos + (origin − ground) × scale`).
    public static func placement(
        rect: BakeAtlas.SpriteRect,
        groundX: Double,
        groundY: Double,
        scale: CGFloat
    ) -> Placement {
        let dx = rect.originX - groundX
        let dy = rect.originY - groundY
        let size = CGSize(
            width: Double(rect.w) * Double(scale),
            height: Double(rect.h) * Double(scale)
        )
        let offset = CGPoint(x: dx * Double(scale), y: dy * Double(scale))
        return Placement(size: size, offset: offset)
    }
}

/// Draws one cropped sprite from a bake's sheet, anchored on its ground
/// point (§ design "The app": AvatarSpriteView).
public struct AvatarSpriteView: View {
    /// One sheet pixel is one point at the journey profile (64 px/m; a
    /// standing character is ~115 px tall); the existing map marker is 96 pt
    /// tall, so journey sprites are scaled by 96/115 to match it.
    public static let journeyToMapMarkerScale: CGFloat = 96.0 / 115.0

    let sheet: CGImage
    let rect: BakeAtlas.SpriteRect
    let groundX: Double
    let groundY: Double
    let scale: CGFloat

    public init(
        sheet: CGImage,
        rect: BakeAtlas.SpriteRect,
        groundX: Double,
        groundY: Double,
        scale: CGFloat = AvatarSpriteView.journeyToMapMarkerScale
    ) {
        self.sheet = sheet
        self.rect = rect
        self.groundX = groundX
        self.groundY = groundY
        self.scale = scale
    }

    public var body: some View {
        let placement = AvatarSpriteGeometry.placement(
            rect: rect, groundX: groundX, groundY: groundY, scale: scale
        )
        let cropRect = CGRect(x: rect.x, y: rect.y, width: rect.w, height: rect.h)
        Group {
            if let cropped = sheet.cropping(to: cropRect) {
                Image(decorative: cropped, scale: 1, orientation: .up)
                    .resizable()
                    .interpolation(.none)
                    .antialiased(false)
                    .frame(width: placement.size.width, height: placement.size.height)
            } else {
                Color.clear.frame(width: placement.size.width, height: placement.size.height)
            }
        }
        .offset(x: placement.offset.x, y: placement.offset.y)
        .accessibilityHidden(true)
    }
}

/// Steps the frame index of one clip. Driven by a `TimelineView(.periodic)`
/// calling `tick(now:)`; loops for `loop` clips, holds the last sampled
/// frame and calls `onComplete` once for `once` clips, and holds frame 0
/// without a `tick` producing any motion when Reduce Motion is set.
@Observable
public final class AvatarAnimator {
    public private(set) var frameIndex: Int = 0

    private var sampledFrameCount = 1
    private var isLoop = true
    private var fps: Double = 30
    private var stride = 1
    private var reduceMotion = false
    private var onComplete: (() -> Void)?
    private var lastTick: Date?
    private var didComplete = false

    public init() {}

    /// Starts (or restarts) playback of `clip`. `stride` is the atlas
    /// bake's `frames.stride` -- the animator steps sampled frames, not raw
    /// animation frames, at `fps / stride`.
    public func play(clip: BakeAtlas.Clip, stride: Int, reduceMotion: Bool, onComplete: (() -> Void)? = nil) {
        sampledFrameCount = max(1, clip.sampledFrames.count)
        isLoop = clip.isLoop
        fps = Double(clip.fps)
        self.stride = max(1, stride)
        self.reduceMotion = reduceMotion
        self.onComplete = onComplete
        frameIndex = 0
        lastTick = nil
        didComplete = false
    }

    /// Called from `TimelineView(.periodic)`'s current date each tick.
    public func tick(now: Date) {
        guard !reduceMotion else {
            frameIndex = 0
            return
        }
        guard fps > 0, stride > 0, sampledFrameCount > 1 else { return }
        guard let lastTick else {
            self.lastTick = now
            return
        }
        let stepSeconds = Double(stride) / fps
        let elapsed = now.timeIntervalSince(lastTick)
        guard stepSeconds > 0, elapsed >= stepSeconds else { return }
        let steps = Int(elapsed / stepSeconds)
        self.lastTick = now
        advance(by: steps)
    }

    private func advance(by steps: Int) {
        guard steps > 0, !didComplete else { return }
        let next = frameIndex + steps
        if isLoop {
            frameIndex = next % sampledFrameCount
        } else if next >= sampledFrameCount - 1 {
            frameIndex = sampledFrameCount - 1
            didComplete = true
            onComplete?()
        } else {
            frameIndex = next
        }
    }
}
