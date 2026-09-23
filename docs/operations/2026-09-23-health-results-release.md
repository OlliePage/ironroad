# Releasing Apple Health results parity — 23 September 2026

Roadmap node `pl-health-results-release`. This releases stage 1 of
`nt-source-neutral-outcomes` ([PR #120](https://github.com/OlliePage/ironroad/pull/120)):
an Apple Health session gets the same result, congratulations, result
notification, inbox entry, Kinetics and reward rolls as a Hevy workout. It also
releases the history naming from [PR #118](https://github.com/OlliePage/ironroad/pull/118).
The feature, its tests and its Linux run are recorded in
[the qualification note](2026-09-22-health-results-parity-qualification.md).

This release adds one database change, `v42-health-outcome-source`. It rebuilds
the table behind the result card so that a result can come from Apple Health.
Every existing row is kept, and no result is created. The production runbook
asks for a rehearsal against a real copy of the live database before any
migration ships. The rehearsal is the first step below, and nothing is deployed
until it passes.

## 1. Rehearse on a snapshot (your laptop, about fifteen minutes)

Run this on the Mac that has `fly` signed in to the ironroad app (the laptop),
from the repository root at `~/Developer/ironroad`, on an up-to-date master. The
local step imports the server's database code through the Swift REPL, which cannot
handle a folder path containing a space, so it cannot run from a checkout on the
"2TB SSD_Storage" drive:

```sh
python3 scripts/snapshot_rehearsal.py all
```

The script prints every command before it runs it. It stops and asks you to
type `yes` before each of the four changes it makes on Fly:

| Step | What it does | Touches the live server? |
|---|---|---|
| inventory | Finds the serving Machine, its image and its data volume | Reads only |
| snapshot | Takes a Fly snapshot of the data volume | Adds a snapshot; the database is not changed |
| restore | Creates a new volume from that snapshot, then a separate Machine that runs only `sleep` | Two new billable resources; the serving Machine and its volume are untouched |
| fetch | Downloads the database from the separate Machine | Reads only |
| stop | Stops the separate Machine | Stops the separate Machine only |
| rehearse | On the laptop, copies the database safely and applies every migration, including v42, to the copy | No |
| report | Prints the receipt | No |

If anything fails, the script stops and says why. Run it again with the same
command to resume. Each step it has already completed is skipped, and a
snapshot, volume or Machine it has already made is never made twice. To check
progress at any time, run `python3 scripts/snapshot_rehearsal.py status`.

The downloaded database and the receipt stay in the repository's shared Git
directory, under `ironroad-rehearsals/<date>/`, readable only by you. They are
never put in the working tree.

The rehearsal has passed when the report says `Rehearsal PASSED`. The migration
helper must have accepted the ledger, and both the integrity and foreign-key
checks must be clean.

## 2. Deploy the server (after the rehearsal passes)

Deploy the server first, from the same master commit. The phone needs no
change to receive the new notifications. Follow sections 1, 4 and 5 of
`production-runbook.md` (preflight, deployment order and post-deploy checks) exactly as for the 19 September release: baseline, deploy,
then check that the migration ledger ends in `v42-health-outcome-source` and
that stored XP matches the baseline.

Before deploying, confirm that the separate rehearsal Machine is stopped. It is
not part of the serving app. Destroying it and its volume is a separate cleanup,
done after the release is signed off.

## 3. Update the phone and Watch

Run `make update`. The phone gets the new history naming and the corrected
Adventure Log panel. The Watch gets the corrected text for a Health session.

## 4. Acceptance on your devices

Record a short mindful session on the Watch. Within a minute or so you should
receive the Prayer congratulations, if a level was gained, and the result
notification. The session should also appear in the inbox on both devices,
with the meditating-figure marker in Prayer's history. Mindful sessions
recorded before this release will stay silent.

## Dry run on the Mac mini, 23 September

Every step ran against a stand-in for `fly`, and each command printed exactly as
listed above. The four production changes each waited for `yes`. The fetched copy
was verified by the backup helper, and the migration helper's 22 database tests
passed on the merged code. The final import then stopped, because that checkout's
path contains a space. The script now refuses to start that step from such a folder.
Nothing ran against Fly.

## Receipts

The rehearsal, deployment and device results will be added below as each step
completes.
