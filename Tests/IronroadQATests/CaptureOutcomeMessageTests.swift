import Foundation
import Testing
import HevyKit

@testable import IronroadQA

/// Pins the exact text `ironroad-qa capture` and `ironroad-qa capture
/// templates` print on success. Pure data-in/text-out, unit-tested here
/// rather than proven only by a live run of the untested-by-design
/// `ironroad-qa` executable — the same rationale `QAClockCommandOutcomeTests`
/// already states for the clock commands' own success/failure text.
@Suite("Capture outcome message")
struct CaptureOutcomeMessageTests {

    private static let path = URL(fileURLWithPath: "/tmp/qa/fixtures/heavy-legs.json")

    private static func workout(
        title: String? = "Push Day",
        exerciseCount: Int = 2,
        setsPerExercise: Int = 1
    ) -> HevyWorkout {
        HevyWorkout(
            id: "w-123",
            title: title,
            startTime: "2026-01-01T00:00:00Z",
            endTime: "2026-01-01T01:05:25Z",
            exercises: (0..<exerciseCount).map { index in
                HevyExercise(
                    title: "Exercise \(index)",
                    sets: (0..<setsPerExercise).map { _ in HevySet(type: .normal, weightKg: 100, reps: 5) }
                )
            }
        )
    }

    @Test("The workout success message names the path, the title, the duration and the exercise count")
    func workoutCapturedMessageExactText() {
        let message = CaptureOutcomeMessage.workoutCaptured(
            path: Self.path,
            workout: Self.workout(),
            duration: 3_925
        )
        #expect(
            message
                == "Captured \"Push Day\" (1h5m25s) with 2 exercises to /tmp/qa/fixtures/heavy-legs.json."
        )
    }

    @Test("An untitled workout uses the configured placeholder rather than a blank or 'nil'")
    func untitledWorkoutUsesPlaceholder() {
        let message = CaptureOutcomeMessage.workoutCaptured(
            path: Self.path,
            workout: Self.workout(title: nil),
            duration: 60
        )
        #expect(message.contains("<untitled>"))
        #expect(!message.contains("nil"))
    }

    @Test("A single exercise is worded in the singular")
    func singleExerciseSingular() {
        let message = CaptureOutcomeMessage.workoutCaptured(
            path: Self.path,
            workout: Self.workout(exerciseCount: 1),
            duration: 60
        )
        #expect(message.contains("1 exercise "))
        #expect(!message.contains("1 exercises"))
    }

    @Test("A workout with no exercises at all reports zero, not a crash or a nil")
    func noExercisesReportsZero() {
        let workout = HevyWorkout(
            id: "w-123",
            title: "Rest Day",
            startTime: "2026-01-01T00:00:00Z",
            endTime: "2026-01-01T00:10:00Z",
            exercises: nil
        )
        let message = CaptureOutcomeMessage.workoutCaptured(path: Self.path, workout: workout, duration: 600)
        #expect(message.contains("0 exercises"))
    }

    @Test(
        "Duration renders as HhMmSs, omitting a leading zero-valued hour or minute",
        arguments: [
            (3_925.0, "1h5m25s"),
            (300.0, "5m0s"),
            (45.0, "45s"),
            (3_600.0, "1h0m0s"),
            (0.0, "0s")
        ]
    )
    func durationFormatting(seconds: TimeInterval, expected: String) {
        let message = CaptureOutcomeMessage.workoutCaptured(path: Self.path, workout: Self.workout(), duration: seconds)
        #expect(message.contains("(\(expected))"))
    }

    @Test("A fractional duration is rounded to the nearest whole second")
    func fractionalDurationRounded() {
        let message = CaptureOutcomeMessage.workoutCaptured(path: Self.path, workout: Self.workout(), duration: 45.6)
        #expect(message.contains("(46s)"))
    }

    @Test("A non-finite duration falls back to a plain rendering rather than trapping")
    func nonFiniteDurationDoesNotTrap() {
        let message = CaptureOutcomeMessage.workoutCaptured(
            path: Self.path,
            workout: Self.workout(),
            duration: .infinity
        )
        #expect(message.contains("(infs)"))
    }

    @Test("The message is byte-identical regardless of what the exercises' sets contain")
    func messageIgnoresSetContents() {
        // Same title, same duration, same exercise COUNT — but wildly
        // different set counts and weights underneath. If a future edit
        // started reading total sets or any set field into this message,
        // these two calls would stop matching and this test would fail;
        // today, with the message reading only title/exercises.count, they
        // are identical.
        let sparse = CaptureOutcomeMessage.workoutCaptured(
            path: Self.path,
            workout: Self.workout(exerciseCount: 2, setsPerExercise: 1),
            duration: 3_925
        )
        let heavy = CaptureOutcomeMessage.workoutCaptured(
            path: Self.path,
            workout: Self.workout(exerciseCount: 2, setsPerExercise: 12),
            duration: 3_925
        )
        #expect(sparse == heavy)
    }

    @Test("The message never mentions sets")
    func messageNeverMentionsSets() {
        let message = CaptureOutcomeMessage.workoutCaptured(
            path: Self.path,
            workout: Self.workout(setsPerExercise: 5),
            duration: 3_925
        )
        #expect(!message.lowercased().contains("set"))
    }

    @Test("The templates success message names the count and the path, pluralised correctly")
    func templatesCapturedMessage() {
        #expect(
            CaptureOutcomeMessage.templatesCaptured(path: Self.path, count: 0)
                == "Captured 0 exercise templates to /tmp/qa/fixtures/heavy-legs.json."
        )
        #expect(
            CaptureOutcomeMessage.templatesCaptured(path: Self.path, count: 1)
                == "Captured 1 exercise template to /tmp/qa/fixtures/heavy-legs.json."
        )
        #expect(
            CaptureOutcomeMessage.templatesCaptured(path: Self.path, count: 412)
                == "Captured 412 exercise templates to /tmp/qa/fixtures/heavy-legs.json."
        )
    }

    @Test("The untitled placeholder is configurable")
    func untitledPlaceholderConfigurable() {
        let constants = CaptureOutcomeMessage.Constants(untitledWorkoutPlaceholder: "(no title)")
        let message = CaptureOutcomeMessage.workoutCaptured(
            path: Self.path,
            workout: Self.workout(title: nil),
            duration: 60,
            constants: constants
        )
        #expect(message.contains("(no title)"))
    }
}
