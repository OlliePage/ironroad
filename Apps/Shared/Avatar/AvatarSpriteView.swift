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
    /// shifts it so canvas point `(groundX, groundY)` lands at the point a
    /// parent `.position()`s this view onto (the character's map spot).
    ///
    /// The design's `draw_at = map_pos + (origin − ground) × scale` assumes
    /// a top-left-anchored view; `AvatarSpriteView` instead applies
    /// `.frame(width:height:)` then `.offset(x:y:)`, and SwiftUI's
    /// `.position()` centres a `.frame`-sized view at its target point, so
    /// the anchor here is the frame's *centre*, not its top-left corner.
    /// The `+ size/2` term below corrects for that: without it, the sprite
    /// lands half a sprite-width/height away from where it should.
    public static func placement(
        rect: BakeAtlas.SpriteRect,
        groundX: Double,
        groundY: Double,
        scale: CGFloat
    ) -> Placement {
        let dx = rect.originX - groundX + Double(rect.w) / 2
        let dy = rect.originY - groundY + Double(rect.h) / 2
        let size = CGSize(
            width: Double(rect.w) * Double(scale),
            height: Double(rect.h) * Double(scale)
        )
        let offset = CGPoint(x: dx * Double(scale), y: dy * Double(scale))
        return Placement(size: size, offset: offset)
    }

    /// Points per sheet pixel that fit a standing character (1.80 m, §1.2)
    /// into `stageHeight` with `headroom` of the stage left above the crown.
    /// A stage frame is fixed in points while the bake's pixels per metre
    /// vary by profile, so the scale must come from the atlas, not a
    /// constant: at 160 px/m into a 106 pt stage this is about 0.34.
    public static func stageScale(stageHeight: CGFloat, pixelsPerMetre: Double, headroom: CGFloat = 0.08) -> CGFloat {
        let standingHeightPx = 1.80 * pixelsPerMetre
        guard standingHeightPx > 0, stageHeight > 0 else { return 1 }
        return stageHeight * (1 - headroom) / CGFloat(standingHeightPx)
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
///
/// `sampled_frames` is not evenly spaced: a marker frame or (for a `once`
/// clip) the clip's own last frame is always included even off the regular
/// stride (design "frames.stride alignment"), so each sampled frame is held
/// for a different real-time duration -- the raw-frame gap to the *next*
/// sampled frame, divided by fps. This animator holds `frameIndex` for
/// exactly that long before advancing, rather than assuming a uniform step.
@Observable
public final class AvatarAnimator {
    public private(set) var frameIndex: Int = 0

    private var sampledFrames: [Int] = [0]
    private var totalFrames = 1
    private var isLoop = true
    private var fps: Double = 30
    private var reduceMotion = false
    private var onComplete: (() -> Void)?
    private var lastTick: Date?
    /// Time accumulated toward `frameIndex`'s hold duration, carried across
    /// ticks so playback does not drift when a tick's delta doesn't divide
    /// evenly into frame durations.
    private var elapsedInCurrentFrame: TimeInterval = 0
    private var didComplete = false

    public init() {}

    /// Starts (or restarts) playback of `clip`.
    public func play(clip: BakeAtlas.Clip, reduceMotion: Bool, onComplete: (() -> Void)? = nil) {
        sampledFrames = clip.sampledFrames.isEmpty ? [0] : clip.sampledFrames
        totalFrames = max(clip.frames, (sampledFrames.last ?? 0) + 1)
        isLoop = clip.isLoop
        fps = Double(clip.fps)
        self.reduceMotion = reduceMotion
        self.onComplete = onComplete
        frameIndex = 0
        lastTick = nil
        elapsedInCurrentFrame = 0
        didComplete = false
    }

    /// Called from `TimelineView(.periodic)`'s current date each tick.
    public func tick(now: Date) {
        guard !reduceMotion else {
            frameIndex = 0
            return
        }
        guard let lastTick else {
            self.lastTick = now
            return
        }
        let delta = now.timeIntervalSince(lastTick)
        self.lastTick = now
        guard delta > 0, !didComplete, fps > 0 else { return }
        elapsedInCurrentFrame += delta

        while !didComplete {
            let duration = holdDuration(at: frameIndex)
            guard duration.isFinite, elapsedInCurrentFrame >= duration else { break }
            elapsedInCurrentFrame -= duration
            advanceOneFrame()
        }
    }

    /// Seconds `sampledFrames[index]` is held before advancing: the raw-frame
    /// gap to the next sampled frame, divided by fps -- except at the last
    /// sampled frame, where a loop holds for `(totalFrames - lastSampled) / fps`
    /// (the remaining raw frames before it wraps to frame 0) and a `once`
    /// clip holds forever (`.infinity`, so the tick loop above never
    /// advances past it).
    private func holdDuration(at index: Int) -> TimeInterval {
        guard fps > 0 else { return .infinity }
        if index < sampledFrames.count - 1 {
            return Double(sampledFrames[index + 1] - sampledFrames[index]) / fps
        }
        guard isLoop else { return .infinity }
        return Double(totalFrames - sampledFrames[index]) / fps
    }

    /// Advances from `frameIndex` toward `frameIndex + 1`, wrapping a loop
    /// back to 0 once it was already at the last sample. A `once` clip
    /// completes the moment it *reaches* its last sampled frame -- not on
    /// some further event past it, which the last frame's own
    /// `holdDuration` (`.infinity` for a `once` clip) would never produce.
    private func advanceOneFrame() {
        guard frameIndex < sampledFrames.count - 1 else {
            if isLoop {
                frameIndex = 0
            }
            return
        }
        frameIndex += 1
        if frameIndex == sampledFrames.count - 1, !isLoop {
            didComplete = true
            onComplete?()
        }
    }
}
