import Foundation
import HevyKit

/// Turns one captured workout into any number of distinct replays, so a
/// training year can be simulated in seconds rather than lived through.
///
/// Ingest is idempotent on workout ID: the ledger claims a row per ID, and a
/// second delivery for an ID it has already claimed is deliberately
/// suppressed. Left to send the same fixture repeatedly, a QA run would
/// score the workout once and silently no-op every time after — a speedrun
/// that looks like it worked and moved nothing. `FixtureReplay` exists so
/// each replay instead mints a fresh ID and rewrites `start_time`/
/// `end_time`, so the ingest ledger genuinely sees a new session every time.
public enum FixtureReplay {

    /// Why a captured workout could not be replayed.
    public enum ReplayError: Error, Equatable, CustomStringConvertible {
        /// `start_time` or `end_time` (or both) failed to parse. Reached
        /// only through `HevyWorkout`'s `startDate`/`endDate`, since the
        /// parser behind them, `HevyTimestamp`, is internal to `HevyKit`.
        case unparseableTimestamps(id: String?)
        /// Both timestamps parsed, but `end_time` is not strictly after
        /// `start_time`, so the workout has no positive duration to
        /// preserve on replay.
        case nonPositiveDuration(id: String?)

        public var description: String {
            switch self {
            case let .unparseableTimestamps(id):
                return "workout \(id ?? "<no id>") has a start_time or end_time that does not "
                    + "parse, so it has no duration to preserve on replay"
            case let .nonPositiveDuration(id):
                return "workout \(id ?? "<no id>") has an end_time that is not after its "
                    + "start_time, so it has no positive duration to preserve on replay"
            }
        }
    }

    /// `end_time - start_time`, in seconds. Throws `.unparseableTimestamps`
    /// when either timestamp fails to parse, and `.nonPositiveDuration`
    /// when both parse but the result is not a positive number of seconds.
    public static func duration(of workout: HevyWorkout) throws -> TimeInterval {
        guard let start = workout.startDate, let end = workout.endDate else {
            throw ReplayError.unparseableTimestamps(id: workout.id)
        }
        let seconds = end.timeIntervalSince(start)
        guard seconds > 0 else {
            throw ReplayError.nonPositiveDuration(id: workout.id)
        }
        return seconds
    }

    /// A lower-case UUID, the form Hevy uses for workout IDs. Random rather
    /// than derived from the source fixture, so replaying the same fixture
    /// any number of times mints that many distinct IDs and the ingest
    /// ledger sees that many new sessions, instead of suppressing every
    /// replay after the first as a duplicate of the one before it.
    public static func mintID() -> String {
        UUID().uuidString.lowercased()
    }

    /// `date` in the plain ISO 8601 form Hevy emits for its own timestamps —
    /// `yyyy-MM-dd'T'HH:mm:ss'Z'`, UTC, no fractional seconds. This is
    /// exactly the form `HevyTimestamp.parse`'s second attempt reads (its
    /// first attempt only matches a fractional-seconds form), so a
    /// rewritten timestamp round-trips through `HevyWorkout.startDate`/
    /// `endDate` unchanged.
    public static func timestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    /// A copy of `workout` that ends at `end`, starts `duration(of:
    /// workout)` seconds earlier, and carries `id` as its identifier. Every
    /// other field — `title`, `description`, `routineID`, `createdAt`,
    /// `updatedAt` and `exercises` — is `workout`'s own captured value,
    /// forwarded untouched.
    ///
    /// Built through `HevyWorkout`'s memberwise initialiser rather than a
    /// copy-and-mutate helper, so that if a field is ever added to
    /// `HevyWorkout`, this file stops compiling instead of silently
    /// forwarding a stale, uninitialised value for it.
    ///
    /// Throws whatever `duration(of:)` throws when `workout`'s captured
    /// timestamps cannot supply a positive duration to preserve.
    public static func rewrite(_ workout: HevyWorkout, endingAt end: Date, id: String) throws -> HevyWorkout {
        let capturedDuration = try duration(of: workout)
        let start = end.addingTimeInterval(-capturedDuration)
        return HevyWorkout(
            id: id,
            title: workout.title,
            routineID: workout.routineID,
            description: workout.description,
            startTime: timestamp(start),
            endTime: timestamp(end),
            updatedAt: workout.updatedAt,
            createdAt: workout.createdAt,
            exercises: workout.exercises
        )
    }
}
