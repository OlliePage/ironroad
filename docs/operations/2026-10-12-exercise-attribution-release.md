# Exercise attribution release — 12 October 2026

**Server v34 is deployed and every past lifting workout is rescored under the researched muscle table.** At 11:49 BST the serving machine booted the boot-tested image built from master `9e26b651` (PR #377) and applied `v74-lifting-reattribution`. At 12:05 BST the `reattribute` operation `muscle-table-2026-10-12` rewrote 36 exercise splits across all 10 lifting workouts, replayed the history (projection run 75) and redrew the three frozen "first shown" workout copies. Total level went from 466 to 486.

## Source, authority and scope

- Ollie approved the release and the rescore of past workouts in the review document on 12 October 2026 (question 1, answer A), and kept triceps as a main muscle on overhead presses (question 2, answer A).
- Server change since v33: lifting XP is split by the authored table in `content/ironroad-content.sqlite` (437 Hevy strength templates, main 100% / supporting 33%, 148 cited sources), with Hevy's tags as a fallback counting each skill once; the `ironroad-server reattribute` command and migration `v74-lifting-reattribution`.
- Plan and implementation record: `docs/superpowers/plans/2026-10-12-tf-exercise-xp-audit.md`. Research record: `docs/research/2026-10-12-exercise-muscle-attribution/`.

## Rehearsal (`rel1012`)

- Production snapshot `vs_5PbmaMzQ1xxPUNL14o6Xj`, 10:24:31 UTC, restored to isolated machine `895325c6e47768` on volume `vol_rkgo6pjl1o3oddk4`. Attempt 1 passed: exactly `v74-lifting-reattribution` was appended and protected tables were unchanged.
- The first boot-check pull returned "not found" just after the image push (as on 11 October); the saved run resumed against the same tag and the boot check passed on `registry.fly.io/ironroad@sha256:9b8256e169362b31331b00eb2b535781841032d59741b7563300ae51c9afcb51`. Pending workout outcomes 0 before and after boot.
- A practice `reattribute --dry-run` on the fetched copy of the same snapshot, run locally with the merged code: 10 workouts, 36 splits changed, 3 copies redrawn, none held back.

## Deployment

- Pre-deploy check passed at 10:47 UTC with the snapshot 23 minutes old; that snapshot is the data rollback point (14-day retention).
- 10:49:44 UTC, run by Ollie (auto mode refuses production deploys from the agent): `fly deploy -a ironroad --image registry.fly.io/ironroad:rehearsed-9e26b65187c5 --only-machines 7811d23eb2e278 --ha=false --strategy immediate`, release **v34**.
- Post-deploy check passed on the first run: the serving machine runs the boot-checked digest and the ledger ends at `v74-lifting-reattribution`.

## Rescore

Run by Ollie with `python3 …/release-1012/reattribute.py --yes` (stdlib; the agent may not run commands on the serving machine):

| Step | UTC | Result |
|---|---|---|
| Dry run | 11:03 | 10 workouts, 48 exercises checked, 36 changed, 3 copies redrawn, none held back |
| Apply | 11:05 | identical report, `dryRun: false`, projection run 75 |
| Repeat (idempotency check) | 11:06 | refused, nothing changed: `database is locked` while the live server was writing; the apply had already committed |

| Skill | Level before | Level after |
|---|---|---|
| Triceps | 37 | 47 |
| Shoulders | 41 | 46 |
| Glutes | 41 | 46 |
| Hamstrings | 37 | 41 |
| Chest | 46 | 47 |
| Calves | 22 | 21 |
| Back | 55 | 51 |

Other skills kept their levels. Summed skill XP went from 496,943 to 564,341. Kinetics already forged, diary ticks, items and earlier notices are unchanged by design; a "Scoring was re-run" correction is recorded for the level changes.

## Rollback

- Scoring of future workouts: deploy v33's image `registry.fly.io/ironroad:rehearsed-52a75db58a7f` only after restoring data, because v74 added a table v33 does not know; prefer editing rows in the content file and releasing again.
- Data: restore `vs_5PbmaMzQ1xxPUNL14o6Xj` (runbook section 7), losing everything after 10:24 UTC. `lifting_reattribution_operation.before_json` also holds the replaced shares and display copies for a manual reversal.

## Evidence

Private evidence root: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/release-1012` (`.fleet-keep`): rehearsal logs, pre/post-deploy checks, the three `reattribute-*` reports and `reattribute.py`. Rehearsal receipt: `.git/ironroad-rehearsals/rel1012/state.json`.

## Apps

The TestFlight build carrying today's What's new lines (the exercise split and the Bent Over Row pictures) is not part of this receipt. `make update` from the release checkout stopped three times before building anything: the SSD fell below the 60 GB the upload requires while other sessions were building, a `diskutil` check timed out under that load, and the uploader refuses to start while any `xcodebuild` is running on the Mac. It retries automatically from `/Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/release-1012`. The server change needs no app update: the phone reads levels and workout splits from the server.
