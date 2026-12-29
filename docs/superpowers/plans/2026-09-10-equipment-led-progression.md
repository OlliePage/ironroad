# Equipment-led progression — programme and punch cards

**Date:** 2026-09-10. **Status:** plan archive; runtime work has not started.
**Plan node:** `pr-equipment-xp-plan`.
**Binding direction:** [mechanics amendment](../../product/2026-09-10-equipment-led-progression-and-loot.md).
**Additional request:** [personal-record XP bonus](../../product/2026-09-10-personal-record-xp-bonus.md).

Deliver lower early XP, substantial earned equipment progression, genuine
workout loot and a personal-best XP bump inside the existing app. Preserve the
live Hevy → Fly → Stats → per-skill push loop throughout. The first task is a
measurement tool; select the new numbers from its evidence before introducing
a new production scoring version.

## What is already true

The live v8 server on `ironroad.fly.dev` ingests real workouts. September 9
physical notifications reached both devices, and deletion restored the prior
levels. That test arrived via periodic discovery; direct Hevy webhook delivery,
phone-away Watch proof and detailed physical notification interactions remain
open. Read the [saved proof](../../operations/2026-09-09-real-workout-push-proof.md).

The current high award was reproduced from valid recorded 32 kg rows and
bodyweight failure sets. Zero-weight weighted sets were correctly skipped.
New balance is a product change, not an undiscovered zero-weight repair.

Source audit baseline: master `833d07e8`, after PR #63. Concurrent Watch visual
work has its own claims; rebase/reconcile before implementation and preserve it.
This archive changes no runtime source, scoring constant, live row, Fly release
or installed device build.

## Implementation inventory

| Surface | Current production path | Necessary change |
|---|---|---|
| Formula/projection | `ScoringVersion.swift`, `WorkoutScoring.swift`, private fold in `Projection.swift` | Preserve v1/v2; shared incremental calibration seam; new immutable version after selection |
| Workout gear | `Equipment.swift`, `SQLiteEquipmentStore.swift`, `equipment_drop` | One Barbell, one weapon slot, item-type ownership, workout-only provenance, no requirements |
| Generic gear | `Item.swift`, `ItemCatalog.swift`, `DamageType.swift`, `SQLiteFightStore.swift` | Already has generic IDs, worn slots, quantity and skill requirements; add versioned training effects and converge ownership instead of adding a third catalogue |
| Workout ingest | `ScoringWorkoutProcessor.process` → `SQLiteWorkoutScoreStore.commitScore` → causal replay/finalizer | Frozen prior gear, selected loot input, atomic rules/draw/result stamp; new source revisions cannot reroll |
| Session loot replay | `SessionDrops.swift`, `SQLiteProjectedSessionDrops.swift` | Version current nine indexed draws and entry identities before changing the table; retain unopened/opened/clue policy |
| Outcome | `SQLiteWorkoutOutcomeFinalizer.swift` currently writes `reward: nil` | Explicit reward pointer/summary if the selected presentation uses the receipt; new bag rows alone are insufficient |
| Derived Health awards | `WorkoutScoring.grade`, derived-award routes/stores | Separate path from Hevy. Include runs in calibration and actual loot/gear integration before claiming all workouts work |
| Phone | `Apps/iOS/PhoneEquipmentViewModel.swift`, `PhoneEquipmentScreen.swift`, `Apps/Shared/SkillsAPIClient.swift` | Existing equipment/Inventory reads narrow `/equipment`; generic `/bag` is separate |
| Watch | `WatchEquipmentReadModel.swift`, `AppsTests/watchOS/WatchEquipmentReadTests.swift` | Read-only gear, compiled-catalogue equality validator, workout-only source ID. Needs source-neutral DTO/cache and narrowly authorised mutations |
| Existing fight loot | `SQLiteFightStore`, `FightEngine`, `DropRoll`, `SpeciesRegistry` | Ordinary/boss loot already exists; source eligibility for training gear remains open. Current fight opening accepts any known species without encounter gating |
| PB detection | `HevyModels.swift`, `LiftingXP.RollingBest`, source history | Public API has no documented PB flag; add a separate all-time-record projection and baseline coverage. Do not seed scoring intensity references from a PB backfill |
| Indirect economy | `SQLiteJourneyStore` reads adjusted pre-P XP × Energy | Report Move Point/base-award impact of new gear/base. Do not silently change unrelated world tuning |

## Order, ownership and fan-out

Only E0 is fully dispatchable now. E1–E7 are bounded punch cards with explicit
entry gates; their final work orders must pin the selected constants, schemas,
migrations and endpoint payloads. They are not seven ready-to-run builders.

| Card / roadmap node | Work | Entry gate / parallel opportunity |
|---|---|---|
| E0 / `pr-xp-pacing-calibration` | Offline seeded calibration and evidence report | Ready now; [complete work order](2026-09-10-progression-calibration.md) |
| E1 / `it-progression-contracts` | Selected rules, shared item authority, versioned DTOs and restricted item-write foundation | E0 results reviewed; sole owner of core item contracts, `Package.swift`, auth and migration reservations |
| E2 / `in-equipment-xp-loot` | Versioned workout gear/loot scoring, history and replay | E1 merged; backend owner |
| E3 / `sh-phone-progression-items` | Phone inventory/equip/reward presentation | E1's real server contract merged; can run alongside E2/E4 |
| E4 / `sh-watch-progression-items` | Native Watch open/equip/results using restricted authority | E1 merged; can run alongside E2/E3 |
| E7 / `pr-personal-record-bonus` | Historical PB baseline, record detection and bonus | E0/E1 plus selected record metrics/bonus; own its new record store, coordinate score/projection edits with E2 |
| E5 / `pl-equipment-progression-release` | Integrate, migrate, deploy and physically prove the chosen release scope | E2/E3/E4 integrated; E7 also required before declaring the PB feature live |
| E6 / `fi-progression-loot-sources` | Later regular-fight/boss progression loot policy and integration | Source eligibility/encounter policy selected; independent of first workout-gear release |

Use at most three builders plus one coordinator. Separate worktrees; explicit
file ownership; one coordinator reserves migrations and integrates shared
changes. E1 supplies working backwards-compatible server contracts before
clients fan out. E2/E7 serialize changes to `Projection.swift`,
`ScoringWorkoutProcessor.swift` and `SQLiteStores.swift`; independent PR-record
history parsing can proceed alongside E2. Agents must not merge/deploy each
other's work, invent new tabs or choose different constants.

Each runtime card gets its own reviewed work order/PR at dispatch. If a real
prerequisite PR is still unmerged, state its actual URL and dependency; do not
invent PR numbers, use dummy wave tags or merge clients calling absent routes.
Independent review uses the same acceptance matrix as the implementer.

## Punch cards

### E1 — Rules, catalogue and authority foundation

- [ ] Record Ollie's selected starting rates, P policy, gear tiers/requirements,
  loot basis/odds and current-versus-peak eligibility behavior from E0's report.
  Retain uncapped multiplicative stacking and real dry/lucky outcomes.
- [ ] Define one canonical item identity/slot/requirement/effect model, extending
  existing generic types. Specify duplicate/unique ownership, acquisition IDs
  and `workout/fight/boss` provenance without mandatory `sourceWorkoutID`.
- [ ] Specify legacy Barbell migration/compatibility so owned/worn items and
  historical 105/100 effects are preserved; prevent two simultaneous weapon
  authorities. Explain any continuing old-client read adapter.
- [ ] Pin versioned catalogue/loot/scoring schemas and boundary validators;
  pin first-successful-ingest gear snapshot fencing against concurrent equips.
- [ ] Design and implement narrow item-management authority, separately scoped
  from read, notification and broad APP_WRITE. Pin exact permitted routes,
  phone provisioning/automatic transfer, revocation and old-client behavior.
- [ ] Reserve migration IDs against current master and the F1 accounts ledger:
  **v37+ is already reserved**; do not assume it is free. Test populated old
  databases, user isolation, reopen and corrupt/unknown version rejection.
- [ ] Extend `ItemCatalogTests`, `EquipmentTests`, `SQLiteEquipmentStoreTests`,
  route tests and connection-envelope tests. Narrow credentials must fail on
  rescore/admin/fight/arbitrary-XP writes.
- [ ] RUNBOOK DELTA: schema compatibility, credential scope/provisioning and
  rollout order. This foundation must expose real routes before client dispatch.

### E2 — Gear and loot through actual workout ingestion

- [ ] Register the selected new scoring/loot versions without mutating old ones.
  New workout flow captures prior gear, calculates trace/XP/loot input and saves
  stable entry draws/results in one causal transaction. A new drop cannot boost
  its own workout.
- [ ] Replace pre-gear-only table input under the new version. Preserve the
  old nine-draw interpretation and old effect values for historical inputs.
- [ ] Make acquisition/opening semantics coherent across Barbell and ordinary
  session rewards; opening never supplies a fresh random opportunity.
- [ ] Implement the selected no-guarantee pet policy, including future sessions
  at level 99. Preserve already owned pets; do not force a retrospective drop.
- [ ] Wire Health-derived workout awards for supported runs/cardio into the
  same reward contract, with source identity/deduplication. Test that mirrored
  Hevy/Health evidence cannot create a second opportunity for one workout.
  Enumerate unsupported modalities honestly in the delivery record.
- [ ] Keep Stats, result XP and stored bonus breakdown reconciled. If rewards
  are shown in canonical receipts, wire the actual finalizer/DTO/content path;
  preserve frozen old receipts/notices and use corrections for source changes.
- [ ] Extend `ScoringReplayAgreementTests`, `SQLiteProjectedSessionDropTests`,
  `SQLiteSessionDropTests`, `ScoringWorkoutProcessorTests` and real composition
  tests. Include historical gear, source edits/deletes, failpoints and restart.
- [ ] RUNBOOK DELTA: version selection, preserved history, diagnostics, copied-DB
  verification and separately named rescore procedure. No implicit rescore.

### E3 and E4 — Phone and Watch, in parallel

Each platform's owner must tick its own complete route/state checklist:

- [ ] Inventory: empty, unopened reward, no-drop result, owned item, duplicate,
  below requirement, equipped, unknown newer catalogue entry and cached offline.
- [ ] Item inspection: shared art/name, source, rarity, exact requirements and
  active effects, using server values and the existing Ironroad visual system.
- [ ] Open/equip/unequip: real endpoint calls, pending progress, typed rejection,
  lost response, retry after relaunch and simultaneous second-device change.
- [ ] Result/log: actual recorded reward and XP breakdown; PB contribution when
  that server feature is available. No client recalculation of historic levels.
- [ ] Skills/notifications: canonical totals, clear current/base slash and one
  congratulations per skill at its maximum new level. Global top notification
  presentation, channel-sized skill art, native dismissal; no Continue/Skip.
- [ ] Scope switch and cancellation: old results/retries cannot enter a new
  connection. Unknown item metadata cannot silently blank the whole inventory.
- [ ] Watch-specific: initial configuration on phone, automatic restricted-key
  transfer, direct server actions with the phone unavailable, durable cache
  timestamps and truthful network errors. No manual long-key entry.
- [ ] Existing phone tabs and Watch honeycomb/recenter navigation remain. Battles
  can remain on phone; no new Journey screen or alternate app root.
- [ ] Extend Watch held-read/cache tests and create phone/Watch mutation tests
  asserting rendered enabled/disabled/pending/success states. Use both supported
  watch sizes and large text; signed host tests cover real bundle behavior.
- [ ] RUNBOOK DELTA: capability refresh and device update instructions, plus
  physical acceptance steps; compile-only gates do not prove Watch connectivity.

### E7 — Personal-record bonus

- [x] API feasibility checked and documented: no supported PR marker today.
- [ ] Finish the [PRB metric/bonus contract](../../product/2026-09-10-personal-record-xp-bonus.md)
  after the calibration comparison. Record all-time history coverage independently
  of the scoring best; no historical XP/loot/notifications during baseline import.
- [ ] Implement versioned strict-improvement detection and atomic bonus trace;
  first baselines, ties, repeated templates, decay, edits and late imports must
  follow the selected policy. Reuse the shared chronological scoring path.
- [ ] Integrate the real receipt and both client explanations; verify existing
  per-skill pushes reflect the final canonical award without a second award.
- [ ] RUNBOOK DELTA and source/rollback tests as listed in PRB. A separate
  source-confirmed record adapter can replace inference if Hevy later exposes it.

### E5 — Release and physical proof

- [ ] Integrate only completed cards, reconcile source and generated project,
  run full package/Apple/Linux gates and independent review on the exact head.
- [ ] Rehearse migrations on a private verified production copy; compare XP,
  ownership, old unopened/opened rewards, history and unrelated world state.
  Run integrity/FK checks and rollback/restart/retry tests on Linux.
- [ ] Document exact scoring/loot versions, enabled modalities and PB status.
  Define the cutover as forward-only; a pre-cutover source that is newly imported
  needs a declared stamped-version rule. Preserve previously scored rows.
- [ ] Deploy the qualified image to canonical Fly, verify health/auth/readback
  and ingestion. Capture real Hevy webhook delivery separately from fallback
  polling; do not reuse September 9 polling as webhook proof.
- [ ] Update the existing physical iPhone/Watch apps. Prove initial phone setup,
  subsequent phone-away Watch open/equip, simultaneous device consistency and
  subsequent matching workout XP under the frozen new effects.
- [ ] Prove real per-skill push delivery and device receipt, skill artwork,
  native dismissal and navigation. Track provider acceptance separately from
  observed device presentation. Preserve/reconcile the disposable test normally.
- [ ] RUNBOOK DELTA: source revision, release image, database/migration versions,
  device builds, rollback target and remaining limitations in a dated release
  record. Mark nodes live only when their specific evidence exists.

### E6 — Later fights and bosses

> Built 28 December 2026: `docs/superpowers/specs/2026-12-28-fight-gear-design.md`.

- [x] Resolve whether these sources can drop future-training-XP equipment;
  retain no direct combat XP. Item-source eligibility must distinguish that
  from lamps/potions instead of relying blindly on `ledgerSide`.
- [x] Add encounter eligibility to the actual fight-opening path if selected;
  today it accepts any known species. (Not selected: a fight may still be opened
  against anything, and only what the road holds can leave a piece.) Pin fight/catalogue/drop version or frozen
  input so client/server replay cannot disagree after a content update.
- [x] Reuse canonical owned/worn state and reward provenance, with one
  victory/result claim and atomic reward credit. Extend `SQLiteFightStoreTests`,
  `FightPropertyTests` and route tests; no workout is required to test a fight.
- [ ] Include fighting's acquisition contribution in a separate calibrated
  scenario. It is not an assumed source needed for the workout-only career.
  (A worked example only, so far.)

## Durable-write and stale-state matrix for runtime work orders

E1 must turn these named semantics into exact versioned request/response
fields, SQL constraints and test names before E2–E4 start. Current routes are
shown as integration anchors, not a fabricated completed new API.

| Trigger / live state | Semantic action / existing route | Primary and secondary identities / stale guard | Atomicity, failure and visible result | Required proof |
|---|---|---|---|---|
| New eligible source workout | `ScoringWorkoutProcessor` → full score commit; Hevy webhook/import or derived award | Existing earned-award source claim; user + source ID; source revision and gear/progression cursor; new loot version/entry identity | One workout transaction for XP/loot/source state; rollback together. No APNs network call inside it | Retry/restart/duplicate and failpoint integration |
| Won terminal bundle, unopened | Open fixed reward; `POST /drops/:workoutID/open` | User + immutable reward source; bag credit identity; terminal/unopened compare-and-set | One bundle per transaction; credit and mark opened together. Lost response retried returns same award | Two-device race and repeat-open |
| Pending/deleted unopened source | Reject/open corrected stored state under stamped policy | Original source/revision and original draws; no new random key | Pending open refused; deleted unopened result is corrected. No invented replacement prize | Pending, source edit, delete and late-import |
| Owned item / worn-slot edit | Equip/unequip; `/equipment/slots/:slot` and `/bag/worn/:slot` converge under E1 | User + slot + stable operation key; expected worn revision and server-level validation | One slot operation; stale request fails with current state. Never success before server commit | Ownership, exact requirement, revoked capability, lost response |
| Offline unknown open/equip result | Read or retry same operation after reconnect | Connection-scoped durable operation ID; reject retired scope | Show pending/unknown honestly; reconcile canonical state before claiming success | Relaunch, cancellation, profile switch |
| Source correction | Causal writer / `replaceWorkout`, no fresh reward API | Existing revision cause; stamped score/loot/record versions | Whole affected projection transaction; opened world actions and old receipts preserved, correction outcome separate | Record holder edit/delete and preserved old luck |
| Formula/catalogue deployment | Select new version for new awards | Immutable registries and legacy adapters | No replay, rescore or ownership rewrite merely from boot | Populated database upgrade/reopen |
| Fight/boss result | `SQLiteFightStore.submit` | Fight ID + input/rules fingerprint; one result claim | Consume/credit/result atomically; no training XP | Duplicate victory, bad fingerprint and rollback |

No batch apply or allocation cap is proposed. Idempotency identities must remain
stable across retries; random audit/event IDs are not substitutes. The old
physical earned-award uniqueness is `(workout_id, kind)`, not a per-user composite;
do not claim this programme has already changed that schema.

## Gates and dispatch readiness

Each implementation card records exact commands, nonzero test counts and the
qualified revision. Canonical backend gate is `./scripts/test.sh --jobs 1` on
macOS and pinned Swift 6.2.4 Linux. E0 names its complete commands separately.
Runtime migrations must also pass populated-data/Linux image rehearsal.
For Apple changes:

```sh
scripts/regenerate-project.sh --check
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad -configuration Release -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch -configuration Release -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
swift build -c release --product ironroad-server
docker build -t ironroad-equipment-release-gate .
```

The dispatch-time work order must additionally pin actual signed Simulator
destinations and test commands from the current Xcode setup. The generic
commands above only compile; physical acceptance belongs to E5. Do not start
paid hosted Actions; the repository's local gates remain the gates.

**Readiness audit:** E0 is ready for direct implementation with the documented
experimental choices. E1–E7 are not dispatch-ready runtime specifications;
the amendment's open-decision table and each entry gate are explicit. This PR
archives a programme on master at Ollie's request. It is not an automatically
routed Foundry builder PR: the repo has no Foundry routing contract and its
required roadmap JSON/HTML/fixture files are outside that skill's docs-only
queue convention. Use the skill's acceptance/review standards with this repo's
direct subagent and PR workflow. No automatic builder dispatch is implied.

## HANDOFF NOTES

Planning and feasibility only. See the dated
[context handover](../../operations/2026-09-10-progression-context-handover.md)
for the saved revision/PR and exact restart prompt. No live tuning, equipment
rewrite, PB bonus, migration or device update was performed by this programme
archive. Begin E0 next; review its output before selecting E1's runtime rules.
