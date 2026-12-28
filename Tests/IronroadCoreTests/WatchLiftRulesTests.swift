import Foundation
import Testing
@testable import IronroadCore

@Suite("Lifting from the Watch: its rules")
struct WatchLiftRulesTests {
    @Test("The crown moves a weight by its step, smaller above and larger below")
    func weights() {
        let bar = CrownDrum.weights(from: 80, step: 2.5)
        #expect(bar.above == 77.5 && bar.below == 82.5)
        #expect(bar.turned(by: 3).value == 87.5 && bar.turned(by: -2).value == 75)
        let dumbbell = CrownDrum.weights(from: 28, step: 2)
        #expect(dumbbell.above == 26 && dumbbell.below == 30)
    }

    @Test("A weight between two steps goes to the one beside it")
    func betweenSteps() {
        let odd = CrownDrum.weights(from: 81.25, step: 2.5)
        #expect(odd.turned(by: 1).value == 82.5 && odd.turned(by: -1).value == 80)
        #expect(odd.turned(by: 2).value == 85 && odd.turned(by: 0).value == 81.25)
    }

    @Test("The drums stop at their ends")
    func ends() {
        #expect(CrownDrum.weights(from: 0, step: 2.5).above == nil)
        #expect(CrownDrum.weights(from: 1_000, step: 2.5).below == nil)
        #expect(CrownDrum.weights(from: 5, step: 2.5).turned(by: -9).value == 0)
        #expect(CrownDrum.repetitions(from: 1, hasWeight: true).above == nil)
        #expect(CrownDrum.repetitions(from: 29, hasWeight: true).turned(by: 5).value == 30)
        #expect(CrownDrum.repetitions(from: 99, hasWeight: false).turned(by: 5).value == 100)
        // One logged on the iPhone can be past the drum's own end, and opening it must not change it.
        #expect(CrownDrum.repetitions(from: 45, hasWeight: true).value == 45)
    }

    @Test("The wrist is tapped as the rest ends and up to five seconds after")
    func restTap() {
        let end = Date(timeIntervalSince1970: 1_798_394_640)
        #expect(RestTap.isDue(at: end, endsAt: end) && RestTap.isDue(at: end.addingTimeInterval(5), endsAt: end))
        #expect(!RestTap.isDue(at: end.addingTimeInterval(-1), endsAt: end) && !RestTap.isDue(at: end.addingTimeInterval(6), endsAt: end))
    }

    @Test("Only a routine that was not in the last list is new")
    func newRoutines() {
        #expect(RoutineListChange.new(before: nil, now: ["a"]).isEmpty)
        #expect(RoutineListChange.new(before: ["a"], now: ["b", "a"]) == ["b"])
        #expect(RoutineListChange.new(before: ["a", "b"], now: ["a"]).isEmpty)
    }
}
