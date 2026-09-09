# S1-R — Repair ingestion and projection agreement

> **For agentic workers:** This is a later punch card in the Hevy-to-levels
> programme. Implement its mini tasks in order, with an implementer and an
> independent reviewer at each checkpoint. Tick implementation checkboxes only
> with passing evidence committed alongside the code. This archival document
> does not claim that the repairs are built or that S1 is complete.

**Date:** 2026-09-08. **Status:** server repairs and final focused acceptance complete 2026-09-09; combined S2/client/full release gates remain coordinator-owned.
**Archive node:** `qa-hevy-loop-plan`. **Implementation nodes:**
`in-scoring-version`, `in-projection`, `pr-level-multiplier`, and
`wd-move-points-projection`, claimed by the coordinator when their work starts.
**Goal:** A workout ingested and then replayed with unchanged inputs and the same
scoring version has the same set XP, skill XP, bests and progression totals.
**Architecture:** Reuse S1's registry, pure fold and SQLite materialiser. Repair
their input contract and connect ingestion to the same versioned calculation;
keep world state separate from calculated state.
**Stack:** Swift, GRDB, Hummingbird and the existing test harness; no new package
dependency is planned.

Independent W1 immediate-finalisation and W2 phone work can proceed against
master while this card waits. Their successful development is not the release
gate. The first real workout-only release still requires reviewed S1, S2's
strength term and body-mass input, the approved scoring version, and the closed
loop acceptance proof. This card authorises no v1 production shortcut and no
deployment of S1's partial v2.

## Read first and recover the existing work

- [S1 implementation plan](2026-09-07-scoring-version-and-projection.md).
- [S2 implementation plan](2026-09-07-strength-term-and-body-mass.md).
- [Grill decisions](../../product/2026-09-06-grill-session-decisions.md), especially
  decisions 4, 5, 6, 24, 27 and 35.
- [Pivot plan](2026-09-06-grill-session-pivots.md), its architecture and S1/S2
  contracts; `HANDOVER.md` and `docs/lessons-learned.md`.

The reviewed source belongs to branch `s1-projection`, originally based on
`75dd70a39a8bffd90a007a510f1a5aadc02c306c`. Task 3's final reviewed commit is
`709c97342e85adc4e23f84eb939353e76d607d72`. Task 4's implementation is
`2472c9bbe4b0ec4ca44bc13d610ed04ba5633390`; review range is
`709c973..2472c9b`. Branch tip at inspection was roadmap commit
`e7d325453331d044c5f8734fb268bebc65687f8f`.

All `Sources/` and `Tests/` references below refer to **commit `2472c9b`**, even
where the defect originated in an earlier task. Those paths need not yet exist
on master. Read a historical file with `git show 2472c9b:<path>`; line references
are evidence locations, not instructions to patch a newer file by line number.

The previous session's ignored records were read under
`.superpowers/sdd/2026-09-07-scoring-version-and-projection/`: `progress.md`,
`constraints.md`, `decisions.md`, `task-3-brief.md`, `task-4-brief.md` and
`task-4-report.md`. Their load-bearing facts and rulings are archived here so a
later worker does not require that local directory.

## Exact review provenance

| Checkpoint | Recorded evidence | Meaning today |
|---|---|---|
| Task 1 | `fd97321`; ledger records review clean | Registry exists on the branch. |
| Task 2 | `c6554dc`, `5bf0e9d`, then `255ae96`; ledger records review clean after fixes | Version stamps, absolute attribution and rolls exist; the attempted attribution backfill was removed. |
| Task 3 | `48f1e68`, `bd2e498`, then `709c973`; ledger records review clean after two fix rounds | Pure fold and calibration exist. Historical review is not a guarantee against the integration defects below. |
| Task 4 | `2472c9b`; implementer reported a demonstrated RED, 9 passing focused tests, then 1,826 tests in 203 suites; coordinator's ledger records an independent full-suite rerun | Test evidence belongs to that previous session. Its planned independent task review was not dispatched after the owner asked that session to stop launching agents. |
| This review, 2026-09-08 | Source and diff inspection by the `review_s1` subagent, including callers, tests and ignored ledger | **Needs fixes.** Seven findings below. No tests, builds, database replay, production access or file changes were performed during that review. It supplies no new passing execution evidence. |

Task 4's five changed files were `SQLiteProjectionStore.swift`,
`SQLiteStoreSet.swift`, `ServerStores.swift`, `Stores.swift`, and
`SQLiteProjectionStoreTests.swift`, under their existing source/test modules.
Tasks 5–10 were **not started** according to the ledger. This review does not
silently promote them to complete.

## Controller rulings recovered from the ignored ledger

These are the earlier controller's recorded rulings, not fresh owner decisions.
They supersede contradictory instructions in the original S1 plan. Preserve the
intent while repairing representations that fail it.

| Ruling | Durable instruction and reason |
|---|---|
| Decay before an entry | Advance a touched skill's decay to the entry's instant before reading its level for `P` or its total for muscle memory. The final pass covers the remaining time. Computing all decay after scoring overstates the level after a layoff. |
| Formula wins over rounded example | At level 50, `1 + 9 × (50/99)^2 = 3.295684113865931`. The original plan's `3.31` is a rounding error; the ledger accepted `3.30 ± 0.01`. Keep the formula, not the incorrect example. |
| Absolute attribution | Write the adapter's shares without normalising: primary `1.0`, with each secondary `0.33` on top. Multiple mapped muscles can combine into one skill. |
| No inferred attribution backfill | Both XP/SUM and XP/MAX recovery were rejected. An unmapped primary can leave all shares at `0.33`; a primary and secondary can combine to `1.33`. Existing XP cannot identify the original absolute shares. |
| Frozen historical workouts | A workout with no persisted attribution is replayed from its recorded XP until an explicit Hevy re-ingest supplies actual attribution. Preserve its set coordinates and recorded awards; it must still contribute to later bests and running state. Never guess attribution or silently re-score it when a new default ships. |
| Frozen-rule ambiguity to settle in R1 | The old brief says both “no … muscle memory … beyond what is recorded” and that muscle-memory and decay events are computed normally from running totals. It also describes recorded XP as final, while the actual SQLite rows are pre-Energy. Do not copy that ambiguity into a new schema. R1 must distinguish preserved stored rows from their effective contribution to the fold, and record the treatment of existing bonus rows. |
| Muscle-memory pricing, ruling A | Price the raw bonus on base XP **before `P` and Energy**. Apply the same Energy multiplier to that bonus as to the session's XP; do not multiply the bonus by `P`. This follows the existing `writeAward`/read-projection ordering. |
| Version stamp, ruling B | The version a processor stamps must describe the calculation it actually performed. Resolve it once and use its rules. `bd2e498` fixed the independent lifting-constant default; finding F1 shows that applying only the base constant is still insufficient. |
| Shared types, ruling C | `SkillTotals` and `XPKind` moving from Server to Core is accepted: Core cannot depend on Server, and the fold and `/skills` require the same meaning. |
| Energy column semantics | The fold's `ProjectedMuscleMemoryEvent.xpBonus` is post-Energy; SQLite's `muscle_memory_event.xp_bonus` is pre-Energy and is multiplied at read time. Task 4 was required to undo the factor on write-back. A shared divisor expression is not a substitute for a nonzero round-trip test. |
| QA fallback | If the QA fixture stash cannot serve the Hevy events feed, S1 Task 7 may add a QA-only re-ingest route that rereads the fixture and replays, with a production-absence test. It is a replay affordance, not an XP grant or arbitrary state-write route. The route remains unbuilt here. |
| Scope and guard replacement | Shared `IngestCopy` strings belong to S4 and must survive integration. The old “no UPDATE/DELETE of xp_event” grep was retired by decision 4; the replacement is explicit world-state preservation tests. |

The earlier calibration run reported level 80 at 1.151 years, 90 at 2.452,
99 at 4.932, and specialist 99 at 2.301. Those are historical results from
`CalibrationTests` before S2's strength term, not fresh measurements or proof of
the final formula. Do not widen tolerances to accept a changed result.

## Blocking source findings and required regression cells

### F1 — Ingestion does not apply the v2 level multiplier

`Sources/IronroadServer/ScoringWorkoutProcessor.swift:616` selects
`ScoringVersion.current`, calculates with its lifting constants, then commits
`result.xpBySkill` at line 721 without applying `P`.
`Sources/IronroadCore/Projection.swift:450` does apply `P` at the pre-entry level.
`ScoringVersion.swift:100` sets `current` to v2. Thus a no-change replay can alter
an ordinary award. This is an integration defect in the earlier Task 3 path
made observable by Task 4, not a claim that all faulty lines were added by 2472c9b.

`Tests/IronroadPersistenceTests/SQLiteProjectionStoreTests.swift:311` explicitly
pins the round-trip fixture to v1 and commits manually calculated fixtures
instead of going through the processor. Its passing result cannot detect F1.

### F2 — Replay substitutes raw Hevy weight for effective bodyweight load

`SQLiteProjectionStore.swift:613` requires `workout_set.weight_kg` and uses it as
the lifting load. History intentionally records `set.weightKg` in
`ScoringWorkoutProcessor.swift:877`. Ingestion instead uses
`Sources/HevyKit/HevyExerciseType.swift:77`: reps-only work uses body mass,
weighted bodyweight uses body mass plus added weight, and assisted work uses
body mass minus assistance. Nil logged weight is valid for some scored sets.
Replay can abort on those rows or calculate different bests and XP.

Persist the missing adaptation inputs and reuse `resolveLoad`. S2's dated
body-mass provider remains the authority for the approved version; a stored
historical adaptation value must not become a competing “current body mass”
snapshot. Exercise type, historical effective load and S2's recomputable input
have different jobs and must be named separately in R1.

### F3 — Replaying while Energy is pending removes the source awards

`SQLiteProjectionStore.swift:119` deletes materialised rows before inserting
fold output. `Projection.swift:487` omits pending set rows, and line 612 omits
zero-valued XP events. The stored award marker survives. Later Energy
finalisation reads `xp_event` in
`Sources/IronroadPersistence/SQLiteWorkoutOutcomeFinalizer.swift:386` and 419;
it does not recreate lost scoring rows. Preserve the underlying pre-Energy
awards while their visible contribution is pending, or make finalisation
atomically rematerialise them. New neutral-immediate workouts do not remove the
need to handle migrated pending rows.

### F4 — Frozen set indices are interpreted as merged array indices

`SQLiteProjectionStore.swift:476` constructs frozen rows with original database
`exercise_index` and `set_index`. Its writer at line 161 treats these as positions
in the merged and filtered exercise/set arrays. Repeated template occurrences
or a skipped set can therefore move XP to another source set or cause
`unmappedProjectedSet`. Frozen rows need their original coordinates unchanged;
only newly calculated rows need the reverse mapping. The old frozen regression
uses one exercise and one set at index zero (`SQLiteProjectionStoreTests:886`).

### F5 — Deleting the last exercise occurrence leaves a stale rolling best

`SQLiteProjectionStore.swift:217` upserts projected bests but never removes keys
missing from the result. Deleting the only workout containing an exercise
leaves its denominator available to the next ingestion. Replace the replayed
user's best set transactionally, including removal of absent keys, and preserve
other users' keys.

### F6 — Grants and historical equipment effects are absent from fold inputs

`Projection.swift:309` states that grants are excluded and `granted` remains
zero. Preserving the grant row physically does not preserve its effect on a
later workout's level, peak, decay or muscle-memory calculation. Read grants as
immutable inputs without rewriting them or treating them as training that
resets grace. In addition, `ScoringWorkoutProcessor.swift:622` applies equipped
XP modifiers, while the replay input has no historical modifier record. A
later replay must not remove an earned modifier or substitute today's equipment.
Freeze genuinely unreconstructible history; do not invent old modifier values.

### F7 — Journey reads XP including P as if it were base XP

Task 4 writes per-set progression XP with `P` included, but
`Sources/IronroadPersistence/SQLiteJourneyStore.swift:425` sums that same column
as `base_xp`. `Projection.movePointAwards` is not materialised or consumed by
that reader. Decision 3 requires Move Points before `P`, after Energy; S2's
strength term is part of the base. Persist an unambiguous base award and make
the existing journey reader consume it. New map, fight and economy screens are
outside this repair.

| Regression cell / proposed test name | Concrete required result |
|---|---|
| F1 `processorReplayMatchesStampedVersion` | Real processor → SQLite → replay under v1 and the completed release version: equal per-set/per-skill XP and totals, including a prior high-level skill and derived awards that take `P`. Validate the stored version, not only the XP. |
| F2 `bodyweightReplayUsesAdaptedLoad` | Cover `weight_reps`, `reps_only`, `bodyweight_weighted`, `bodyweight_assisted`, including nil/zero added weight and zero assistance. Stored history still shows original Hevy values; replay and ingest bests/XP agree. At configured 100 kg, nil reps-only weight resolves to 100 kg, +20 kg to 120 kg, and 20 kg assistance to 80 kg. Reuse these explicit inputs in the test fixture. |
| F3 `pendingReplayThenFinalizePreservesAward` | Ingest pending → replay → finalise to `applied` or `neutralUnavailable`: progression appears once with the correct amount; set detail and outcome match; another replay and duplicate delivery award nothing twice. |
| F4 `frozenCoordinatesRoundTrip` | A frozen workout repeats a template and has a skipped set before a scored set. Original coordinate keys and XP survive exactly; no remapping failure. Include non-neutral historical Energy to prove stored versus effective amounts. |
| F5 `deletedLastOccurrenceRemovesBest` | Delete the only instance, replay, then ingest that exercise again: its best starts from the surviving stream; a second user's best remains unchanged. |
| F6 `immutableGrantsParticipateInReplay` | Grant before a workout affects that workout's level/peak correctly; grant after it does not. Grant rows retain identity, value and time, and do not reset training grace. |
| F6 `historicalModifierSurvivesReplay` | Workout with an active equipment effect replays identically after equipment changes; a workout without it does not acquire today's effect. Legacy missing-input cases preserve recorded awards. |
| F6 `nonzeroMuscleMemoryRoundTrips` | Train, advance decay, then return below the held peak. Force a nonzero bonus and a non-neutral Energy multiplier; live, replay and read totals agree without double scaling. |
| F7 `movePointsExcludeLevelMultiplier` | Hold identical base inputs and terminal Energy at levels 1, 50 and 99: progression follows `P`; Move Points do not. After S2, changing the strength term changes the base award on both paths. |
| Shared `replayPreservesWorldAndOtherUser` | Exact rows remain for `xp_award`, immutable grants, `journey_spend`, `journey_node_event`, `journey_gather`, `fight`, `bag_item`, `pile_item`, `shop_transaction`, `skill_pet` and opened `session_drop`; add `region_progress` if present on the integration base. |
| Shared `replayFailureRollsBack` | Unknown version, malformed required adaptation input or an injected late write failure leaves all calculated rows, bests and audit state unchanged. Empty history and a no-change replay produce a valid audit receipt. |

These are requirements for tests to add, not assertions that tests with these
names exist today. Expected totals must be derived from explicit fixture inputs
and independently checked, never copied from the implementation under test.

## Write contract for the repair

There is no new user control, confirmation copy, HTTP route or operator command
in S1-R. Production ingest and existing finalisation retain their entrypoints;
replay remains the existing internal store interface until S1's later trigger
and QA tasks connect it. Allocation caps do not apply to this recalculation.

| Trigger / state | Action and keys | Stale state, failure and batch behaviour | Proof |
|---|---|---|---|
| `POST /webhooks/hevy` → processor; unawarded workout | Read canonical inputs, score the stamped version, commit raw trace, award and secondary rows together. Keep the existing workout-ID/kind award claim and user scope; per-set keys remain source exercise/set/skill coordinates. | The existing scoring gate covers dependent reads and commit. Duplicate delivery follows the existing claim repair path; a failed transaction publishes no partial award. One workout per ingest. | F1/F2 plus duplicate-delivery tests. |
| `ProjectionStore.replay(fromDate:reason:now:for:)`; ordinary, frozen, pending or deleted input | Read the entire user's canonical stream in the transaction; replace calculated rows from the anchor and the final best set. Preserve award claims and world records. Keys are workout/skill/kind, workout/source coordinates/skill, and user/skill/decay day. | Serialize against scoring; reread inputs inside the transaction. Failure rolls back the complete rewrite. Batch only that user's chronological stream. Repeating a replay has identical calculated state; a fresh `projection_run` audit ID is intentional and is never an XP idempotency key. | F3–F7 and both shared tests. |
| Existing Energy finalisation; `pending` → `applied` or `neutralUnavailable` | Award source rows remain available, or reconstruction occurs in the same finalisation transaction. Reuse the existing workout outcome identity and event/delivery keys. | Reread terminal status before writing. A duplicate finalisation cannot award or notify twice. Preserve user scope and do not overwrite a terminal historical Energy decision. | F3 and nonzero muscle-memory regression. |

## Mini tasks

### R1 — Reconcile the branch and record the scoring-data contract

- [x] Create an isolated integration worktree from the then-current fetched
  master; preserve the old `s1-projection` ref and its commit history. Integrate
  its reviewed foundation and Task 4 for repair. Do not use a shared stash.
- [x] Recheck `Database.registeredMigrationIdentifiers` on master before
  numbering new migrations. At review time local master `793ba2e` ended at v22;
  this is evidence, not a reserved migration number. Preserve master's shared
  copy changes in `HevyKit`, Core and tests.
- [x] In this document, record the exact raw/adapted input fields, base/final XP
  outputs, source-coordinate representation, frozen-row treatment, grant and
  modifier inputs, and version policy agreed with S2. S2's live dated provider
  remains authoritative for its average. Reject unknown versions and malformed
  required inputs at the shared boundary; never fall back silently.
- [x] Have an independent reviewer check that contract against F1–F7 before
  schema/code work. Commit the integration and contract checkpoint. This is an
  implementation-design task, not a request to reconsider the approved formula.

#### Reviewed R1 contract (2026-09-09)

The coordinator preserved `s1-projection` at `e7d3254`, created the isolated
`codex/scoring-replay-repairs` fork, and merged fetched master by content in
`5cbf658`. This preserves S1's foundation and W1/W2. Independent reviewer
`review_s1` checked and approved this contract against the source before repair
code. The post-merge focused baseline executed **43 tests in 7 suites**, all
passing; those existing tests do not close F1–F7.

| Boundary | Required meaning |
|---|---|
| Raw history | Existing workout date, source exercise/set indices, raw logged weight, repetitions and set kind remain authoritative. A nil logged weight is valid bodyweight input. Absolute attribution remains primary 1.0 plus each secondary 0.33, including combined shares. |
| Missing provenance | Additive **v34** records a versioned `workout_scoring_input` document per user/workout: source coordinates, exercise type, effective load and body mass at ingestion, and historical numeric modifiers by exercise/skill. This supplies missing provenance, not a second copy of raw weight/reps/date. Every raw set is represented; nil effective load records initial adapter omission, while included sets can subsequently be skipped by the scorer. |
| Raw versus effective load | For new v1 inputs, replay uses recorded `effectiveLoadAtIngest`; for complete v2 inputs, resolve raw load/type through `HevyKit.resolveLoad` using the same dated body mass that prices S. Recorded load/mass are immutable ingestion audit, never a v2 cache. Unknown versions and malformed required inputs throw before writes. |
| One calculation | The shared Core workout scorer is called by both `ScoringWorkoutProcessor` and the fold. It calculates versioned lifting/set factors and S, applies recorded numeric equipment modifiers, then P at every skill's pre-entry effective level. Snapshot all those levels before crediting any skill in that entry. Derived-award ingestion and replay share analogous grading; client `formula_version` and server `scoring_version` retain distinct meanings. |
| Explicit outputs | `unmodifiedBaseXP` includes versioned lifting factors, absolute attribution and S. `baseXPBeforeP` additionally includes historical equipment/session factors. `progressionXPBeforeEnergy = baseXPBeforeP × P`. `rawMuscleMemoryBonus` is priced on `baseXPBeforeP` and pre-entry total/peak; it never takes P. None of these stored outputs includes Energy. |
| Materialisation | `xp_event.xp` and `workout_set_xp.xp` are progression before Energy; `muscle_memory_event.xp_bonus` is the raw bonus. Persist them directly, without multiplying then dividing Energy. Effective running contribution is `E × (progression + bonus)`; pending E is zero but underlying rows, valid training/grace and bests remain. |
| Base awards | v34 also materialises per-workout pre-P/pre-Energy adjusted base for Journey and unmodified base for loot. Move Points apply recorded E once, never P or muscle memory. Gear keeps its existing exclusion from loot odds. Frozen v1 can use authoritative recorded earned XP as adjusted base because P=1; an unavailable old v2 base stays explicitly unavailable, never divided by a guessed P. |
| Frozen records | Missing complete provenance freezes awards even where v23 attribution exists. Preserve authoritative per-skill earned rows, raw bonus rows and original-coordinate set rows separately; never infer one from another. Apply recorded E once only when folding their effective contribution. Never reprice frozen P/S/bonus. |
| Immutable grants | Grants are separate dated inputs with stable identities. They affect total and earned-plus-granted peak at/after their date, receive no P/S/E/bonus, and do not reset training grace. Typed stable sort keys distinguish grants, derived awards and workouts sharing an instant or textual ID. |
| Bests and coordinates | Merging repeated templates is an internal calculation detail with an explicit inverse coordinate map. Frozen rows retain their original keys. A replay transaction replaces the user's complete best-key set, including removing the last deleted exercise, without touching another user's bests. |
| Version policy | An edit keeps its recorded version. Registry entries describe the complete calculation actually applied; a default change never re-stamps history. Only a named historical rescore changes stamps. Partial v2 remains undeployable until reviewed S2 completes it. |

**Supported historical limitation.** Before v34, history did not retain exercise
type or effective load. Even a positive logged weight may be added weight or
assistance, so it cannot establish that historical input. When replay needs
such unknown context, throw `missingHistoricalAdaptation` before mutation and
leave XP, bonuses, source coordinates, bests and audit state intact. Do not seed
the fold with today's `rolling_best`. Exact frozen tests must carry explicitly
proven adaptation context; an independent regression proves refusal without it.
Canonical re-ingest with newly established dated mass is an intentional audited
correction under the stamped version, not proof of the missing old mass. The
release rehearsal must identify affected legacy rows before enabling replay.

**S2 seam.** The dated average is the literal approved mean over
`(workoutDate − 7 days, workoutDate]`, otherwise the latest earlier reading,
otherwise configured fallback. One pure calculation and synchronous SQLite
reader serve both the transaction and the asynchronous provider wrapper;
never enter the database asynchronously from its writer transaction. The same
resolved mass supplies bodyweight load and S. A reading at day 10 can change a
day-30 workout through last-known fallback, and downstream bests/P can propagate
further. Replay the complete causal suffix from the reading, with full prior
context; the old S2 “at most a week” claim is superseded, not its averaging rule.

**Write/identity contract.** New late imports, edits, deletes, weigh-ins and
named rescores share scoring ownership and reread dependencies in the writer
transaction. External fetch precedes that transaction. Raw mutation, projection,
correction and applied-revision marker commit together. A time-changing edit
anchors at `min(oldDate, newDate)`. Terminalising earlier pending Energy also
requires causal suffix replay before publishing its outcome, preserving the
terminal Energy decision and already-published historical game events. Correction
events have their own durable user/cause identity (source revision, mass reading
or named rescore), independent of a fresh `projection_run` audit ID. Retrying one
cause cannot mint a second correction or repeat world effects. Empty/no-change
replays still receive an audit receipt. The existing physical award key remains
`(workout_id, kind)`; user scope does not widen that key.

**Migration ownership.** Preserve v23; S1 owns v24 corrections and v34 repair,
S2 owns v25, W1's v33 is already on master, W6 owns v35, final-level notifications
own v36, and F1 starts at v37.
Test an actual database with v33 applied and v23/v24 absent as well as a fresh
database; reserved identifiers do not imply numeric execution order. The final
Linux rehearsal must cover that upgrade. World rows stay byte-identical except
the explicitly approved unopened-bundle reroll in S1 Task 5.

### R2 — Prove and repair ingestion/replay agreement

- [x] Add the F1 and F2 regressions through `ScoringWorkoutProcessor` and
  `SQLiteWorkoutScoreStore`, showing their failures before the fix.
- [x] Update `ScoringWorkoutProcessor`, `Projection`, `ScoringVersion`, the raw
  trace writer and `SQLiteProjectionStore` reader to consume the R1 contract.
  Add additive schema support in `Database.swift` and migration tests where
  required. Reuse `resolveLoad`, absolute attribution and one versioned
  calculation; preserve history's original Hevy display values.
- [x] Wire the calculation at the production ingest call site, not only in a
  helper test. Verify derived-award scoring and no-change replay use the same
  version meaning. Run the focused gate below, record the test count and commit.

### R3 — Repair pending, frozen and deleted materialisation

- [x] Add F3, F4 and F5 regressions for lost pending awards, source coordinates
  and absent best keys. Retain the archived defect provenance and distinguish
  it from the fresh runtime RED commands recorded in HANDOFF NOTES.
- [x] Repair `SQLiteProjectionStore` and the existing Energy-finalisation
  transaction as the R1 contract requires. Replace absent bests for the replayed
  user. Preserve source coordinates and frozen amounts without inferred shares.
- [x] Run the focused gate and record equal results after two replays, duplicate
  finalisation, a failure rollback and a second-user fixture. Commit.

### R4 — Preserve historical inputs and separate base awards

- [x] Add F6/F7 regressions, including the nonzero bonus that Task 4 omitted.
  Record the fresh Move Point RED before its reader repair; prove real
  historical gear and nonzero bonus through two subsequent replays.
- [x] Read immutable grants and historical modifiers through the R1 input
  contract; preserve their physical rows. Update `Projection`, the ingest trace
  writer and `SQLiteProjectionStore` together.
- [x] Materialise the pre-`P` base award and consume it in
  `SQLiteJourneyStore.readAwards`. Do not change world spends or opened rewards.
- [x] Run the focused gate, check `/skills`, workout detail and existing journey
  payloads through their actual read stores, and commit the checkpoint.

### R5 — Independent review, integration evidence and handoff

- [ ] Run every full gate below against the final integration commit. Record
  command, commit, exit status, test counts and output tail. A zero-test filter
  is a failed verification, and old S1 logs are not current evidence.
- [ ] Independent reviewer checks F1–F7, the write matrix and preservation table
  against source and fresh test output. Record any still-open item explicitly;
  do not label Task 4 complete while one remains.
- [x] Update S1's tracked checklist and superseded backfill/column semantics to
  match the implementation. Carry this document and its evidence with the code.
- [ ] **RUNBOOK DELTA:** no new operator interface is planned. Record additive
  migration/rehearsal results and the continued no-deploy release gate in
  `docs/operations/production-runbook.md` and the implementation PR. The later
  S1 rescore/QA commands keep their own runbook tasks.
- [ ] Coordinator updates only nodes whose evidence moved, publishes the built
  roadmap/preview using the repository contract, and hands off to the remaining
  S1 and S2 cards. S1-R success is not full S1 or first-slice release success.

## Verification commands

Focused iteration, using existing suite type names that the new tests extend:

```sh
./scripts/test.sh --filter 'ScoringWorkoutProcessorTests|ScoringPersistenceIntegrationTests|SQLiteProjectionStoreTests|ProjectionTests|ScoringVersionTests|CalibrationTests|SQLiteDerivedAwardStoreTests|MigrationLedgerTests|MigrationPortabilityTests'
```

Final macOS integration gates, from the integration checkout:

```sh
./scripts/test.sh
scripts/regenerate-project.sh --check
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
docker build -t ironroad-s1-repair .
```

Also run `./scripts/test.sh` inside the Dockerfile's pinned Swift/Linux build
environment. The image build alone does not execute tests. Rehearse migrations
on Linux against a closed disposable copy of a database at the old schema, using
the actual verified copy path in this command:

```sh
./scripts/rehearse-sqlite-migrations.sh COPY.rehearsal.sqlite --confirm-disposable-copy
```

Create/verify that disposable copy with the existing backup procedure; never
point a rehearsal at the live database. Record both pre-migration data retention
and post-migration integrity/foreign-key checks. Missing Docker/Linux or Apple
tooling leaves its named gate outstanding; it does not turn a source review into
execution evidence. UI tests for the new mini-app belong to W2 and the combined
first-slice acceptance card; this repair does not alter `Apps/` screens.

## Remaining work and readiness

S1 server implementation now includes unopened-drop reconciliation, durable
edit/delete triggers with source revision fencing, correction inbox/outbox,
named-rescore transaction and rollback, historical inputs/base awards and
canonical decay. The original S1 plan's current checklist maps each checkpoint
and the coordinator-owned QA/CLI/documentation work. Unscored discoveries remain
W6's common ingestion responsibility; reconciliation does not silently duplicate it.

Completed S2 is being integrated by the coordinator with dated mass and literal
S, including use of the actual dated resolver in nightly evaluation. This
isolated branch's `strengthExponent: nil` does not represent releasable v2.
Combined source review, full macOS/Linux gates, migration rehearsal, platform
tests, calibration report and real closed-loop acceptance remain explicit
release requirements. No production data was changed by this worktree.

**Readiness:** server work is ready for independent final integration review;
do not redispatch R1 or build a rival fold. Known historical input limitations
and formula/reporting boundaries are recorded below and must survive integration.

## HANDOFF NOTES

### 2026-09-09 durable revision and concurrency checkpoint

The composed reconciliation service now applies recorded edits/deletions through
its existing scoring processor. Pending applications are read independently of
the feed cursor and retried before fetching new events; newly recorded work is
applied in that pass. A source fetch failure leaves the intent durable and does
not stop the service. The common writer commits the source, causal projection
and application marker together; absent/deleted stale edits record an explicit
no-op. Unscored discoveries remain the common ingestion queue's responsibility.

A fresh race regression demonstrated two processor instances: one fetched stale
raw data while another committed a replacement, then the stale fetch overwrote
the new edit. Unreleased v34 now gives `workout_scoring_input` a source revision
counter. Replacement compares the captured revision inside its writer and
retries the canonical fetch on mismatch, including reps-only edits whose
provenance JSON can be unchanged. Body-mass replay does not advance this counter.
Replace/delete/rescore also capture true before totals before source mutation and
pass their stable cause into replay, ready for correction persistence.

Meaningful REDs: composed durable service left 80 kg unchanged, no applied marker
and no deletion (3 issues, `/tmp/ironroad-s1-reconciliation-red2.log`); concurrent
replacement overwrote the newer raw source and fetched only once (2 issues,
`/tmp/ironroad-s1-revision-race-red.log`). The subsequent focused gate passed
**61 tests / 6 suites**, exit 0 (`/tmp/ironroad-s1-reconciliation-final-green.log`),
including a newly fetched revision applied in the same pass, weight and
reps-only races, retry despite feed failure, ignored
unscored work, deletion and preserved v1 stamp, prior projection cases and
composition/migration checks. Correction persistence and drop rerolls remain
next; no completion claim for the full work order.

### 2026-09-09 correction inbox interface

The Core wire types and server page contract are implemented and independently
handoff-ready. `CorrectionOutcomeTests`, `WorkoutOutcomeTests`,
`WorkoutOutcomeContentTests`, `DisplayCopyRegistryTests` and `OutcomeRouteTests`
pass together: 30 tests / 6 suites, `/tmp/ironroad-s1-correction-wire-green2.log`.
The first copy scan rejected the word “workout”; the frozen copy now says
“A Hevy entry was edited/removed” and passes the existing strict speech rule.
Persistence, the combined SQLite page, route dispatch and delivery remain the
next checkpoint; the DTO checkpoint does not claim those paths are complete.

The coordinator accepted an additive tagged inbox. `GET /outcomes?state=unseen`
keeps its current fields and adds `items: [ProgressionInboxItem]`: either
`{kind: "outcome", outcome: WorkoutOutcomePayload}` or
`{kind: "correction", correction: CorrectionOutcomePayload}`. One global
oldest-first `(finalizedAt, eventID)` order, shared limit, count and `hasMore`
cover both kinds. Marking items seen advances that same unseen page; there are
no independently paginated kind-specific feeds. Legacy `outcomes` filters the
selected page to workout receipts. New clients fall back only when `items` is
absent; a present malformed array is a decode failure, never silently ignored.

Existing workout detail/seen responses keep their exact payload shape. A
correction detail/seen response is a typed `CorrectionOutcomePayload` with
`kind: "correction"`, schema version 1, event ID, cause, optional source workout
ID, source occurrence time, finalization time, changed skill progression rows,
stored presentation and optional seen time. It has no raw workout XP, Energy or
loot field. Its `VIEW_LEVELS` action refers to current Stats. Shared/iOS and
Watch consumers are separately coordinated by root after the DTO checkpoint.

The correction causes remain the original Task 8 set: `hevy_edit`,
`hevy_delete`, `weigh_in`, `rescore`. One stable `(user, causeKey)` identity
creates at most one correction when any level moves; exact retries retain its
ID, content and seen state. Import/Energy-finalization audit reasons remain
distinct, but their new schema-2 workout receipt already contains the full
current snapshot and does not create a second competing correction receipt.
Canonical historical workout receipts are never rewritten by a correction.

The reserved v24 migration owns the correction table and its own delivery table
with an actual FK to that correction parent. The existing workout push FK is
unchanged. The same delivery worker drains the second conforming outbox;
PUSH remains disabled for the slice release until the W9 physical setup gate.

The SQLite correction parent, scoped cause uniqueness, atomic replay writer,
combined page and detail/seen dispatch are now implemented. Reserved v24 runs
after v34, and its `(user_id, projection_run_id)` FK targets the final rebuilt
audit table. It stores canonical changed-level rows and the entire presentation
as immutable JSON; only `seen_at` advances. Alert intent creation uses the
existing `levelUps` preference and `deliveryCreationEnabled` flag. The second
outbox drain is still the next checkpoint; no enabled push release is claimed.

S2's synchronous call now accepts defaulted `sourceWorkoutID: String? = nil`
and `deliveryCreationEnabled: Bool = false` after `causeKey`. Actual Hevy
revisions supply their source ID; mass/rescore causes leave it nil. Anonymous
correction-eligible replay is rejected with `invalidOperationID`; the original
generic signature remains usable for `dev_replay`, and an explicit-cause
overload is available for deliberate corrections. No cause is manufactured
from a run ID or date. Empty affected suffixes still write a zero-workout audit
without requiring unrelated legacy adaptation.

Evidence: `/tmp/ironroad-s1-correction-storage-green.log` passes 27 tests /
5 suites, including the previously failing real edit → one stable correction
and the v33-first migration. `/tmp/ironroad-s1-correction-inbox-green2.log`
passes 31 tests / 5 suites, including actual SQLite route authentication,
shared-kind ordering/limit/count, corrupt-row rejection, scoped reads and
first-seen persistence across reopen. Mutation failpoint and delivery worker
proof remain required before completing Task 8.

Those server proofs now pass in `/tmp/ironroad-s1-correction-outbox-green2.log`:
50 tests / 6 suites cover the actual existing `PushDeliveryService` draining
both FK-backed tables, the stored correction presentation, lease reclaim and
stale-worker rejection, retry deadlines, notification preference/release gates,
and the original workout outbox regressions. `SQLiteStoreSet` supplies the
combined outbox to both composition roots; no caller needs a second worker.
The lease engine accepts only an internal table-kind enum, never caller SQL.

The source edit failpoint fires when writing the applied revision marker,
after the correction writer has run. Its complete raw/projection/audit/outcome/
Energy/world snapshot is unchanged after failure; retry commits once and an
already-seen correction keeps the same identity, copy and timestamp. New
workout-content expectations name schema 2 and “XP earned”; the separate
terminal-schema-1 migration preservation tests remain in place. Full server
integration, S2 mass-correction proof, client consumers and release gates are
still coordinated separately.

Task 5 now uses the reviewed `reconcileUnopenedSessionDrops` helper in the real
projection transaction. Initial scoring writes its nine draws before replay;
the materializer uses unmodified pre-P/pre-Energy base, skips derived awards,
preserves unknown legacy base and treats deletion as zero ordinary reward.
Opened bundles freeze completely. Completed clue rewards share physical drop
rows, so their recorded quantities are preserved while only the ordinary
component is rerolled. Mixed ordinary/clue rows follow an edited source date;
clue-only rows keep their existing date. No completed clue is re-judged.

The helper's nine direct tests passed independently. The real processor/edit/
restore/open/edit regression first failed because a lesser lamp remained after
its new chance fell below the stored draw (`/tmp/ironroad-s1-real-drops-red.log`).
The integrated focused gate passes 50 tests / 5 suites in
`/tmp/ironroad-s1-real-drops-green.log`, including all stored luck, restored
winners, opened world preservation, W1 finalization and causal replay checks.

### 2026-09-09 schema-2 receipt checkpoint

Schema 2 now adds `progression: WorkoutOutcomeProgressionSnapshot` with
`asOf` and all 15 canonical `skills: [WorkoutOutcomeSkillProgression]` rows.
Each row has `skill`, `totalXPBefore`, `totalXPAfter`, `levelBefore`,
`levelAfter`; computed `xpChange`/`levelChange` are signed. `totalXP` and
`skillAwards[].xpAwarded` remain the workout's nonnegative Energy-adjusted
earned XP including its stored raw bonus. The award rows' current before/after
fields must match their full snapshot. Schema 1 still requires its original
award/delta identity and refuses a progression snapshot.

Every actual score/Energy finalization captures totals before its mutation and
passes them into the same writer's finalizer. Only unpublished pending shells
and their eligibility markers are promoted to schema 2, preserving event ID,
challenge, deadline and finalization policy. Terminal schema-1 receipts stay
unchanged. Content version 2 names earned XP separately and selects level-up
copy from actual full-snapshot rises, including collateral skills. Signed
downward changes do not manufacture a rise. Nonfinite raw totals and impossible
clamped ledgers still fail before public terminal state can commit.

Unreleased v34 runs the reviewed deferred-FK rebuild via
`WorkoutOutcomeSnapshotMigration.swift`. Original parent/award rowids and all
old column values survive; the schema-1 monotonic CHECK branches remain. A
version-bound `game_event_progression` child stores the full snapshot. No
previous migration identifier or deployed scoring version was redefined.

Fresh schema-2 RED was the typed `unsupportedSchemaVersion(2)` on a positive
100-XP award with a signed −500 current change. The final focused gate passed
**71 tests / 10 suites**, exit 0 (`/tmp/ironroad-s1-outcome-v2-green6.log`): Core
wire/content, finalizer/initial-score failpoints including new snapshot rows,
real 60-day historical import, stronger old input reducing a collateral skill,
same-ID pending promotion, composed router/StoreSet, old v1/seen/pending/leased
push migration, failed migration rollback/FK restoration, and migration ledger
including actual v33-before-v23 upgrade. Linux and app consumers remain root
integration gates. Public `ServerComposition.scoringProcessor` now exposes the
existing shared processor to the delegated QA affordance, without a second gate.

### 2026-09-09 causal writer and public API checkpoint

Real imports now reread and fold their chronological context inside the writer;
late imports, same-date ties, dated grants, derived prayer/flex P, and older
pending Energy terminalization update the affected suffix. Explicit raw-set
eligibility follows dated mass while ingest audit fields remain unchanged.
Re-ingest keeps the recorded version and historical numeric equipment rules,
replaces only source rows, and atomically records its stable cause with replay.
Delete preserves the source/award/world identity and excludes the deleted entry.
Named rescore validates its target/name before writing and returns its original
receipt for the same operation; a reused name with a different target conflicts.

The parallel S2 transaction seam is
`performReplay(anchor:reason:now:in:for:bodyMassResolver:beforeTotals:causeKey:)`.
The last two parameters are defaulted. S2 captures totals before inserting a
reading and supplies `body-mass:<source>:<readingID>` in the same writer. The
resolver is synchronous `(Database, Date, UserID) throws -> Double?`; it must
not re-enter the database. Correction persistence is the next checkpoint.

Public server seams for the delegated QA/CLI work are
`ScoringWorkoutProcessor.reingest(workoutID:causeKey:at:)`,
`markDeleted(workoutID:causeKey:at:)` (optional run receipt; repeated causes are
no-ops), and `ProjectionStore.rescore(toScoringVersion:operationID:now:for:)`.
`ProjectionOperations.validateRescore` is the pure pre-open CLI validator.
Resolve a workout anchor through scoped `WorkoutHistoryStore.workout(id:for:)`.
Durable reconciliation dispatch, correction events, unopened drop rerolls,
schema-2 receipts, S2 and broad gates remain unfinished.

Fresh focused REDs covered late import/tie/grant/derived grading (16 issues),
older Energy repricing (6), eligibility (2), and real re-ingest before its SQL
implementation (`unavailable`). Independent review also added a noon decay
regression: the old writer moved the timestamp to midnight and regenerated its
surrogate ID. Keyed upsert/removal now preserves every SQL decay column on two
no-change replays. Final checkpoint command:
`swift test --jobs 2 --filter 'ScoringReplayAgreementTests|ProjectionMutationTests|SQLiteProjectionStoreTests'`
passed **24 tests / 3 suites**, exit 0,
`/tmp/ironroad-s1-causal-checkpoint-green2.log`.

### 2026-09-09 outcome contract amendment (unreleased schema 2)

The coordinator's working ruling preserves the accepted slice requirement that
outcome levels match effective Stats at the transaction. An optional product
preference was offered; after the reply window this is the disclosed assumption
used to continue engineering, subject to later owner steering. It changes no
scoring or decay constant and does not reinterpret any schema-1 receipt.

Historical import makes schema 1's identity mathematically insufficient. Under
the existing lifting rules, a sole recorded 100 XP award with Energy 1, followed
by 60 idle days, has 61.919010875501094 decay and 38.080989124498906 effective XP.
The existing finalizer reads the post-replay total twice, once excluding the new
workout but retaining its decay; that exclusion gives zero. Its valid schema-1
guard therefore refuses `38.080989 = 0 + 100`. A stronger older workout can also
reprice later intensity enough to reduce current totals despite earning XP.

Schema 2 must carry these separate, typed facts:

- Original workout-earned amounts per skill, nonnegative and exactly reconciled
  to pre-Energy progression plus stored raw muscle memory, then recorded Energy.
- Full effective Stats snapshots before and after the causal transaction. Capture
  **before** prior to source/Energy mutation; read **after** after materialisation.
  Include collateral skills; a workout's own award rows are not the complete
  set of affected skills. Store the snapshot's effective timestamp.
- Signed effective XP/level changes derived from those snapshots. Do not impose
  `raw workout award == effective change`. Level-up copy uses actual increases;
  unchanged/downward results must not claim an increase.

Schema-1 validation, terminal IDs, presentation and seen state remain frozen.
Pending unpublished shells need an explicit same-ID promotion policy alongside
their Energy marker; their original deadline, challenge and finalisation policy
remain intact. The schema recipe must be reviewed against the existing parent
and child CHECK/FK constraints before implementation. Migration, rollback,
mixed-version inbox, decoder, current-level content and real composition tests
gate this amendment; merely dropping the old equality check is not a repair.

The named-rescore command is also refined to
`rescore --to <version> --operation <stable-name>` (coordinator approved). The
operation name contains 1–128 ASCII letters, digits, `.`, `_` or `-`. Reusing a
name with the same target returns the original receipt; reusing it with another
target conflicts. Validate both fields before opening a database or listener.
QA replay/re-ingest continues using the existing raw `HEVY_WEBHOOK_SECRET` header,
with 401 on missing/incorrect secret; the app write key remains the app-mutation
credential. The named CLI and QA surface implementation are delegated by root.

### 2026-09-09 implementation checkpoint: source arithmetic and materialisation

R1 is reviewed and committed (`872e834`). The next checkpoint implements the
shared lifting calculation at real ingest and in the fold, explicit pre-Energy
rows, raw bonus preservation, dated immutable grant inputs, source coordinates,
historical load/modifier provenance, exact replacement of a user's best keys and
the separate pre-P Journey base. Migration v34 adds provenance/base/application
tables and expands replay reasons without changing the existing v23/v33 DDL.

Fresh meaningful RED: real v2 ingest failed prior-level P and six bodyweight
replay cases (16 runtime issues; `/tmp/ironroad-s1-r2-red.log`). F7 then failed
with Move Points 1/4/11 for identical base at levels 1/50/99
(`/tmp/ironroad-s1-r3-red.log`). The corrected paths pass these focused gates:

- `swift test --jobs 2 --filter 'ScoringReplayAgreementTests|MigrationLedgerTests|ProjectionTests|SQLiteProjectionStoreTests|SQLiteJourneyStoreTests'`:
  **46 tests / 6 suites**, exit 0 (`/tmp/ironroad-s1-r3-green.log`). Includes
  pending → replay → real timeout, proven frozen XP 900 independent of its set
  trace with raw bonus 123 and Energy 3/2, repeated/skipped source coordinates,
  unknown legacy rejection before writes, user-scoped removal of an absent best,
  world/grant/award preservation and an actual v33-before-v23 schema upgrade.
- `swift test --jobs 2 --filter 'ScoringWorkoutProcessorTests|ScoringPersistenceIntegrationTests|ScoringVersionTests|EquipmentTests|MigrationPortabilityTests'`:
  **43 tests / 5 suites**, exit 0 (`/tmp/ironroad-s1-r3-compatibility.log`).

**Deliberately incomplete:** transaction-level rereading and causal late-import /
older-Energy suffixes, derived grading, historical gear + nonzero recomputed MM
agreement, correction outcomes, durable edit/delete application, unopened-drop
replay, named rescore, QA affordances and S2. This checkpoint does not complete
R2–R5, original Task 4, or the release gate. Scoring v2 remains unreleased until
S2 makes its literal strength term complete. The next implementation step is
causal transaction integration, with fresh failure and duplicate-delivery tests.

Missing historical adaptation is a supported typed refusal; positive raw weight
is not proof of old effective load. Proven frozen fixtures supply recorded
adaptation explicitly. No migration fabricates it and no production operation
has run. Root owns final Linux/rehearsal/platform gates and roadmap movement.

### 2026-09-09 canonical decay and historical bonus checkpoint

The coordinator clarified the implementation invariant: identical recoverable
raw history at the same instant must yield identical Stats regardless of nightly
evaluation cadence. This changes no decay or XP formula. The old incremental
writer froze a partial day, while anchored replay replaced only later days from
the full fold. In the reproduced day-10/day-11 case this mixed allocation made
a zero-XP derived award restore 2,122.3625547392585 XP that should remain decayed.

`SQLiteSkillDecayStore` now uses the same chronological fold when any recorded
scoring input or derived source exists. It writes **only decay materialization**,
not source awards, bests, rewards or presentations. The shared writer reconciles
the complete canonical decay output even on anchored replay: a partial-day
checkpoint before the anchor may need its final allocation. Existing row IDs
survive; every unchanged amount and timestamp is left alone. An unchanged
nightly evaluation writes no audit row. A changed one records the truthful
`decay_evaluation` reason added to unreleased v34, without a correction alert.
The service still evaluates on startup and then once per UTC day after 03:00;
`SQLiteStoreSet` supplies the same synchronous dated body-mass resolver.

Wholly legacy histories with no recorded input/derived source retain the old
append-only path and its same-day behavior. Mixed unrecoverable history refuses
before mutation. Earned XP lacking either its workout history or a derived
source also refuses; it cannot disappear from the fold while remaining visible
in Stats. These are explicit historical compatibility limits, not guessed loads.

Fresh RED: `SQLiteCanonicalDecayTests` produced **7 runtime issues / 3 tests**
(`/tmp/ironroad-s1-canonical-decay-red.log`) for cadence allocation, same-instant
zero award/replay and mixed unknown history. The repair passes **66 tests /
7 suites** (`/tmp/ironroad-s1-canonical-decay-green2.log`), including the original
all-legacy tests, real derived muscle memory, schema constraints and service
cadence. The integration gate passes **37 tests / 4 suites**
(`/tmp/ironroad-s1-canonical-integration-green.log`), including exact all-column
decay equality after a later source edit and two replays, unchanged world and
terminal presentation rows, and real v1/v2 scoring with a held level-50 peak,
nonzero bonus, earned/equipped historical 1.05 gear and recorded Energy 3/2.
Changing current equipment does not reprice that historical bonus or base.
The v2 case uses this branch's current registry; complete S2 integration and
final Linux/platform gates remain the coordinator's responsibility.

- **Last verified state:** source, correction/outbox, unopened-drop and canonical
  decay checkpoints on `codex/scoring-replay-repairs`; fresh commands and counts
  above. This is branch evidence, not a deployment or full integrated release.
- **Previous evidence:** ignored ledger recorded 1,826 tests/203 suites after
  Task 4 and no task review; this document preserves that distinction.
- **Next action:** coordinator integrates the final contract checkpoint with
  completed S2 and client work, runs full gates and independently reviews the
  combined source. Implementer proceeds to the separately assigned W6 review.
- **Conflict ownership:** coordinate `Database.swift`, `Projection.swift`,
  `ScoringWorkoutProcessor.swift`, `SQLiteStores.swift` and
  `SQLiteProjectionStore.swift` with W1 and S2; use one schema owner.
- **Release owner:** programme coordinator retains the reviewed S1 + S2 and
  real closed-loop gate. No Fly deployment or production rescore is performed
  by this archival work.
- **Independent repair review:** R1 contract and bounded arithmetic/provenance
  checkpoints reviewed. Independent read-only review of `054ef89` found no
  blocker in canonical decay; that reviewer did not claim new test execution.
  Complete final integration review remains outstanding.

### 2026-09-09 final contract acceptance

`swift test --jobs 2 --filter 'ProjectionMutationTests|SQLiteCanonicalDecayTests|ScoringReplayAgreementTests|SQLiteJourneyStoreTests|JourneyRouteTests|JourneyTests'`
passes **60 tests / 6 suites**, exit 0
(`/tmp/ironroad-s1-final-contracts-green.log`). Added proof:

- Named rescore's final operation-insert failpoint rolls back historical
  stamps, client base/formula, materialization, correction, audit and world
  rows. Retry creates one correction; after marking it seen, exact operation
  retry returns the original receipt with every stored row unchanged.
- Correction-causing replay without a stable cause refuses before writes.
- A real Hevy 12-set session earns 5 Move Points and spends them through the
  actual Journey store. Editing it to 7 sets leaves 3 earned points and the
  original spend: real GET reports balance −2, position 5 and spendable 0;
  the next real POST returns 409 `insufficient_move_points`. Played world and
  original outcome rows remain exact. Negative balance behavior already
  existed; this is new integration proof, not a new clamp or wire-code change.
- The retained `SQLiteSkillDecayStore.rules` argument applies only to wholly
  legacy history. Recoverable inputs always use their stamped version's decay
  rules; a custom legacy 365-day grace cannot silently retune them.

These extend the earlier meaningful RED/repair checkpoints; no claim is made
that already-working Journey debt behavior needed a production-code repair.
The coordinator's S2 integration must pass `datedBodyMassResolver` to the decay
store, not the configured fallback closure. Final README/operator/QA recipes,
global handover, roadmap, publication and releases stay in the coordinator lane.

### 2026-09-09 W7 composed late-discovery acceptance

Against integrated `b1a0df6`, including completed S2's literal strength term,
`swift test --jobs 1 --filter 'QAWorkoutImportTests|QAProjectionRouteTests'`
passes **5 tests / 2 suites**, exit 0
(`/tmp/ironroad-w7-late-discovery-green3.log`). The new
`lateDiscoveryAgreesWithChronologicalScoring` test completes an empty bootstrap,
then uses real QA discovery, shared ingest, SQLite and the body-mass API. Both
workouts end after the persisted connection boundary. Recorded 80/100 kg
readings, deliberately distinct from the 60 kg configured fallback, resolve
at their respective workout dates. Discovering the older, stronger workout
after the newer one actually reprices the committed later XP and matches
chronological ingestion exactly at the same instant: GET `/skills`, earned XP,
source-coordinate set XP and rolling bests. Repeated discovery, webhooks and
stable unchanged revisions preserve all original award/outcome/receipt rows.

Actual changed-source and deletion behavior remains separately proved by
`QAProjectionRouteTests.composedProjection`, which passed in the same gate.
This closes the missing composed late-import proof without changing production
code or widening bootstrap eligibility. The two earlier compile-only fixture
fixes are not claimed as behavioral RED evidence. Full integration, device and
release gates remain with the coordinator.

### 2026-09-09 offline Linux copied-database rehearsal

Pinned builder `ironroad-w7-build:b1a0df6` (`ae0348f46a22…`) and runtime
`ironroad-w7-check:b1a0df6` (`be85f2028de4…`) pass the synthetic copied-database
rehearsal on **Linux SQLite 3.37.2**, with networking disabled. Their production
source/package contents also match `278fdc0`; the builder/runtime server binary
SHA-256 is `1d1cb7f9b36132c547b7accf114f7d4c8eb519d48306d11b0cf1e98b1210199f`.

The disposable driver links the pinned package's release objects and calls its
public `IronroadDatabase(path:)`. Its historical fixture seed compiles the exact
v1–v22 and v33 migration closures extracted from that image's `Database.swift`:
one input has 22 migrations; the other has v33 applied **before v23 existed**.
Consistent SQLite backups of both reach all 29 registrations. Every existing
business column/row in 35 tables (21 nonempty) survives, including authoritative
XP deliberately different from summed set trace, original set coordinates,
bonus/decay, pending Energy, terminal schema-1 presentation/seen state, leased
push delivery and recorded Journey spend/opened loot. The removed v29 expiry column
belongs to an empty clue-scroll fixture; populated scroll migration coverage
remains in the package tests. Original source files retain their SHA-256 hashes.

A second migration preserves every row. Integrity and foreign keys pass, FK
enforcement remains on and rebuilt children still reference `game_event`.
Missing historical adaptation produces its typed refusal with no invented
input, version change, audit or operation. The actual runtime, as UID 10001,
also opens each untouched legacy copy, migrates it, then refuses named rescore
with exit 74; its result matches the migration-only copy exactly. Repeating
the operation changes nothing. Unknown version exits 64 before creating a DB.

The old rehearsal script's exact comparison to registration order rejected the
valid v33-before-v23 result. It now preserves the old applied prefix and appends
only missing registrations, rejecting duplicate/unknown identifiers. Its exact
new helper and CLI pass against both real migrated copies; **6 Python unit
tests** (`python3 -m unittest discover -s tools/qa -p test_migration_ledger.py`)
and shell syntax validation pass. Python 3 is now an explicit tool
requirement. The full macOS REPL shell workflow was not run on Linux: the image
has Python SQLite but no `sqlite3` CLI or macOS `.dylib` REPL library.

Receipts, retained copies, private logs and replayable temporary drivers are in
`/tmp/ironroad-w7-migration-rehearsal/`: `migration-receipt.json`,
`runtime-receipt.json`, `ledger-receipt.json`, `ledger-unit.log` and the
`prove_*.py` scripts. This is offline synthetic upgrade evidence, **not** a live
snapshot restore, production import/rescore or deployment proof. The coordinator
still owns full Linux/macOS suites and release/operator acceptance.

### 2026-09-09 full Linux portability and cancellation checkpoint

Independent source review of `6651c71` (integrated as `24dfac2`) found no
blocker: the test-only owned `DatabaseValue` snapshots retain each ordered
column and GRDB's existing value-equality semantics. SQL, assertions, arithmetic
and tolerances remain unchanged. The immutable `9ad9049` input archive, including
all committed QA fixtures, then ran `./scripts/test.sh --jobs 2` in the pinned
builder: **2,048 tests / 235 suites, two issues**
(`/tmp/ironroad-w7-full-linux-9ad9049.log`). Compilation produced zero errors,
zero inferred-`Void` warnings and zero unused `fetchAll`/`fetchOne` warnings.

One issue is the unchanged calibration claim: level 80 at 1.4246575342465753
years exceeds 1.1 ± 0.15. The other occurred before the cancellation test could
enter its writer checkpoint: its global-queue semaphore wait expired under the
concurrent full run. The unchanged test passes alone in 0.043 s, proving that
isolated success does not settle the scheduling defect. The replacement uses
an async checkpoint signal, closes that signal on early record-task completion,
and cancels before releasing the writer on every exit. Only the actual writer
waits synchronously; a one-minute outer test limit bounds the test without
manufacturing a cancellation error inside the transaction. The original
cancellation/`SQLITE_INTERRUPT` and zero reading/audit assertions remain.

The repaired focused Linux test passes **1 test / 1 suite** in 0.037 s
(`/tmp/ironroad-w7-linux-cancellation-handshake.log`). The full warm run uses
the same immutable `9ad9049` inputs plus only `a352934`'s cancellation test,
verified byte-for-byte in `/tmp/ironroad-w7-linux-repeat-input-receipt.json`.
It executes **2,048 tests / 235 suites with exactly one issue**, exit 1
(`/tmp/ironroad-w7-full-linux-cancellation-handshake.log`). Cancellation passes
under full load in 35.691 s; only the unchanged level-80 calibration claim
fails. Calibration is neither skipped nor relaxed, so this is not a completely
green release gate. No production source or scoring formula changed.
