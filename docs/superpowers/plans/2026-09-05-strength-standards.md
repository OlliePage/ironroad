# Strength Standards — Implementation Plan

> **For agentic workers:** one implementer builds this on the current branch, proved by
> `./scripts/test.sh` inside the running Swift 6.2.4 container
> (`docker exec ironroad-swift ./scripts/test.sh -j 3`; see HANDOVER.md, *Running it*, "The
> Linux gate with no toolchain on the host"). A second, independent reviewer reads the result
> adversarially before it is committed. Steps use checkbox syntax; tick them in the commit that
> completes them. Nothing here touches `Apps/`.

**Date:** 2026-09-05
**Roadmap node:** `pr-strength-standards` (claimed on `claude/fight-screen-xcode-gates-b45tnt`).
**Spec:** `ironroad-app-spec.md`, *Strength standards* and *Weigh-ins* (lines 312–336).
**Architect:** this document is the design; the implementer does not widen it. Anything the
spec leaves open is decided below and marked **Decision**; anything Ollie may want to overturn is
marked **Assumption** and repeated in the commit message.

## Goal

`GET /strength-standards` reports the five standards the spec names, each with whether it has
been reached, when, by which lift, against which body mass, and how close the best lift so far
is. It is a projection over data the server already keeps — the immutable workout trace and the
configured body mass — so nothing is written and there is no table to migrate.

## The spec, restated as rules

| Standard | Requirement | Qualifying set |
|---|---|---|
| Bodyweight bench | e1RM ≥ 1.0 × body mass | a barbell bench press set |
| Bodyweight overhead press | e1RM ≥ 1.0 × body mass | a barbell overhead press set |
| 1.5× squat | e1RM ≥ 1.5 × body mass | a barbell squat set |
| 2× deadlift | e1RM ≥ 2.0 × body mass | a barbell deadlift set |
| Ten strict pull-ups | ≥ 10 repetitions in one set | an unweighted pull-up set |

1. **Award on estimated 1RM from a real working set.** e1RM is `LiftingXP.estimatedOneRepMax`
   (Epley, the scorer's own divisor). **Decision:** a set qualifies for a ratio standard only
   when `repetitions >= StrengthStandardsConstants.minimumRepetitions` (default **2**). The spec
   says never to reward attempting a true max single; a single's e1RM is its weight, so
   excluding singles is the mechanical form of that sentence. A set also only counts when its
   Hevy set type is in `StrengthStandardsConstants.qualifyingSetTypes` (default `normal`,
   `dropset`, `failure` — the same three kinds `LiftingXP.calculate`'s own `workingSets` filter
   scores): warm-ups are excluded because the spec asks for "a real working set", and an
   unrecognised type is excluded because it might be an assisted or partial-range variant that
   should not stand in for the full lift, for the same reason `LiftingXP` refuses to score it.
   This applies to every standard, including the pull-up rep-count one.
2. **Lock to body mass on the day of the qualifying lift.** Body mass is looked up *by the date
   of the set*, never by today. Today the only source is the configured `BODY_MASS_KG`
   (`ServerConfiguration.bodyMassKilograms(for:)`), so the lookup returns the same figure for
   every date; the shape is what matters, so that a weigh-in log can slot in later without the
   evaluation changing. The protocol is `BodyMassProviding` (below).
3. **Never re-evaluate historic lifts against a newer, lower weight.** Follows from rule 2: a
   lift is judged against the mass on its own day. **Assumption:** with a configured constant,
   changing `BODY_MASS_KG` does re-evaluate history, because the server has no record of when
   the previous figure applied. This is stated in the payload (`bodyMassSource: "configured"`)
   and in HANDOVER, and ends when weigh-ins exist.
4. **Stale body mass greys out, never awards.** `verified` is false when the mass reading is
   older than `StrengthStandardsConstants.bodyMassStaleAfterDays` (default **14**) at the time of
   the qualifying lift. **Decision:** a configured mass has no measurement date and is treated
   as current (`verified: true`), because the operator set it deliberately; the staleness rule
   applies to measured sources only. Recorded as an **Assumption** for Ollie.
5. **Body mass stays out of XP.** Nothing here touches scoring, `xp_event` or any store's write
   path. The route is read-only.
6. **Pull-ups are bodyweight.** A set qualifies when `repetitions >= 10` and the set's weight
   is nil or 0. Weighted pull-ups are a different template in Hevy and do not count; assisted
   variants (negative or "assistance" weight) do not count.
7. **First qualifying set wins.** `achievedAt` is the `ended_at` of the earliest workout
   containing a qualifying set; ties within a workout are broken by exercise index then set
   index. Later lifts do not move it.
8. **Progress is the best ratio so far.** For ratio standards, `progress = best e1RM over
   qualifying-shaped sets ÷ (ratio × mass on that set's day)`, capped at nothing (it may exceed
   1); for pull-ups, `progress = best repetitions ÷ 10`. `bestLift` names the set that produced
   it. Unachieved standards therefore still say how far away they are.

## Identifying the exercises

Hevy's library is the item table (as the collection log already treats it). A standard maps to
templates by a **matcher over the cached template** (`exercise_template`: title, type,
primary muscle group, `is_custom`), in the style of `ScoringWorkoutProcessor.taggedExerciseIDs`
(the Barbell's matcher). Custom templates never qualify.

| Standard id | Title must contain (case-insensitive) | Must not contain | Type | Primary group |
|---|---|---|---|---|
| `bench-press` | "bench press" and "barbell" | "incline", "decline", "close grip", "wide grip", "feet up" | weight_reps | chest |
| `overhead-press` | "overhead press" or "military press", and "barbell" | "seated", "push press" | weight_reps | shoulders |
| `squat` | "squat" and "barbell" | "front", "box", "pause", "hack", "split", "bulgarian", "goblet", "zercher", "sumo" | weight_reps | quadriceps |
| `deadlift` | "deadlift" and "barbell" | "romanian", "stiff", "sumo", "deficit", "trap bar", "hex", "single leg", "rdl" | weight_reps | glutes, lower_back or hamstrings |
| `pull-up` | "pull up" or "pull-up" or "pullup" | "assisted", "weighted", "band", "machine", "negative", "chin", "kipping", "scapular", "wide", "ring", "sternum" | bodyweight_reps or reps_only | lats or upper_back |

**Decision:** matching by title rather than a hard-coded list of template ids, because the
library's ids are not in the repository and the Barbell precedent already matches by title.
The matcher lives in `StrengthStandardsRegistry` as data (arrays of strings and named fields),
so a mismatch is fixed by editing a registry entry, never the engine. Every string above is a
registry constant. The pull-up "must not contain chin" keeps chin-ups out because the spec says
pull-ups; **Assumption** flagged for Ollie.

**Amended 2026-09-22 (roadmap node `pr-deadlift-standard-matcher`).** The table above now shows
the amended matchers. As first written, before the owner's exercise library was captured, it was
wrong in both directions. Hevy files `Deadlift (Barbell)` under `glutes`, which the deadlift did
not accept, so the 2× deadlift could never be awarded. Several library lookalikes also matched
that should not, which is why the bench press now turns away "wide grip" and "feet up", the
squat "sumo", and the pull-up "kipping", "scapular", "wide", "ring" and "sternum". Each standard
now counts only its plain lift (for the overhead press, either of the library's two names for
it), and `StrengthStandardsTests` pins every standard to
`qa/fixtures/exercise-templates.json`. `StrengthStandardsRegistry` is the table of record from
here on.

## Design

### IronroadCore (dependency-free; imports Foundation only)

`Sources/IronroadCore/StrengthStandards.swift`:

```swift
public struct StrengthStandardsConstants: Sendable, Equatable {
    public var minimumRepetitions: Double        // 2
    public var bodyMassStaleAfterDays: Double     // 14
    public init(minimumRepetitions: Double = 2, bodyMassStaleAfterDays: Double = 14)  // preconditions: > 0, finite
    public static let `default`
}

public struct StrengthStandardDefinition: Sendable, Equatable, Identifiable {
    public enum Requirement: Sendable, Equatable {
        case bodyMassRatio(Double)      // e1RM >= ratio × mass
        case repetitions(Double)        // reps >= n in one set, bodyweight
    }
    public struct TemplateMatcher: Sendable, Equatable {
        public var anyOf: [String]        // title must contain at least one (case-insensitive)
        public var allOf: [String]        // title must contain every one
        public var noneOf: [String]       // title must contain none
        public var types: Set<String>     // Hevy exercise type raw values
        public var primaryMuscleGroups: Set<String>  // Hevy raw values
        public func matches(title: String, type: String?, primaryMuscleGroup: String?, isCustom: Bool) -> Bool
    }
    public let id: String
    public let title: String            // "Bodyweight bench", spec wording
    public let requirement: Requirement
    public let matcher: TemplateMatcher
    public let skill: Skill             // the skill the lift feeds, for the grid
}

public enum StrengthStandardsRegistry {
    public static let standards: [StrengthStandardDefinition]   // the five, in the spec's order
}

/// A body mass reading as of a date.
public struct BodyMassReading: Sendable, Equatable {
    public enum Source: String, Sendable, Codable { case configured, measured }
    public let kilograms: Double
    public let measuredAt: Date?     // nil for configured
    public let source: Source
}

/// One set from the trace, already joined to its template and workout.
public struct StrengthStandardObservation: Sendable, Equatable {
    public let workoutID: String
    public let endedAt: Date
    public let exerciseIndex: Int
    public let setIndex: Int
    public let templateID: String
    public let templateTitle: String
    public let weightKilograms: Double?
    public let repetitions: Double?
}

public enum StrengthStandards {
    /// Pure: which templates each standard covers, given the library.
    public static func templateIDs(
        for standard: StrengthStandardDefinition,
        templates: [(id: String, title: String, type: String?, primaryMuscleGroup: String?, isCustom: Bool)]
    ) -> Set<String>

    /// Pure: evaluates one standard over its observations (already filtered to its templates),
    /// in chronological order, looking body mass up per set date through `bodyMass`.
    public static func evaluate(
        _ standard: StrengthStandardDefinition,
        observations: [StrengthStandardObservation],
        bodyMass: (Date) -> BodyMassReading?,
        constants: StrengthStandardsConstants = .default,
        liftingConstants: LiftingXP.Constants = .default
    ) -> StrengthStandardPayload
}
```

`Sources/IronroadCore/StrengthStandardsPayloads.swift`:

```swift
public struct StrengthStandardLiftPayload: Codable, Sendable, Equatable {
    public let workoutID: String
    public let occurredAt: Date
    public let templateID: String
    public let title: String
    public let weightKilograms: Double?
    public let repetitions: Double
    public let estimatedOneRepMaxKilograms: Double?   // nil for the pull-up standard
    public let bodyMassKilograms: Double?             // the mass it was judged against
}
public struct StrengthStandardPayload: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let skill: String                 // Skill raw value
    public let requirement: String          // "1.5 × body mass" / "10 repetitions", server-authoritative text
    public let ratio: Double?                // for ratio standards
    public let repetitions: Double?          // for the pull-up standard
    public let achieved: Bool
    public let verified: Bool                // false only when achieved against a stale measured mass
    public let achievedAt: Date?
    public let qualifyingLift: StrengthStandardLiftPayload?
    public let bestLift: StrengthStandardLiftPayload?
    public let progress: Double              // 0 when no matching set exists
    public let bodyMassSource: String?       // "configured" | "measured"; nil when never judged
    public let matchedTemplateIDs: [String]  // sorted, so the phone can explain what counts
}
public struct StrengthStandardsPayload: Codable, Sendable, Equatable {
    public let standards: [StrengthStandardPayload]   // the five, spec order
    public let achieved: Int
}
```

Sanitising: non-finite weights or repetitions are skipped; a nil body mass for a set's date
means the set cannot qualify (and `progress` for that set is not computed).

### IronroadServer

`Stores.swift`:

```swift
/// Body mass as of a date. Today the configured constant for every date; a weigh-in log later.
public protocol BodyMassProviding: Sendable {
    func bodyMass(on date: Date, for user: UserID) async throws -> BodyMassReading?
}
public struct ConfiguredBodyMass: BodyMassProviding {   // wraps ServerConfiguration.bodyMassKilograms(for:)
    public init(kilograms: @escaping @Sendable (UserID) -> Double)
}
public protocol StrengthStandardsStore: Sendable {
    func strengthStandards(for user: UserID) async throws -> StrengthStandardsPayload
}
```

Route `GET /strength-standards` in `WebhookRouter.build` (new optional parameter
`strengthStandards: (any StrengthStandardsStore)? = nil`, placed after `collectionLog`): read
key; 503 when nil or on error; JSON body; same shape as `/collection-log`. `ServerStores` gains
`strengthStandards: (any StrengthStandardsStore)? = nil`; `ServerComposition` passes it.

### IronroadPersistence

`SQLiteStrengthStandardsStore: StrengthStandardsStore`, init `(database:, bodyMass: any
BodyMassProviding, constants: .default, liftingConstants: .default)`. Reads, in one
transaction: the library (`exercise_template`, all rows) and every set with a template id for
the user:

```sql
SELECT exercise.workout_id, history.ended_at, exercise.exercise_index, set_row.set_index,
       exercise.template_id, exercise.title, set_row.weight_kg, set_row.repetitions,
       set_row.set_type
FROM workout_exercise exercise
JOIN workout_log history ON history.workout_id = exercise.workout_id AND history.user_id = exercise.user_id
JOIN workout_set set_row ON set_row.workout_id = exercise.workout_id
  AND set_row.exercise_index = exercise.exercise_index AND set_row.user_id = exercise.user_id
WHERE exercise.user_id = ? AND exercise.template_id IN (…matched ids…)
ORDER BY history.ended_at, exercise.workout_id, exercise.exercise_index, set_row.set_index
```

Body mass lookups are async, so resolve the distinct set dates first (or, simpler and correct
today: resolve one reading per distinct `ended_at` before calling the pure `evaluate`, passing a
dictionary-backed closure). `SQLiteStoreSet` gains `strengthStandards`, constructed with
`ConfiguredBodyMass` from the composition's settings — `SQLiteStoreSet.init` therefore gains a
`bodyMass: any BodyMassProviding` parameter, which `ServerComposition` supplies from
`ServerConfiguration.bodyMassKilograms(for:)` (check every `SQLiteStoreSet(` call site,
including the QA server's `Entrypoint.swift`, and pass the same).

## Tests

- `Tests/IronroadCoreTests/StrengthStandardsTests.swift`: registry has five in spec order with
  the spec's numbers, asserted by name; matcher table above proven positive and negative per
  standard (e.g. "Incline Bench Press (Barbell)" excluded, "Bench Press (Barbell)" included,
  "Chin Up" excluded, "Pull Up" included, a custom "Bench Press (Barbell)" excluded); a single
  never qualifies a ratio standard; the first qualifying set in time wins and later heavier sets
  do not move `achievedAt`; body mass is looked up by set date (two dates, two masses: a lift
  judged against the earlier lighter mass qualifies even though today's mass would fail it —
  the spec's "never re-evaluate" sentence as a test); stale measured mass → achieved but
  `verified` false, configured mass → verified; progress for an unachieved standard; pull-ups
  with weight 0 and nil qualify, with weight 5 do not; non-finite values skipped; payload
  round-trips; `requirement` text for each. Added 2026-09-22: every standard is pinned to the
  owner's captured library in `qa/fixtures/exercise-templates.json`, naming exactly the real
  templates it accepts and the lookalikes it turns away (skipped where that file is absent, as
  in the Linux CI image).
- `Tests/IronroadPersistenceTests/SQLiteStrengthStandardsStoreTests.swift`: seed the template
  cache and trace directly in SQL (copy the helpers' shape from
  `SQLiteCollectionLogStoreTests.swift`); a bench at 1.0× body mass is achieved on the right
  date against the configured mass; account scoping; an empty cache yields five unachieved
  standards with empty `matchedTemplateIDs`.
- `Tests/IronroadServerTests/StrengthStandardsRouteTests.swift`: 200 and decodes for the
  resolved account (record the `UserID`), 401 without or with a wrong key, 503 without the store
  and when the store throws. Copy `CollectionLogRouteTests.swift`'s shape.
- `ServerCompositionTests` / `SQLiteStoreSetTests`: extend only if their construction sites need
  the new parameter.

## Steps

- [x] **Step 1** Core: constants, registry, matcher, observation, evaluate, payloads, tests.
- [x] **Step 2** Server: `BodyMassProviding`, `ConfiguredBodyMass`, `StrengthStandardsStore`,
  route, `ServerStores`, composition.
- [x] **Step 3** Persistence: the store, `SQLiteStoreSet` wiring (and the QA server's call
  site), store tests.
- [x] **Step 4** Route tests; full suite green; record the count (1,421 tests in 170 suites,
  `docker exec ironroad-swift swift test --scratch-path /tmp/build-fix-ss -j 2 --skip-update`,
  2026-09-05).
- [x] **Step 5** Docs: README route paragraph beside `/collection-log`; HANDOVER paragraph
  "**Strength standards on the server.**" beside the collection log paragraph, with the two
  assumptions (configured mass is verified and re-evaluates on change; chin-ups excluded) and
  the deliberately-absent list (weigh-ins, the phone screen, cosmetic rewards).

## Deliberately absent

Weigh-ins and the weigh-in consistency entry (no weigh-in data reaches the server; the
`BodyMassProviding` seam is where it will); the phone screen; any XP, drop or cosmetic on
reaching a standard (the spec gives none here; *Rewards* is a different section); persistence of
achievements (a projection, deliberately — see rule 3).

## Rejected designs

A persisted `strength_standard_award` table written at ingest: a second copy of what the trace
says, and the trace plus a dated body-mass lookup already gives the spec's "lock to the day"
for free once weigh-ins are logged. Hard-coded Hevy template ids: not in the repository, and
the Barbell precedent matches by title. Evaluating against today's mass: the spec forbids it.
