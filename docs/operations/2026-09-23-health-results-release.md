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

Run this on the Mac that has `fly` signed in to the ironroad app (the laptop),
from the repository root at `~/Developer/ironroad`, on an up-to-date master with
Docker running. The local step imports the server's database code through the
Swift REPL, which cannot handle a folder path containing a space, so it cannot
run from a checkout on the "2TB SSD_Storage" drive:

```sh
python3 scripts/snapshot_rehearsal.py all
```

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
| fetch | Waits for the separate Machine to start, re-checks its isolation, then downloads the three database files into a new numbered folder. The `/data` listing is filtered to those filenames | Reads only |
| stop | Re-checks isolation, stops the separate Machine and waits until Fly reports it stopped | Stops the separate Machine only |
| rehearse | Refuses a checkout with uncommitted changes, or a HEAD that is not on `origin/master`. Makes a fresh copy of the download for this attempt and applies every migration to it | No |
| bootcheck | Builds this commit on Fly's remote builder and pushes it to the app's registry without deploying. Pulls it for linux/amd64 and boots it twice with Docker against a second, unmigrated copy of the snapshot. The boots run offline with push and discovery disabled and disposable credentials | Adds an image to the app's registry. No Machine or release changes |
| report | Prints the receipt, the verdict and the exact deploy command | No |

The boot check is the 19 September standard. The rehearse step applies the
migrations with macOS SQLite 3.51, but production runs the container's older
SQLite. Migration v7 once passed on the Mac and failed in exactly that gap.
The boot check makes the release image apply the migrations itself, inside the
container, to real data. It also runs `fly auth docker` and `docker pull`,
after asking you. These write a registry login to `~/.docker/config.json`
and download the image. The boot containers,
the pulled image and the registry image are kept, not removed. Only
`--skip-bootcheck` bypasses this step, and the report then says "Boot check
NOT RUN" and "Ready to deploy: no".

If anything fails, the script stops and says why. Run the same command again
to resume, and completed steps are skipped. Before each create, the script
writes down that it is about to create something. It then looks for an existing
resource and adopts exactly one match instead of creating another:

- For a snapshot, it only accepts one that appeared after the request.
- For a volume, it matches the rehearsal name and this run's snapshot.
- For a Machine, it matches any Machine mounting the rehearsal volume.

If a create command fails or times out after Fly acted, the next run adopts
what was made. If the script finds more than one match, it stops and asks you
to decide. Each rehearsal attempt and each boot check uses a fresh copy and
its own log, in `attempts/attempt-N/` and `bootcheck-N/`. A failed attempt's
copy is kept for inspection and never reused. To resume on a later day, pass
`--label <the first day's date>`; otherwise a new day starts a new set. To check
progress at any time, run `python3 scripts/snapshot_rehearsal.py status`.

The downloaded database, the copies and the receipt stay in the repository's
shared Git directory, under `ironroad-rehearsals/<label>/`, readable only by
you. They are never put in the working tree.

The rehearsal has passed when the report says all three of the following:

- **`Rehearsal PASSED`.** The migration helper accepted the ledger, and the
  integrity and foreign-key checks are clean. `xp_event` has the same row count
  and XP total. `game_event` has the same row count and content hash, and every
  other protected table, including each child of `game_event`, has the same row
  count.
- **`Boot check PASSED`.** Both boots listened and shut down cleanly, and after
  each one the ledger matched the rehearsal. The integrity and foreign-key checks
  were clean, and the protected tables were unchanged.
- **`Ready to deploy: yes`.**

## 2. Deploy the server (after the rehearsal passes)

**Deploy in the same sitting as the snapshot.** Section 7 of the runbook rolls
back to the pre-deploy snapshot, and anything recorded after that snapshot
would be lost. On 19 September the gap between snapshot and deploy was 12
minutes. If the deploy is not in the same maintenance window as the rehearsal
snapshot, run `python3 scripts/snapshot_rehearsal.py freshsnapshot` immediately
before `fly deploy`. It takes and records a new section 2 snapshot the same
careful way.

1. Follow section 1 of `production-runbook.md` (preflight and baseline) exactly
   as for the 19 September release.
2. Run `python3 scripts/snapshot_rehearsal.py predeploy`. This is read-only. It
   must pass, which means:
   - the separate rehearsal Machine is stopped, with no services and no
     `fly_process_group` or `fly_platform_version` metadata, so `fly deploy`
     treats it as unmanaged;
   - no other non-serving Machine carries that metadata.
   It also records each older rehearsal Machine's image and which release that
   image belongs to, and it prints the snapshot's age.
3. Deploy the image the boot check tested, using the command the report prints:
   `fly deploy -a ironroad --image registry.fly.io/ironroad@sha256:<digest> --ha=false --strategy immediate`.
   This is the runbook's section 4 command with `--image` added, so production
   runs exactly the image that booted twice on your data.
4. Run `python3 scripts/snapshot_rehearsal.py predeploy` again. It compares
   against the first run. The rehearsal Machine and the older stopped Machines
   must keep their images. If `fly deploy` had rewritten any of them, this run
   fails and names the Machine. Stop and inspect it before anything else. The
   two runs are also the evidence of whether a deploy touches Machines it does
   not manage. The runbook recorded two older stopped rehearsal Machines, and if
   their images still belong to releases before v11, the 19 September deploy
   left them alone.
5. Follow section 5 (post-deploy checks). The migration ledger must end in
   `v42-health-outcome-source`, and stored XP must match the baseline.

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

Run `make update`. The phone gets the new history naming and the corrected
Adventure Log panel. The Watch gets the corrected text for a Health session.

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

The rehearse and boot-check steps ran only in a small scratch repository, with
a stub in place of the migration helper and a stand-in for Docker. That tested
that each attempt gets a fresh copy, the git checks, the boot-check commands
and its failure paths. It did not run Swift, a real image or Docker, because
the Mac mini has no Docker running and its checkout path has a space in it.
The earlier dry run on the same day did pass the helper's 22 database tests on
the merged code.

## Receipts

The rehearsal, deployment and device results will be added below as each step
completes.
