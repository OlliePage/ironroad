# Activity scoring, Phase 1 — calibration for Ollie's sign-off

**Date:** 2026-09-22. **Owner:** Ollie. **Branch:** `claude/activity-scoring-calibration`.
**Roadmap:** `pr-activity-calibration` (this work); `pr-activity-scoring` (Phases 2–4, later).
**Parent plan:** [source-agnostic activity scoring](2026-09-19-source-agnostic-activity-scoring.md),
whose *Decisions taken — 22 September 2026* section is binding here.

## Goal

Produce the numbers Ollie signs off before any production scoring changes: a
candidate scorer built exactly to the 22 September decisions, researched and
cited constants, invariant tests, and a deterministic comparison report. No
file under `Sources/IronroadCore`, `Sources/IronroadServer`,
`Sources/IronroadPersistence`, `Sources/HevyKit` or `Apps/` changes, and
`ScoringVersion.current` stays v5.

## The one open anchor (must be shown, not chosen)

The parent plan records two anchors that disagree, and the report must set
them side by side for Ollie:

- **Anchor A — hard minute.** One minute at an activity's reference pace pays
  one band-4 heart-rate minute under v5: 5 points × 35 = 175 base XP. The
  19 September row (1,000 m in 5:00 at a 5:00 reference) earns 875.
- **Anchor B — decision 39 parity.** Ten minutes at reference pace are worth
  about 1.2 working sets at equal levels, the parity decision 39 set on
  15 September. The report computes the working set from the real
  `LiftingXP` under v5 (five reps at 85 per cent of a 100 kg bench by an 80 kg
  lifter, decision 39's definition) and derives the per-minute rate from it.

Every candidate figure in the report is shown under both anchors.

## Architecture

- Candidate code lives in `Sources/IronroadCalibration/Activity/`, imports
  `IronroadCore` read-only, and is never referenced by the server or apps.
- `ActivityCandidate.Constants` holds every number, each with a doc comment
  naming its source (research note section or decision number). Two static
  instances: `.anchorA` and `.anchorB`.
- `ActivityCandidate.Evidence` is source-agnostic: activity type, source label
  (Hevy or Health, informational only), active and elapsed duration, optional
  distance, optional average power or total work, optional heart-rate segments
  (for the fallback path only). Zero and missing are different values.
- `ActivityCandidate.score(_:constants:)` returns a typed result: method
  (performance, heart-rate fallback, duration estimate, flexibility minutes,
  unsupported, insufficient evidence, invalid), unrounded base XP, per-skill
  allocation, and a one-line explanation.
- Report generator `ActivityCalibrationReport.render()` returns deterministic
  Markdown; executable target `ironroad-activity-calibrate --output <new-file>`
  writes it; a golden test fails if the committed report differs from a fresh
  render.
- Research note: `qa/calibration/activity-scoring/sources.md`. Report:
  `qa/calibration/activity-scoring/report.md`. Fixture:
  `qa/calibration/fixtures/rowing-hevy-1000m-300s.json`.

## Rules the candidate implements (from the 22 September decisions)

1. **Performance leads.** Distance with active duration, or power/work, scores
   by performance only; heart rate is used only when the registry says the
   activity has no performance measure or the record lacks distance and power.
   Never both, never `max`.
2. **Speed factor.** Base XP = rate × (minutes the distance takes at reference
   pace) × clamp(speed ÷ reference speed, floor, 1.5). Floor is a researched
   proposal. Faster beyond 1.5× pays the same, never less.
3. **Power.** Where power/work is recorded, convert to the equivalent pace by
   the researched reference power at reference pace for that activity.
4. **Duration estimate.** Compendium MET → percent of heart-rate reserve via
   the researched MET-reserve relationship → v5 band → v5 points × 35, then
   × 0.5. Stop-start sports use reported active time, else a researched share
   of elapsed time. Label "estimated from duration".
5. **Skill split.** Continuous efforts of 10 active minutes or less, and
   interval/HIIT/stop-start types, go to Conditioning; longer continuous
   efforts go to Endurance; walks and hikes always go to Endurance. Decision
   17's muscle shares apply on top (running: Endurance 100, Conditioning,
   calves, quads, hamstrings 33; cycling quads, glutes; swimming back,
   shoulders, core; rowing back, hamstrings, core; walking and hiking calves,
   quads, glutes — the cardio skill chosen by this rule takes 100 per cent of
   base, each listed muscle 33 per cent, and running also gives 33 per cent to
   whichever of Endurance or Conditioning was not chosen).
6. **Flexibility.** Yoga → Flexibility; Pilates → Core and Flexibility 50/50;
   68 base XP a credited minute on decision 8's daily curve (60 full, 30 half,
   none beyond 90), no duration discount.
7. **Unknown types** are unsupported with a reason; invalid inputs (negative,
   non-finite, zero duration, contradictory intervals) are rejected with a
   reason and never produce XP.
8. The level multiplier `P` is applied only in the report's level comparisons,
   using `ScoringVersion.v5.levelMultiplier(forLevel:)`.

## Tasks

- [ ] **T1 — research note** (`qa/calibration/activity-scoring/sources.md`).
  Primary sources, cited, for: reference paces (rowing, running, walking,
  hiking, swimming, cycling), slow-pace floors, reference power at reference
  pace (rowing, cycling), 2024 Compendium MET codes for every registry
  activity, active-time shares for tennis, badminton and golf, and the
  MET-to-heart-rate-reserve relationship with its assumed maximal MET.
  Separate physical estimates from gameplay proposals. No code.
- [ ] **T2 — fixture and current-behaviour proof.** Sanitised
  `rowing-hevy-1000m-300s.json` (no personal title, live IDs or credentials)
  plus a HevyKit test proving the real `WorkoutAdapter.adapt` skips it with
  `IngestCopy.timedOrMeasuredNotScored`. Commit.
- [ ] **T3 — candidate scorer and invariant tests.** `ActivityCandidate`
  with constants from T1, and Swift Testing suite
  `Tests/IronroadCalibrationTests/ActivityCandidateTests.swift` covering
  `sameDistanceFasterNeverLosesXP`, `moreDistanceAtSamePaceEarnsMore`,
  `performanceCreditSurvivesLowerHeartRate`,
  `equalEvidenceAcrossSourcesScoresEqually`,
  `embeddedCardioUsesItsOwnEvidence`, `invalidCardioDoesNotPoisonLifting`
  (candidate-level: invalid record rejected, others unaffected),
  `durationOnlyHasAnExplicitPolicy`, speed-cap plateau, slow floor, skill
  split boundaries (10:00 vs 10:01), walks always Endurance, flexibility curve,
  and the 19 September row under both anchors. Commit.
- [ ] **T4 — report generator, executable and golden test.** Report sections:
  the two anchors for the 19 September row; every family fixture (5 km run at
  two paces, 1 km swim at two paces, level and uphill walk/hike, power-recorded
  ride, 1,000 m row at 4:00/5:00/6:00, 2,000 m in 10:00, tennis, badminton,
  golf active vs elapsed, Pilates and yoga) with method, base XP under A and B,
  and skill allocation; the invariant results; parity against the working set
  at levels 1, 20, 50 and 80; weekly progression for three declared schedules
  (weeks to Endurance/Conditioning 20/50/80/99, decay excluded and stated);
  proposed constants with sources; questions for sign-off. Commit the report
  and a README section with the pinned command.
- [ ] **T5 — amendment draft** (`docs/product/2026-09-22-activity-scoring-amendment.md`)
  marked *pending Ollie's sign-off*, listing exactly which spec and grill
  passages change once he chooses. Update the parent plan's Phase 1
  checkboxes. Release `pr-activity-calibration` to `branch`.

## Verification

```sh
./scripts/test.sh --cache-path "/Volumes/2TB SSD_Storage/MacOffload/Development/Cache/swiftpm"
swift run --cache-path "/Volumes/2TB SSD_Storage/MacOffload/Development/Cache/swiftpm" ironroad-activity-calibrate --output <new-scratch-file>
diff <new-scratch-file> qa/calibration/activity-scoring/report.md
python3 tools/roadmap/build_tech_tree.py --check
git diff --check
```

The full shared suite must stay green. iPhone and Watch builds are untouched.
