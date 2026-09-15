# W1 — Immediate workout XP and trustworthy outcome levels

**Date:** 2026-09-08. **Size:** M. **Status:** W1.1–W1.3 implemented; W1.4 integration gates in progress.
**Roadmap node:** `en-workout-only-xp`.

This is one independently implementable PR against master. A deployment can
select immediate neutral Energy for newly scored Hevy workouts: the score,
visible skill progression and congratulations receipt commit together, with
no phone request or timeout required. Existing evidence-based deployments keep
their behaviour by default. This PR also corrects outcome snapshots to use the
same decay and muscle-memory totals as Stats.

W1 does not enable the workout-only production release. That release still
requires reviewed S1 scoring/projection and S2 strength/body-mass work, reliable
import, the phone shell, and the release proof in the first-slice programme.
W1 changes no lifting formula, scoring version, decay rule or bonus rule.

## Scope and authority

Read `HANDOVER.md`, `docs/lessons-learned.md`, `ironroad-app-spec.md`, the grill
decisions, and `2026-09-02-live-workout-outcomes-design.md` first. The code
baseline is master's existing `SQLiteWorkoutScoreStore`,
`SQLiteRecoveryEnergyXPStore`, `SQLiteWorkoutOutcomeFinalizer` and `readTotals`.
The latter already combines earned, granted, decay and muscle-memory ledgers;
the finalizer currently reads only `xp_event`.

The user's first-slice choice permits immediate 1× Energy. This is an explicit
optional finalisation policy, not a change to `RecoveryEnergyXPRules.v1` or to
the existing `ENERGY_XP_GRACE_PERIOD_SECONDS` limits. No new app mode, polling,
Hevy recovery, backfill, correction replay, copy catalogue, art or APNs
provisioning belongs to W1. Existing loot writes retain their current behaviour.

**Dependencies:** none for implementation; no wave tag. Do not import unfinished
S1 code. Coordinator archives this work order on master first, as requested by
the user; the implementation PR then tracks its own task checkboxes and code.

## Binding interface and persistence contract

1. Add `WorkoutXPFinalizationPolicy: String, Sendable, Equatable, CaseIterable`
   in `Sources/IronroadServer/Stores.swift`, with raw cases `energyEvidence` and
   `immediateNeutral`, and `.default = .energyEvidence`.
   `ServerConfiguration.workoutXPFinalizationPolicy` reads
   `WORKOUT_XP_FINALIZATION_POLICY`; absence selects `.default`, either exact
   raw value is accepted, and blank/unknown values fail boot with
   `ConfigurationError.invalid`. Existing direct initializers gain a defaulted
   parameter so existing call sites compile unchanged.
2. Both `ironroad-server/Entrypoint.swift` and
   `ironroad-qa-server/Entrypoint.swift` pass that configuration value into
   `SQLiteStoreSet(workoutXPFinalizationPolicy:)`, which passes it into
   `SQLiteWorkoutScoreStore`. QA continues to derive the production
   configuration; it must not add a second parser. `ServerSettings` needs no
   unused policy property: the concrete store graph owns this write decision.
   The existing timeout service stays configured to finish old evidence rows.
3. Add migration **`v33-workout-xp-policy`**, adding only
   `recovery_energy_xp_outcome.finalization_policy TEXT NOT NULL DEFAULT
   'energyEvidence'`. No `ADD COLUMN ... CHECK`, table rewrite, historical XP
   rewrite or event backfill. Validate persisted raw values in Swift when an
   Energy row is read for challenge, attestation, terminalisation or outcome.
   Unknown stored policy is corruption and must not silently choose a policy.
4. Migration reservation: v23–v32 belong to the existing grill workstreams.
   This archive assigns v33 to W1 and moves the unstarted F1 range to
   v34+, recorded in `2026-09-07-grill-workstreams.md`. Preserve the reserved identifiers when those cards merge;
   never renumber an already applied migration. Recheck master's ledger and
   reservation table at the implementation branch cut.
5. Stamp policy when the score first creates its Energy row. Under
   `energyEvidence`, deadline remains commit time plus the configured grace.
   Under `immediateNeutral`, deadline is the commit time and the row becomes
   terminal inside that same transaction. Keep the existing
   `neutralUnavailable`, 1/1, nil balance/tier/phone identity and
   `recoveryUnavailable` evidence shape. Preserve formula/evidence/rules
   versions; do not fabricate an attestation. Policy remains server-only: no
   new public status or wire schema is required.
6. Runtime configuration affects **new scores only**. Migrated and already
   pending evidence rows keep their challenge, policy and original deadline.
   Terminal rows, frozen copy, receipts and delivery intents are immutable.
   An immediate workout stays terminal if the deployment later returns to
   evidence mode; an old evidence workout still accepts evidence after a
   deployment switches to immediate mode. No startup conversion sweep.

## Atomic write contract

The full production `SQLiteWorkoutScoreStore.commit(...clueScrollChance:)` in
`SQLiteStores.swift` already writes the award, history, Energy debit, bonuses,
drops, rolling bests and event shell. Immediately after
`writePendingWorkoutEventShell` and its existing initial-score failpoint, run
the immediate policy's neutral transition and the shared
`SQLiteWorkoutOutcomeFinalizer.finalizeWorkoutOutcome`, **inside the same
`database.writer.write` closure and before returning**. All overloads which
delegate to this full commit inherit it; XP-only test/grant overloads acquire
neither an Energy row nor an event.

Extract an internal neutral transition helper from
`SQLiteRecoveryEnergyXPStore.swift`. It receives the caller's `Database`,
`UserID`, workout ID and terminal time. Its compare-and-set requires that user's
`pending` row and either persisted `immediateNeutral` policy or an expired
`energyEvidence` deadline. Both policy cases read the stored row; current
deployment configuration cannot override its policy. Scope the touched Energy
lookup/update/outcome helpers by `UserID`, including duplicate attestation
reads. The timeout sweep enumerates all users and passes each row's own user
to the same helper.

Provide the score store with the same default content provider, delivery gate
and finalizer construction used by the Energy store. `SQLiteStoreSet` forwards
`deliveryCreationEnabled` to both. Preserve internal deterministic ID/failpoint
injection for tests. APNs network delivery remains outside these transactions.

| Trigger and live state | Action and exact call path | Stable keys / stale guard | Failure, batching and visible result | Proof |
|---|---|---|---|---|
| `POST /webhooks/hevy`; new workout; immediate policy | Processor → full score commit → neutral transition → outcome finalizer | Existing global `(workout_id, kind = earned)` award claim, with user-scoped reads/writes; persisted event source key; receipt event ID; existing unique event/device/revision delivery key | One workout transaction; rollback the entire score on any failure. One terminal readable receipt, existing rendered summary/level copy. No phone consent action. | `immediateScoreIsTerminalBeforeReturn`, `immediateFailureRollsBackWholeScore` |
| Same trigger; new workout; evidence policy | Existing full score commit creates pending Energy and event shell | Same award/source keys | One workout transaction; no public outcome/receipt/delivery until terminalisation | `evidenceDefaultStillWaits` |
| `PUT /energy/workouts/:workoutID/xp-finalisation`; evidence pending, complete valid claim before deadline | Existing `apply` → finalizer in one writer transaction | User + challenge + versions + debit cursor; pending compare-and-set | One workout; same tier/rational and existing copy; full terminal-write rollback on failure | Existing boundary suite plus `policySwitchNeverRewritesTerminalRows` |
| Same route; unavailable evidence before deadline | Existing informative pending result | User + challenge; pending row remains unchanged | No terminal write; no receipt | Existing unavailable-evidence test |
| Same route at/after deadline, or timeout sweep over due pending rows | Shared neutral transition → finalizer | User + pending + stored policy/deadline; stable source/receipt/delivery keys | Sweep remains bounded by existing limit; one transaction per workout. A failing row remains pending for retry, other rows may finish. | Existing exact-boundary/race/failpoint tests |
| Duplicate webhook after success/reopen | Existing award/ingest duplicate handling | Award key claimed before any new score write | Zero new XP, event, receipt or delivery; original copy survives | `immediateDuplicateAfterReopenIsNoOp` |
| Late attestation for immediate terminal row | Existing neutral terminal duplicate result | Correct user + challenge; terminal cannot be rewritten | No writes regardless of claimed balance; wrong user reads `notFound` | `lateImmediateAttestationCannotRewrite`, `theUserReachesTheLedgerAndTheScoreStore` |
| Existing terminal row of either policy; timeout scan or new deployment policy | Read existing result / skip row | Terminal status and persisted policy | No regenerated copy, receipt or push | `policySwitchNeverRewritesTerminalRows` |
| Invalid/unknown configuration, corrupt stored policy, or inconsistent progression | Configuration error or existing typed corruption/validation error | Validate before mutation; transaction owns all writes | No fabricated fallback or partial award | `unknownPolicyRejected`, `inconsistentProgressionRollsBack` |

Allocation cap is not applicable: this transaction records the scorer's exact
award, with no allocation or batch-apply control. Random event/delivery IDs are
identities generated inside the award's transaction, not idempotency keys;
existing relational uniqueness supplies idempotency. The physical award key is
`(workout_id, kind)`, not a per-user composite key. W1 preserves it and does not
claim that two users can reuse a source workout ID.

## Stats and receipt reconciliation

Keep the existing immutable workout set trace and
`RecoveryEnergyXPOutcomePayload.baseXP/awardedXP` contract. That Energy payload
describes **trace XP multiplied by Energy**; it does not include the separate
`muscle_memory_event` ledger. Changing its base to include a bonus would silently
change workout-history semantics and break set/exercise reconciliation.

The progression receipt must include the actual muscle-memory bonus, because
Stats already does. Its `WorkoutOutcomeEnergyXP` embeds only status, tier and
rational, so this requires no new public fields:

- Use `readTotals(in:for:)` as the single source for both Stats and finalizer
  totals. Extend it with a defaulted `excludingEarnedWorkoutID` argument that
  excludes the target's earned `xp_event` and `muscle_memory_event` rows,
  retaining all granted XP, all decay, and other terminal workouts. Pending
  workouts remain invisible under the existing projection SQL.
- Read before totals using that exclusion, after totals without it, and the
  target's stored trace and bonus amounts in the finalizer's transaction.
  For each skill, `receiptAward = (traceXP + storedBonusXP) × EnergyRational`.
  Do not recalculate `MuscleMemory.bonus` at finalisation time.
- Replace the current `outcome.totalXP == terminalEnergy.awardedXP` check with
  two checks: `sum(traceXP × rational) == terminalEnergy.awardedXP` and
  `sum(receiptAward) == terminalEnergy.awardedXP + sum(storedBonusXP × rational)`.
  Use `WorkoutHistoryConstants.default.reconciles` for fractional comparisons.
  Also validate `after.total == before.total + receiptAward` for every skill;
  inconsistent/nonfinite stored totals roll back instead of freezing a false
  level transition. Keep the existing payload range checks.
- Store actual before/after totals and their levels in the outcome, and derive
  both total levels from the shared totals. `WorkoutOutcomePayload.validated`
  remains a boundary validator; canonical presenter copy uses this frozen
  receipt. No client rebuilds historical transitions from today's Stats.
- Preserve existing terminal receipts byte-for-byte. Correctness applies to
  newly terminalised outcomes, including old pending workouts; there is no
  retrospective notification reissue.

The legacy workout-history total remains the Energy-adjusted set trace in W1;
its difference from the progression receipt is exactly the separately logged
muscle-memory bonus. W1 does not label that trace as an all-in progression
receipt. The first-slice history task must present the bonus explicitly or use
the canonical receipt for its headline before declaring all UI XP consistent.

**Pinned fixture:** reuse the shipped realistic bench values in
`SQLiteWorkoutOutcomeFinalizerTests.testBenchOutcomeUsesStoredEnergyRationalForAwardsLevelsAndCopy`:
Chest `340.09717950828417`, Triceps `112.23206923773378`, total
`452.3292487460179`. With no prior ledger and immediate 1/1, receipt and Energy
award are both that total, whole notification XP is `452`, and every skill's
after level matches `SQLiteSkillXPStore.totals`.

For the bonus regression, start from that bench fixture and seed prior Chest
earned `1,000`, decay `500` and no prior bonus. Current Chest is `500` (level 5),
peak level 9 starts at `969`, and existing `MuscleMemory` gives
`min(340.09717950828417, (969 - 500) / 2) = 234.5` bonus. At 1/1 the Chest
receipt is `574.5971795082842`, after XP `1,074.5971795082842` (level 9), and
the whole session receipt is `686.8292487460179`; Energy trace award stays
`452.3292487460179`. Total level moves from 19 to 24. Assert the actual stored
rendered presentation says `5 levels gained!` and
`Chest 5 → 9 · Triceps 1 → 2 · +686 XP.`. At evidence 3/4 or 11/10, both trace
and stored bonus take that same rational; derive expectations from these
fixture inputs rather than inventing new scoring constants.

## Mini tasks and TDD punch card

### W1.1 — Durable, selectable policy

**Files:** `Sources/IronroadServer/Stores.swift`, `ServerConfiguration.swift`;
`Sources/IronroadPersistence/Database.swift`, `SQLiteStoreSet.swift`,
`SQLiteStores.swift`, `SQLiteRecoveryEnergyWorkoutDebitStore.swift`,
`SQLiteRecoveryEnergyXPStore.swift`; both server entrypoints. Tests:
`ServerConfigurationTests`, `QAServerConfigurationTests`, `DatabaseTests`,
`MigrationLedgerTests`, `SQLiteStoreSetTests`.

- [x] Claim `en-workout-only-xp` on the implementation branch and follow
  the roadmap publish/commit contract. Confirm v33/F1 reservation is resolved.
- [x] Write red tests: default/exact/blank/unknown env values; QA passthrough;
  migration from populated v22 with pending, applied and neutral rows; preserved
  challenges/deadlines/terminal data; default policy backfill and reopen;
  unknown stored policy rejection; migration ledger includes the new ID.
- [x] Implement the enum/parser/additive column/stamp and pass configuration
  through both actual composition roots. Keep evidence as the default and all
  prior grace bounds intact. Observe focused tests fail before the change and
  pass afterward with nonzero test counts.
- [x] Commit `workouts: persist the XP finalisation policy`.

### W1.2 — Share effective totals and freeze accurate levels

**Files:** `Sources/IronroadPersistence/SQLiteStores.swift`,
`SQLiteWorkoutOutcomeFinalizer.swift`; tests in
`SQLiteWorkoutOutcomeFinalizerTests.swift` and `SQLiteMuscleMemoryTests.swift`.

- [x] Write red tests `outcomeUsesDecayedBeforeTotals`,
  `outcomeIncludesStoredMuscleMemory`, `outcomeRetainsGrantedXP`,
  `outcomeUsesTerminalisationOrder`, `outcomeTotalsAreUserScoped` and
  `inconsistentProgressionRollsBack`. Parameterise neutral/normal, 3/4 and 11/10;
  retain the existing 1/4 fixture test. Seed another user's distinct workout
  and preferences for isolation tests; no accounts provisioning change.
- [x] Implement the shared excluded-earned read and the two independent
  trace/bonus reconciliations above. Assert stored payloads and exact rendered
  presentation, not source substrings or merely a nonnil outcome. Confirm the
  pinned bonus example would fail against the old finalizer.
- [x] Commit `outcomes: use the same progression totals as Stats`.

### W1.3 — Terminalise immediate scores atomically

**Files:** `SQLiteStores.swift`, `SQLiteRecoveryEnergyXPStore.swift`,
`SQLiteStoreSet.swift`, `SQLiteWorkoutOutcomeFinalizer.swift`; create
`Tests/IronroadPersistenceTests/SQLiteImmediateWorkoutOutcomeTests.swift` and
extend `SQLiteStoreSetTests.swift` and the current-schema assertion in
`DatabaseTests.swift`. The coordinator approved `Package.swift` ownership for
adding the existing `HummingbirdTesting` product to the persistence test target;
the production dependency graph is unchanged.

- [x] Write red tests for every named state/write cell above. Exercise every
  existing terminal failpoint through the **initial score transaction**,
  including after Energy update, header, skill rows, presentation, receipt and
  deliveries. Assert award/history/debit/bonus/drop/best/event/receipt/delivery
  writes all roll back; retry succeeds once.
- [x] Implement the shared neutral helper and immediate call immediately
  after the existing event shell/failpoint. Keep legacy event eligibility:
  `(nil marker, nil shell)` yields no retroactive event; a partial pair is
  corruption. Forward content/delivery configuration to the score finalizer.
- [x] Cover zero XP, positive XP without a level crossing, one/multiple skills
  levelling, out-of-order/backdated workouts, pending evidence alongside an
  immediate workout, push disabled with a registered device, push enabled
  with registered devices, notifications opted out, late correct/incorrect
  challenges and wrong-user claims. Keep `reward: nil` in the public outcome.
- [x] Add a composed-router test in the persistence test target using
  `SQLiteStoreSet` + `ServerComposition` and the shipped bench fixture. Build
  settings from `ServerConfiguration`, send the real webhook route, drain the
  returned runner, then read `/skills`, `/outcomes` and `/energy/xp-challenges`.
  Immediate mode yields terminal progression/outcome and no challenge without
  any phone write; evidence default yields pending/no progression. Read the
  same outcome after a duplicate webhook and database reopen.
- [x] Commit `workouts: finish immediate XP and outcomes in one transaction`.

### W1.4 — Full verification and operator handoff

- [x] Run the complete canonical Swift gate and paste its final counts:
  `./scripts/test.sh`. Focused green runs alone do not satisfy this checkbox.
- [x] Run `swift build -c release --product ironroad-server` and
  `swift build --product ironroad-qa-server`.
- [x] Run `./scripts/regenerate-project.sh --check`, then both compile gates:

  ```sh
  xcodebuild -project Ironroad.xcodeproj -scheme Ironroad -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
  xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
  ```

- [x] Migration changes require the Linux gate and production image build.
  These commands use the Dockerfile's pinned Swift 6.2.4/Jammy build environment
  and installed SQLite development headers, with a separate Linux build cache:

  ```sh
  docker build --target build -t ironroad-w1-build .
  docker run --rm --mount type=bind,src="$PWD/scripts",dst=/build/scripts,readonly --mount type=bind,src="$PWD/qa/fixtures",dst=/build/qa/fixtures,readonly ironroad-w1-build ./scripts/test.sh --jobs 2
  docker build -t ironroad-w1-check .
  ```

  Record toolchain, nonzero migration test counts and full-suite result. The
  script and fixture bind mounts are required because the production Dockerfile
  does not copy `scripts/` or `qa/fixtures/`; the full suite reads the template
  fixture from that source-relative path. Do not call macOS tests Linux proof.
  If a suitable Docker host is unavailable, leave this gate explicitly owed
  and keep the implementation PR draft; implementation can still proceed.
- [x] `RUNBOOK DELTA`: update `README.md`'s configuration table,
  `docs/operations/production-runbook.md`, `docs/operations/qa-rig.md` and
  `HANDOVER.md` with the exact policy values/default, future-only semantics,
  old-pending timeout behaviour, unchanged 1× wire representation, v33
  migration reservation, and the remaining S1/S2/full-slice release gate.
  Record the delta in this implementation PR and final handoff. This repo
  configures local runbooks, not the unrelated Foundry example's external PR.
- [ ] `OPERATOR TODO`: during the later release, back up and rehearse migration
  on a disposable copy using `verify-sqlite-backup.sh` and
  `rehearse-sqlite-migrations.sh`; select `immediateNeutral` explicitly only
  after the first-slice prerequisites pass. W1 does not change Fly settings,
  register Hevy webhooks, import production workouts or enable APNs.
- [x] Run `git diff --check`. Record unchanged scoring-version/formula files,
  configuration-to-composition evidence, state matrix coverage and remaining
  operator work. Release the node to `branch` only when its gates pass; merge
  and live states require their own later evidence.

## HANDOFF NOTES

- Current phase: W1.1–W1.4 implemented and independently reviewed; all implementation gates passed. Archive PR #54 merged before this implementation.
- Merged: PR #55 as `67a24f5`; 25 implementation and runbook files were verified against tested source `c25e830` on master. Next: integrate the remaining first-slice cards. The later backup/rehearsal and production configuration steps remain operator work; W1 does not deploy the slice.
- W1.1 verification: 63 tests in 7 suites passed with `./scripts/test.sh --jobs 2 --filter 'ServerConfigurationTests|QAServerConfigurationTests|MigrationLedgerTests|SQLiteWorkoutXPPolicyTests|SQLiteRecoveryEnergyXPStoreTests|SQLiteStoreSetTests'`. Initial red run: 58 tests, 41 issues including the W1.2 receipt regressions. Logs: `/tmp/ironroad-w1-policy-red.log` and `/tmp/ironroad-w1-policy-green.log`.
- W1.2 verification: 42 tests in 3 suites passed with `./scripts/test.sh --jobs 2 --filter 'SQLiteWorkoutOutcomeFinalizerTests|SQLiteMuscleMemoryTests|SQLiteRecoveryEnergyXPStoreTests'`. Includes reversed terminalisation with two stored bonuses and nonfinite decay on an unawarded skill, through evidence and timeout paths. Log: `/tmp/ironroad-w1-totals-green.log`.
- W1.3 verification: 36 tests in 4 suites passed with `./scripts/test.sh --jobs 2 --filter 'SQLiteImmediateWorkoutOutcomeTests|SQLiteStoreSetTests|SQLiteWorkoutOutcomeFinalizerTests|SQLiteWorkoutXPPolicyTests'`. Initial meaningful red: immediate cases 0, 10 and 120 XP returned no terminal outcome; evidence default passed. Logs: `/tmp/ironroad-w1-immediate-red.log` and `/tmp/ironroad-w1-immediate-green.log`.
- Full native verification: `./scripts/test.sh --jobs 2` passed **1,838 tests in 207 suites**, Apple Swift 6.3.3 on arm64 macOS. The first full run identified the old assertion that `event_schema_version` was the last Energy column; it now pins both final columns through v33. Log: `/tmp/ironroad-w1-full-suite.log`.
- Native executable builds passed at source checkpoint `c25e830`: `swift build --jobs 2 -c release --product ironroad-server` (279.99 seconds) and `swift build --jobs 2 --product ironroad-qa-server` (7.38 seconds). Logs: `/tmp/ironroad-w1-release-build.log` and `/tmp/ironroad-w1-qa-build.log`. `git diff --check` passed before the checkpoint. These are macOS builds, not Linux migration proof.
- Checkpoint commits: `80f1778` (W1.1 persisted policy), `2340a54` (W1.2 Stats/outcome reconciliation), `c25e830` (W1.3 immediate transaction, composition proof and runbooks). Roadmap-only checkpoint commits are coordinator-owned.
- State/write coverage: the initial event-shell failpoint and all six terminal failpoints roll back the complete score, including XP, history, debit, muscle memory, equipment/pet/session/clue drops, rolling bests, event children, receipt and delivery. Retry and reopened duplicate tests preserve one original result. Parameterised push/opt-out, old pending evidence beside immediate/backdated work, two-user read/receipt isolation, nil phone evidence and shared content-provider tests pass. Legacy eligibility, unavailable evidence and timeout cases remain covered by the existing suites.
- Composition proof: configuration reaches both actual entrypoints and `SQLiteStoreSet`; the composed test posts the real webhook twice, drains ingest and reads Stats, outcomes and Energy challenges under both policies, then reopens SQLite. Energy routes deliberately keep their existing Foundation numeric-date codec; only the test decoder was adjusted to match the existing client contract.
- Runbook delta is in `README.md`, `docs/operations/production-runbook.md`, `docs/operations/qa-rig.md` and `HANDOVER.md`: exact mode/default, persisted future-only semantics, old timeout continuity, neutral wire shape, v33/F1 reservations, trace versus muscle-memory receipt, and S1/S2/full-slice release prerequisites. No Fly setting, secret, webhook registration, production import or APNs configuration changed.
- Scope note: `Package.swift` adds only the already installed `HummingbirdTesting` product to `IronroadPersistenceTests`, as explicitly approved by the coordinator for the composed-router proof. No new package or production dependency. No file under `Sources/IronroadCore` or any scoring/version formula file changed.
- Expected result: independently usable optional server policy plus correct
  newly terminalised receipts. This is not the full mini-app release.
- Fixed decisions: evidence default; persisted future-only policy; immediate
  1/1; shared writer transaction; stored muscle-memory bonus; trace Energy
  payload unchanged; no scoring formula/version change; no historical reissue.
- Verification recorded below and above: red/green focused tests, full Swift counts, both
  server builds, Xcode compile gates, Linux migration/full-suite and image
  result, exact source commit and runbook delta. Do not pre-tick these.
- Integration watchpoints: `s1-projection` also edits `Database.swift` and
  `SQLiteStores.swift`; its later replay must retain policy and historical
  terminal Energy facts. History UI must explain the separate bonus when it
  displays the progression receipt and immutable set trace together.

### Coordinator platform checkpoint (2026-09-09)

- Source under test: `c25e830`; subsequent changes through `26e7a90` are documentation/roadmap only. Independent source review of W1.1–W1.3 found no blocking issue.
- Project regeneration check passed, including its five script tests (`/tmp/ironroad-w1-project-check.log`).
- Both generic Apple Simulator builds passed with `-configuration Release -jobs 2 -derivedDataPath /tmp/ironroad-w1-derived-data CODE_SIGNING_ALLOWED=NO`, for the `Ironroad` iOS scheme and `IronroadWatch` watchOS scheme. Logs: `/tmp/ironroad-w1-ios-build.log`, `/tmp/ironroad-w1-watch-build.log`. These are compile checks, not signed runtime or physical-device evidence.
- Linux tests use an isolated Colima profile and the Dockerfile-pinned Swift 6.2.4/Jammy image, reported `aarch64-unknown-linux-gnu`, with SQLite 3.37.2. The host Docker credential helper is unavailable; a temporary empty Docker configuration and the explicit isolated profile socket avoid changing global credentials/settings.

- The first isolated Linux run reached all 1,838 tests but failed one existing display-copy test because the exported test context omitted `qa/fixtures/exercise-templates.json`. Added `qa/fixtures` to the immutable source export and the full-image test command’s read-only mounts. This was a fixture-packaging error; no test was skipped and no production fix was inferred from that failure.
- The corrected full Linux run passed **1,838 tests in 207 suites**, including both Migration Ledger tests and the populated-v22 policy migration/reopen test. Log: `/tmp/ironroad-w1-linux-tests-complete-fixtures.log`. To reuse the isolated Linux cache, the actual run used the Dockerfile's build-stage dependency prefix (`ironroad-w1-deps`) and an immutable `git archive c25e830` of `Package.swift`, `Package.resolved`, `Sources`, `Apps/Shared/Orchestration`, `Tests`, `scripts` and `qa/fixtures`, with a separate Docker volume mounted at `/build/.build`; it ran `./scripts/test.sh --jobs 2`. This is the same pinned Linux compiler, headers, package graph and source as the production build stage, not a macOS substitute. The full suite was not repeated after the unchanged source was compiled into the release image.
- Both production Docker gates passed: build stage `ironroad-w1-build` (`sha256:ae502db41534717bf36cc71006a2ca8e909c0de895696bc2043740de7c9157fc`) and final image `ironroad-w1-check` (`sha256:7ce7cdf8dc4b8b4ab958b6808208ba82633249b6abc49fbc4cd645af48dba81d`). Logs: `/tmp/ironroad-w1-docker-build-stage.log`, `/tmp/ironroad-w1-docker-image.log`. Images are local verification artifacts; neither was pushed or deployed.
- Final `git diff --check` passed. The review and platform checks cover source checkpoint `c25e830`; subsequent W1 commits change only documentation and the roadmap. Scoring formulas and version files remain unchanged. The Claude Artifact publisher is unavailable in this session; the roadmap's GitHub Pages mirror is published after each committed state change.
