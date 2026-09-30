# Releasing Apple Health results parity — 23 September 2026

Roadmap node `pl-health-results-release`. This releases stage 1 of
`nt-source-neutral-outcomes` ([PR #120](https://github.com/OlliePage/ironroad/pull/120)):
an Apple Health session gets the same result, congratulations, result
notification, inbox entry, Kinetics and reward rolls as a Hevy workout. It also
releases the history naming from [PR #118](https://github.com/OlliePage/ironroad/pull/118).
The feature, its tests and its Linux run are recorded in
[the qualification note](2026-09-22-health-results-parity-qualification.md).

## What changes in the database

This deploy is expected to carry two migrations. `v41-decay-digest` merged on
20 September and has not been deployed since the 19 September release, whose
ledger ended at `v40-decay-pause` [ASSUMPTION: no deploy since 19 September;
the rehearsal receipt's `appended_migrations` shows the truth]. The second
migration, `v42-health-outcome-source`, rebuilds `game_event`, the table behind
the result card, so that a result can come from Apple Health: it copies every
row into a new table, drops the old one and renames the new one.

The rehearsal checks that this rebuild keeps every row. The migration helper
now protects `game_event` by row count and a hash of every row's content. It
also protects each table with a foreign key to `game_event` by row count:
`game_event_skill_award`, `game_event_presentation`,
`game_event_progression`, `event_receipt`, `push_delivery` and
`workout_level_up_notice`, plus any other child table it finds in the copy.
No result is created by the migration. The production runbook asks for a
rehearsal against a real copy of the live database before any migration ships,
and nothing is deployed until it passes.

## 1. Rehearse on a snapshot (your laptop, allow about an hour and a half)

The script and the migration-helper changes it relies on are on
[PR #128](https://github.com/OlliePage/ironroad/pull/128), merged on 23
September. The build/cache switch in the command below comes from
[PR #145](https://github.com/OlliePage/ironroad/pull/145), so the order is:

1. Merge PR #145.
2. On the laptop (the Mac that has `fly` signed in to the ironroad app), in
   `~/Developer/ironroad` with master checked out, run `git pull`.
3. Start Docker, then run:

```sh
cd ~/Developer/ironroad
python3 scripts/snapshot_rehearsal.py all --build-work-root "$PWD/.git/snapshot-rehearsal-build"
```

That command selects the laptop’s local-storage exception. On the SSD machine,
use its external checkout and the verified SSD build root. Both the snapshot
workflow and migration helper accept checkout and build paths containing spaces;
paths are passed as individual process arguments.

Add `--preapprove-rehearsal` to answer up front, as "yes", every one of the
script's confirmation prompts that acts only on a snapshot, a newly created
rehearsal volume or Machine, or a boot-check image push to the registry —
instead of stopping for each in turn. Each such prompt still prints its usual
warning line, followed by a line saying it was pre-approved, and the action
plus a timestamp is recorded in that rehearsal's `state.json` so the run stays
auditable after the fact. Anything that could change the serving Machine, its
volume, its image, or deploy metadata still asks, and this script has no such
prompts today — the flag only ever answers on isolated, reversible steps.
Every automated safety check (the predeploy checks, the snapshot age limit,
the digest checks, the Docker checks) still runs and can still stop the run on
its own, and the handful of identifier prompts the script reads back from you
are not confirmations, so they still ask regardless of the flag. The flag
applies only to the run it is given on — it is never saved, so resuming a
rehearsal later needs it again — and the `fly deploy` command itself is still
only ever printed at the end, for you to run yourself; the script does not run
it. Without `--preapprove-rehearsal`, nothing about the prompts changes.

`--build-work-root` says where the rehearse step's Swift builds and caches go.
Without it the script uses its default on the 2 TB SSD, which the laptop does
not have, and it stops at the local checks rather than build on the internal
drive unasked. The path above was chosen because it is:

- absolute and on the laptop's own disk, which the laptop exception allows;
- inside the repository, next to `.git/ironroad-rehearsals/`, where the
  database copies and receipt already live, so one place holds the whole
  rehearsal;
- outside the working tree, so the clean-checkout check and `git status` never
  see it;
- not under `/tmp`, so a failed attempt's build survives a restart for
  inspection, like its copy and log.

Each attempt builds into its own folder there: allow about 6 GiB free (the
script refuses less) and expect about 4 GiB per attempt, as measured on the
laptop on 23 September. The script saves the path, so resumed and later
attempts reuse it without the switch. After a release is accepted, review only
that accepted attempt’s recorded `work_dir` for cleanup. First confirm no process
or other attempt uses its resolved path and preserve any unique evidence.
Keep unresolved attempts and every other release label. Retain small logs and
receipts for at least 90 days; do not delete the shared build root.

Before it creates anything on Fly, the script checks these local requirements on the
laptop:

- `swift` and `sqlite3` run;
- the checkout is clean and on `origin/master`:
  - no uncommitted changes to tracked files;
  - no untracked or git-ignored files among the build inputs (`Sources`,
    `Tests`, `scripts` and the like), except tool caches such as
    `scripts/__pycache__/`, which nothing builds or copies;
- the build/cache root is absolute, writable and has at least 6 GiB free (a
  root on the 2 TB SSD must also pass that drive's mount, identity and
  writability checks); it is not checked again once this commit's rehearsal
  has passed;
- Docker is running.

It checks the git tree again right after you answer the registry-push prompt,
so the image is built from exactly the rehearsed commit.

If any of these fails, it stops without a snapshot, volume or Machine
existing. It also looks at where Docker keeps its disk. If that disk appears to
be on the internal drive, it prints a warning, because your storage rule puts
it on the 2 TB SSD, but it carries on. The pull and the two boots add a few
hundred megabytes there.

Most of the time goes on waiting for builds. The rehearse step runs the
database test suite and two Swift builds, which can take 10 to 30 minutes on
a cold build. The boot check then builds the release image on Fly's remote
builder, pulls it, and boots it twice under amd64 emulation. That step alone
may take 20 to 40 minutes. The Fly steps take a few minutes each, mostly while
the snapshot completes and the Machine starts. Output streams as it arrives,
so a long step shows progress rather than silence.

The script prints every command before it runs it. It stops and asks you to
type `yes` before each change it makes:

| Step | What it does | Touches the live server? |
|---|---|---|
| inventory | Finds the serving Machine through the `ironroad_data` volume it is attached to. Records its exact image digest, the release version and the volume's snapshot retention | Reads only |
| snapshot | Takes a Fly snapshot of the data volume, finds the new snapshot by comparing listings from before and after, and waits for it to complete | Adds a snapshot. The database is not changed |
| restore | Creates a volume from that snapshot, then a separate Machine that runs only `sleep`, from the serving image's digest. Checks the Machine mounts only that volume, has no services and no deploy metadata, and is not the serving Machine | Two new billable resources. The serving Machine and its volume are untouched |
| fetch | Re-checks the separate Machine's isolation. If it is stopped (after an interrupted run), it starts it again, after a `yes`. It waits for the Machine to start, then downloads the three database files into a new numbered folder. The `/data` listing is filtered to those filenames | Reads the separate Machine's volume. May start the separate Machine. The serving Machine is untouched |
| stop | Re-checks isolation, stops the separate Machine and waits until Fly reports it stopped | Stops the separate Machine only |
| rehearse | Makes a fresh copy of the download for this attempt and applies every migration to it | No |
| bootcheck | Builds this commit on Fly's remote builder with `fly deploy --build-only` and pushes it to the app's registry. Before and after the build it reads the newest release and the serving Machine's image; if either changed, it stops with a warning that a deploy may have happened. It then pulls the image for linux/amd64 and boots it twice with Docker against a second, unmigrated copy of the snapshot. The boots run offline with push and discovery disabled and disposable credentials | Adds an image to the app's registry. The check before and after confirms that no release or Machine changed |
| report | Prints the receipt, the verdict and the next commands | No |

"Deploy metadata" means two labels, `fly_process_group` and
`fly_platform_version`, that `fly deploy` puts on the Machines it manages. A
Machine without them is "unmanaged": `fly deploy` leaves it alone.

The boot check is the 19 September standard. The rehearse step applies the
migrations with macOS SQLite 3.51, but production runs the container's older
SQLite. Migration v7 once passed on the Mac and failed in exactly that gap.
The boot check makes the release image apply the migrations itself, inside the
container, to real data. It also runs `fly auth docker` and `docker pull`,
after asking you. These write a registry login to `~/.docker/config.json` and
download the image. The boot containers, the pulled image and the registry
image are kept, not removed. Only `--skip-bootcheck` bypasses this step, and
the report then says "Boot check NOT RUN" and "Ready to deploy: no".

**If the boot check fails only on `protected_tables_unchanged`,** stop and ask
for a review before deploying. The server's Energy timeout sweep and decay
evaluator run at boot, as they do in production, and they could legitimately
change a protected row, for example by finalising an expired Energy result.
That would be expected behaviour rather than damage from the migration, but
the script cannot tell the two apart. Do not deploy until someone has read the
boot log and the changed table named in the message.

**When the boot check has passed,** run `docker logout registry.fly.io` to
remove the registry login it added. On 19 September the login was removed the
same way.

If anything fails, the script stops, says why, and prints the exact command
to resume. Completed steps are skipped. Before each create, the script writes
down that it is about to create something. It then looks for an existing
resource and adopts exactly one match instead of creating another:

- For a snapshot, it only accepts one that appeared after the request.
- For a volume, it matches the rehearsal name and this run's snapshot.
- For a Machine, it matches any Machine mounting the rehearsal volume.

If a create command fails or times out after Fly acted, the next run adopts
what was made. If the script finds more than one match, it stops and asks you
to decide. Each rehearsal attempt and each boot check uses a fresh copy and
its own log, in `attempts/attempt-N/` and `bootcheck-N/`. A failed attempt's
copy is kept for inspection and never reused.

Without `--label`, the script resumes the most recent rehearsal that has not
yet been verified after deploy, so a run that crosses midnight does not start
a second set. It says which label it chose and how long ago that rehearsal
started. If it started more than 48 hours ago, the script asks you to type
`yes` before resuming it. Every command it prints for you to
run next includes `--label`. The commands below show `--label <label>`; use
the label the script printed. To check progress at any time, run
`python3 scripts/snapshot_rehearsal.py status --label <label>`.

The downloaded database, the copies and the receipt stay in the repository's
shared Git directory, under `ironroad-rehearsals/<label>/`, readable only by
you. They are never put in the working tree.

The rehearsal has passed when the report says all three of the following:

- **`Rehearsal PASSED`.** The migration helper accepted the ledger, and the
  integrity and foreign-key checks are clean. `xp_event` has the same row count
  and XP total. `game_event` has the same row count and content hash, and every
  other protected table, including each child of `game_event`, has the same row
  count. If sqlite3 cannot produce the content hash, the check stops rather
  than passing without it.
- **`Boot check PASSED`.** Both boots listened and shut down cleanly, and after
  each one the ledger matched the rehearsal. The integrity and foreign-key checks
  were clean, and the protected tables were unchanged.
- **`Ready to deploy: yes`.**

## 2. Deploy the server (after the rehearsal passes)

Section 7 of the runbook rolls back to the pre-deploy snapshot, and anything
recorded after that snapshot would be lost. The deploy must therefore follow a
snapshot closely. On 19 September the gap was 12 minutes. `predeploy` enforces
a limit of 30 minutes.

1. Follow section 1 of `production-runbook.md` (preflight and baseline) exactly
   as for the 19 September release.
2. Quit Docker. `fly deploy --image` may look for the image in the local Docker
   first. If it finds the copy the boot check pulled, it could push that copy
   again under a different digest, and production would then not run the image
   that was checked. Quitting Docker deletes nothing. Removing the local image
   instead would also do. `predeploy` refuses to pass while Docker is running
   and still holds the image.
3. Run `python3 scripts/snapshot_rehearsal.py freshsnapshot --label <label>`
   unless the newest snapshot is under 30 minutes old. Each run takes a new
   snapshot and adds it to the receipt's list, so running it again after an
   interruption does not reuse an old one.
4. Run `python3 scripts/snapshot_rehearsal.py predeploy --label <label>`. It is
   read-only and tells from the release history that the deploy has not
   happened yet. It must pass, which means all of the following:
   - the separate rehearsal Machine is stopped and unmanaged;
   - no other non-serving Machine carries deploy metadata;
   - the boot check passed;
   - the newest snapshot is no more than 30 minutes old;
   - Docker is not holding the image.

   It records each older rehearsal Machine's image and the release it belongs
   to. Only when every check passes does it print the deploy command, with the
   clock time by which to run it ("deploy before HH:MM local time"), 30
   minutes after the newest snapshot. If that time passes, run `freshsnapshot`
   and `predeploy` again.

   If the release history or the Machine listing lacks the release version or
   the serving image digest, `predeploy` stops rather than guess whether a
   deploy has happened.
5. Deploy with the command `predeploy` printed. It has this shape:
   `fly deploy -a ironroad --image registry.fly.io/ironroad:<boot-check tag> --only-machines <serving Machine ID> --ha=false --strategy immediate`.
   This is the runbook's section 4 command, plus two flags:
   - `--image` deploys the boot-checked image. It names the tag the boot check
     pushed, not the digest: on 25 September flyctl v0.4.107 turned a digest
     reference into `ironroad@sha256:X@sha256:X` and Fly refused it as an
     invalid image identifier. Step 6 proves the serving Machine runs the
     boot-checked digest;
   - `--only-machines` updates only the serving Machine, as the 9 September note
     recommended (`2026-09-09-workout-slice-release.md:351`).

   `predeploy` checks that your flyctl lists `--only-machines` in
   `fly deploy --help`. If it does not, the printed command leaves the flag out
   and says so. No flyctl version is recorded for the 13 or 19 September
   deploys, which used the command without this flag.
6. `--strategy immediate` returns before the new server has finished its
   migrations. Wait, then run
   `python3 scripts/snapshot_rehearsal.py predeploy --label <label>` again.
   It sees a newer release or a changed serving image, and checks the deploy.
   It fails, and asks you to run it again in a minute, until the serving
   Machine's health checks pass. It also fails if the listing shows no health
   checks at all, since `fly.toml` defines one on `/health`. It passes only
   when all of the following hold:
   - the serving Machine runs the boot-checked digest;
   - the newest release shows that digest, or the tag the boot check pushed it
     under;
   - the Machine is started with passing health checks;
   - the rehearsal Machine and the older stopped Machines kept their images.

   If the only failing check is the newest release's image, and the serving
   Machine does run the boot-checked digest, stop and ask for a review. Do not
   roll back: production runs the checked image, and the release record may
   simply name it in a form the script did not expect.

   If `fly deploy` had rewritten any of those Machines, this run names it. Stop
   and inspect it before anything else. The two runs are also the evidence of
   whether a deploy touches Machines it does not manage. The runbook recorded
   two older stopped rehearsal Machines, and if their images still belong to
   releases before v11, the 19 September deploy left them alone.
7. Confirm the migration ledger. The runtime image has no `sqlite3`, and the
   runbook forbids copying the live database file, so the ledger cannot be read
   directly without another snapshot restore. When the post-deploy `predeploy`
   passes, it prints the proof instead. Production runs the boot-checked image,
   whose registered ledger ends in `v42-health-outcome-source`. The server
   applies every registered migration before it opens its listener
   (`Sources/IronroadPersistence/Database.swift:18`), and it exits if that
   fails. A passing health check on that image therefore means the production
   ledger ends in v42. The next quarterly restore drill reads it directly.
8. Follow section 5 (post-deploy checks). Stored XP must match the baseline.

Destroying the rehearsal Machine and its volume is a separate cleanup, done
after the release is signed off.

### If the server has to be rolled back

The tested way back is section 7 of the runbook: restore the pre-deploy
snapshot to a new volume. That loses everything recorded after the snapshot,
which is why the deploy must follow it closely.

The code suggests a code-only rollback to the previous image would probably
work, but it has not been proved. The previous image is the 19 September
release, whose ledger ends at v40. Three things point that way:

- GRDB applies only registered migrations that are missing. It does not refuse
  a database that has migrations it does not know unless
  `eraseDatabaseOnSchemaChange` is set, and Ironroad does not set it
  (`Sources/IronroadPersistence/Database.swift:18`). The old server would
  therefore open a database already at v42.
- `WorkoutOutcomeSource` has included `healthKit` since the outcome contract was
  first written (commit `c7dacf15`). The old code decodes a `healthKit` row when
  it reads a result.
- The old finaliser looks rows up with `source = 'hevy'`, so it would skip a
  Health row rather than misread it.

No boot of the old image against a v42 copy has been run, so treat this as
unproven. Health sessions recorded while the old server runs would get no
result. Section 7 prefers a forward fix.

## 3. Update the phone and Watch

Before running `make update`, compare the PRs merged since the previous release receipt
against `Apps/Shared/releases.json` and add any missing "What's new" lines (see
`CLAUDE.md`, "Release log (What's new)"); if this release includes the Fly deploy above,
set that day's entry's `"label"` to `"Server vN"`.

Run `make update`. The phone gets the new history naming and the corrected
Adventure Log panel. The Watch gets the corrected text for a Health session.
`make update` itself also warns, without failing, if it finds app commits since
`releases.json` was last touched — treat that as a prompt to double-check the line above,
not as a substitute for it.

## 4. Acceptance on your devices

Record a short mindful session on the Watch. Within a minute or so you should
receive the Prayer congratulations, if a level was gained, and the result
notification. The session should also appear in the inbox on both devices,
with the meditating-figure marker in Prayer's history. Mindful sessions
recorded before this release will stay silent.

## What has and has not been tested

Nothing in this document has run against Fly. Every run of the script so far
used a stand-in for `fly` on the Mac mini. That stand-in imitates the output
shapes the review expected, including snapshot output that is not JSON, a
snapshot that is pending before it completes, and a Machine that is starting
before it starts. It is not evidence of what real `flyctl` prints. **Your first
run is the first contact with flyctl's actual output.** The script is written
to stop, rather than guess, when that output differs from what it expects.
Examples: a snapshot status it does not recognise, a listing without a digest,
or more than one candidate resource.

On 23 September the stand-in exercised inventory, snapshot, restore, fetch
and stop, including:

- declining at a prompt;
- resuming, and adopting an existing volume instead of creating one;
- a Machine run that failed after creating the Machine;
- the checks that refuse a Machine with deploy metadata or the serving
  Machine's ID.

The second round of checks, after the second safety review, ran the whole
flow in a small scratch repository without a space in its path. It covered:

- the local checks stopping `all` and `snapshot` before any Fly call;
- the default label resuming an unfinished rehearsal;
- `freshsnapshot` taking a new snapshot every time;
- `predeploy` failing on a snapshot over 30 minutes old, and while Docker
  still held the image;
- the post-deploy `predeploy` failing on unhealthy checks or a different
  digest, and passing on the boot-checked one;
- a build-only push that changed the release, which stopped the boot check
  and every later step.

In that scratch repository, a stub replaced the migration helper and a
stand-in replaced Docker. These checks tested the script's own logic. They
did not run Swift, a real image or Docker, because the Mac mini has no Docker
running and its own checkout path has a space in it. The helper's new
hash check was tested directly with sqlite3. The earlier dry run on the same
day did pass the helper's 22 database tests on the merged code.

Later on 23 September the migration helper from PR #145 ran for real on the
laptop, with Swift 6.4 and the build/cache root on local disk. It applied the
migrations to synthetic databases: a fresh one, a v40 one upgraded to
`v48-lamp-spend`, and a closed-WAL repeat. Every seeded row was unchanged.
Before two fixes, every laptop rehearsal would have stopped at the rehearse
step: the laptop's Swift needed the native build system, and master's tests did
not compile there. The test fix is
[PR #159](https://github.com/OlliePage/ironroad/pull/159)'s; PR #145 carries
byte-identical copies of its two test files, so either can merge first. See
[the portability record](2026-09-23-migration-rehearsal-portability.md). That
run did not use `fly`, Docker or a real snapshot.

## Receipts

The rehearsal, deployment and device results will be added below as each step
completes.

### 25 September release receipt

Released from the M5 Mac mini with Ollie's go-ahead, using the SSD checkout
`Development/Worktrees/ironroad/release-0925` at master `73b5ad28`. The release
carried every merge since the 19 September release (Fly v11), not only this
note's Health work: migrations `v41-decay-digest` through `v54-coins-retired`.

| Step | Result |
|---|---|
| Rehearsal label | `0925b` (label `2026-09-25` was abandoned: its rehearsal volume `vol_42k5e59peg33z794` sat on a Fly host with no capacity for a Machine) |
| Rehearsal snapshot | `vs_Dg571lzxDKKgIw31PwDpw`, 07:31 UTC |
| Rehearsal | attempt 2 passed: applied through `v54-coins-retired`; integrity, foreign keys, protected row counts, XP sum and `game_event` unchanged |
| Boot check | passed twice on `registry.fly.io/ironroad@sha256:8c3324f434b3da3ace87fb7ccb291a262239c7eb9fd367ba91e843164a3a3cc1` |
| Pre-deploy snapshot (rollback point) | `vs_91PmAJ0Vz771fzbjRlZz`, 10:20:51 UTC |
| Deploy | 10:23 UTC, `fly deploy --image registry.fly.io/ironroad:rehearsed-73b5ad285106 --only-machines 7811d23eb2e278 --ha=false --strategy immediate`; release **v12** |
| Post-deploy `predeploy` | passed: serving Machine runs the boot-checked digest, health checks passing, other Machines unchanged |
| Public checks | `/health` 200; `/skills` and `/skills/biceps/ledger` without a key 401 |
| Authenticated baseline | not run: the read key is not on the M5 Mac mini; the rehearsal's XP-sum check stands in, and Ollie confirmed his levels and the exercise pictures on the phone |
| iPhone | 0.1.0 (2686) installed 10:25 UTC; the updater's version read-back returned no apps, so Ollie's on-device check is the verification |
| Watch | not installed: not yet paired with the M5 Mac mini |

Three script faults found and fixed on the way:
[PR #179](https://github.com/OlliePage/ironroad/pull/179) (flyctl v0.4.107
doubles a digest image reference; the rehearsal Machine and deploy now use the
tag and verify the digest) and
[PR #180](https://github.com/OlliePage/ironroad/pull/180) (the migration parser
missed `v9-user-scoping`, registered across two lines). The third was the
9 September backup-drill Machine `48e4527f24e328` still carrying
`fly_process_group`; with Ollie's approval only that metadata key was removed
through the Machines API, leaving the Machine and its volume intact.

Left for a reviewed cleanup: rehearsal Machine `8d96055fe37578` with volume
`vol_rnznegykoxglg18r`, the stranded volume `vol_42k5e59peg33z794`, and the
older stopped Machines.

### 27 September release receipt

Released from the M5 Mac mini with Ollie's go-ahead, using the SSD checkout
`Development/Worktrees/ironroad/release-0927` at master `c75a7479`. It carried
the day's merges: pets on the phone (PR #155), the sealed reward in the workout
result (PR #158), quiet hours (PR #165) and damage from the weapon's lifting
skills, fight rules v3 (PR #150). New migrations since v12:
`v51-device-time-zone`, `v55-outcome-sealed-reward` and
`v56-quiet-hours-silent-push`.

| Step | Result |
|---|---|
| Rehearsal label | `0927` |
| Rehearsal snapshot | `vs_5PbmaMzQ1xxPUNY4VzKlQ`, 15:25 UTC |
| Rehearsal | attempt 1 passed at 15:44 UTC, through `v56-quiet-hours-silent-push` |
| Boot check | passed on `registry.fly.io/ironroad@sha256:049ddd7cde7f64ffbac4981a4c56799386cae33d6639a05af3cab35fde8fb18c` |
| Pre-deploy snapshot (rollback point) | `vs_2Y2mL14JwxxYCx1KY8bwx`, 16:08:11 UTC, retained 14 days |
| Deploy | run by Ollie from the Terminal panel: `fly deploy -a ironroad --image registry.fly.io/ironroad:rehearsed-c75a74794904 --only-machines 7811d23eb2e278 --ha=false --strategy immediate`; release **v13** |
| Post-deploy `predeploy` | passed at 16:14 UTC: serving Machine runs the boot-checked digest; the other Machines kept their images |
| Public checks | `/health` 200; `/skills` without a key 401 |
| iPhone | 0.1.0 (2825) installed 16:41 UTC and confirmed from the device's install record (PR #184): the iPhone's app list comes back empty on this Mac, so the version read-back is unavailable. The "Ironroad updated" notice was not sent: this Mac has no `push-config.json` yet |
| Watch | not installed: not paired with the M5 Mac mini |

The pre-approval option from PR #183 (`--preapprove-rehearsal`) arrived after
this rehearsal had started, so each confirmation was typed by hand. Later
releases can pass it to `all` and `freshsnapshot`.

Left for a reviewed cleanup: rehearsal Machine `845142f2433508` with volume
`vol_vjy39p9nlqzp0wov`, plus the machines listed on 25 September.

### 27 September late release receipt (v17)

Released from the M5 Mac mini with Ollie's go-ahead, from the SSD checkout
`Development/Worktrees/ironroad/release-0927b` at master `5b43a157`. It
carried the lifetime-counts re-scan (PR #205, migration
`v58-lift-history-rescan`) on top of v16, which already carried personal
records (PR #122, `v57-lift-history`).

| Step | Result |
|---|---|
| Rehearsal label | `0927-lh`. A first run under `0927b` reused another session's state, recorded v13 as the serving release and so refused `predeploy` once v14–v16 existed; it changed nothing but a snapshot (`vs_1G0mNKMBRAAGsZ3LDwKpl`). Pick an unused label. |
| Rehearsal snapshot | `vs_RjvZbX7nGeejckwKlaoQA`, 22:30 UTC |
| Rehearsal | attempt 1 passed, through `v58-lift-history-rescan`; integrity, foreign keys, protected rows and XP sum unchanged |
| Boot check | passed on `registry.fly.io/ironroad@sha256:64d98cd8f3a263a6840f3c4be5c090f3acd40bc21228f450bb9fb7d49c8c0a3a`. The first pull of the tag, seconds after Depot's push (which also logged `error releasing builder: deadline_exceeded`), answered "not found"; the tag resolved a minute later and the resumed run passed |
| Pre-deploy snapshot (rollback point) | `vs_Dg571lzxDKKgIkgBJLvQ6`, 22:45:11 UTC, retained 14 days |
| Deploy | `fly deploy -a ironroad --image registry.fly.io/ironroad:rehearsed-5b43a1576f20 --only-machines 7811d23eb2e278 --ha=false --strategy immediate`; release **v17** |
| Post-deploy `predeploy` | passed: serving Machine runs the boot-checked digest; ledger ends in `v58-lift-history-rescan` |
| Public checks | `/health` 200; `/skills` without a key 401 |

Left for a reviewed cleanup: rehearsal Machines `6839329c297e68` (volume
`vol_vz836zk9p36wykqv`) and `84ed547f20e658` (volume `vol_vdel1q521ylzj6w4`).
