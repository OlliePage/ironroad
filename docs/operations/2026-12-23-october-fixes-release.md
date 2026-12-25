# October fixes release — 23 December 2026

**Server v38 went live at 07:53:40 UTC on 23 December 2026**, and
[v39](2026-12-23-outfits-release.md) replaced it at 23:25:09 UTC the same day. It ran from the rehearsed image
`registry.fly.io/ironroad:rehearsed-36d638b01408`, built from master `36d638b0`
([#429](https://github.com/OlliePage/ironroad/pull/429)). Six migrations ran. On a copy of the same data they move no
level and add four unopened loot boxes, which past runs, rides and swims had won.

## Source, authority and scope

- Ollie asked for the merge, the server deploy and the TestFlight upload on 23 December 2026, each once its checks had passed. The question they said yes to spelled out that loot won by past runs, rides and swims appears as unopened chests, and that deleted activities lose their XP. Later that morning they let the merge and the deploy go ahead before the tap-through tests had finished, and kept the upload waiting for them. At 13:38 UTC they changed that: the build goes up after the short check and the tests for the two fixes those tests had brought, and the other tap-through tests run afterwards.
- What changed, and why, is in the [joint-release page](2026-12-22-joint-release.md). The tests are in the [evidence page](../qa/2026-12-22-october-testflight-reports.md).
- Server v37 was built from `10e661b5`. Everything on master since then goes out with this one, including five commits of October that were waiting for a deploy: `87470f32`, `810e5ba7`, `815b229d`, `b42f5bec` and `48dc7f8b`.
- Migrations: `v80-push-disabled-reason`, `v81-fight-submission-result`, `v82-comeback-source`, `v83-worn-gear-record`, `v84-drop-table-version-and-drinking`, `v87-activity-chests`. There is no v85 or v86 in this release.
- Switches left off in v38: `IRONROAD_COMEBACK_BONUS`, `IRONROAD_ITEM_MIXING` and `IRONROAD_BONUS_WEEKENDS`. v39 switched all three on. The heartbeat (`HEALTH_HEARTBEAT_URL`) is not set. Scoring version 7 stayed current until v39.

## Rehearsal (`rel1223`)

- Production snapshot `vs_KDkZyolGnXXDtyjX3NVVA`, 07:10:23 UTC, restored to the isolated Machine `8206edf7d7d918` on volume `vol_4m5n836ywyz1opgr`. Both are kept, stopped, until the drill is signed off.
- This was the first rehearsal in which the release image did the migrating itself, on a copy, in Docker on this Mac, instead of a Swift build on the Mac. It passed: exactly the six migrations above were appended, and integrity, foreign keys and the protected tables were fine.
- Boot check of `registry.fly.io/ironroad@sha256:f6467ee55d03818201311fe7921cf862b275ee5307f65e7d554330ddd7e85e54` (tag `rehearsed-36d638b01408`): both starts passed, with no workout outcome pending before or after.
- The way back, tried for the first time: "Going back to release v37 is PROVEN on snapshot vs_KDkZyolGnXXDtyjX3NVVA (rehearsal rel1223): its image starts on the upgraded copy and leaves workouts, XP and events as they were."
- `account-export` and `account-erase --dry-run` both ran cleanly on another copy of the upgraded data.
- A settlement pass, brought forward to one minute on its own copy, found nothing to take back.

Counted on the copies, before and after:

| | Before | After |
|---|---|---|
| Unopened loot boxes | 8 | 12 |
| of these, won by runs, rides or swims | 0 | 4 (one lesser lamp, two standard, one greater) |
| XP still held by deleted activities | none | none |
| Total level | 578 | 578 |
| Earlier days' atrophy (317 rows) | | unchanged, row for row |

**Do not read a change of level off the boot check's own copy.** The rehearsal starts its servers with a stand-in body weight, and atrophy is worked out again from the workouts whenever a server runs. On that copy core and hamstrings each lost a level. The old server does the same on the same copy, and with the noted body weight the new one gives the figures above.

What went wrong on the way:

- The download failed six times with "tunnel unavailable: … probing … timed out". Fly's shared background helper on this Mac had a dead tunnel. `FLY_AGENT_ISOLATED=1` in front of the same line gives the command a helper of its own, and the run then went through.
- The Docker step was tried on the live image before the rehearsal needed it, and stopped at once: Docker 29 on an Apple Silicon Mac names no platform for an Intel image unless it is asked for that one. `scripts/snapshot_rehearsal.py` now asks (`3c2dc212`).

## Deployment

| UTC | Step |
|---|---|
| 07:47:03 | Fresh snapshot `vs_1G0mNKMBRAAGsZZDD0j4Q` of the live volume, 14 days' retention |
| 07:52 | The last full run of the package tests ended: 5,032 passed at `514d52a8`, which has the merged code |
| 07:53:12 | `predeploy` passed, with the snapshot 6 minutes old |
| 07:53:30 | `fly deploy -a ironroad --image registry.fly.io/ironroad:rehearsed-36d638b01408 --only-machines 7811d23eb2e278 --ha=false --strategy immediate`, run by the agent on Ollie's word: release **v38** |
| 07:53:36 | The old server shut down cleanly |
| 07:53:40 | `Energy rules … version=3`, then `Listening`: every migration had run, `v83-worn-gear-record` included |
| 07:53:41 | The health check passes |
| 07:54 | `predeploy` again: "Post-deploy check passed", with the ledger ending in `v87-activity-chests` |

From the inventory to live took 44 minutes, over the 20 the script now allows. Fourteen went on building the image,
about one on the dead tunnel, and most of the rest on waiting for that last test run, on a Mac whose fan had stopped
and which ran at under a fifth of its speed.

## Checks on the live server

- Without a key, `/health /skills /equipment /energy/workout-debits /health/report` and the new push route answer
  200, 401, 401, 401, 401 and 401. The push route answered 404 before.
- The first atrophy pass took off 357 XP for the four hours since the old server's last one. The control on the
  copy, where no level moves, gives the same rate. The log itself does not print levels.
- The first reconciliation pass ended without a Hevy error (`recorded=0`).
- Nothing in the log says `Cannot start`, `Cannot open the database` or `Cannot record the Energy rules version`.

Not checked by the agent, because it needs Ollie's keys: `/health/report`, which should answer 200 with "Leaves
out 6 from before the Hevy connection", and `scripts/verify-notifications.sh`.

## Rollback

**This was the way back while v38 was live. Do not use it now.** Once v39 has scored a workout, no server from
before v39 may run on the live data. What can be done today is in the [latest record](2026-12-25-small-faults-release.md) and in section 7
of the [runbook](production-runbook.md).

- Going back needs no restore. With Docker quit, from a checkout at `36d638b01408`: `fly deploy -a ironroad --image registry.fly.io/ironroad:deployment-01M501RRQD3J8JXEH0VN4H302R --only-machines 7811d23eb2e278 --ha=false --strategy immediate`. The old server ignores the new tables and columns.
- Data, only if something had damaged it: restore `vs_1G0mNKMBRAAGsZZDD0j4Q` (07:47:03 UTC) (runbook section 7), which loses everything recorded after it.
- The new phone build, 3607, sends two things that server v37 refuses. Now that it is out, a rollback of the server also needs the phone put back on the build before.

## Evidence

- Rehearsal receipt, on the Mac only: `.git/ironroad-rehearsals/rel1223/state.json`. The folder also holds private copies of the live data, mode 0600.
- Logs of the rehearsal and of the live server before and after: `MacOffload/Development/Scratch/ironroad/tf-october-reports/release/logs/`.

## Apps

**TestFlight build 3607 (0.1.0) has been with the testing group since 17:27 UTC on 23 December 2026.** It is
built from master `a44e2e9a`: the release above, the lamp and button fixes of
[#431](https://github.com/OlliePage/ironroad/pull/431), merged at 16:25 UTC, and one commit that only moves the roadmap.

- **Before the upload**, at `0fdf4dbe`, whose app code is the build's: every test inside the iPhone app (1,094 of
  1,096; one needs a practice server, and one reads the source files and was checked by hand) and inside the
  Watch app (238), 20 tap tests for the lamp and the buttons, four screen tests, and the 5,035 package tests on
  Linux. The upload then ran the package tests once more, on this Mac, where there are 5,039. All passed.
- **After it**, as Ollie decided: the rest of the 168 tests that tap through the iPhone app. 155 passed, three of them
  on a second run of their own, and 13 skipped themselves because they need a practice server or a switch.
- Then five checks that need a practice server or a helper on the Mac, and one inside the app: a workout sent, a
  workout removed, the notifications, a lost fight, a new best and the phone's own uploads. The uploads passed as they
  were. Each of the other five first stopped on something the app had changed in September or October, because nothing
  had run them since. Corrected, the notifications, a workout removed and a new best passed on the app as released.
  A workout sent passed on the app of the next build. The lost fight stopped twice more, both times on the test's own
  set-up, and passed on 25 December, corrected once more, on the app of
  [that day's release](2026-12-25-small-faults-release.md#afterwards-on-the-same-code). The other corrected tests came
  with that release.
- Run from the main checkout as `IRONROAD_SLOW_MAC=12 make update`. The setting lengthens the time limits for a
  slow Mac and leaves out no check. This run would have kept within the usual limits.

| Stage | This run | Build 3557, 1 October, at full speed |
|---|---|---|
| Checks and packages | 2 min 44 s | 54 s |
| Package tests, and the archive beside them | 45 min 31 s | 15 min 58 s |
| Checks of the archive, export and its checks | 2 min 24 s | 21 s |
| Upload | 6 min 1 s | |
| Apple's processing | 3 min 11 s | |
| In all | 59 min 52 s | 24 min 29 s |

- Signing: this Mac's keychain holds no Apple Distribution certificate, and none was needed. The App Store key
  signed in Apple's cloud. [testflight.md](testflight.md) said that it could not, and no longer does.
- Privacy, read off the archive that was uploaded: what the iPhone app, the Watch app, the Watch face and the
  notification service declare is what the [audit](../product/2026-12-22-privacy-audit.md) lists. Two extensions
  lacked a file they needed, the skills widget and the level-up notification's own page. TestFlight takes such a
  build, and took them in October. Build 3608, later the same day, has both files.
- After a successful upload the script tidies up. It removed the rebuildable output of builds 3556, 3557 and this
  one (17.3 GiB). Archives, receipts and logs stay.
- The script's own notice to the iPhone was not sent: this Mac has no push setup for it
  ([app-updates.md](app-updates.md)).
- Receipt, on the Mac only: `MacOffload/Development/Scratch/ironroad/testflight/runs/20261223T162729Z-e9f6eee3/`.
