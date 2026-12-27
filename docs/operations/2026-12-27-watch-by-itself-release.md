# The Watch plays by itself — release of 27 December 2026

**Server v42 has been live since 14:14:47 UTC on 27 December 2026, and TestFlight build 3611 with the testing group
since 14:22:37.** The server is the rehearsed image `registry.fly.io/ironroad:rehearsed-aaac3c57e0ba`, built from master `aaac3c57e`. The app
is built from master `7714396f8`, which differs from it only in the roadmap. No migration ran, and no stored XP changed.

## Source, authority and scope

- On 26 December 2026 Ollie asked for every Watch screen to be thought through as if the Watch were the only device, and
  for the approved design to be built. On the 27th they were asked whether to add it to the main version, update the live
  server and send the app to TestFlight, and answered "yes, put it live".
- Merged for it: [#451](https://github.com/OlliePage/ironroad/pull/451).
- Already on master and first released here: [#449](https://github.com/OlliePage/ironroad/pull/449) and
  [#450](https://github.com/OlliePage/ironroad/pull/450) (signing in on the iPhone, and a health report for every
  player). **Signing in stays switched off** on the server.
- `fly.toml` changed one setting: `WATCH_KEYS_ENABLED` went from `"false"` to `"true"`. No secret was added.
- This is the first stage of [the design](../superpowers/specs/2026-12-26-watch-first-release-design.md). What a player
  notices is in Settings → What's new, under 27 December.

## Rehearsal (`12-27-2`)

- Snapshot `vs_8YPm41AwzxxYC4GVnZ4p`, 13:36:53 UTC, restored to the isolated Machine `81112e2b523018` on volume
  `vol_vgl7dowl06j25m1r`. Both are kept, stopped, until the drill is signed off.
- The release image, `registry.fly.io/ironroad@sha256:19d20bb1a9cb5f00988913b202fd9bae1c8aee24b8ba92f44acf0947bd9fbe62`,
  started twice on a copy of the snapshot and passed every check at the first attempt. The migrations still end in
  `v94-random-event-seen`.
- The way back to v41 is proven on that snapshot: its image starts on the copy that v42 has used, and leaves workouts, XP
  and events as they were.
- A second snapshot, `vs_xy5lb6B1aQQyfM0yzkBz`, was taken at 14:14:03, 40 seconds before the server was replaced.

## Deployment

| UTC | Step |
|---|---|
| 13:35:29 | #451 merged. Master is then file for file the code that was tested |
| 13:36:37 | The rehearsal starts, while another session finishes its tests on the Mac |
| 13:48:25 | Fly has built the release image (11 minutes 43 seconds) |
| 13:48:51 | The boot check has passed, and the way back is proven |
| 13:49:28 | The app's half starts |
| 14:10:13 | The signed app has passed its checks, the Watch's Apple Health capability among them |
| 14:14:23 | `predeploy` passes, with a snapshot 20 seconds old |
| 14:14:36 | `fly deploy -a ironroad --image registry.fly.io/ironroad:rehearsed-aaac3c57e0ba --only-machines 7811d23eb2e278 --ha=false --strategy immediate`, run by the agent on Ollie's word: release **v42** |
| 14:14:43 | The old server shuts down cleanly |
| 14:14:47 | `Listening`, and the health check passes a second later |
| 14:15:00 | `predeploy` again: "Post-deploy check passed" |
| 14:18:54 | Apple has the app |
| 14:22:37 | Build 3611 is ready on TestFlight |

The server waited on purpose until the signed app had passed. No archive had been signed before with the Watch's Apple
Health capability, or with Sign in with Apple on the iPhone, and a refusal there would have left the live game as it was.

## Checks on the live server

- Without a key, `/health` answers 200, and `/skills /equipment /energy/workout-debits /energy/reading /body-mass /drops
  /workouts`, `POST /watch/key` and `DELETE /watch/key` answer 401. A made-up Watch key gets 401 too.
- The Machine has every setting of `fly.toml` and no others.
- The log shows no error. The first pass took off 1,683 XP for atrophy in the 2 hours 27 minutes since v41 started, the
  rate of the nights before.

Not checked by the agent, because it needs Ollie's keys: `/health/report`, `/operator/summary` and
`scripts/verify-notifications.sh`.

## Rollback

- **One player's Watch:** the switch "Watch can make changes" in the iPhone's Settings.
- **Every Watch at once:** `WATCH_KEYS_ENABLED = "false"`. A Watch then keeps what it has not sent.
- **The server, to v41:** first set `ENERGY_CHECKS_ENABLED = "false"` in the `fly.toml` of a checkout at `aaac3c57e`, as
  "Going back to the previous server image" in the runbook says, or v41 can lower the XP of recent workouts. Then, with
  Docker quit: `fly deploy -a ironroad --image registry.fly.io/ironroad:rehearsed-d3d4efa99382 --only-machines 7811d23eb2e278 --ha=false --strategy immediate`.
- **The apps:** build 3610 works with v42.

## Apps

- **In the upload run**: 6,048 package tests, the 460 tests of the release scripts, all 1,357 tests inside the iPhone and
  iPad app, the four screen tests and all 478 tests inside the Watch app. None failed.
- **Before the merge**: the 36 tests that tap through the Watch's boxes, gear, lamps and outings, on 46 mm and on 40 mm;
  and a trial on simulators with the iPhone switched off, on a private server, before the join with signing in.
- Run from the `sh-watch-first` worktree as `IRONROAD_SLOW_MAC=6 make update-after-server`.

| Stage | This run | Build 3610 |
|---|---|---|
| Checks and packages | 27 s | 19 s |
| Tests, and the archive beside them | 19 min 42 s | 12 min 29 s |
| Checks of the archive, export and its checks | 36 s | 34 s |
| Waiting for the server | 4 min 52 s | 0 s |
| Upload | 3 min 46 s | 2 min 26 s |
| Apple's processing | 3 min 43 s | 3 min 27 s |
| In all | 33 min 9 s | 19 min 18 s |

**The 20 minutes were not kept.** The Mac was building another project for part of the tests (the load average passed
400), and more than three minutes passed between the signed app being ready and the server's last snapshot. With the
Mac to itself, a release should fit again.

## Still to do

- **Not tried by anyone yet: a real Watch.** Apple Health on the Watch, mobile signal and notices cannot be tried in a
  simulator. [The phone-off test evening](../superpowers/plans/2026-12-26-watch-phone-off-test-evening.md) tries them.
  Ollie chose to release before its first two steps, which the design had put first.
- Lifts from Hevy, and outings with no distance, still arrive through the iPhone. So does the first connection.
- The rehearsal's Machine, volume and snapshots stay until the drill is signed off, and so do those of `2026-12-27` and
  `rel1225`.

## Evidence

- Rehearsal receipt, on the Mac only: `.git/ironroad-rehearsals/12-27-2/state.json`. The folder also holds private copies
  of the live data.
- Upload receipt, on the Mac only: `MacOffload/Development/Scratch/ironroad/testflight/runs/20261227T134928Z-4f3e2a84/`.
- Logs: `MacOffload/Development/Scratch/ironroad/release-1227-watch/`.
