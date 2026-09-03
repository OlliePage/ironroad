import Foundation
import Testing

@testable import IronroadQA

/// `SendPlan` is `ironroad-qa send`'s own pure planning logic: the order
/// replays fire in, and the one precondition that must hold before any of
/// them touch the network (`--every` must not be shorter than any named
/// fixture's own captured duration). Both are exercised directly here,
/// rather than only by manually running the untested-by-design `ironroad-qa`
/// executable — the precedent `QAClockCommandOutcome` and
/// `CaptureOutcomeMessage` already set for this module's other command
/// bodies (Task 20 review, Important 5; carried into Task 22 by its own
/// brief: "any replay-planning logic here … is exactly that shape").
@Suite("Send plan")
struct SendPlanTests {

    // MARK: - schedule

    @Test("A single name repeated three times schedules that name three times")
    func singleNameRepeated() {
        #expect(SendPlan.schedule(names: ["smoke"], repeatCount: 3) == ["smoke", "smoke", "smoke"])
    }

    @Test("Several names cycle in the order given")
    func severalNamesCycle() {
        #expect(
            SendPlan.schedule(names: ["a", "b"], repeatCount: 5) == ["a", "b", "a", "b", "a"]
        )
    }

    @Test("A repeat count exactly matching the name count schedules each name once")
    func repeatCountMatchesNameCount() {
        #expect(SendPlan.schedule(names: ["a", "b", "c"], repeatCount: 3) == ["a", "b", "c"])
    }

    @Test("repeatCount 1 schedules exactly the first name")
    func repeatCountOne() {
        #expect(SendPlan.schedule(names: ["a", "b"], repeatCount: 1) == ["a"])
    }

    @Test("A non-positive repeat count schedules nothing, rather than trapping or looping forever")
    func nonPositiveRepeatCountSchedulesNothing() {
        // `QACommandLine` itself never produces `repeatCount <= 0` — `--repeat`
        // is validated `> 0` before a `.send` command is ever built — but this
        // function takes no `QACommand` and has no way to enforce that
        // precondition on its own callers, so it is kept total rather than
        // partial: a defensive result, not a live path.
        #expect(SendPlan.schedule(names: ["a"], repeatCount: 0) == [])
        #expect(SendPlan.schedule(names: ["a"], repeatCount: -1) == [])
    }

    @Test("An empty name list schedules nothing, rather than dividing by zero")
    func emptyNamesSchedulesNothing() {
        #expect(SendPlan.schedule(names: [], repeatCount: 5) == [])
    }

    // MARK: - validateInterval

    @Test("An interval strictly longer than every fixture's duration validates")
    func longerIntervalValidates() throws {
        try SendPlan.validateInterval(
            every: QADuration(seconds: 7_200),
            durations: [(name: "smoke", seconds: 3_900)]
        )
    }

    @Test("An interval exactly equal to a fixture's duration validates — sessions may touch end to end")
    func exactlyEqualIntervalValidates() throws {
        try SendPlan.validateInterval(
            every: QADuration(seconds: 3_900),
            durations: [(name: "smoke", seconds: 3_900)]
        )
    }

    @Test("An interval shorter than a fixture's duration is refused, naming the fixture and both durations")
    func shorterIntervalRefused() {
        let every = QADuration(seconds: 1_800)
        #expect(throws: SendPlan.PlanError.intervalTooShort(every: every, name: "smoke", fixtureSeconds: 3_900)) {
            try SendPlan.validateInterval(every: every, durations: [(name: "smoke", seconds: 3_900)])
        }
    }

    @Test("The exact pinned wording for the interval-too-short message")
    func intervalTooShortMessageExactText() {
        let error = SendPlan.PlanError.intervalTooShort(
            every: QADuration(seconds: 1_800), name: "smoke", fixtureSeconds: 3_900
        )
        #expect(
            "\(error)" == "--every 30m is shorter than smoke, which lasts 65m; two sessions cannot overlap"
        )
    }

    @Test("The first offending fixture in the given order is reported, not the first in the list overall")
    func firstOffendingFixtureInOrder() {
        let every = QADuration(seconds: 3_900)
        // "short" (3_900) fits exactly; "shorter" (7_200) does not.
        // "shortest" would also fail, but must never be the one reported.
        #expect(
            throws: SendPlan.PlanError.intervalTooShort(every: every, name: "shorter", fixtureSeconds: 7_200)
        ) {
            try SendPlan.validateInterval(
                every: every,
                durations: [
                    (name: "short", seconds: 3_900),
                    (name: "shorter", seconds: 7_200),
                    (name: "shortest", seconds: 10_800)
                ]
            )
        }
    }

    @Test("No fixtures at all trivially validates")
    func noFixturesValidates() throws {
        try SendPlan.validateInterval(every: QADuration(seconds: 60), durations: [])
    }
}
