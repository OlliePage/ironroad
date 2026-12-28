# A first look at Train: release of 28 December 2026, just after midnight

**Server v49 has been live since 00:23:00 on 28 December 2026, and TestFlight build 3620 (version 0.2.0) with the testing
group since 00:32:43.** Both were built from master `1160b91a1` and went out from the M5 Mac mini.

## Authority and scope

- Ollie, 27 December 2026: "Let's try and deliver a slice at a time so that the user can benefit from incremental test
  flight upgrades, so they can sort of see it and play test it and give feedback".
- What Ollie notices: a TRAIN tab on iPhone and iPad with their own routines, a workout to open, shrink and leave, and a
  line saying that logging comes next. [The note to Ollie](2026-12-27-train-first-look-note.md) says what to try. Pull
  requests 463, 471, 480 and 483.
- Only the owner has the tab: `IRONROAD_TRAIN_PARTS` is `lift`, which the server answers to the owner alone.
  `TrainBuild.canLog` is false, so nothing of a workout is saved, sent or paid.
- No migration. The last one is still `v96-decay-speed`.

## Checks

- Somebody who had not built it tried to break it on both devices and mended six faults. Somebody else compared it with the
  agreed boards: 22 points match and 3 differ (`design/contract/train/verdicts/`). One is that sets cannot be logged yet. Two
  are the iPad app's own frame, which is the same on every tab.
- Rehearsal `v49` on a copy of the live data passed at the first attempt, in seven and a half minutes. The snapshot is
  `vs_YnvZoeYVgjjnc2lZqJK8`, asked for at 00:14:58. Going back to v48 is proven on it.
- After the deploy: "Post-deploy check passed". Without a key `/health` answers 200, and `/skills`, `/equipment`,
  `/train`, `/workouts` and `/energy/reading` answer 401. The start shows no error.
- Every test in the upload run passed.

Not checked by the agent, because it needs Ollie's keys or devices: the tab with their own routines on the live server, and
anything on a real iPhone or iPad.

## Times

| Stage | Server | App |
|---|---|---|
| Start | 00:14:52 | 00:14:52 |
| Rehearsal, or tests and archive | 7 min 34 s | 11 min 48 s |
| Checks, export, waiting | 24 s | 29 s |
| Deploy, or upload | 10 s | 2 min 6 s |
| Apple's processing | | 3 min 27 s |

**The 20 minutes were kept:** 17 minutes 51 seconds from the start to TestFlight. The merge and the date in What's new were
done first. One other build was on the Mac, against three for the release before, which took 31.

## Rollback

- **Only the tab:** set `IRONROAD_TRAIN_PARTS` to nothing in `fly.toml` and deploy, as "Train: take the tab away with its switch" in the
  production runbook says. No new app is needed.
- **The server, to v48:** with Docker quit, from a checkout at `1160b91a1`:
  `fly deploy -a ironroad --image registry.fly.io/ironroad:rehearsed-224de75ac738 --only-machines 7811d23eb2e278 --ha=false --strategy immediate`.
- **The apps:** build 3619 works with v49 and has no TRAIN tab.

The isolated Machine `8592e4a4e77e18`, its volume `vol_4qoy38opg80oowwr` and the folder `ironroad-rehearsals/v49` are kept
until the drill is signed off. The upload's receipt is in
`MacOffload/Development/Scratch/ironroad/testflight/runs/20261228T001452Z-3c7e90fa/`, on the Mac only.
