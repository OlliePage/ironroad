# E0 — Offline equipment-led progression calibration

**Date:** 2026-09-10. **Size:** L. **Status:** implemented on
`Codex/progression-calibration`; screen and qualification evidence are in the
[15 September delivery record](../../analysis/2026-09-15-progression-calibration.md).
**Roadmap:** `pr-xp-pacing-calibration`.
**Prerequisites:** none beyond this saved plan and current master.

Build a reproducible offline measurement tool that uses Ironroad's actual
scoring code to compare lower initial XP, equipment progression and genuine
random loot. Produce the evidence needed to select runtime constants. This
card does not select or deploy those constants.

Authority: [mechanics amendment](../../product/2026-09-10-equipment-led-progression-and-loot.md),
[personal-record bonus investigation](../../product/2026-09-10-personal-record-xp-bonus.md),
`HANDOVER.md`, `docs/lessons-learned.md` and the registered v1/v2 rules.
Experimental values below are authorised measurement choices, not approved
equipment content. Starting this tool does not require another product approval.

## Boundaries and files

Create:

- `Sources/IronroadCalibration/CalibrationManifest.swift`: local experiment
  schema and validation; sole source of candidate constants and schedules.
- `Sources/IronroadCalibration/CalibrationRunner.swift`: chronological careers,
  deterministic random streams and experiment orchestration.
- `Sources/IronroadCalibration/CalibrationReport.swift`: canonical JSON and CSV,
  plus the human-readable report generated from those same result values.
- `Sources/ironroad-calibrate/Entrypoint.swift`: offline CLI.
- `Tests/IronroadCalibrationTests/CalibrationRunnerTests.swift` and
  `CalibrationReportTests.swift`: reproducibility and observable output checks.
- `qa/calibration/equipment-xp-v1.json`, local fixtures under
  `qa/calibration/fixtures/`, and a usage/manifest README beside them.

Register the library, executable and test target in `Package.swift`.
The library depends on `IronroadCore` and `HevyKit` for its pure
`WorkoutAdapter`/model types. Existing raw Hevy fixtures must use that adapter
and the committed exercise-template metadata; archive the resulting effective
loads/attribution and conversion provenance. Database-derived fixtures instead
use their recorded scoring inputs and must compare them to the adapter output
where the raw fields suffice. Never duplicate load/type adaptation rules.
The CLI must not construct a `HevyClient` or HTTP client, or depend on a server
or persistence store. No server URL, secret, capture, rescore or apply argument exists.
Write only to the explicit local output directory. Never import this module
into a production server or Apple target.

The permitted production refactor is a narrow shared incremental accumulator
in `Sources/IronroadCore/Projection.swift`, used by both `Projection.replay`
and calibration. The current private `Fold` already owns the rules. Expose its
ordered application and a snapshot evaluated through a supplied date without
copying the equations or replaying every prefix for every simulated workout.
Evaluate report-time decay on a **copy** of the fold, leaving the appendable
accumulator untouched. Intermediate midnight/noon snapshots between two source
events must not change the eventual full rows, timestamps or amounts versus a
batch replay that requested no intermediate snapshots. Preserve
batch replay's ordering, validation, emitted rows and results exactly.

Use `WorkoutScoring`, `ScoringVersion`, `LevelCurve`, `SkillDecay`, `MuscleMemory`
and `SeededStream`. Candidate versions are supplied in the runner's local
registry, outside `ScoringVersion.registry`; `.current` remains v2. Do not change
any released version, actual item catalogue, loot table or database migration.

## Pinned evidence and fixtures

Existing `StrengthCalibrationTests` protects a one-skill no-gear/no-loot v2
fold, not a promised career. Generalist levels 80/90/95/99 occur at
1.4246575342465753 / 2.5342465753424657 / 3.4794520547945207 /
4.561643835616438 years; specialist 99 at 2.410045662100468 years.
Keep those tests unchanged. `CalibrationTests`' P-only historical model is not
a substitute for the strength/equipment model.

An independent arithmetic baseline, using P=1 and no gear, shows the scale of
the trade-off. Fresh workout: one skill, three normal sets of 8 at 32 kg,
80 kg body mass, no prior best, S retained. Career: five sets per hit,
`I=0.84`, `reps=30×(1/I−1)`, e1RM/body mass rises geometrically from 0.4 to
1.5 over 730 days, then stays flat; 366 hits at days 0,5,…,1825.

| Experimental base | Fresh workout XP / level | Five-year XP / level | Average XP-weighted gear factor needed for 99 at that checkpoint |
|---:|---:|---:|---:|
| 5 | 47.30276832384833 / 1 | 36,953.47287900394 / 39 | 352.7254675813121× |
| 10 | 94.60553664769667 / 2 | 73,906.94575800787 / 46 | 176.36273379065605× |
| 25 | 236.5138416192417 / 3 | 184,767.36439502114 / 56 | 70.54509351626187× |
| 50 | 473.0276832384834 / 5 | 369,534.7287900423 / 63 | 35.272546758130936× |
| 250 | 2,365.1384161924166 / 14 | 1,847,673.6439502037 / 79 | 7.0545093516262165× |

Last column is `13,034,431 / fiveYearXP`, not a proposed item. Since gear starts
at 1×, eventual gear generally needs to exceed that average if no other XP
source contributes. The fresh actual-v2 result is 2,367.3102604681 XP because
its level-one P is slightly above 1. This table was independently recalculated
with Python arithmetic during planning; full simulated economies have not run.

The September 4/9 inputs are now preserved in committed, sanitised fixtures;
see [fixture provenance](../../../tools/qa/calibration/README.md). E0 still needs to
adapt/validate the existing raw fixtures and add executable baseline assertions:

| Input | Provenance and required baseline |
|---|---|
| Fresh 3×8 above | Synthetic controlled input, explicitly labelled; reproduce actual v2 and the no-P table |
| `qa/fixtures/full-body-a.json` | Actual September 1 fixture, 6 exercises / 21 sets; retain its exercise-template fixture |
| `qa/fixtures/full-body-b.json` | Actual August 28 fixture, 5 exercises / 16 sets; **not** September 4 |
| September 4 `45c1caf4-fe86-47ba-be36-3d4290d2ba1b` | Archived in `qa/calibration/fixtures/2026-09-04-verified-workout.json`, database-derived rather than original HTTP. Four exercises / 14 sets, mass 109 kg, v2. Original neutral award 26,032.29738911912 XP; total level 15→126 |
| September 9 deleted test `3bca9dbb-b2f0-4985-ae7d-6ba221f5a101` | Archived in `qa/calibration/fixtures/2026-09-09-deleted-test-workout.json`: six raw sets, exact scoring provenance, before totals and baseline. Original award 12,533.342458229146; Back 22→31, not 1→31. Lifecycle records its later deletion |

September 4 source recovery: Chest Dip reps-only normal 10,10 and failure
12,15; band pull-up assisted 20 kg, warmups 6,6,6; deadlift warmup 60×8 and
three normal 102.5×8; incline barbell bench warmup 44×10 and two normal 48×10.
Original start/end Unix seconds: 1788524913 / 1788528860. Extract stored
template metadata, attribution and load provenance; do not guess it from names.

September 9: two 20-rep pullovers at 0 kg must stay unscored; two 20-rep rows
at 32 kg and reps-only scapular failure sets 13,11 at effective 109 kg must
score. Back combines upper-back/lats into share 1.33. Unmodified Back XP was
7,012.99604842271. Replaying fresh with P=1, base 10 yields about 280.52 Back XP
(level 4), base 25 about 701.30 (level 7). Mass cancels for these first-reference
bodyweight sets; changing the configured mass is not a pacing repair.

For optional verification only, the private before-deletion database was
`/tmp/ironroad-production-readiness-imcc4_z5/database-o7ygt7sk/verified.sqlite`;
the audit links additional local JSON evidence. E0 no longer depends on these
temporary files. Never commit the database, tokens or raw unrestricted exports.
The archives list unavailable inputs; do not reconstruct them by invention.
Raw physiological/source inputs and synthetic performance trajectories must
remain distinguishable in the report. No fixture is proof of a Hevy PB.

## Experimental manifest

The primary screening grid is 48 combinations: four bases × two residual P
coefficients × two requirement ladders × three drop densities. Every candidate
records all of the following; defaults may not hide a rule.

| Axis | Initial measurement values / rule |
|---|---|
| Lifting base / residual P | Bases 5,10,25,50; coefficients 0,1. Separate actual-v2 controls use 250/9. S and other unmodified v2 rules remain explicit. |
| Anonymous gear | Three illustrative slots; three unique items per slot with factors 2,4,8. All nine require **Chest** and affect **all eligible attributed lifting XP**, including every skill in a mixed workout. Equipped factors multiply, uncapped. This intentionally broad toy catalogue measures the size of the economy; it is not approved game content or an assumption about final skill coverage. |
| Equip ladders | Chest 5/20/40 and Chest 10/30/60. For primary screening, current effective Chest level must satisfy the requirement when the effect is applied. Retain owned ineligible gear. Compare peak-based eligibility separately; neither is a selected release policy. |
| Roll model | Nine independent entry rolls. `p = density × r × Q/(Q+Qref)`, tier `r = 0.20,0.05,0.01`; density 0.5,1,2. All remain below certainty. Duplicate unique-item wins do not reroll or stack a duplicate effect. |
| Quality Q | Gear-adjusted earned training XP including residual P, before Energy, MM and grants. Qref is exactly the fresh unequipped **3×8×32 kg, mass 80 kg, Chest-only, level 1** workout defined above, scored under that candidate and fixed at scenario start. Zero eligible XP gives zero chance in this experiment. |
| Equipment action | Best eligible owned item per slot, stable item-ID tie break, active from the **next** workout. Compare never-equip and a one-workout delay separately. |
| Scheduling | Start Unix second 1700000000. Generalist Chest hit every 5 days; specialist every 7/3 days, using the existing five-set trajectory. Separate whole-workout case alternates `full-body-a` then `full-body-b` every 7/3 days from day 0. Use their raw loads/reps with a constant **synthetic 80 kg mass**; adapt bodyweight sets accordingly. This last case holds raw loads fixed. Actual September 4/9 baselines separately retain recorded 109 kg. |
| Sources / modifiers | Workout-only primary economy; neutral Energy; no lamps, potions, events, Whetstones or combat rewards. Disclose this omission prominently. Paired sensitivities may add them only with explicit manifest parameters. |
| Horizon | Ten years with a five-year checkpoint. Persist nonfinishers as censored, not removed from summaries. |

Use seeds `0..<256` for screening. The implemented CLI accepts a manifest
whose seed range can be expanded to `0..<10000` for a reviewed shortlist; that
larger run is a next step, not required before reporting the screening results.
Use named `SeededStream`s with simulation version, source ordinal and item ID;
career seed is the seed argument. Paired candidates share those draw identities.
Convert the top 53 bits from `next()` to `[0,1)` by dividing by `2^53`.
Adding an entry or a conditional branch must not shift unrelated draws.

For each workout: read the prior loadout → score the actual exercise inputs →
commit the simulated XP state → roll using the frozen Q → record wins/misses →
resolve owned/eligible equipment for future workouts. Include a paired control
using pre-gear Q to measure the approved feedback's contribution, clearly
labelled counterfactual. It is not a candidate reinstatement of the old policy.

Also emit two named controls: registered v2 with no gear, and registered v2
with the actual unique Barbell 105/100 effect and its existing unmodified-XP
drop chance. The latter only affects matching Chest/barbell exercises; it is
not replaced by the toy catalogue. Neither control assumes consumption of
ordinary loot, and their existing milestone assertions belong to the no-gear
control only.

Sensitivity panels use these fixed inputs, independent of the career RNG screen:

| Panel | Exact experiment |
|---|---|
| Splitting | Fifteen identical Chest-only normal sets of 8 at 32 kg, mass 80, initial Chest XP at the level-40 threshold, no prior best. Sets complete every 120 seconds after the fixed start. Group into 1 bundle of 15, 2 bundles of 8/7 or 15 bundles of 1, each ending at its last set. Run chronologically with no acquired gear changes. Repeat at fixed 1× and 8× gear, eligible under both ladders at level 40. Report XP, summed expected entry wins and chance of at least one win, including any P changes caused by splitting. |
| Work / idle time | Use the unsplit case above: compare 15 versus 30 identical sets; separately hold 15 sets fixed while extending the recorded end time from 30 to 60 minutes. No inference of extra effort from idle time. |
| Absence | Reuse the generalist schedule; omit workouts on days `[365,407)`, then resume the original schedule and calendar-day strength trajectory. Compare with its unbroken paired career and with peak-based versus current-based requirements. |
| Cardio / recovery modalities | Mass 80, max HR 190. Walking: 60 min at 100 bpm, 280 active kcal. Running intervals: 35 min at 160, 5 at 120, 5 at 100 bpm, 600 kcal. Hiking: 180 min at 100 and 60 at 120 bpm, 1,400 kcal, zero ascent. Use existing modality attribution. Prayer and Flexibility: 10 recorded minutes each. Score each separately from all skills at level 1, then repeat at level 30; no gear. |
| Synthetic PB | A **single-workout** panel, not an assumed career PR frequency: the fresh 3×8×32 kg Chest-only reference, with one externally specified record event on that exercise. Compare 0%,5%,10% applied to that exercise's earned amount after equipment/P and before Energy, with neutral Energy and zero MM/grants. Repeat at fixed 1× gear/level 1 and eligible 8× gear/level 40. Show one versus four record categories with the same single exercise bonus. Compare Q including/excluding only that bonus. Detection is not implemented or claimed by E0. |

Pass each version's cardio constants explicitly: bare `CardioXP` defaults use
MEP 60, whereas v2 uses 50. Report indirect Move Point/base-award changes too,
because `SQLiteJourneyStore` consumes adjusted pre-P XP today.

## Outputs and acceptance

Produce `results.json`, `careers.csv` and `report.md` from one typed report
model. Deterministic output excludes wall-clock/build-duration metadata.
Include schema/simulation version, source revision, manifest and fixture hashes,
seed range, complete candidate parameters, full-precision numeric values and
the rounding used only for displayed tables. Report failed scenarios explicitly.

For each candidate and schedule report: XP/levels after workouts 1,3,10 and
weeks 1,4,12; workout count/time to levels 2,5,10,20,30,50,80,90,95,99;
first item, first usable upgrade, tier eligibility, longest dry spell, item
ownership/equipped/duplicate counts and multiplier distribution. Include
p10/p50/p90/p99 times with the unreached fraction and censoring. An unreached
median is shown as beyond horizon; never calculate it only among finishers.
Show current versus peak levels, all 15 skills for mixed workouts, gear versus
P/S contribution, and paired feedback/record-bonus differences. Select example
trajectories by declared quantiles, not flattering hand-picked seeds.

| State / action | Observable result / required test |
|---|---|
| Same manifest and seeds, two CLI runs | Identical canonical files and hashes; `cliReportIsReproducible` |
| Actual v2 controls | Existing fixture/milestone values unchanged; `registeredBaselineMatches` |
| Incremental fold versus batch replay | Totals, XP/set/bonus/decay/base rows and bests agree including grants, breaks, dated mass, historical modifiers and intermediate midnight/noon report snapshots; `incrementalMatchesBatch` |
| New drop on current workout | Same current award; next eligible award changes; `dropCannotBoostItsOwnWorkout` |
| Below / exactly at equip threshold | No effect below, exact factor at boundary; `requirementBoundary` |
| Multiple factors / duplicate item | Product without clipping, duplicate adds none; `uncappedProductAndUniqueOwnership` |
| All-miss and scripted early rare draw | No forced reward or miss-count adjustment; above-level item remains owned; `dryAndLuckyCareersRemainPossible` |
| Zero external weight / reps-only / scapular inputs | Correct skip/bodyweight/attribution and set decomposition; `realWorkoutDecomposition` |
| Invalid probability, nonfinite factor/result, missing fixture | Explicit validation or failed scenario; nonzero CLI status for invalid input; no silent clipping or fallback; `invalidInputsFailClearly` |
| Scenario outputs / report rendering | Displayed values derive from exact canonical fields; unreached median stays censored; `renderedReportMatchesData` |

The only durable writes are local report files. A failed run must not leave a
success-marked partial report: write a temporary output set then publish it on
completion, or an explicitly failed result. There are no production endpoints,
allocation writes, push messages or application-state idempotency keys in E0.

## Mini tasks and commit checkpoints

- [x] E0.1a: archive the two real September 4/9 inputs, provenance and hashes.
- [x] E0.1b: adapt the existing raw fixtures, freeze all manifest hashes and add
  executable baseline assertions; commit the additional fixture/test work.
- [x] E0.2: write failing equivalence/ordering/snapshot tests, expose shared fold,
  prove existing replay remains unchanged; commit the small refactor.
- [x] E0.3: write failing chronology/RNG/equip/invalid-input tests, implement the
  coupled simulation and manifest validation; commit the measurement engine.
- [x] E0.4: implement real CLI and generated reports, test rendered values and
  two complete invocations; commit the executable/reporting path.
- [x] E0.5: run the 48-candidate screen and sensitivities, archive the manifest,
  summary and reproducibility hashes in a dated analysis document. State
  excluded reward sources and numerical uncertainties; do not choose silently.
- [ ] E0.6: independent review of source reuse, distribution/censoring arithmetic
  and policy adherence; run the gates and attach commands/counts/revision.
- [x] RUNBOOK DELTA: `qa/calibration/README.md` documents manifest, CLI, output,
  fixture provenance and rerun comparison. Update this card's handoff/results.

## Exact planned gates

From the repository root, after this card is implemented:

```sh
./scripts/test.sh --jobs 1 --filter IronroadCalibrationTests
./scripts/test.sh --jobs 1 --filter 'StrengthCalibrationTests|CalibrationTests|StrengthTermTests|ScoringVersionTests|EquipmentTests|SessionDropsTests|ScoringReplayAgreementTests|HevyExerciseTypeTests'
./scripts/test.sh --jobs 1
swift run --jobs 1 ironroad-calibrate --manifest qa/calibration/equipment-xp-v1.json --output /tmp/ironroad-equipment-calibration-a
swift run --jobs 1 ironroad-calibrate --manifest qa/calibration/equipment-xp-v1.json --output /tmp/ironroad-equipment-calibration-b
diff -r /tmp/ironroad-equipment-calibration-a /tmp/ironroad-equipment-calibration-b
swift build -c release --product ironroad-server
```

Repeat the full suite on the Dockerfile's pinned Swift 6.2.4 Linux toolchain
with the same source/fixture manifest. `docker exec ironroad-swift
./scripts/test.sh --jobs 1` is usable only after checking that container is
mounted to this exact checkout; otherwise use the Linux setup in HANDOVER.
Require nonzero executed counts and no unexpected skips. Package changes also
require `docker build -t ironroad-equipment-calibration-gate .` (local image,
no deployment). Apple builds are unnecessary for this offline card.

## HANDOFF NOTES

**Implemented on branch, not deployed.** The offline tool, shared incremental
fold, fixture assertions and reproducible output path are present. Read the
[delivery record](../../analysis/2026-09-15-progression-calibration.md) for exact
source, screening results, verification and remaining Linux/Docker gates.
Review the measured trade-offs with Ollie before completing E1. Do not infer
approval of runtime constants, item content, PB detection or history rescoring.
