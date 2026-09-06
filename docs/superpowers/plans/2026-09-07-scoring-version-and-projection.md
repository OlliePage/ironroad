# Scoring Version and Projection — Implementation Plan (S1)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. One Sonnet implementer per task in its own worktree on this plan's branch; an Opus reviewer reads each task against this plan before the next starts. Steps use checkbox (`- [ ]`) syntax; tick them in the commit that completes them. Nothing here touches `Apps/`.

**Date:** 2026-09-07
**Punch card:** W2-S1 in `docs/superpowers/plans/2026-09-07-grill-workstreams.md`.
**Roadmap nodes:** `in-scoring-version`, `in-projection`, `pr-level-multiplier`, `wd-move-points-projection`, `it-drop-reroll`, `nt-rollback`. Claim `in-scoring-version` first; claim the next when its task starts; release each to `branch` when its tests pass and to `merged` in the pull request.
**Spec:** `docs/product/2026-09-06-grill-session-decisions.md`, decisions 4, 5, 24, 27, 29 and the *Consistency findings*; `docs/superpowers/plans/2026-09-06-grill-session-pivots.md`, *The architecture after the grill* §1 to §3 and *Plan S1*.
**Architect:** this document is the design. Choices are marked **Decision**; the ones Ollie may overturn are also marked **Assumption** and must be repeated in the commit message.

**Goal:** The raw workout stream becomes the only authoritative state and every figure derived from it (set XP, skill XP, levels, peaks, muscle memory, decay, Move Points) is a deterministic projection replayed under the scoring version stamped on each workout, so that a correction in Hevy, a weigh-in, or a named re-score changes levels honestly, with one notification naming the cause, and the world that was played stays played.

**Architecture:** A `ScoringVersion` registry in `IronroadCore` names every constant per version; `v1` is today's formula, `v2` is the grill's. A pure `Projection.replay(stream:versions:) -> ProjectionState` folds the stream in date order. The persistence layer rewrites the projection tables from the first changed workout forward inside one transaction and records a `projection_run` row. Reconciliation revisions, body-mass changes (S2) and a named re-score trigger it. World-state tables are never touched.

**Tech Stack:** Swift 6.1, GRDB 7, Hummingbird 2, Swift Testing. `./scripts/test.sh` on this Mac's Xcode toolchain; filtered runs by type name.

## Global Constraints

- Nothing is ever taken from training that actually happened. A replay may lower a level only because the stream itself changed (an edit, a delete, a body-mass reading) or because a named re-score was requested.
- World state never replays: `journey_spend`, `journey_node_event`, `journey_gather`, `fight`, `bag_item`, `pile_item`, `shop_transaction`, `skill_pet`, `session_drop` rows with `opened_at`, `region_progress` (G2), sales (G7). A test enumerates these by name.
- Every workout and derived award carries a `scoring_version`; the projection reads it per row and never a global default.
- Migrations are additive and numbered after the highest on master (`v22-journey-gather`): this plan takes **`v23-scoring-version`** and **`v24-correction-event`**. Never edit an existing migration. No `ALTER TABLE … ADD COLUMN … CHECK` (`MigrationPortabilityTests`). Append each id to `MigrationLedgerTests.expectedIdentifiers`.
- Every constant is a named field on a versioned struct with a `.v1` and `.v2`; never a literal at a call site.
- Every new table carries `user_id` and every predicate names it. `SingleOwnerUserResolver` stays the only place that decides the account.
- No state pokes: the only new dev route is `POST /dev/projection/replay` on the QA server, and it grants nothing. `ProductionRouterDevRoutesTests` proves it is absent in production.
- Fighting never writes XP; nothing here touches the fight engine.
- Energy is an input, never a projection: `recovery_energy_workout_debit` and `recovery_energy_xp_outcome` are read, never rewritten.
- Tests never sleep or read the wall clock; inject `now`. A filtered run reporting zero tests proved nothing. Prove every new guard by breaking it once and say so in the commit.
- UK English. Never `git stash`; never revert by path. Work only in your own worktree.
- The standing grep from the 2026-09-05 workstreams, `grep -rn "UPDATE xp_event\|DELETE FROM xp_event" Sources`, is **retired by decision 4**; Task 4 replaces it with the world-state test. Say so in the commit that first writes to `xp_event` outside ingest.

## What the code says today (read before Task 1)

- Scoring runs in `ScoringWorkoutProcessor.processSerially` (`Sources/IronroadServer/ScoringWorkoutProcessor.swift` L429–655) and commits through `SQLiteWorkoutScoreStore.commit` (`Sources/IronroadPersistence/SQLiteStores.swift` L450–600) in this order: `claimAward` → `writeAward` (`xp_event` + `muscle_memory_event`) → `writeWorkoutHistory` (`workout_log`, `workout_exercise`, `workout_set`, `workout_set_xp`) → Energy debit and pending outcome → equipment drop → pets → session drops → clue scrolls → `rolling_best` upsert → the pending `game_event` shell.
- `LiftingXP.calculate(exercises:at:constants:)` (`Sources/IronroadCore/LiftingXP.swift` L273) takes `Exercise(id:sets:attribution:rollingBest:)`; `Constants` (L12–52) has `workingSetScale = 100`, `intensityExponent = 2.5` and the rolling-best fields; no level multiplier exists (`JourneyTests.baseSetXPIsUnscaledByLevel` pins that).
- `/skills` totals are `readTotals` (`SQLiteStores.swift` L710): earned and granted `xp_event` sums under the Energy projection SQL, minus `skill_decay_event`, plus `muscle_memory_event`. Peak level is `SkillTotals.peakLevel` in Swift (`Stores.swift` L62) over `earned + granted`.
- The versioned-rules precedent is `RecoveryEnergyXPRules` (`Sources/IronroadCore/RecoveryEnergyXP.swift` L45–133): `static let v1`, `default = v1`, `supported(formulaVersion:) -> Self?`, decoders falling back to `v1` explicitly.
- Reconciliation records `workout_revision` rows of kind `edited`, `deleted`, `unscored` (`Sources/IronroadServer/WorkoutReconciliation.swift` L65–76) and nothing acts on them.
- `game_event`'s CHECKs forbid a downward or second event per workout (`total_level_after BETWEEN total_level_before AND 1485`, `UNIQUE (source, source_workout_id, schema_version)`), and `push_delivery` hangs off `game_event`. A correction therefore needs its own table and its own delivery path (Task 8).
- Session drops roll from the processor's injected `dropRoll()` closure and persist `roll` and `chance` only on a win (`session_drop`); the losing rolls are not stored.
- `MigrationLedgerTests.expectedIdentifiers` ends at `v22-journey-gather`; `IronroadDatabase.registeredMigrationIdentifiers` is the truth the script and the test both read.

## Decisions

1. **`ScoringVersion` is a value, not an enum, with a registry.** `public struct ScoringVersion: Sendable, Equatable` carries `id: Int`, `lifting: LiftingXP.Constants`, `levelMultiplierCoefficient: Double` (`P = 1 + coefficient × (level/99)²`), `strengthExponent: Double?` (nil until S2 lands; `v2` sets 0.5 there), `skillsTakingLevelMultiplier: Set<Skill>`, `muscleMemory: MuscleMemory.Rules`, `decay: SkillDecay.Rules`, `cardio: CardioXP.Constants`. `ScoringVersion.v1` is exactly today's constants (`workingSetScale 100`, coefficient 0, no skills taking `P`, decay rules as shipped, cardio `mepScale 60`, prayer 60). `ScoringVersion.v2` is the grill's: `workingSetScale 250`, coefficient 9, `skillsTakingLevelMultiplier = Skill.lifting ∪ {.prayer, .flexibility}`, decay with prayer and flexibility at grace 7, half-life 21, floor 30, cardio `mepScale 50`, prayer 136. `ScoringVersion.registry: [Int: ScoringVersion]`, `current: ScoringVersion` (**Decision:** `v2` once Task 3 lands; `v1` before, so the branch is deployable at every task), and `supported(id:) -> ScoringVersion?`. `LiftingXP.Constants` gains nothing; the level multiplier is applied by the projection, not by `LiftingXP.calculate`, so `JourneyTests.baseSetXPIsUnscaledByLevel` stands.
2. **The raw stream is what ingest already writes, plus attribution and a version.** Migration `v23-scoring-version`: `workout_log.scoring_version INTEGER NOT NULL DEFAULT 1` and `workout_log.deleted_at DOUBLE NULL`; `derived_award.scoring_version INTEGER NOT NULL DEFAULT 1`; a new table `workout_exercise_attribution (user_id TEXT NOT NULL, workout_id TEXT NOT NULL, exercise_index INTEGER NOT NULL, skill TEXT NOT NULL, share DOUBLE NOT NULL, PRIMARY KEY (user_id, workout_id, exercise_index, skill), FOREIGN KEY (workout_id, exercise_index) REFERENCES workout_exercise (workout_id, exercise_index))` written at ingest from `AdaptedWorkout`'s attribution, and **backfilled in the migration** for existing rows from `workout_set_xp` ratios (share = the skill's XP over the set's total XP on the first scored set of that exercise; an exercise with no scored set gets no rows and replays as unscored, which is what it was). A new table `session_drop_roll (user_id, workout_id, entry_index INTEGER, roll DOUBLE CHECK (roll >= 0 AND roll < 1), PRIMARY KEY (user_id, workout_id, entry_index))` stores every unit roll ingest draws (the seven table entries, the fragment-set pick, the clue-scroll roll, in that order) so a re-roll at a corrected size reuses them. A `projection_run (id INTEGER PRIMARY KEY AUTOINCREMENT, user_id TEXT NOT NULL, reason TEXT NOT NULL CHECK (reason IN ('hevy_edit','hevy_delete','weigh_in','rescore','dev_replay')), from_workout_id TEXT, started_at DOUBLE NOT NULL, finished_at DOUBLE NOT NULL, workouts_replayed INTEGER NOT NULL, levels_changed_json TEXT NOT NULL)` table records every run, including one that changed nothing (**Assumption**, for audit).
3. **The projection is a pure fold in `IronroadCore`.** `Projection.replay(stream: [ProjectionEntry], versions: ScoringVersion.Registry, evaluateDecayThrough: Date) -> ProjectionState`. A `ProjectionEntry` is one of `.workout(WorkoutEntry)` (id, occurredAt, scoringVersion, exercises with sets, per-exercise attribution, the terminal Energy multiplier or `nil` while pending, `bodyMassKilograms` once S2 lands, `deleted: Bool`) or `.derivedAward(DerivedAwardEntry)` (id, occurredAt, scoringVersion, `[Skill: Double]` base XP, source). Entries are sorted by `(occurredAt, id)`; the fold keeps, per skill, cumulative earned XP, granted XP, muscle-memory XP, peak earned XP, and per exercise the `LiftingXP.RollingBest`. For each workout entry it runs `LiftingXP.calculate` with the entry's version's `lifting` constants and the bests so far, applies attribution, multiplies each skill's XP by `P` (**the level before this entry**, under that version's coefficient, only for skills in `skillsTakingLevelMultiplier`), applies the Energy multiplier (zero while pending, as today's SQL does), computes the muscle-memory bonus from the pre-entry total and peak, and emits `XPEvent(workoutID, skill, xp, kind: .earned)`, `MuscleMemoryEvent`, `SetXP` rows and the updated bests. A deleted workout emits nothing and updates nothing. For a derived-award entry it applies `P` to the skills that take it and emits its events. After the fold it emits decay events by evaluating `SkillDecay.amountToRemove` at every UTC day boundary from the earliest entry to `evaluateDecayThrough`, exactly as `SQLiteSkillDecayStore.evaluate` does today, so the existing nightly service and the projection produce byte-identical rows (**this is the path-independence property**). It emits `MovePointAward(workoutID, points)` per terminal workout entry as `Journey.movePoints(baseSessionXP:multiplier:)` over the entry's base set XP (before `P`, after Energy), and per derived award over its base XP.
4. **Materialisation rewrites projection tables from the first changed entry forward, in one transaction.** `SQLiteProjectionStore.replay(from anchor: ProjectionAnchor, reason:, now:, for user:)` where the anchor is a date (the earliest changed entry's `occurredAt`) reads the whole stream for the user (the projection needs the running state before the anchor; **Decision:** replay the whole stream every time and diff, because a two-year account is about 10,000 sets and milliseconds of arithmetic, and a partial fold is a second implementation to keep honest), then inside `database.writer.write`: delete `xp_event` rows where `kind = 'earned'` and `occurred_at >= anchor` (granted rows are lamps and stay), delete `muscle_memory_event`, `workout_set_xp` and `skill_decay_event` rows at or after the anchor, insert the projection's rows, upsert `rolling_best` to the projection's final state, and insert the `projection_run` row. `xp_award` markers are never touched: they are the claims that ingest happened. Read the totals before and after to build `levels_changed_json` and, when any level moved, hand the change to Task 8's correction writer inside the same transaction.
5. **Triggers.** A `workout_revision` of kind `edited` re-fetches the workout from Hevy through the existing processor with a new `reingest(workoutID:)` entry point that rewrites that workout's raw rows (`workout_exercise`, `workout_set`, `workout_exercise_attribution`, `workout_log.title/started_at/ended_at`) without touching `xp_award`, stamps the workout's `scoring_version` to **the version it already carried** (an edit is not a re-score), and replays from its date with reason `hevy_edit`. A `deleted` revision sets `workout_log.deleted_at` and replays with `hevy_delete`. `WorkoutReconciliationService` calls these after `record`. A body-mass change (S2) calls replay with `weigh_in`. `ironroad-server rescore --to <version>` (Task 9) stamps every workout and award of the user to that version and replays with `rescore`; there is no production route for it.
6. **Move Points may go negative.** `Journey.balance` already folds awards minus spends into an `Int`; remove any clamp at zero, let `GET /journey` report the negative figure, and make `POST /journey/spend` answer `409 insufficient_balance` while `balance < cost`. Nothing else changes; thousandths arrive in G7.
7. **Unopened drops re-roll; opened drops never.** After a replay, for each replayed workout whose `session_drop` rows are all unopened (or absent), recompute `SessionDropTable.default.roll(baseWorkoutXP:unitRolls:)` with the stored `session_drop_roll` values (or, for a workout that predates v23, a `SeededStream(seed: FNV1a64.hash(user), name: "drops:<workoutID>")`, stored on first use), delete the unopened rows and insert the new wins. A workout with any opened row is skipped entirely (**Decision:** a bundle is opened as a whole). The Barbell and pets are never re-rolled (world state).
8. **A correction is its own event.** Migration `v24-correction-event`: `correction_event (event_id TEXT PRIMARY KEY, user_id TEXT NOT NULL, cause TEXT NOT NULL CHECK (cause IN ('hevy_edit','hevy_delete','weigh_in','rescore')), source_workout_id TEXT, occurred_at DOUBLE NOT NULL, created_at DOUBLE NOT NULL, content_version INTEGER NOT NULL CHECK (content_version > 0), title TEXT NOT NULL, body TEXT NOT NULL, skills_json TEXT NOT NULL, seen_at DOUBLE)` and `correction_push_delivery` with the same lease columns as `push_delivery` but referencing `correction_event`. One row per replay that moved any level (**not** per skill), copy in the shape "You changed Monday's bench press; Chest is 58, Triceps 41" for `hevy_edit`, "Monday's bench press was removed; Chest is 57" for `hevy_delete`, "Your weight changed; Chest is 58" for `weigh_in`, "Scoring was re-run; …" for `rescore`, from a `CorrectionContentV1` catalogue that passes the copy scan. `GET /outcomes?state=unseen` lists corrections beside outcomes with `"kind": "correction"`; `POST /outcomes/{eventID}/seen` accepts either. Push delivery reuses `PushDeliveryService`'s worker through a second outbox conforming to the same `NotificationOutbox` protocol (**Decision:** a second table rather than a rebuild of `push_delivery`'s foreign key, because a rebuild of the busiest notification table for one new kind is the riskier migration; record the rejected rebuild). The iPhone's banner aggregation ("largest level-up shown, the rest counted") is Xcode-gated and belongs to N1.
9. **`P` lands here.** `pr-level-multiplier`'s whole content is Decision 3's "multiply by `P` at the level before this entry"; `ScoringVersion.v2.levelMultiplierCoefficient = 9`. The calibration test in Task 3 models a five-day lifter and asserts decision 27's milestones.

## Wire and schema summary

```
v23-scoring-version:
  ALTER TABLE workout_log ADD COLUMN scoring_version INTEGER NOT NULL DEFAULT 1;
  ALTER TABLE workout_log ADD COLUMN deleted_at DOUBLE;
  ALTER TABLE derived_award ADD COLUMN scoring_version INTEGER NOT NULL DEFAULT 1;
  CREATE TABLE workout_exercise_attribution (...);   -- backfilled from workout_set_xp
  CREATE TABLE session_drop_roll (...);
  CREATE TABLE projection_run (...);
v24-correction-event:
  CREATE TABLE correction_event (...);
  CREATE TABLE correction_push_delivery (...);

GET  /journey                     -> {balance (may be negative), position, regionID, spendable (0 while negative)}
POST /journey/spend               -> 409 insufficient_balance while balance < cost
GET  /outcomes?state=unseen       -> items gain "kind": "outcome" | "correction"; a correction carries cause, sourceWorkoutID, skills [{skill, levelBefore, levelAfter}]
POST /outcomes/{eventID}/seen     -> accepts a correction event id
POST /dev/projection/replay       -> {fromWorkoutID?: String, reason: "dev_replay"}  (QA server only)
ironroad-server rescore --to <n>  -> stamps and replays; prints the projection_run row; exits
```

## File structure

- Create: `Sources/IronroadCore/ScoringVersion.swift`, `Sources/IronroadCore/Projection.swift`, `Sources/IronroadCore/CorrectionContent.swift`, `Sources/IronroadPersistence/SQLiteProjectionStore.swift`, `Sources/IronroadPersistence/SQLiteCorrectionStore.swift`, `Sources/IronroadServer/ProjectionService.swift`, `Sources/IronroadServer/Rescore.swift`, `Sources/IronroadQA/QADevProjectionReplay.swift`.
- Modify: `Sources/IronroadPersistence/Database.swift` (v23, v24), `SQLiteStores.swift` (ingest writes attribution, version and rolls; `readTotals` unchanged), `SQLiteStoreSet.swift`, `Sources/IronroadServer/Stores.swift` (`ProjectionStore`, `CorrectionStore`), `ServerStores.swift`, `ServerComposition.swift`, `ScoringWorkoutProcessor.swift` (stamp the version; store the unit rolls; `reingest`), `WorkoutReconciliation.swift` (call the triggers), `WebhookRouter.swift` (journey 409; outcomes kinds), `Sources/IronroadCore/Journey.swift` (no clamp), `Sources/ironroad-server/Entrypoint.swift` (`rescore` subcommand), `Sources/ironroad-qa-server/Entrypoint.swift` (the dev route), `Sources/ironroad-qa/*` (`projection replay`, `send --edit`).
- Tests: `Tests/IronroadCoreTests/ScoringVersionTests.swift`, `ProjectionTests.swift`, `CalibrationTests.swift`, `CorrectionContentTests.swift`; `Tests/IronroadPersistenceTests/SQLiteProjectionStoreTests.swift`, `SQLiteCorrectionStoreTests.swift`, `MigrationLedgerTests.swift` (+2), `DatabaseTests.swift` (table pins); `Tests/IronroadServerTests/ProjectionServiceTests.swift`, `ReconciliationTriggerTests.swift`, `JourneyRouteTests.swift` (+2), `OutcomeRouteTests.swift` (+3), `ProductionRouterDevRoutesTests.swift` (+1), `RescoreTests.swift`; `Tests/IronroadQATests/QADevProjectionReplayTests.swift`, `QACommandLineTests.swift` (+3).

---

### Task 1: `ScoringVersion` registry

**Files:** create `Sources/IronroadCore/ScoringVersion.swift`, `Tests/IronroadCoreTests/ScoringVersionTests.swift`.

**Interfaces.** Produces:
```swift
public struct ScoringVersion: Sendable, Equatable {
    public let id: Int
    public let lifting: LiftingXP.Constants
    public let levelMultiplierCoefficient: Double
    public let strengthExponent: Double?
    public let skillsTakingLevelMultiplier: Set<Skill>
    public let muscleMemory: MuscleMemory.Rules
    public let decay: SkillDecay.Rules
    public let cardio: CardioXP.Constants
    public static let v1: ScoringVersion
    public static let v2: ScoringVersion
    public static var current: ScoringVersion   // v1 until Task 3's Step 5 flips it
    public static let registry: [Int: ScoringVersion]
    public static func supported(id: Int) -> ScoringVersion?
    public func levelMultiplier(forLevel level: Int) -> Double   // 1 + coefficient × (level/99)²
}
```

- [ ] **Step 1: Write the failing tests.** `ScoringVersionTests`: `v1IsTodaysConstants` (every field equals the shipped `.default` of its type, coefficient 0, no skills take `P`); `v2IsTheGrills` (workingSetScale 250, coefficient 9, prayer 136, mepScale 50, prayer and flexibility decay 7/21/30, lifting decay unchanged 21/28/12, cardio decay 7/28/25, `skillsTakingLevelMultiplier == Set(Skill.lifting) ∪ [.prayer, .flexibility]`); `levelMultiplierShape` (v2: 1.0 at 1, 3.31 ± 0.01 at 50, 10.0 at 99; v1: 1.0 everywhere); `registryResolvesEveryVersionAndRefusesUnknown`; `currentIsRegistered`.
- [ ] **Step 2: Run them; expect "cannot find 'ScoringVersion' in scope".**
- [ ] **Step 3: Implement** `ScoringVersion.swift` with `v1`, `v2`, `registry`, `supported`, `levelMultiplier`. `SkillDecay.Rules` needs an initialiser that takes the prayer and flexibility group rules explicitly if it does not already expose one; add it without changing `.default`.
- [ ] **Step 4: Run `./scripts/test.sh --filter ScoringVersionTests`; read the count; all pass.**
- [ ] **Step 5: Commit** "ScoringVersion: v1 is today, v2 is the grill".

---

### Task 2: Migration `v23-scoring-version` and the stamped ingest

**Files:** modify `Database.swift`, `SQLiteStores.swift` (`commit`, `writeWorkoutHistory` caller), `ScoringWorkoutProcessor.swift`, `SQLiteDerivedAwardStore.swift`; tests `MigrationLedgerTests`, `DatabaseTests`, `SQLiteStoresTests` (+3), `SQLiteDerivedAwardStoreTests` (+1).

**Interfaces.** `WorkoutScoreStore.commit` gains `scoringVersion: Int`, `attribution: [Int: [Skill: Double]]` (by exercise index) and `unitRolls: [Double]`; the seven-overload ladder gains one rung and the extension fallbacks default the new arguments (`ScoringVersion.current.id`, `[:]`, `[]`) so test doubles keep compiling. `DerivedAwardStore.record` gains `scoringVersion: Int`.

- [ ] **Step 1: Failing tests.** `MigrationLedgerTests.expectedIdentifiers` gains `"v23-scoring-version"`; `DatabaseTests` pins the three new tables and the three new columns (`PRAGMA table_info`). `SQLiteStoresTests.commitStampsTheCurrentVersion`; `SQLiteStoresTests.commitWritesAttributionAndRolls` (one row per exercise-skill share; nine roll rows in entry order); `SQLiteStoresTests.migrationBackfillsAttributionFromSetXP` (seed a pre-v23 shape by inserting `workout_set_xp` rows directly, run the migration, assert shares of 1.0 and 0.33 ± 0.001 for a primary-plus-secondary exercise). `SQLiteDerivedAwardStoreTests.recordStampsVersion`.
- [ ] **Step 2: Run; expect the ledger mismatch and the missing-column failures.**
- [ ] **Step 3: Implement.** The migration (no `ADD COLUMN … CHECK`; the `reason` CHECK lives in `CREATE TABLE projection_run`). The backfill runs in the migration in SQL: for each `(workout_id, exercise_index)` take the lowest `set_index` with `SUM(xp) > 0` and insert `share = xp / SUM(xp)` per skill. In `ScoringWorkoutProcessor.processSerially`, draw the unit rolls into an array once (the seven entries, the fragment pick, the clue roll) and pass both the rolls and `adapted.attributionsByExerciseIndex` to `commit` with `ScoringVersion.current.id`; in `SQLiteWorkoutScoreStore.commit` write `workout_log.scoring_version`, the attribution rows after `writeWorkoutHistory`, and the roll rows after `writeSessionDrops`. Derived awards stamp `derived_award.scoring_version`.
- [ ] **Step 4: Run `./scripts/test.sh --filter "MigrationLedgerTests|DatabaseTests|SQLiteStoresTests|SQLiteDerivedAwardStoreTests"`; all pass; then the full suite; record the count.**
- [ ] **Step 5: Commit** "v23-scoring-version: stamp every workout and award, keep attribution and the unit rolls".

---

### Task 3: The pure projection and the level multiplier

**Files:** create `Sources/IronroadCore/Projection.swift`, `Tests/IronroadCoreTests/ProjectionTests.swift`, `Tests/IronroadCoreTests/CalibrationTests.swift`; modify `ScoringVersion.swift` (`current = .v2` in Step 5).

**Interfaces.**
```swift
public enum ProjectionEntry: Sendable, Equatable { case workout(WorkoutEntry), derivedAward(DerivedAwardEntry) }
public struct WorkoutEntry: Sendable, Equatable {
    public let id: String; public let occurredAt: Date; public let scoringVersion: Int
    public let exercises: [LiftingXP.Exercise]          // attribution already on each exercise
    public let energyMultiplier: Double?                // nil while pending
    public let bodyMassKilograms: Double?               // nil until S2
    public let deleted: Bool
}
public struct DerivedAwardEntry: Sendable, Equatable { id, occurredAt, scoringVersion, xpBySkill: [Skill: Double], source: String }
public struct ProjectionState: Sendable, Equatable {
    public let xpEvents: [ProjectedXPEvent]             // workoutID, skill, xp, kind, occurredAt
    public let muscleMemoryEvents: [ProjectedMuscleMemoryEvent]
    public let setXP: [ProjectedSetXP]                  // workoutID, exerciseIndex, setIndex, skill, xp
    public let decayEvents: [ProjectedDecayEvent]       // skill, evaluatedDay, xpRemoved
    public let rollingBests: [String: LiftingXP.RollingBest]
    public let movePointAwards: [ProjectedMovePointAward]
    public let totals: [Skill: SkillTotals]             // the same struct /skills uses
}
public enum Projection {
    public static func replay(stream: [ProjectionEntry], versions: [Int: ScoringVersion], evaluateDecayThrough: Date) throws -> ProjectionState
}
```

- [ ] **Step 1: Failing tests.** `ProjectionTests`: `replayIsDeterministic` (two runs over a 40-entry synthetic stream give equal states); `replayIsPathIndependent` (whole stream equals the state from a checkpoint fold, implemented as "replay the stream truncated at entry k, then the full stream, and compare the rows dated at or after k"); `v1EntriesMatchTodaysScoring` (a v1 stream reproduces the XP `LiftingXP.calculate` + today's attribution give, to 1e-9, with no `P`); `levelMultiplierUsesTheLevelBeforeTheEntry` (a v2 skill at exactly the level-50 threshold gets 3.31× on the next entry, not 10×); `prayerAndFlexibilityTakePUnderV2AndCardioDoesNot`; `pendingEnergyContributesNothing`; `deletedWorkoutContributesNothingAndBestsIgnoreIt`; `mistypedWeightCorrected` (decision 4's story: a 300 kg set inflates later `I` to 0.286; the corrected stream returns them to 0.679 ± 0.001 and the XP to within one unit of a stream that never had the error); `stampedVersionWins` (a v1 entry after a v2 entry still scores at 100); `decayEventsMatchTheNightlyService` (the projection's decay rows for a 60-day gap equal what `SkillDecay.amountToRemove` yields day by day); `derivedAwardsBankMovePoints`; `muscleMemoryPaysBelowAHeldPeak`. `CalibrationTests.fiveDayLifterMaxesInFiveYears`: a modelled stream (five sessions a week, each muscle 1.4 times, five working sets near 85 per cent with a rolling best that rises 1 per cent a week for the first two years and plateaus, `v2`, Energy 1.0) reaches level 80 at 1.1 ± 0.15 years, 90 at 2.5 ± 0.3, 99 at 5.0 ± 0.5; `CalibrationTests.specialistMaxesInTwoPointThree` (one muscle three times a week: 99 at 2.3 ± 0.3). The exact modelled progression is a named fixture builder in the test file, not a magic number.
- [ ] **Step 2: Run; expect "cannot find 'Projection'".**
- [ ] **Step 3: Implement `Projection.replay`.** Sort entries; fold; reuse `LiftingXP.calculate` per workout with the version's constants and the bests so far; attribution from the entry; `P` from `ScoringVersion.levelMultiplier(forLevel:)` at the pre-entry level from the running total (earned + granted + muscle memory − decay so far, through `LevelCurve`); Energy multiplier; `MuscleMemory.bonus` with the running total and peak; decay via `SkillDecay.amountToRemove` per skill per UTC day after the last entry that fed the skill; Move Points via `Journey.movePoints`. Throw on a version the registry does not know.
- [ ] **Step 4: Run `--filter "ProjectionTests|CalibrationTests"`; iterate until the calibration lands inside its tolerances; if it cannot, stop and record the achieved figures in the commit rather than widening the tolerance.**
- [ ] **Step 5: Flip `ScoringVersion.current` to `.v2`**; run `ScoringVersionTests` and the full suite; any test that pinned a level under the old base (e.g. `JourneyTests` tables, `SkillsRouteTests` fixtures) is updated with the reason in the commit, never deleted.
- [ ] **Step 6: Commit** "Projection: the pure fold under stamped versions; P = 1 + 9(L/99)²; base 250".

---

### Task 4: `SQLiteProjectionStore` and the world-state guarantee

**Files:** create `Sources/IronroadPersistence/SQLiteProjectionStore.swift`, `Tests/IronroadPersistenceTests/SQLiteProjectionStoreTests.swift`; modify `Stores.swift` (`ProjectionStore` protocol), `SQLiteStoreSet.swift`, `ServerStores.swift`.

**Interfaces.**
```swift
public enum ProjectionReason: String, Sendable { case hevyEdit = "hevy_edit", hevyDelete = "hevy_delete", weighIn = "weigh_in", rescore, devReplay = "dev_replay" }
public struct ProjectionRunReceipt: Sendable, Equatable { runID: Int64, workoutsReplayed: Int, levelsChanged: [Skill: (before: Int, after: Int)] }
public protocol ProjectionStore: Sendable {
    func replay(fromDate anchor: Date?, reason: ProjectionReason, now: Date, for user: UserID) async throws -> ProjectionRunReceipt
}
```

- [ ] **Step 1: Failing tests.** `SQLiteProjectionStoreTests`: `replayReproducesIngestExactly` (ingest three workouts through `SQLiteWorkoutScoreStore.commit`, snapshot `xp_event`, `muscle_memory_event`, `workout_set_xp`, `rolling_best`; replay from nil; the rows are equal set-wise, ids aside); `replayFromAnchorLeavesEarlierRowsUntouched`; `worldStateNeverReplays` (seed one row in each of `journey_spend`, `journey_node_event`, `journey_gather`, `fight`, `bag_item`, `pile_item`, `shop_transaction`, `skill_pet`, an opened `session_drop`; replay; every row byte-identical, asserted table by table with a comment naming decision 4); `grantedXPSurvives` (a lamp's `granted` row stays); `xpAwardMarkersSurvive`; `projectionRunRowWrittenEvenWhenNothingChanged`; `secondUserUntouched`; `totalsBeforeAndAfterAreReported`.
- [ ] **Step 2: Run; expect "cannot find 'SQLiteProjectionStore'".**
- [ ] **Step 3: Implement.** Read the stream (`workout_log` joined to exercises, sets and attribution, plus `derived_award`, plus the terminal Energy multiplier per workout, ordered), build entries, call `Projection.replay`, then the one write transaction of Decision 4. Wire into `SQLiteStoreSet` and `ServerStores` (optional field, as every store after `workoutOutcomes`).
- [ ] **Step 4: Retire the old grep.** Delete the sentence and any test asserting `UPDATE xp_event|DELETE FROM xp_event` is absent (grep the tests and `HANDOVER.md`; the handover edit is Task 2 of the pivot plan, but the test is yours); the replacement guarantee is `worldStateNeverReplays`. Say so in the commit.
- [ ] **Step 5: Run the filter, then the full suite; record the count. Commit** "SQLiteProjectionStore: rewrite the projection tables from an anchor; the world never replays".

---

### Task 5: Move Points may go negative; unopened drops re-roll

**Files:** modify `Sources/IronroadCore/Journey.swift`, `SQLiteJourneyStore.swift`, `WebhookRouter.swift` (`POST /journey/spend`), `SQLiteProjectionStore.swift` (the re-roll step), `SQLiteSessionDropStore.swift`; tests `JourneyTests` (+2), `JourneyRouteTests` (+2), `SQLiteProjectionStoreTests` (+3).

- [ ] **Step 1: Failing tests.** `JourneyTests.balanceMayGoNegative` (awards 3, spends 5 → −2); `JourneyRouteTests.spendRefusedWhileNegative` (409 `insufficient_balance`, `spendable` 0, `balance` −2 in `GET /journey`); `SQLiteProjectionStoreTests.unopenedDropsRerollWithStoredRolls` (a workout whose stored rolls won a lamp at 900 XP loses it at 300 XP and regains it at 900); `openedBundleIsNeverTouched`; `preV23WorkoutRerollsFromASeededStreamAndStoresIt`.
- [ ] **Step 2: Run; expect the clamp and the missing re-roll to fail them.**
- [ ] **Step 3: Implement** per Decisions 6 and 7. The re-roll runs inside the replay transaction after the projection rows are written, using the projection's per-workout base XP.
- [ ] **Step 4: Filter, full suite, count. Commit** "Move Points may go negative; unopened drops re-roll at the corrected size".

---

### Task 6: Triggers — reconciliation edits and deletes replay

**Files:** modify `ScoringWorkoutProcessor.swift` (`reingest(workoutID:)`), `WorkoutReconciliation.swift` (`WorkoutReconciliationService` calls the processor and the projection after `record`), `SQLiteStores.swift` (`rewriteRawRows`), `ServerComposition.swift`; create `Sources/IronroadServer/ProjectionService.swift` (a thin actor that serialises replays behind the scoring gate), `Tests/IronroadServerTests/ReconciliationTriggerTests.swift`, `ProjectionServiceTests.swift`.

- [ ] **Step 1: Failing tests.** `ReconciliationTriggerTests.editedRevisionReingestsAndReplays` (a fixture workout scored at 100 kg, then a Hevy fetch returning 110 kg with a later `updated_at`; after the pass, `workout_set.weight_kg` is 110, the `xp_event` for that workout changed, the `xp_award` row is the original, `projection_run.reason = 'hevy_edit'`); `deletedRevisionMarksAndReplays` (`workout_log.deleted_at` set; the workout's `xp_event` rows gone; the award marker kept; later workouts' bests recomputed without it); `unscoredRevisionDoesNothing`; `editKeepsTheStampedVersion` (a v1 workout edited after `current` became v2 is still v1); `ProjectionServiceTests.replaysAreSerialisedWithScoring` (a replay and an ingest interleave without a torn state, using the existing `ScoringSerializationGate`).
- [ ] **Step 2: Run; expect the service to record and stop.**
- [ ] **Step 3: Implement** per Decision 5. A Hevy fetch failure during reingest logs and leaves the revision recorded for the next pass (never raises out of the service).
- [ ] **Step 4: Filter, full suite, count. Commit** "A Hevy edit re-ingests and replays; a delete marks and replays".

---

### Task 7: The QA affordance

**Files:** create `Sources/IronroadQA/QADevProjectionReplay.swift`, `Sources/ironroad-qa/ProjectionCommands.swift`, `Tests/IronroadQATests/QADevProjectionReplayTests.swift`; modify `Sources/ironroad-qa-server/Entrypoint.swift`, `Sources/IronroadQA/QACommandLine.swift`, `Sources/ironroad-qa/Entrypoint.swift`, `QAServerClient.swift`, `SendCommands` (the `send` command gains `--edit <set-index> --weight <kg>`), `Tests/IronroadQATests/QACommandLineTests.swift`, `Tests/IronroadServerTests/ProductionRouterDevRoutesTests.swift`, `docs/operations/qa-rig.md`.

- [ ] **Step 1: Failing tests.** `QACommandLineTests` (+3: `projection replay`, `projection replay --from <workoutID>`, `send <fixture> --edit 3 --weight 110`); `QADevProjectionReplayTests` (the route replays and returns the receipt; 401 without the secret; 400 on an unknown workout); `ProductionRouterDevRoutesTests` (+1: `/dev/projection/replay` is 404 in production).
- [ ] **Step 2: Run; expect the grammar and the route to be missing.**
- [ ] **Step 3: Implement.** `send --edit` rewrites the fixture's named set weight before posting through the real webhook with the same workout id and a later `updated_at`, which is exactly what a Hevy edit looks like to reconciliation; the dev route calls `ProjectionStore.replay(reason: .devReplay)`. Add "Correcting a session" to `docs/operations/qa-rig.md` beside *Reaching a level*: `send full-body-a`, `send full-body-a --edit 3 --weight 300`, watch the level, `send full-body-a --edit 3 --weight 100`, watch it return.
- [ ] **Step 4: Filter, full suite, count. Commit** "ironroad-qa projection replay and send --edit: the mistyped-weight story in two commands".

---

### Task 8: The correction event and its notification

**Files:** modify `Database.swift` (`v24-correction-event`); create `Sources/IronroadCore/CorrectionContent.swift`, `Sources/IronroadPersistence/SQLiteCorrectionStore.swift`, `Tests/IronroadCoreTests/CorrectionContentTests.swift`, `Tests/IronroadPersistenceTests/SQLiteCorrectionStoreTests.swift`; modify `SQLiteProjectionStore.swift` (write the correction inside the replay transaction when any level moved), `Stores.swift` (`CorrectionStore`), `WebhookRouter.swift` (outcomes list and seen), `PushDeliveryService.swift` (a second outbox), `MigrationLedgerTests`, `OutcomeRouteTests` (+3), `PushDeliveryServiceTests` (+1).

- [ ] **Step 1: Failing tests.** `CorrectionContentTests`: one body per cause; every string passes `FightCopyPolicy.violations` except the skill display names it deliberately carries (subtract them the way `ClueScrollsTests` does); `neverNamesATrainingAction`. `SQLiteCorrectionStoreTests`: `replayThatMovesALevelWritesOneCorrection` (three skills moved, one row, `skills_json` lists three); `replayThatMovesNothingWritesNoCorrection`; `seenIsMonotonic`. `OutcomeRouteTests`: `unseenListsCorrectionsWithKind`; `seenAcceptsACorrectionID`; `correctionCarriesCauseAndSkills`. `PushDeliveryServiceTests.correctionOutboxIsDrainedByTheSameWorker`.
- [ ] **Step 2: Run; expect the ledger mismatch and the missing table.**
- [ ] **Step 3: Implement** per Decision 8. The correction writer is called by `SQLiteProjectionStore.replay` with the before/after totals; content version 1; the outbox row per active registration mirrors `push_delivery`'s intent creation.
- [ ] **Step 4: Filter, full suite, count. Commit** "Corrections: one event per replay that moved a level, in the inbox and the outbox, naming the cause".

---

### Task 9: The named re-score

**Files:** create `Sources/IronroadServer/Rescore.swift`, `Tests/IronroadServerTests/RescoreTests.swift`; modify `Sources/ironroad-server/Entrypoint.swift` (a `rescore --to <version>` subcommand that opens the database, runs, prints the receipt as JSON and exits 0; refuses an unknown version with `EX_USAGE`), `docs/operations/production-runbook.md` (a section "Re-scoring history", when it is allowed: a named, announced one-off when a formula proves wrong; the command; that it writes one correction event with cause `rescore`).

- [ ] **Step 1: Failing tests.** `RescoreTests.stampsEveryWorkoutAndAwardThenReplays`; `RescoreTests.refusesUnknownVersion`; `RescoreTests.writesOneCorrectionWithCauseRescore`; `RescoreTests.isIdempotent` (running twice leaves the second run with zero level changes).
- [ ] **Step 2: Run; expect "cannot find 'Rescore'".**
- [ ] **Step 3: Implement.** `Rescore.run(to:database:user:now:)`; the entrypoint parses `rescore --to 2` before any server start and never opens a listener.
- [ ] **Step 4: Filter, full suite, count. Commit** "ironroad-server rescore --to <version>: the announced one-off".

---

### Task 10: Documents, release, pull request

- [ ] **Step 1:** README: the *Reconciliation* section gains "An `edited` or `deleted` revision now re-ingests and replays the projection (decision 4); a correction appears in the inbox and, when push is enabled, as one notification naming the cause"; the route list gains the outcome `kind`; the journey paragraph gains the negative balance. HANDOVER: a "**Projection.**" paragraph in the ingest material (what replays, what never does, the two migrations, the rescore command, the assumptions: whole-stream replay each time; a bundle opened as a whole; a no-change run still logged; the second outbox rather than a rebuild). `docs/operations/qa-rig.md`: the route table row for `/dev/projection/replay` and the recipe from Task 7.
- [ ] **Step 2:** Full suite; record the count in the commit. Release each node to `branch` with its test file as evidence, then to `merged` in the pull request. Republish the tree preview after every `claim.py` write.
- [ ] **Step 3: Commit** "Docs: the projection, the triggers, the rescore" and open the pull request against master with the count and every assumption listed.

## Acceptance criteria (the reviewer's checklist)

- `./scripts/test.sh --filter ProjectionTests` at least 12 tests; `CalibrationTests` at least 2 and inside their tolerances; `SQLiteProjectionStoreTests` at least 11; `ReconciliationTriggerTests` at least 4; `SQLiteCorrectionStoreTests` at least 3; `RescoreTests` at least 4; every new test seen failing once.
- `ProjectionTests.replayIsPathIndependent` and `decayEventsMatchTheNightlyService` hold; `SkillDecayServiceTests` unchanged and green.
- `SQLiteProjectionStoreTests.worldStateNeverReplays` names every table in the Global Constraints list.
- `grep -n "250\|9\b" Sources/IronroadCore/ScoringVersion.swift` shows the base and the coefficient only inside `v2`; `grep -rn "workingSetScale: 250" Sources` finds only that file.
- `MigrationLedgerTests` ends at `v24-correction-event`; `MigrationPortabilityTests` green.
- `ProductionRouterDevRoutesTests` proves `/dev/projection/replay` is 404 in production.
- `FightEngineTests.golden` unchanged; every fight suite green.
- `JourneyTests.baseSetXPIsUnscaledByLevel` still holds (the multiplier is the projection's, not `LiftingXP`'s).

## Rejected designs (record in the commits where the choice was made)

- **Applying `P` inside `LiftingXP.calculate`.** It would make set XP depend on the level, which Move Points and drops must not read, and it would break the pinned base-XP property. The projection is the one place that knows the level before an entry.
- **An incremental fold from the anchor.** A second implementation of the fold to keep honest, for milliseconds saved on a two-year account.
- **Rebuilding `game_event` to admit downward and second events.** A rebuild of the notification tables and their triggers for one new kind; a sibling table carries the same information with no risk to outcomes already delivered.
- **Re-scoring existing history to v2 automatically on deploy.** Decision 5 forbids silent re-scores; the named `rescore` command is the announcement.
- **Storing only the winning drop rolls.** A re-roll would then draw fresh luck; storing every unit roll makes the corrected size the only thing that changes.
