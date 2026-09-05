import Foundation
import IronroadCore
import Testing

@testable import Ironroad

/// The director never touches a live clock itself -- `legChanged` computes
/// a `walkDuration` and the caller (a view-layer timer in the real app)
/// calls `walkDidFinish()` when it elapses, and a `once` transition clip's
/// completion is likewise reported by the caller via `clipDidComplete()`.
/// So "testing with a fake clock" here means calling those completion hooks
/// directly instead of waiting on wall-clock time -- there is no timer to
/// fake.
@Suite("Avatar director")
struct AvatarDirectorTests {
    @Test("A leg change facing up-screen (away from the viewer) selects yaw 180: the contract's journey view")
    func legChangeFacesChordAndQueuesWalk() {
        let director = AvatarDirector(bakeID: "bake-1", initialCampState: .standing)
        // Straight up the screen (dy < 0, moving away from the viewer): §1.6
        // defines yaw 180 as the camera behind the character looking along
        // +Z (the journey view, "low three-quarter behind") -- walking away
        // must show the character's back, not their face (yaw 0).
        director.legChanged(
            from: MapPoint(x: 100, y: 100),
            to: MapPoint(x: 100, y: 50),
            yawsDeg: [0, 90, 180, 270],
            rootMotionMetresPerCycle: 1.28,
            cycleSeconds: 32.0 / 30.0,
            pixelsPerMetre: 64,
            spriteScale: 96.0 / 115.0
        )
        #expect(director.presentation.clip == "walk")
        #expect(director.presentation.yawDegrees == 180)
        let duration = try! #require(director.walkDuration)
        #expect(duration > 0)

        // pointsPerCycle = 1.28 * 64 * (96/115); chordLength = 50 points.
        let pointsPerCycle = 1.28 * 64 * (96.0 / 115.0)
        let expectedDuration = (50.0 / pointsPerCycle) * (32.0 / 30.0)
        #expect(abs(duration - expectedDuration) < 0.0001)
    }

    @Test("A leg change facing down-screen (toward the viewer) selects yaw 0: the contract's face-on view")
    func legChangeTowardViewerSelectsYawZero() {
        let director = AvatarDirector(bakeID: "bake-1", initialCampState: .standing)
        // Straight down the screen (dy > 0, moving toward the viewer): §1.6
        // defines yaw 0 as the camera looking along -Z at the character's
        // face.
        director.legChanged(
            from: MapPoint(x: 100, y: 50),
            to: MapPoint(x: 100, y: 100),
            yawsDeg: [0, 90, 180, 270],
            rootMotionMetresPerCycle: 1.28,
            cycleSeconds: 32.0 / 30.0,
            pixelsPerMetre: 64,
            spriteScale: 96.0 / 115.0
        )
        #expect(director.presentation.yawDegrees == 0)
    }

    @Test("Finishing the walk settles into the current camp state's idle")
    func walkFinishSettlesToIdle() {
        let director = AvatarDirector(bakeID: "bake-1", initialCampState: .standing)
        director.legChanged(
            from: MapPoint(x: 0, y: 0),
            to: MapPoint(x: 10, y: 0),
            yawsDeg: [0, 90, 180, 270],
            rootMotionMetresPerCycle: 1.28,
            cycleSeconds: 32.0 / 30.0,
            pixelsPerMetre: 64,
            spriteScale: 96.0 / 115.0
        )
        #expect(director.presentation.clip == "walk")
        director.walkDidFinish()
        #expect(director.presentation.clip == CampState.standing.idleClip)
        #expect(director.walkDuration == nil)
    }

    @Test("Idle days 0 to 14 queues the standing-to-fire enter chain, then idle_fire")
    func idleDaysZeroToFourteenChainsToFire() {
        let director = AvatarDirector(bakeID: "bake-1", initialCampState: .standing)
        director.idleDays(14)

        #expect(director.presentation.campState == .fire)
        // "crossfade" (standing to restless, §2.11) is not a clip in any
        // atlas: it is skipped as a zero-length step, so the first clip the
        // marker draws is sit_down. Presenting "crossfade" left the marker
        // with no frames and the chain stalled there for good.
        #expect(director.presentation.clip == "sit_down")
        director.clipDidComplete()
        #expect(director.presentation.clip == "unpack")
        director.clipDidComplete()
        #expect(director.presentation.clip == "light_fire")
        director.clipDidComplete()
        #expect(director.presentation.clip == "idle_fire")

        // The queue is empty now; a further completion call is a no-op.
        director.clipDidComplete()
        #expect(director.presentation.clip == "idle_fire")
    }

    @Test("Idle days 0 to 2 (restless) is a crossfade only: the restless idle shows at once")
    func idleDaysToRestlessShowsIdleImmediately() {
        let director = AvatarDirector(bakeID: "bake-1", initialCampState: .standing)
        director.idleDays(2)
        #expect(director.presentation.campState == .restless)
        #expect(director.presentation.clip == "idle_restless")

        director.idleDays(0)
        #expect(director.presentation.campState == .standing)
        #expect(director.presentation.clip == "idle_stand")
    }

    @Test("Idle days 14 to 0 queues the fire rise clip, then idle_stand")
    func idleDaysFourteenToZeroRisesToStanding() {
        let director = AvatarDirector(bakeID: "bake-1", initialCampState: .fire)
        director.idleDays(0)

        #expect(director.presentation.campState == .standing)
        #expect(director.presentation.clip == "rise_fire")

        director.clipDidComplete()
        #expect(director.presentation.clip == "idle_stand")
    }

    @Test("Idle days to the same camp state is a no-op")
    func idleDaysSameStateIsNoOp() {
        let director = AvatarDirector(bakeID: "bake-1", initialCampState: .restless)
        director.idleDays(2) // still within the restless band [2, 4)
        #expect(director.presentation.campState == .restless)
        #expect(director.presentation.clip == CampState.restless.idleClip)
    }

    @Test("Reduce Motion yields only the destination's idle: no walk, no transition chain")
    func reduceMotionSkipsWalkAndChain() {
        let director = AvatarDirector(bakeID: "bake-1", initialCampState: .standing, reduceMotion: true)

        director.legChanged(
            from: MapPoint(x: 0, y: 0),
            to: MapPoint(x: 100, y: 0),
            yawsDeg: [0, 90, 180, 270],
            rootMotionMetresPerCycle: 1.28,
            cycleSeconds: 32.0 / 30.0,
            pixelsPerMetre: 64,
            spriteScale: 96.0 / 115.0
        )
        #expect(director.presentation.clip == CampState.standing.idleClip)
        #expect(director.walkDuration == nil)

        director.idleDays(14)
        #expect(director.presentation.campState == .fire)
        #expect(director.presentation.clip == CampState.fire.idleClip)
    }
}
