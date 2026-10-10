# Calculation receipts and strength diaries release — 10 October 2026

**Server v31 is deployed.** At 16:48 BST the serving machine moved to the exact boot-tested image built from merged master `d7fe611f562c79b803a0ab47dd411327fcb62e8b`. The only new migration is `v72-workout-calculation-receipts`. Levels, workouts, pending Energy outcomes and every health signal read the same before and after, and the five new strength diary tasks are served live without a catalogue publish.

## Source, authority and scope

- Ollie authorised this production deploy on 10 October 2026 and asked for it to wait until PR #356 merged. #356 merged as `d7fe611f562c79b803a0ab47dd411327fcb62e8b`, which was `origin/master` when the rehearsal started and is the exact rehearsed and built source. Master moved on to `0eaa1955` during the boot check; the script confirmed that commit registers the same migrations, and the deployed image is still the rehearsed `d7fe611f` build.
- Server-side changes since Server v30 (`04a99322`): immutable workout calculation receipts and migration v72 (#349); strength milestones folded into ordinary diary tiers (#332); unticked diary copy (#351); settled workout presentation; muscle-memory totals (#362); routine folders (#361); and the planned-workout `XPForecastService` change (#356).
- The iPhone half of #332 had already shipped in TestFlight build 3582 before this deploy, so #332's documented order (server, publish, verify, app) was not followed. The catalogue question is answered below.
- No gate was waived. No synthetic workout, Health data or diary claim was written to production. The content catalogue was **not** published.

## Rehearsal

Rehearsal `rel1010` used production snapshot `vs_kZYeQwVj4qqZUe7kP1ZLK`, created at 15:30:19 UTC with 14-day retention. It was restored to isolated volume `vol_vp23zn5m6oz1jze4` on isolated machine `811d231b9ee768` (sleep-only, no services, no deploy metadata, from the v30 image). The copy's ledger ended at `v71-energy-checks`.

Attempt 1 passed: the production migrator appended exactly `v72-workout-calculation-receipts`; integrity and foreign keys pass; protected row counts, the XP sum (133 rows, 499,320.799 XP) and `game_event` content are unchanged. v72 creates new tables and a unique `(user_id, workout_id)` index on `workout_log`; the copy had 28 workouts and 28 distinct keys, so the index cannot collide. It writes no XP and backfills no receipts.

## Boot check and deployment

Both boots of the exact linux/amd64 image passed every check: listened, exit code 0, clean shutdown, integrity, foreign keys, ledger matching the rehearsal, protected tables unchanged. They ran offline with push, discovery, reconciliation, settlement and the Energy-check sweep disabled. Pending workout outcomes were 0 before and after boot under `energyEvidence`. After boot the copy still had zero calculation receipts and an unchanged XP sum, and the boot logs contain no error, critical or content-fallback line.

- Image tag: `registry.fly.io/ironroad:rehearsed-d7fe611f562c`.
- Digest: `sha256:3abf57048fc2ea2a6e65d5cdae372abde84eb6218b147d5ca4aebc835aff5e17`.
- Serving machine: `7811d23eb2e278`, `lhr`; canonical volume `vol_re1edo289g9k26l4`.
- Pre-deploy snapshot (rollback point): `vs_2Y2mL14JwxxYCQ1pnp0bB`, created 15:47:49 UTC, 14-day retention.
- Pre-deploy check passed at 15:48 UTC, under one minute after that snapshot: the rehearsal machine was stopped and unmanaged, no other machine carried deploy metadata, the boot check had passed and Docker was not running.
- Deploy at 15:48:27 UTC: `fly deploy -a ironroad --image registry.fly.io/ironroad:rehearsed-d7fe611f562c --only-machines 7811d23eb2e278 --ha=false --strategy immediate`, creating release **v31**. One health-check failure was logged during the three seconds before the listener opened; the listener started at 15:48:40 UTC.
- Post-deploy check passed at 15:49:33 UTC on the second run: the serving machine runs the boot-tested digest, health checks pass, release v31 carries the image and all other machines kept their images and stopped state. Because the server applies every registered migration before listening, the production ledger now ends at `v72-workout-calculation-receipts`.
- The registry login was removed with `docker logout registry.fly.io` and the external-disk Colima VM was stopped before the snapshot and deploy.

## Runtime readback

Authenticated reads ran inside the serving machine over its loopback, so the read and write keys never left Fly; only redacted summaries were kept.

| Check | Before (15:47 UTC, v30) | After (15:49 UTC, v31) |
|---|---|---|
| `/health` | 200 | 200 |
| `/skills`, `/equipment`, Energy debits, `/sync`, `/health/report`, `/diaries` without a key | — | 401 each |
| Skills / total level | 15 / 467 | 15 / 467 |
| `/workouts` marker | 25, latest `b18ab0d4…` | 25, latest `b18ab0d4…`, same XP |
| Pending Energy challenges | 0 | 0 |
| `/sync` | configured, `energyEvidence`, nothing queued, processing or failed | same |
| `/health/report` | 503: `unscoredWorkouts` critical at 6, all else OK | 503: `unscoredWorkouts` critical at 6, all else OK |
| `deadLetterPushes` | OK, 0 | OK, 0 |
| `overdueEnergy`, `energySnapshotStale`, `energyProvisionalScores` | OK | OK |
| `/diaries` catalogue version | 0 (built-in), no `standard-*` tasks | 0 (built-in), all five `standard-*` tasks |
| `/strength-standards` for older clients | — | 200 |
| Malformed write-key body | — | 400 |

The six unscored workouts are the same pre-existing ones recorded at Server v30. The one dead-letter push recorded at v30 had already aged out of the signal's window before this deploy: the 15:24 and 15:47 baselines both read 0, so the deploy did not change it. Serving configuration still reads `WORKOUT_XP_FINALIZATION_POLICY=energyEvidence`, with diaries, diary push, push and XP forecast nudges enabled as before.

## Strength diaries and the content catalogue

Production has never published a content catalogue: the snapshot's `content_version` table is empty, and `/diaries` reports catalogue version 0. The server therefore serves `BuiltInContent`, which in this image contains the five new tasks. Live `/diaries` now lists `barbell.medium.standard-bench-100pc`, `barbell.medium.standard-squat-150pc`, `barbell.hard.standard-deadlift-200pc`, `barbell.elite.standard-overhead-100pc` and `calisthenics.hard.standard-pull-ups-10`. None is yet met by history: the best readings are 0.94, 1.22, 1.35 and 0.52 of the body-mass targets and 0 of 10 pull-ups. So no new task completions, notices or tier pushes followed. None of the four tiers that gained a task was previously complete, so no claimable reward was withdrawn. Build 3582, which removed the standalone standards section, now has a consistent server: the five milestones appear as ordinary diary tasks, and the standards route still answers older builds.

Publishing is therefore not needed for build 3582 to work. Publishing (`python3 tools/content/content.py publish`, choosing the live server and typing `PUBLISH`) would check `content/ironroad-content.sqlite`, export it and `POST /content`, inserting `content_version` 1. That pins the catalogue so later deploys no longer change diary content until the next publish. It would not re-pay claims or re-send tier pushes. Live publishing is also not possible at present: Fly has no `CONTENT_PUBLISH_API_KEY`, so the route returns 503 until that secret is created and deployed, which is a credential change for Ollie to decide.

## Rollback

The smallest levers in runbook section 7 (`immediateNeutral` for new scores; `ENERGY_CHECKS_ENABLED=false`) are unchanged by this release. For a code rollback, the v30 image `registry.fly.io/ironroad:rehearsed-04a993221846` (digest `sha256:d35a6518…8694`) is the target. v72 adds only new tables and an index that v30 never reads, and GRDB does not refuse unknown applied migrations, so v30 should open the v72 database. That has not been boot-tested. One known caveat: the v72 index changed SQLite's implicit row order for a forecast scan, which #349 repaired in code with explicit chronology. v30 lacks that repair, so its XP forecast could order workouts differently on a v72 database. Stored XP would not change. Redeploy it with the same `--only-machines 7811d23eb2e278 --ha=false --strategy immediate` form, then run the post-deploy check. If the data itself must go back, restore `vs_2Y2mL14JwxxYCQ1pnp0bB` to a new volume under runbook section 7. That loses everything recorded after 15:47:49 UTC.

## Evidence, storage and retained resources

Private evidence root: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/release-1010` (16 MB), linked from the shared Git directory as `ironroad-rehearsals/rel1010`. It holds the rehearsal state and logs, the downloaded snapshot and copies (mode 0600), boot logs, pre/post checks, deploy output and redacted readbacks. A `.fleet-keep` marker holds it from automatic teardown so it survives the 90-day retention; review it on or after 8 January 2027. The previous release's `en1006on` folder was already gone when this run started, so its private evidence no longer exists despite that receipt's retention statement.

The rehearsal build cache is `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/snapshot-rehearsal/rel1010` (3.5 GB, rebuildable). The source worktree is `/Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/release-1010` (1.1 GB, detached at `d7fe611f`). Colima's disk is on the SSD through `~/.colima/_lima/_disks`. The script's internal-disk warning comes from the socket folder, not the disk. No material internal storage was used.

Isolated machine `811d231b9ee768` is stopped, with volume `vol_vp23zn5m6oz1jze4`. Both are kept for the reviewed cleanup alongside the earlier rehearsal machines; nothing was destroyed. No monitoring automation was created.

## Addendum: content publishing enabled and catalogue published (Server v32)

Ollie then approved creating the content publishing credential and publishing the diary catalogue. A new random 64-character `CONTENT_PUBLISH_API_KEY` is stored outside any repository at `~/.config/ironroad/content-publish-api-key` (mode 0600). The publish tool reads it from the environment, for example `CONTENT_PUBLISH_API_KEY="$(cat ~/.config/ironroad/content-publish-api-key)" python3 tools/content/content.py publish`. Copy it into the password manager as "Ironroad CONTENT_PUBLISH_API_KEY". The key was staged with `fly secrets import --stage` through stdin; Fly digest `5e17d220d6aa6054`.

- Safety snapshot `vs_YnvZoeYVgjjnc2Rqv51Z`, 17:53:59 UTC. No migration was involved.
- 17:54:32 UTC: the same boot-tested image (`rehearsed-d7fe611f562c`, digest `sha256:3abf5704…5e17`) was redeployed to serving machine `7811d23eb2e278` only, with `--only-machines … --ha=false --strategy immediate`, applying the staged secret as release **v32**. The post-deploy check passed on its first run: same digest, health checks passing, other machines untouched. The secret now shows as deployed.
- `/content` without a key returns 401; an authenticated malformed body returns 400 `invalid_request`, so publishing is switched on and no longer refused with 503.
- 17:56 UTC: `python3 tools/content/content.py publish` (live, `PUBLISH` typed) ran from the deployed `d7fe611f` source, whose content file matches master. It checked 8 diaries, 167 tasks, 37 movements and 39 rewards, and the server answered "Published version 1: no changes from what was already live (8 diaries, 167 tasks)". The QA-rig test publish was skipped because the content was identical to what was already live.
- After the publish, `/diaries` reports catalogue version 1 with the same five `standard-*` task IDs. Every diary tier's completed count, task count and claimable flag is identical to before, and no tier is claimable, so nothing could be paid twice. No diary push was logged. Skills (15, total level 467), the latest workout, 0 pending challenges, `/sync` and all health signals (still only the six pre-existing unscored workouts) are unchanged.

From now on, deploying a build no longer changes diary content; only a publish does. To undo, publish an earlier `content/ironroad-content.sqlite` as `docs/operations/content.md` describes.
