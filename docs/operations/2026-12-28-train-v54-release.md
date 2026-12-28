# Train, with every mend: Server v54 and build 3640, 28 December 2026

**Server v54 has been live since 21:53 on 28 December 2026.** It was built from master `8b76ff323`.
**TestFlight build 3640 (version 0.2.0) has been with the testing group since 22:01 that day.** It was built from master `55a4c4499`.
The M4 Mac mini, the one with the 1 TB drive, sent both.

From the first start to the phone took 65 minutes. The limit is 20. "Times" says where they went.

## Authority and scope

- Ollie wants each part of Train on TestFlight as soon as it is ready ([the programme](../superpowers/plans/2026-12-27-train-0-programme.md),
  "Releases").
- Pull request 556 joined the parts: 541 to 545, 548, 550, 551 and 553 to 555. Pull request 579 mended what stopped the first run.
- What Ollie notices. Train is still for the owner alone:
  - An exercise of your own, with the muscles it works.
  - A run or walk from the Watch, and a run followed on the Lock Screen.
  - Gold, silver and bronze runs, and the same runs as extra ghosts on the road.
  - A page for each lift with its four records, and a finish that lists every record won. Lifts with added weight or help can win them too.
  - A record page on the Watch, and adding or swapping an exercise there.
- The rowing machine's messages and rules are in it. No screen shows them, and `machines` is off.
- `IRONROAD_TRAIN_PARTS` is now `lift,run,lockScreen,watch,watchRun`. `watchRun` is new.
- One migration, `v100-own-exercise`: a new table and nothing else.

## The run that stopped

Build 3639, from `8b76ff323`, started at 20:55 and was stopped at 21:21, in the middle of a screen test. Nothing was uploaded, and the live
server had not changed. Four checks had failed:

1. **The Lock Screen's panel of a run** was too wide with a long ghost's name, or with ten hours on the clock on a narrow phone. This was
   a real fault. The name now takes two lines.
2. **The panel of a lift** was too wide by a rounding error. The check now allows a third of a point.
3. **The parts of Train the live server has on.** The test did not expect `watchRun`, which pull request 556 had switched on.
4. **"The Log and History are quick with 600 runs".** It missed its limit of 150 ms because the Mac was overloaded. On a quiet one it takes
   16 ms. The limit is now 2 seconds.

Pull request 579 mended all four and was merged at 21:25. It changes no server file, so the rehearsal of `8b76ff323` still stood.

## Checks

- **Rehearsal `v54`** on a copy of the live data passed at the first attempt, from snapshot `vs_P2NZjagm5662Uyy31alM3`. The release's own
  image migrated the copy, then started on it twice, and workouts, XP and events stayed as they were.
- **Going back to v53 is proven** on the same copy: v53's image starts on it and changes none of them.
- **A fresh snapshot** was taken just before the deploy, `vs_GPo7mkq5XnnPUYNX1y3LL`. Both are kept for 14 days.
- **After the deploy** the check passed at 21:53:35. The server runs
  `registry.fly.io/ironroad@sha256:796ee1f272018a9738a8f08ea2e63ed715d98bf82785b047d263e07c72166d49`, the image that was rehearsed.
- **The app's run** passed on `55a4c4499`: the package, server and script tests, 274 older and 1,392 newer iPhone tests, two screen tests
  through the iPhone app, and 530 Watch tests.
- **On the branch, done at 20:59 and so before the server changed:** a run on a simulator was recorded, kept and paid by a practice server
  (`testARealRunIsKeptAndPaid`). It passed at the third try. The first two stopped before the run's numbers appeared.
- **App Store Connect** shows build 3640 as valid and in testing.

**Not checked:**

- A real run or walk.
- The Lock Screen's buttons on a real iPhone.
- A run from a real Watch.
- The forge and the chest straight after a medal, and an exercise of your own made on an iPad.
- The receipts do not say whether the live reads that need a key were made (section 5 of the production runbook).

**The notice to players' phones was not sent.** This Mac has not had its one-time push setup ([app updates](app-updates.md)).

## Times

| The app | What | Time |
|---|---|---|
| 20:55:51 to 21:21:37 | First run, stopped | 25 min 46 s |
| 21:21:37 to 21:26:17 | The four mends, tested and merged | 4 min 40 s |
| 21:26:17 to 21:26:40 | Second run: checks and packages | 23 s |
| 21:26:40 to 21:51:28 | Tests and archive, side by side | 24 min 48 s |
| 21:51:28 to 21:52:10 | Export and checks | 42 s |
| 21:52:10 to 21:53:40 | Wait for the server | 1 min 30 s |
| 21:53:40 to 21:57:46 | Upload | 4 min 6 s |
| 21:57:46 to 22:01:30 | Apple's processing | 3 min 44 s |

| The server | What | Time |
|---|---|---|
| 20:55:55 to 21:10:20 | Rehearsal, image and boot check. The image took 13 min 33 s of it | 14 min 25 s |
| 21:10:20 to 21:52:18 | Ready, and waiting for a signed app that had passed | 41 min 58 s |
| 21:52:18 to 21:53:35 | Snapshot, deploy and the check after it | 1 min 17 s |

**Why it took so long:**

1. **The run that stopped cost 30 minutes.** The branch had run a chosen list of tests. The Lock Screen panel's tests and the server's
   settings were not on it, though the branch had changed both. They would have shown three of the four faults before the merge.
2. **Tests and archive took 25 minutes in the second run, and the plan has 8.** The archive and the package tests were done first. The app
   check came last, one step after another: 8 minutes to compile, 7 for the 274 older iPhone tests, 3 for the newer ones, 5 for the two
   screen tests and 2 for the Watch. On 27 December the whole check took 12.5 on this Mac.
3. **The first run shared the Mac** with the branch's last practice run for about four minutes. Compiling the package tests took 18 minutes
   in that run and 11.5 in the second.

Without the run that stopped, this release would still have taken 35 minutes, so the app check is the part to shorten.

## Rollback

- **One part:** take its name out of `IRONROAD_TRAIN_PARTS` in `fly.toml` and deploy, as "Train: take the tab away with its switch" in the
  production runbook says.
- **The server, to v53:** first make sure that no workout with an exercise of the player's own is waiting to be sent, because v53 would pay
  nothing for that exercise. Then, with Docker quit, from a checkout at `8b76ff323`:
  `fly deploy -a ironroad --image registry.fly.io/ironroad:rehearsed-9caa1934e1d5 --only-machines 7811d23eb2e278 --ha=false --strategy immediate`.
- **The apps:** build 3638 is the one before. The receipts show no test of it against v54.

The isolated Machine `8e453eb765d218`, its volume `vol_vgl7pod27qlo9gpr` and the folder `ironroad-rehearsals/v54` are kept until the drill is
signed off. The app's receipts are on the M4, in `Scratch/ironroad/testflight/runs/`: `20261228T212617Z-c8a99986` for build 3640 and
`20261228T205551Z-7c739db5` for the run that stopped.
