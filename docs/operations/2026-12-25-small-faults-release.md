# Small faults and a smaller app — release of 25 December 2026

**Server v40 went live at 04:25:54 UTC on 25 December 2026, and TestFlight build 3609 reached the testing group at
04:45:49.** [v41 and build 3610](2026-12-27-ipad-and-two-devices-release.md) replaced them on 27 December. Both are built from master `f9fbe5e0`, the server as the rehearsed image
`registry.fly.io/ironroad:rehearsed-f9fbe5e0b1dc`. No migration ran, and nothing already stored changes.

## Source, authority and scope

- Ollie asked on 25 December 2026 for the open pull requests to be merged and deployed. All four went in, in this order:
  [#427](https://github.com/OlliePage/ironroad/pull/427) (the write-up of the seven October reports),
  [#433](https://github.com/OlliePage/ironroad/pull/433) (the release scripts),
  [#434](https://github.com/OlliePage/ironroad/pull/434) (the small faults, a workout's notification and the smaller
  app) and [#430](https://github.com/OlliePage/ironroad/pull/430) (the record of the releases of 23 December).
- For the server only #434 matters, and [#432](https://github.com/OlliePage/ironroad/pull/432), which changes how its
  image is built. What a player notices: [small faults](../qa/2026-12-24-small-faults.md) and
  [the Watch's bag, the lamp pages and a workout's notification](../qa/2026-12-24-watch-bag-lamps-and-notifications.md).
- No setting in `fly.toml` changed.

## Rehearsal (`rel1225`)

- Production snapshot `vs_mk24mzJBVjjkFXqYgQYPP`, 04:10:03 UTC, restored to the isolated Machine `8e4520b7614d08` on
  volume `vol_rnmwkp3mkk8pp814`. Both are kept, stopped, until the drill is signed off.
  Later that day Ollie had the Machines and volumes of the eight rehearsals before it deleted from Fly: `rel1010`,
  `rel1011`, `rel1011b`, `rel1012`, `rel1014`, `e1014`, `rel1223` and `rel1224`.
- The release image, `registry.fly.io/ironroad@sha256:e54c4da4445aaf8cb71aa3ddd472953b9030cc86731bcaa013cdeda9a3393b7f`,
  had no migration to append. It started twice on a copy of the snapshot, in Docker on this Mac, and passed every
  check at the first attempt. The emulator's "Signal 4" crash of 23 December did not come back: Docker's Linux machine
  had one processor from the start, as section 3 of the runbook advises.
- The way back: "Going back to release v39 is PROVEN on snapshot vs_mk24mzJBVjjkFXqYgQYPP (rehearsal rel1225): its
  image starts on the upgraded copy and leaves workouts, XP and events as they were."
- The first start on the copy took off 3,557 XP for atrophy, far more than an hour's worth. The rehearsal uses a
  stand-in body weight, and with it every earlier day rises by the same 3.49%. The rehearsal of v39 showed the same,
  in the old server just as in the new one, and no code for atrophy has changed since. The live server, which knows
  the real weight, took off 82 XP for the hour since its nightly pass.
- Before the deploy, four readers went through the four pull requests as one release: the live data, the release
  build, the release scripts and the documents. None found a reason to stop.

## Deployment

| UTC | Step |
|---|---|
| 04:07:40 to 04:09:02 | #427, #433, #434 and #430 merged |
| 04:09:40 | Both halves start, from `f9fbe5e0` |
| 04:10:03 | Snapshot of the live volume |
| 04:11:54 | The copy is on the Mac. Nothing to migrate |
| 04:24:00 | Fly has built the release image (14 minutes, the longest step) |
| 04:24:48 | The boot check has passed, and the way back is proven |
| 04:25:07 | `predeploy` passes, with Docker quit and the snapshot 15 minutes old |
| 04:25:45 | `fly deploy -a ironroad --image registry.fly.io/ironroad:rehearsed-f9fbe5e0b1dc --only-machines 7811d23eb2e278 --ha=false --strategy immediate`, run by the agent on Ollie's word: release **v40** |
| 04:25:50 | The old server shuts down cleanly |
| 04:25:54 | `Energy rules … version=3`, then `Listening` |
| 04:25:55 | The health check passes |
| 04:26:15 | `predeploy` again: "Post-deploy check passed" |

**The server's half took 16.5 minutes from the inventory to live, and stayed inside the 20 for the first time.** The
server was away for four seconds. The image was the first one with a layer of its own for the packages: 5 minutes
for them and 6 for Ironroad's own code, where both together took 9.5 on 23 December. The next image should need only
the 6, as long as the packages stay the same and the builder still has the layer.

## Checks on the live server

- Without a key, `/health /skills /equipment /energy/workout-debits /health/report /diaries /workouts` answer 200 and
  then 401 six times. `/operator/summary` answers 503, as it should while no operator key is set.
- All 22 settings in `fly.toml` are the same on the Machine.
- Nothing in the log says `Cannot start`, `Cannot open the database`, `Workout ingest failed` or
  `Published content version no longer builds`.

Not checked by the agent, because it needs Ollie's keys: `/health/report`, `/diaries` and
`scripts/verify-notifications.sh`.

## Rollback

- **Superseded on 27 December 2026**: from v41 the way back is v40, as [its record](2026-12-27-ipad-and-two-devices-release.md#rollback) says.
- **v39 is a way back, and nothing older is.** This release changes neither the scoring nor what is stored, so v39 can
  go on from here. With Docker quit, from a checkout at `f9fbe5e0b1dc`: `fly deploy -a ironroad --image registry.fly.io/ironroad:rehearsed-c098bfca47a1 --only-machines 7811d23eb2e278 --ha=false --strategy immediate`.
- While v39 runs with the new app installed, leave **Update** alone on a planned session whose sets you have changed:
  the new app relies on the server to move each change to its set, and v39 keeps it by position. Nothing scored is
  touched either way.
- The switches of section 7 of the runbook work as before.

## Apps

**TestFlight build 3609 (0.1.0) has been with the testing group since 04:45:49 UTC on 25 December 2026.** It is
built from master `f9fbe5e0`, the same commit as the server.

- **In the upload run**: 5,563 package tests, the 443 tests of the release scripts, and, for the first time in a
  release, the check of the app on simulators (`scripts/app_check.py`): all 1,124 tests inside the iPhone app, the four
  screen tests, and all 259 tests inside the Watch app. None failed, and no part was left out. Three skipped
  themselves: two of the scripts', and the phone's own upload, which needs a practice server and
  [ran afterwards](#afterwards-on-the-same-code).
- **Before the merges**, on this Mac and on the same code: the package tests and the tests inside both apps, nine more
  tests that tap through the iPhone app, and 15 of the 20 that tap through the Watch app. The other five refuse the
  size of this Mac's Watch simulator.
- The app is **164.9 MB, where build 3608 was 206.7 MB**: `Bakes` and `DemoFixtures`, which only tests and previews
  read, are no longer in it. Nothing else is missing. All six privacy files are there.
- Run from the main checkout as `IRONROAD_SLOW_MAC=6 make update-after-server`.

| Stage | This run | Build 3608 |
|---|---|---|
| Checks and packages | 52 s | 36 s |
| Tests, and the archive beside them | 28 min 34 s | 31 min 8 s |
| Checks of the archive, export and its checks | 36 s | 1 min 27 s |
| Upload | 2 min 55 s | 4 min 51 s |
| Apple's processing | 3 min 9 s | 3 min 10 s |
| In all | 36 min 9 s | 41 min 12 s |

**The app's half did not keep to the 20 minutes.** Build 3608's run left the check of the app out; this one had it,
and waited for it. The archive was ready after 19 minutes and the package tests after 22 and a half. The app check
needed 28.6 minutes: 26.5 for the iPhone, 10 of them to compile it beside everything else, and 2 for the Watch. What
takes the time inside the app's tests is reading: they draw a page and read its words back from the picture. In a
sample of one test that was 72% of the time, and each page was read twice. Later that day the tests were changed to
read it once, without leaving a test out ([runbook](production-runbook.md#a-release-in-20-minutes)). The Mac plays a part
too: its own fan does not turn, and just after the release it ran at 2.3 GHz, about half its full speed.

## Afterwards, on the same code

On 25 December 2026, on this Mac's own simulators, with the app exactly as it was tested for the upload.

| Tests | Result |
|---|---|
| The 164 tests that tap through the iPhone app and had not run on this code (four stood in front of the release) | 149 passed, 2 failed, 13 were skipped: 11 of these need a practice server or a helper, and 2 only take pictures |
| Seven of those 11, against a practice server with the same code | All passed: a fight to its end (once won, once lost), running away, a workout sent, a workout taken away, a new best, the fade warning and the cached Energy receipt |
| One more of the 11, with a helper of its own | Passed: the notifications of two level-ups, opened up and tapped |
| The phone's own upload, against the practice server | Passed: a test inside the app, which the release run had skipped |
| The five Watch tests that need a small Watch | All passed on a 40 mm Watch, with a build that differs from the released one only in the text of What's new |

**None of them found a fault in the app.** Eight no longer fitted it, or tripped over the way they were written: the two
that failed, five of the seven with a practice server, and one on the Watch. They have been mended since (card
`qa-screen-tests-dec25`), and the rows below the first are with the mended tests. The
[lessons page](../lessons-learned.md) says how to avoid each.

- **Running away from a fight passed for the first time.** The test had skipped itself since it was written on 6
  September, because no practice player could run. Since 28 September that takes Endurance 50; four long runs give it.
- **A lost fight passed again**, for the first time since 6 September. In December the test had always stopped before
  the fight began.
- **A notification on the Watch** scrolls, says what it should and opens the right result. That test needs the message
  sent to it while it waits, and looked for a Dismiss row that watchOS 27 no longer has.
- **Three of the eleven stay untried**: the Energy cycle needs a runner, and the two of the skill history a fixture,
  that are not in the repository.

## Still to do

- **Not looked at by eye**: the first start of this build from TestFlight, an outfit's total, a loot box with an
  outfit piece in it, drinking a shake, the banner of a bonus weekend, and a new find on the Watch.
- **For Ollie, because they need a key**: `/health/report`, `/diaries` and `scripts/verify-notifications.sh`; and
  publishing the Cycling and Prayer diaries, which are still off.
- The rehearsal's Machine, volume and snapshot stay until the drill is signed off.

## Evidence

- Rehearsal receipt, on the Mac only: `.git/ironroad-rehearsals/rel1225/state.json`. The folder also holds private
  copies of the live data, mode 0600.
- Upload receipt, on the Mac only: `MacOffload/Development/Scratch/ironroad/testflight/runs/20261225T040940Z-d8c4a055/`.
- Logs: `MacOffload/Development/Scratch/ironroad/tf-october-reports/release-1225/`.
