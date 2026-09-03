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

    /// So a caller can retune the duration's rendering and the untitled
    /// placeholder without editing the composition functions below.
    public struct Constants: Sendable, Equatable {
        public var secondsPerMinute: Int
        public var secondsPerHour: Int
        public var untitledWorkoutPlaceholder: String

        public init(
            secondsPerMinute: Int = 60,
            secondsPerHour: Int = 3_600,
            untitledWorkoutPlaceholder: String = "<untitled>"
        ) {
            self.secondsPerMinute = secondsPerMinute
            self.secondsPerHour = secondsPerHour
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
        return "Captured \"\(title)\" (\(formattedDuration(duration, constants: constants))) "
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
    /// Falls back to a plain `"\(duration)s"` for a non-finite or
    /// out-of-`Int`-range `duration` rather than force-converting — the same
    /// non-trapping shape `QADuration.description` itself uses for the
    /// identical reason (`Int(exactly:)`, never a bare `Int(...)`, per that
    /// type's own documentation of the trap `Double(Int.max)` rounding *up*
    /// can otherwise cause). Not reachable through `CaptureValidation`
    /// today — `FixtureReplay.duration(of:)` only ever returns the
    /// difference between two `ISO8601DateFormatter`-parseable calendar
    /// timestamps, which cannot exceed a few thousand years of seconds — but
    /// kept non-trapping anyway rather than relying on that bound holding
    /// forever.
    private static func formattedDuration(_ duration: TimeInterval, constants: Constants) -> String {
        guard duration.isFinite, let totalSeconds = Int(exactly: duration.rounded()), totalSeconds >= 0 else {
            return "\(duration)s"
        }
        let hours = totalSeconds / constants.secondsPerHour
        let minutes = (totalSeconds % constants.secondsPerHour) / constants.secondsPerMinute
        let seconds = totalSeconds % constants.secondsPerMinute

        var text = ""
        if hours > 0 { text += "\(hours)h" }
        if hours > 0 || minutes > 0 { text += "\(minutes)m" }
        text += "\(seconds)s"
        return text
    }
}
