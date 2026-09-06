import Foundation
import IronroadCore
import Observation

/// What a view needs to render one frame of the avatar: which bake, which
/// clip, which of the atlas's yaws to face, and the camp state driving the
/// idle clip once any queued transition finishes.
public struct AvatarPresentation: Equatable, Sendable {
    public var bakeID: String
    public var clip: String
    public var yawDegrees: Double
    public var campState: CampState

    public init(bakeID: String, clip: String, yawDegrees: Double, campState: CampState) {
        self.bakeID = bakeID
        self.clip = clip
        self.yawDegrees = yawDegrees
        self.campState = campState
    }
}

/// One entry in the director's queue: a clip to play, optionally facing a
/// new yaw, optionally for a computed duration (the walk) rather than until
/// its own `once` completion.
public struct AvatarQueueItem: Equatable, Sendable {
    public let clip: String
    public let yawDegrees: Double?
    public let duration: TimeInterval?
}

/// Turns app events into the clip sequence the avatar plays, per §8.6 (camp
/// props/markers) and §9.6 (camp transitions): a leg change walks the chord
/// between two map points, facing the nearest atlas yaw, for the chord's
/// duration, then settles into the current camp state's idle; an idle-days
/// change plays `CampState.campTransitions` in order, then the new idle.
///
/// `AvatarSpriteView`'s `AvatarAnimator` drives frames for
/// `presentation.clip`; call `clipDidComplete()` when a `once` clip's
/// animator finishes, and `walkDidFinish()` when a walk's computed
/// `duration` has elapsed (a timer in the view layer, not this type, owns
/// wall-clock time).
@Observable
public final class AvatarDirector {
    public private(set) var presentation: AvatarPresentation
    public var reduceMotion: Bool

    private var queue: [AvatarQueueItem] = []

    public init(
        bakeID: String,
        initialCampState: CampState = .standing,
        reduceMotion: Bool = false
    ) {
        presentation = AvatarPresentation(
            bakeID: bakeID,
            clip: initialCampState.idleClip,
            yawDegrees: 0,
            campState: initialCampState
        )
        self.reduceMotion = reduceMotion
    }

    public func setBakeID(_ bakeID: String) {
        presentation.bakeID = bakeID
    }

    /// A leg change: walk the chord from `from` to `to`, facing the nearest
    /// of `yawsDeg` to the chord's direction, for
    /// `chordLength ÷ (rootMotionMetresPerCycle × pixelsPerMetre × spriteScale) × cycleSeconds`
    /// (the design's S4 formula); then the current camp state's idle. Under
    /// Reduce Motion, jumps straight to the destination's idle with no walk.
    public func legChanged(
        from: MapPoint,
        to: MapPoint,
        yawsDeg: [Int],
        rootMotionMetresPerCycle: Double,
        cycleSeconds: Double,
        pixelsPerMetre: Double,
        spriteScale: Double
    ) {
        guard !reduceMotion else {
            queue = []
            presentation.clip = presentation.campState.idleClip
            return
        }

        let dx = to.x - from.x
        let dy = to.y - from.y
        let chordLengthPoints = (dx * dx + dy * dy).squareRoot()

        if chordLengthPoints > 0 {
            // §1.6: yaw 0 is the camera looking along -Z at the character's
            // face, yaw 180 is the camera behind them looking along +Z (the
            // journey view). Map dy < 0 (up-screen, away from the viewer) to
            // 180 -- we see the character's back -- and dy > 0 (down-screen,
            // toward the viewer) to 0, so atan2's second argument is `dy`
            // itself, not `-dy`.
            let headingDegrees = (atan2(dx, dy) * 180.0 / .pi).truncatingRemainder(dividingBy: 360)
            presentation.yawDegrees = Double(BakeAtlas.nearestYaw(in: yawsDeg, toDegrees: headingDegrees))
        }

        let pointsPerCycle = rootMotionMetresPerCycle * pixelsPerMetre * spriteScale
        let duration = pointsPerCycle > 0 ? (chordLengthPoints / pointsPerCycle) * cycleSeconds : 0

        queue = []
        presentation.clip = "walk"
        walkDuration = duration
    }

    /// A walk's computed duration elapsed: return to the current camp
    /// state's idle. `legChanged` always clears the queue when it starts a
    /// walk, and `idleDays` (which would otherwise queue a transition
    /// during one) instead interrupts the walk immediately via its own
    /// `advanceQueueOrIdle()` call, so the queue is always empty by the
    /// time this runs -- there is no "resume a queued transition after the
    /// walk" path today.
    public func walkDidFinish() {
        walkDuration = nil
        advanceQueueOrIdle()
    }

    /// The currently playing `once` transition clip finished: advance to
    /// the next queued clip, or the camp state's idle once the queue is
    /// empty.
    public func clipDidComplete() {
        advanceQueueOrIdle()
    }

    /// An idle-days change: the §9.6 transition chain from the current camp
    /// state to the one `idleDays` implies, then its idle. Under Reduce
    /// Motion, jumps straight to the destination's idle with no chain.
    public func idleDays(_ idleDays: Int) {
        let newState = CampState(idleDays: idleDays)
        guard newState != presentation.campState else { return }

        if reduceMotion {
            presentation.campState = newState
            presentation.clip = newState.idleClip
            queue = []
            return
        }

        let clips = CampState.campTransitions(from: presentation.campState, to: newState)
        presentation.campState = newState
        queue = clips.map { AvatarQueueItem(clip: $0, yawDegrees: nil, duration: nil) }
        advanceQueueOrIdle()
    }

    /// The duration remaining on a queued or in-flight `walk`, if any --
    /// exposed for the view layer's timer to schedule `walkDidFinish()`.
    public private(set) var walkDuration: TimeInterval?

    /// §2.11's `restless` state enters and leaves by a crossfade between two
    /// idles, which `campTransitions` names "crossfade"; no atlas has a clip
    /// of that name, so treating it as a clip left the marker with nothing to
    /// draw and the chain stalled on it forever. It is a zero-length step.
    private static let crossfadePseudoClip = "crossfade"

    private func advanceQueueOrIdle() {
        while let first = queue.first, first.clip == Self.crossfadePseudoClip {
            queue.removeFirst()
        }
        guard !queue.isEmpty else {
            presentation.clip = presentation.campState.idleClip
            return
        }
        let next = queue.removeFirst()
        presentation.clip = next.clip
        if let yaw = next.yawDegrees {
            presentation.yawDegrees = yaw
        }
        walkDuration = next.duration
    }
}
