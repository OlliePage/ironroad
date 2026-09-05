import Foundation
import HevyKit

/// Why `CaptureFixtureName.validate(_:)` refused a `capture --as <name>`
/// value.
public enum CaptureFixtureNameError: Error, Equatable, CustomStringConvertible {
    /// `name` is empty, or contains a character outside
    /// `CaptureFixtureName.Constants.allowedCharacters`.
    case invalidCharacters(String)

    public var description: String {
        switch self {
        case .invalidCharacters(let name):
            return "'\(name)' is not a valid fixture name: use only letters, digits, '.', '_' and '-'."
        }
    }
}

/// The character policy `ironroad-qa capture --as <name>` enforces on a
/// fixture name, before that name is used for anything else — before
/// `FixtureCodec.fixtureURL(named:in:)` even runs, and before a `HevyClient`
/// is constructed at all (Task 21 brief: "the name is validated before a
/// `HevyClient` is constructed, so nothing is sent to Hevy for an invalid
/// request").
///
/// `capture` is the only command that **mints** a new fixture file — every
/// other command only ever reads a name back — so this narrower policy
/// belongs to `capture` alone, not to `FixtureCodec.fixtureURL(named:in:)`
/// itself: that function is also `FixtureStash`'s own path-safety guard for
/// Hevy-assigned workout IDs (`FixtureStash.validated(workoutID:)`), which
/// legitimately admits characters this policy would refuse (spaces in a
/// human-typed ID reaching `POST /dev/hevy/workouts`, for one). Tightening
/// `fixtureURL` itself to this character set would silently narrow what a
/// stashed workout ID may contain too — a change no part of this task asks
/// for and that would reach every other caller of that function, not just
/// `capture`.
///
/// `FixtureCodec.fixtureURL(named:in:)` still separately, and additionally,
/// rejects a blank name or one colliding with `exercise-templates` for every
/// caller, including `capture`. This type adds a stricter, capture-only rule
/// on top of that shared one; it does not replace or duplicate it — a name
/// built entirely from allowed characters can still be refused afterwards by
/// `fixtureURL` (`"exercise-templates"` is a legal identifier under this
/// policy and is exactly the case `fixtureURL`'s own reserved-name guard
/// exists to catch).
public enum CaptureFixtureName {

    /// So a future caller can retune the allowed character set without
    /// editing `validate(_:constants:)` itself.
    public struct Constants: Sendable, Equatable {
        /// Exactly the brief's `^[A-Za-z0-9._-]+$` character class, spelled
        /// as a plain `String` of admissible characters rather than a
        /// compiled regular expression: this is a fixed set-membership
        /// test, and `NSRegularExpression` would be a heavier dependency
        /// for the identical answer.
        public var allowedCharacters: String

        public init(
            allowedCharacters: String =
                "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._-"
        ) {
            self.allowedCharacters = allowedCharacters
        }

        public static let `default` = Constants()
    }

    /// Throws `.invalidCharacters` unless `name` is non-empty and every
    /// character it contains is one of `constants.allowedCharacters`.
    ///
    /// A name built entirely from disallowed characters — a bare `"/"`, the
    /// carried `capture w1 --as /` case (`QACommandLine`'s own `--as` guard
    /// only rejects a value that is blank *as typed*; `"/"` is not) — is
    /// rejected here, with a message naming the actual problem, before
    /// `FixtureCodec.fixtureURL(named:in:)` ever runs. `fixtureURL` would
    /// eventually catch it too (its own `.blankFixtureName`, once `"/"` is
    /// reduced to its last path component), but only after this cheaper,
    /// more specific check has already run and failed.
    public static func validate(_ name: String, constants: Constants = .default) throws {
        let allowed = CharacterSet(charactersIn: constants.allowedCharacters)
        guard !name.isEmpty, name.unicodeScalars.allSatisfy(allowed.contains) else {
            throw CaptureFixtureNameError.invalidCharacters(name)
        }
    }
}

/// Why a workout `HevyClient.workout(id:)` returned could not be captured as
/// a fixture.
public enum CapturedWorkoutError: Error, Equatable, CustomStringConvertible {
    /// Hevy answered a request for `requested` with a workout carrying a
    /// different `id`, or none at all. `HevyClient.workout(id:)` already
    /// throws `HevyError.workoutNotFound` for an outright 404 — this case is
    /// reached only for a 200 whose body names a different workout or omits
    /// `id` altogether.
    case idMismatch(requested: String, received: String?)
    /// `FixtureReplay.duration(of:)` could not compute a positive duration
    /// to preserve on replay; `underlying` is that failure's own reason,
    /// forwarded rather than restated so the two can never disagree.
    case notReplayable(FixtureReplay.ReplayError)

    public var description: String {
        switch self {
        case let .idMismatch(requested, received):
            let receivedText = received.map { "workout \($0)" } ?? "a workout carrying no id at all"
            return "Hevy answered the request for workout \(requested) with \(receivedText), "
                + "not \(requested) itself. Refusing to capture a mismatched workout."
        case .notReplayable(let underlying):
            return "\(underlying)"
        }
    }
}

/// The two properties `send`'s replay depends on, both checked before
/// `ironroad-qa capture` writes a workout fixture — so a fixture the scorer
/// or `send` would refuse is refused once, here, with its reason, rather
/// than silently written and refused again on every later replay (Task 21
/// brief).
///
/// Neither property is `FixtureCodec`'s job: that type only knows whether
/// JSON decodes as *a* workout at all (`FixtureCodecError.notAWorkout`), not
/// whether the specific workout decoded is the one that was actually
/// requested, or one `FixtureReplay` could ever replay.
public enum CaptureValidation {

    /// Throws `.idMismatch` unless `workout.id == requested`, and
    /// `.notReplayable` unless `FixtureReplay.duration(of:)` succeeds on
    /// `workout`. Returns that duration on success, so a caller that also
    /// needs it for a success message never computes it a second time.
    @discardableResult
    public static func validate(_ workout: HevyWorkout, requested: String) throws -> TimeInterval {
        guard workout.id == requested else {
            throw CapturedWorkoutError.idMismatch(requested: requested, received: workout.id)
        }
        do {
            return try FixtureReplay.duration(of: workout)
        } catch let error as FixtureReplay.ReplayError {
            throw CapturedWorkoutError.notReplayable(error)
        }
    }
}
