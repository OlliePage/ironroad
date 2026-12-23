# Timed holds score as bodyweight work

**Date:** 2026-09-14. **Status:** designed and built on
`claude/bodyweight-exercise-xp-bug-ca4b09` under roadmap node `pr-timed-holds`;
the tempo constant and the one-off re-score of the September 14 session are
Ollie's calls and are listed at the end. **Owner request (Ollie, 2026-09-14):**
"i did planks today and scored 0xp. thats wrong. doing plank and any other
bodyweight exercises deserves exp. its hard to even do planks for 40 seconds."

## What happens today, and why

The phone showed *Set 3, Plank, 0:41, NOT SCORED — Timed or measured work is not
scored as lifting.* That message is `IngestCopy.timedOrMeasuredNotScored`, and it
is reached from one place: `WorkoutAdapter.adapt` skips every Hevy exercise
template whose `type` is `duration`, `distance_duration`, `steps_duration` or
`floors_duration` before it looks at a single set. `HevyExerciseType` folds all
four into `.timeOrDistance`, `resolveLoad` answers `.notLifting`, the processor's
`makeScoringInput` leaves the exercise out of the replay input and the projection
store's `validateScoringInput` refuses the type if it ever appears.

This was a scope decision, not a formula decision. The MVP ingest plan of
2026-09-01 wrote the skip; two documents of 2026-09-08 (the Hevy-levels mini-app
assessment and the workout-only first-slice card) each say *"Timed planks
currently score no lifting XP; this plan does not invent a duration formula."*
Nothing in `ironroad-app-spec.md` names timed work at all. The lifting formula is
Epley on weight and reps, so a hold had no way in.

Repetition-counted bodyweight work is not affected: Hevy `reps_only` and
`bodyweight_reps` templates already resolve to body mass as the load and score
like any other set. The gap is timed work only.

## Decision

**A timed hold is a bodyweight set whose repetitions are its seconds divided by a
tempo.** For a set on a Hevy template of type `duration`:

```
load        = body mass                     (as reps_only already does)
repetitions = durationSeconds / 3           (holdSecondsPerRepetition = 3)
```

Everything downstream is the existing engine, untouched: Epley e1RM, the rolling
best per template (21-day hold, 4 per cent a month decay, floor 15 per cent
below peak), `I = load / e1RM_best`, `I^2.5`, the warm-up cap at `I = 0.5`, the
failure multiplier, drop sets on their actual load, primary 100 per cent and
secondary 33 per cent attribution, the strength term `S`, the level multiplier
`P`, equipment modifiers, muscle memory and the Energy tier.

The constant lives in `LiftingXP.Constants.holdSecondsPerRepetition: Double?`.
`nil` means holds are not scored. **Scoring version 3** is version 2 with that
constant set to 3; versions 1 and 2 keep `nil`, so every stamped workout replays
exactly as it does today (decision 5). `ScoringVersion.current` becomes v3.

`distance_duration`, `steps_duration` and `floors_duration` stay not-lifting.
Runs, walks, rows and stair climbs are cardio, fed from Health heart rate on the
phone (decisions 16 and 17); scoring them from Hevy as well would count them
twice.

### Which templates this reaches

Hevy's standard library has 24 `duration` templates (live account, 2026-09-01;
`qa/fixtures/exercise-templates.json`). The existing muscle-group gate decides
which of them can score, and it already gives the right answer without a new
authored table:

| Scores under v3 | Feeds | Stays unscored (no mapped group) |
|---|---|---|
| Plank, Side Plank, Hollow Rock | core | Aerobics, Air Bike, Battle Ropes, Boxing, Climbing, HIIT, Jump Rope, Skating, Skiing, Snowboarding, Spinning (`cardio`) |
| Reverse Plank, L-Sit Hold | core, triceps 33 | Front Lever Hold, Handstand Hold, Pilates, Warm Up, Yoga (`full_body`, no secondaries) |
| Dead Hang | back 133, forearms 33 | Stretching (`other`) |
| Wall Sit | quads, core 33 | |

Yoga, Pilates and Stretching are Flexibility's, from Health, and stay there.

## The numbers

80 kg, v3, core at level 1, `P = 1`, no equipment, neutral Energy. A first-ever
plank session sets its own rolling best, so `I` is the same for every set (the
load is body mass throughout) and XP is proportional to hold length.

| Set | Repetitions | e1RM | I | XP |
|---|---:|---:|---:|---:|
| Plank 51 s (fixture) | 17.00 | 125.3 kg | 0.638 | 1,733 |
| Plank 30 s (fixture) | 10.00 | 106.7 kg | 0.638 | 941 |
| Plank 31 s (fixture) | 10.33 | 107.6 kg | 0.638 | 976 |
| Session core XP | | | | 3,650 |
| Plank 41 s (Ollie's set), first session | 13.67 | 116.4 kg | 0.687 | 1,614 |
| Same set at core level 10 / 30 | | | | 1,761 / 2,946 |

For scale, under the same engine on the same day: 14 push-ups pay 1,629; a
barbell set of 8 at 85 per cent of a 100 kg best pays 1,546. So a 41-second plank
is worth about a set of 14 push-ups, which is what it feels like.

Against an established best (a 2-minute plank, 40 repetitions): 30 s pays 347,
60 s pays 777, 90 s pays 1,277, 120 s pays 1,838. Longer is always more once a
best exists.

**Known shape, not a defect of this rule.** Within the session that sets the
best, per-set XP peaks around 90 s (1,877) and eases after it (120 s: 1,838;
180 s: 1,668; 300 s: 1,333), because Epley's denominator grows with the
repetition count the set itself supplies. A 40-rep push-up set behaves the same
way today. It cannot be farmed: a 10-minute wall sit pays 845.

**Update, 22 December 2026:** that shape holds only while a set can be its own
best: in an exercise's first session, and in any session scored under version 6
or earlier. From version 7 a set is measured against the best from before the
session, so a longer hold no longer lowers its own intensity: after a best of
30 s, a 300 s plank pays 25,351.5 and an hour pays 935,764. Version 8 counts a set
as at most 30 repetitions (90 s), or as many as the best ever already predicted at
that load, whichever is more. Both holds then pay 5,166.9, and one past that point
pays the same, not more, until the next session (`LiftingXP.countedRepetitions`).

The best still records the whole hold, so the sessions after it pay less. That is
Ollie's rule of 4 October: a new best is the yardstick from the next session. Base
XP over four sessions at 80 kg, the first a hold of 30 s:

| The next three sessions | Version 7 | Version 8 |
|---|---:|---:|
| 90 s, 90 s, 90 s | 10,323 | 10,323 |
| 300 s, 90 s, 90 s | 27,300 | 7,116 |

The other choice is to record only the repetitions that counted. Version 8 would
then pay 10,323 for both, but the best would no longer show what was done. Ollie was
given these totals on 22 December 2026. Version 9, which new workouts take from the
release after December's, has the same rule and pays a quarter of each figure. The
choice can be changed until the first workout is stamped 8 or 9.

**Tempo sensitivity** for the 41 s first-session set: 2 s per repetition pays
1,810, 3 s pays 1,614, 4 s pays 1,425. Three seconds is the ordinary controlled
rep (a 2-0-1 or 1-0-2 tempo) and the usual time-under-tension equivalence of a
set of 8 to 12 to roughly 30 to 40 seconds. It is one versioned constant; a
later version can change it without touching a stamped workout.

## Rejected designs

1. **A separate duration formula** (XP per second against a best-hold table).
   A second engine with its own rolling best, its own replay reconstruction and
   no natural place for `S`, `P`, warm-ups or failure sets. Twice the replay
   surface for the same answer. Rejected.
2. **Fixed XP per hold set.** Ignores effort and length, so it is farmable by
   logging many 5-second sets. Rejected.
3. **Scoring every `duration` template**, including cardio and full-body ones.
   There is nothing to attribute them to, and cardio would be counted twice
   against Health. The existing muscle-group gate already refuses them. Rejected.
4. **Changing what version 2 means** so today's session scores without a new
   version. Forbidden by decision 5; a stamped workout must replay exactly.
   Rejected.
5. **Per-exercise hold factors** (a wall sit is "harder" than a plank). That is
   an authored table the spec rules out for lifting attribution, and the
   rolling best already makes each template score against itself. Rejected.

## Architecture

No schema change. No client change: `WorkoutSetPayload` already carries
`durationSeconds` and `isScored`, so the phone shows the plank's XP and its
duration metric as soon as the server scores it.

- `HevyExerciseType`: `"duration"` becomes `.timed`; the three distance and step
  types keep `.timeOrDistance`. `resolveLoad(.timed)` returns body mass through
  the existing positive-load guard; `.timeOrDistance` still returns `.notLifting`.
- `LiftingXP.Constants.holdSecondsPerRepetition: Double?` (default `nil`),
  validated finite and positive when set. `LiftingXP.holdRepetitions(
  durationSeconds:secondsPerRepetition:)` returns the repetition count or `nil`
  for a missing, non-finite or non-positive duration. Both ingest and replay call
  it, so they cannot disagree.
- `ScoringVersion.v3`, registered; `current` returns it.
- `IngestCopy.missingOrInvalidHoldTime`: *"Missing or invalid hold time. This
  effort hasn’t been scored."* The registry test covers it through `allCases`.
- `WorkoutAdapter.adapt` gains `lifting: LiftingXP.Constants = .default`. A
  `.timed` exercise with holds off is skipped with the existing timed message;
  with holds on, each recognised set needs a valid duration (else the new
  message) and a positive body mass (else the existing unscorable reason).
  Unrecognised set types stay marked rows, as today.
- `ScoringWorkoutProcessor`: the stamped version is resolved before adaptation
  and its `lifting` constants are passed in; `makeScoringInput` keeps `.timed`
  exercises when the stamped version scores holds, so a v1 or v2 ingest writes
  byte-identical inputs to today.
- `SQLiteProjectionStore`: `validateScoringInput` accepts `.timed`;
  `readAdaptedExercises` reads `duration_seconds`, derives repetitions with the
  version's constant, and omits the set with the timed message when that version
  does not score holds or with the hold-time message when the duration is
  invalid. A rescore down to a version without holds therefore degrades to
  "not scored" rather than refusing the whole account.

## History and the September 14 session

Stamped v1 and v2 workouts are untouched. Today's session was ingested under v2
with the plank left out of its stored scoring input, so no replay under any
version can recover it from the database alone; a re-ingest can, because it
re-fetches the workout from Hevy. Three steps, all Ollie's to take once the
server is deployed, under the production runbook's mutation rules:

0. On a snapshot, `SELECT DISTINCT scoring_version FROM workout_log;` and the
   same for `derived_award`. The global rescore restamps every row
   unconditionally, and `SQLiteJourneyStore` keeps a legacy workout's Move
   Points only while it is still stamped 1, so a `1` anywhere means the
   rescore below would strip that workout's Move Points until a later named
   rescore restored the stamp. In that
   case stop here and route the change through the runbook's snapshot and
   rehearsal gates; do not run step 1 on this claim alone.
1. `ironroad-server rescore --to 3 --operation <name>` restamps every workout to
   v3 and replays. Nothing changes for a v2-stamped workout: v3 equals v2 for
   every stored input.
2. Edit the session in Hevy (a note is enough). Reconciliation re-ingests it
   under its new v3 stamp and the three planks score.

Without step 1 the re-ingest keeps the v2 stamp and the planks stay at zero.

## Testing

Failing tests first, then the change, module by module: exercise type mapping
and load resolution; the constants validation and the repetition maths; the v3
registry entry and `current`; the adapter with holds on, holds off, a missing
duration, warm-up and failure kinds, and a `distance_duration` template; the
processor scoring core XP for a plank under `.current` and nothing under `.v2`
with the drill-down carrying the duration; replay agreement for a `duration`
fixture (peak `80 × (1 + 17/30)`, identical XP after replay, raw history keeps
`weightKilograms == nil` and `durationSeconds == 51`); the projection validator
accepting `.timed` and still refusing `.timeOrDistance`. Then the whole gate,
`./scripts/test.sh`, and the QA rig fed `qa/fixtures/full-body-a.json` to
re-pin the iOS acceptance test's total level (151 today) at its new value.

## Out of scope

Custom templates (`in-custom-templates`); a hold-specific personal-record bonus
(`pr-personal-record-bonus`); tuning the tempo (`pr-xp-pacing-calibration`);
scoring `distance_duration` from Hevy.
