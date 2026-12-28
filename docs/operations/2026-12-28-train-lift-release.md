# Log a lift in Ironroad: release of 28 December 2026

**Server v50 has been live since 08:20:33 on 28 December 2026, and TestFlight build 3621 (version 0.2.0) with the testing
group since 08:34:30.** Both were built from master `98c59999a` and went out from the M5 Mac mini.

## Authority and scope

- Ollie, 27 December 2026: "Let's try and deliver a slice at a time so that the user can benefit from incremental test
  flight upgrades, so they can sort of see it and play test it and give feedback".
- What Ollie notices: START opens a workout that logs each set, runs the rest clock, and is saved, paid and kept in the Log, on
  iPhone and iPad. [The note to Ollie](2026-12-28-train-lift-note.md) says what to try. Pull requests 466 and 486.
- Only the owner has it: `IRONROAD_TRAIN_PARTS` is `lift`, as since v49. `TrainBuild.canLog` is now true.
- No migration. The last one is still `v96-decay-speed`.

## Checks

- Every iPhone and Watch unit test in the upload run passed, and the four screen tests with them.
- A whole workout of 20 sets was played on an iPhone 17 Pro simulator against the practice server on the released code:
  Finish, Save, the result, the Log, Hevy's copy afterwards (paid nothing) and Remove. The app showed 10,004 XP and the skills
  gained 10,004.0. The same passed on an iPad on an earlier commit of the branch.
- Somebody who had not built it compared the screens with the boards, and somebody else tried to break saving. That last round
  was stopped once its findings were mended and the app tests had passed: its repeat on both devices was not finished.
- Five screens still differ from their boards and wait for Ollie: PadPlan, PadTrainHome, PadTrainPortrait and PadTrainNarrow (the
  iPad's own frame), and SetsSprint (which runner is drawn).
- Rehearsal `v50` on a copy of the live data passed at the first attempt. The snapshot is `vs_JX0OxjbeL99XtvJ2Zgk9B`. Going
  back to v49 is proven on it.
- After the deploy: "Post-deploy check passed". Without a key `/health` answers 200, and `/skills`, `/equipment`, `/train`,
  `/workouts` and `/energy/reading` answer 401.

Not checked, because it needs Ollie's keys or devices: a real workout on the live server, and anything on a real iPhone or iPad.

## Times

| Stage | Server | App |
|---|---|---|
| Start | 08:12:27 | 08:12:27 |
| Rehearsal, or tests and archive | 7 min 33 s | 13 min 19 s |
| Checks, export, waiting | 21 s | 36 s |
| Deploy, or upload | 12 s | 2 min 41 s |
| Apple's processing | | 4 min 58 s |

22 minutes 3 seconds from the start to TestFlight, two over the limit. The app's tests took a minute and a half longer than last
time, with a whole workout being played on the same Mac for the first minutes, and Apple took a minute and a half longer.

## Rollback

- **Only the tab:** set `IRONROAD_TRAIN_PARTS` to nothing in `fly.toml` and deploy, as "Train: take the tab away with its switch" in the
  production runbook says. A workout that is live or unsent keeps the tab until it is dealt with.
- **The server, to v49:** with Docker quit, from a checkout at `98c59999a`:
  `fly deploy -a ironroad --image registry.fly.io/ironroad:rehearsed-1160b91a173e --only-machines 7811d23eb2e278 --ha=false --strategy immediate`.
- **The apps:** build 3620 works with v50 and cannot log a set.

The isolated Machine `8edde69b320d08`, its volume `vol_49qkdmg2ozkpyjov` and the folder `ironroad-rehearsals/v50` are kept until
the drill is signed off. The upload's receipt is in
`MacOffload/Development/Scratch/ironroad/testflight/runs/20261228T081227Z-130816fb/`, on the Mac only.
