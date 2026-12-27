# Which app each workout came from: release of 27 December 2026, night

**Server v48 has been live since 23:15:11 on 27 December 2026, and TestFlight build 3619 with the testing group since
23:37:57.** Both were built from master `224de75ac` and went out from the M5 Mac mini.

## Authority and scope

- Ollie, 27 December 2026: "Let's try and deliver a slice at a time so that the user can benefit from incremental test
  flight upgrades".
- What a player notices: each workout in the Log, on Home and on its own page shows Ironroad's icon, Hevy's name or a red
  heart for Apple Health (pull request 479).
- No migration. The last one is still `v96-decay-speed`.
- The TRAIN tab is in this build and stays hidden: `TrainBuild.isReady` is false and `IRONROAD_TRAIN_PARTS` is empty.

## Checks

- Rehearsal `v48` on a copy of the live data passed at the first attempt, in eight minutes. The snapshot is
  `vs_vYL9jRyoOQQYCnPYJVjm5`, taken at 23:07:03. Going back to v47 is proven on it.
- After the deploy: "Post-deploy check passed". Without a key `/health` answers 200, and `/skills`, `/equipment`,
  `/train`, `/workouts` and `/energy/reading` answer 401. The log shows no error after the start.
- Every test in the upload run passed.

Not checked by the agent, because it needs Ollie's keys: the badges on their own Log, and `/health/report` with a key.

## Times

| Stage | Server | App |
|---|---|---|
| Start | 23:06:56 | 23:06:49 |
| Rehearsal, or tests and archive | 7 min 32 s | 16 min 9 s |
| Checks, export, waiting | 34 s | 49 s |
| Deploy, or upload | 9 s | 8 min 25 s |
| Apple's processing | | 5 min 45 s |

**The 20 minutes were not kept:** 31 from the start to TestFlight. Two builders were using the Mac, the tests took 16
minutes, and the upload and Apple took 14 together, against 6 on the best run.

## Rollback

- **The server, to v47:** with Docker quit, from a checkout at `224de75ac`:
  `fly deploy -a ironroad --image registry.fly.io/ironroad:rehearsed-26e05451c976 --only-machines 7811d23eb2e278 --ha=false --strategy immediate`.
- **The apps:** build 3618 works with v48. It ignores the badges.

The isolated Machine `805620a6426098`, its volume `vol_vldp879qjo61y3g4` and the folder `ironroad-rehearsals/v48` are kept
until the drill is signed off. The upload's receipt is in
`MacOffload/Development/Scratch/ironroad/testflight/runs/20261227T230649Z-881e44b5/`, on the Mac only.
