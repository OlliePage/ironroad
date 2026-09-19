# Source-agnostic activity scoring — staged implementation plan

> **For agentic workers:** work through the checkboxes in order, retain the
> evidence, and update `HANDOFF NOTES` at each checkpoint. This is a planning
> brief, not permission to invent XP rates or change production balances.
> Phase 1 can proceed; implementation must wait for its decision gate.

**Date:** 2026-09-19. **Owner:** Ollie.

**Branch:** `codex/plan-source-agnostic-cardio`.
**Roadmap:** `pr-cardio-source-agnostic-plan` tracks this document only. Its
completion does not mean the scoring system is implemented.
**Status:** agreed direction; calibration and detailed write contracts pending.
**Implementation readiness:** **Not Foundry-ready** beyond Phase 1. The exact
blockers are enumerated below; publishing this plan does not resolve them.

## Goal and agreed direction

Recognise an activity from its measurements and activity type, regardless of
whether Hevy or Apple Health supplied it. Comparable evidence uses the same
scoring rules. A second recording of one activity must not create a second
reward. Performance improvement must not reduce XP merely because the activity
took less time or the same performance produced a lower heart-rate reading.

Use a small number of shared scoring families with activity-specific
calibration, rather than a separate algorithm for every exercise. Retain shared
progression, persistence, versioning and receipt machinery. Accepting a new
source does not imply that it supplies measurements it does not actually have.

Ollie approved this direction after rejecting a proposed flat 70 base XP per
minute fallback: completing the same distance faster would have paid less.
That proposal, including 350 base XP for the five-minute row, is **withdrawn**.
No replacement rate or retrospective XP award has been approved.

## Incident and current implementation

Read-only investigation on 19 September found the rowing exercise in that day's
Hevy workout and the production workout detail. The source record was intact:

| Field | Observed value |
|---|---|
| Standard template | `0222DB42`, Rowing Machine |
| Template type / muscle group | `distance_duration` / `cardio` |
| Source exercise / set index | 4 / 0, both zero-based |
| Set type | `normal` |
| Distance / duration | 1,000 metres / 300 seconds |
| Weight / repetitions / RPE / custom metric | absent |
| Exact set start/end / machine model / power / calories / heart rate | not supplied by this Hevy record |
| Stored result | `isScored: false`, `totalXP: 0` |
| Stored explanation | “Timed or measured work is not scored as lifting.” |

The enclosing workout lasted 90 minutes and its other exercises earned XP.
There was no Health-derived award for 19 September in the production history
read during the investigation. This does not establish whether an unread or
unsubmitted recording exists on the phone. No production data was changed.

Current code inspected at master `363faa2e`:

| Surface | Current behaviour and implementation anchor |
|---|---|
| Hevy ingest | [`HevyExerciseType`](../../../Sources/HevyKit/HevyExerciseType.swift) maps distance, steps and floors to `.timeOrDistance`; [`WorkoutAdapter.adapt`](../../../Sources/HevyKit/WorkoutAdapter.swift) skips them. Cardio-tagged duration templates have no lifting attribution. |
| Historical input | [`ScoringWorkoutProcessor.makeScoringInput`](../../../Sources/IronroadServer/ScoringWorkoutProcessor.swift) omits these exercises from replay input, even when raw history retains their metrics. Simply rescoring an old input cannot invent the omitted cardio evidence. |
| Health input | [`HealthKitWorkoutClient`](../../../Apps/iOS/HealthKitWorkoutClient.swift) translates supported activities and reads bounded heart-rate samples, energy and distance. Its activity table folds some sports into mixed cardio; golf and Pilates are not supported by that cardio table. |
| Shared maths | [`CardioWorkoutScoring.score`](../../../Sources/IronroadCore/CardioWorkoutScoring.swift) uses heart-rate evidence, otherwise calories. Recorded distance does not contribute to XP. [`CardioXP`](../../../Sources/IronroadCore/CardioXP.swift) contains the pure maths. |
| Award identity | [`DerivedAwardRequest`](../../../Sources/IronroadCore/DerivedAwards.swift) sends one skill, base XP, occurrence time and formula version under a Health UUID-derived ID. It has no activity interval or cross-source identity contract. |
| Durable award | [`SQLiteDerivedAwardStore.record`](../../../Sources/IronroadPersistence/SQLiteDerivedAwardStore.swift) deduplicates that award ID/body, not the real activity across providers. Changed bodies conflict. |
| Replay and versions | [`SQLiteProjectionStore`](../../../Sources/IronroadPersistence/SQLiteProjectionStore.swift), [`WorkoutScoringInput`](../../../Sources/IronroadCore/WorkoutScoring.swift) and [`ScoringVersion`](../../../Sources/IronroadCore/ScoringVersion.swift) provide existing replay/version seams. Current registered versions are 1–5. |

The existing [cardio plan](2026-09-07-cardio-on-device.md) is historical context,
not a ready specification for this work: its flat rate, multiplier exclusions
and proposed migration number are stale. The approved 19 September direction
changes the Health-only source boundary of decision 16. Phase 1 must explicitly
amend the relevant passages of the [app spec](../../../ironroad-app-spec.md) and
[grill decisions](../../product/2026-09-06-grill-session-decisions.md) when the
new numerical rules are accepted. Never silently change historical versions.

## Scoring families and required coverage

These are routing families, not approved equations or a claim that kilometres
in different activities are equivalent. One versioned activity registry owns
family, accepted evidence, calibration, skill allocation and display identity.
Hevy template IDs and Health activity types map into that registry. Source
adapters must preserve distinctions needed by a model instead of prematurely
folding tennis, badminton and golf into an indistinguishable value.

| Family | Required examples | Evidence to evaluate in Phase 1 |
|---|---|---|
| Distance | Running, swimming, walking, hiking | Distance, active duration/pace; supported elevation, incline, stroke or terrain context. Identify when missing context limits comparison. |
| Machine work | Rowing, cycling | Recorded power/work; otherwise a validated distance-and-pace model for the recorded activity/equipment. Generic “Rowing Machine” does not establish a manufacturer. |
| Intermittent sport | Tennis, badminton, golf | Measured active time/intensity and available activity evidence. Session elapsed time is not automatically active time; distance does not describe the whole sport. |
| Movement practice | Pilates, yoga | Available duration, movement/intensity evidence and explicit skill allocation. Do not automatically classify these as cardio or pretend duration measures performance. |

Preserve already supported cardio types when extending coverage: elliptical,
stair climbing, intervals, cross training, mixed cardio and jump rope also need
an explicit registry disposition. Do not route an unknown type into a rewarding
default. Enumerate unsupported, insufficient-evidence and invalid-input results
with distinct explanations.

## Acceptance invariants

Each named test below is a **planned test**, not an existing passing test.
Compare the same activity/context, formula version, skill levels and reward
modifiers. Monotonicity applies to valid measurements within the declared model
domain; Phase 1 must document any caps and rounding plateaux.

| Concrete case | Required observable behaviour | Planned proof |
|---|---|---|
| Row 1,000 m in 240 s versus 300 s | Faster row awards at least as much; any pace bonus is separately calibrated. | `sameDistanceFasterNeverLosesXP` |
| Row 2,000 m in 600 s versus 1,000 m in 300 s | More work at the same pace awards more before a declared cap. | `moreDistanceAtSamePaceEarnsMore` |
| Identical performance evidence; different heart-rate readings or missing heart rate | The accepted performance component cannot be reduced by a lower reading or by adding evidence. Define any additional component in Phase 1. | `performanceCreditSurvivesLowerHeartRate` |
| Equal normalised evidence from Hevy and Health | Equal unrounded base awards, skill allocation and explanation; provider branding has no multiplier. | `equalEvidenceAcrossSourcesScoresEqually` |
| Same provider ID/revision delivered twice | One canonical activity and one effective award; no repeated secondary reward. | `providerRetryIsIdempotent` |
| Proven same activity from both providers, either arrival order | One canonical activity and final effective reward; retain both source references. | `crossSourceOrderDoesNotDoubleAward` |
| Two different activities with overlapping enclosing sessions | Do not silently merge or suppress either on overlap alone. Ambiguity follows the selected Phase 1 policy. | `overlapAloneDoesNotMerge` |
| Five-minute row inside a 90-minute lifting session | Score only verified row evidence; do not use 90 minutes or assign all enclosing heart-rate samples to it. | `embeddedCardioUsesItsOwnEvidence` |
| Negative/non-finite metrics, zero duration or contradictory interval | Reject/mark the affected record with a reason; no invented values or award. Other valid exercises still ingest. | `invalidCardioDoesNotPoisonLifting` |
| No distance/power/heart-rate/calorie evidence; duration only | Use only an explicitly accepted family fallback, labelled as estimated; otherwise explain insufficient evidence. | `durationOnlyHasAnExplicitPolicy` |
| Ambient heart rate outside a recorded activity | Zero activity credit from those samples. | `ambientSamplesNeverScore` |
| Historical v1–v5 input replayed after rollout | Retain the historical scoring contract; no automatic restamp or global rescore. | `historicalVersionsRemainStable` |
| Retried correction or crash between related writes | Exactly one committed revision and matching receipt/projection; no duplicated Kinetics, notices or other rewards. | `correctionIsAtomicAndIdempotent` |
| Phone, Watch and API present one final award | Same canonical credited amounts; displayed whole XP follows the existing formatter and explanation names the selected method. | `receiptSurfacesAgree` |

## Phase 1 — specification, calibration and decision gate

**Deliverable:** a reviewed numerical design plus an executable comparison
report. This phase can proceed without changing production award paths.
Create the report under `qa/calibration/` and the approved amendment under
`docs/product/`; keep candidate constants isolated from `ScoringVersion.current`.

- [ ] Turn the observed row above into a minimal, sanitised fixture named
  `rowing-hevy-1000m-300s`; omit personal workout title, live IDs and credentials.
  Prove it currently produces the exact skip message through the real adapter.
- [ ] Add explicitly synthetic comparison variants: 1,000 m in 240/300/360 s;
  2,000 m in 600 s; equal-performance Health-shaped records with present/absent
  heart rate. Do not label the synthetic examples as observed workouts.
- [ ] Cover every family using declared fixtures: a 5 km run at two paces,
  a 1 km swim at two paces, equal-distance level and uphill walks/hikes,
  a power-recorded ride, intermittent tennis/badminton, golf with active versus
  elapsed time, and Pilates/yoga with duration-only versus richer evidence.
- [ ] Research and cite primary sources for candidate conversions and their
  valid domains. Show gameplay calibration separately from physical estimates.
  Do not assume rowing-machine model, terrain, incline, swimming stroke, active
  time or calories from a provider label that does not establish them.
- [ ] Compare candidates against the invariant table and the existing lifting
  formula at receiving-skill levels 1, 20, 50 and 80, with declared body mass,
  bests, Energy, equipment and muscle-memory inputs. Compute exact unrounded
  values and displayed values from the same fixture data; show per-skill totals.
- [ ] Include weekly progression examples with explicit schedules, absences and
  modifiers. Report failed properties and economy tradeoffs; do not tune test
  tolerances to make a preferred formula pass.
- [ ] Define how measured output, heart-rate effort and calories combine or
  substitute. Adding a sensor must not introduce a discontinuous penalty or
  pay the same activity twice. Do not silently restore the old `max` rule.
- [ ] Write the missing decisions below into the amendment with worked results
  and Ollie's numerical choices. Commit checkpoint: `plan: calibrate shared
  activity scoring and resolve its evidence rules`.

### Decisions required before Phase 2 enables new scoring

| ID | Decision and evidence needed | Owner |
|---|---|---|
| D1 | Equation, constants, bounds and context for each family/activity; equal-distance faster behaviour and cross-family/lifting comparisons. Generic rower fallback must be covered. | Implementer proposes from fixtures; Ollie selects calibration. |
| D2 | Duration-only and partially measured sessions: permitted estimates, rates, active/elapsed-time distinction, receipt wording and insufficient-evidence cases. | Implementer proposes; Ollie selects product policy. |
| D3 | Endurance/Conditioning split and any ancillary-skill credit, including Pilates/yoga; keep existing lifting/hold/prayer contracts separate. Reconcile the pending modality-attribution work rather than duplicating its stale plan. | Ollie selects; implementer specifies the registry. |
| D4 | Canonical cross-source identity and evidence precedence: exact/provider-linked identity, matching thresholds if used, ambiguous overlaps, multiple sets, edits/reordering, deletion and late arrivals. Define how unresolved candidates are displayed and credited. | Implementer proposes an arrival-order test matrix; Ollie resolves user-visible tradeoffs. |
| D5 | Base XP versus Energy, equipment, muscle memory, Kinetics and notifications when an award is enriched or corrected; specify effects on an already forged or viewed result. | Implementer maps existing ledger behaviour; Ollie resolves changed reward policy. |
| D6 | Minimal server metadata, on-device evidence retention and old-client compatibility needed for reconciliation and historical corrections. Raw Health samples stay on device. | Implementer supplies concrete wire/schema and privacy contract. |

No new calibration is implied by the owner agreeing to the four-stage approach.
No approval is needed merely to prepare comparisons or write the specification.

## Phase 2 — shared evidence and scoring, then both adapters

**Entry gate:** D1–D3 and D6 resolved; D4–D5 resolved before any new durable awards.
Continue the work on this plan's branch/PR when commissioned; do not call this
document an implemented feature. Register runtime roadmap deliverables at that
point, including their actual production-gate dependencies.

**Proposed new Core seams:** `ActivityEvidence`, `ActivityScoringRegistry`,
`ActivityScoring` and `ActivityScoreExplanation` in `Sources/IronroadCore/`.
These names describe intended responsibilities, not existing interfaces.
Use Swift/Swift Testing, existing HevyKit and GRDB; no new service is proposed.

- [ ] Design evidence fields for stable provider identity/revision, activity,
  active versus elapsed duration, optional exact interval, distance, power/work,
  elevation and evidence provenance. Represent a bounded but unknown set
  interval explicitly. Zero and missing are different values.
- [ ] Make one versioned registry the source of family mappings, constants,
  allowed evidence, skill shares and explanations. Boundary validation rejects
  invalid units, contradictory fields, duplicate registry keys and unsupported
  versions. Derive API/phone/Watch values from the same canonical score.
- [ ] Write failing `ActivityScoringTests`/`ActivityEvidenceTests` for the invariant
  table, confirm the missing behaviour, then implement the accepted equations.
  Allocate the next unused scoring version only after inspecting the registry;
  do not edit v1–v5. Run focused suites and commit the Core slice.
- [ ] Extend `Sources/HevyKit/WorkoutAdapter.swift` or introduce a separate
  `HevyActivityAdapter.swift`, and wire it through
  `ScoringWorkoutProcessor` preparation, history construction and
  `makeScoringInput`. Preserve lifting exercises and timed holds. Persist the
  cardio evidence needed by `SQLiteProjectionStore.validateScoringInput` and
  replay; do not merely put a nonzero number in the receipt.
- [ ] Extend `HealthKitWorkoutClient`'s activity mapping and evidence extraction;
  call the shared scorer through `CardioWorkoutScoring`/`CardioAwardStore`.
  Keep bounded sample reads and protected per-scope outbox semantics. Preserve
  already submitted legacy requests byte-for-byte through retry.
- [ ] Extend `Tests/HevyKitTests/WorkoutAdapterTests.swift`,
  `Tests/IronroadServerTests/ScoringWorkoutProcessorTests.swift`,
  `Tests/IronroadCoreTests/CardioWorkoutScoringTests.swift` and
  `AppsTests/iOS/CardioAwardStoreTests.swift`. Prove current code fails the
  positive Hevy-row award and source-equivalence cases, then verify both real
  adapter call paths. Commit each wired slice; no unused engine counts as done.

## Phase 3 — one activity, one effective award

**Entry gate:** D4–D6 resolved and the following write contract expanded into
literal request fields, enums, endpoints and database constraints. The table is
a requirements matrix, not a claim that these interfaces already exist.

| Trigger / state | Action and existing integration surface | Identity / stale guard / recovery | Batch policy and proof |
|---|---|---|---|
| Hevy ingest; unseen source revision | Adapt, resolve activity, score and commit through `ScoringWorkoutProcessor` and the workout score store. Receipt identifies the method. | User + provider workout + stable exercise/set identity; revision and canonical activity checked in the writer. Commit evidence, award, audit and secondary rewards atomically. D4 must resolve set reorder identity. | Independent activities only; one transaction per resolved activity. `providerRetryIsIdempotent`, `embeddedCardioUsesItsOwnEvidence`. |
| Health outbox submission; unseen source revision | Resolve activity before recording through `/awards/derived` or its explicitly specified compatible successor and `SQLiteDerivedAwardStore.record`. | User + persisted Health source ID/revision; stable canonical activity association. A lost response retries the same stored request; query committed identity before issuing another award. | Independent activities only; linked records are one unit. `crossSourceOrderDoesNotDoubleAward`. |
| Provider retry; identical revision/body | Return original outcome without new earned XP or secondary writes. | Existing award/evidence keys, not a newly generated retry UUID or timestamp. | Retries may repeat independently. `providerRetryIsIdempotent`. |
| Same source identity; changed evidence, or richer linked record | Create an audited revision of the canonical activity under D4/D5, not an additional workout reward. Use the projection writer rather than manual XP SQL. | Optimistic expected revision; re-read under transaction. Stable revision/correction cause key; secondary reward keys derive from the committed canonical revision. Roll back or resume the same operation after failure. | No broad historical batch in initial release. `correctionIsAtomicAndIdempotent`. |
| Unproven overlap; ambiguous identity | Follow the explicit D4 resolution/credit policy. Never merge solely because dates overlap, nor silently discard a source. | Retain candidates and original evidence; pending/matched/distinct states and visible actions must be specified before wiring. No reward allocation until the selected policy permits it. | Excluded from automatic correction batches. `overlapAloneDoesNotMerge`. |
| Operator requests today's correction | Preview an explicit activity-scoped correction; expose exact target, before/after skill XP and secondary effects before applying. | Source revision, formula version and preview digest must still match. Stable operation ID; retries return the same audit result. Do not use the global rescore command as a substitute. | One named activity for this incident. `targetedCorrectionLeavesUnrelatedActivitiesUnchanged`. |

Award bounds come from the approved version, not a financial “amount due” cap.
The commit boundary must cover, or explicitly recover, the primary award,
projection revision, audit record, receipt, Kinetics and notification side
effects. Expand D5 for any other enabled reward consumer. Ordinary configured
ingestion requires no per-workout approval; operator historical correction is
separate and follows the production runbook.

- [ ] Add arrival-order, lost-response, restart, concurrency, late-evidence,
  edit/reorder, deletion and ambiguous-match tests before implementing storage.
  Use `SQLiteDerivedAwardStoreTests`, `SQLiteProjectionStoreTests`,
  `ProjectionMutationTests` and `DerivedAwardRouteTests` plus a dedicated
  activity-reconciliation suite. Include Hevy-first and Health-first cases.
- [ ] Extend `DerivedAwards.swift`, `WebhookRouter.swift`, database migrations,
  `SQLiteDerivedAwardStore`, `SQLiteProjectionStore` and the Hevy commit path
  using the accepted contract. Inventory existing callers and legacy payloads;
  reserve the next migration only against the then-current ledger.
- [ ] Prove two distinct rows in one lifting session stay distinct, repeated
  same-template sets stay distinct, and evidence enrichment is not an extra
  session for forging, decay grace or notifications.
- [ ] Prove historical rows without new identity metadata remain readable and
  replayable. Never infer a cross-source match solely to fill missing history.
  Run focused tests, retain failures-before/fixes-after evidence and commit.

## Phase 4 — explainable rollout and the incident correction

- [ ] Wire canonical explanation/credit into
  `Apps/iOS/PhoneAdventureLogScreen.swift`, its set detail and workout receipt,
  and the corresponding Watch detail. Display method, measured versus estimated
  evidence, credited skill amounts and linked source identities without exposing
  raw Health data. Adding the same recording twice must visibly remain one award.
- [ ] Add native tests through the actual navigation/rendered receipt. Tap today's
  row fixture and assert its credited amount and method; assert missing evidence,
  pending resolution, duplicate linkage and corrected states. A test that checks
  only a model value or a source-code string does not establish visible behaviour.
- [ ] Start with rowing end to end through both sources using the accepted generic
  and measured-power rules. Then enable the remaining family registry entries
  against their fixtures. Report unsupported entries explicitly; rowing alone
  does not complete coverage of swimming, running, tennis, badminton, golf,
  hiking, walking or Pilates.
- [ ] Compare proposed scores in a read-only rehearsal/shadow report before
  activation. It must not post derived awards, trigger normal ingest, advance
  Health anchors/outboxes, forge currency, send notices or alter live balances.
- [ ] **RUNBOOK DELTA:** update `docs/operations/production-runbook.md` and
  `docs/operations/qa-rig.md` with schema compatibility, evidence diagnosis,
  match resolution, dry-run/correction commands, backup/rehearsal, rollback and
  post-deploy checks. Put the same delta in this PR's final verification record;
  this repository has no configured separate Foundry runbook PR.
- [ ] Run the full gates below, rehearse migrations and rollback compatibility
  on a verified private copy, then deploy server support before updated clients.
  Old clients and previously queued payloads must still work. Do not mark live
  from a local test or installation alone.
- [ ] **OPERATOR TODO:** under the runbook's authorised maintenance process,
  preview a correction for the retained 19 September row using verified source
  evidence and the accepted rule. Apply only the reviewed operation; verify
  per-skill deltas, ledger/audit, receipts and secondary effects. Retain the
  original receipt and correction history. No blanket historical restamp.
- [ ] Update handover/spec/roadmap and retain real device receipt proof. If scope
  changes, update this plan, tests, copy, runbook and completion claim together.

## Verification gates

**This documentation PR:** `git diff --check`,
`python3 tools/roadmap/build_tech_tree.py --check`, local-link/reference review,
and a diff proving the plan PR contains only Markdown after the roadmap is
published separately. Runtime tests are planned below, not claimed as run.

**Implementation:** use the full canonical suite, not just new test filters.
Before building, follow `AGENTS.md` storage checks. Set `activity_scratch` to an
absolute authorised task scratch directory and `IRONROAD_ROADMAP_SCRATCH_ROOT`
explicitly on the laptop; configure compiler/package caches there. Check free
space and actual output paths. Select available iOS/Watch simulator UUIDs with
`xcrun simctl list devices available`, then set `activity_ios_sim` and
`activity_watch_sim`; do not copy an unavailable historical OS destination.

```sh
./scripts/test.sh --scratch-path "$activity_scratch/swift" --cache-path "$activity_scratch/swift-cache"
scripts/regenerate-project.sh
git diff --exit-code -- Ironroad.xcodeproj
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad -configuration Debug -destination "platform=iOS Simulator,id=$activity_ios_sim" -derivedDataPath "$activity_scratch/ios-tests" -clonedSourcePackagesDirPath "$activity_scratch/packages" CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- test
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch -configuration Debug -destination "platform=watchOS Simulator,id=$activity_watch_sim" -derivedDataPath "$activity_scratch/watch-tests" -clonedSourcePackagesDirPath "$activity_scratch/packages" CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- test
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad -configuration Release -destination 'generic/platform=iOS' -derivedDataPath "$activity_scratch/ios-release" -clonedSourcePackagesDirPath "$activity_scratch/packages" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO COMPILER_INDEX_STORE_ENABLE=NO build
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch -configuration Release -destination 'generic/platform=watchOS' -derivedDataPath "$activity_scratch/watch-release" -clonedSourcePackagesDirPath "$activity_scratch/packages" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO COMPILER_INDEX_STORE_ENABLE=NO build
python3 tools/art/validate_art.py
python3 tools/roadmap/build_tech_tree.py --check
git diff --check
```

Run the complete portable suite and migration tests on the Dockerfile-pinned
Linux Swift/SQLite environment as well. Use the repository's production-runbook
rehearsal and retain exact commands and output; include `qa/fixtures`,
`qa/calibration`, `Apps/Fixtures`, scripts and committed Git provenance in the
test context as `docs/lessons-learned.md` requires. Phase 1 must pin the exact
calibration command and Phase 3 the migration/reconciliation commands here
before either can be called implementation-ready. Hosted Actions stays manual.

## Readiness review and handoff

The requested plan can be reviewed now. **Not Foundry-ready for production
implementation:** D1–D6, concrete revision/matching API contracts, executable
calibration gates and exact incident-correction semantics remain unresolved.
Those are deliverables of the first stage, not numbers a builder should guess.

No unmerged PR is a prerequisite for writing this plan or preparing calibration.
Do not assume the designed modality map or active cardio-details work is shipped.
Reconcile that work against current master before Phase 2; if a future PR becomes
a real prerequisite, record its exact repository/PR and ordering at that time.
Continue implementation in this plan PR when commissioned, keeping the numerical
decision gate explicit. A draft plan signal is not permission to bypass it.

## HANDOFF NOTES

- Current phase: documentation only; no scoring, schema, client or balance changes.
- Next concrete step: Phase 1's sanitised row fixture and comparison harness.
- Agreed: source-independent scoring, shared families, performance monotonicity,
  one award per activity, explicit evidence limitations and versioned rollout.
- Rejected: flat 70 XP/minute for distance work; treating every Hevy cardio set
  as lifting; guessing Concept2 physics from a generic rower title; matching by
  overlap alone; assigning an entire lifting session's HR to an untimed row set.
- New fixture/test/interface names in this document are proposed deliverables.
  No new tests or numerical rules have been implemented or qualified.
- Existing user working-tree changes were not part of the investigation or plan.
- Publication limitation: this session can publish the roadmap's GitHub mirror,
  but has no Claude Artifact publishing tool. Its separate artifact preview
  still needs refresh by a session with that tool after the roadmap updates.
- The roadmap node measures publication/reviewability of this document only;
  runtime acceptance remains the four phases above.
