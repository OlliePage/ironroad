import Foundation
import Testing
import HevyKit

@testable import IronroadQA

/// `CaptureValidation` checks the two properties `send`'s replay depends on
/// against whatever `HevyClient.workout(id:)` actually returned, before
/// `ironroad-qa capture` writes it as a fixture. Pure data-in/data-out — no
/// network, no filesystem — so it is exercised here with synthetic
/// `HevyWorkout` values rather than only by a live capture run against the
/// owner's own Hevy account (Task 21's report explains why no automated test
/// can call the real API).
@Suite("Capture validation")
struct CaptureValidationTests {

    private static let replayableWorkout = HevyWorkout(
        id: "w-123",
        title: "Push Day",
        startTime: "2026-01-01T00:00:00Z",
        endTime: "2026-01-01T01:05:00Z",
        exercises: [HevyExercise(title: "Bench Press", sets: [HevySet(type: .normal, weightKg: 100, reps: 5)])]
    )

    @Test("A matching id and a replayable duration succeed, returning that duration")
    func matchingIDAndReplayableDurationSucceeds() throws {
        let duration = try CaptureValidation.validate(Self.replayableWorkout, requested: "w-123")
        #expect(duration == 65 * 60)
        // Cross-checked against the type this validation itself calls, so a
        // future change desynchronising the two would fail this assertion,
        // not just look right.
        #expect(try duration == FixtureReplay.duration(of: Self.replayableWorkout))
    }

    @Test("A workout carrying a different id than requested is refused")
    func mismatchedIDRefused() {
        let workout = HevyWorkout(id: "w-999", startTime: "2026-01-01T00:00:00Z", endTime: "2026-01-01T01:00:00Z")
        #expect(throws: CapturedWorkoutError.idMismatch(requested: "w-123", received: "w-999")) {
            try CaptureValidation.validate(workout, requested: "w-123")
        }
    }

    @Test("A workout carrying no id at all is refused, naming the absence rather than a bogus id")
    func noIDRefused() {
        let workout = HevyWorkout(id: nil, startTime: "2026-01-01T00:00:00Z", endTime: "2026-01-01T01:00:00Z")
        #expect(throws: CapturedWorkoutError.idMismatch(requested: "w-123", received: nil)) {
            try CaptureValidation.validate(workout, requested: "w-123")
        }
    }

    @Test("Unparseable timestamps are refused via FixtureReplay's own error, not swallowed")
    func unparseableTimestampsRefused() {
        let workout = HevyWorkout(id: "w-123", startTime: "not-a-date", endTime: "also-not-a-date")
        #expect(throws: CapturedWorkoutError.notReplayable(.unparseableTimestamps(id: "w-123"))) {
            try CaptureValidation.validate(workout, requested: "w-123")
        }
    }

    @Test("A non-positive duration is refused via FixtureReplay's own error")
    func nonPositiveDurationRefused() {
        let workout = HevyWorkout(id: "w-123", startTime: "2026-01-01T01:00:00Z", endTime: "2026-01-01T01:00:00Z")
        #expect(throws: CapturedWorkoutError.notReplayable(.nonPositiveDuration(id: "w-123"))) {
            try CaptureValidation.validate(workout, requested: "w-123")
        }
    }

    @Test("The id check runs before the duration check, so a mismatched id with a broken duration reports the id")
    func idCheckedBeforeDuration() {
        // Both faults are present; only .idMismatch must surface, proving
        // the guard order rather than merely that each fault is individually
        // reachable.
        let workout = HevyWorkout(id: "w-999", startTime: "not-a-date", endTime: "also-not-a-date")
        #expect(throws: CapturedWorkoutError.idMismatch(requested: "w-123", received: "w-999")) {
            try CaptureValidation.validate(workout, requested: "w-123")
        }
    }

    @Test("The id-mismatch description names both the requested and received ids")
    func idMismatchDescriptionNamesBoth() {
        let error = CapturedWorkoutError.idMismatch(requested: "w-123", received: "w-999")
        #expect(error.description.contains("w-123"))
        #expect(error.description.contains("w-999"))
    }

    @Test("The id-mismatch description names the absence, for a workout with no id at all")
    func idMismatchDescriptionNamesAbsence() {
        let error = CapturedWorkoutError.idMismatch(requested: "w-123", received: nil)
        #expect(error.description.contains("no id"))
    }

    @Test("The not-replayable description forwards FixtureReplay.ReplayError's own text verbatim")
    func notReplayableDescriptionForwardsUnderlyingText() {
        let underlying = FixtureReplay.ReplayError.nonPositiveDuration(id: "w-123")
        let error = CapturedWorkoutError.notReplayable(underlying)
        #expect(error.description == underlying.description)
    }
}
