# Bent Over Row pictures, 12 October 2026

Roadmap node `ch-row-picture-fix`. Ollie reported that the picture for
Bent Over Row (Barbell), Hevy template `55E6546F`, shows a lifter standing
almost upright with the bar at hip height, which looks like a deadlift lockout
rather than a row.

## Audit

Every row and hip-hinge picture in `Apps/Shared/ExercisePictures.xcassets`
was checked against the movement it names. Two are wrong.

| Picture | Template | Fault |
|---|---|---|
| `ExerciseBentOverRowBarbell` | `55E6546F` Bent Over Row (Barbell) | The torso is 55–60° above horizontal and the bar hangs at the hips, so it reads as a standing hold, not a row. |
| `ExerciseBentOverRowDumbbell` | `23E92538` Bent Over Row (Dumbbell) | It shows a one-arm row with a knee and hand on a bench, which is Dumbbell Row (it has its own picture), not a free-standing two-dumbbell row. |

These pass: Dumbbell Row, Gorilla Row, Pendlay Row, T-Bar Row, Chest-Supported
T-Bar Row, Landmine Row, Meadows Row, Seal Row, Chest-Supported Incline Row,
the three seated cable rows, Seated Row, Low Row, Single-Arm Cable Row, the
three Iso-Lateral rows, Renegade Row, Inverted Row, Rowing Machine, Deadlift,
Romanian Deadlift (barbell, dumbbell and single-leg), Straight-Leg Deadlift,
Sumo Deadlift, Rack Pull, Good Morning, Cable Pull-Through, Bent-Over Rear
Delts and Upright Row.

## Candidates

`contact-sheet.png` shows each shipped picture beside its candidates at app
size (256 px) and list size (150 px). Each candidate has its full generation
image, its 64 px cleaned version and a `.prompt.txt` sidecar.

| Candidate | Self-check | Ruling |
|---|---|---|
| `bent-over-row-barbell-a` | Pass: torso about 30° above horizontal, back flat, knees soft, both hands on the bar at the belly. Recommended. | Awaiting Ollie |
| `bent-over-row-barbell-b` | Pass: torso about 35°, bar at the belly; only the near hand is visible. | Awaiting Ollie |
| `bent-over-row-dumbbell-a` | Pass: no bench, a dumbbell in each hand pulled to the lower ribs, torso about 40°. | Awaiting Ollie |

A fourth drawing (a second dumbbell version) failed the self-check and was not
shown: its far hand held the dumbbell behind the hip while the near hand was in
front of the belly.
