# Progression calibration inputs

`ironroad-calibrate` compares equipment economies through the shared Swift
scorer. It writes local evidence for choosing the next progression rules.
It cannot connect to Hevy, apply a scoring version, rescore history or deploy.
The deleted September 9 test remains an offline fixture.

## Run a comparison

From any directory, run the repository's prompt-based helper:

```text
python3 /Users/olliepage/Developer/ironroad/tools/calibration/run.py
```

Choose `run`, a Swift build directory, the manifest and a new output directory.
Use the helper inside your worktree when testing an unmerged branch. The helper
prints the command, runs from its own repository and reports the actual exit
status. After a successful run it opens the visual report in your browser on
macOS and prints its file path. Output parents must exist; the CLI refuses to
replace an existing run. You can also double-click `report.html` later.

Build and run from the same unchanged worktree using the helper's `swift run`
command. Keep source files, `game/Package.resolved`, the manifest and fixtures
unchanged until the run finishes. The runner fingerprints those inputs before
calculation and checks them again before publishing; a detected change aborts
the run and removes its unpublished output. It does not lock files or detect
an edit that is reverted between checks, so an immutable worktree remains a
prerequisite. `sourceRevision` identifies the checkout, not an embedded binary
build identity: running an older prebuilt executable from a newer checkout
does not establish reproducible source provenance.

The default manifest, `equipment-xp-v1.json`, runs 48 experimental combinations
and two registered-v2 controls. Each uses seeds 0 through 255 on the generalist,
specialist and alternating real-workout schedules. Five additional generalist
comparisons measure pre-gear loot quality, never equipping, delayed equipping
and absence with current/peak requirements. That is 99,840 careers.
The runner uses four independent career workers and writes results in seed
order. Worker scheduling cannot change draw identities or report bytes.

The CLI accepts only `--manifest <local-file>` and `--output <new-directory>`;
`--help` describes those arguments. Run from the repository root. No URL,
credential, capture or apply option exists. For a reviewed shortlist, reduce
the manifest's candidate axes and expand `seeds.upperBound` to at most 10,000.
Do not replace the committed screening manifest with a shortlist.

## Read the outputs

| File | Contents |
|---|---|
| `report.html` | Interactive offline curves: compare two rulesets/variants, select a skill and schedule, zoom into the first weeks/year/full career, and inspect XP, levels, equipment and Kinetics. |
| `report.md` | Starting rewards, generalist pacing, Kinetics target conflicts, paired comparisons and interpretation limits. |
| `results.json` | Full-precision distributions for all fifteen skills, milestones/checkpoints, candidate definitions, fixed-input panels, adaptation reports, source/manifest/fixture hashes and quantile-selected example careers. |
| `careers.csv` | Every seed, including nonfinishers; its `career_json` column contains the full typed checkpoint and milestone record. |

All four derive from the same typed career and group models. JSON uses sorted
keys, explicit null milestone times and no wall-clock metadata. Repeating the
same source, manifest and fixtures must produce byte-identical files. The CLI
stages a complete output set before publishing the directory; errors identify
the failing scenario and leave no success-marked partial run.

Quantiles use nearest ranks across the entire seed population. Unreached times
sort after all reached times; a censored median prints `> horizon`. Examples
are selected at p10/p50/p90/p99 by Chest-99 time, with seed as the tie break.
The exact observations remain in the CSV, including long dry careers.

Paired differences subtract the primary result from the same seed's variant.
Checkpoint comparisons retain every seed. Milestone differences cannot be
known when either endpoint is censored: their signed quantiles use complete
pairs only, with `completePairs` and `unpairedFraction` shown separately.
They are not population milestone estimates or confidence intervals.

`intensityBaseXP` excludes S, gear and P; `unmodifiedBaseXP` adds the registered
strength term; `adjustedBaseXP` adds equipment; `earnedXP` adds P. Muscle memory
and decay remain separate skill fields. Kinetics uses the current fixed-point
forge at 4,000 XP per coin, including muscle-memory XP under the current
finalizer's eligibility rule, with carry rounded once per workout.
XP decomposition fields are cumulative through each checkpoint. Equipment
fields show the last-applied loadout filtered for current eligibility;
newly won equipment first enters the loadout at the next workout.

## Visual balancing report

The browser report contains all its data, scripts and styles. It needs no
server, account or network connection. Its controls compare **already simulated**
experiments; they do not rerun the model or change app settings. Change the
manifest and run another simulation to test new rules.

Four charts show the selected skill's level and effective XP (after decay),
equipment's XP multiplier and cumulative Kinetics earned. Each comparison
uses the actual group population: the line is its median and the band spans
its 10th to 90th percentiles. These are pointwise ranges of simulated outcomes,
not confidence intervals or a single career's path. Small samples below 30
runs are flagged. Hover/touch a plot or use its arrow keys to read exact
observed days. Milestone tables keep every seed, including unreached outcomes.

Visual observations are weekly through 12 weeks, approximately monthly through
one year and quarterly thereafter, plus the horizon, absence boundaries and
ordinary detailed checkpoint dates. Day zero is the pre-workout starting
state; later observations include same-day workouts. Lines join observed
values without inventing intermediate samples. The visual series is bounded
at 512 dates; unusually dense custom audit checkpoint lists are thinned only
for the visual series, retaining every original detailed checkpoint.

Observation reads use a copy of the shared projection state. They cannot
change scoring, random draws, ownership or the existing milestone/checkpoint
records. Individual visual samples are transient; only whole-population
curve summaries enter `results.json` and the HTML. `careers.csv` retains its
original schema and byte representation. Old saved results have no dense
curves; no smooth history is inferred from their five sparse checkpoints.

Use **Save SVG** for an individual annotated chart or **Print report** for
an export of the current comparison. The downloaded chart names its skill,
rules, variants, schedule, range and source. Neither export changes the run.

## Measurement boundaries

The anonymous nine-item catalogue has three slots, factors 2/4/8, Chest
requirements and effects across all attributed lifting skills. It measures an
economy; it is not approved item content. Multipliers multiply without clipping.
Named per-item random streams preserve paired draws when entries are added;
duplicates neither stack nor reroll, and above-level drops remain owned.

The primary economy excludes lamps, potions, events, Whetstones, combat and any
assumed personal-record frequency. Energy is neutral. Synthetic records are
single-workout sensitivity cases with one bonus per exercise, even for four
record categories. No record detector or history baseline is implemented.

The five-set synthetic strength trajectory is not a whole hour of training.
The mixed schedule alternates the two actual raw fixtures at fixed loads and
synthetic 80 kg. Only the archived September cases retain recorded 109 kg and
their original pre-workout totals. The registered Barbell control explicitly
labels the synthetic exercise barbell; raw workouts use the existing Hevy
template matching rule.

The pinned master lacks the later modality-to-muscle implementation. Cardio
panels therefore combine shared registered cardio calculations with explicit
experimental shares from the app spec in the manifest. Reconcile those panels
with the cardio work before selecting cross-modality production rates.
Flexibility uses the registered code's 25 XP/minute as a baseline; its product
rate remains unselected.

## Verification

Choose `test` in the helper for the focused calibration/replay suites. They
exercise real CLI invocations, byte equality, overwrite refusal, censored
quantiles, stored workout baselines, equipment chronology and replay equality.
The full Swift suite, Release server build and pinned Linux/Docker gates remain
the E0 work order's qualification requirements. Apple builds are unnecessary
for this offline tool. Consult the
[15 September delivery record](../../../docs/analysis/2026-09-15-progression-calibration.md)
for completed gates, results, exact hashes and the outstanding Linux checks.

## Saved real-workout inputs

| File | Original recorded v2 award | SHA-256 |
|---|---:|---|
| `fixtures/2026-09-04-verified-workout.json` | 26,032.29738911912 XP | `dd041fa17fb1e19478c742337abc002a19a6adca3d998a749d97530bf6265d53` |
| `fixtures/2026-09-09-deleted-test-workout.json` | 12,533.342458229146 XP | `dd0376d9559eba53a43779ddab931053abfdd5d7365b9096b0829e556e7c0b47` |

On 29 December 2026 two workouts lost the names in their titles, and one its file name; nothing that is
scored changed. Records in `docs/analysis` from before that day keep the fingerprints of the files as they were.

Both schema-version-1 files are explicitly **database-reconstructed** from a
verified read-only copy taken before September 9's test deletion. They preserve
only the exercised templates, raw sets, effective loads, frozen scoring inputs,
canonical outcome/skill snapshots and relevant pre-workout context. They are
not original Hevy HTTP responses. Unavailable source fields are listed inside.
The September 9 lifecycle separately records its subsequent deletion.

The 109 kg value is the recorded adaptation input, not proof of a measured
weigh-in. Empty prior exercise bests mean no earlier occurrence in Ironroad's
imported history, not a lifetime PB. Current effective before/after totals are
labelled separately from pre-entry ledger components; the latter were verified
against prior earned rows and zero grant/decay/MM/derived rows in that snapshot.

Archival checks passed for JSON/finite numbers, source equality, field allowlist,
set/skill/receipt reconciliation, all 15 before/after levels and stored pre-P
bases within `1e-8` XP. The source database hash stayed unchanged. This is
arithmetic/source verification, **not a fresh Swift scoring test**; E0 adds that
test through the actual shared scorer.

The existing raw fixtures `tools/qa/fixtures/full-body-a.json` and
`tools/qa/fixtures/full-body-b.json` are September 1 and August 28 respectively.
Neither is the September 4 workout. Use their companion template fixture and
the existing pure adapter with E0's declared synthetic mass; do not infer load
types from exercise names.

## Further progression work

Review the measured distributions and Kinetics conflicts before E1 selects
runtime numbers. The experiment does not change `ScoringVersion.current`,
released constants, the actual catalogue, migrations or saved progress.

## Activity scoring calibration

`ironroad-activity-calibrate` is a separate, unrelated report: it compares the
Phase 1 candidate scorer for source-agnostic activity XP
(`game/sources/IronroadCalibration/Activity/`) against both of the parent plan's
disagreeing anchors, for Ollie's sign-off before any production activity-
scoring change
(`docs/superpowers/plans/2026-09-22-activity-scoring-phase1-calibration.md`).
It touches no manifest and no equipment economy; every fixture, invariant,
parity comparison and weekly schedule it prints is declared inside
`ActivityCalibrationReport.render()` itself. Regenerate it with, from the
repository root, after deleting the existing file:

```text
swift run --package-path game --cache-path "/Volumes/2TB_SSD_Storage/MacOffload/Development/Cache/swiftpm" \
  ironroad-activity-calibrate --output tools/qa/calibration/activity-scoring/report.md
```

The CLI accepts only `--output <new-file>` and `--help`, and refuses to
overwrite an existing file. `game/tests/IronroadCalibrationTests/ActivityCalibrationReportTests.swift`
fails if the committed `activity-scoring/report.md` drifts from a fresh
render, if two renders in the same process differ, or if any invariant in
the report's own table reads `FAIL`. `activity-scoring/sources.md` is the
research note the report's constants and their citations are drawn from.

## The gear and economy studies

`ironroad-gear-calibrate` plays whole careers through the rules the server runs, and writes one
Markdown report. It reads no player data and changes nothing.

| Report | Command | Answers |
|---|---|---|
| [`gear-grades/report.md`](gear-grades/report.md) | `swift run --package-path game -c release ironroad-gear-calibrate --output <new-file>` | How far gear should carry the climb. Ollie picked option B from it. |
| [`economy/report.md`](economy/report.md) | `swift run --package-path game -c release ironroad-gear-calibrate --economy --output <new-file>` | What a career earns and finds with each bonus on and off. [What it means](../../../docs/analysis/2026-12-23-economy-rehearsal.md) |

Run them again after changing scoring, outfits, drops, bonuses or Kinetics. Once built, the
gear study takes about half a minute and the economy about two minutes. A test fails when a committed report no longer matches the rules.
