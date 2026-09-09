# Scoring Version and Projection — Implementation Plan (S1)

> **For agentic workers:** Continue the existing S1 implementation under the
> reviewed [S1-R repair contract](2026-09-08-s1-review-repair.md), using the
> coordinator's assigned worktree and independent review. The 2026-09-09
> amendments below supersede the original implementation sketches. Server
> work here does not own `Apps/`; the coordinator integrates the client work.

**Date:** 2026-09-07
**Punch card:** W2-S1 in `docs/superpowers/plans/2026-09-07-grill-workstreams.md`.
**Roadmap nodes:** `in-scoring-version`, `in-projection`, `pr-level-multiplier`, `wd-move-points-projection`, `it-drop-reroll`, `nt-rollback`. Claim `in-scoring-version` first; claim the next when its task starts; release each to `branch` when its tests pass and to `merged` in the pull request.
**Spec:** `docs/product/2026-09-06-grill-session-decisions.md`, decisions 4, 5, 24, 27, 29 and the *Consistency findings*; `docs/superpowers/plans/2026-09-06-grill-session-pivots.md`, *The architecture after the grill* §1 to §3 and *Plan S1*.
**Architect:** this document is the design. Choices are marked **Decision**; the ones Ollie may overturn are also marked **Assumption** and must be repeated in the commit message.

**Goal:** The raw workout stream becomes the only authoritative state and every figure derived from it (set XP, skill XP, levels, peaks, muscle memory, decay, Move Points) is a deterministic projection replayed under the scoring version stamped on each workout, so that a correction in Hevy, a weigh-in, or a named re-score changes levels honestly, with one notification naming the cause, and the world that was played stays played.

**Architecture:** A `ScoringVersion` registry in `IronroadCore` names every constant per version. A pure chronological `Projection.replay(stream:versions:evaluateDecayThrough:)` shares grading with ingestion. One writer transaction applies the changed source suffix, complete canonical decay rows and exact best-key set, then records the audit/correction. Late imports, durable edits/deletes, body-mass changes (S2) and a named rescore use that boundary. Played world rows stay unchanged; only unopened ordinary session rewards reroll from saved luck.

**Tech Stack:** Swift 6.1, GRDB 7, Hummingbird 2, Swift Testing. `./scripts/test.sh` on this Mac's Xcode toolchain; filtered runs by type name.

## Current implementation and review checklist — 2026-09-09

The detailed sequence below records the original task breakdown. This checklist
is the current completion record; historical test execution and fresh repairs
are distinguished in S1-R's HANDOFF NOTES. A checked implementation item is
branch evidence, not permission to deploy partial v2.

- [x] Tasks 1–4: preserve S1's reviewed registry/fold foundation and repair real
  processor/replay agreement, complete provenance, pre-Energy source amounts,
  pending/frozen rows, dated grants, historical modifiers, base awards, scoped
  best deletion and rollback. Source checkpoints: `2ddd1b2`, `02f0bd7`.
- [x] Task 5: consume pre-P bases; reconcile unopened rewards inside real
  ingestion/replay with saved nine-roll luck; preserve opened bundles and
  completed clue rewards. Checkpoints: `7f7fcd9`, `591c7cf`. Negative balances
  already existed; the final real-router acceptance proves correction after a
  spend leaves balance −2, position 5, spendable 0 and a further spend refused.
- [x] Task 6: apply durable edits/deletes through the same processor/gate,
  reread source revision in the writer, retry a stale canonical fetch, and
  preserve source stamps and original receipts. Checkpoint: `89196d1`.
- [ ] Task 7: coordinator owns QA replay/revision routes and CLI integration,
  authentication and production-absence gates in the integration checkout.
- [x] Task 8: immutable correction records with stable user/cause identity,
  tagged combined inbox/detail/seen and a second FK-backed outbox drained by
  the existing delivery worker. Checkpoints: `40fd59e`, `8e2abf6`, `479931a`.
- [x] Task 9 store: explicit named rescore, immutable client base/formula,
  target conflict, original-receipt retry and late-failpoint rollback through
  correction/operation insertion. `ProjectionMutationTests` is the real store proof.
- [ ] Task 9 CLI: coordinator owns command parsing before database/listener,
  EX_USAGE failures, operator documentation and the integrated gate.
- [x] Consistency repair: canonical nightly decay writes only changed decay
  rows; anchored replay reconciles the complete canonical decay output.
  `054ef89` and the following rule-scope test preserve versioned constants.
- [x] Task 10 plan reconciliation: authoritative amendments, implementations,
  test evidence and remaining gates are recorded here and in S1-R.
- [ ] Task 10 release: coordinator completes README/runbooks/HANDOVER, full
  macOS/Linux package and actual v33-upgrade rehearsal, Docker, project and
  phone/Watch gates with completed S2, then independent final review and PR.

The named operation is `rescore --to <id> --operation <stable-name>`, where the
name is 1–128 ASCII letters, digits, `.`, `_` or `-`. Same name/target returns the
original run, including its original level changes; another target conflicts.
An anonymous `reason: .rescore` replay is rejected before writes. QA uses the
existing raw webhook secret and domain seams; changing a stashed fixture alone
does not bypass the awarded-workout idempotency guard.

Workout schema 2 keeps nonnegative original workout-earned XP separate from a
full signed effective Stats before/after snapshot. Terminal schema 1 stays
byte-for-value unchanged; only unpublished pending shells are promoted at the
same ID inside finalization. Corrections are separate current-Stats changes,
never workout XP or loot. The tagged `items` field is additive to the legacy
`outcomes` array; both are selected from one deterministic page. Existing
workout detail/seen JSON remains compatible.

**Remaining formula gate:** complete S2's literal strength term and dated
provider before deploying v2. The old no-S calibration run is historical
evidence, not a final v2 release proof. Preserve literal constants and report
achieved milestones; do not widen tolerances or retune to force inaccurate
worked examples. Full S2 integration is coordinated outside this worktree.

## Global Constraints

- Nothing is ever taken from training that actually happened. A replay may lower a level only because the stream itself changed (an edit, a delete, a body-mass reading) or because a named re-score was requested.
- World state never replays: `journey_spend`, `journey_node_event`, `journey_gather`, `fight`, `bag_item`, `pile_item`, `shop_transaction`, `skill_pet`, `session_drop` rows with `opened_at`, `region_progress` (G2), sales (G7). A test enumerates these by name.
- Every workout and derived award carries a `scoring_version`; the projection reads it per row and never a global default.
- Migrations are additive: preserve v23, W1 v33 and other released migrations. S1 owns v24 and unreleased v34; S2 owns v25, registered after v34's parent rebuild. W6 owns v35. Reserved identifiers do not specify numeric execution order. Test an actual v33-applied database without v23/v24 as well as a fresh database, on macOS and Linux. Never redefine a released migration or scoring version.
- Every constant is a named field on a versioned struct with a `.v1` and `.v2`; never a literal at a call site.
- Every new table carries `user_id` and every predicate names it. `SingleOwnerUserResolver` stays the only place that decides the account.
- QA replay and the approved source-revision affordance call the same domain stores/processor, authenticated by the existing raw webhook secret. They grant no arbitrary XP and are absent from the production router. The coordinator owns their final integration tests and recipe.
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

1. **`ScoringVersion` is a value with an immutable registry.** v1 preserves shipped constants and P=1. Completed v2 uses the literal approved P/S/decay/cardio constants. Resolve the version once for a new source and retain its stamp on edits; only an explicit named rescore changes historical stamps. A partial v2 without S is not deployable. P is exactly `1 + 9 × (level/99)^2`: level 1 is 1.0009182736455464, level 50 is 3.2956841138659323 and level 99 is 10.
2. **Raw history plus explicit provenance is authoritative.** v23 retains version/deletion stamps, absolute attribution and nine saved unit rolls. No attribution backfill is valid: neither XP/SUM nor XP/MAX can recover the original shares. v34 records missing exercise type, every source set coordinate, initial effective load/mass and historical numeric modifiers separately from raw weight/reps/date. v1 reuses its recorded adaptation; v2 resolves raw load/type with the same dated mass as S. Missing complete input freezes recorded per-skill earned XP, raw bonus and source-coordinate trace independently; genuinely unknown historical adaptation refuses before mutation. Positive raw weight is not proof of effective load. See the reviewed R1 contract for the exact fields and supported historical limitation.
3. **One pure chronological fold shares grading with ingestion.** `Projection.replay(stream:versions:evaluateDecayThrough:)` interleaves workouts, derived awards and immutable dated grants using stable typed keys. Each skill is decayed through the source instant before snapshotting its level for P and total/peak for muscle memory. Base includes S and historical gear; progression is base × P. Raw muscle-memory bonus uses base before P/Energy. XP, bonus and set rows are all stored PRE-Energy; pending sources retain them while contributing zero effective XP. Recorded E is applied once to progression and raw bonus in the running total. Grants receive no P/S/E/bonus and never train grace. Derived client base/formula and server scoring version remain separate. Journey consumes explicit base before P and recorded Energy, never progression or bonus.
4. **One writer materializes the causal source suffix and complete canonical decay.** Read the full scoped stream inside the transaction; write affected nonfrozen source XP/bonus/trace and base awards, replace the user's exact best-key set (including absent-key deletion), and reconcile all canonical decay rows. A prior partial day may need a final checkpoint before the source anchor, so decay cannot retain an incompatible prefix. Preserve unchanged decay row IDs, amounts and timestamps. Nightly evaluation uses this same fold but writes only changed decay rows and one `decay_evaluation` audit when changed; identical evaluation adds no audit. Wholly legacy history retains its old evaluator; mixed unknown history refuses. Explicit no-change replays still return a new audit receipt. Capture true before totals before any mutation and commit source, projection, correction and applied marker together.
5. **Durable, shared triggers.** New late imports, edits/deletes and older pending Energy finalization use chronological suffix scoring in the existing processor/writer boundary. Reconciliation retries pending applications independently of the feed cursor and then applies newly recorded revisions. Fetch canonical Hevy data before the transaction, retain the original scoring version/gear context, compare the captured source revision inside the writer, and refetch on a race. Time edits anchor at the earlier old/new date. Failed fetch/apply remains durable for the next pass. Unscored discoveries belong to W6's common ingestion queue. S2 reading insertion and replay share the same writer and synchronous dated provider; no seven-day replay cutoff is valid.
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

- [ ] **Step 1: Write the failing tests.** `ScoringVersionTests`: `v1IsTodaysConstants` (every field equals the shipped `.default` of its type, coefficient 0, no skills take `P`); `v2IsTheGrills` (workingSetScale 250, coefficient 9, prayer 136, mepScale 50, prayer and flexibility decay 7/21/30, lifting decay unchanged 21/28/12, cardio decay 7/28/25, `skillsTakingLevelMultiplier == Set(Skill.lifting) ∪ [.prayer, .flexibility]`); `levelMultiplierShape` (v2: 1.0009182736455464 at 1, 3.2956841138659323 at 50, 10.0 at 99; v1: 1.0 everywhere); `registryResolvesEveryVersionAndRefusesUnknown`; `currentIsRegistered`.
- [ ] **Step 2: Run them; expect "cannot find 'ScoringVersion' in scope".**
- [ ] **Step 3: Implement** `ScoringVersion.swift` with `v1`, `v2`, `registry`, `supported`, `levelMultiplier`. `SkillDecay.Rules` needs an initialiser that takes the prayer and flexibility group rules explicitly if it does not already expose one; add it without changing `.default`.
- [ ] **Step 4: Run `./scripts/test.sh --filter ScoringVersionTests`; read the count; all pass.**
- [ ] **Step 5: Commit** "ScoringVersion: v1 is today, v2 is the grill".

---

### Task 2: Migration `v23-scoring-version` and the stamped ingest

**Files:** modify `Database.swift`, `SQLiteStores.swift` (`commit`, `writeWorkoutHistory` caller), `ScoringWorkoutProcessor.swift`, `SQLiteDerivedAwardStore.swift`; tests `MigrationLedgerTests`, `DatabaseTests`, `SQLiteStoresTests` (+3), `SQLiteDerivedAwardStoreTests` (+1).

**Interfaces.** `WorkoutScoreStore.commit` gains `scoringVersion: Int`, `attribution: [Int: [Skill: Double]]` (by exercise index) and `unitRolls: [Double]`; the seven-overload ladder gains one rung and the extension fallbacks default the new arguments (`ScoringVersion.current.id`, `[:]`, `[]`) so test doubles keep compiling. `DerivedAwardStore.record` gains `scoringVersion: Int`.

- [ ] **Step 1: Failing tests.** `MigrationLedgerTests.expectedIdentifiers` gains `"v23-scoring-version"`; `DatabaseTests` pins the three new tables and the three new columns (`PRAGMA table_info`). `SQLiteStoresTests.commitStampsTheCurrentVersion`; `SQLiteStoresTests.commitWritesAttributionAndRolls` (one row per exercise-skill share; nine roll rows in entry order); `SQLiteStoresTests` and migration fixtures prove that pre-v23 rows gain no guessed attribution; complete provenance and frozen/refusal cases are covered in S1-R. `SQLiteDerivedAwardStoreTests.recordStampsVersion`.
- [ ] **Step 2: Run; expect the ledger mismatch and the missing-column failures.**
- [ ] **Step 3: Implement.** The migration (no `ADD COLUMN … CHECK`; the `reason` CHECK lives in `CREATE TABLE projection_run`). Do not backfill attribution from stored XP. Persist actual absolute adapter shares for newly ingested sources and keep unknown historical inputs explicit. In `ScoringWorkoutProcessor.processSerially`, draw the unit rolls into an array once (the seven entries, the fragment pick, the clue roll) and pass both the rolls and `adapted.attributionsByExerciseIndex` to `commit` with `ScoringVersion.current.id`; in `SQLiteWorkoutScoreStore.commit` write `workout_log.scoring_version`, the attribution rows after `writeWorkoutHistory`, and all nine roll rows before causal projection/drop reconciliation. Derived awards stamp `derived_award.scoring_version`.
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

- [ ] **Step 1: Failing tests.** `ProjectionTests`: `replayIsDeterministic` (two runs over a 40-entry synthetic stream give equal states); `replayIsPathIndependent` (whole stream equals the state from a checkpoint fold, implemented as "replay the stream truncated at entry k, then the full stream, and compare the rows dated at or after k"); `v1EntriesMatchTodaysScoring` (a v1 stream reproduces the XP `LiftingXP.calculate` + today's attribution give, to 1e-9, with no `P`); `levelMultiplierUsesTheLevelBeforeTheEntry` (a v2 skill at exactly the level-50 threshold gets 3.2956841138659323× on the next entry, not 10×); `prayerAndFlexibilityTakePUnderV2AndCardioDoesNot`; `pendingEnergyContributesNothing`; `deletedWorkoutContributesNothingAndBestsIgnoreIt`; `mistypedWeightCorrected` (decision 4's story: a 300 kg set inflates later `I` to 0.286; the corrected stream returns them to 0.679 ± 0.001 and the XP to within one unit of a stream that never had the error); `stampedVersionWins` (a v1 entry after a v2 entry still scores at 100); `decayEventsMatchTheNightlyService` (the projection's decay rows for a 60-day gap equal what `SkillDecay.amountToRemove` yields day by day); `derivedAwardsBankMovePoints`; `muscleMemoryPaysBelowAHeldPeak`. `CalibrationTests.fiveDayLifterMaxesInFiveYears`: a modelled stream (five sessions a week, each muscle 1.4 times, five working sets near 85 per cent with a rolling best that rises 1 per cent a week for the first two years and plateaus, `v2`, Energy 1.0) reaches level 80 at 1.1 ± 0.15 years, 90 at 2.5 ± 0.3, 99 at 5.0 ± 0.5; `CalibrationTests.specialistMaxesInTwoPointThree` (one muscle three times a week: 99 at 2.3 ± 0.3). The exact modelled progression is a named fixture builder in the test file, not a magic number.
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

- [ ] **Step 1: Failing tests.** `JourneyTests.balanceMayGoNegative` (awards 3, spends 5 → −2); `JourneyRouteTests.spendRefusedWhileNegative` (409 the existing `insufficient_move_points` code, `spendable` 0, `balance` −2 in `GET /journey`); `SQLiteProjectionStoreTests.unopenedDropsRerollWithStoredRolls` (a workout whose stored rolls won a lamp at 900 XP loses it at 300 XP and regains it at 900); `openedBundleIsNeverTouched`; `preV23WorkoutRerollsFromASeededStreamAndStoresIt`.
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

**Current coordinator-owned contract:** `POST /dev/projection/replay`
accepts optional `fromWorkoutID` and reason `dev_replay`; the scoped public
history read resolves the anchor and an unknown ID is 400. The approved
`POST /dev/projection/revision` accepts `{workoutID, revisionID, kind}` with
kind `updated` or `deleted`, calls the actual processor with cause
`qa-revision:<revisionID>`, and returns `{applied, run}`. Both use the existing
raw webhook secret, return 401 without it, and are absent in production.
`send --edit` alone only changes the stashed payload; an already awarded ID
still obeys webhook idempotency. The revision affordance is what exercises
actual edit/delete processing in the closed-loop QA recipe.

**Files:** create `Sources/IronroadQA/QADevProjectionReplay.swift`, `Sources/ironroad-qa/ProjectionCommands.swift`, `Tests/IronroadQATests/QADevProjectionReplayTests.swift`; modify `Sources/ironroad-qa-server/Entrypoint.swift`, `Sources/IronroadQA/QACommandLine.swift`, `Sources/ironroad-qa/Entrypoint.swift`, `QAServerClient.swift`, `SendCommands` (the `send` command gains `--edit <set-index> --weight <kg>`), `Tests/IronroadQATests/QACommandLineTests.swift`, `Tests/IronroadServerTests/ProductionRouterDevRoutesTests.swift`, `docs/operations/qa-rig.md`.

- [ ] **Step 1: Failing tests.** `QACommandLineTests` (+3: `projection replay`, `projection replay --from <workoutID>`, `send <fixture> --edit 3 --weight 110`); `QADevProjectionReplayTests` (the route replays and returns the receipt; 401 without the secret; 400 on an unknown workout); `ProductionRouterDevRoutesTests` (+1: `/dev/projection/replay` is 404 in production).
- [ ] **Step 2: Run; expect the grammar and the route to be missing.**
- [ ] **Step 3: Implement.** Keep fixture editing distinct from source-revision application. The QA replay route calls the shared projection; the revision route calls actual reingest/delete with a stable cause. Add the authenticated correction recipe to `docs/operations/qa-rig.md`, including both the fixture change and revision call; verify retries do not create another correction.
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

**Current store seam:**
`SQLiteProjectionStore.rescore(toScoringVersion:operationID:now:for:)` validates
version/name, stamps the source rows, folds history, writes one level-changing
correction and saves the operation's original run ID in a single transaction.
`ProjectionMutationTests` includes a failpoint at the final operation insert;
failure restores stamps, source base, projection, audit, correction and world
rows. Exact retry returns that original run; changed target conflicts. The
coordinator's CLI validates before opening the database or listener.

**Files:** create `Sources/IronroadServer/Rescore.swift`, `Tests/IronroadServerTests/RescoreTests.swift`; modify `Sources/ironroad-server/Entrypoint.swift` (a `rescore --to <version> --operation <stable-name>` subcommand that opens the database, runs, prints the receipt as JSON and exits 0; refuses an unknown version with `EX_USAGE`), `docs/operations/production-runbook.md` (a section "Re-scoring history", when it is allowed: a named, announced one-off when a formula proves wrong; the command; that it writes one correction event with cause `rescore`).

- [ ] **Step 1: Failing tests.** `RescoreTests.stampsEveryWorkoutAndAwardThenReplays`; `RescoreTests.refusesUnknownVersion`; `RescoreTests.writesOneCorrectionWithCauseRescore`; `RescoreTests.isIdempotent` (same operation and target returns the original receipt without another run or correction; a changed target conflicts).
- [ ] **Step 2: Run; expect "cannot find 'Rescore'".**
- [ ] **Step 3: Implement.** The entrypoint parses `rescore --to 2 --operation version-2-review`, validates both fields before opening the database, then calls the shared store seam; it never opens a listener.
- [ ] **Step 4: Filter, full suite, count. Commit** "ironroad-server rescore --to <version>: the announced one-off".

---

### Task 10: Documents, release, pull request

- [ ] **Step 1:** README: the *Reconciliation* section gains "An `edited` or `deleted` revision now re-ingests and replays the projection (decision 4); a correction appears in the inbox and, when push is enabled, as one notification naming the cause"; the route list gains the outcome `kind`; the journey paragraph gains the negative balance. HANDOVER: a "**Projection.**" paragraph in the ingest material (what replays, what never does, the two migrations, the rescore command, the assumptions: whole-stream replay each time; a bundle opened as a whole; a no-change run still logged; the second outbox rather than a rebuild). `docs/operations/qa-rig.md`: the route table row for `/dev/projection/replay` and the recipe from Task 7.
- [ ] **Step 2:** Full suite; record the count in the commit. Release each node to `branch` with its test file as evidence, then to `merged` in the pull request. Republish the tree preview after every `claim.py` write.
- [ ] **Step 3: Commit** "Docs: the projection, the triggers, the rescore" and open the pull request against master with the count and every assumption listed.

## Acceptance criteria (the reviewer's checklist)

- Run the actual suite names recorded in S1-R's checkpoint commands, including `ScoringReplayAgreementTests`, `ProjectionMutationTests`, `SQLiteCanonicalDecayTests` and the correction/outbox suites; zero selected tests is a failed gate. Preserve meaningful RED logs and distinguish inherited evidence from new execution. Calibration must run against completed S2 with explicit assumptions and achieved milestones; an unmet target remains visible and never justifies changing the literal constants or widening tolerances.
- `ProjectionTests.replayIsPathIndependent` and `decayEventsMatchTheNightlyService` hold; `SkillDecayServiceTests` unchanged and green.
- `SQLiteProjectionStoreTests.worldStateNeverReplays` names every table in the Global Constraints list.
- `grep -n "250\|9\b" Sources/IronroadCore/ScoringVersion.swift` shows the base and the coefficient only inside `v2`; `grep -rn "workingSetScale: 250" Sources` finds only that file.
- `MigrationLedgerTests` includes preserved v23/v33 plus v34/v24 and the integrated S2 v25; actual v33-before-v23 upgrade, foreign-key integrity and Linux portability are green.
- `ProductionRouterDevRoutesTests` proves `/dev/projection/replay` is 404 in production.
- `FightEngineTests.golden` unchanged; every fight suite green.
- `JourneyTests.baseSetXPIsUnscaledByLevel` still holds (the multiplier is the projection's, not `LiftingXP`'s).

## Rejected designs (record in the commits where the choice was made)

- **Applying `P` inside `LiftingXP.calculate`.** It would make set XP depend on the level, which Move Points and drops must not read, and it would break the pinned base-XP property. The projection is the one place that knows the level before an entry.
- **An incremental fold from the anchor.** A second implementation of the fold to keep honest, for milliseconds saved on a two-year account.
- **Rebuilding `game_event` to admit downward and second events.** A rebuild of the notification tables and their triggers for one new kind; a sibling table carries the same information with no risk to outcomes already delivered.
- **Re-scoring existing history to v2 automatically on deploy.** Decision 5 forbids silent re-scores; the named `rescore` command is the announcement.
- **Storing only the winning drop rolls.** A re-roll would then draw fresh luck; storing every unit roll makes the corrected size the only thing that changes.
