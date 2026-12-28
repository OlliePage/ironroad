import Foundation
import Testing

@testable import IronroadCore

struct HoldClockTests {
    private static let six = Date(timeIntervalSince1970: 1_798_394_400)
    private static func clock(_ target: Int = 45) -> HoldClock {
        HoldClock(row: .init(block: UUID(), row: UUID()), tappedAt: six, targetSeconds: target)
    }

    @Test("Five seconds to get into place, then the ring fills by the clock and not in steps")
    func phases() {
        let clock = Self.clock()
        #expect(clock.phase(at: Self.six) == .gettingReady(5))
        #expect(clock.phase(at: Self.six + 2) == .gettingReady(3))
        #expect(clock.phase(at: Self.six + 5) == .holding(elapsed: 0, left: 45, fill: 0))
        #expect(clock.phase(at: Self.six + 22) == .holding(elapsed: 17, left: 28, fill: 17.0 / 45))
        #expect(clock.phase(at: Self.six + 22.5) == .holding(elapsed: 17, left: 28, fill: 17.5 / 45))
        #expect(clock.phase(at: Self.six + 50) == .done)
    }

    @Test("Fifteen more, as often as asked up to an hour, and none once it has ended")
    func longer() {
        var clock = Self.clock()
        clock.holdLonger(now: Self.six + 40)
        #expect(clock.targetSeconds == 60 && clock.endsAt == Self.six + 65)
        clock.holdLonger(now: Self.six + 65)
        #expect(clock.targetSeconds == 60)
        for _ in 0..<400 { clock.holdLonger(now: Self.six + 41) }
        #expect(clock.targetSeconds == 3_600)
    }

    @Test("The mark is where last time ended, and there is none past the end of this one")
    func mark() {
        #expect(HoldClock.mark(last: 40, targetSeconds: 45) == 40.0 / 45)
        #expect(HoldClock.mark(last: 45, targetSeconds: 45) == 1)
        #expect(HoldClock.mark(last: 60, targetSeconds: 45) == nil)
        #expect(HoldClock.mark(last: 60, targetSeconds: 60) == 1)
        #expect(HoldClock.mark(last: nil, targetSeconds: 45) == nil)
    }

    @Test("It is as long as the routine says, else last time, else the set it was copied from, else half a minute")
    func target() {
        func hold(_ seconds: Double?) -> LoggedSet { LoggedSet(kind: "normal", durationSeconds: seconds) }
        func row(_ target: LoggedSet?, _ set: Double? = nil) -> LiveWorkout.SetRow { .init(id: UUID(), target: target, set: hold(set)) }
        #expect(HoldClock.target(row(hold(45), 45), last: hold(50)) == 45)
        #expect(HoldClock.target(row(hold(nil)), last: hold(50)) == 50)
        #expect(HoldClock.target(row(nil, 20), last: nil) == 20)
        #expect(HoldClock.target(row(nil), last: nil) == 30)
    }

    // MARK: - In the workout

    /// Planks, 90 s of rest after each, with a press before and after them.
    private static func workout() -> LiveWorkout {
        TrainSample.workout([.init("press", sets: 1, rest: 60), .init("plank", sets: 2, rest: 90, kind: .timed), .init("row", sets: 1)])
    }

    private static func holding(_ workout: LiveWorkout = HoldClockTests.workout()) -> LiveWorkout {
        var workout = workout
        workout.bringForward(workout.blocks[1].id)
        workout.startHold(targetSeconds: 45, at: six)
        return workout
    }

    @Test("Noticed late, it is logged once, as of the moment it ended, and rest begins there")
    func settles() {
        var workout = Self.holding()
        workout.settleHold(now: Self.six + 49)
        #expect(workout.hold != nil && !workout.hasLoggedSets)
        workout.settleHold(now: Self.six + 300)
        workout.settleHold(now: Self.six + 301)
        let rows = workout.blocks[1].rows
        #expect(rows.map(\.set.durationSeconds) == [45, nil] && rows.map(\.loggedAt) == [Self.six + 50, nil])
        #expect(workout.rest?.endsAt == Self.six + 140 && workout.hold == nil)
    }

    @Test("Stop logs the whole seconds held, and nothing before the first of them", arguments: [
        (3, nil), (5.9, nil), (22.8, 17), (80, 45),
    ] as [(Double, Double?)])
    func stops(after seconds: Double, logs held: Double?) {
        var workout = Self.holding()
        workout.stopHold(now: Self.six + seconds)
        #expect(workout.blocks[1].rows[0].set.durationSeconds == held && workout.hold == nil)
        #expect((workout.rest != nil) == (held != nil))
    }

    /// Nothing else the player does may leave a ring running over it, or log a
    /// set for them.
    @Test("Whatever else is done to the workout ends the hold, and logs nothing", arguments: ["undo", "remove", "kind", "other", "finish"])
    func ends(by way: String) throws {
        var workout = Self.workout()
        try workout.log(.repetitions(8), at: Self.six - 60)
        workout = Self.holding(workout)
        let hold = try #require(workout.hold?.row)
        switch way {
        case "undo": workout.undoLast(in: workout.blocks[0].id)
        case "remove": workout.removeSet(hold)
        case "kind": workout.setKind("failure", hold)
        case "other": workout.bringForward(workout.blocks[2].id)
        default: workout.finishedAt = Self.six + 10
        }
        #expect(workout.hold == nil)
        workout.settleHold(now: Self.six + 300)
        #expect(workout.blocks[1].loggedCount == 0)
    }

    @Test("Started from the road it ends the rest and brings its exercise forward, and a second press of Stop starts nothing")
    func starts() throws {
        var workout = Self.workout()
        try workout.log(.repetitions(8), at: Self.six)
        #expect(workout.rest != nil && workout.next == workout.blocks[1].id)
        workout.startHold(targetSeconds: 45, at: Self.six + 0.4)
        #expect(workout.hold == nil)
        workout.startHold(targetSeconds: 45, at: Self.six + 20)
        #expect(workout.hold != nil && workout.rest == nil && workout.inHand == workout.blocks[1].id)
        // A lift with weights has no clock.
        var lift = Self.workout()
        lift.startHold(targetSeconds: 45, at: Self.six)
        #expect(lift.hold == nil)
    }

    @Test("A draft kept before there were holds still opens")
    func olderDraft() throws {
        var kept = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(Self.holding())) as? [String: Any])
        let hold = kept.removeValue(forKey: "hold")
        #expect(hold != nil)
        #expect(try JSONDecoder().decode(LiveWorkout.self, from: JSONSerialization.data(withJSONObject: kept)).hold == nil)
    }
}
