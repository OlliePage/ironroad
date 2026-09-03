import Foundation

/// `ironroad-qa send`'s own pure planning logic: the order replays fire in,
/// and the one precondition that must hold before any of them touch the
/// network.
///
/// Deliberately placed here, in `IronroadQA` — which is unit-tested — rather
/// than in `ironroad-qa`, the executable that actually calls it and carries
/// no automated tests by this rig's own design. That principle is about not
/// testing process spawning and HTTP transport, never a licence to leave
/// *pure* decision logic untested; `QAClockCommandOutcome` and
/// `CaptureOutcomeMessage` already established the precedent for this
/// module's other command bodies (Task 20 review, Important 5), and Task
/// 22's own brief calls this out by name: "any replay-planning logic here —
/// how many replays, at what instants, in what order — is exactly that
/// shape."
public enum SendPlan {

    /// Why a `send` invocation cannot proceed, once every named fixture is on
    /// disk and its captured duration is known.
    public enum PlanError: Error, Equatable, CustomStringConvertible {
        /// `every` is shorter than `name`'s own captured duration
        /// (`fixtureSeconds`), so two consecutive replays of it would
        /// overlap — the second's rewritten `start_time` would fall before
        /// the first's rewritten `end_time`. Carries only the first
        /// offending fixture, in the order the caller supplied `durations`
        /// to `validateInterval`, matching `send`'s own "name the first
        /// fixture that is missing" rule for a fixture file that does not
        /// exist at all.
        case intervalTooShort(every: QADuration, name: String, fixtureSeconds: TimeInterval)

        public var description: String {
            switch self {
            case let .intervalTooShort(every, name, fixtureSeconds):
                return "--every \(every.description) is shorter than \(name), which lasts "
                    + "\(QADuration(seconds: fixtureSeconds).description); two sessions cannot overlap"
            }
        }
    }

    /// The ordered sequence of fixture names `send` fires, cycling through
    /// `names` for as long as `repeatCount` demands — `["a", "b"]` repeated
    /// five times becomes `["a", "b", "a", "b", "a"]`. A single name
    /// repeated `n` times is the `n == 1` degenerate case of the same rule.
    ///
    /// Returns an empty array for a non-positive `repeatCount` or an empty
    /// `names`, rather than trapping or looping forever — neither of which
    /// `QACommandLine`'s own grammar can actually produce (`--repeat` is
    /// validated `> 0` before a `.send` command is ever built, and `send`
    /// itself requires at least one name), so this never actually returns
    /// empty in practice. Kept total anyway: nothing about the arithmetic
    /// below depends on either precondition holding, so there is no reason
    /// to make it partial.
    public static func schedule(names: [String], repeatCount: Int) -> [String] {
        guard !names.isEmpty, repeatCount > 0 else { return [] }
        return (0..<repeatCount).map { names[$0 % names.count] }
    }

    /// Checked once, before the first webhook fires: every fixture named in
    /// `durations` must fit inside `every`, so consecutive replays of it can
    /// never overlap. Checked in the order given, so `send` reports the same
    /// fixture a human scanning the command's own argument order would hit
    /// first — the first entry whose `seconds` exceeds `every.seconds`.
    ///
    /// `durations` pairs a fixture's name with `FixtureReplay.duration(of:)`'s
    /// own result for it; this function does no I/O and never loads a
    /// fixture itself — that stays the executable's job, since only it can
    /// read `<fixturesDirectory>/<name>.json`.
    public static func validateInterval(
        every: QADuration,
        durations: [(name: String, seconds: TimeInterval)]
    ) throws {
        for entry in durations {
            guard every.seconds >= entry.seconds else {
                throw PlanError.intervalTooShort(every: every, name: entry.name, fixtureSeconds: entry.seconds)
            }
        }
    }
}
