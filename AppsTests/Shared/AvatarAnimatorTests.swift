import Foundation
import Testing

@testable import Ironroad

/// `BakeAtlas.Clip` is `Decodable`-only (no public memberwise init), so test
/// clips are built the same way real ones are: decoded from JSON.
private func testClip(
    kind: String,
    frames: Int,
    fps: Int,
    sampledFrames: [Int],
    markers: [String: Int] = [:]
) throws -> BakeAtlas.Clip {
    let markersJSON = markers.map { "\"\($0.key)\":\($0.value)" }.joined(separator: ",")
    let sampledJSON = sampledFrames.map(String.init).joined(separator: ",")
    let json = """
    {"name":"test_clip","kind":"\(kind)","frames":\(frames),"fps":\(fps),
     "sampled_frames":[\(sampledJSON)],"markers":{\(markersJSON)},
     "root_motion_z_m_per_cycle":0.0,"frames_by_yaw":{}}
    """
    return try JSONDecoder().decode(BakeAtlas.Clip.self, from: Data(json.utf8))
}

@Suite("Avatar animator")
struct AvatarAnimatorTests {
    @Test("Each sampled frame is held for (next - this) / fps -- light_fire's marker breaks the regular stride")
    func lightFireNonUniformHolds() throws {
        // light_fire (tools/character/ironroad_character/contract.py CLIPS):
        // 75 raw frames, kind "once", marker "fire_on" at frame 55. A
        // stride-10 profile samples 0,10,...,70, plus the off-stride marker
        // at 55, plus (a `once` clip always holds its own last frame,
        // design "frames.stride alignment") frame 74: gaps of
        // 10,10,10,10,10,5,5,10,4 raw frames, not a uniform 10.
        let sampled = [0, 10, 20, 30, 40, 50, 55, 60, 70, 74]
        let clip = try testClip(kind: "once", frames: 75, fps: 30, sampledFrames: sampled, markers: ["fire_on": 55])
        let animator = AvatarAnimator()
        animator.play(clip: clip, reduceMotion: false)

        var now = Date()
        animator.tick(now: now) // establishes the animator's clock; no motion yet
        #expect(animator.frameIndex == 0)

        // Index 0 -> 1 needs a 10-frame gap: 10/30 fps = 1/3 s.
        now.addTimeInterval(0.30)
        animator.tick(now: now)
        #expect(animator.frameIndex == 0, "under the 1/3 s threshold")
        now.addTimeInterval(0.05) // cumulative 0.35 s > 1/3 s
        animator.tick(now: now)
        #expect(animator.frameIndex == 1)

        // Walk forward to index 5 (four more 10-frame, 1/3 s gaps).
        for _ in 0..<4 {
            now.addTimeInterval(10.0 / 30.0 + 0.01)
            animator.tick(now: now)
        }
        #expect(animator.frameIndex == 5)

        // Index 5 -> 6 needs only a 5-frame gap: 5/30 fps = 1/6 s, shorter
        // than the 1/3 s gaps either side of it.
        now.addTimeInterval(0.10) // under 1/6 s (0.1667)
        animator.tick(now: now)
        #expect(animator.frameIndex == 5)
        now.addTimeInterval(0.08) // cumulative 0.18 s > 1/6 s
        animator.tick(now: now)
        #expect(animator.frameIndex == 6)
    }

    @Test("A loop's last sampled frame holds for (frames - last) / fps, then wraps to frame 0")
    func loopWraparoundHoldsRemainingRawFrames() throws {
        let clip = try testClip(kind: "loop", frames: 40, fps: 30, sampledFrames: [0, 10, 20, 30])
        let animator = AvatarAnimator()
        animator.play(clip: clip, reduceMotion: false)

        var now = Date()
        animator.tick(now: now)
        for _ in 0..<3 {
            now.addTimeInterval(10.0 / 30.0 + 0.01)
            animator.tick(now: now)
        }
        #expect(animator.frameIndex == 3)

        // frames(40) - last_sampled(30) = 10 raw frames -> 1/3 s, the same
        // gap as every step here, but this exercises the wrap path
        // specifically: frameIndex must return to 0, not advance to 4.
        now.addTimeInterval(10.0 / 30.0 + 0.01)
        animator.tick(now: now)
        #expect(animator.frameIndex == 0)
    }

    @Test("A once clip's onComplete fires exactly once, and the last frame holds forever after")
    func onceClipCompletesOnceAndHolds() throws {
        var completions = 0
        let clip = try testClip(kind: "once", frames: 20, fps: 30, sampledFrames: [0, 10, 19])
        let animator = AvatarAnimator()
        animator.play(clip: clip, reduceMotion: false, onComplete: { completions += 1 })

        var now = Date()
        animator.tick(now: now)
        now.addTimeInterval(10.0 / 30.0 + 0.01) // index 0 -> 1
        animator.tick(now: now)
        #expect(animator.frameIndex == 1)
        #expect(completions == 0)

        now.addTimeInterval(9.0 / 30.0 + 0.01) // index 1 -> 2 (the last sample): completes
        animator.tick(now: now)
        #expect(animator.frameIndex == 2)
        #expect(completions == 1)

        // Any further ticks, even long after, never advance past the last
        // frame or fire onComplete a second time.
        now.addTimeInterval(5.0)
        animator.tick(now: now)
        #expect(animator.frameIndex == 2)
        #expect(completions == 1)
    }

    @Test("Reduce Motion holds frame 0 regardless of elapsed time")
    func reduceMotionHoldsFrameZero() throws {
        let clip = try testClip(kind: "loop", frames: 40, fps: 30, sampledFrames: [0, 10, 20, 30])
        let animator = AvatarAnimator()
        animator.play(clip: clip, reduceMotion: true)

        var now = Date()
        animator.tick(now: now)
        now.addTimeInterval(5.0)
        animator.tick(now: now)
        #expect(animator.frameIndex == 0)
    }

    @Test("A tick's leftover time carries into the next tick, so playback does not drift")
    func remainderCarriesBetweenTicks() throws {
        // Two ticks of 0.20 s each (0.40 s total) must advance past the
        // first 1/3 s (0.333 s) gap exactly once -- if the remainder from
        // the first 0.20 s tick were dropped instead of carried, the second
        // 0.20 s tick alone would still be short of 0.333 s and nothing
        // would ever advance.
        let clip = try testClip(kind: "loop", frames: 40, fps: 30, sampledFrames: [0, 10, 20, 30])
        let animator = AvatarAnimator()
        animator.play(clip: clip, reduceMotion: false)

        var now = Date()
        animator.tick(now: now)
        now.addTimeInterval(0.20)
        animator.tick(now: now)
        #expect(animator.frameIndex == 0, "0.20 s alone is short of the 0.333 s gap")
        now.addTimeInterval(0.20) // cumulative 0.40 s > 0.333 s
        animator.tick(now: now)
        #expect(animator.frameIndex == 1, "the first tick's 0.20 s remainder must have carried forward")
    }
}
