# One account's data: export and erase

Two operator commands, run on the server machine. `account-export` copies
everything the database holds about one account into a file. `account-erase`
deletes it. Neither can be reached from the app or over HTTP, and neither has
been run on production yet.

Steps carry the labels of the [production runbook](production-runbook.md):
**READ-ONLY** or **PRODUCTION MUTATION**.

This page describes two tools. It is not a privacy policy and promises players
nothing. Release blocker 5 of the
[privacy audit](../product/2026-09-02-privacy-manifest-audit.md) stays open
until the questions at the end are answered.

## Before either command

**READ-ONLY:** list the accounts the database holds.

```sh
fly ssh console -a ironroad --machine <literal-machine-id> \
  --command 'setpriv --reuid=10001 --regid=10001 --clear-groups /app/ironroad-server list-users'
```

Today the server gives every request to one account, `owner`, so erasing it
empties the game.

To rehearse, run the same commands on a
[private copy](production-runbook.md#3-rehearse-the-current-migration-ledger-on-a-copy)
with `DATABASE_PATH=<copy> ironroad-server …`. Both commands refuse a database
that has not had exactly the migrations their own build knows, and never migrate
one themselves.

## Export

1. **READ-ONLY** for the database: write the file to the machine's own `/tmp`.
   In `/data`, volume snapshots would keep a copy of it.

   ```sh
   fly ssh console -a ironroad --machine <literal-machine-id> \
     --command 'setpriv --reuid=10001 --regid=10001 --clear-groups /app/ironroad-server account-export --user <user-id> --to /tmp/<user-id>.json'
   ```

2. Download it to encrypted storage and make it private there too.

   ```sh
   fly ssh sftp get /tmp/<user-id>.json ./<user-id>.json \
     -a ironroad --machine <literal-machine-id>
   chmod 600 ./<user-id>.json
   ```

3. Delete it from the machine.

   ```sh
   fly ssh console -a ironroad --machine <literal-machine-id> \
     --command 'rm /tmp/<user-id>.json'
   ```

The server can keep running. The whole file describes one moment, whatever the
server writes meanwhile.

The file is JSON and explains itself. It holds:

- every row of every table that belongs to an account, with each value as it is
  stored, and a count for each table;
- the custom exercises that the account's own rows use (see below);
- the time, and the last migration the database had;
- each credential it holds back: notification tokens, the one-time codes of
  Energy readings, and the fingerprint of the Hevy key;
- everything it does not cover.

It never replaces a file. If the connection drops part way, delete the
unfinished file before you try again.

## Erase

1. **PRODUCTION MUTATION:** stop what would bring the data back. A running
   server would import the same Hevy workouts again.

   - Hevy import: set `IRONROAD_IMPORT_INTERVAL_SECONDS=0`,
     `IRONROAD_LIFT_HISTORY_IMPORT=false` and
     `IRONROAD_RECONCILE_INTERVAL_SECONDS=0`.
   - The Energy check: set `ENERGY_CHECK_INTERVAL_SECONDS=0`. It keeps its place
     by row numbers that the clean-up can change.
   - The Hevy webhook: remove it at `hevy.com/settings?developer`.
   - The app on the player's iPhone and Watch: delete it. It would send Health
     activities, Energy and its notification token again.

   The server reads its settings when it starts, so they need a deploy. It has to
   keep running, because stopping it stops the machine you log in to.

2. **PRODUCTION MUTATION:** take a
   [snapshot](production-runbook.md#2-snapshot-before-every-production-migration).
   Nothing else can undo an erase. The snapshot also keeps the erased data, so
   write down when it should go (question 2).

3. **READ-ONLY:** do a dry run. It prints how many rows would go from each table.

   ```sh
   fly ssh console -a ironroad --machine <literal-machine-id> \
     --command 'setpriv --reuid=10001 --regid=10001 --clear-groups /app/ironroad-server account-erase --user <user-id>'
   ```

4. **PRODUCTION MUTATION:** erase the account. `--confirm` repeats the same id.

   ```sh
   fly ssh console -a ironroad --machine <literal-machine-id> \
     --command 'setpriv --reuid=10001 --regid=10001 --clear-groups /app/ironroad-server account-erase --user <user-id> --apply --confirm <user-id>'
   ```

5. Check that the output says the database file was rebuilt, then put the
   settings and the webhook back if anyone else needs them.

The erase is one transaction: every row goes, or none does. Before it commits it
checks that the account has no rows left, that every other account has as many as
before, that no foreign key is broken, and that the tables and their triggers are
exactly as they were. Workout receipts refuse every deletion by trigger, so all
triggers step aside inside the transaction and are put back before it ends.

It then rebuilds the file, because SQLite leaves deleted text in the pages it has
not used again yet. That needs room for one copy of the database on the volume
and for another in the machine's temporary folder.

The server cannot save anything while this runs, so a delivery or upload that
arrives then fails. It took three seconds on a 109 MB test database; a small Fly
machine will be slower.

### If it does not finish

| Exit | What happened | What to do |
| --- | --- | --- |
| 64 | The command was malformed. | Nothing was read. Compare it with the usage text. |
| 65 | It was refused: an unknown account, `owner` without its flag, or a database from another build. | Nothing changed. The message says why. |
| 74, "Nothing was erased" or "nothing was erased" | The erase failed and was undone, or could not start. | Fix what the message names and run it again. |
| 74, "The clean-up FAILED" | The rows are gone, but deleted text may still be in the file. | Run the same command again. With no rows left, it only does the clean-up. |

If the connection drops, do the dry run again. If it says the database holds no
rows for the account, the erase went through: run the `--apply` command again to
be sure of the clean-up. If it finds the same rows as before, nothing was erased.

### Custom exercises

The server's copy of Hevy's exercise list includes custom exercises, whose names
somebody typed. It does not record who.

- An export copies the ones the account's own rows use, and says that they may
  not all be this account's.
- An erase removes every custom exercise that no other account's rows use, even
  one that no stored workout uses. A name a player typed should not stay behind
  because nobody can say whose it was. One that another account uses stays.

The list fills again from Hevy.

### Erasing `owner`

`owner` also needs `--erase-owner-account`. The erase takes the notification
settings that every new database starts with. Until the app sends a Health
activity, the server can then neither read those settings nor score a Hevy
workout.

## What neither command reaches

| Where | What to do |
| --- | --- |
| Webhook archive files in `/data/webhook-archive` | They can name a workout but never an account. Delete them by hand under the [archive rule](production-runbook.md#8-backup-retention-and-disk-monitoring). |
| Fly's daily volume snapshots | They go after 14 days. |
| Manual snapshots, downloaded copies, and volumes left from rehearsals | They stay until someone deletes them. |
| Extracts made with `scripts/analyst_export.py` | They stay until someone deletes them. |
| Files made by `account-export` | They stay until someone deletes them. |
| Any other server's database | The dev server has neither command. `ironroad-qa reset` [wipes all of its data](dev-server.md#its-credentials-are-its-own). |
| The player's iPhone and Watch, and Apple Health | Only the player can clear these. |
| The player's Hevy account | Only the player can clear this. |
| Server logs, which hold user, workout and device ids | How long they are kept is still to be checked: item 3 of the privacy audit. |

## When a migration adds a table

Add one line for it to `tables` in
`Sources/IronroadPersistence/AccountTableManifest.swift`. Until then
`AccountTableManifestTests` fails and says what to write, and both commands
refuse to run.

## Questions for Ollie

1. **Grace period.** Should an erase wait some days, so that a player can change
   their mind? Today it happens at once.
2. **Backups.** How long may backups keep erased data? Today Fly's daily
   snapshots keep it for 14 days. Manual snapshots and downloaded copies have no
   end date.
3. **Hevy afterwards.** What should happen when an erased player connects Hevy
   again? Today the server treats them as new. It scores their latest workout
   from the last 14 days and every later one, and copies older ones for counting
   only, so the XP they had does not come back. What disconnecting Hevy should do
   without an erase is not settled either.
4. **Player access.** Should players get the export themselves? Today only an
   operator can make one, and it is a raw copy of the tables.
