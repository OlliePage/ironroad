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

    /// The `ISO8601DateFormatter` options `timestamp(_:)` renders with — the
    /// identical option set `HevyTimestamp.parse`'s plain-form branch uses
    /// at `HevyModels.swift:426-428`, so a rewritten timestamp round-trips
    /// exactly. Named rather than exposed as configuration: a caller able to
    /// retune this could set `.withFractionalSeconds` and break the binding
    /// constraint that a replay stays in Hevy's own plain, parseable form —
    /// worse than the inlining this constant avoids.
    private static let timestampFormatOptions: ISO8601DateFormatter.Options = [.withInternetDateTime]

    /// `date` in the plain ISO 8601 form Hevy emits for its own timestamps —
    /// `yyyy-MM-dd'T'HH:mm:ss'Z'`, UTC, no fractional seconds. This is
    /// exactly the form `HevyTimestamp.parse`'s second attempt reads (its
    /// first attempt only matches a fractional-seconds form), so a
    /// rewritten timestamp round-trips through `HevyWorkout.startDate`/
    /// `endDate` unchanged.
    public static func timestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = timestampFormatOptions
        return formatter.string(from: date)
    }

    /// A copy of `workout` that ends at `end` — rounded to the nearest whole
    /// second — and starts that many whole seconds earlier, where "that
    /// many" is `duration(of: workout)` rounded to the nearest whole second
    /// and then floored at one second (see the rounding note in the body).
    /// `id` replaces the captured identifier; every other field — `title`,
    /// `description`, `routineID`, `createdAt`, `updatedAt` and `exercises`
    /// — is `workout`'s own captured value, forwarded untouched.
    ///
    /// Built through `HevyWorkout`'s memberwise initialiser, naming every
    /// field explicitly, rather than a copy-and-mutate helper — readable at
    /// the call site as exactly which fields are replaced and which are
    /// carried over. This does *not*, on its own, guard against a field
    /// added to `HevyWorkout` later: every parameter of `HevyWorkout.init`
    /// defaults to `nil` (`HevyModels.swift:42-52`), so a new field would
    /// leave this call compiling unchanged. Two tests in
    /// `FixtureReplayTests` bound that risk without eliminating it:
    /// `everyOtherFieldSurvivesAnActualJSONRoundTrip` proves every field its
    /// own fixture actually populates survives replay unchanged, and its
    /// `expectedHevyWorkoutJSONKeys` pin fails the moment that fixture's
    /// encoded key set changes at all. Neither can notice a field added to
    /// `HevyWorkout` and left unpopulated in that fixture — an absent
    /// optional encodes to nothing on both sides of the comparison, so the
    /// key sets would still match. Closing that residual gap requires
    /// whoever adds a field to also populate it in the test fixture;
    /// nothing here forces that on its own.
    ///
    /// Throws whatever `duration(of:)` throws when `workout`'s captured
    /// timestamps cannot supply a positive duration to preserve.
    public static func rewrite(_ workout: HevyWorkout, endingAt end: Date, id: String) throws -> HevyWorkout {
        let capturedDuration = try duration(of: workout)
        // Hevy's plain timestamp form carries no fractional seconds (see
        // `timestamp(_:)`), so both endpoints must be rounded before
        // formatting. Without this, a fractional `capturedDuration` — a
        // real captured shape; `FixtureCodecTests` already exercises
        // `09:00:00.500Z` to `11:15:30.250Z` as realistic, and
        // `HevyTimestamp.parse` accepts it by design — or a fractional
        // `end` (a plausible `Date()` from a live caller) would each lose
        // sub-second precision independently, on different sides of the
        // subtraction below, changing the replay's actual duration away
        // from the one this function exists to preserve.
        let roundedEnd = Date(timeIntervalSince1970: end.timeIntervalSince1970.rounded())
        // `duration(of:)` already guarantees `capturedDuration > 0`, but
        // rounding to the nearest whole second can still floor a
        // sub-half-second capture to exactly zero. `rewrite` must never
        // manufacture that shape: a zero-duration replay is not itself
        // replayable, since `duration(of:)` would throw
        // `.nonPositiveDuration` on this function's own output. Not
        // realistic Hevy data, but cheap to rule out outright — floor at
        // one second rather than let it reach zero.
        let roundedDuration = max(capturedDuration.rounded(), 1)
        let start = roundedEnd.addingTimeInterval(-roundedDuration)
        return HevyWorkout(
            id: id,
            title: workout.title,
            routineID: workout.routineID,
            description: workout.description,
            startTime: timestamp(start),
            endTime: timestamp(roundedEnd),
            updatedAt: workout.updatedAt,
            createdAt: workout.createdAt,
            exercises: workout.exercises
        )
    }
}
