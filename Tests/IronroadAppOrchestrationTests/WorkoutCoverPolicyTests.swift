import IronroadAppOrchestration
import Testing

struct WorkoutCoverPolicyTests {
    @Test("Nothing comes up over a workout, and beside the rail its keys still work",
          arguments: WorkoutInterruption.allCases)
    func inFront(what: WorkoutInterruption) {
        #expect(!WorkoutCoverPolicy.allows(what, workoutInFront: true, railShows: false))
        #expect(WorkoutCoverPolicy.allows(what, workoutInFront: true, railShows: true) == (what == .tabKeys))
    }

    @Test("A shrunk workout, or none, holds nothing back", arguments: WorkoutInterruption.allCases, [true, false])
    func behind(what: WorkoutInterruption, railShows: Bool) {
        #expect(WorkoutCoverPolicy.allows(what, workoutInFront: false, railShows: railShows))
    }
}
