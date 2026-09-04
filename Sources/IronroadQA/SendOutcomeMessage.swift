import Foundation

/// The exact text `ironroad-qa send` prints at every step of a replay run —
/// pure data-in/text-out, unit-tested here rather than proven only by
/// running the untested-by-design `ironroad-qa` executable, matching the
/// precedent `QAClockCommandOutcome` and `CaptureOutcomeMessage` already set
/// for this module's other command bodies (Task 20 review, Important 5).
public enum SendOutcomeMessage {

    // MARK: - Preflight

    /// Printed, and the run refused with exit 65, for the first named
    /// fixture `send` cannot find at `<fixturesDirectory>/<name>.json`.
    /// `path` is that exact file path, already resolved by
    /// `FixtureCodec.fixtureURL(named:in:)` — never a directory listing or a
    /// guess.
    public static func missingFixture(name: String, path: String) -> String {
        "No fixture named '\(name)' at \(path)"
    }

    /// Printed, and the run refused with exit 65, when
    /// `<fixturesDirectory>/exercise-templates.json` does not exist. Unlike
    /// `missingFixture` above, there is exactly one recovery, and it is
    /// named directly: `capture templates` is what writes this exact file.
    public static func missingExerciseTemplates(path: String) -> String {
        "No exercise-template library at \(path). Run: ironroad-qa capture templates"
    }

    // MARK: - Totals

    /// `GET /skills`'s `totalLevel`, read before the first webhook fires.
    public static func totalLevelBefore(_ level: Int) -> String {
        "Total level before: \(level)"
    }

    /// `GET /skills`'s `totalLevel`, read after every replay has completed.
    /// See `pendingEnergyOutcomeNote(replaysCompleted:)` for the warning
    /// that always follows this in a successful run: this figure does not
    /// yet reflect the last replay's own XP.
    public static func totalLevelAfter(_ level: Int) -> String {
        "Total level after: \(level)"
    }

    // MARK: - Per-replay progress

    /// `[i/N] <name> → <id> completed at <ISO>` — printed once per replay,
    /// immediately after `SendIngestPoll.evaluate` reports `.completed`.
    /// `completedAt` is rendered with `FixtureReplay.timestamp(_:)`, the
    /// same plain ISO 8601 form (no fractional seconds) every other
    /// instant this rig prints uses, so every printed timestamp in a `send`
    /// run looks identical regardless of which step produced it.
    public static func replayCompleted(
        index: Int,
        total: Int,
        name: String,
        workoutID: String,
        completedAt: Date
    ) -> String {
        "[\(index)/\(total)] \(name) → \(workoutID) completed at \(FixtureReplay.timestamp(completedAt))"
    }

    /// Printed to standard error, and the run stopped with exit 70, when the
    /// ledger itself recorded a failure for this replay. `error` is the
    /// ledger's own text (`QAIngestStatusPayload.error`); a `nil` — not
    /// reachable through any known `IngestStatus.failed` case today, but the
    /// wire type keeps the field optional — still produces a complete
    /// sentence rather than a blank or the literal word "nil".
    public static func replayFailed(
        index: Int,
        total: Int,
        name: String,
        workoutID: String,
        error: String?
    ) -> String {
        "[\(index)/\(total)] \(name) → \(workoutID) failed to ingest: \(error ?? "the ledger recorded no reason")"
    }

    /// Printed to standard error, and the run stopped with exit 70, when
    /// `SendIngestPoll.evaluate` reports `.timedOut` — the ledger row never
    /// reached a terminal state within `timeout` seconds
    /// (`QAToolSettings.ingestPollTimeout`).
    public static func replayTimedOut(
        index: Int,
        total: Int,
        name: String,
        workoutID: String,
        timeout: TimeInterval
    ) -> String {
        "[\(index)/\(total)] \(name) → \(workoutID) did not reach a terminal ingest state "
            + "within \(QADuration(seconds: timeout).description)"
    }

    // MARK: - Clock

    /// Printed after `QAServerClient.advanceClock(by:)` succeeds, between
    /// two replays. `instant` is the moved clock's own reported `now`, never
    /// a value this function computes itself.
    public static func clockAdvanced(by every: QADuration, to instant: Date) -> String {
        "Advanced the QA clock by \(every.description) to \(FixtureReplay.timestamp(instant))"
    }

    // MARK: - The pending Energy-XP note

    /// The exact warning `send` prints immediately after
    /// `totalLevelAfter(_:)`, once at least one replay has actually
    /// completed. A pending Energy-XP outcome projects `earned` as `0.0`
    /// until it is finalised, so a totals figure read straight after the
    /// final replay reflects `replaysCompleted - 1` sessions' worth of XP,
    /// not all of them — with `--repeat 3 --every 2d`, two of the three
    /// sessions count at the point this prints. Saying so here is the fix
    /// for the Task 22 brief's Important 3: without it, an owner reading
    /// "Total level after" has no way to tell a genuinely lost session from
    /// one that is merely still pending.
    ///
    /// Returns `nil` for `replaysCompleted <= 0`, so a caller that somehow
    /// completed no replays at all prints nothing rather than a warning
    /// about a "last replay" that never happened. `QACommandLine`'s own
    /// grammar cannot produce a `repeatCount` of zero — `--repeat` is
    /// validated `> 0` before a `.send` command exists at all — so a real
    /// `send` invocation that reaches this print always has
    /// `replaysCompleted >= 1`; the guard exists so that is a provable
    /// property of this function, exercised directly by
    /// `SendOutcomeMessageTests`, rather than an assumption silently baked
    /// into whichever call site happens to invoke it.
    public static func pendingEnergyOutcomeNote(replaysCompleted: Int) -> String? {
        guard replaysCompleted >= 1 else { return nil }
        return "The last replay is pending its Energy outcome; `ironroad-qa clock advance 1d` finalises it as neutral."
    }
}
