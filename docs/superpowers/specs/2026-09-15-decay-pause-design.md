# Decay pause: a manual hold on atrophy, capped at four weeks a year

Roadmap node `pr-pause` (progression, size S). Depends on `pr-decay` (merged).
Spec source: `ironroad-app-spec.md` › Atrophy › **Pause**: "A manual toggle for
injury, illness or a planned deload that suspends decay. Cap it at four weeks a
year so it stays honest." Written 2026-09-15 for a build by a smaller-model
agent; every choice below is decided here so the builder never has to choose.

## What happens today, and why it is not enough

Atrophy is live in code (`pr-decay`, merged): `SkillDecayService` wakes hourly
and, once per UTC day at or after 03:00, calls `SkillDecayStore.evaluate`.
`SQLiteSkillDecayStore.evaluateOneSkill` reads the skill's last `earned` XP
event (`lastFedAt`), its peak XP, and appends one `skill_decay_event` row per
elapsed day past the skill's grace period, each holding the XP removed that
day. The maths is pure and path-independent in `SkillDecay.projection` and
`SkillDecay.amountToRemove` (`Sources/IronroadCore/SkillDecay.swift`).

There is no way to stop the clock. An injured lifter, or one on a planned
deload, watches levels fall for doing the right thing. The spec asks for a
manual pause, capped so that it cannot become a permanent exemption.

## Decision

A pause is a stretch of wall-clock time during which no skill's decay clock
advances. While paused, days do not count towards any skill's grace period and
do not count as days past grace. When the pause ends, decay resumes from
exactly where it stood, as though the paused time had never happened.

- **One pause covers every skill.** It is a statement about the person
  (injured, ill, deloading), not about a muscle group.
- **Allowance: 28 days per calendar year, measured in UTC.** The allowance is
  counted in seconds (28 × 86,400 = 2,419,200) against the UTC calendar year in
  which each paused second falls. A pause that crosses midnight on 1 January
  draws the seconds before it from the old year's allowance and the seconds
  after it from the new year's.
- **A pause ends automatically when the allowance is exhausted.** Storage keeps
  the pause as the person asked for it (start, and end if they ended it); the
  *effective* interval is derived in Core by truncating at the instant the
  year's allowance runs out. Nothing is written when that happens; the next
  evaluation simply computes it.
- **Starting a pause with no allowance left is refused** (HTTP 409). Ending a
  pause that is not active is a no-op that returns the current state.
- **Granularity is the second.** No rounding to days.
- **The rolling one-rep-max decay is not paused.** That decay lives in
  `LiftingXP` and is evaluated against a set's own history at ingest; it is a
  scoring input, not a level, and changing it would change stamped scoring.
  Assumption A4 below.
- **Pile rot is not paused,** because no server-side pile rot exists yet
  (`PileRot` in `DeathResolution.swift` has no server caller). When it is
  wired, it must read the same effective intervals. Out of scope here.

## The numbers

| Case | Effect |
|---|---|
| Lifting skill, last fed day 0, paused days 10–20, evaluated day 30 | Effective elapsed 20 days: still inside the 21-day grace, nothing removed |
| Same, evaluated day 40 | Effective elapsed 30 days: 9 days past grace, exactly what an unpaused skill shows at day 30 |
| Prayer at 99, paused for the whole of a 28-day layoff | Nothing removed; the day after the pause ends, its 7-day grace starts counting |
| 28 days used by 15 March, new pause requested 1 June | Refused: allowance for the UTC year is exhausted |
| Pause started 20 December with 10 days left in the year's allowance | Runs to 30 December 00:00 UTC on the old allowance, then continues on the new year's 28 days |
| Pause started with 3 days left, never ended by hand | Effective interval is exactly 3 days; decay resumes silently after that |

Path independence survives: for any checkpoint, the effective evaluated
instant is `checkpoint − pausedSeconds(lastFedAt…checkpoint)`, a monotone
function of the checkpoint, so evaluating once at day 30 or daily for 30 days
still lands on the same target.

## Rejected designs

- **Shifting `lastFedAt` forward by the paused time.** Simpler SQL, but it
  changes what "last fed" means and breaks the grace-reset reasoning in
  `evaluateOneSkill`. Subtracting paused seconds at each checkpoint keeps the
  anchor honest.
- **Per-skill pauses.** Nobody deloads their triceps only.
- **A rolling 365-day window.** Harder to explain on a settings row than "days
  left this year"; the calendar year also matches how people think about
  injuries and holidays.
- **Writing the truncation into the row.** Would need a job that fires at the
  exact exhaustion instant. Deriving it is free and exact.

## Architecture

Every file below names an existing neighbour to mirror. The builder must read
the neighbour first and copy its conventions (access levels, `Sendable`,
error types, date coding, test style) exactly.

### Core (`Sources/IronroadCore`)

`SkillDecay.swift` gains, inside `public enum SkillDecay`:

```swift
public struct PauseInterval: Sendable, Equatable {
    public let start: Date
    public let end: Date?          // nil while the pause is open
    public init(start: Date, end: Date?)
}

public struct PauseRules: Sendable, Equatable {
    public var allowanceSecondsPerYear: Double   // default 28 * 86_400
    public init(allowanceSecondsPerYear: Double = 28 * 86_400)
    public static let `default` = PauseRules()
}

/// Sorted, non-overlapping, closed at `now`, and truncated wherever the UTC
/// calendar year's allowance runs out. This is the only interval list any
/// evaluation may use.
public static func effectiveIntervals(
    _ raw: [PauseInterval], rules: PauseRules, now: Date
) -> [PauseInterval]

/// Seconds of `intervals` (already effective) falling inside `start...end`.
public static func pausedSeconds(
    in intervals: [PauseInterval], from start: Date, to end: Date
) -> Double

/// Allowance still unused in the UTC calendar year containing `date`, given
/// the effective intervals, never negative.
public static func remainingAllowanceSeconds(
    in intervals: [PauseInterval], forYearContaining date: Date, rules: PauseRules
) -> Double

/// The UTC calendar year of `date` (for payloads and tests).
public static func utcYear(of date: Date) -> Int
```

`projection(peakXP:lastFedAt:evaluatedAt:rules:)` and
`amountToRemove(currentTotal:peakXP:lastFedAt:evaluatedAt:rules:)` gain a
trailing parameter `pausedSeconds: Double = 0`. Inside, the effective evaluated
instant is `evaluatedAt.addingTimeInterval(-max(0, pausedSeconds))`, and
nothing else changes. Existing call sites compile unchanged because of the
default. Precondition-style guards: non-finite or negative `pausedSeconds` is
treated as 0.

A new file `Sources/IronroadCore/DecayPausePayloads.swift` holds the wire
types, `Codable`, `Sendable`, `Equatable`, mirroring
`BodyMassPayloads.swift` (same date coding approach, same doc-comment style):

```swift
public struct DecayPauseStatePayload: Codable, Sendable, Equatable {
    public let active: ActivePause?
    public let year: Int                    // UTC calendar year of `asOf`
    public let asOf: Date
    public let allowanceSeconds: Double
    public let remainingSeconds: Double     // in `year`, after truncation
    public let pausesThisYear: [PauseSummary]  // effective intervals touching `year`
    public struct ActivePause: Codable, Sendable, Equatable {
        public let pauseID: String
        public let startedAt: Date
        public let endsByAllowanceAt: Date? // when the allowance will truncate it, if it would
    }
    public struct PauseSummary: Codable, Sendable, Equatable {
        public let startedAt: Date
        public let endedAt: Date?
    }
}
```

### Persistence (`Sources/IronroadPersistence`)

One migration in `Database.swift`, registered after the current last one and
numbered with the **next unused** number at build time (expected
`v40-decay-pause`; check `grep -n registerMigration Database.swift` first and
never reuse a number):

```sql
CREATE TABLE decay_pause (
    user_id    TEXT NOT NULL,
    pause_id   TEXT NOT NULL,
    started_at REAL NOT NULL,
    ended_at   REAL,
    created_at REAL NOT NULL,
    PRIMARY KEY (user_id, pause_id)
);
CREATE INDEX decay_pause_user_started ON decay_pause(user_id, started_at);
```

New `SQLiteDecayPauseStore.swift`, mirroring `SQLiteBodyMassStore.swift` in
structure and `SQLiteSkillDecayStore.swift` in style. It conforms to the new
server protocol (below). `start` refuses when
`remainingAllowanceSeconds` is 0 (throw a typed error the route maps to 409)
and is idempotent when a pause is already open (returns the state unchanged).
`end` closes the open pause at `now`; with none open it returns the state.

`SQLiteSkillDecayStore.evaluate(at:for:)` loads the user's raw intervals from
`decay_pause` inside the same transaction, computes
`SkillDecay.effectiveIntervals(raw, rules: .default, now: now)` once, and
passes the list into `evaluateOneSkill`. There:

- `elapsedDaysNow` becomes
  `(now − lastFedAt − pausedSeconds(lastFedAt…now)) / secondsPerDay`.
- the per-day loop passes
  `pausedSeconds: SkillDecay.pausedSeconds(in: effective, from: lastFedAt, to: checkpoint)`
  into `amountToRemove`.
- `graceEndInstant` must also move: grace ends when *effective* elapsed time
  reaches `graceDays`. Compute it by walking forward: start at
  `lastFedAt + graceDays·86400`, and while the paused seconds inside
  `lastFedAt…candidate` exceed what has been added, extend the candidate by
  the difference; stop when stable (at most one step per interval). Keep this
  in a small private pure helper with its own tests.

The row-per-day and `ON CONFLICT DO NOTHING` shape is unchanged.

**The projection path (added at integration, 2026-09-15).** Every account
with recorded scoring inputs decays through `evaluateProjectedDecay` →
`Projection.replay`, not through `evaluateOneSkill`, so the pause must reach
the fold too or it would only ever work for an empty account.
`Projection.replay` and `Projection.Accumulator` gain `decayPauses:
[SkillDecay.PauseInterval]` (default empty); the fold's `advanceDecay`
subtracts paused seconds before the grace comparison and at every checkpoint,
and takes its grace end from `SkillDecay.graceEndInstant`, the one shared
definition the SQLite evaluator also calls. `evaluateProjectedDecay`,
`projectionState(before:at:)` and the replay materialiser each load the raw
rows with `rawPauseIntervals`, make them effective at their own evaluation
instant, and pass them in, so the nightly rows and any replay agree under a
pause. `ProjectionTests.decayPauseShiftsTheProjectedRows` pins it.

### Server (`Sources/IronroadServer`)

`Stores.swift` gains:

```swift
public protocol DecayPauseStore: Sendable {
    func state(at now: Date, for user: UserID) async throws -> DecayPauseStatePayload
    func start(at now: Date, for user: UserID) async throws -> DecayPauseStatePayload
    func end(at now: Date, for user: UserID) async throws -> DecayPauseStatePayload
}
public enum DecayPauseError: Error, Equatable, Sendable { case allowanceExhausted }
```

`WebhookRouter.swift`, next to the body-mass routes and copying their
authentication exactly:

| Route | Key | Behaviour |
|---|---|---|
| `GET /decay/pause` | read key | `200` with `DecayPauseStatePayload` |
| `POST /decay/pause` | app-write key | start; `200` state (also when already active); `409` `{ "error": "allowance_exhausted" }` |
| `POST /decay/pause/end` | app-write key | end; `200` state (also when nothing was active) |

The store is composed in `ServerComposition.swift` beside the body-mass store,
with an in-memory implementation for tests placed where the other in-memory
fakes live (see `InMemoryIngestLedger` in the route tests for the pattern).

### Phone (`Apps/Shared`, `Apps/iOS`)

- `Apps/Shared/DecayPauseClient.swift`: `protocol DecayPauseAPI: Sendable`
  with `state()`, `start()`, `end()`, and `struct DecayPauseClient` mirroring
  `BodyMassClient` (same key handling, same error type shape, `409` decoded to a
  typed `allowanceExhausted` error).
- `Apps/iOS/PhoneDecayPauseStore.swift`: `@MainActor final class ...:
  ObservableObject` mirroring the *read/refresh* half of `PhoneBodyMassStore`
  (snapshot, `isLoading`, `isSaving`, error, `refresh()`, `start()`, `end()`).
  No outbox: a failed start or end shows its error and leaves the toggle where
  the server says it is.
- `Apps/iOS/SettingsDecayPauseSection.swift`: a `struct SettingsDecayPauseSection: View`
  built like `SettingsCardioSection` in `SettingsScreen.swift`: a toggle row
  "Pause decay" bound to `active != nil`, a detail row "N days left this year"
  (`remainingSeconds / 86400`, rounded down, "27 days", "1 day", "0 days"), an
  "Paused since <date>" row while active, an "Ends automatically <date>" row
  when `endsByAllowanceAt` is set, and a footer: "Pausing stops every skill's
  decay clock, for injury, illness or a planned deload. Four weeks a year."
  Accessibility identifiers `phone.settings.decay.toggle`,
  `phone.settings.decay.remaining`, `phone.settings.decay.since`. **Do not
  edit `SettingsScreen.swift`**; the integrator wires the link
  ("Atrophy", detail "Pause decay", id "decay") after both builds land.

### Watch

Nothing. The Watch shows the existing decay marker; a pause needs no surface
there in this slice.

## Testing

No Swift toolchain exists in the build environment, so the builder cannot
compile. Tests are still written in full and must follow the neighbouring
file's framework and style exactly; Ollie runs `./scripts/test.sh` on the Mac.

- `Tests/IronroadCoreTests/SkillDecayPauseTests.swift` (Swift Testing, like
  `SkillDecayTests.swift`): effective-interval normalisation (overlap, open
  interval closed at `now`, truncation at exhaustion, year-crossing split);
  `pausedSeconds` inside and straddling a window; `remainingAllowanceSeconds`
  never negative; `projection` with `pausedSeconds` equals `projection` at the
  shifted instant; path independence with a pause in the middle; the table in
  *The numbers* pinned to the second.
- `Tests/IronroadPersistenceTests/SQLiteDecayPauseStoreTests.swift`: start,
  idempotent start, end, no-op end, refusal at exhaustion, state payload
  fields, multi-user isolation (mirror `SQLiteBodyMassStoreTests.swift`;
  rows come back as `SQLiteTestRowSnapshot`, never `Row`).
- `SQLiteSkillDecayStoreTests.swift` gains cases: a pause spanning grace
  removes nothing; a pause in the middle of decay delays every later row by
  its length; the grace-end helper.
- `Tests/IronroadServerTests/DecayPauseRouteTests.swift` mirroring
  `DerivedAwardRouteTests.swift`: read key for GET, app-write key required
  for POSTs (401 without), 409 body on exhaustion, idempotency.
- `AppsTests/iOS/PhoneDecayPauseStoreTests.swift` with a fake `DecayPauseAPI`:
  refresh populates, start/end round-trip, exhausted error surfaces and state
  is re-read.

## Build constraints for the agent

- Read `CLAUDE.md`, `HANDOVER.md` (the top and the *Multi-user seams*
  section) and this spec before touching code.
- Mirror, do not invent: every new type copies an existing neighbour's
  conventions. Where the neighbour uses `Testing`, use `Testing`; where it uses
  XCTest, use XCTest.
- No compiler is available. Re-read every changed file end to end for
  syntax, missing imports, access levels and `Sendable` conformance before
  finishing. Prefer small, obviously-correct code over clever code.
- Do not run any git command that writes (`add`, `commit`, `stash`,
  `checkout`, `rebase`, `push`). The integrator commits.
- Files this build owns: `SkillDecay.swift`, new `DecayPausePayloads.swift`,
  `Database.swift`, new `SQLiteDecayPauseStore.swift`,
  `SQLiteSkillDecayStore.swift`, `Stores.swift`, `WebhookRouter.swift`,
  `ServerComposition.swift`, new `DecayPauseClient.swift`, new
  `PhoneDecayPauseStore.swift`, new `SettingsDecayPauseSection.swift`, and the
  test files named above. Nothing else; in particular not
  `SettingsScreen.swift`, `ScoringVersion.swift`, `CardioXP.swift` or
  `DerivedAwards.swift`, which another build owns concurrently.

## Out of scope

Pile rot; rolling one-rep-max decay; decay warnings while paused
(`nt-decay-warnings`, paused elsewhere); a Watch surface; per-skill pauses;
any change to `/skills`.

## Assumptions for Ollie to confirm or overturn

- **A1** The allowance year is the UTC calendar year, not a rolling 365 days.
- **A2** A pause truncates itself silently when the allowance runs out; no
  notification in this slice.
- **A3** One pause covers all fifteen skills.
- **A4** The rolling one-rep-max decay keeps running during a pause.
- **A5** Second granularity, no rounding to whole days.
