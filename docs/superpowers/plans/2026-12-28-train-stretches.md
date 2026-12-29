# Guided stretches that pay Flexibility

Card `sh-train-stretches`. Ollie, 27 December 2026: a stretch pays a skill of its own, Flexibility, in a slice of its own with a
guided list, and no Stretch tile on TRAIN until then. The screen he agreed is the board `Stretch`.

## What a player does

TRAIN, Exercises, **Stretch**, under the ten (since 29 December 2026 in the one list TRAIN has). The page before START lists five stretches with their pictures: eight holds of 45 seconds, six
minutes in all, stood up twice and down on the floor once.

| Holds | Stretch | Sides | Picture already in the app |
|---|---|---|---|
| 1, 2 | Shoulder stretch | left, right | `ExerciseShoulderStretch` |
| 3 | Cat-cow | none | `ExerciseCatCow` |
| 4, 5 | Seated hamstring | left, right | `ExerciseStretching`, the board's |
| 6 | Downward dog | none | `ExerciseDownwardDog` |
| 7, 8 | Chest stretch | left, right | `ExerciseChestStretch` |

The board's preview goes on to a pigeon. Nobody has drawn one, so it is not in the list.

Each hold has five seconds to get into place, then the ring fills and the next one follows by itself. **Skip** goes to the next
and keeps the seconds held. **HOLD LONGER** gives 15 seconds more, as for a plank. **Pause** stands it all still, and offers Finish and
RESUME like a run. After the eighth the finish comes up by itself: Save or Discard, and Keep going where it was
finished early, with one skill: Flexibility.

## How it is paid, once

A stretch session is one workout from START to Save, recorded by what records a run (`LiveRun`, then `RunSender`):

1. It is on the disk at START, every ten seconds and at every press. The hold in hand is worked out from dates.
2. Save puts it in Apple Health once, as Flexibility, under this workout's own ID, which is looked for before it is written again.
3. It goes to `POST /activities/health` once, under Health's ID, or the app's own where Health refused. The bytes are kept, so a resend is the
   same record, and the server answers `duplicate` and pays nothing.
4. Health's copy never comes back for pay: `HealthWorkoutMapping` leaves out Ironroad's own workouts, and maps nobody's Flexibility.
5. The Mobility diary gets one outing under the same ID as Health's.

The other way, a lift with timed holds, was turned down: Hevy's "Stretching" pays general cardio there (Ollie, 27 September 2026),
and the same stretch could come in twice, as a set and as an activity.

**No new figure.** Yoga already pays 68 Flexibility XP a minute, in full for the first hour of a day, half for the next 30 minutes and
nothing after, all of it to Flexibility. A stretch is scored by that function and shares that day with yoga and Pilates. The agreed board
was drawn from it: 45 seconds at level 41 is 68 × 0.75 × 2.54 = 130, and the board says +130.

It needs a name of its own, `ActivityType.stretching`: sent as yoga, the Log and the diary would call it yoga.

**Only seconds held are paid.** Getting into place, changing sides and pauses are not. The finish says both: "6:00 held, 6:40 in all".

## The files

- Core: `ActivityType.stretching` and `isFlexibility` in place of the comparisons with yoga and Pilates; `Train/StretchSession.swift`
  (the list, sides, seconds, skip, longer, getting back into place); `RunBody.stretches` and `paidSeconds`; `RunPreview`;
  `TrainPart.stretch`.
- Recording: `LiveRun` (start, settle by date, skip, longer), `RunSender` (held seconds, no track, the diary's outing), `AppleWorkoutRecorder`
  (Flexibility, no distance asked for).
- Words and figures: `Apps/Shared/Orchestration/StretchPresentation.swift`; the finish's two times in `RunPresentation`.
- Screens: `StretchPage` (before START), `StretchScreen` (iPhone and iPad), a row in `ExercisesList`, the shared finish with the figure in
  place of a road. The ring, the level card and what comes next are the plank's.
- Boards first, in `design/contract/train` (slice 26): `StretchList`, `StretchReady`, `StretchSides`, `StretchHold`, `StretchPaused`, `StretchDone`, `PadStretchReady`, `PadStretch`.

Switch: part `stretch` of `IRONROAD_TRAIN_PARTS`, on in `fly.toml` since it was joined with the rest of the night's work (29 December 2026), for the owner
alone, as lifting is. No table changes, so no migration.

To look at it: `--ironroad-train-fixture` with `--ironroad-train-state StretchHold` and the other boards' names, or
`--ironroad-train-run --ironroad-train-stretch` to play it by hand.

**At its release** the server goes out first, because an older one refuses a stretch. Every iPhone, iPad and Watch is on the new build before the first
one is saved, because an older app cannot read its receipt.

## The tests

- `StretchSessionTests`: the next follows by itself, after an hour with the app closed too; Skip keeps the seconds; a second press does not skip
  the next; HOLD LONGER; after a pause you get into place again; a session read back from the disk; 45 seconds at level 41 is 130.
- `StretchPresentationTests`: what the hold, the pause, the last one and the finish say.
- `LiveRunTests`: finished at the moment the last hold ended, with the app closed too; paid once for the seconds held, with no track and one
  outing; a lost answer sends the same bytes.
- `ScoringVersionV6Tests` and `HealthActivityDeletionTests`: stretching pays what yoga pays, shares its day, and is paid once when sent twice.
- `TrainPayloadTests`, `TrainRouteTests`: the part, off unless named.

## For Ollie

- **Pause** is new on the agreed screen, at the top beside "4 of 8". Without it there is no way to stop.
- Another app's Flexibility workout in Health still pays nothing, as today. Paying those is a separate choice.
- The mark for last time is left off: the server keeps no length for each stretch.
- The Watch and the Lock Screen are a later step. Until then neither is told of a stretch, but for the notice at the end of the hold in hand. With the app closed the holds after it have none.
