import Foundation
import IronroadCore
import Testing

@testable import Ironroad

/// `BakeAtlas.Clip` is `Decodable`-only; build one for `name` the same way
/// real ones are: decoded from JSON.
private func testClip(name: String, kind: String, frames: Int, fps: Int, sampledFrames: [Int]) throws -> BakeAtlas.Clip {
    let sampledJSON = sampledFrames.map(String.init).joined(separator: ",")
    let json = """
    {"name":"\(name)","kind":"\(kind)","frames":\(frames),"fps":\(fps),
     "sampled_frames":[\(sampledJSON)],"markers":{},
     "root_motion_z_m_per_cycle":0.0,"frames_by_yaw":{}}
    """
    return try JSONDecoder().decode(BakeAtlas.Clip.self, from: Data(json.utf8))
}

/// Reproduces the real production wiring end to end at the unit level:
/// `WorldMapAvatarMarker.configure(presentation:bake:)` (re)plays an
/// `AvatarAnimator` whenever `presentation.clip` changes, with `onComplete`
/// wired straight to `AvatarDirector.clipDidComplete()` (via
/// `PhoneRootScreen`'s `avatarOnClipComplete` closure). This type is that
/// same wiring, minus SwiftUI.
private final class ClipDrivenPlayback {
    let director: AvatarDirector
    private let clips: [String: BakeAtlas.Clip]
    private let animator = AvatarAnimator()
    private var configuredClip: String?

    init(director: AvatarDirector, clips: [String: BakeAtlas.Clip]) {
        self.director = director
        self.clips = clips
    }

    func tick(now: Date) {
        configureIfNeeded()
        animator.tick(now: now)
        configureIfNeeded() // pick up a clip change onComplete may have just caused
    }

    private func configureIfNeeded() {
        guard configuredClip != director.presentation.clip else { return }
        configuredClip = director.presentation.clip
        guard let clip = clips[director.presentation.clip] else { return }
        animator.play(clip: clip, reduceMotion: false, onComplete: { [director] in
            director.clipDidComplete()
        })
    }
}

@Suite("Avatar queue integration (H1)")
struct AvatarQueueIntegrationTests {
    @Test("A camp transition advances from crossfade through to idle_fire by animator ticks alone -- no direct clipDidComplete/walkDidFinish calls")
    func campTransitionAdvancesByTicksAlone() throws {
        // idleDays(14) from standing queues CampState.campTransitions(standing, fire)
        // == ["crossfade", "sit_down", "unpack", "light_fire"], then idle_fire.
        // Every clip below is a 10-frame, 30fps `once` clip sampled at
        // [0, 9] (a single 9-frame, 0.3s gap) except idle_fire, a loop.
        let clips: [String: BakeAtlas.Clip] = [
            "sit_down": try testClip(name: "sit_down", kind: "once", frames: 10, fps: 30, sampledFrames: [0, 9]),
            "unpack": try testClip(name: "unpack", kind: "once", frames: 10, fps: 30, sampledFrames: [0, 9]),
            "light_fire": try testClip(name: "light_fire", kind: "once", frames: 10, fps: 30, sampledFrames: [0, 9]),
            "idle_fire": try testClip(name: "idle_fire", kind: "loop", frames: 10, fps: 30, sampledFrames: [0, 9])
        ]

        let director = AvatarDirector(bakeID: "bake-1", initialCampState: .standing)
        let playback = ClipDrivenPlayback(director: director, clips: clips)

        director.idleDays(14)
        #expect(director.presentation.campState == .fire)
        // "crossfade" is §2.11's restless step, not a clip in any atlas; the
        // director skips it as a zero-length step, so playback starts on
        // sit_down. (The fixture deliberately has no "crossfade" clip.)
        #expect(director.presentation.clip == "sit_down")

        // Ticks arrive at a real TimelineView's cadence (1/30s), not one big
        // jump per clip: a clip transition resets the new animator's clock
        // (configureIfNeeded() calls animator.play(), which clears
        // lastTick), so the very next tick only re-establishes that clock
        // and makes no progress -- true in the real app too, but there it
        // costs one 1/30s frame out of a continuous stream, not a whole
        // test step. Each `once` clip here needs just over 0.3s (the
        // 9-frame/30fps gap) to complete and, through the wired
        // onComplete, advance the director to the next queued clip --
        // purely from ticks.
        var now = Date()
        let tickInterval: TimeInterval = 1.0 / 30.0
        playback.tick(now: now) // establishes the animator's clock

        let expectedSequence = ["sit_down", "unpack", "light_fire", "idle_fire"]
        for expectedClip in expectedSequence {
            var reachedExpectedClip = false
            for _ in 0..<60 { // up to 2s of ticks: generous for a 0.3s-per-clip chain
                now.addTimeInterval(tickInterval)
                playback.tick(now: now)
                if director.presentation.clip == expectedClip {
                    reachedExpectedClip = true
                    break
                }
            }
            #expect(reachedExpectedClip, "stuck at \(director.presentation.clip), expected \(expectedClip)")
        }

        // idle_fire is a loop: further ticks keep it playing, not advancing
        // to some clip beyond the queue.
        for _ in 0..<10 {
            now.addTimeInterval(tickInterval)
            playback.tick(now: now)
        }
        #expect(director.presentation.clip == "idle_fire")
    }
}
