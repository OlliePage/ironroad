# Energy rules v2 release — 11 October 2026

**Server v33 is deployed with Energy rules v2.** At 18:12:24 BST the serving machine booted the exact boot-tested image built from master `52a75db58a7ff0a8ac94a6f724954f30c885215d`. It applied `v73-energy-rules-v2` and recorded the switch to rules v2, effective from 17:12:24 UTC. No historical workout's Energy cost, XP or outcome changed, levels are unchanged, and diary catalogue version 2 is published with the new plain-English titles.

## Source, authority and scope

- Ollie confirmed that TestFlight build 3584, which understands rules v2, is installed on his iPhone and Watch, and authorised the deploy: "fix it and deploy once the boot test passes".
- Server changes since v32 (`d7fe611f`):
  - Energy rules v2 with migration `v73-energy-rules-v2` and `ENERGY_RULES_VERSION = "2"` in `fly.toml`;
  - the past-sessions forecast route `/forecast/past-sessions` (#372);
  - plain body-weight wording in diary progress lines (#363) and in the strength task titles;
  - the Linux x86-64 boot-crash fix (#375).
- **First attempt stopped, as designed.** Rehearsal `rel1011`, from master `f7c264ae`, passed the migration rehearsal but failed the exact-image boot check: the Linux image crashed with signal 11 while recording the v2 switch. Diagnosis showed the same image boots under rules v1, and a native macOS build boots under v2. #375 fixed an x86-64 miscompile in `RecoveryEnergyRulesSchedule.validated()`. Nothing was deployed from that attempt. Its isolated machine `8576d16f153d18` (volume `vol_4ql7lewym8jlexgr`) is stopped.
- No gate was waived.

## Rehearsal (`rel1011b`)

The rehearsal used production snapshot `vs_1G0mNKMBRAAGsZyZMPP22`, taken at 16:58:29 UTC, restored to isolated machine `8576d16f15de78` on volume `vol_4912qqdlqqnj825r`. Attempt 1 passed: exactly `v73-energy-rules-v2` was appended, integrity and foreign keys pass, and protected row counts, the XP sum and `game_event` are unchanged.

The release also had a row-by-row comparison of the copy before and after v73, covering every original column and rowid. It found these identical:

- the four rebuilt Energy tables: 11 workout debits, 11 XP outcomes, 19 snapshots and 3 checks;
- `xp_event` (133 rows, 497,605.709 XP), `xp_award`, `workout_set_xp`, `workout_log`, muscle memory, decay and `game_event`;
- the Energy AUTOINCREMENT sequences (`check=3`, `snapshot=19`, `workout_debit=11`), so the phone's debit cursor cannot see a reused number;
- the debit total (11 debits, cost 222, highest sequence 11) and the latest Energy balance, 68.

## Boot check and deployment

- **Boot check (Linux amd64, offline, `ENERGY_RULES_VERSION=2`).** Both boots logged `Energy rules … epochs=v2@… version=2`, listened, shut down cleanly and passed integrity, foreign keys, ledger and protected tables. Pending outcomes were 0 before and after. Afterwards the copy holds exactly one `recovery_energy_rules_epoch` row (v2). Every Energy and XP row is identical to the migrated copy, and no debit gained effort audit values.
  - The only change was the boot-time decay evaluator. It appended one zero-XP conditioning row and re-settled the two existing partial-day rows for the current day (11 October) for endurance and prayer. This is the documented daily reconciliation, not a historical rewrite.
- **Build.** The first registry pull returned "not found" just after Depot's push, together with `error releasing builder: deadline_exceeded`. A manifest read confirmed the tag existed, and the saved run resumed against the same tag without rebuilding.
- **Image.** Tag `registry.fly.io/ironroad:rehearsed-52a75db58a7f`, digest `sha256:ffe31918a235cdf40f94a1f5a8e0d5acdc9f7608ff77f25e978f83e434eeb43a`.
- **Before deploying.** The registry login was removed and the external-disk Colima VM stopped. A pre-deploy snapshot was taken: `vs_wnjXD1o6kPPnc0oKn8N6A`, 17:11:39 UTC, 14-day retention; this is the data rollback point. The pre-deploy check passed inside the 30-minute limit.
- **Deploy.** At 17:12:13 UTC: `fly deploy -a ironroad --image registry.fly.io/ironroad:rehearsed-52a75db58a7f --only-machines 7811d23eb2e278 --ha=false --strategy immediate`, creating release **v33**. One health-check failure was logged in the second before the listener opened.
- **Post-deploy check.** Passed on the second run: the serving machine runs the boot-tested digest, health checks pass and the other machines are unchanged. The production ledger now ends at `v73-energy-rules-v2`.

## Runtime readback

Authenticated reads ran inside the serving machine over loopback, so the keys never left Fly. Before is 17:10 UTC on v32; after is 17:13 UTC on v33.

| Check | Before | After |
|---|---|---|
| `/health` | 200 | 200 |
| `/skills`, `/sync`, `/forecast/past-sessions`, `/diaries`, `/health/report` without a key | — | 401 each |
| Skills / total level | 15 / 466 | 15 / 466 |
| Workouts list (IDs and total XP, hashed) | `cb5a058d…` | `cb5a058d…` (identical) |
| Energy debit feed: count, cost total, highest sequence, formula versions | 11, 222, 11, [1] | 11, 222, 11, [1] |
| Debit rows (sequence, workout, cost, formula, time), hashed | `b8c8e8aa…` | `b8c8e8aa…` (identical) |
| Published Energy rules epochs (debit feed) | none (v1) | `[{schemaVersion: 2, effectiveFrom: 17:12:24 UTC}]` |
| Pending Energy challenges | 0 | 0 |
| `/sync` | `energyEvidence`, nothing queued, processing or failed | same |
| `/forecast/past-sessions` (authenticated) | route absent | 200, 7 sessions |
| `/health/report` | 503: only the six pre-existing `unscoredWorkouts` | same |

The rules switch is published on `/energy/workout-debits` as `energyRulesEpochs`, the field phones read, not on `/sync`. The skills hash moved only by the boot-time decay reconciliation above; levels did not change. Every workout keeps formula v1 and its original cost; only workouts starting after the switch are priced under v2.

## Diary catalogue version 2

At 17:15 UTC, `python3 tools/content/content.py publish` (live server, `PUBLISH` typed) ran from the deployed source. The server answered "Published version 2: 36 changed … Now live: 8 diaries, 167 tasks"; no task was added or removed. Readback before and after:

- `/diaries` now reports version 2, with the same 167 task IDs. Exactly 36 titles changed, for example "Overhead press half your body weight for five reps in one set."
- Every task's completion state and every tier's completed count, task count and claimable flag are identical, so no reward could be paid again.
- No diary push, reward or claim was logged after the publish.
- `/skills` was byte-identical before and after.

## Rollback

- **New workouts only:** set `ENERGY_RULES_VERSION = "1"` in `fly.toml` and deploy this same image. The server records a v1 epoch, so later workouts use v1 rules, while workouts already scored keep the rules they had.
- **Data:** restore `vs_wnjXD1o6kPPnc0oKn8N6A` to a new volume under runbook section 7, losing everything after 17:11:39 UTC.
- **Older images are not safe after v73.** v73 rebuilt four Energy tables with wider CHECK constraints, and a pre-v2 server cannot read a v2 debit or a negative balance. Do not redeploy v32 or earlier against this volume.
- **Diary text:** publish an earlier `content/ironroad-content.sqlite` (see `docs/operations/content.md`).

## Earlier today, outside this release

At 08:09 UTC the phone sent its first Apple Health body weight: 107.2 kg, measured on 1 October. The server had been scoring against the configured 80 kg. The documented weigh-in replay rescored the eight workouts since then (projection run 71). `xp_event` fell by about 1,715 XP and Endurance went from level 22 to 21, which is why total level is 466 rather than yesterday's 467. This happened on Server v32, before this release.

## Evidence, storage and retained resources

Private evidence root: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/release-1011`, marked `.fleet-keep` for at least 90 days. It holds:

- both rehearsal states (`rel1011`, `rel1011b`) and their logs and boot logs;
- the comparison copies and `energy_compare.py`;
- the stopped first attempt's diagnosis (`STOPPED.md` and its diagnostic boots);
- the pre- and post-deploy checks, deploy output, publish log and redacted readbacks.

Both source worktrees (`release-1011` and `release-1011b`) and the rehearsal build cache are on the SSD and can be rebuilt. The registry login was removed and Colima stopped. Isolated machines `8576d16f15de78` (this release) and `8576d16f153d18` (the stopped first attempt) are stopped and kept for a week before a reviewed cleanup.
