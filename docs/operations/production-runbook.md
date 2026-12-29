# Ironroad production runbook

This runbook is for the current **single-user** deployment: Fly app
`ironroad`, one always-on Machine in `lhr`, one encrypted volume mounted at
`/data`, and SQLite at `/data/ironroad.sqlite`. It does not describe a
multi-machine SQLite topology. Do not add a second serving Machine while this
file is canonical.

The current image starts the HTTP listener only after GRDB has opened the file,
applied migrations, and recovered interrupted ingest claims. Migrations run in
the application process; there is no Fly release command because release
Machines do not mount the production volume.

The original notification release added `v10-workout-outcomes-and-push`; the
workout slice extends it through the current registered migrations, including
v36 per-skill deliveries. Its mandatory deployment delta is
`docs/operations/push-notifications.md`: the server now requires a distinct
`NOTIFICATION_WRITE_API_KEY` even with push disabled. Push has been on since
9 September 2026, so leave `PUSH_ENABLED` as `game/deploy/fly.toml` has it: `false` stops
every notification. Read both runbooks before operating this tree.

Commands are labelled as follows:

- **READ-ONLY** inspects local or Fly state.
- **LOCAL COPY** changes only an explicitly named disposable copy.
- **PRODUCTION MUTATION** changes Fly, Hevy, a client credential, or canonical
  data. It requires an authorised maintenance window and resolved literal IDs.

Never paste secret values into this document, a ticket, a terminal command
argument, a screenshot, or a log. `fly secrets list` displays names and digests
and is safe to retain; `env`, `printenv`, shell tracing and raw HTTP headers are
not.

## 0. What is running, and where past releases are recorded

This page does not name the live release, because that goes stale. Fly is the
only authority (**READ-ONLY**):

```sh
fly releases -a ironroad --image
fly status -a ironroad
fly machine list -a ironroad
```

The first gives each release number with its image. An image tagged
`rehearsed-<commit>` was built from that commit by the rehearsal's boot check;
one tagged `deployment-…` was built by `fly deploy --config game/deploy/fly.toml` itself. The other two show
the serving Machine and every other Machine, stopped rehearsals included. The
settings are `[env]` in `game/deploy/fly.toml` at the deployed commit, unless a Fly secret
of the same name overrides one (`fly secrets list -a ironroad` shows the names).
Section 3 shows how to ask an image for its migrations.

Up to October 2026 the serving Machine was `7811d23eb2e278` in `lhr`, on the
canonical volume `vol_re1edo289g9k26l4` (`ironroad_data`, encrypted, 1 GB,
mounted at `/data`). If Fly shows a different one, find out why before changing
anything.

Past releases are recorded in three places:

- a dated page in this folder, `<date>-<what>-release.md`, with the image, the
  snapshot, what was checked and how to go back. Not every release has one:
  v35 to v37, for example, are only evidence lines on their roadmap cards
  (search `docs/roadmap/tech-tree.json` for `release v37`);
- the rehearsal's own receipt, on the Mac that ran it.
  `python3 tools/scripts/snapshot_rehearsal.py report --label <label>` prints it from
  `.git/ironroad-rehearsals/<label>/state.json`;
- `app/sources/Shared/releases.json`, where a day with a server release can carry the
  label players see, such as `Version 60` (`Server v37` in releases before it).

The 3 September cutover began with an empty database. That old R&D decision is
not permission to reset today's data. The server it replaced was permanently
removed on 13 September 2026 and cannot serve as a rollback; see the
[retirement receipt](2026-09-13-legacy-deployment-retirement.md).

### Proven setup and remaining checks

- The physical iPhone and Watch are installed and configured. Normal iPhone
  setup transfers URL/read/notification-write access to Watch. Real workout
  recovery and accepted notifications on both devices were proved on September 9;
  see [that release](2026-09-09-workout-slice-release.md) and
  [the real-workout proof](2026-09-09-real-workout-push-proof.md). Later device
  versions are recorded in their own release documents.
- Keep the existing scoped credentials. `NOTIFICATION_WRITE_API_KEY` has been
  deployed since before the physical rollout; verify required names during the
  next deploy's preflight. A rename does not require credential rotation,
  re-pairing or another setup-code entry.
- Ollie previously reported the saved Hevy callback as
  `https://ironroad.fly.dev/webhooks/hevy`. Its Authorization must equal the
  complete deployed `HEVY_WEBHOOK_SECRET`, including its existing `Bearer `
  prefix. The local development `.env` token is not the production authority.
  The September 9 fresh workout was discovered periodically, so it did not prove
  Hevy-origin webhook delivery. Re-read the saved callback and complete section 6
  before claiming that delivery path is proved; no public subscription API is
  available.
- Phone-away Watch use and detailed physical interaction remain separate
  acceptance checks. Keep delivery enabled unless a concrete incident calls for
  the notification runbook's rollback. Do not repeat the superseded initial
  rollout instruction to disable push.

### Historical defects exposed by the September 3 deploy

Both were invisible locally and fatal in the container. Recorded because the
test suite cannot catch either class.

- The game/deploy/Dockerfile copied `game/tests/` after `swift build`. SwiftPM validates every
  declared target's source directory while loading the manifest, even for
  `--product`, so the build failed. Tests are now copied first.
- Migration v7 used `ALTER TABLE ADD COLUMN … CHECK`, which macOS SQLite 3.51
  accepts and the jammy container's older SQLite rejects with a bare "SQL logic
  error". All tests passed while the server crash-looped. The `CHECK` is gone;
  both values are validated in Swift.

Keep these failures as historical context; current completion belongs in the
release record.

## Recovery objectives and invariants

This personal service has no replica. Until measured otherwise, use these
operating targets:

- RPO: the most recent verified Fly snapshot or encrypted off-platform backup.
- RTO: 60 minutes for a schema-compatible forward code recovery; four hours
  for tested volume restoration. A pre-Energy image is not a valid code-only
  rollback once the canonical database has reached v8 or accepted an
  Energy-era score.
- One writer, one serving Machine, one mounted canonical volume.
- Never repair XP, scoring traces or world rewards with manual SQL. The named
  projection writer may recompute scoring materializations from verified
  historical inputs; terminal receipts and played world state remain preserved.
- A missing Energy attestation becomes the server's neutral `1.00x` timeout. An
  operator never invents a balance or submits a fabricated claim.
- Hevy retry/idempotency and the ingest ledger, not manual SQL, recover normal
  delivery failures.

If those RPO/RTO values are unacceptable, the next development task is an
automated, encrypted off-platform backup and restore test—not a second Machine
sharing SQLite.

## Workout-only source recovery

The workout slice uses `WORKOUT_XP_FINALIZATION_POLICY=immediateNeutral` for
immediate levels from new workouts, and `IRONROAD_IMPORT_INTERVAL_SECONDS=300`
for source discovery when a webhook is missed. The policy remains evidence-based
unless selected explicitly. Discovery accepts zero to disable periodic checks,
or 30–86,400 seconds; invalid values refuse boot. Hevy credentials stay on the
server and the phone continues to use its existing scoped app credentials.

Migration `v35-workout-import-recovery` adds per-user discovery state and queue;
S1 repair owns v34 and S2 retains v25. Follow the same snapshot, copied-database
migration and reviewed-image gates below before applying any future update.
Release v7 selects the policy and interval above; that configuration alone does
not establish successful source contact or import. Record actual `/sync` and
workout/Stats readback separately.

First import-enabled boot persists one connection time. Bootstrap imports at
most one workout from the fourteen days up to that boundary, chosen by actual
end time then ID. Two matching completed observed scans and a fresh candidate
read are required before committing the choice. The source API offers no atomic
snapshot under arbitrary concurrent changes. An empty stable history completes
without a selection. Restart or credential repair cannot select another older
workout. Ongoing recovery covers workouts ending at or after the connection;
new deliberately backdated pre-connection workouts are outside that policy.
Edits to already scored workouts use the scoring revision path.

Discovery persists up to twenty pages of ten workouts per pass, resumes deeper
pages after interruption, and checks page one during a deep scan when its page
budget permits. Every completed scan starts again from page one. Delayed source
visibility and shifted pages therefore remain recoverable. At most four source
jobs are handed to the shared ingest boundary while capacity is available.
Webhooks, source discovery and retries share the same durable workout claim.
Only startup recovery may reclaim an old in-flight job; a slow live request
keeps its claim. Neither a queued ID nor a successful handoff proves an award.

**READ-ONLY:** the `sync` part of `GET /operator/summary`, which section 5 reads
with `OPERATOR_API_KEY`, reports these distinct facts. They are the ones a phone
gets from `GET /sync`:

- `configured`: whether periodic source discovery is running in this composition.
- `connectedAt`, `bootstrapCompletedAt`, `bootstrapWorkoutID`: the durable
  initial connection and one bootstrap result.
- `lastSourceContactAt`: most recent validated source page.
- `lastCompletedSourceCheckAt`: most recent exhausted source scan.
- `lastSuccessfulImportAt`: most recent completed ingest, including webhooks.
- `queuedCount`, `processingCount`, `failedCount`: owned IDs at each stage,
  counted once; failed ingest remains with ordinary failed-workout retry.
- `scanPending`, `failureCode`: remaining scan work and a generic failure code;
  raw Hevy bodies and private exception text are never returned.

The phone's “Last updated” time describes its successful server read; it is
separate from these source times. A source outage preserves the cursor and queue
and still permits already discovered IDs to reach ingest. A malformed source
page does not complete an empty history. Persistent failure with a healthy
`/health` is visible through `/sync`; inspect private server logs and credential
configuration before attempting any replay. Never repair canonical XP with SQL.

## Dated mass and explicit scoring maintenance

`GET /body-mass` uses the raw read key. `POST /body-mass` uses the raw app-write
key and a stable `mass-<lowercase UUID>` reading ID. A new reading and its entire
affected scoring suffix commit together. Repeating the identical body returns
the original projection run ID; changing a body under the same ID returns 409.
Retain the complete body through an unknown response before retrying.
Request and response dates use `APIJSONCoding` RFC3339 milliseconds. This is
distinct from `/sync`'s existing numeric-date JSON contract.

The scoring average includes readings in the preceding seven days, excluding
the lower boundary and including the scoring instant. If that window is empty,
the most recent earlier reading remains the fallback. With no earlier reading,
the owner gets the configured mass, and any other player their first reading.
Future readings do not become current early. The read's `asOf` describes server
time and differs from the last measured date. Historical readings can affect all later workouts through bests and level
multipliers; replay is not capped at seven days.

**PRODUCTION MUTATION:** a named rescore requires the maintenance window and
snapshot/rehearsal gates below. Use the reviewed binary against the intended
database with the existing production configuration:

```sh
ironroad-server rescore --to 2 --operation approved-s2-release
```

Replace the example operation name with the maintenance record's stable name.
All arguments are validated before configuration/database/client access; malformed
commands exit 64. The explicit mode opens the configured store graph, calls the
projection writer and prints a JSON audit receipt, then exits before ingest
recovery, outbound Hevy clients, APNs workers or an HTTP listener start. An
identical name and target returns the original receipt. Reusing the name for a
different target is refused. The name allows 1–128 ASCII letters, digits, `.`,
`_` and `-`. No rescore occurs during normal startup or merely by applying a
migration. Missing historical adaptation data refuses the operation; do not
repair that refusal by inventing present-day inputs or directly editing XP.

### Reattribute lifting XP

**PRODUCTION MUTATION.** The owner ruled on 12 October 2026 that lifting XP
is split across muscle skills by a new per-exercise table and that every past
workout is rescored under it. The split lives only in
`workout_exercise_attribution`; `reattribute` recomputes it for every
non-deleted scored exercise from the cached Hevy template (`exercise_template`),
replays the whole history, and redraws the frozen "first shown" copy of each
changed workout so its pages show the corrected split rather than a
"Progression adjustment" line. It does not change scoring versions; never use
`rescore --to` for this.

1. Take the section 2 snapshot, then rehearse on a private copy of it (never
   the live file) with the release binary and production configuration:

   ```sh
   DATABASE_PATH=/data/reattribute.rehearsal.sqlite ironroad-server reattribute --operation muscle-table-2026-10 --dry-run
   ```

   A dry run builds the full report and rolls everything back. Exit 65 means
   it refused: stderr lists every one of Hevy's own exercises whose new split is
   empty. Nothing was written; the fault is in the table. A player's custom
   exercise with no new split never refuses the run, and one made in Ironroad
   (`own-`) always keeps the split its workouts were paid with. Nor does an
   exercise the cache no longer has: it keeps its old split and is listed in
   `templatesMissing`. If that list is not empty, refresh the cache and rehearse
   again before applying; an empty cache lists every exercise there.
2. Read the report (JSON on stdout): `skills` gives each skill's XP and level
   before and after; `workouts` lists every exercise's old and new shares;
   `rebasedWorkouts` lists redrawn display copies with their per-skill totals
   and Journey base before and after; `notRebased` names any workout an Energy
   check adjusted, which keeps its check record and shows an ordinary
   adjustment line instead; `customsToReadAgain` names each custom exercise that
   kept its old split because its player has since changed it in Hevy to
   something with none. It stays so until its workout is read from Hevy again,
   which any edit to the workout in Hevy brings about (a note is enough). Level
   drops produce a "Scoring was re-run" correction (pushed only when
   `PUSH_ENABLED` is on).
3. Apply in the maintenance window with the same name and no `--dry-run`.
   Repeating the name returns the stored report without changing anything.
   `lifting_reattribution_operation` keeps the report and a `before_json`
   holding the replaced shares and display-copy rows for a manual reversal.
4. Verify: `/skills` matches the report's `xpAfter` and levels, a rebased
   workout's page shows the new per-set split, and the skill ledger shows no
   new "Progression adjustment" line for those workouts. Immutable workout
   receipts (`workout_calculation_*`, `game_event_skill_award`) keep the
   original split by design.

### Re-price workouts after Energy rules v2 was withdrawn

**PRODUCTION MUTATION.** The owner ruled on 14 October 2026 that rules v2's
effort-based workout cost is withdrawn (split routines were punished).
`energy-reprice` writes one cost revision per v2-priced debit at the v1
duration cost (`recovery_energy_debit_revision`; the debit feed itself never
changes), then rechecks the pre-workout Energy of every Energy-scored workout
that started before the run and after a re-priced debit, since only those can
hold a withdrawn price. It replays from the last phone reading free of the old
prices, because a reading taken after a v2 debit already holds its cost
clamped at the floor. A correction is applied only when the new tier pays a
higher multiplier (source `rulesRevision`: XP replays, the Energy history
records it, levels never drop, a phone confirmation is kept). A lower figure is
never applied: it is listed as "left as scored (would lower)", because the
server's replay cannot see measured sleep or what the phone confirmed. Each
account is one transaction.

Run these steps in this order, all within 14 days of the re-priced workouts:
phone readings older than 14 days are pruned unless an outcome or check names
them, and the replay needs the reading before the first re-priced workout.

1. Deploy the server with `ENERGY_RULES_VERSION = "3"` in `game/deploy/fly.toml` and
   confirm the boot log's `Energy rules` line says version 3. `energy-reprice` refuses to run
   (exit 65, nothing changed) while any earlier version is the latest in the
   rules schedule, because new workouts would keep the withdrawn price.
2. Rehearse with `--dry-run`, first on a private copy of the section 2
   snapshot and then on production:

   ```sh
   DATABASE_PATH=/data/reprice.rehearsal.sqlite ironroad-server energy-reprice --operation rules-v2-withdrawn --dry-run
   ```

   It prints one line per workout (cost, pre-workout balance, tier,
   multiplier and XP before and after, and what it would do) and rolls
   everything back.
3. Apply with the same command without `--dry-run`. A second run writes
   nothing and corrects nothing.
4. Verify: `GET /energy/workout-cost-revisions` lists the revisions, and the
   rescored workout's page shows the new multiplier and an Energy check line.

The phone build that reads cost revisions should be installed first. A phone
without it never sends the new reading fields (`costRevisionCursor`, sleep
source, time zone), so the server cannot tell that its readings are free of
the old prices: every estimate for that account falls back to the last clean
reading, from before the first re-priced workout, and rolls forward from
there with passive recovery only. Scores stay correct but lean low until the
new build uploads a reading. The new build also sends those fields only after
`/energy/workout-cost-revisions` has answered, so it is safe to install before
this server deploy.

## Operator item grants (developer testing)

### Read-only exercise artwork coverage

After a server containing the coverage command is deployed, an authorised
operator can run `python3 tools/scripts/list_exercises_without_art.py` from the
repository root. This wrapper prints the SSH command and its output/errors,
runs the server as its service user, and passes through failure status. It
does not deploy, grant items or change the database. No production invocation
has been performed as part of this tooling change.

The underlying `ironroad-server list-exercises-without-art` reads the existing
`DATABASE_PATH` file with a read-only SQLite connection, without migrations or
changing its journal mode. It needs neither Hevy/APNs secrets nor the HTTP
listener. Missing files or incompatible schemas fail with exit 74; an older
binary rejects the unknown command with exit 64. Neither failure means the
coverage is complete.

The report aggregates all accounts without printing account IDs. It counts
exercise occurrences, not sets: repeated exercises in one workout count
separately, while a live/imported duplicate of the same account, workout and
exercise index counts once using live metadata. Rows group by template ID
with an alphabetically first stored title, most-used first and stable ties.
Null IDs have a separate section, grouped by title. Stored control characters
are escaped for TSV/terminal output. Deliberate owner exclusions are omitted;
held or unapproved artwork is still missing. Save any future authorised
production result in the owning coverage review folder before commissioning
the next reviewed art batch. This tooling alone does not clear the artwork,
native capture or TestFlight gates.

### Granting test items

**PRODUCTION MUTATION**, for testing only (lamps, caskets, stacking, newly
drawn item art). Run `python3 tools/scripts/grant_item.py` from the repository
root. It asks for every value, prints each `fly ssh console` command before it
runs, and asks for a typed `yes` before a grant. It runs the server binary as
the server's own user (`setpriv --reuid=10001 ...`) so nothing on the volume
becomes root-owned. Underneath:

```sh
ironroad-server list-users                      # READ-ONLY
ironroad-server account-list                    # READ-ONLY, says more about each player
ironroad-server list-items [filter]             # READ-ONLY, no database
ironroad-server grant-item --user <id> --item <item-id> --quantity <1-1000> --operation <name>
```

An unknown item is refused with close matches and nothing written (exit 65).
So is a player id that has no account, once the database has any account; use
`list-users` to see the ids.
A grant credits the bag through the shared bag writer and records one row in
`operator_item_grant` (migration `v68-operator-item-grant`) in the same
transaction. Repeating a grant adds again, by owner direction on 4 October
2026, so stacking can be tested; the operation name labels the audit row and
never blocks a repeat. Grant only to the owner's own account.

## Players' accounts

`python3 tools/scripts/player_accounts.py` lets people in, signs them out, closes their
accounts and shows what each one costs. It works like the script above.
[player-accounts.md](player-accounts.md) says when to use which. Every choice but
`list`, `costs` and `xp` is a **PRODUCTION MUTATION**, and says so by asking for a
typed `yes`.

### Why an account has the XP it has

`python3 tools/scripts/player_accounts.py xp`, or `ironroad-server account-xp --user <id> [--skill chest] [--since 2026-12-29]`,
only looks. It says whether the server's records and the phone's figure agree, skill by skill and to within 1 XP; if not, the
first entry where they part, with both body weights. Then it lists the history, newest first. The logs are `xp_history`,
`xp_sent` and `xp_check`; a difference is also in the server's log as "The two XP logs differ", and stops a rehearsal.

## Exporting or erasing one account

`account-export` copies one account's data into a file and is **READ-ONLY** for
the database. `account-erase --apply` is a **PRODUCTION MUTATION** that only a
snapshot can undo. Follow [account-data.md](account-data.md), which lists what to
stop first and what neither command reaches.

## A release in 20 minutes

Ollie, 23 December 2026: a release of this project must take no more than 20
minutes. That is from their go-ahead on finished, merged code to the server
live and the build on the phone.

**Which Mac.** Release from the M5 Mac mini, the one with the 2 TB drive. If its upload
fails, release from the Mac with the 1 TB drive instead, and start afresh there: a run
can only be resumed on the Mac that started it. First read "Resume a failed or
interrupted run" in [testflight.md](testflight.md), because Apple may have taken an
upload that seemed to fail. The M5 Mac mini sent its first build, 3614, on
27 December 2026. The receipt of each release says which Mac sent it.

**Before starting,** make sure that the Mac is running at full speed and that Docker
is on, which the boot check needs.

On the M5 Mac mini, Docker for a release is a Colima profile of its own, called
`ironroad`. The one called `default` has a full disk and does not start; leave it alone.
Start `ironroad` with one processor ("Signal 4" in section 3 says why), stopping it
first in case it is on with more:

```sh
colima stop ironroad
colima start ironroad --activate=false --cpus 1 --memory 8 --disk 20 --mount /Volumes/2TB_SSD_Storage/MacOffload:w --mount "$HOME/Developer/ironroad/.git/ironroad-rehearsals:w"
```

Then run this in both terminals. It must print 1. Leave out the older
`DOCKER_CONTEXT=colima`, which names the full profile, and the `COLIMA_` lines below,
which belong to the other Mac:

```sh
export DOCKER_HOST="unix://$HOME/.colima/ironroad/docker.sock"
docker info --format '{{.NCPU}}'
```

The second folder holds the copy of the live data that the boot check starts the server on. Without
it the boot check stops with "bind source path does not exist" (27 December 2026).

Leave Docker on until the app's half has ended. The notice to the iPhone needs it when the helper that
sends it has changed. If that notice failed, turn Docker on and resume the finished upload
(`python3 tools/scripts/prepare_testflight.py upload --resume <the run's folder>`): it uploads nothing again and sends
only the notice.

The rehearsal warns that Docker's disk is on the internal drive, because it looks at
the socket. Docker's data is on the 2 TB drive, in
`MacOffload/Development/Cache/colima/_disks/colima-ironroad` (20 GB). Only the small
machine that runs it is on the Mac's own disk, in `~/.colima/_lima/colima-ironroad`
(1.1 GB on 27 December 2026, 20 GB at most). Where the steps below say to quit Docker,
run `colima stop ironroad`, and keep the profile for the next release.

On the Mac with the 1 TB drive, first run these in both terminals. They say where Docker
keeps its files:

```sh
export COLIMA_HOME=/Volumes/1TB_SSD_Storage/MacOffload/Development/Tools/colima
export COLIMA_CACHE_HOME=/Volumes/1TB_SSD_Storage/MacOffload/Development/Cache/colima
```

The apps that are tested on simulators there go to `~/Library/Caches/ironroad-app-check`
by themselves, because a test hangs on an app that was built on that drive. That folder
may be deleted after a release; the next one then compiles the apps from nothing.

Then start Docker in one of them, with one processor ("Signal 4" in section 3 says why):

```sh
colima start --cpu 1
```

If the Mac is slow, put `IRONROAD_SLOW_MAC=6` before both commands below: every local
step then gets six times as long before it is given up. On 23 December 2026 the Mac
with the 1 TB drive ran at 0.79 GHz instead of about 4.4, and the tests inside the
iPhone app alone took 29 to 36 minutes.

Before going forward again after a rollback to Server v40 or older, ask a copy of the live
data which device will keep each player's Energy ("Which device keeps a player's Energy"
in section 3). Do it ahead of the go-ahead, on a copy fetched for it: if an iPad comes
first, putting that right takes an hour, which the 20 minutes have no room for.

If anything in the apps was merged since the last release, first run the scans that read the source, once,
unless the branch's pull request says they passed. They take about a minute, and stopped two releases on 28 December 2026
after eight minutes each:

```sh
./tools/scripts/test.sh --filter 'Scan|Register'
```

First see that the newest label in `app/sources/Shared/releases.json` on `master` is this release's number, `Version N`:
the app takes its own version from it ("One version number" in `AGENTS.md`).

Start both halves together, in two terminals on the Mac, from the same up-to-date
`master`. While anybody but Ollie has an account, the second one is his to run: for an
assistant it refuses ("Who may run it" in section 3). Give the rehearsal the new server's number: without a name it takes up any older one that was left
unfinished, and stops:

```sh
make -C tools update-after-server
python3 tools/scripts/snapshot_rehearsal.py all --label v<N> --preapprove-rehearsal
```

A second release on the same day gets a rehearsal of its own by itself. A rehearsal
is over once production has changed, so its name is never used again.

Add `--compare-routines` to a release that changes how routines are kept. The boot check then also starts
today's server on a copy of its own, and stops the release unless both show the same routines, folders,
order, last times and saved plans, and today's still lists every one after the new one has been. It costs
one more start of a server and prints counts, never a name.

| Minute (planned) | Server | iPhone and Watch |
|---|---|---|
| 0 to 8 | Snapshot, restore and download, while Fly builds the release image | Package tests, script tests, `tools/scripts/app_check.py` and the signed archive, side by side |
| 8 to 11 | The image migrates a copy of the live data twice, then today's server opens the result | Audit and export |
| 11 to 14 | Log Docker out and quit it, `predeploy`, the deploy command it prints, then `predeploy` again, which also makes section 5's reads that need no key. Then section 5's reads with a key (`READ_API_KEY` until Fly holds an operator's key). When going forward again after a rollback to v40 or older, `GET /energy/reading` comes between the deploy and the second `predeploy`, because that one starts the upload | Waits for that second `predeploy`, then uploads |
| 14 to 20 | | Apple processes the build |

These minutes are the plan. Both halves kept to the 20 for the first time on
[27 December 2026](2026-12-27-ipad-and-two-devices-release.md): 19 minutes 18 seconds
from the start to the phone, with the server live after 13. Two things take the time:
Fly needs 11 to 14 minutes to build the image, and the app's tests 12.5. The upload and
Apple then take six more. There is less than a minute to spare, so watch these. The
next release, that afternoon, took
[33 minutes](2026-12-27-watch-by-itself-release.md): another project was being built on
the same Mac, and the server's half had to wait until the signed app had passed.

**The server's half has been timed four times**, twice on 23 December 2026, on a Mac
running at about a fifth of its speed. The first time, from the inventory to the end
of the boot check took 16.8 minutes: 14 for Fly to build the release image, and about
one lost to a dead tunnel in Fly's shared background helper. The script now gives
each Fly command a helper of its own (`FLY_AGENT_ISOLATED=1`). The deploy took about
10 seconds, and the server was down for about 4 of them. The second time the whole
half took 27.5 minutes: 11 for the image, again the longest step, 7 for a boot check
that the Mac's emulator crashed and its repeat (section 3), 7 for comparing copies by
hand, which a release does not need, and 2 for the fresh snapshot, the deploy and the
check after it. The third time, on 25 December 2026, with the Mac at about half its
full speed, it took 16.5 minutes from the inventory to live: 14 for the image, less
than one for a boot check that passed at the first attempt, and one for quitting
Docker, `predeploy` and the deploy. The fourth time, on 27 December 2026, it took 13:
11 for the image, half of one for the boot check, and one for the rest.

**The app's half took longer to get there.** `make -C tools update` took 59 minutes 52 seconds for
build 3607 on 23 December 2026, on the same slow Mac: 45.5 of them for the archive
and the package tests, side by side, with the package tests finishing last. Build
3608, later that day on the same Mac, took 41 minutes 12 seconds, 31 of them for the
same two. On a Mac at full speed, build 3557 took 24.5 minutes. None of these runs
tested the app on simulators. Build 3609, on 25 December 2026, was the first whose
app check stood in the release: 36 minutes 9 seconds on the same Mac, which ran at
2.3 GHz when measured just afterwards, about half its full speed. The archive was
ready after 19 minutes, the package tests after 22.5 and the app check after 28.6.
Build 3610, on 27 December 2026, took 19 minutes 18 seconds on the same Mac: 12.5 for
the archive and all the tests, side by side, 2.5 for the upload and 3.5 for Apple.
The upload (3 to 6 minutes) and Apple's processing (3) come after everything else, so
all that goes before them must fit in 11 to 14 minutes. `make -C tools update` prints how long
each of its stages took, and `report` prints the server's half against the limit. If
a release goes over, fix the slowest part before the next one.

**That was the check of the app.** On 25 December 2026 it took 28.6 minutes: 10 to
compile the iPhone app while the archive and the package tests compiled too, 16 to run
its tests, and 2 for the Watch. Fourteen of the 16 went on the 261 older tests, most of
which draw a page and read its words back from the picture. The other 863 took 12
seconds. Each page was read twice, at two sizes, and the reading was more than half of
the time.

**Since later that day a page is read once,** at one and a half times its size, and
again at another size only while a word that the test waits for is missing
(`PageReading` in `app/tests/iOS/PhoneWorkoutPresentationTests.swift`). On the same Mac
the 261 tests then took 7.5 and 5.7 minutes instead of 14. None was left out, and one reading
finds more of the words than the two did. In the release of 27 December 2026 the app
check took 12.5 minutes instead of 28.6: 11.3 for the iPhone and 1.2 for the Watch. The
archive and the package tests, beside it, were done by then too.

**The server image keeps its packages.** Building it took 11 minutes for v39, the
longest step of the server's half. The game/deploy/Dockerfile now compiles the third-party
packages in a layer of their own, which the builder reuses. On a four-core Linux
machine that took the compile from 463 seconds to between 324 and 366 (24 December
2026). On Fly the first image with that layer took 14 minutes, on 25 December 2026: 5
for the packages, 6 for Ironroad's own code and 3 for fetching and storing. The second,
on 27 December, took 11, and compiled the packages again because `game/Package.swift` had
changed. One that can reuse them should be about 5 minutes shorter. The first image after a change to
`game/Package.swift`, `game/Package.resolved`, `tools/scripts/image_stub_sources.py` or the base
image compiles the packages again, and takes a few minutes longer than it used to. So
does the first one on a new builder.

**What a release waits for.** Whatever protects the data or stops a broken app:

- the script tests, the package tests, and the iPhone and Watch unit tests, less
  those that leave themselves out, each with its reason: the ones that draw a page
  to read its words, its sizes or a rare moment (`ReleaseCheck`), and the scans of
  the code for a matter of looks, which ran once before the release began;
- three journeys through the iPhone app: the first launch of a new install
  (before any other test has used that phone), the welcome and a first connection,
  and every page with Settings and a fight;
- the migrations and the way back, tested on a copy of the live data by the
  exact images concerned, with a snapshot under 30 minutes old;
- the checks on the live server afterwards.

**What it never waits for.** These run at most once a day in the background,
or after the release:

- every other test of the apps, and the scans once more (`make -C tools app-check-full`, an
  hour or more). No Mac starts it by itself: whoever released starts it once, when
  the build is with Apple. A release ends by saying how many tests it left out and
  which command has them, and begins by saying when this Mac's last full run ended,
  on which commit, what failed and how many releases have gone out since. That is a
  warning and stops nothing (`tools/scripts/full_check.py`);
- the Linux migration gate below, which belongs to the change that adds a
  migration;
- the slow Python suites, the character conformance run and screenshots;
- evidence pages and roadmap releases.

A failure there is fixed in the next build. It stops or undoes a release only if
it shows lost data, a crash at launch, or an app that cannot connect. Screen tests
that cost more than they find are deleted (Ollie, 28 December 2026; `AGENTS.md`,
"Tests: one short check, then release").

For a release with no server change, `make -C tools update` is the whole of it.

**When a test stops the app's half.** Every kind of test runs to its end, even when another
has failed: the script tests, the package tests, the iPhone's and the Watch's. So one try names
every fault, and nothing is uploaded. Read them all in the run's `upload.log` before mending
anything. Only a failed archive, or stopping it by hand, ends the tests early.

The second try may leave out what the first one showed. Name the first run's folder, for this one
command only:

```sh
IRONROAD_APP_CHECK_FOLLOWS=<the run's folder> make -C tools update-after-server
```

Both apps are still built whole. Left out are only the iPhone's and Watch's suites that ran whole and
passed in that run, and that nothing has touched since. These always run:

- a suite that failed, or had a test that was skipped or never finished, and one that never ran;
- a suite whose test file has changed, or that names something in any file that has changed;
- the scans that read the source, if anything has changed;
- the journeys through the iPhone app, if anything that goes into an app has changed;
- one suite on each device, so that the app is started there;
- all the package tests and script tests. They guard scoring, saving and the migrations, and they
  end before the archive does, so leaving some out would save no time.

Everything runs after all, and the check says why, when that run cannot be found or read, when a
release has gone out since, when it was itself the second follow-up in a row, or when the changes
touch migrations, saving, scoring, `game/Package.swift`, `game/Package.resolved`, `app/project.yml`, `tools/Makefile`
or `tools/scripts/`. `tools/scripts/app_check_follows.py` has the exact list.

A follow-up is not a whole check. The log says so with every suite that it left out, and the run's
`upload-state.json` keeps the list at `appCheckFollows`, with the run and commit it followed. A mend
can still break something that no suite names; the daily run of every test is there to find that.

What it saves, by the clock of the run of 02:04 on 29 December 2026: 4 minutes of iPhone suites, and
6 more for the journeys if only tests have changed. Building the apps took 13 minutes and still does.

**Afterwards, move the cards.** The public roadmap says what players have, and
only this step tells it. Until 27 December 2026 no release did, and 255 finished
cards still said they were waiting. Give the commit
each half runs now, even if only one was released. `--dry-run` shows the moves first:

```sh
python3 tools/roadmap/shipped.py --app-commit <sha> --server-commit <sha> --label "Version N, TestFlight build N"
```

Work that is still hidden from players needs `--switched-off ID "what keeps it off"`.
Commit the result and publish it with `tools/roadmap/push_roadmap_to_master.sh`.

## A whole rehearsal, once a quarter

A release goes out after its rehearsal and its short check. Now and then everything
around it is tried as well: what happens when a release goes wrong, an update in the
middle of a workout, the backup and the warning email. **None of this stands in front of
a release.** Do it once a quarter, and in the days after a release that changed the
database a great deal.

| What it shows | How |
|---|---|
| The new server upgrades a copy of the live data and runs on it, and the old one runs on the result | The rehearsal of the release itself (section 3) |
| Killed in the middle of its upgrade, the new server finishes when it is started again | The drill, "cut off" |
| The snapshot by itself is a working game | The drill, "restore" |
| XP, levels, workouts, the bag, what is worn, pets, chests and Kinetics are the same after the upgrade, and after going back | The drill, "upgrade" |
| Everyone can be signed out after a restore, and the server still starts | The drill, "sign out" |
| An app updated in the middle of a workout is still connected, goes on with it, and is paid once for one saved before | `testAnUpdateInTheMiddle` (below) |
| The iPhone and its Watch, the content, a real workout from Hevy, the warning email, the backup away from Fly, a server on Fly from a snapshot | By hand (below) |

**The drill** uses the copy and the two servers that the last rehearsal left on this Mac.
It needs Docker, does not touch the live server, and gives its servers no network:

```sh
python3 tools/scripts/recovery_drill.py
```

Its answers are counts and never name a workout. It keeps its copies, which hold private
history, in the rehearsal's folder, and its containers, whose names start with
`ironroad-drill-`.

**The update** needs the app of the release before, built signed for the Simulator from
that release's commit, beside the build of this one:

```sh
python3 tools/qa/check_train.py journeys testAnUpdateInTheMiddle --before <that release's Ironroad.app>
```

**By hand.** Each is written down when it has been seen, in a few words, without names or keys:

```sh
python3 tools/scripts/release_evidence.py record alert "The email came 4 minutes after /fail"
```

| Kind | What must be seen | How often |
|---|---|---|
| `devices` | The iPhone and its Watch, updated from the build before, are still signed in, and a workout from each is in the Log | each release |
| `content` | New names, pictures and figures were looked at | each release |
| `hevy` | A real workout from Hevy came in and was paid once (section 6) | each release |
| `alert` | The email came after `/fail` (section 9, "Check that it works") | 90 days |
| `backup` | A verified copy of the database is kept, encrypted, away from Fly (section 8) | 90 days |
| `restore` | A server was started on Fly on a volume restored from a snapshot (section 3, "Rehearsal using the Fly snapshot") | 90 days |

`restore` makes a volume and a Machine on Fly, which cost money and hold private data, so
it is done only when Ollie has said so, and so is removing them.

**The page of evidence** gathers it all: the server's version, commit, image, migrations
and settings; the app's version, build, commit and archive; the content and the drawings
of both; what was shown; and what was not:

```sh
python3 tools/scripts/release_evidence.py                        # the release rehearsed last
python3 tools/scripts/release_evidence.py --label <label> --run <TestFlight run folder>
```

It only reads. Run it on the Mac that made the rehearsal, and put what it prints in the
release's page.

## 1. Release preflight

Do this from the repository root. Stop if any gate fails.

1. Confirm the release is a reviewed commit or tag. Never deploy a dirty tree.

   ```sh
   git status --short
   git rev-parse HEAD
   git log -1 --oneline
   ```

2. The two commands in "A release in 20 minutes" run every gate a release waits
   for, so do not run these first. They are for the branch, before the merge:

   ```sh
   ./tools/scripts/test.sh
   swift build --package-path game -c release --product ironroad-server
   xcodegen generate
   xcodebuild -project app/Ironroad.xcodeproj -scheme Ironroad \
     -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
   xcodebuild -project app/Ironroad.xcodeproj -scheme IronroadWatch \
     -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
   docker build -t ironroad-server:preflight .
   git diff --check
   ```

3. **READ-ONLY:** validate the local Fly configuration and inventory. Copy the
   Machine ID, volume ID, current release version/image, region and sizes into
   the maintenance record. Do not derive a target inside a mutating command.

   ```sh
   fly version
   fly config validate --config game/deploy/fly.toml
   fly status -a ironroad
   fly machine list -a ironroad
   fly volumes list -a ironroad
   fly releases -a ironroad --image
   fly secrets list -a ironroad
   fly checks list -a ironroad
   ```

   Expected topology: exactly one serving Machine in `lhr`, one
   `ironroad_data` volume mounted at `/data` (`game/deploy/fly.toml` is authoritative for
   this name; check it before any step that acts on the mount),
   `auto_stop_machines = "off"`,
   `min_machines_running = 1`, and a passing `/health` check. The pre-Energy
   service requires `HEVY_API_KEY`, `HEVY_WEBHOOK_SECRET`, `BODY_MASS_KG`, and
   `READ_API_KEY`. The Energy/notification-capable image additionally requires
   distinct `APP_WRITE_API_KEY` and `NOTIFICATION_WRITE_API_KEY` values; they
   may be absent at this initial inventory, but section 4 and the notification
   runbook must show them staged before deploy. The server starts without
   `OPERATOR_API_KEY`, but the checks in this runbook use it, so section 4 stages
   it too. Values must not be displayed.

4. **READ-ONLY:** take a redacted baseline. The operator's key is entered
   silently and sent through stdin so it does not appear in the process list.
   The key prompts here and in section 5 are for bash. On a Mac, type `bash`
   first: in zsh they fail and leave the key empty, so every answer is `401`.

   ```sh
   curl -fsS https://ironroad.fly.dev/health -o /dev/null

   read -rsp 'OPERATOR_API_KEY: ' ops_operator_key; printf '\n'
   printf 'Authorization: %s\n' "$ops_operator_key" \
     | curl -fsS --header @- https://ironroad.fly.dev/operator/summary \
     | jq '{skillCount, totalLevel, latestWorkout, energyFeeds}'
   unset ops_operator_key
   ```

   Store only these counts, the total level, the latest workout ID and the
   release ID. If the summary does not answer, section 5 says what to read
   instead.

5. Check that no workout is being completed during the window. Inspect recent
   logs for active ingest, failures or a restart loop.

   ```sh
   fly logs -a ironroad --no-tail
   ```

   Stop for `Workout ingest failed`, `XP written but ledger not updated`,
   `Cannot open the database`, `Cannot recover interrupted workout ingests`, or
   repeated Machine restarts. Resolve the incident before deploying.

## 2. Snapshot before every production migration

Fly volume snapshots avoid copying an active SQLite main file without its WAL.
Do not use `cp /data/ironroad.sqlite` or download only the main file from the
running Machine.

1. **PRODUCTION MUTATION:** after copying the literal volume ID from the
   read-only inventory, create a snapshot.

   ```sh
   fly volumes snapshots create <literal-volume-id> -a ironroad --json
   ```

2. **READ-ONLY:** record the returned snapshot ID and timestamp, then prove it
   appears in the list.

   ```sh
   fly volumes snapshots list <literal-volume-id> -a ironroad
   ```

3. If the snapshot cannot be created or listed, do not deploy. A snapshot ID
   is not a tested backup until the rehearsal below succeeds.

Scheduled snapshot retention should be at least 14 days for this app. Changing
it is a **PRODUCTION MUTATION** performed once with a literal volume ID:

```sh
fly volumes update <literal-volume-id> -a ironroad \
  --scheduled-snapshots --snapshot-retention 14
```

Verify the resulting setting with `fly volumes show <literal-volume-id> -a
ironroad`; do not assume the update succeeded.

## 3. Rehearse the current migration ledger on a copy

The registration order, also the applied order on a fresh database, has one
source: `IronroadDatabase.registeredMigrationIdentifiers`, pinned by
`game/tests/IronroadPersistenceTests/MigrationLedgerTests.swift`. It is not copied
here, because a copy goes stale. Ask `ironroad-server` for it (**READ-ONLY**: it
prints one name per line, and exits before it reads a setting or opens a
database):

```sh
# What this checkout would apply
swift run ironroad-server --print-migrations
# What an image would apply; the boot check asks the release image this
docker run --rm --platform linux/amd64 --network none <image> \
  ./ironroad-server --print-migrations
# What the running server knows
fly ssh console -a ironroad --machine <literal-machine-id> \
  --command '/app/ironroad-server --print-migrations'
```

The registration order follows already shipped migrations and foreign-key
dependencies, rather than sorting reserved numbers. S1 owns v23/v24/v34, S2
owns v25, scroll rules owns v29, W1 owns v33 and import recovery owns v35;
per-skill notifications owns v36, Kinetics forging owns v37 and Fitness level notices own v38. From v39 the numbers run in registration order, with gaps. Kinetics records its activation instant without backfilling historical workouts.
The additive v33 column
`recovery_energy_xp_outcome.finalization_policy` defaults existing rows to
`energyEvidence`; it changes no XP, challenge, deadline, receipt or presentation.

An existing database keeps its original applied prefix and appends only missing
registrations in that order. For example, an already-shipped W1 database
retains v33 before the subsequently added v23. Do not reorder that history or
mistake it for a failed upgrade. The rehearsal requires exactly the old prefix
plus missing registrations, with no duplicate or unknown identifier; it checks
the full current set and an unchanged ledger on a second migration.

The reserved v29 scroll migration lands after v33 in registration order. It
rebuilds `clue_scroll` without expiry, preserving every row, completion and
reward. The old session-template identifier and its canonical expiry copy are
updated. Existing accounts above the new one-scroll issuance cap retain their
scrolls; no earned row is cancelled. Both v22 and already-migrated v33 upgrade
paths are covered by `SQLiteClueScrollTests`.

The v23/v34 migrations add stamped scoring versions, causal replay provenance,
named projection audits and schema-2 current-Stats receipt storage. Existing
terminal schema-1 payloads, copy, seen receipts and delivery identities are
preserved. The v24 correction inbox and v25 body-mass audit foreign keys follow
v34's projection-table rebuild. Migration alone never performs a rescore.
The v35 import ledger retains the one-time bootstrap decision and durable
source queue across restart.
The v38 rebuild of `workout_level_up_notice` (copy, drop, rename, as v9 did)
widens the notice subject column so it accepts `fitness` beside the fifteen
skills; every existing notice and `level_up_push_delivery` row is copied
unchanged, the delivery foreign key follows the rename, the insert trigger is
recreated, and it registers with deferred foreign-key checks so the whole
database is checked once the rename completes. It creates no notice and changes
no XP, level, receipt or delivery identity.

Recoverable histories now materialize nightly decay through the same dated
scoring fold as replay. Earlier partial-day rows can be reconciled as time
advances, and an unchanged evaluation adds no duplicate audit. Historical
formula versions remain authoritative. Wholly legacy histories retain their
old evaluator; mixed histories missing necessary source context fail explicitly.

`v6` intentionally removes only the obsolete prototype-shaped, lowercase
48-hex pending challenges identified in its migration test. It does not change
base XP. `v7` stamps retained outcome rows with evidence/rules version 1. `v8`
adds the equipment table and partial unique equipped-slot index. `v9` adds a
`user_id` column (or rebuilds the table to gain one) to every table that
predates multi-user scoping, backfilled to the single existing account; it
changes no XP value. `v10` adds the pending/terminal event boundary, frozen
presentations, unseen receipts, revisioned preferences/registrations and
durable delivery outbox. `v11` adds the fight, bag, drop-audit and death-pile
tables. `v12` adds the append-only `skill_decay_event` log beside the earned
XP history; it removes no `xp_event` row and changes no earned total. `v13`
adds the append-only `journey_spend` log; Move Points themselves are never
stored, only recomputed live from existing `workout_set_xp` and Energy-outcome
rows. `v14` adds the append-only `muscle_memory_event` log beside `xp_event`,
one bonus row per workout and skill; it removes no `xp_event` row, changes no
earned total, and deleting every row of it returns every level to what earned,
granted and decay alone say. `v15` adds the append-only `derived_award` table
beside `xp_award`, `xp_event` and `workout_log`, which `POST /awards/derived`
writes to alongside them the way a scored Hevy workout is written; it exists
solely so a retried request can be told apart from a changed one
(`UNIQUE (user_id, award_id)`) and reads nothing else — deleting a row here
loses only that idempotency check, never the XP it already appended. `v16`
adds the append-only `skill_pet` log beside `xp_event` and `workout_log`,
one row per skill a pet is won for; it removes no `xp_event` row, and
deleting a `skill_pet` row loses only the pet, never the XP it was rolled
against. `v17` adds the append-only `session_drop` table beside `xp_event` and
`workout_log`, one row per winning entry of the session loot table
(`it-drop-table`), written in the same transaction as the award, after the
pet rows; `UNIQUE (user_id, workout_id, item_id)` is what makes a retried
ingest's "never re-rolled again" a constraint, `opened_at` is stamped once by
`POST /drops/{workoutID}/open`, and deleting a row here loses only that loot
roll, never the XP it was rolled against. `v18` adds `shop_transaction`, the merchant's append-only sale/purchase
audit beside `bag_item`; every sell or buy writes one row here in the same
SQLite transaction as its `bag_item` credit or debit, `UNIQUE (user_id,
transaction_id)` is what makes a retried `POST /shop/sell` or `POST
/shop/buy` idempotent, and deleting every row here loses only the sale/purchase
history, never a skill level or earned XP — the coins it moved already live in
`bag_item`, exactly as a fight drop's coins did before coins were retired
(24 Sep 2026, `it-coins-removed`). Nothing writes to it any more: a trade is now
a row of `kinetics_ledger` (`v107`), under the same rule about its id.
`v19` adds the append-only
`workout_revision` log and the
`reconciliation_cursor` table `WorkoutReconciliationService` uses; neither
table is ever read by, or feeds, `xp_award`, `xp_event` or `workout_log` —
deleting every row of both loses only the detected drift, never the XP a
scored workout already carries. A direct production upgrade from the
currently deployed pre-Energy schema is expected to have no v5 prototype
outcomes to remove.

### Linux SQLite gate (for every change that adds a migration)

The Mac suite runs on macOS's SQLite (3.5x); the server runs Ubuntu jammy's
SQLite 3.37.2. A statement can pass every Mac test and still crash the server
at boot: the first `v76-energy-rules-v3` did exactly that on 14 Oct 2026,
because 3.37.2 rejects `ALTER TABLE … ADD COLUMN … CHECK` on a GRDB connection
with a bare `SQL logic error` (the cause is recorded in
`game/sources/IronroadPersistence/EnergyRulesV3Migration.swift`). The snapshot
rehearsal below caught it, but only after the release image was built.

Run the gate on the branch that adds the migration, before it is merged. A
release does not repeat it: the boot check runs the same SQLite on a copy of the
live data. It needs Docker
(on the M5 Mac mini, the `ironroad` profile started below), reads the checkout
read-only, and writes only under the work directory (about 4 GiB; reuse it so later
runs only recompile what changed). If that profile is on with one processor, stop it
first. Name the drive that this Mac has:

```sh
colima start ironroad --activate=false --cpus 4 --memory 8 --disk 20 --mount /Volumes/2TB_SSD_Storage/MacOffload:w --mount "$HOME/Developer/ironroad/.git/ironroad-rehearsals:w"
export DOCKER_HOST="unix://$HOME/.colima/ironroad/docker.sock"
./tools/scripts/linux-migration-gate.sh \
    --work-dir /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/<node-id>/linux-gate
```

It builds the test bundle in the game/deploy/Dockerfile's pinned `swift:6.2.4-jammy` build
image and runs every `IronroadPersistenceTests` suite there, so every migration
runs through GRDB on SQLite 3.37.2, including the upgrade tests that start from
an older schema. It prints the `libsqlite3-0` version it used and ends with
`Linux migration gate passed.`; any failing test fails the gate. The host's
own architecture is the default, and on the Mac mini that is arm64, whose
`libsqlite3-0` is the same `3.37.2-2ubuntu0.8` build as production's amd64.
`--platform linux/amd64` matches production exactly but is emulated and much
slower. On the Mac mini a first run takes about ten minutes (four to compile,
five to test); a rerun after a migration edit recompiles in seconds. No
production data is involved.

### Local fixture rehearsal

The focused database suite constructs old schemas and proves additive behaviour.
The helper then imports the package's production persistence module and asks its
exact GRDB migrator to open an explicit disposable copy. It does not start the
HTTP server, retry worker, Energy timeout service or a network client.

First prepare and verify a disposable backup with the existing backup helper.
Then run the prompt-based launcher from this checkout:

```sh
python3 tools/scripts/rehearse_sqlite.py
```

It asks for the absolute disposable database path, an absolute build/cache work
directory, and confirmation. Paths containing spaces are passed directly to the
helper without shell interpolation. On the SSD machine, use a task directory
under `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad` after
checking its mount, UUID and capacity; the documented laptop exception still
applies. The helper verifies the designated SSD is mounted with the expected
UUID before creating any directory there. Allow about 6 GiB for a fresh build
and dependencies. Exclude the
rebuildable build/cache/module-cache directories through Time Machine, retaining source and
qualification evidence.

Automation can call the shell helper with the existing copy and confirmation
arguments followed by `--work-dir` and an absolute path. Omitting that path is
an error: there is no implicit cache or temporary-directory fallback. The helper
prints its effective scratch/cache locations and uses them for every Swift
invocation. It understands both classic module maps and Xcode's generated
module-map directory by reading the persistence compiler inputs in SwiftPM’s
build plan. A missing or unusable plan stops the rehearsal before migration.
Validation reads use SQLite query-only mode, allowing required WAL bookkeeping
files to be created for closed copies while refusing SQL writes.

The snapshot workflow uses this helper only with `--local-build`; otherwise it
compiles nothing and needs no build root. With it, the workflow passes a separate
work directory for each attempt, plus
one shared `<build root>/package-cache` so SwiftPM reuses downloaded packages
across attempts and releases (only downloads are shared; every attempt still
compiles from scratch). Compiler jobs default to the logical CPU count on a Mac
with 32 GiB or more and 2 below that; `IRONROAD_REHEARSAL_JOBS` overrides it.
The local build opens a debugger session for a moment, and a Mac whose developer
mode is off (`DevToolsSecurity -status`) then asks for a password on its screen.
The script gives up on a command that takes too long: an hour for the compile, 15
minutes for a server to start listening. Those limits fit a healthy Mac. On one
that is running slowly, put `IRONROAD_SLOW_MAC=6` before the command to give
everything six times as long (1 to 20). It skips no check.
Its default build root is on whichever approved SSD this Mac has. On the laptop, name
an absolute local directory; from `~/Developer/ironroad`:

```sh
python3 tools/scripts/snapshot_rehearsal.py all --local-build --build-work-root "$PWD/.git/snapshot-rehearsal-build"
```

Given without a path, `--build-work-root` prompts for one instead, so a path
containing spaces needs no shell escaping. Either way the root passes the same
checks, including the SSD's mount, UUID and writability when it is on the SSD,
and is saved in the run state and reused on subsequent attempts. Without the
switch the saved root or the SSD default is used. The local checks select the
root before anything is created on Fly, so a missing SSD stops the run there,
with no internal fallback.

The backup helper uses SQLite's online backup API, incorporates committed WAL
content, creates mode-`0600` output, and runs `integrity_check` and
`foreign_key_check`. It refuses an existing destination. The migration helper
refuses `/data`, symlinks, open files, the `DATABASE_PATH` value, and names
without `.rehearsal.sqlite`. It preserves append-only row counts and the XP sum,
`game_event`'s row count and content hash, and the row count of every table with a
foreign key to `game_event`, and never deletes its copy.

### Rehearsal using the Fly snapshot

A quarterly restore drill, and every high-risk migration, should use the real
snapshot rather than only a fixture:

`tools/scripts/snapshot_rehearsal.py all` runs sections 2 and 3 end to end from the operator's Mac.
It prints every command, asks for a typed `yes` before each production mutation, resumes
where it stopped, and never deletes anything. Before each create it records the intent,
and on resume it adopts an existing matching snapshot, volume or Machine instead of making
another. It confirms the isolated Machine's mounts, services and deploy metadata from
`fly machine list --json` before every use. Every rehearsal attempt uses a fresh copy of
the download, with its own log. `rehearse` works out which migrations the release must add,
and compiles nothing; with `--local-build` it also builds this checkout and migrates a copy on
the Mac first, as releases did until 23 December 2026 (4 to 14 minutes). With
`--preapprove-rehearsal`, Fly builds the release image while the snapshot is taken, restored
and downloaded. The `bootcheck` step boots that exact amd64 image twice against a second copy,
offline, as 19 September did, so the image itself applies the migrations. Of the exercises it reads
every row: those that were there must come out the same in every column, the only new ones allowed are
the whole of `ExerciseLibrary.swift`, and the second start may change nothing. Then it starts the
image that production runs now on a copy of the result (section 7 says why). Its `predeploy` step is run
before and after `fly deploy --config game/deploy/fly.toml`; before, it fails if the newest snapshot is over 30 minutes
old (`freshsnapshot` takes a new one each time), and after, it fails unless production
runs the boot-checked image. The release note
[2026-09-23-health-results-release.md](2026-09-23-health-results-release.md) describes
each step and what the first real run has and has not been tested against. The steps
below are what it does.

If a skill is a level lower on the boot check's copy, the release need not be at
fault. The copy's servers get a stand-in body weight, and atrophy is worked out again
from the workouts whenever a server starts. To tell the two apart, start the image
production runs now on another copy of the same download, with the same `boot.env`,
and compare them.

**Which device keeps a player's Energy.** Since Server v41, 27 December 2026, one device
does. Before that release the live data named the owner's iPhone and no other. Ask again
before going forward after a rollback to v40 or older, which takes a reading from any
device: ask the downloaded copy which device it will be. The newest reading decides, so an
iPad opened last would keep the Energy, and an iPhone on build 3609 or older would be
refused until the iPad had been quiet for 36 hours.

Use the consolidated `.rehearsal.sqlite` copy: SQLite will not open the raw download
read-only when its `-wal` and `-shm` files are missing.

```bash
sqlite3 -readonly <copy>.rehearsal.sqlite "SELECT user_id, substr(store_instance_id, 1, 8) AS device, COUNT(*) AS readings, datetime(MAX(received_at), 'unixepoch') AS last_heard FROM recovery_energy_snapshot GROUP BY user_id, store_instance_id ORDER BY user_id, MAX(id) DESC;"
```

It passes when each player's first line is the iPhone they use and no other device was
heard from in the last few days. If an iPad comes first, do this before the go-ahead, since
it needs an hour:

1. Close Ironroad on the iPad, and keep it closed until step 3 has passed.
2. Open Ironroad on the iPhone once more than an hour has passed since it was last opened
   (sooner, it sends nothing if nothing has changed). `fly logs -a ironroad --no-tail` must
   show a new "Energy snapshot stored" line at that minute.
3. Straight after the deploy, and before the new app reaches the iPhone, read
   `GET /energy/reading` with the owner's read key. `keeper.storeInstanceID` must begin with
   the iPhone's eight characters from the query. If it does not, go back to the previous
   image and repeat from step 1. Do not open the new app on the iPhone first: it would carry
   on from the iPad's figure and drop its own.

No data needs editing.

1. **PRODUCTION MUTATION:** restore the snapshot into a *new*, explicitly named
   volume. Never overwrite or detach the canonical volume for a rehearsal.

   ```sh
   fly volumes create ironroad_rehearsal_20260902 \
     --snapshot-id <literal-snapshot-id> --region lhr -a ironroad
   ```

2. Copy the current image reference from `fly releases --image`. Create an
   isolated Machine with the restored volume, no public ports, no DNS
   registration, a `sleep infinity` command and restart policy `no`. This is a
   **PRODUCTION MUTATION** because it creates billable Fly resources; use only
   literal image and volume IDs resolved in the maintenance record.

   ```sh
   fly machine run <literal-current-image-reference> sleep infinity \
     -a ironroad -r lhr \
     --volume <literal-rehearsal-volume-id>:/data \
     --skip-dns-registration --restart no --detach
   ```

3. **READ-ONLY:** inspect the isolated volume contents without printing file
   bodies, then download the main database and every present `-wal`/`-shm`
   sidecar into a new local directory on an encrypted workstation.

   ```sh
   fly ssh sftp find /data -a ironroad --machine <literal-isolated-machine-id>
   fly ssh sftp get /data/ironroad.sqlite \
     ./restore-drill/ironroad.sqlite \
     -a ironroad --machine <literal-isolated-machine-id>
   fly ssh sftp get /data/ironroad.sqlite-wal \
     ./restore-drill/ironroad.sqlite-wal \
     -a ironroad --machine <literal-isolated-machine-id>
   fly ssh sftp get /data/ironroad.sqlite-shm \
     ./restore-drill/ironroad.sqlite-shm \
     -a ironroad --machine <literal-isolated-machine-id>
   ```

   A sidecar may legitimately be absent. Keep any sidecars that are present
   adjacent to the main file, then run `verify-sqlite-backup.sh` to consolidate
   the downloaded snapshot into a new `.rehearsal.sqlite` and run the migration
   helper against that output.

4. **PRODUCTION MUTATION:** stop the isolated Machine after the files are
   obtained. Stopping is reversible. Do not destroy the Machine or volume as
   part of this runbook; retain them until the drill is signed off and make
   cleanup a separate, explicitly reviewed action.

   ```sh
   fly machine stop <literal-isolated-machine-id> -a ironroad
   ```

5. Record snapshot ID, source release, final eight migration identifiers,
   integrity result, protected row-count result and duration. Never attach the
   rehearsal volume to the serving Machine.

Local database copies contain private workout history. Keep them only on
encrypted storage with mode `0600`; never upload a plaintext copy to a ticket,
chat, source control or generic cloud drive.

### Who may run it: Ollie, while a friend has an account

The download holds every player's records, and AI assistants may not have those
(decision D9). A friend joined on 29 December 2026, so Ollie runs the rehearsal
himself, in a terminal of his own. For an assistant, `restore`, `fetch`, `rehearse`,
`bootcheck` and `all` stop with "An AI assistant may not do this step", before anything
is made. They also stop when the number of accounts cannot be read. An assistant does
not work round that, and does not open a copy that is there already. It may still run
`inventory`, `snapshot`, `stop`, `freshsnapshot`, `predeploy`, `status` and `report`:
none of them reads the data.

### The same without a copy on the Mac (on trial at the next release)

`tools/scripts/rehearse_on_fly.py` does this rehearsal on Fly and brings back counts,
yes or no, and never the data, so an assistant may run it. It has been tested on
made-up data only. On 29 December 2026 Ollie said yes to trying it at the next server
release: an assistant runs it, Ollie runs the ordinary one beside it, and the two
answers are compared. The ordinary one still decides, and its `predeploy` gives the
deploy command:

```sh
python3 tools/scripts/rehearse_on_fly.py all --label v<N> --preapprove-rehearsal
```

Write down how it went in
[2026-12-29-rehearsal-without-a-copy.md](2026-12-29-rehearsal-without-a-copy.md).

### When a server crashes in the boot check ("Signal 4")

`bootcheck` stops at once when a server's log reports a crash, and names it. On an
Apple Silicon Mac look at the emulator first. The release image is an Intel one, and
Colima's emulator (QEMU 7.0.0 in December 2026) refuses a Linux call that Swift's
runtime makes when two threads want the same lock. The runtime then ends the program
with "Signal 4", at random, and more often on a busy Mac. Fly runs the image without
an emulator, so this never happens there.

Give Docker one processor, as the live Machine has, and run the step again. It starts
from a fresh copy of the download. On the M5 Mac mini, use the `ironroad` lines of
"A release in 20 minutes" in place of the first three here. On the Mac with the 1 TB
drive, first repeat the two `COLIMA_` exports from there, or Colima starts an empty
Docker on the Mac's own disk:

```sh
colima stop
colima start --cpu 1
docker info --format '{{.NCPU}}'   # must print 1
python3 tools/scripts/snapshot_rehearsal.py bootcheck --label <label> --preapprove-rehearsal
```

One processor suits every boot check, so leave it at that. Only the Linux migration gate
above needs more: before that, give Docker back the number that `colima list` showed.

It is the server's own fault if the log has a "Fatal error" line about anything but
acquiring a Mutex, or names a place in Ironroad's code. It probably is if it crashes
twice with one processor: try once more with nothing else running on the Mac. Then do
not deploy, unless it is the old server that crashes. That only means that there is no
way back by image (section 7); trying it again starts from a copy of the upgraded data.

## 4. Energy, equipment and notification deployment order

### Workout XP policy (W1)

`WORKOUT_XP_FINALIZATION_POLICY` accepts exactly `energyEvidence` (default) or
`immediateNeutral`; blank and unknown values fail boot. In immediate mode a new
Hevy score, neutral 1/1 Energy result, skill progression and unseen outcome
commit together. Existing clients read the established `neutralUnavailable`
status with no fabricated phone evidence. Push creation still follows
`PUSH_ENABLED`; APNs delivery is not part of that transaction.

The choice is persisted per workout. Switching modes leaves existing pending
evidence challenges and their deadlines intact, and the timeout worker remains
running for them. Completed receipts and XP are never rewritten by a mode
switch; previously immediate outcomes stay final.

### Cached Energy scoring and checks (slices 2–4)

**Energy enabled, 6 October 2026, Server v30.**
PRs #343 and #346 are merged. The serving machine runs the exact rehearsed
v71 image under `energyEvidence`; runtime and authenticated `/sync` readbacks
confirmed activation at 07:42 BST. Zero pending outcomes, unchanged existing
levels and both Energy health signals passing are recorded in the
[release receipt](2026-10-06-energy-activation-release.md). First real-workout
receipt/card/log acceptance remains pending; configured activation and that
observed acceptance are distinct. The phone release is in progress.

Ollie explicitly said **“merged, turn it on”** after being told the gate
timing. This authorises acceleration past the five-shadow-workout count
(four with snapshots under 24 hours) and the requirement to install the final
correction-stage physical-phone build before activation and wait at least a
day for its snapshot timeline. The controller will deliver that phone build
after the server release. Those gates are waived by owner decision, not passed
by evidence. Verification, fresh backup,
isolated rehearsal, the no-pending-outcomes check and the first real workout's
receipt/card/log agreement remain required. The original timing requirements
below remain the reference for the recorded waiver.

Before deployment, confirm with `OPERATOR_API_KEY` (section 5) that
`/health/report` has `overdueEnergy` and `energySnapshotStale` OK, and that the
rehearsal reports zero pending outcomes and `energyEvidence`. After deployment,
read back the serving policy with `fly config show -a ironroad` and
`sync.workoutXPFinalizationPolicy` in the operator's summary; record the actual
release and image, then observe the first real workout's tier receipt,
cached-Energy log and matching Home card. Only that evidence supports a live
acceptance claim.
The three rollback levers are recorded in **Cached Energy rollback levers**
below; returning new scores to neutral alone does not stop later checks.

Under `energyEvidence`, new workouts score immediately from
the newest account snapshot before the workout starts, rolled forward using
known debits and passive recovery. No usable reading or start time pays
provisional `1.00×`; it does not create a new 24-hour wait. Legacy pending
outcomes retain their original timeout path.

For seven days from the workout's start, phone attestations and the
five-minute server sweep can check cached or provisional scores in either
direction. Checks append history; the original score and terminal receipt
remain recorded. A downward check grants any floor credit needed to preserve
every previously shown skill level, including skills outside that workout.
`ENERGY_CHECKS_ENABLED` defaults to true and accepts `true`, `false`, `1` or
`0`; blank and unknown values fail boot. Disabling it stops the sweep and
removes open checks from phone challenges; an attestation for one returns
its current outcome without applying a check. It does not undo prior checks.

Implementation tests, a release rehearsal, deployment and observed phone
behaviour are separate gates. Before slice 5: prove on isolated dev a workout
scored from a snapshot, an upward phone check, a forced lower attestation
whose check is capped by a level floor, and a sweep correcting an
out-of-order workout. Record each receipt and log. The slice 4 iPhone build
must be installed on Ollie's physical phone at least a day before the
switch, with a real snapshot timeline. Slice 3 additionally requires five
real shadow workouts, at least four with a snapshot under 24 hours old.
After the authorised switch, observe the first real workout's tier receipt,
`Workout scored from cached Energy` log and matching Energy card. A test or
successful deployment alone proves none of these physical-phone gates.

Before a later production release, take the section 2 backup and rehearse v33
on a disposable copy using section 3. Do not enable the workout-only release
until reviewed S1/S2 scoring work and the remaining first-slice acceptance
checks pass. W1 alone is not the mini-app release and does not authorise a
production import, webhook reconfiguration or APNs enablement.

Newly terminalised receipts include the stored muscle-memory bonus and use the
same decayed totals as Stats. Energy `baseXP`/`awardedXP` and workout set detail
continue to describe the set trace; the separate bonus explains any difference
from the progression receipt. Existing frozen receipts retain their old copy.

### Scoring version

New Hevy workouts and new Apple Health activities are scored under version 9 while
the lifting outfits count, which they do unless `IRONROAD_GEAR_ENGINE` is `false`.
`IRONROAD_SCORING_VERSION` decides only what new Hevy workouts are scored under
without them. It accepts exactly `7` (default) or `8`; blank and every other value,
`9` included, fail boot. `game/deploy/fly.toml` says `8`, so switching the outfits off loses
nothing else. A workout already scored keeps the version stamped on it, through
edits and replays too, so changing either setting never moves XP already earned.

Version 8 adds three rules to version 7, and version 9 has them as well:

- a muscle more than ten levels below the lifting average earns at the average's
  rate until it catches up, and its page says so on a "Neglect bonus" line;
- exercises a player made in Hevy can earn XP;
- one set counts as at most 30 repetitions (a 90-second hold), or as many as the
  best ever already predicted at that weight, whichever is more. A warm-up counts
  as at most 30. Working sets in an exercise with no history are not limited.

They are frozen from the first workout stamped 8 or 9, which the release after
December's brings. The best still records the whole set, so going past the limit
pays nothing more that day and less in the sessions after it. The
[holds design](../superpowers/specs/2026-09-14-timed-holds-design.md), under
"Update, 22 December 2026", has the figures and the other choice.

Deploy the server first and release the app build the same day. Any earlier build,
December's included, does not know version 9, and its what-if editor shows 0 XP. The
XP paid and the server's own forecast are right throughout. The page of a muscle
that is far enough behind shows its line as soon as the new server starts, before
any new workout. The way back is in section 7, "Gear engine".

With the outfits off, Apple Health activities are scored under the version the phone
sends, which is 7 until an app build changes it. An outing recorded in both Hevy and
Apple Health is one activity, and it keeps the version of whichever record reached
the server first. So while the setting is 8, one that also feeds a muscle far behind
(a run, walk, hike, ride, row or swim) then earns the neglect bonus only when Hevy's
record came first. Neither order pays less than version 7 would. The forecast prices
one planned from Hevy as if Hevy's record will be first, so it can promise more than
is paid.

### Existing deployment sequence

Use a short no-workout maintenance window. The correct mixed-version order is
server schema/read compatibility first, then the iPhone writer, then Watch.

1. Complete preflight, baseline, snapshot and snapshot-backed rehearsal.
2. Ensure both `APP_WRITE_API_KEY` and `NOTIFICATION_WRITE_API_KEY` are staged
   before the new server boots. Generate independent random values of at least
   32 characters, each distinct from every other credential. Use the mode-600
   file procedure in `docs/operations/push-notifications.md`; it keeps both
   values out of shell history and process arguments. If staging only the
   app-write key during an earlier Energy-only release, the original procedure
   was:

   ```sh
   set +x
   read -rsp 'New APP_WRITE_API_KEY: ' ops_new_write_key; printf '\n'
   printf 'APP_WRITE_API_KEY=%s\n' "$ops_new_write_key" \
     | fly secrets import --stage -a ironroad
   unset ops_new_write_key
   fly secrets list -a ironroad
   ```

   This is a **PRODUCTION MUTATION**. The list must show the name as staged;
   only the digest is retained. Do not re-enable shell tracing in a terminal
   that still contains secret variables.

   Stage `OPERATOR_API_KEY` once, the same way. It opens the operator's summary
   and the two reports in section 9, and nothing else. It too must be a random
   value of at least 32 characters, distinct from every other credential, or the
   new server will not start:

   ```sh
   set +x
   read -rsp 'New OPERATOR_API_KEY: ' ops_new_operator_key; printf '\n'
   printf 'OPERATOR_API_KEY=%s\n' "$ops_new_operator_key" \
     | fly secrets import --stage -a ironroad
   unset ops_new_operator_key
   fly secrets list -a ironroad
   ```

   No phone or Watch holds this key, so it can be changed before any deploy. An
   image from before it ignores it.

3. **First non-root image only:** the new container runs as numeric UID/GID
   `10001:10001`, while an existing Fly mount keeps its old ownership instead
   of the image's `/data` ownership. During the maintenance window, while the
   existing root-running image still owns the only serving Machine, first
   inspect the dedicated volume without listing private filenames:

   ```sh
   fly ssh console -a ironroad --machine <literal-machine-id> \
     --command 'stat -c "%u:%g %a %n" /data /data/ironroad.sqlite /data/webhook-archive; find /data -xdev -printf "%U:%G\n" | sort | uniq -c'
   ```

   Confirm this is the literal `ironroad_data` mount from preflight, no ingest
   is active, and the pre-deploy snapshot is recorded. Then make the one-time
   ownership transition. `-xdev` prevents traversal outside that mounted
   filesystem and `chown -h` does not dereference symlinks:

   ```sh
   fly ssh console -a ironroad --machine <literal-machine-id> \
     --command 'find /data -xdev -exec chown -h 10001:10001 {} + && chmod 0700 /data'
   ```

   This is a **PRODUCTION MUTATION**. Do not substitute a variable, glob, or
   broader path. Before deploying, prove the database, archive and volume are
   usable under the exact future numeric identity:

   ```sh
   fly ssh console -a ironroad --machine <literal-machine-id> \
     --command 'setpriv --reuid=10001 --regid=10001 --clear-groups sh -c "test -r /data/ironroad.sqlite && test -w /data/ironroad.sqlite && test -r /data/webhook-archive && test -w /data/webhook-archive && test -x /data && test -w /data" && echo permissions-ok'
   ```

   Stop if `setpriv` is absent or `permissions-ok` is not printed; do not infer
   access from `stat` alone. Re-running the exact ownership transition is safe
   for this dedicated single-app volume, but it is not a normal per-deploy step.

4. **PRODUCTION MUTATION:** deploy exactly the image the boot check started, to
   the one serving Machine. A bare `fly deploy --config game/deploy/fly.toml` builds a fresh image that nobody
   has rehearsed, so copy the command `predeploy` prints instead of typing one:

   ```sh
   python3 tools/scripts/snapshot_rehearsal.py predeploy
   ```

   With Docker quit and the snapshot under 30 minutes old, it prints this under
   `TO DEPLOY NOW`:

   ```sh
   fly deploy --config game/deploy/fly.toml -a ironroad --image registry.fly.io/ironroad:rehearsed-<commit> \
     --only-machines <literal-serving-machine-id> --ha=false --strategy immediate
   ```

   Above it, `LATER, ONLY TO UNDO THE DEPLOY` says whether the previous server
   could be started again (section 7). If that paragraph holds a `fly deploy --config game/deploy/fly.toml`
   command, it is not the one to paste now: it would release the old server once
   more, and `predeploy` would fail until the release image is running. If that
   happens, run the command under `TO DEPLOY NOW`, within the time limit printed
   with it, then `predeploy` again.

   `immediate` accepts a brief outage and avoids trying to run two servers
   against one SQLite volume. At startup the server atomically applies the
   current registered ledger as needed. Leave `PUSH_ENABLED` as `game/deploy/fly.toml` has
   it: `false` would switch off every notification. Do not add a separate
   migration command and do not scale to two.

   Then run `predeploy` again until it passes. Only then is production known to
   run that image.

5. Run all server checks in the next section. If any fail, stop `make -C tools update-after-server`
   (Ctrl-C) if it is still running: it uploads the app once `predeploy` has passed, whatever
   you do to the server afterwards. Then execute the rollback decision tree before installing
   a new client.
6. On a normally signed physical iPhone, save the canonical server URL and
   existing read, app-write and notification-write keys in normal Settings.
   URL/read/notification-write transfer automatically to Watch, with the Watch's
   own narrow key; app-write and HealthKit sleep data remain on iPhone.
7. Open the app and verify serialized refresh without a request loop or
   `409`/`412` error. New `immediateNeutral` workouts already have their terminal
   1.00x outcome without a phone request. Existing `energyEvidence` rows retain
   their evidence/deadline behavior; never manually force an Energy tier.
8. Install/open the paired Watch build and verify automatic connection adoption,
   the revisioned Energy snapshot, Skills and Adventure Log. Verify fresh direct
   reads with the phone away after initial transfer, and one change: put a piece
   of gear on from the Watch and take it off again.
9. Complete one small real Hevy workout. Verify one debit, one terminal outcome
   under the stored policy and one append-only award. New immediate-neutral
   workouts do not require a pending-to-terminal phone submission. Equipment
   drops remain probabilistic; do not replay history to obtain one.

## 5. Post-deploy health, authentication and data checks

### Public and negative checks

These are **READ-ONLY** and contain no credentials:

```sh
curl -sS -o /dev/null -w 'health %{http_code}\n' \
  https://ironroad.fly.dev/health
curl -sS -o /dev/null -w 'skills without key %{http_code}\n' \
  https://ironroad.fly.dev/skills
curl -sS -o /dev/null -w 'equipment without key %{http_code}\n' \
  https://ironroad.fly.dev/equipment
curl -sS -o /dev/null -w 'energy without key %{http_code}\n' \
  'https://ironroad.fly.dev/energy/workout-debits?after=0&limit=1'
curl -sS -o /dev/null -w 'summary without key %{http_code}\n' \
  https://ironroad.fly.dev/operator/summary
```

Expected: `200`, then `401` four times. The last is `503` while Fly holds no
`OPERATOR_API_KEY`. `/health` is liveness only and deliberately does not call Hevy
or inspect personal data.

The `predeploy` run after a deploy makes these same reads itself, and checks that the
Machine's configuration has the settings of the rehearsed `game/deploy/fly.toml` and no others. A Fly
secret with the name of a setting would still win, and it cannot see that. It passes only
if all of this is right, and an app upload started with `make -C tools update-after-server` waits
for it.

### Authenticated read checks

Enter the operator's key silently (in `bash`, not zsh). The summary only reads,
and only `owner`'s record:

```sh
read -rsp 'OPERATOR_API_KEY: ' ops_operator_key; printf '\n'

printf 'Authorization: %s\n' "$ops_operator_key" \
  | curl -fsS --header @- https://ironroad.fly.dev/operator/summary \
  | jq .

printf 'Authorization: %s\n' "$ops_operator_key" \
  | curl -sS --header @- -o /dev/null -w 'health report %{http_code}\n' \
    https://ironroad.fly.dev/health/report

printf 'Authorization: %s\n' "$ops_operator_key" \
  | curl -sS --header @- https://ironroad.fly.dev/health/report \
  | jq '{status, signals: [.signals[] | select(.status != "ok" or .note) | {id, status, value, note}]}'

unset ops_operator_key
```

Expected from the summary:

- `skillCount` is 15 and `totalLevel` is no lower than baseline.
- `latestWorkout` is the baseline's, unless one has come in since.
- `equipment` lists what is owned and what is worn. It may be empty.
- `energyFeeds` counts the workout debits, and the XP challenges up to 100. A
  pending challenge during phone rollout is not itself a failure.
- `sync.configured` is true, and `sync.workoutXPFinalizationPolicy` is
  `WORKOUT_XP_FINALIZATION_POLICY` from `game/deploy/fly.toml`.
- `writeStoresReady` is true. `false` means this release started without a store
  that some write needs, so that write is answering `503`.

`401` means this is not the key Fly holds. `404` is an image from before the
summary. `503` is a server with no operator key (`fly secrets list` shows
whether it has one), or one that could not read its record (the log says why).
Until a server with the key is running, enter `READ_API_KEY` the same way and
read `/skills`, `/workouts`, `/equipment`, `/sync` and `/health/report` instead.

Expected from the report: `health report 200`. A `warn` still answers `200`;
`503` means at least one signal is `critical`. The second command lists every
signal that is not `ok` or has a note, and section 9 says what each one means.
Each signal is the worst any open account has, and a note that starts `For player`
gives the id when that is not `owner`.
Receipts from September and October 2026 show `503` for six workouts from
before the Hevy connection. The report now leaves those out and says so in a
note, so `503` is no longer the usual answer.

### Non-mutating write-key proof

Needed only when `APP_WRITE_API_KEY` is new or has changed (section 10), because
`writeStoresReady` covers the routes at every release. An authenticated,
intentionally malformed equipment body is rejected with `400` before it reaches
the store and therefore proves routing/authentication without equipping
anything:

```sh
read -rsp 'APP_WRITE_API_KEY: ' ops_write_key; printf '\n'
printf 'Authorization: %s\nContent-Type: application/json\n' "$ops_write_key" \
  | curl -sS --header @- -X PUT --data-binary '{' \
    -o /dev/null -w 'write auth %{http_code}\n' \
    https://ironroad.fly.dev/equipment/slots/weapon
unset ops_write_key
```

Expected: `400`. `401` means the client/Fly write keys differ; `404` means the
new route is not running; `503` means the equipment store was not wired.

Finally inspect:

```sh
fly status -a ironroad --deployment
fly checks list -a ironroad
fly machine list -a ironroad
fly releases -a ironroad --image
fly logs -a ironroad --no-tail
```

Record the new release/image, one healthy Machine and absence of the critical
patterns named in preflight.

## 6. Prove Hevy delivery and idempotency

Do not fabricate a production workout ID and do not use a historical workout to
fish for an equipment drop.

1. In Hevy, confirm the callback is exactly
   `https://ironroad.fly.dev/webhooks/hevy` and its Authorization value is the
   complete deployed `HEVY_WEBHOOK_SECRET` literal, including its existing
   `Bearer ` prefix. A Fly digest is an equality check, not a value to enter in
   Hevy. Use the verified production credential record; do not copy local `.env`
   or add/strip a prefix. Subscription success alone does not prove delivery.
2. Record `totalLevel`, `latestWorkout` and `energyFeeds` from the operator's
   summary (section 5).
3. Log and finish one short, recognisable real workout in Hevy.
4. Hevy should receive a prompt 2xx acknowledgement. Within normal processing
   time, `fly logs --no-tail` should contain `Workout scored` followed by
   `Workout ingested` for the same workout ID. Do not retain full logs publicly.
5. In the summary, `latestWorkout` should now be that ID and
   `energyFeeds.workoutDebits` one higher. The phone should show the workout
   once, and its page must reconcile set → exercise → workout XP. Under
   `immediateNeutral`, the terminal outcome exists without the phone; an older
   `energyEvidence` workout instead follows its retained evidence/deadline
   policy.
6. If Hevy permits a test redelivery, redeliver the same event once. Otherwise,
   wait for a natural retry only; do not create one through raw SQL. Expected
   log: `Duplicate workout delivery ignored`, with no new award, debit, set
   trace or equipment roll.

An accepted webhook followed by `Workout ingest failed` is not lost. The
five-minute worker retries failed rows, and startup recovery handles interrupted
in-flight rows. Investigate the dependency/configuration failure instead of
manually appending XP.

## 7. Rollback decision tree

### Going back to the previous server image

**First stop `make -C tools update-after-server`** (Ctrl-C) if it is still running, or it uploads
the new app for a server that is gone. Do not resume that run until the release image is
live again.

The rehearsal tries this before every deploy. Once the release image has
upgraded a copy of the snapshot, the boot check starts the image production was
running on a copy of the result, offline and with the same settings, then stops
it and checks the file. A passing `predeploy` says how that went, and so does
this, on the Mac that ran the rehearsal:

```sh
python3 tools/scripts/snapshot_rehearsal.py report --label <label>
```

`<label>` is the rehearsal you deployed; the commands `predeploy` prints carry
it. Without one, `report` answers for the rehearsal used last, and names it. The
answer never stops a deploy: a release may rightly be one-way.

**A release that only switches something on** (a change in `game/deploy/fly.toml`, perhaps with a
test, and none in the server's code) is a release like any other: `all` with a label of
its own, `freshsnapshot`, `predeploy`, the deploy, `predeploy`. Undoing it means putting
the old settings back, also when both use one image. So the rehearsal starts
production's image with the settings production has today, and the command has
`--config` with a file of them. It must say "its own settings, those of commit …". It
says NOT TESTED if production's settings are not exactly those of the commit its image
was built from, for example after a switch was turned off by hand. Any other release is
undone with the settings it brought.

- **PROVEN:** the old server starts on the upgraded database, stops cleanly, and
  leaves the migration ledger and the protected tables as they were. The exact
  command is printed. It is a **PRODUCTION MUTATION**: run it from the rehearsed
  checkout, whose `game/deploy/fly.toml` it uses, with Docker quit. Then repeat section 5, and
  run `predeploy` once more. It refuses, because production no longer runs the
  boot-checked image. That is expected, and it also holds back an app upload that is
  still waiting.
- **does NOT WORK:** the old server does not start, or it harms the copy. Deploy
  a forward fix. The only way back is the snapshot the line names ("Bad data or
  SQLite corruption is proven" below), which loses everything recorded after it.
  The fault can also be the Mac's, such as Docker running short of memory:
  `bootcheck` with the same label tests it again, on a fresh copy.
- **NOT TESTED:** treat it as not working. The line says why, how to test it,
  and which snapshot to count on until then. An old server that crashed in the
  emulator ("Signal 4", section 3) counts as not tested.

PROVEN and does NOT WORK first name the snapshot the old server was tried on.
The one to go back to is the newest that `predeploy` saw before the deploy. A
snapshot taken since then may hold the upgraded database: keep it as evidence,
but it is not a way back.

PROVEN is an answer about one snapshot. It does not show:

- that items, Energy, decay, outings and diaries are as they were: only
  workouts, XP and events are compared;
- how the old server would score later workouts, so check what the release
  changed in scoring first. **From a server that has the three-day rule (Energy
  readings over 72 hours old no longer set XP) to Server v41 or older, which
  does not, first set
  `ENERGY_CHECKS_ENABLED = "false"` in that checkout's `game/deploy/fly.toml`, and turn it
  back on with the release image.** Left on, the older server looks again at the
  last seven days' workouts, scores the ones that had no usable reading from the
  old one, and can take their XP down; the newer server does not put that back.
  While it is off, the iPhone's own checks wait too;
- anything switched off in the offline copy: Hevy, notifications and most timed
  jobs;
- whether the old server can read what the new one has written since the deploy.
  On [11 October](2026-10-11-energy-rules-v2-release.md), for example, a server
  from before Energy rules v2 could not read a v2 debit or a negative balance;
- how a newer phone or Watch build gets on with the old server. Once an iPhone
  build that sends bike rides is out, for example, a server from before the
  Cycling diary refuses each ride, and the phone never sends it again.

It counts for most in the first minutes after a deploy, and for less the longer
the new server has been running.

**Server v40 and older take an Energy reading from any device.** While one of them runs, do
not open Ironroad for the first time, or after reinstalling it, on an iPad or a second
iPhone: it finds no reading to carry on from, starts at 100, and later workouts are scored on
that. Before going forward again, ask which device keeps the Energy (section 3).

### Cached Energy rollback levers

Use the smallest applicable lever; these preserve the database:

1. Return **new** workouts to `1.00×`: set
   `WORKOUT_XP_FINALIZATION_POLICY = "immediateNeutral"` in `game/deploy/fly.toml` and
   deploy through the authorised release process. Read it back as
   `sync.workoutXPFinalizationPolicy` in the operator's summary (section 5);
   the phone card follows the same policy on its next poll. Previously cached
   workouts retain their current tier and remain eligible for checks.
2. Stop corrections: set `ENERGY_CHECKS_ENABLED = "false"` and deploy.
   The sweep stops and cached/provisional challenges disappear. Previously
   applied checks and floor credits remain. Lever 1 alone does not stop
   corrections to older workouts.
3. Roll back the image only within the existing forward-only compatibility
   boundaries below. v69–v71 are additive: a pre-snapshot image ignores
   snapshots, and a pre-check image reads the current multiplier but shows
   no check lines (a floor credit appears as a plain granted award). A
   pre-cached-scoring image interprets `energyEvidence` as the old waiting
   path, so pair that image rollback with lever 1. Record the exact image
   and its schema/scoring compatibility; additive migrations do not make
   any arbitrarily old image safe.

The Energy release is a **forward-only server compatibility boundary**. The
current server applies pending-as-zero and terminal rational multipliers when it
reads immutable base XP, and its lifecycle service finalises expired pending
rows at neutral `1.00x`. A pre-Energy image does neither. Although SQLite can
open the additive tables, that older code would expose pending base XP
immediately, ignore every Fresh/Low/Exhausted multiplier, and write new workouts
without an Energy outcome. “The old process starts” is therefore not evidence
that it is safe.

Once the canonical migration ledger contains `v8-equipment-drops`, or once any
workout has an Energy debit/outcome, **never attach a pre-Energy image to that
canonical volume**. Once it contains `v10-workout-outcomes-and-push`, never
attach a pre-v10 image: it could accept a new workout without its required
event shell. The normal recovery is a forward-fix image that knows every
migration in the ledger (section 3 shows how to ask an image for its list).
v12 to v16 are additive append-only logs (`skill_decay_event`,
`journey_spend`, `muscle_memory_event`, `derived_award`, `skill_pet`) beside
existing tables, so they do not reopen the v8/v10 boundaries above, but a
current image is still the target rather than one pinned at v11; an image
that predates v12, v13, v14, v15 or v16 simply serves without Atrophy, Move
Points, muscle memory, derived awards or skill pets, which has not been
exercised here and should not be assumed safe without checking. The only
older-image recovery is a maintenance restoration of a tested snapshot from
before that compatibility boundary, with explicit acceptance that every
canonical change after the snapshot will be lost.

### Gear engine: use the switch, not an older image

Lifting outfits count for XP by default (`it-lifting-outfits`). Workouts scored
while they do are stamped scoring version 9.

- To stop it, set `IRONROAD_GEAR_ENGINE = "false"` in `game/deploy/fly.toml` and deploy the
  same image. New workouts then score under `IRONROAD_SCORING_VERSION`: keep it at
  8, or players also lose the neglect bonus and XP for lifts they added to Hevy,
  and one very long set can earn a huge burst again.
  Workouts already scored keep their XP.
- Once any workout is stamped version 9, do not attach an image that predates it.
  That server refuses the version, so it cannot replay that player's history and
  scores nothing more for them. Check with:
  `SELECT COUNT(*) FROM workout_log WHERE scoring_version = 9;`
- The same goes for the rules that finds are rolled under. Each of these workouts
  saves which it used (`OutfitRules`, now 2). If a later release brings in rules 3,
  an image without them stops at the first workout that saved them.
- A saved outfit that the server can't read stops that player's scoring until it is
  repaired, as any other unreadable scoring input does. It never guesses the XP.
- `ironroad-server rescore --to 9` is refused. Workouts from before the deploy were
  lifted without outfits, so it would cut each to a quarter.

### Bonus weekends: stop them with the switch

Six surprise weekends a year pay 1.5 times the XP (`pr-bonus-weekends-on`). The
first start with `IRONROAD_BONUS_WEEKENDS = "true"` in `game/deploy/fly.toml` draws the dates
and keeps them. A workout counts if it starts or ends inside the weekend.

- To stop them, set it to `"false"` and deploy the same image. Workouts already
  paid the bonus keep it. Switching them on again brings back the same dates.
- To see whether one is running, look for `bonusWeekend` in `GET /skills`. The
  coming dates are only in the `bonus_weekend_schedule` table; reading it spoils
  the surprise.

### Comeback bonus, creatine shakes and Bonus XP Potions: stop them with their switches

Each has its own setting in `game/deploy/fly.toml` (`pr-comeback-shakes-on`). Set it to `"false"`
and deploy the same image. Workouts already paid keep what they earned.

- `IRONROAD_COMEBACK_BONUS`: no new session is doubled. One scored while it is off
  keeps its normal XP for good, even once the switch is on again.
- `IRONROAD_ITEM_MIXING`: whey and creatine stop dropping, and nothing can be mixed
  or drunk, potions included. What is in the bag stays, and a drink already taken
  waits until the switch is on again. Potions go on dropping, as they always have.
- After the first double or the first drink used, never run a server from before the
  [December 2026 release](2026-12-22-joint-release.md). It does not know about the
  extra, so the next time it works XP out it takes it off, and the player's total
  goes down. December's own server keeps the extra, but has no four-week limit on
  the comeback bonus. If you go back to it before any workout is stamped version 9
  ("Gear engine", above), set `IRONROAD_COMEBACK_BONUS` to `"false"` first.

### Whetstones: stop them with their switch

Set `IRONROAD_WHETSTONE` to `"false"` in `game/deploy/fly.toml` and deploy the same image
(`it-charged-items`). No session finds one and none can be used. One already at work
goes on paying until it is finished, and what was paid stays: it is granted XP, which
no rescore touches. Stones in the bag stay there.

- What is at work: `SELECT user_id, skill, level, charge, remaining FROM whetstone_use WHERE finished_at IS NULL`.
- What each session rolled, with its odds: `whetstone_roll`.
- Never run a server from before migration `v110` once a stone has been found or used.
  It does not know the item or the award.

### Gear that wears out: stop wear and repairs with their switch

Set `IRONROAD_GEAR_WEAR` to `"false"` in `game/deploy/fly.toml`, or take the line out, and deploy the
same image (`it-wear-switch`). It is the quick answer if wear goes wrong on a player's gear.

- **Off:** no session, sitting or fight wears anything. A repair is refused with
  `gear_repairs_stopped` and takes no Kinetics. A piece's page says "Repairs are stopped for
  now, and nothing wears out." and has no button; a broken piece on the Watch says the same.
- **Nothing already done changes.** Every piece keeps its number, a repair already paid for
  stands, and a broken piece stays off and stays broken. A phone that asks again about a
  repair it has already paid for still gets its answer.
- **On again** (`"true"`): wear goes on from where it stood. Sessions that arrived in between
  are not charged. One can be: an outing that was waiting to be called the same as another or
  separate, if the player answers "separate" only after the switch is on again.
- A value it does not know counts as off and is logged as an error. It never stops the server.
- To see what is worn: `SELECT user_id, item_id, source_kind, source_id, broke FROM gear_wear ORDER BY id`.

### The shop: shut unless its switch says otherwise

`IRONROAD_SHOP_OPEN` is not in `game/deploy/fly.toml`, which means shut: every trade is refused
with `shop_closed`, and no phone shows a way to the stall. It stays out until the world
opens and the shop's gear has pictures.

- Before opening it, add the shop's gear to `NextWearable.obtainable`: a test stops
  `game/deploy/fly.toml` turning the shop on without it. The gear still without a picture is in
  `game/tests/Allowlists/catalogue-art-gaps.txt`, and shows as a plain box.
- To shut an open shop, set it to `"false"` and deploy the same image. Nobody loses a
  Kinetic: what was bought and sold stands, and a phone that asks again about a trade
  already made still gets its answer.
- After the first trade, never run a server from before `v107-kinetics-ledger`. It
  does not know that anything was spent, so it shows, and would tell every phone, the
  balance from before.

### Train: take the tab away with its switch

`IRONROAD_TRAIN_PARTS` in `game/deploy/fly.toml` names the parts of Train that are on, with commas
between: `lift`, `run`, `watch`, `lockScreen`, `watchRun`, `machines`, `stretch`. A name the server
does not know stops it starting. It has been `"lift"` since the first look
(`sh-train-first-look`, 27 December 2026). Whatever it says, only the owner has any of it.

- To take the TRAIN tab away, set it to `""` and deploy the same image. The app asks
  `GET /train` each time it opens, so the tab goes at the next answer. It stays while a
  workout is open, and on a phone with no signal, which goes by the last answer it had.
- A lift already in the Log stays there and keeps its XP. One that is going, or saved
  and not sent, stays on its device with the tab. The server answers 503 to it, so the
  app waits and sends it once the part is on again.
- Build 3620 of app 0.2.0 only shows routines. The builds after it log lifts
  (`sh-train-log-iphone`), and need a server that says when the workout already in the
  Log ended, so the server goes out before the app.
- Apps before 0.2.0 never ask, and have no such tab.

### The three Health visitors: switch on, and stop them with their switch

`HEALTH_VISITORS_ENABLED` in `game/deploy/fly.toml` brings the Floating Llama, the Stoker and the Withy (id `willow`). Their
names and pictures are in the app since 29 December 2026 (`it-visitors-three-pictures`). It has nothing to do
with `ROADWARDEN_ENABLED`: neither changes what the other does.

**Before it goes on:** migration `v111-health-visitors` has run, and the app that players have is one
from this work or later. An older app never says it can judge them, so for that player nobody new comes.

**To switch on:** set it to `"true"` and deploy. Then, with the read key:

1. `GET /events` has `healthVisitors` with three names, each `false`.
2. Open Ironroad on an iPhone that reads recorded workouts. `stoker` and `willow` turn `true`.
   `floating_llama` turns `true` where Mindful Minutes is on.
3. `enabled`, which is the Roadwarden's, is what it was, and so is a visit of his that is under way.

**To stop them:** set it to `"false"` and deploy. A visit of theirs that is under way disappears from
every device at once, without a farewell, and cannot be finished while the switch is off. Nothing is
deleted: switched on again before it was due to leave, the visit is back, and a sitting done meanwhile
still answers it. Until that day it also still counts as the one visitor who may be here, so no other
comes in its place. Rewards already given stay in the bag.

An older server image ignores the new table, so going back to one is safe.

### Regions past the Lowlands: leave their switch off

`IRONROAD_REGION_TIERS` is not in `game/deploy/fly.toml`, so it is off. With it on, beating the
boss opens the next region (`wd-region-tiers`). Do not turn it on before the phone can
draw a region other than the Lowlands: a player who has won could then not walk at all.

- When it goes on, the server opens what earlier wins have earned, one player after
  another, while it is already answering. The log says how many once it is through.
- To go back, set it to `"false"` and deploy the same image. Everybody is in the
  Lowlands again, where they left it. The regions already opened are kept, and come
  back with the switch. Move Points spent in them stay spent.

### Going back from scoring version 8

This setting does nothing while the lifting outfits count, so switch those off first
("Gear engine", above). Then set `IRONROAD_SCORING_VERSION = "7"` in `game/deploy/fly.toml` and
deploy it with the image that is already running, through the authorised release
process. New workouts are scored under version 7 from then on. Workouts already
stamped 8 or 9 keep their version and their XP, and the "Neglect bonus" lines go.

The setting does not reach Apple Health activities. Once an app build sends 8, they
stay on version 8, with its neglect bonus, until a build sends 7 again.

Once any workout is stamped 8, **never go back to the server image of the
[December 2026 joint release](2026-12-22-joint-release.md)**, even where the
rehearsal says PROVEN. Its version 8 does not limit repetitions, so an edit or a
replay of such a workout would score it under different rules. An image older than
that does not know version 8 at all and cannot replay the workout.

### Server is unhealthy before migration completes

GRDB applies each migration transactionally. Do not repair the canonical file
by hand.

1. Capture `fly status`, checks and logs.
2. Create another volume snapshot before any recovery experiment.
3. Inspect a copy or isolated restore, not the live file, to establish the
   migration ledger and whether any `recovery_energy_xp_outcome` rows exist.
4. If the ledger is still exactly the pre-Energy v1-v3 set and no Energy-era
   score exists, a code-only rollback to the recorded pre-Energy image may use
   the unchanged canonical volume. Record that evidence before the mutation.
5. If the ledger has advanced beyond v3, or any Energy debit/outcome exists, do
   not start the pre-Energy image. Build and deploy a reviewed forward fix from
   the Energy baseline using `--ha=false --strategy immediate`.
6. If no forward fix can boot, enter maintenance and follow the tested restore
   path below: preserve the current volume, restore the verified pre-migration
   snapshot onto a new volume, and run the matching pre-Energy image only
   against that restored copy. Record and explicitly accept loss of every
   workout, award, Energy result, equipment change, and ingest-state transition
   newer than the snapshot.
7. Repeat public, negative-auth and authenticated baseline checks. For a forward
   fix, also prove Energy timeout and projected totals before reopening ingest.

### Server is healthy but phone/Watch behaviour is wrong

Do not restore the database or roll the server back to a pre-Energy image.
Restoring would discard legitimate post-snapshot workouts, while old server
code would misread the v8 Energy model or omit the v10 event boundary.

1. Stop distributing the new client build.
2. Leave the Energy-capable server running so pending rows retain their
   pending-as-zero projection and can reach the neutral timeout.
3. If server behaviour is implicated, first use the notification runbook's
   `PUSH_ENABLED=false` rollback. If code must change, deploy a reviewed
   forward fix based on the v10 server; do not deploy a pre-v10 image.
4. Reinstall the last signed iPhone/Watch build and restore its matching
   Keychain profile. **Not build 3609 or older once another device has kept the player's
   Energy, or once the newer app was deleted and installed again:** it cannot read the
   Energy file the newer one leaves, puts it aside and starts at 100. The query in
   section 3 shows whether any other device has sent a reading. Ship a fixed newer build
   instead.
5. Leave pending Energy rows alone. The Energy-capable server's neutral timeout
   is the safe old-client compatibility path; a pre-Energy server has no such
   service.

### Bad data or SQLite corruption is proven

Restoration is a last resort because it loses canonical changes after the
selected snapshot.

1. End ingest by scheduling a maintenance window and stopping the one serving
   Machine with its literal ID. This is a **PRODUCTION MUTATION** but reversible:

   ```sh
   fly machine stop <literal-serving-machine-id> -a ironroad \
     --signal SIGTERM --timeout 300
   ```

2. Snapshot the damaged volume for forensics. Never overwrite or destroy it.
3. Restore the candidate snapshot to a new volume and perform the isolated
   restore drill from section 3. Confirm integrity, migrations, baseline XP and
   the latest expected workout.
4. Select an image that is compatible with the restored snapshot's migration
   ledger: `--print-migrations` (section 3) must list every migration in it. An
   image that lists more applies those when it starts. Never pair the snapshot
   with the pre-Energy image. A snapshot from before `v86-accounts` has no account
   for `owner`, which the server makes from `READ_API_KEY` as it starts. If that
   secret has gone, because the shared keys are off, set it again first, to the read
   key the owner's iPhone last used.
5. **PRODUCTION MUTATION:** clone the stopped source configuration while
   explicitly attaching the tested restored volume. Keep it out of service
   discovery during validation:

   ```sh
   fly machine clone <literal-stopped-source-machine-id> -a ironroad \
     --attach-volume <literal-tested-restored-volume-id>:/data \
     --name ironroad-recovery --skip-dns-registration --detach
   fly machine update <literal-recovery-machine-id> -a ironroad \
     --image <literal-known-good-image-reference> \
     --skip-dns-registration --yes
   ```

   Confirm from `fly machine status --display-config` that exactly the restored
   volume is mounted at `/data`; stop immediately if Fly also created or
   attached an empty volume.
6. **PRODUCTION MUTATION:** the snapshot has brought back every account erased
   since it was taken. Before anything else, run `account-erase` on the recovery
   Machine again for each of them ([how](account-data.md#after-restoring-a-backup)).
   It has also brought back sign-ins that had ended and players who had been
   closed. Sign everyone out, take every Apple Account's link away and empty the
   waiting list, so that no old key or old player opens anything. The same command
   deletes every player's own Hevy key, because one of them may have been taken back
   since. Unset `HEVY_KEY_ENCRYPTION_KEY_BASE64` on the Machine until it has run, or
   the server reads Hevy with those keys as soon as it starts:

   ```sh
   fly ssh console -a ironroad --machine <literal-recovery-machine-id> \
     --command 'setpriv --reuid=10001 --regid=10001 --clear-groups /app/ironroad-server account-sign-out --all --unlink'
   ```

   Run it while sign-in is off too. It then finds nobody to sign out, but it ends
   every Watch key, and the snapshot may have brought back the key of a lost Watch.
   Each iPhone asks for a new one by itself, once its Watch has been refused. It also
   switches off notifications on every device until Ironroad is next opened there, so
   open it once on each after the restore. Do not promote the Machine if the command
   fails. A server older than the sign-in commands does
   not have it, and has no routes to sign in with either.

   Then validate Machine status, logs and local health through Fly's private
   access. After sign-off, promote that same replacement by updating it with
   `--skip-dns-registration=false`; do not start the stopped old writer.
7. If sign-in is on, everyone signs in again, Ollie first, and is matched to
   their own record with `let-in` in
   [`tools/scripts/player_accounts.py`](player-accounts.md#you-or-somebody-who-already-plays),
   answering that they already play. Ask each friend. A record that nobody claims
   may belong to somebody who had it erased after the backup was taken, so erase it.
8. Verify all endpoints, Hevy delivery and the physical phone before declaring
   recovery. Keep the stopped old Machine/volume and forensic snapshot until
   the incident review closes.

Never delete the old volume as part of restoration. Cleanup is a separate
change after the recovery point and post-snapshot data loss have been signed
off.

## 8. Backup retention and disk monitoring

### Cadence

- Fly scheduled snapshots: daily, retained 14 days.
- Manual snapshot: immediately before every migration, credential incident or
  data-repair attempt.
- Snapshot-backed restore rehearsal: quarterly and before a schema change with
  destructive SQL ("A whole rehearsal, once a quarter", above).
- Encrypted off-platform backup: weekly once automation exists; until then,
  create one during the quarterly drill and keep it on access-controlled,
  encrypted storage.

Record snapshot/backup ID, creation time, source release, byte size, integrity
result and latest included workout ID. Never record keys or raw workout bodies.

Keep the erase record beside it, off the server: the account ID and date of every
[erase](account-data.md#erase), and nothing else. A snapshot or backup made
before that date still holds the account, so restoring it means erasing it again.

### Capacity thresholds

**READ-ONLY**, weekly and before a deploy:

```sh
fly volumes show <literal-volume-id> -a ironroad
fly ssh console -a ironroad --machine <literal-machine-id> \
  --command 'df -h /data; du -sh /data/ironroad.sqlite* /data/webhook-archive 2>/dev/null || true'
```

- Warn at 70% filesystem use.
- Page/act at 85%.
- Do not deploy above 90%.
- Investigate unexpected WAL or archive growth before restarting.

Volume extension is one-way and is a **PRODUCTION MUTATION**. Snapshot first,
then use a literal larger size and verify `df` afterwards:

```sh
fly volumes extend <literal-volume-id> -a ironroad --size <literal-gigabytes>
```

The webhook archive contains only allowlisted `content-type`/`user-agent`
headers, never Authorization, but its body is whatever Hevy sent, so it may
identify a workout or the player. Any new file is an incident signal. Retain it
until the payload shape is understood and the workout is recovered, then retain
for 30 more days. An erase request overrides both waits: read the files and
delete that player's straight away. Reviewed archive deletion is deliberately
not automated here.

## 9. Monitoring and alert policy

Every five minutes the server builds the report that `GET /health/report`
serves, judged against the named thresholds in
`game/sources/IronroadServer/Monitoring.swift`. Unless a signal is `critical`, it
then calls one secret address at an outside **heartbeat service**, which stays
quiet while the calls arrive and sends Ollie an email when they stop. So a
stopped server, one that keeps restarting, a database that will not answer or
stays locked, and a critical signal all end in the same email, and nobody
outside needs a key. The call has no body, no key and nothing about a player or
a workout in it.

**This is off until the address is set.** Until then nobody is told anything.

### Turn the email on

1. Open an account with a free heartbeat service, sometimes sold as "cron
   monitoring". Any that gives you an `https://` address to call and emails you
   when the calls stop will do. healthchecks.io is one, and the button names
   below are its. Sign up with the email address the warnings should go to.
2. On its **Checks** page, click **Add Check**. Give it a name you will
   recognise in an email. Leave the schedule on **Simple**, set **Period** to 5
   minutes and **Grace Time** to 15 minutes, and click **Save**. The email then
   comes about 20 minutes after the last call. Do not set it lower: a restart
   begins the five-minute wait again, so a healthy server can go a little over
   ten minutes without calling.
3. Open the new check and copy the `https://` address under **How To Ping**.
   Treat it like a password: whoever has it can make a stopped server look well.
4. **PRODUCTION MUTATION:** give the address to the server. In Terminal:

   ```sh
   fly secrets import --stage -a ironroad
   ```

   It waits without saying so. Type `HEALTH_HEARTBEAT_URL=`, paste the address
   straight after the `=`, press Return, then Ctrl-D. Afterwards
   `fly secrets list -a ironroad` shows the name and a digest, never the address.
5. `--stage` leaves the running server alone, and the next release picks the
   address up. To have it sooner, run the command below, a **PRODUCTION
   MUTATION**. It restarts the running server with the image it already has, so
   expect a short outage. It also puts every other waiting secret live: if the
   list in step 4 shows another name as `Staged`, wait for the release instead.

   ```sh
   fly secrets deploy -a ironroad
   ```

### Check that it works

1. About six minutes after the server restarts with the address, the check goes
   from **New** to **Up**. If it does not, `fly logs -a ironroad` says why:
   - `HEALTH_HEARTBEAT_URL is not a complete https address`: the paste went
     wrong. The server runs normally without it. Repeat steps 3 to 5 above.
   - `Health heartbeat did not get through`: the reason is beside it. `status
     404` means no check has that address. `status 302` means you copied the
     address of the check's own page, not the one under **How To Ping**. For
     either, repeat steps 3 to 5 above. Logged once every six hours at most.
   - `Monitoring report is critical`: the calls are being held back, as they
     should be. Put right the signal it names.
2. Prove the email arrives, without touching the server. Paste the check's
   address into a browser, add `/fail` to the end and press Return. That is how
   healthchecks.io is told of a failure, so the check goes **Down** and the
   email should come within a few minutes. The server's next call turns it
   **Up** again. If nothing comes, look in spam, then on the **Integrations**
   page, which shows where emails go and has a **Test!** button.
   Do not test by shortening the times: a check that goes down because its
   times were changed sends nothing.

### Turn it off, or change the address

Remove the check first (**Remove**, on its page), or it will email you when the
calls stop. Then take the address away. This is a **PRODUCTION MUTATION**, and
it too waits for the next release or the command in step 5; until then the log
shows calls that did not get through, which does no harm:

```sh
fly secrets unset HEALTH_HEARTBEAT_URL --stage -a ironroad
```

To change the address, for instance because somebody else has seen it, make a
new check and do steps 3 to 5 above with its address. Remove the old check once
the new one is **Up**.

### When the email comes

Run the authenticated checks in section 5.

- **The report names a `critical` signal:** the list below says what it means.
  The log names it again every five minutes until it clears.
- **Every signal is `critical` and says `Could not gather monitoring
  measurements`:** the log line of that name gives the reason. `database is
  locked` means another command is still holding the database, and it clears when
  that command ends. Anything else is a fault in the database or its disk: go to
  section 11.
- **The report is well:** the server has recovered, or its calls are not getting
  out. Look for `Health heartbeat did not get through` in the log.
- **Nothing answers:** go to section 11.

What the email cannot tell you:

- **Which server is calling.** A recovery copy (section 7) has the same secrets,
  so it calls the same address, and the check stays up while either copy is
  well. During a recovery, go by the checks in section 5 instead.
- **Whether a phone can reach the server.** It shows the server can call out.
- **That something is at `warn`.** Those do not hold the calls back.
- **That the disk has stopped saving.** The server checks that the database is
  not locked, not that the disk keeps what it is given. A volume that has gone
  read-only shows within about a day, when `reconciliationStale` turns critical.

### Signals, and checks still made by hand

`GET /health/report` and `GET /reconciliation` open to `OPERATOR_API_KEY`,
entered as in section 5. The shared `READ_API_KEY` opens both as well until the
shared keys are turned off.

- `GET /health/report`: weekly, for `warn`. The checks marked **covered** below
  need making by hand only when the report itself cannot be reached.
- Fly Machine, check and volume state: weekly, and whenever the email comes.
- Log lines to look for: `critical`, `Workout ingest failed`, `Could not
  schedule failed workout retries`, `Could not finalize expired Energy XP`,
  `Could not run Energy checks`, `Energy re-estimate row failed`,
  `Cannot open the database`, and restart loops.
- `energySnapshotStale`: when this account scored a workout within 72 hours,
  warns at a snapshot evidence age of 72 hours and becomes critical at
  14 days, so a week away from the iPhone sends no email. An iPhone whose
  uploads have broken shows only as `warn` until then. A missing snapshot is
  immediately critical with a missing reading note; no recent scored workouts
  reports `ok`/null. Age comes from the newest `asOf`, never its
  upload/`receivedAt` time. Check the phone's write-key configuration,
  refresh/upload path, clock and fixed snapshot rejection reasons. Uploading
  an old reading cannot clear the warning.
- `energyProvisionalScores`: counts this account's **originally provisional
  cached-era** scores within seven days of initial scoring, warning at one.
  Five are critical only when the account has no reading at all, or none from
  the last 14 days; otherwise it stops at `warn` with the note `Energy
  readings have not stopped.` Later successful checks do not erase that count;
  historical neutral/timeout outcomes do not count. Inspect `Workout scored
  provisionally`'s fixed reason: `no snapshot`, `no start time` or `reading
  too old`. Restore the reading or investigate the missing start time.
  `reading too old` is normal when the iPhone was left at home or unopened for
  three days: the workout is paid ×1.00, and the iPhone can still correct it
  within seven days. Both signal windows include their exact boundary. The
  report takes the worst signal and responds `503` for critical, `200` for
  warn/ok.
- `webhookSilence`: days since a workout last came in and was processed,
  warning at five. At ten it is critical, unless Hevy itself shows the weeks
  were only quiet: reconciliation has completed a pass, `reconciliationStale`
  is OK, and no workout is unscored, failing or stuck. Then it stops at `warn`
  with the note `Hevy answered and holds nothing we missed.` A pass dated ahead
  of the server's clock proves nothing, and neither does one that could not read
  Hevy's answer, which counts as failed.
- `failedIngests` and `staleInFlight`: workouts that came in but failed, or
  have been in progress for over an hour. Each warns at one and is critical at
  five. Section 6 says what retries them.
- `unscoredWorkouts`: workouts Hevy holds that never scored, each counted once
  however often it is edited, warning at one and critical at three. Only one
  workout from before the Hevy connection is ever brought in, so the others
  are left out and the note says how many. One whose date is later moved past
  the connection in Hevy is brought in after all, so it counts.
- A player's own Hevy (every signal above but `webhookSilence`, which is only the
  owner's): the note names the account. `reconciliationStale` for anybody but the
  owner stops at `warn`. When the note says `Hevy does not take their key.`, their
  failed and unscored workouts stop at `warn` too: only that player can put it
  right, in the app. The server asks Hevy again once a day by itself.
- `deadLetterPushes`: notifications that failed for good in the last seven
  days, across every queue, warning at one and critical at five. A replaced or
  reinstalled phone or Watch retires its old address, which can lose several
  notices at once; they count as one. A device still in use registers again when
  its app is next opened, and each refusal after that counts once more.
  Every other failure counts singly. If the count keeps rising, read the reason
  in the log. After `Push delivery rejected as an invalid token`, check each
  device's environment and topic against
  [this table](push-notifications.md#secrets-and-topics). After `Push delivery was
  permanently rejected`, the reason beside it names the fault.
- Energy challenge age/count: hourly (**covered by `GET /health/report`'s
  `overdueEnergy` signal**). A challenge beyond its deadline should be
  finalized neutral by the server sweep; a growing overdue count is an
  incident.
- Volume use and archive count: daily; use the thresholds above (**covered
  by `GET /health/report`'s `filesystemUse` and `archiveCount` signals**).
- End-to-end real Hevy canary: after every deploy and at least monthly.
- `GET /reconciliation`: weekly. `reconciliationStale` (a `lastPassAt` that
  stops advancing) and `unscoredWorkouts` (still-unscored workouts right now,
  not merely ones seen unscored recently — fixer pass H2) are **covered by
  `GET /health/report`**; the service logs a warning on every Hevy error but
  never stops itself, so nothing else will page for it. **Not covered**: the
  route only latches on a workout still being unscored, so an edited or
  deleted workout that Hevy already rescored is invisible to it — reading the
  `revisions` list itself remains the only place to see edits and deletions,
  and is still worth the weekly look.

The current service has no durable log drain or metrics exporter. Adding those,
plus a backup job that exercises restore, remains a production-readiness task.

Energy shadow lines under `immediateNeutral` are observations, not XP awards
or evidence of multiplier enablement: `Energy shadow estimate` carries the
would-be `tier` (or `none`) and `snapshot_age_seconds`. Divide that age by
3,600 for hours. `Energy shadow estimate unavailable` means the observation
failed; the neutral score still commits. In evidence mode, `Workout scored
from cached Energy` reports actual tier, `snapshot_age_minutes`, rolled
`ticks` and `debits`; `Workout scored provisionally` reports a fixed reason.
For `reading too old` it adds two ages at the workout's start:
`reading_seconds_before_start`, the reading the estimate would have used, and
`newest_reading_seconds_before_start`, the iPhone's newest by then. They differ
only when newer readings were passed over for holding a re-priced workout's old
cost. If the newest is under 259,200 (72 hours), the iPhone is sending readings
and has not yet applied the new costs.
`Energy snapshot stored` reports disposition, evidence `age_seconds` and
`cursor_gap`; `Energy snapshot rejected` reports a fixed reason.
`Energy changed keeper` means another of a player's devices took over their
Energy, and `Energy snapshot kept elsewhere` that a device which does not keep
it was refused. Neither names a player or a device, and both are ordinary for
a player with two devices.
`Energy check applied` reports source, tier change, floored skills and floor
credit. Sweep pass/row failures carry fixed `error_class` values, never raw
database errors. Never add sleep facts, `storeInstanceID`, credentials or
raw Health payloads to log/monitor output. A provisional-count warning can
remain for seven days after recovery; a fresh evidence reading can clear
snapshot staleness on the next monitor poll.

### Copy workouts to the dev server

Off unless both settings below are on the live server. **Switching it on is
Ollie's decision and nobody else's**, because it widens who can read his
training: a copy of each of his Hevy workouts, with its title, notes and
weights, is kept on a second server, where whoever holds that server's keys can
read it. It also puts the key to the dev server's `/dev` routes on production.
Nothing on the dev server can reach production.

On the live server, `DEV_SERVER_URL` is `https://ironroad-dev.fly.dev` and
`DEV_SERVER_KEY` is the dev server's own `HEVY_WEBHOOK_SECRET`, whole, with any
`Bearer ` prefix. It is never production's.

1. **PRODUCTION MUTATION:** in Terminal, run the command below. It waits without
   saying so. Type `DEV_SERVER_URL=https://ironroad-dev.fly.dev` and press
   Return, type `DEV_SERVER_KEY=`, paste the key straight after the `=`, press
   Return, then Ctrl-D.

   ```sh
   fly secrets import --stage -a ironroad
   ```

2. The next release picks them up. Step 5 of "Turn the email on" says how to
   have them sooner, and what else that puts live.
3. `fly logs -a ironroad` then says one of these as the server starts:
   - `Each of the owner's workouts from Hevy is copied to the dev server once it
     is scored`: it is on.
   - `DEV_SERVER_URL must be a complete https address and DEV_SERVER_KEY must be
     set with it`: one is missing or the paste went wrong. The server runs
     normally and copies nothing.
4. After the next workout the log says `Forwarded a workout to the dev server`.
   `Could not forward a workout to the dev server` gives a reason beside it:
   `status 401` means the key is wrong. The workout itself is safe either way,
   and a copy is never tried twice.

To turn it off, a **PRODUCTION MUTATION** that also waits for the next release:

```sh
fly secrets unset DEV_SERVER_URL DEV_SERVER_KEY --stage -a ironroad
```

What was already copied stays on the dev server until its data is cleared. If
the dev server's `HEVY_WEBHOOK_SECRET` changes, change `DEV_SERVER_KEY` with it.

## 10. Credential rotation

All three auth values must remain distinct. The Watch receives the read and
notification-write credentials, and a narrow key of its own; the iPhone holds all
three credentials in its device-only Keychain; the Hevy API key and webhook secret
remain server-side.

A Watch's own key (`irw1_…`) is not a secret on Fly and is never typed. The server
makes it when the iPhone asks and keeps only its fingerprint, in `watch_key`
([the design](../superpowers/specs/2026-12-26-watch-key-design.md)). To end one: the
player turns off "Watch can make changes" in the iPhone's Settings, or an operator runs
`account-sign-out`, which also switches off notifications on every device of that player
until Ironroad is next opened there. If the iPhone is still connected and that switch is
on, it asks for a new key once the Watch tells it that the old one was refused.

To stop them all, set `WATCH_KEYS_ENABLED` to `"false"` in `game/deploy/fly.toml` and deploy. It
defaults to true and accepts `true`, `false`, `1` or `0`; blank and unknown values fail
boot. No new keys are made (404) and the ones there are get "try later" (503), so Watches
still read, keep the outings they have not sent and can change nothing. No key is ended:
the same ones work again once it is back on. To end them as well, run
`account-sign-out --all`, which also signs out every player who is signed in.

General rules:

1. Use a no-workout maintenance window and take a snapshot.
2. Disable shell tracing (`set +x`), generate/store the new value in the
   password manager, enter it silently, and use `fly secrets import --stage`
   over stdin. Never pass the value as `NAME=value` in an argument.
3. Record only the secret name and old/new Fly digests.
4. Deploy once, run negative and positive auth checks, then unset shell
   variables.
5. Revoke the old provider credential only after the new path is proven.

### Retiring the three shared keys

`READ_API_KEY`, `APP_WRITE_API_KEY` and `NOTIFICATION_WRITE_API_KEY` open the
owner's record to whoever holds them. Signing in with Apple replaces them. A device
still connected by key stops working the moment they go. **Ollie named the day: 29
December 2026**, before the iPhone and the Watch had signed in ("switch over now, and
the next time I open my iPhone and watch, I'll just sign in with Apple"). What they
had not sent stays on them until then.

Before the day:

1. On each iPhone, iPad and Watch of Ollie's, open Settings, Connection. It has to
   say "Signed in with Apple". On one that does not, sign in there now.
2. **READ-ONLY:** run [`account-list`](account-data.md#before-either-command). For
   `owner` it says when a shared key was last used. That should be before the last
   device signed in. A later use that nobody can explain is a reason to go sooner,
   not to wait.
3. Put the live `READ_API_KEY` in the password manager. Restoring an old snapshot
   can need it (section 7).

On the day:

1. **PRODUCTION MUTATION:** set `IRONROAD_SHARED_KEYS` to `"false"` in `game/deploy/fly.toml`
   and release as usual. The way back is `"true"` on the same image, as long as the
   three secrets are still there.
2. Open Ironroad on every device. If one is shut out, sign in with Apple there.
3. **PRODUCTION MUTATION:** choose `sign-out` for `owner` in
   `python3 tools/scripts/player_accounts.py`, and sign in again on each device. That ends
   anything that had registered with a shared key, and proves the way in without one.
4. After a week with no trouble, unset the three Fly secrets. Take Prod out of
   `Secrets/worlds.json`, so that the next app build has no live key inside it.
5. In a later app release, let typed keys and setup codes connect to the test server
   only.

These stop working against the live server. Point them at the test server or retire
them: `tools/connection/setup_code.py`, `tools/scripts/verify-notifications.sh`,
`tools/qa/skill_ledger_probe.py` and `tools/art/logged_exercises.py`
(`tools/scripts/list_exercises_without_art.py` asks the live server much the same without a
key). `tools/scripts/snapshot_rehearsal.py` makes keys of its own for its copy and goes on
working. The checks in section 5 that send a key need one from a signed-in device,
or the test server.

### `READ_API_KEY` or `APP_WRITE_API_KEY`

**Do not change `READ_API_KEY` once the owner's Apple Account is linked.**
[`account-list`](account-data.md#before-either-command) says "Apple Account: linked"
beside `owner`. If it says "not linked" but names a sign-in, one was linked before, and
that counts too. `APP_WRITE_API_KEY` names nothing and can still be changed.

A device keeps everything of the owner's under a name, workouts it has not sent
included. One connected with the shared keys makes that name from `READ_API_KEY`
itself. One that is signed in is given it by the server, from the tag on the owner's
account. Until an Apple Account is linked the tag follows the key at each start of the
server, so the two agree. After that it never changes again. A new key then means:

- A device still on the shared keys keeps its things under a new name. It looks as if
  it had just been installed, and what it had not sent waits under the old name.
- A signed-in device notices nothing.
- Signing in with Apple on that device brings the old name back, with all that was
  left there. What it kept under the new name is then taken for somebody else's and
  cleared, after a question if any of it was still to be sent. A Watch cannot ask: it
  keeps that, but under a name that nobody will use again.

Do this instead, in this order:

1. On every iPhone, iPad and Watch, open Ironroad with a signal and wait until the last
   workout finished on it is in the Log. App versions 56 and 57 can lose part of a run
   (its distance every ten seconds, or its line in the diary) if its sending is refused
   halfway, so nothing may be on its way when a key stops working.
2. On each one that does not say "Signed in with Apple" in Settings, Connection, sign in
   there. The key has not changed yet, so its name stays the same and it keeps everything.
3. Turn the shared keys off: [the steps above](#retiring-the-three-shared-keys). No key
   opens the owner's record from then on, so one that has got out is worth nothing. A
   device that was missed is shut out, but nothing on it is renamed: sign in with Apple
   there and it goes on where it was.

If a key has got out and there is no time for steps 1 and 2, do step 3 first and sign in
on each device afterwards. That is still better than a new key.

If the key has been changed already, sign in with Apple on every device that was on the
shared keys, before anything is done on it. Or stage the old value again and deploy.
The server says so as it starts, for as long as the shared keys are on. It is a warning
only, and the server runs as usual:

> READ_API_KEY has changed since the owner's Apple Account was linked.

A rehearsal on a copy says it every time, because it makes keys of its own. There it
means nothing.

The rest of this section is for `APP_WRITE_API_KEY`, and for `READ_API_KEY` while no
Apple Account is linked. Even then a new `READ_API_KEY` renames what each device keeps,
so do step 1 above first. The server supports one value for each, so rotation has a
brief client cutover window:

1. Prepare a signed iPhone build/profile ready to receive both new values.
2. Stage the new Fly secret and deploy.
3. Immediately save the new profile in iPhone Settings and verify automatic
   Watch adoption. URL/read/notification-write transfer; app-write stays on
   iPhone. Do not enter credentials on Watch. A new `APP_WRITE_API_KEY` also ends
   the Watch's own key; the iPhone asks for another as soon as it has the new value.
4. Prove authenticated reads and the malformed-body `400` write check.
5. If the client cannot be updated, stage the old value again and redeploy. With the old
   `READ_API_KEY` the old name comes back too.

Dual-key overlap is not implemented. If zero-downtime rotation becomes a
requirement, add bounded previous/current key support before the next rotation.

### `APPLE_SIGN_IN_KEY_ID` and `APPLE_SIGN_IN_PRIVATE_KEY_BASE64`

Used for one thing: when a player deletes their account in the app, the server asks
Apple to forget them as well. **Optional.** Without them everything else is deleted
all the same, and the phone tells the player how to take Ironroad off their Apple
Account by hand. Set both or neither: the server refuses to start with one, or
without `APNS_TEAM_ID`.

1. In the Apple Developer portal, under Keys, make a key with **Sign in with Apple**
   switched on for `uk.co.ollie.ironroad`. It is not the notifications key. Apple
   lets it be downloaded once.
2. Stage both values over stdin as the general rules above say, the key as base64
   (`base64 < AuthKey_*.p8 | tr -d '\n'`), and deploy.
3. Prove it on the test server with a made-up player and an Apple Account that can be
   spared: after the deletion, Ironroad is gone from Settings, Sign in with Apple.

### `HEVY_API_KEY`

To run with no Hevy for the owner, set `IRONROAD_HEVY` to `false` and deploy: neither
this key nor `HEVY_WEBHOOK_SECRET` is then needed or used. The exercises come
from Ironroad's own list, which every start puts in the database, and records
stand on what has been counted. A key that is only refused needs nothing done
to the list, the scoring or the records. Players' own keys do not depend on this
setting: they are read for as long as `HEVY_KEY_ENCRYPTION_KEY_BASE64` is set.

1. Create the replacement in Hevy without revoking the old key if the provider
   permits overlap.
2. Stage/deploy the new Fly value.
3. Complete the real Hevy delivery proof.
4. Revoke the old key. If overlap is unavailable, do the same steps back-to-
   back during a no-workout window and watch failed-ingest retries.

### `HEVY_KEY_ENCRYPTION_KEY_BASE64`

What each player's own Hevy key is sealed with before it goes into the database.
The owner's Hevy key is not one of them: it stays in `HEVY_API_KEY`. Without this
secret the server takes nobody's key, and the app shows no place to give one.

**Set it only once Apple has answered** whether asking a player for a Hevy key is
allowed (App Review Guideline 5.1.1(v)). From then on anybody who is let in can give one.

1. Make the value with `openssl rand -base64 32`, straight into the password
   manager. The practice and rehearsal servers must never have it.
2. Stage and deploy it as the general rules say. The server does not start if the
   value is not exactly 32 bytes in base64, and names the variable, never the value.
3. Every player who has given a key can be seen with `account-list`, which says
   `own Hevy: connected` or `refused`.

To switch it all off, unset the secret and deploy. Kept keys stay sealed, nobody's
Hevy but the owner's is read, and it carries on where it left off when the same
value is back.

A new value opens none of the keys kept under the old one. Hevy is not asked with
them, and each player sees that they have to give their key again. Lifts they do
before then count once they have. Keep the old value until you are sure: it is the
only way back. If the old value has leaked, change it and ask each player to make a
new key at `hevy.com/settings?developer` as well.

### `HEVY_WEBHOOK_SECRET`

Only one value is accepted, and Hevy and Fly must match exactly, including any
`Bearer ` prefix.

1. Choose a no-workout window and record the last accepted workout.
2. Stage the new Fly value.
3. Change the Hevy webhook Authorization value and immediately deploy the staged
   Fly secret. The mismatch window must be as short as possible.
4. Complete a real test workout and verify the expected two log messages.
5. On failure, restore the old value on both sides; do not weaken or disable
   webhook authentication.

## 11. Incident checks

### `/health` is down

1. Check Fly status, health checks, Machine state and recent releases.
2. Look for boot configuration, database-open, migration, memory or disk errors.
3. Confirm the volume is attached at `/data` and capacity is below 85%.
4. Snapshot before any restart or recovery deployment if the database opened at
   all.
5. Prefer a schema-compatible forward fix. Never deploy a pre-Energy image
   against a v8/Energy-era canonical volume or a pre-v10 image against a v10
   volume; use the section 7 decision tree if restoration is being considered.

### Reads return `401`

1. Confirm the app URL and that the request sends the read key, not the webhook
   or write key. If `IRONROAD_SHARED_KEYS` is `"false"`, no shared key opens
   anything: sign in with Apple on that device.
2. Compare the Fly digest with the password-manager version through a staged
   re-import; never reveal either value.
3. Check whether a rotation deployed before the physical client was updated.
4. Do not reuse one credential to make the error disappear.

### Hevy accepted a webhook but XP does not appear

1. Search logs by workout ID for ingest, scoring and ledger messages.
2. `Workout ingest failed` should be retried every five minutes. Check Hevy API
   availability/key before restarting.
3. If the body was unparseable, preserve the archive file; inspect it only in a
   private environment and update the decoder before an authorised replay.
4. If `XP written but ledger not updated` appears, do not replay manually;
   startup recovery repairs the ledger against the award sentinel.
5. Never insert or update `xp_event` by hand.

### Workout exists but XP looks missing or reduced

1. Read `/workouts/{id}` and check its Energy outcome. Base XP is immutable;
   displayed effective XP may be pending or multiplied by the terminal tier.
2. Check `/energy/xp-challenges` and phone connectivity. Let the neutral timeout
   handle unavailable evidence.
3. Reconcile set attributions to exercise and workout totals. If they disagree,
   preserve the database and release ID and treat it as a code incident.
4. Do not manufacture correction events or Energy attestations.

### Ironbound Barbell does not appear

1. Confirm `/equipment` is authenticated and healthy.
2. The item is unique and probabilistic; no drop is the common valid result.
3. A successful drop stays hidden while its source workout's Energy outcome is
   pending. Finalize normally from iPhone or wait for neutral timeout.
4. Retries do not reroll, and historical workouts do not receive new rolls.
5. Do not add an `equipment_drop` row manually.

### Disk pressure or suspected corruption

1. Stop new releases, inspect `df`, main/WAL sizes and archive count.
2. At 85%+, snapshot and extend the volume before attempting maintenance.
3. For I/O errors or corruption, stop the serving Machine, snapshot the damaged
   volume and rehearse recovery on a new volume. Never run repair SQL against
   the only canonical copy.

## 12. Activity scoring rollout

Stage 5's own switch-on, in order. `ScoringVersion.current` moves from v5 to
v6 and `ACTIVITY_SCORING_ENABLED` moves from its default `false` to `true` in
the same deploy (`game/deploy/fly.toml`); every earlier workout and award keeps its
stamped version and replays unchanged (`historicalVersionsRemainStable`).

1. **Confirm the deployed image is stage 4 or later, the rollback floor.**
   `ironroad-server --print-migrations` must list at least
   `v59-activity-awards`, `v60-activity-revision-and-settlement` and
   `v61-activity-energy` (stages 2–4's own migrations; `v62-diaries` is
   already live, landed separately with the diaries feature — only
   `v64-activity-revision-related-id` and `v65-activity-correction-operation`
   land with this stage — renumbered from v63/v64 to v64/v65 because
   `v63-diary-tier-push`, the diary/whole-diary lock-screen push notice
   tables, merged to master first and takes that slot). An image that
   predates `v59-activity-awards` cannot read an `activity` row once one
   exists — never deploy older than this floor from the moment stage 5
   ships, whatever the flag says.
2. **Rehearse on a private copy of the production database** (per
   `docs/operations/qa-rig.md`'s "Activity correction rehearsal"): run the
   new image's migrations against the copy, replay from scratch, and compare
   `/skills` totals before and after. Expected: identical — nothing carries
   a v6 stamp yet, since replay never re-scores existing evidence.
3. **Install the phone build first.** It queues Health workouts for
   `POST /activities/health`; the still-deployed stage-4 server answers 503
   (the flag is off) and the phone keeps them queued, byte for byte, to send
   once the server is upgraded. This order is the one that matters: it is
   the only one where no Health workout is ever paid as a legacy derived
   award while the server is still paying the same activity's Hevy row
   under the old route — the one double-pay window stage 4 identified.
4. **Deploy the server image** with `ScoringVersion.current == .v6` and
   `ACTIVITY_SCORING_ENABLED = "true"`. Check: a Hevy webhook for a workout
   whose row founds an activity does so; the phone's queued Health workouts
   arrive and link to it or found their own.
5. **Run the one previewed correction for the 19 September row.**
   `ironroad-server activity-correction preview --workout incident
   --exercise 4` (the real production Hevy workout id for that session, not
   literally `incident` — that name is this repository's own test fixture
   for the same shape). Ollie reads the printed JSON: expected base
   Conditioning 700, back/hamstrings/core 231 each, `secondaryEffects` read
   "none: settled waived, so no drops, pets, clue scrolls, Kinetics or
   notices". Review fix (findings 1(b)/4, PR #228, 28 Sep 2026):
   `creditedXPBySkill` is now the correction's real figure at its actual 19
   September placement, from a dry-run replay that preview always rolls
   back — not an approximation read from today's levels, and it now matches
   exactly what `apply` goes on to credit. Read `knockOnXPBySkill` too: any
   skill listed there is a *different*, later session whose own level
   multiplier the backpay raises (expected under replay-based backpay, not
   a bug) — confirm each entry names a workout Ollie recognises training
   that skill after 19 September before applying. Then
   `ironroad-server activity-correction apply --workout <id> --exercise 4
   --digest <the printed digest> --operation
   activity-correction-2026-09-19-row`. Check the corrected row's receipt
   on the phone (owner decision: it reads as measured, credited, and
   corrected once, with no finds — the correction settles waived).
6. **Post-deploy checks.** Phone and Watch receipts show the same credited
   figures for one activity (`receiptSurfacesAgree`); a deliberately
   repeated Health workout (the phone resubmitting after a reinstall, say)
   shows once in the Adventure Log, not twice.
   1. **Settlement.** `ACTIVITY_SETTLEMENT_INTERVAL_SECONDS` is unset
      (defaults to 300 seconds) or positive in `game/deploy/fly.toml`. An activity's
      receipt shows its finds as soon as it is recorded (Ollie, 15 October
      2026: no waiting time), unless its Hevy workout is still waiting for
      its Energy result. A Hevy row's finds appear inside that workout's own
      entry, never as a separate Adventure Log row (owner decision 6).
7. **Rollback.** The only safe lever is **redeploying the image that was
   live before this deploy** (`ScoringVersion.current` at v5) — whichever
   Fly release that was at the time, not a fixed version number this
   runbook could go stale naming. Do not set
   `ACTIVITY_SCORING_ENABLED = "false"` on the stage-5 image by itself: with
   `current` still `.v6`, that trips `ServerComposition.build`'s own
   `activityScoringVersionAheadOfFlag` guard (PR #187 review finding 15,
   which exists precisely to stop a flag/version mismatch from serving) and
   the Machine crash-loops instead of rolling back. Redeploying the prior
   image changes both together, so the guard never fires; it does not touch
   already-founded activities or their revisions, which keep replaying
   exactly as scored under their own stamped version. Never deploy an image
   older than the stage-4 floor in step 1 once any `activity` row exists:
   it cannot read the table at all.

## Maintenance record template

```text
Window (UTC):
Operator / authorisation:
Git commit or tag:
Previous Fly release + image:
New Fly release + image:
Serving Machine ID:
Canonical volume ID / size / use:
Volume ownership 10001:10001 / permissions-ok proof:
Pre-deploy snapshot ID / timestamp:
Rehearsal label, volume + isolated Machine IDs:
Migration ledger verified, last migration:
integrity_check / foreign_key_check:
Going back to the previous image (PROVEN / does NOT WORK / NOT TESTED):
Baseline total level / latest workout ID:
Post-deploy total level / latest workout ID:
Public 200 + negative 401 checks:
Operator's summary (skills, equipment, Energy feeds, sync, write stores):
Write-key malformed-body 400 check, if that key is new or changed:
Physical iPhone + paired Watch proof:
Real Hevy workout + duplicate/idempotency proof:
Recovery image / compatible migration ledger / snapshot selected:
Post-snapshot loss explicitly accepted (if restoring):
Incidents / follow-up tasks:
```
