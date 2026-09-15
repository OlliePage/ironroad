# E0 progression calibration — 15 September 2026

[PR #96](https://github.com/OlliePage/ironroad/pull/96).

Status: implementation and full screen completed. The [merge review](2026-09-15-pr96-merge-review.md)
records current-master integration, corrected findings, 2,198 passing macOS
tests and unchanged comparison results. Platform gates remain pending under
the internal-storage reserve; the PR stays open and its roadmap checkpoint paused.
No production settings selected and nothing deployed.

## What the screen shows

All 48 lower-base candidates give **0–1 starting Kinetics**, versus the 5–10
target, on the Full Body A fixture (74 minutes 43 seconds, replayed at the
declared synthetic 80 kg). Both released-v2 controls give 8. This is a concrete
conflict for that representative workout, not a claim about every possible
workout. Keep the accepted 4,000-XP rate fixed; the starting-reward design or
target needs an explicit product decision before E1.

Equipment can provide the desired career growth, but the choice matters:
generalist median Chest-99 times span **315–2,275 days (0.86–6.23 years)**.
The following are illustrative measurements, not approved constants.

| Experiment | Chest 99 median / p90 / p99 days | First item / usable upgrade median days | Starting whole-workout coins |
|---|---|---|---:|
| Base 5, no P, requirements 5/20/40, density 1 | 1,750 / 2,280 / 2,685 | 5 / 35 | 0 |
| Base 5, no P, requirements 10/30/60, density 1 | 1,800 / 2,305 / 2,730 | 5 / 95 | 0 |
| Base 50, P coefficient 1, requirements 5/20/40, density 2 | 315 / 435 / 545 | 0 / 5 | 1 |
| Released v2, no equipment | 1,665 / 1,665 / 1,665 | No items | 8 |
| Released v2 with actual Barbell drops | 1,595 / 1,595 / 1,595 | Actual catalogue control | 8 |

The base-5/no-P/lower-requirement/density-1 case is near the five-year reference,
but its median first usable upgrade arrives only after 35 days. Raising the
requirement ladder delays that to 95 days even though the first item still
arrives after 5 days. E1 must review early usability, not just long-term pace.

In that same illustrative case, never equipping leaves **all 256 careers below
99 at ten years**. Removing equipment's contribution to future loot quality
adds a median **95 days per matched seed** (p90: 715; p99: 1,335). This is not
the difference between separately calculated population medians. A one-workout
equip delay adds 5 median days; the six-week absence adds 15 median paired days.
Current/peak eligibility happens to agree in this illustrative absence panel;
that is not proof the policies are interchangeable for all histories.

The two lowest-density base-5/no-P cases retain 2/256 and 3/256 nonfinishers at
ten years. No seed was removed to improve a median. The complete grid and
illustrative sensitivity panels are in the
[machine-readable extract](2026-09-15-progression-calibration-summary.json).

## Reproducibility receipt

Screen source: `fd22169ec99544b5ae1aee9462412e818be9dc36`. Each run completed
390 groups and 99,840 careers, seeds 0–255. Run A took 1,274.09 seconds; B took
1,274.42 seconds. Every group reports 256 seeds and no failures. All three
output hashes match between the independently executed runs.

| Output | Bytes per run | SHA-256 |
|---|---:|---|
| `careers.csv` | 2,726,994,971 | `b17ccf72efbab13579895c638298fb111774a3f94906ad897e4a4b921b5df251` |
| `results.json` | 85,130,721 | `bd034539e6d6f20807b29ab505a11c3e7a4cf8a5d3424b59ec268a113d9ab855` |
| `report.md` | 668,442 | `c9dba005795379d1dc9452548eae953122f30057173b2e3b0c2eaa1d08b93df3` |

The manifest and individual fixture hashes are retained in the extract and
canonical result; the result also hashes every consumed source file. The first
2,595 full career rows plus CSV header match the retained serial-run prefix
byte for byte, independently of the parallel repeat-run comparison.

## Current-master integration

While screening, master advanced to `0724d853` with a changed cardio API.
That master was merged, and calibration now delegates directly to its
heart-rate-first scoring call. A regression test proves that a larger calorie
figure cannot override recorded heart-rate evidence. Lifting scoring did not
change. The runtime muscle-attribution map is still explicitly deferred by
`CardioWorkoutScoring`, so the experimental attribution disclaimer remains.

Integration source: `ea2d2b40a8f7b9457ca91fefcc69d53204fca5aa`. Two full-horizon,
all-candidate qualification runs used the
[two-seed manifest](2026-09-15-calibration-integration-manifest.json). They took
22.86 and 22.80 seconds and produced matching JSON/CSV/Markdown hashes. They
are **not another 256-seed screen**; the original full screen stays pinned to
its original source. Read-only comparison verified all of the following:

- All 50 candidate definitions, fixture hashes and adaptation reports match.
- All 1,900 numeric sensitivity panels match; explanatory notes changed.
- All 780 corresponding career records match exactly, including numeric
  strings; the full CSV contains exactly 99,840 career records.
- Every manifest parameter except the declared seed range is identical.

The [integration receipt](2026-09-15-calibration-integration-receipt.json)
contains exact source hashes, output sizes and repeat-run digests. This keeps
the large screen's provenance distinct from current-master qualification.

## Why this node

The equipment-led progression amendment depends on measured starting rewards,
long-term pacing and loot feedback. E0 had a ready implementation contract and
committed historical inputs. Completing this experiment provides evidence for
E1 without changing released scoring or existing progress.

## Delivered implementation

- Offline `ironroad-calibrate` executable and explicit 48-candidate manifest,
  two registered-v2 controls, three schedules and five paired variants.
- Shared incremental projection fold, with batch-equivalence, ordering and
  nonmutating report-time decay tests; no duplicate scoring equations.
- Actual Hevy adaptation and archived September 4/9 scoring baselines, with
  source hashes, effective loads, skipped sets/exercises and provenance.
- Canonical JSON, per-seed CSV and numerical Markdown; atomic publication,
  overwrite refusal, all fifteen skills and explicit censoring.
- Named random streams, next-workout equipment effects, duplicate ownership,
  no pity/rerolls, current/peak absence comparisons and fixed-input panels.

## Qualification

| Gate | Evidence |
|---|---|
| macOS full Swift suite | Current integration source `ea2d2b4`: 2,171 tests / 253 suites passed in 6.161 seconds; no unexpected skips. Screen source `fd22169` previously passed 2,139 / 251. |
| Historical v2 milestones | Existing generalist 80/90/95/99 and specialist 99 tests unchanged and passing. |
| Archived workouts | September 4: 26,032.29738911912 XP, total level 15→126; September 9: 12,533.342458229146 XP, Back 22→31. |
| CLI reproducibility test | Two actual small-manifest executions; all three output files identical; overwrite and invalid-manifest refusal passed. |
| Independent review | Tier censoring, paired differences, registered-Barbell PB chance, invalid-input overflow and relative scratch-path findings corrected; corrective, explicit-constants and parallelism reviews passed on inspection. |
| Serial versus parallel | Exact career JSON matches for synthetic/mixed fixtures and nonzero uneven seed ranges; errors select the lowest failing seed deterministically. |
| Release executable | Current integration `ironroad-calibrate` passed in 37.69 seconds. |
| Release server | Current integration passed in 25.14 seconds. No deployment. |
| Linux Swift 6.2.4 suite | Not run: no usable Docker executable/backend, Colima, Lima or Podman on this host. |
| Docker image build | Not run for the same reason. Required before merge; no paid Actions enabled. |

Executed local gates used `./scripts/test.sh` with the run-scoped external
`--scratch-path` and `--jobs 4`; this applies the repository's existing
Command Line Tools Testing overlay workaround. Release builds used the same
cache with `swift build -c release --jobs 4 --product <product>`. Toolchain:
Apple Swift 6.2.3, arm64 macOS. No Apple device build is required by E0.

The first serial Release measurement processed 2,595 careers in 81.17 seconds
while using one CPU. A narrow four-worker implementation was therefore added:
each worker owns its runner, fold and RNG; only immutable finished careers
enter a locked result collection, and output is serialized in seed order.
This is an execution change, not a scoring or experiment-axis change.

## Interpretation boundaries

This is a workout-only toy economy, not a forecast of users or approved item
content. It excludes lamps, potions, events, Whetstones, combat and assumed PB
frequency. Energy is neutral. Synthetic strength and fixed-load mixed schedules
are explicitly separate from archived physiological inputs.

The pinned source lacks a runtime cardio modality map. Sensitivities use the
shared registered cardio equations with manifest-authored experimental muscle
shares from the specification; reconcile with the cardio work before choosing
cross-modality rates. The registered flexibility baseline is not a selected
product rate. Kinetics retains 4,000 eligible XP per coin and the finalizer's
existing muscle-memory eligibility.

Population time quantiles keep nonfinishers. Signed paired time differences
are only observable when both endpoints finish: their complete-pair counts
and missing fractions remain explicit, separately from population quantiles.

## Artifact ownership and retention

Owner: this E0 session, branch `Codex/progression-calibration`. No private
database, agent-state root or production data copy was created.

Rebuildable build cache and screen directories are scoped under
`/Volumes/2TB SSD_Storage/MacOffload/Development/Scratch/ironroad/progression-calibration`.
The approved volume UUID was verified and the Swift cache excluded with Time
Machine's supported control. The containing worktree and unique reports were
not excluded. Paths below are relative to that exact run root; sizes are
measured allocated KiB, not promises of reclaimable APFS space.

| Path | Allocated KiB | Disposition |
|---|---:|---|
| `swift-build` | 3,557,424 | Rebuildable Mac cache; excluded from Time Machine only at this directory. |
| `screen-a`, `screen-b` | 2,746,876 each | Full reproducible evidence; hashes above. |
| `qualification-current-a`, `qualification-current-b` | 103,656 each | Current-master delta qualification; hashes in integration receipt. |
| `.screen-a-staging-D1CC148A-F7DB-4197-81D4-C74B035FE961` | About 68 MiB | Interrupted serial reference, preserved for prefix comparison. |
| `.screen-b-staging-FF5A00CD-66B9-4E87-852F-86409E0F4CEB` | About 67 MiB | Interrupted serial reference; not a completed report. |

All run processes have exited. No material files were deleted. Owner remains
this E0 branch/session; review retained scratch on **22 September 2026** after
Linux qualification is resolved. Preserve failure-reference material at least
through 29 September (14 days after resolving the serial-performance issue).
Successful full scratch may be considered for cleanup after acceptance and
the normal 48-hour window; this receipt grants no deletion authority. Keep
the small committed analysis, manifests, receipts and source evidence for at
least 90 days (Git retains them). No global copy registry was introduced.

The public tech-tree mirror is republished through the repository helper.
The separate Claude Artifact publishing tool is unavailable in this session;
no claim is made that its private preview was refreshed.
