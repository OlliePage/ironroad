# Outfits and extra XP release — 23 December 2026

**Server v39 went live at 23:25:09 UTC on 23 December 2026**, and [v40](2026-12-25-small-faults-release.md)
replaced it on 25 December. It ran from the rehearsed image
`registry.fly.io/ironroad:rehearsed-c098bfca47a1`, built from master `c098bfca`
([#428](https://github.com/OlliePage/ironroad/pull/428), merged at 22:56:50 UTC). Three migrations ran.
On a copy of the same data they change no XP.

## Source, authority and scope

- Ollie asked for it on 23 December 2026, before any other work: test #428 on the Mac, merge it, deploy the
  server, upload to TestFlight, and publish the Cycling and Prayer diaries last.
- What is in it, what the Mac tested first, and the order it had to go in:
  [the release after December](2026-12-22-release-after-december.md).
- Migrations: `v86-accounts`, `v88-activity-graded-levels`, `v90-sign-in-keys`.
- Switched on: the lifting outfits (`IRONROAD_GEAR_ENGINE`, on unless set to false), six bonus weekends a year, the
  neglect bonus, XP for lifts added in Hevy, the 30-repetition cap, the comeback bonus, and shakes and Bonus XP
  Potions.
- Off, or hidden: sign-in, the two extra visitors, fights and their world. `OPERATOR_API_KEY` was not set, so
  `/operator/summary` answers 503.

## Rehearsal (`rel1224`)

- Production snapshot `vs_LN67gkbz4llNf8qGBg2z`, 22:58:53 UTC, restored to the isolated Machine `82dd430c030d18` on
  volume `vol_4y9j82gz3013kj1v`. Both are kept, stopped, until the drill is signed off.
- The release image did the migrating itself, on a copy, in Docker on this Mac: exactly the three migrations above
  were appended.
- **The first boot check failed, because of this Mac's emulator and not the server.** The first start passed. The
  second crashed with "Signal 4" before it had written a line. The address was in `libdispatch.so`, in the slow path
  of a lock two threads want at once (`_dispatch_unfair_lock_lock_slow`). That path makes the Linux call
  `FUTEX_LOCK_PI` and stops the program if the call is refused. Docker here runs Intel images through QEMU 7.0.0,
  which answers "Function not implemented" (errno 38). The same call, made natively on the same Linux kernel,
  works. So any Swift server can crash there at random, more often on a busy Mac. Fly runs the image without an
  emulator.
- **The second passed**, from a fresh copy of the snapshot, with Docker's Linux machine set to one processor, as the
  live Machine has: `registry.fly.io/ironroad@sha256:3db3057a3f9a9db0108a5ed0b912160e621eddbf2e8e1107d719b6493c5a32ee`,
  both starts, every check.
- The way back: "Going back to release v38 is PROVEN on snapshot vs_LN67gkbz4llNf8qGBg2z (rehearsal rel1224): its
  image starts on the upgraded copy and leaves workouts, XP and events as they were." That holds only until the new
  server has scored a workout (see Rollback).
- A settlement pass, brought forward to one minute on its own copy, took nothing back.

Counted on the copies, before and after, table by table:

- XP is the same to the last decimal, in the same 212 rows. Workouts, sets, loot, events and notices are unchanged.
- New: the four account tables, the calendar of bonus weekends (18 rows, three years), one empty column, and the
  first-start marks of the bonus weekends and the comeback bonus.
- Atrophy is worked out again whenever a server starts. With the stand-in body weight the rehearsal uses, earlier
  days rose by about 3.5%, in the old server just as in the new one. With the noted body weight the new server
  leaves every earlier day as it was, to nine decimals, and today's grows only by the hours since the last start.

## Deployment

| UTC | Step |
|---|---|
| 22:56:50 | #428 merged, which also closed #426 |
| 22:58:10 | Both halves start, from `c098bfca` |
| 23:09:34 | Fly has built the release image (11 minutes, the longest step) |
| 23:13:43 | The first boot check fails, see above |
| 23:16:39 | The second passes, and the way back is proven |
| 23:23:53 | Fresh snapshot `vs_Xo0ZYwvMajjoF0aG5KyZ` of the live volume, 14 days' retention |
| 23:24:29 | `predeploy` passes |
| 23:24:59 | `fly deploy -a ironroad --image registry.fly.io/ironroad:rehearsed-c098bfca47a1 --only-machines 7811d23eb2e278 --ha=false --strategy immediate`, run by the agent on Ollie's word: release **v39** |
| 23:25:06 | The old server shuts down cleanly |
| 23:25:09 | `Energy rules … version=3`, then `Listening`: every migration has run |
| 23:25:10 | The health check passes |
| 23:25:45 | `predeploy` again: "Post-deploy check passed", with the ledger ending in `v90-sign-in-keys` |

From the inventory to live took 27 minutes, over the 20 the script allows. The failed boot check cost six, and
comparing the copies by hand, which the runbook doesn't ask for, about another seven.

## Checks on the live server

- Without a key, `/health /skills /equipment /energy/workout-debits /health/report /diaries /workouts` answer 200 and
  then 401 six times. `/operator/summary` answers 503, as it should while no operator key is set.
- All 22 settings in `fly.toml` are the same on the Machine.
- The first atrophy pass took off 1,312 XP for the fifteen and a half hours since the old server's. The control on
  the copy, two minutes earlier, had given 1,309.
- Nothing in the log says `Cannot start`, `Cannot open the database`, `Workout ingest failed` or
  `Published content version no longer builds`.

Not checked by the agent, because it needs Ollie's keys: `/health/report`, `/diaries` and
`scripts/verify-notifications.sh`.

## Rollback

**No older server is a way back once this one has scored a workout.** It can't score again what this one has
scored, and it refuses the bike rides that the new app sends. Use the switches instead (runbook, section 7):
`IRONROAD_GEAR_ENGINE = "false"` turns the outfits off and leaves scoring version 8, and the bonus weekends, the
comeback bonus and the shakes each have their own.

## Apps

**TestFlight build 3608 (0.1.0) has been with the testing group since 23:39 UTC on 23 December 2026.** It is
built from master `c098bfca`, the same commit as the server.

- **Before the merge**, on this Mac: every test inside the iPhone app (1,113) and inside the Watch app (255), four
  screen tests, two picture tests and the 5,535 package tests
  ([what they found, and what was looked at](2026-12-22-release-after-december.md#on-a-mac-before-428-is-merged)).
- **In the upload run**: the package tests and the release scripts' tests again, beside the archive. The run's own
  check of the app was left out, because the same tests had just passed on the same app code and two more simulators
  would not fit in this Mac's 16 GB. The receipt holds that reason.
- **After it**: the tests that tap through the iPhone app. They did not run on this build. They are for the app of
  [25 December](2026-12-25-small-faults-release.md) instead.
- Run from the main checkout as
  `IRONROAD_SLOW_MAC=12 python3 scripts/prepare_testflight.py upload --after-server --skip-app-check "<reason>"`.

| Stage | This run | Build 3607, the same afternoon |
|---|---|---|
| Checks and packages | 36 s | 2 min 44 s |
| Package tests, and the archive beside them | 31 min 8 s | 45 min 31 s |
| Checks of the archive, export and its checks | 1 min 27 s | 2 min 24 s |
| Upload | 4 min 51 s | 6 min 1 s |
| Apple's processing | 3 min 10 s | 3 min 11 s |
| In all | 41 min 12 s | 59 min 52 s |

- From the merge to the testing group took 42 and a half minutes. The aim is 20. This Mac's fan does not turn, and
  during the tests and the archive it worked at about a seventh of its speed. At full speed that stage took under
  16 minutes in October.
- What's new dates this release 24 December: each entry has a date of its own, and the 23rd is December's.
- Signing: as in December, the App Store key signed in Apple's cloud.
- Privacy, read off the archive that was uploaded: the iPhone app, the Watch app and all four extensions now carry
  their file. The skills widget and the level-up notification's own page had none in build 3607.
- After the upload the script tidied up: 7.9 GiB of rebuildable output. It left the source copies of builds 3556 and
  3557, which Git no longer knows as worktrees.
- The script's own notice to the iPhone was not sent: this Mac has no push setup for it
  ([app-updates.md](app-updates.md)).
- Receipt, on the Mac only: `MacOffload/Development/Scratch/ironroad/testflight/runs/20261223T225810Z-c2354431/`.

## The two diaries

**Cycling and Prayer are not published yet.** Publishing needs `CONTENT_PUBLISH_API_KEY`, which is not on the Mac
that made this release and which only Ollie handles. First the phone opens Achievements on the new build, so that it
sends its past rides.

Rehearsed from 23:32 to 23:40 UTC on a practice server, a debug build of the merged code, at the end through the
content tool's own prompts:

- It began with the list the live server has: 8 diaries, 167 tasks. Publishing gave "33 tasks added … Now live:
  10 diaries, 200 tasks."
- Five rides and three mindful sittings sent before the publish counted at once: Cycling Easy 4 of 4, Medium 3 of 5,
  Hard 1 of 4; Prayer Easy 5 of 5, Medium 1 of 4.
- Each finished tier paid its lamp once. A second claim paid nothing.
- The way back works: publishing the older list took both diaries away, and publishing the new one again brought them
  back with their claims, and paid nothing twice.

## Evidence

- Rehearsal receipt, on the Mac only: `.git/ironroad-rehearsals/rel1224/state.json`. The folder also holds private
  copies of the live data, mode 0600.
- Logs: `MacOffload/Development/Scratch/ironroad/tf-october-reports/release/logs/`.
