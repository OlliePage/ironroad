# Ironroad on iPad, and one player on two devices — release of 27 December 2026

**Server v41 has been live since 11:48:06 UTC on 27 December 2026, and TestFlight build 3610 with the testing group
since 11:54:29.** [v42 and build 3611](2026-12-27-watch-by-itself-release.md) replaced them the same afternoon. Both are built from master `d3d4efa99`, the server as the rehearsed image
`registry.fly.io/ironroad:rehearsed-d3d4efa99382`. Four migrations ran. They add tables and columns, and change no XP.
**From the start of both halves to the phone it took 19 minutes 18 seconds**, inside the 20 for the first time.

## Source, authority and scope

- On 26 December 2026 Ollie asked for Ironroad to be made for the iPad, screen by screen, and then built. On the 27th
  they asked for the work to go on until it "has been achieved and deployed".
- Merged for it, in this order: [#442](https://github.com/OlliePage/ironroad/pull/442) (one player, two devices),
  [#443](https://github.com/OlliePage/ironroad/pull/443) (the iPad's pages) and
  [#444](https://github.com/OlliePage/ironroad/pull/444) (the app opens full size on an iPad).
- Already on master and first released here: [#439](https://github.com/OlliePage/ironroad/pull/439),
  [#441](https://github.com/OlliePage/ironroad/pull/441) and [#446](https://github.com/OlliePage/ironroad/pull/446)
  (signing in on the server, what each player costs to host, a server that is safe for a second player),
  [#440](https://github.com/OlliePage/ironroad/pull/440) (the first run Ollie approved) and
  [#438](https://github.com/OlliePage/ironroad/pull/438) (the iPhone tests read each page once).
- **Still switched off**: signing in, the first run, which waits for it, and the Watch's own key.
- What a player notices is in Settings → What's new, under 27 December. The design is
  [Ironroad for iPad](../superpowers/specs/2026-12-26-ipad-native-design.md), and the rules for two devices are in
  [its notes](../superpowers/specs/2026-12-26-ipad-native-notes/two-devices.md).
- `fly.toml` gained two settings, `IRONROAD_PUBLIC_URL` and `WATCH_KEYS_ENABLED = "false"`. No secret was added.

## Rehearsal (`2026-12-27`)

- Production snapshot `vs_wnjXD1o6kPPncp8DRjpl0`, 11:35:43 UTC, restored to the isolated Machine `8d96053c9d6738` on
  volume `vol_vw0eqz6qn1gjom14`. Both are kept, stopped, until the drill is signed off, as are those of `rel1225`.
- The release image, `registry.fly.io/ironroad@sha256:c0e640d4f7bf7e939f8e3f4ae5bf18230eb64b9007efc8515226c2c6b509db61`,
  appended exactly `v91-account-usage`, `v92-watch-key`, `v93-mindful-sitting` and `v94-random-event-seen`. It started
  twice on a copy of the snapshot and passed every check at the first attempt.
- Workouts (52), XP events (235) and their sum are the same before, after the new server and after the old one.
- The way back: "Going back to release v40 is PROVEN on snapshot vs_wnjXD1o6kPPncp8DRjpl0 (rehearsal 2026-12-27): its
  image starts on the upgraded copy and leaves workouts, XP and events as they were."
- **Which device keeps the Energy** (section 3 of the runbook): the copy names one device only, the owner's iPhone,
  `db5dd5e0`, last heard from at 11:55:48 UTC on 26 December. No iPad had ever sent a reading.
- `watch_key` exists on the copy and holds no row.

## Deployment

| UTC | Step |
|---|---|
| 10:39 and 11:20 | #441 and #446 merged |
| 11:33:16 to 11:34:07 | #442, #443 and #444 merged. Master is then file for file the code that was tested |
| 11:35:11 | Both halves start, from `d3d4efa99` |
| 11:35:43 | Snapshot of the live volume |
| 11:37:31 | The copy is on the Mac, and its checks have passed |
| 11:46:43 | Fly has built the release image (11 minutes 13 seconds, the longest step) |
| 11:47:14 | The boot check has passed, and the way back is proven |
| 11:47:40 | `predeploy` passes, with Docker quit and the snapshot 11 minutes old |
| 11:47:56 | `fly deploy -a ironroad --image registry.fly.io/ironroad:rehearsed-d3d4efa99382 --only-machines 7811d23eb2e278 --ha=false --strategy immediate`, run by the agent on Ollie's word: release **v41** |
| 11:48:02 | The old server shuts down cleanly |
| 11:48:06 | `Energy rules … version=3`, then `Listening`, and the health check passes |
| 11:48:30 | `predeploy` again: "Post-deploy check passed" |

The server's half took 13 minutes from the inventory to live, and the server was away for four seconds. `Package.swift`
had changed, so Fly compiled the packages again; an image that can reuse them should be quicker.

## Checks on the live server

- Without a key, `/health` answers 200, and `/skills /equipment /energy/workout-debits /energy/reading /body-mass` and
  `POST /watch/key` answer 401. `/operator/summary` answers 503, as it should while no operator key is set.
- The Machine has all 24 settings of `fly.toml` and no others.
- Asked for its list of migrations, the live server ends it with the four new ones. It applies them before it listens, so
  an answer from it means that they ran.
- The log shows no error. The first pass took off 5,793 XP for atrophy in the 8 hours 22 minutes since the nightly one.
  That is the rate of the night before, about 700 an hour: the last workout is of 12 December.

Not checked by the agent, because it needs Ollie's keys: `GET /energy/reading` between the deploy and the upload, which
the runbook asks for in this release. The copy had just one device to choose from, so it could name no other. Nor were
`/health/report`, `/diaries` and `scripts/verify-notifications.sh` run.

## Rollback

- **Superseded the same day**: from v42 the way back is v41, as [its record](2026-12-27-watch-by-itself-release.md#rollback)
  says, and one setting must change first.
- **v40 is a way back.** With Docker quit, from a checkout at `d3d4efa99382`: `fly deploy -a ironroad --image registry.fly.io/ironroad:rehearsed-f9fbe5e0b1dc --only-machines 7811d23eb2e278 --ha=false --strategy immediate`.
- **While v40 runs, do not open Ironroad for the first time on an iPad or a second iPhone.** It takes an Energy reading
  from any device, and a new one would start at 100. Before going forward again, ask which device keeps the Energy.
- **Do not go back to build 3609 or older** once another device has kept the Energy: it cannot read the file that the new
  app leaves. Ship a fixed newer build instead.

## Apps

**TestFlight build 3610 (0.1.0) has been with the testing group since 11:54:29 UTC on 27 December 2026.** It is the
first made for the iPad: the app, its widget and both notification extensions are for iPhone and iPad.

- **In the upload run**: 5,979 package tests, the 458 tests of the release scripts, all 1,270 tests inside the iPhone
  app, the four screen tests and all 259 tests inside the Watch app. None failed. One skipped itself, the phone's own
  upload, which needs a practice server.
- **Before the merges**, on this Mac: all ten tests that tap through the app on a 13-inch and on an 11-inch iPad; the 191
  that tap through it on an iPhone, of which 168 passed and 23 skipped themselves; and a comparison of 44 iPhone screens
  with the old app. #446 and the last repairs came in after them, and change no page.
- The migrations also passed on Linux with the SQLite that production runs.
- Run from the main checkout as `IRONROAD_SLOW_MAC=6 make update-after-server`.

| Stage | This run | Build 3609 |
|---|---|---|
| Checks and packages | 19 s | 52 s |
| Tests, and the archive beside them | 12 min 29 s | 28 min 34 s |
| Checks of the archive, export and its checks | 34 s | 36 s |
| Upload | 2 min 26 s | 2 min 55 s |
| Apple's processing | 3 min 27 s | 3 min 9 s |
| In all | 19 min 18 s | 36 min 9 s |

The app check took 12.5 minutes, 11.3 for the iPhone and 1.2 for the Watch, where it had taken 28.6. The app did not wait
for the server: it was ready to upload four seconds after `predeploy` had passed.

## Still to do

- **Not tried by anyone yet**: a real iPad; the Escape key, pressed on a real keyboard; a diary notification tapped while
  a page lies over the app; and the first start of this build from TestFlight.
- **The fight is drawn for the iPad and not built.** No player can reach a fight yet, on any device.
- **Two items have no picture**: the Quarryman's Ring and the Barbell Vest.
- **Decided by Ollie later that day**: standard nights come back when Apple Health has shown no real one for 36 hours
  (`en-standard-nights-return`). It is not in this release.
- **For Ollie, because they need a key**: `/health/report`, `/diaries` and `scripts/verify-notifications.sh`.
- The rehearsal's Machine, volume and snapshot stay until the drill is signed off, and so do those of `rel1225`.

## Evidence

- Rehearsal receipt, on the Mac only: `.git/ironroad-rehearsals/2026-12-27/state.json`. The folder also holds private
  copies of the live data, mode 0600.
- Upload receipt, on the Mac only: `MacOffload/Development/Scratch/ironroad/testflight/runs/20261227T113512Z-6dfed483/`.
- Logs: `MacOffload/Development/Scratch/ironroad/release-1227/`.
