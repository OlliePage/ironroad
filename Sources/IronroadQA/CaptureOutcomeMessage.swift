import Foundation
import HevyKit

/// The exact text `ironroad-qa capture` and `ironroad-qa capture templates`
/// print on success — pure data-in/text-out, so it is unit-tested here
/// rather than proven only by running the (untested-by-design) `ironroad-qa`
/// executable. Following the lesson Task 20's review established
/// (`QAClockCommandOutcome`'s own documentation): "the CLI is a driver, not
/// a thing under test" is about not testing process spawning and HTTP
/// transport, not licence to leave pure string logic untested — two real
/// defects in an equivalent, untested mapping reached a live server
/// undetected for exactly that reason.
public enum CaptureOutcomeMessage {

    /// So a caller can retune the untitled placeholder without editing the
    /// composition functions below. Deliberately does NOT also expose
    /// `formattedDuration`'s unit sizes (a minute is 60 seconds; an hour is
    /// 3,600) as settable fields here — an earlier draft did, and the
    /// justification was "so a caller can retune the duration's rendering,"
    /// a need that does not exist: nothing in this package ever constructs
    /// a non-default `Constants` for that purpose, and a settable
    /// `secondsPerMinute` admits `0`, which would make `formattedDuration`'s
    /// `%`/`/` a division by zero (Task 21 review, fix round 1). Those two
    /// are definitions, not policy, so they are named `private static let`s
    /// beside `formattedDuration` instead — the "never inlined" rule without
    /// the unwarranted seam.
    public struct Constants: Sendable, Equatable {
        public var untitledWorkoutPlaceholder: String

        public init(untitledWorkoutPlaceholder: String = "<untitled>") {
            self.untitledWorkoutPlaceholder = untitledWorkoutPlaceholder
        }

        public static let `default` = Constants()
    }

    /// Prints the path, the title, the duration and the number of exercises
    /// — deliberately never the sets (Task 21 brief). Reads only
    /// `workout.title` and `workout.exercises?.count`; it never touches
    /// `HevyExercise.sets` at all, so no set-level detail (weight, reps, a
    /// per-exercise set count) can leak into this message, today or after a
    /// careless future edit — `CaptureOutcomeMessageTests` pins this by
    /// comparing two workouts that differ only in their sets and asserting
    /// the composed message is identical.
    public static func workoutCaptured(
        path: URL,
        workout: HevyWorkout,
        duration: TimeInterval,
        constants: Constants = .default
    ) -> String {
        let title = workout.title ?? constants.untitledWorkoutPlaceholder
        let exerciseCount = workout.exercises?.count ?? 0
        let exercisesWord = exerciseCount == 1 ? "exercise" : "exercises"
        return "Captured \"\(title)\" (\(formattedDuration(duration))) "
            + "with \(exerciseCount) \(exercisesWord) to \(path.path)."
    }

    /// The exercise-template library carries no title or duration of its
    /// own — just how many templates were fetched and where they landed.
    public static func templatesCaptured(path: URL, count: Int) -> String {
        let templatesWord = count == 1 ? "template" : "templates"
        return "Captured \(count) exercise \(templatesWord) to \(path.path)."
    }

    /// `duration`, rounded to the nearest whole second, as `HhMmSs` —
    /// `"1h5m25s"` for 3,925 seconds, `"5m0s"` for exactly 300, `"45s"` for
    /// 45 — omitting a leading zero-valued hour, and (once there is no hour)
    /// a leading zero-valued minute.
    ///
    /// Deliberately not `QADuration.description` (`"2d"`, `"90m"`): that
    /// type only ever renders an *exact* multiple of one unit and falls back
    /// to a raw `"\(seconds)s"` otherwise, and a captured workout's duration
    /// is essentially never an exact whole-minute multiple — that fallback
    /// would print something close to `"2843.0s"` on almost every real
    /// capture.
    ///
    /// Falls back to a plain `"\(duration)s"` for a non-finite,
    /// out-of-`Int`-range, or NEGATIVE `duration` rather than
    /// force-converting or printing a nonsensical negative breakdown — the
    /// first two the same non-trapping shape `QADuration.description`
    /// itself uses for the identical reason (`Int(exactly:)`, never a bare
    /// `Int(...)`, per that type's own documentation of the trap
    /// `Double(Int.max)` rounding *up* can otherwise cause). None of the
    /// three is reachable through `CaptureValidation` today —
    /// `FixtureReplay.duration(of:)` already guarantees a positive result
    /// before this is ever called, and it only ever returns the difference
    /// between two `ISO8601DateFormatter`-parseable calendar timestamps,
    /// which cannot exceed a few thousand years of seconds — but all three
    /// are kept non-trapping anyway rather than relying on those bounds
    /// holding forever.
    private static func formattedDuration(_ duration: TimeInterval) -> String {
        guard duration.isFinite, let totalSeconds = Int(exactly: duration.rounded()), totalSeconds >= 0 else {
            return "\(duration)s"
        }
        let hours = totalSeconds / secondsPerHour
        let minutes = (totalSeconds % secondsPerHour) / secondsPerMinute
        let seconds = totalSeconds % secondsPerMinute

        var text = ""
        if hours > 0 { text += "\(hours)h" }
        if hours > 0 || minutes > 0 { text += "\(minutes)m" }
        text += "\(seconds)s"
        return text
    }

    /// `formattedDuration`'s own two unit sizes — definitions, not policy;
    /// see `Constants`'s own documentation for why these are not settable
    /// fields there.
    private static let secondsPerMinute = 60
    private static let secondsPerHour = 3_600
}
