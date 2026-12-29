import Testing
@testable import IronroadCore

@Suite("Lift milestones")
struct LiftMilestonesTests {
    @Test("Sessions: 100, 500, then every 1,000")
    func sessionThresholds() {
        #expect(LiftMilestones.crossed(.sessions, from: 0, to: 3_000) == [100, 500, 1_000, 2_000, 3_000])
        #expect(LiftMilestones.crossed(.sessions, from: 99, to: 100) == [100])
        #expect(LiftMilestones.crossed(.sessions, from: 100, to: 101) == [])
        #expect(LiftMilestones.crossed(.sessions, from: 999, to: 1_000) == [1_000])
        #expect(LiftMilestones.crossed(.sessions, from: 1_000, to: 1_999) == [])
    }

    @Test("Repetitions: 1,000, then every 10,000")
    func repetitionThresholds() {
        #expect(LiftMilestones.crossed(.repetitions, from: 0, to: 30_000) == [1_000, 10_000, 20_000, 30_000])
        #expect(LiftMilestones.crossed(.repetitions, from: 19_990, to: 20_036) == [20_000])
        #expect(LiftMilestones.crossed(.repetitions, from: 1_000, to: 9_999) == [])
    }

    @Test("A single workout can cross more than one threshold, and never backwards")
    func edgeCases() {
        #expect(LiftMilestones.crossed(.repetitions, from: 900, to: 10_100) == [1_000, 10_000])
        #expect(LiftMilestones.crossed(.sessions, from: 600, to: 400) == [])
    }

    @Test("Next threshold")
    func next() {
        #expect(LiftMilestones.next(.sessions, after: 0) == 100)
        #expect(LiftMilestones.next(.sessions, after: 100) == 500)
        #expect(LiftMilestones.next(.sessions, after: 512) == 1_000)
        #expect(LiftMilestones.next(.sessions, after: 1_000) == 2_000)
        #expect(LiftMilestones.next(.repetitions, after: 20_036) == 30_000)
        #expect(LiftMilestones.next(.repetitions, after: 999) == 1_000)
    }
}
