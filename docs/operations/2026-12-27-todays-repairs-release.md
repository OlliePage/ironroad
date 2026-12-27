# Today's repairs — release of 27 December 2026, evening

**Server v44 has been live since 18:24:18 UTC on 27 December 2026, and TestFlight build 3614 with the testing group
since 19:01:22.** The server is the rehearsed image `registry.fly.io/ironroad:rehearsed-6c753009274f`, built from master
`6c753009274f`. The app is built from master `faa0b37a7`, which differs from it in the plans, the roadmap, the runbook and
two tests of the release scripts. This was the first build the M5 Mac mini has sent to Apple.

## Source, authority and scope

- Ollie, 27 December 2026: "Let's try and deliver a slice at a time so that the user can benefit from incremental test
  flight upgrades". Finished repairs therefore go out without waiting for the TRAIN tab.
- What a player notices is in Settings → What's new, under 27 December.
- Train's part of the server went out **switched off**: `IRONROAD_TRAIN_PARTS` is empty in `fly.toml`.
- One migration ran, `v95-logged-workout`. It adds the place where workouts logged in Ironroad will be kept.

## Rehearsal (`v44`)

- Snapshot `vs_LN67gkbz4llNfpD3bzGy5`, 18:09:43 UTC, restored to the isolated Machine `48edd400c12e38` on volume
  `vol_vjzpxm1lzy2yl6z4`. Both are kept, stopped, until the drill is signed off.
- The release image is `registry.fly.io/ironroad@sha256:a4c5162fa6e4891f7b90df54cf6b67a719ba4cdfa5d65f81aa9e9249e91c35d5`.
- The boot check stopped once, because Docker could not see the folder that holds the copy of the data. Docker was
  started again with that folder shared, and the check then passed. The runbook's command now shares it.
- The way back to v43 is proven on that snapshot: its image starts on the copy that v44 has used, and leaves workouts, XP
  and events as they were.

## Deployment

| UTC | Step |
|---|---|
| 18:09:28 | The rehearsal starts |
| 18:24:09 | `predeploy` has passed. `fly deploy -a ironroad --image registry.fly.io/ironroad:rehearsed-6c753009274f --only-machines 7811d23eb2e278 --ha=false --strategy immediate` |
| 18:24:18 | `Listening`: release **v44**. The game was away for about ten seconds |
| after | `predeploy` again: "Post-deploy check passed" |
| 18:26:48 | The app's half starts, for the second time (see below) |
| 18:53:23 | Tests and archive have passed |
| 18:58:07 | Apple has the app |
| 19:01:22 | Build 3614 is ready on TestFlight |
| 19:07 | The notice to the iPhone is accepted by Apple, at the second attempt |

## Checks on the live server

- Without a key, `/health` answers 200, and `/skills /equipment /energy` answer 401.
- The Machine has every setting of `fly.toml` and no others.
- The log shows no error. The first pass took off 2,735 XP for atrophy since the last start.

Not checked by the agent, because it needs Ollie's keys: `/health/report`, `/operator/summary` and
`scripts/verify-notifications.sh`.

## Rollback

- **The server, to v43:** with Docker quit, from a checkout at `6c753009274f`:
  `fly deploy -a ironroad --image registry.fly.io/ironroad:rehearsed-aaac3c57e0ba --only-machines 7811d23eb2e278 --ha=false --strategy immediate`.
- **The apps:** build 3611 works with v44.

## Apps

Every test in the upload run passed: the package tests, the 461 tests of the release scripts, and the tests inside the
iPhone, iPad and Watch apps. Run as `IRONROAD_SLOW_MAC=3 make update-after-server`.

| Stage | This run | Build 3611 |
|---|---|---|
| Checks and packages | 1 min 43 s | 27 s |
| Tests, and the archive beside them | 24 min 52 s | 19 min 42 s |
| Checks of the archive, export and its checks | 1 min 48 s | 36 s |
| Waiting for the server | 0 s | 4 min 52 s |
| Upload | 2 min 55 s | 3 min 46 s |
| Apple's processing | 3 min 14 s | 3 min 43 s |
| In all | 34 min 34 s | 33 min 9 s |

**The 20 minutes were not kept.** The server's half took 15 minutes. The app's half first stopped at two tests of the
release scripts, and then shared the Mac with the building of Train, with the load average near 380 at its start.

## What went wrong, and what changed

- `qa/practice` was copied into the server's image and was missing from the list of folders that only tests use. It is
  on the list now.
- Another test failed when two rehearsals had the same file time, which the external drive keeps only in whole seconds.
  The test now makes the earlier one a day older.
- The notice to the iPhone failed, because the small helper that sends it had changed and Docker was already off. It went
  out when the finished upload was resumed. The runbook now says to leave Docker on until the app's half has ended.

## Evidence

- Rehearsal receipt, on the Mac only: `.git/ironroad-rehearsals/v44/state.json`. The folder also holds private copies of
  the live data.
- Upload receipt, on the Mac only: `MacOffload/Development/Scratch/ironroad/testflight/runs/20261227T182648Z-9adcaa8f/`.
- Logs: `MacOffload/Development/Scratch/ironroad/release-v44/`.
