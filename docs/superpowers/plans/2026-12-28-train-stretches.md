# Guided stretches that pay Flexibility

Card `sh-train-stretches`. Ollie, 27 December 2026: a stretch pays a skill of its own, Flexibility, in a slice of its own with a
guided list, and no Stretch tile on TRAIN until then. The screen he agreed is the board `Stretch`.

## What a player does

TRAIN, Exercises, **Stretch**. The page before START lists five stretches with their pictures: eight holds of 45 seconds, six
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
- Screens: `StretchPage` (before START), `StretchScreen` (iPhone and iPad), a row in `ExercisesList`, the shared finish with the figure in
  place of a road. The ring, its sizes and the level card are the plank's.
- Boards first, in `design/contract/train` (slice 21): `StretchList`, `StretchReady`, `StretchSides`, `StretchHold`, `StretchPaused`, `StretchDone`, `PadStretchReady`, `PadStretch`.

Switch: part `stretch` of `IRONROAD_TRAIN_PARTS`, not in `fly.toml`. No table changes, so no migration.

## The tests

- `StretchSessionTests`: the next follows by itself, after an hour with the app closed too; Skip keeps the seconds; a second press does not skip
  the next; HOLD LONGER; after a pause you get into place again; a session read back from the disk.
- `ActivityScoringTests`: stretching pays what yoga pays, and the day's limit counts both.
- `RunPreviewTests`: 45 seconds at level 41 is 130; getting into place pays nothing.
- `LiveRunTests` and `RunSenderTests`: finished at the moment the last hold ended; sent once with held seconds, no track, one outing.
- Server: the part is off unless named; a stretch is paid, and a resend is not.

## For Ollie

- **Pause** is new on the agreed screen, at the top beside "4 of 8". Without it there is no way to stop.
- Another app's Flexibility workout in Health still pays nothing, as today. Paying those is a separate choice.
- The mark for last time is left off: the server keeps no length for each stretch.
- The Watch is a later step. Until then it is not told of a stretch.
