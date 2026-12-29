# One account's data: export and erase

Two operator commands, run on the server machine. `account-export` copies
everything the database holds about one account into a file. `account-erase`
deletes it. Neither can be reached from the app or over HTTP, and neither has
been run on production yet.

Steps carry the labels of the [production runbook](production-runbook.md):
**READ-ONLY** or **PRODUCTION MUTATION**.

This page describes two tools. It is not a privacy policy and promises players
nothing. One kind of information (weigh-ins, Apple Health's workouts, mindful
minutes, Energy readings or Hevy's data) needs neither: the player deletes it in
the app's Settings, and the [privacy audit](../product/2026-12-22-privacy-audit.md#deleting-one-kind-of-data)
says what goes and what stays. Still missing is an answer to the question at the
end.

A player who signs in with Apple can also delete their own account, in Settings,
Connection. The server then closes it at once, erases every row straight after, and
looks again within a day for anything that arrived late
([design](../superpowers/specs/2026-12-22-sign-in-design.md), section 8). It needs
none of the steps below, except these two: put the account in the erase record
(step 6), whose id is in the server's log beside "Closed an account to delete it",
and work through [what neither command reaches](#what-neither-command-reaches). The
app never offers it to `owner`, and the server refuses it.

## Before either command

**READ-ONLY:** list the accounts the database holds.

```sh
fly ssh console -a ironroad --machine <literal-machine-id> \
  --command 'setpriv --reuid=10001 --regid=10001 --clear-groups /app/ironroad-server list-users'
```

`account-list`, run the same way, says more about each one: whether they are
signed in, when that sign-in was last used, and how the last one ended. For
`owner` it also says when a shared key was last used. Then come the people waiting
to be let in. A last use can be a day behind, because the server writes one down
once a day at most.

`account-usage`, also run the same way, says what each account made the server do
in a month: processor time, requests, jobs the server did for them by itself, data
sent, and what they have stored now. `--month 2027-01` picks a month (this one if
left out) and `--bill 3.42` shares that amount out by processor time. The machine
costs the same whoever plays until it needs to be bigger, so a share is a way to
divide the bill and not what a player adds to it. Counting starts the day a server
with this build is deployed.

Today the server gives every request to one account, `owner`, so erasing it
empties the game.

To rehearse, run the same commands on a
[private copy](production-runbook.md#3-rehearse-the-current-migration-ledger-on-a-copy)
with `DATABASE_PATH=<copy> ironroad-server …`. None of these commands makes
a database that is not there, or migrates one. `account-export` and
`account-erase` also refuse one that has not had exactly the migrations their own
build knows.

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
  Energy readings, the player's own Hevy key as it is sealed, the fingerprint of a
  Hevy key, the fingerprints of the keys
  their iPhone and Watch sign in with, Apple's identifier for the player, and the
  name their iPhone gives their files;
- everything it does not cover.

It never replaces a file. If the connection drops part way, delete the
unfinished file before you try again.

## Erase

1. **PRODUCTION MUTATION:** stop what would bring the data back. A running
   server would import the same Hevy workouts again.

   - Hevy import: set `IRONROAD_IMPORT_INTERVAL_SECONDS=0`,
     `IRONROAD_LIFT_HISTORY_IMPORT=false` and
     `IRONROAD_RECONCILE_INTERVAL_SECONDS=0`.
   - The player's Hevy key: if `HEVY_API_KEY` is theirs, put another player's key
     in its place, or made-up text if nobody else uses Hevy. With their key the
     server would fetch its exercise list again, the names they typed included. Ask
     them to revoke the key at `hevy.com/settings?developer`.
   - A Hevy key they gave in the app themselves: close the account first
     (`account-close`). That deletes the key, and within a minute the server has
     finished with that Hevy account. None of the settings above are needed for
     such a player; those are for the owner's Hevy. Ask them to revoke the key too.
   - The Energy check: set `ENERGY_CHECK_INTERVAL_SECONDS=0`. It keeps its place
     by row numbers that the clean-up can change.
   - The Hevy webhook: remove it at `hevy.com/settings?developer`.
   - The app on the player's iPhone and Watch: delete it. It would send Health
     activities, Energy and its notification token again.

   Change `BODY_MASS_KG` at the same time, if it is this player's weight. Put a
   neutral weight such as `80` in its place. The server also uses it for everyone
   who has not given their own weight, so what their bodyweight exercises earn can
   change.

   The server reads its settings when it starts, so they need a deploy. It does not
   start without a Hevy key and a weight. Both are secrets: enter them as
   [credential rotation](production-runbook.md#10-credential-rotation) says, never
   on a command line. The server has to keep running, because stopping it stops
   the machine you log in to.

2. **PRODUCTION MUTATION:** take a
   [snapshot](production-runbook.md#2-snapshot-before-every-production-migration).
   Nothing else can undo an erase. The snapshot also keeps the erased data, so it
   must be gone within 30 days.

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

   Check that the output says the database file was rebuilt.

5. **READ-ONLY:** do the dry run of step 3 again. It must answer
   `The database holds no rows for <user-id>`, with exit 65. If it lists rows
   instead, either step 4 had a different id or something has sent data since. Put
   that right and erase again.

6. Add the account id and today's date to the erase record: a list kept off the
   server, beside the [backup record](production-runbook.md#8-backup-retention-and-disk-monitoring).
   Write nothing else about the player in it. It is what tells you whom to erase
   again [after restoring a backup](#after-restoring-a-backup), so a line can go
   once no backup from before its date is left.

7. Work through [what neither command reaches](#what-neither-command-reaches).

8. Do the dry run again. If it still finds nothing, put the settings and the
   webhook back if anyone else needs them, but never the erased player's key or
   weight.

9. Do the dry run once more a day or two later. A phone or Watch that still has
   the app can send what it had saved up. If there are rows, make sure the app is
   gone and start again from step 1.

The erase is one transaction: every row goes, or none does. Before it commits it
checks that the account has no rows left, that every other account has as many as
before (with [one exception](#a-phone-that-two-accounts-have-used)), that no
foreign key is broken, and that the tables and their triggers are exactly as they
were. Workout receipts refuse every deletion by trigger, so all triggers step
aside inside the transaction and are put back before it ends.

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
| 65, "holds no rows for" | The database has nothing under that id. | After an erase this is the right answer. Before one, the id is wrong: `list-users` shows every account. |
| 65, anything else | It was refused: `owner` without its flag, or a database from another build. | Nothing changed. The message says why. |
| 74, "The clean-up FAILED" | No rows are left under that id, but deleted text may still be in the file. | Run the same command again. With no rows left it only does the clean-up, says that the file was rebuilt, and ends with exit 65. |
| 74, anything else | The erase failed and was undone, or could not start. | Nothing was erased. Fix what the message names and run it again. |

If the connection drops, do the dry run again. If it says the database holds no
rows for the account, the erase went through: run the `--apply` command again to
be sure of the clean-up. It must say that the file was rebuilt, and it ends with
exit 65 because nothing is left to erase. If the dry run finds the same rows as
before, nothing was erased.

### A phone that two accounts have used

A phone has one notification registration, which passes to whoever signs in on
it. The records of notifications sent to it before, for another account, still
point at it, and the database will not let the registration go while they do. An
erase therefore deletes those records too. The dry run and the result say how
many there are, and whose. The other account loses nothing else: the final check
allows for exactly those records.

### Custom exercises

The server's copy of Hevy's exercise list includes custom exercises, whose names
somebody typed. For one that came from a player's own Hevy key it records whose
(`hevy_custom_exercise`), and nobody else is ever shown it. For the rest, which
came from the owner's Hevy, it does not record who.

- An export copies the ones the account's own rows use, and says that they may
  not all be this account's.
- An erase removes every custom exercise that no other account's rows use, even
  one that no stored workout uses. A name a player typed should not stay behind
  because nobody can say whose it was. One that another account uses stays.

The list fills again from Hevy the next time the server needs it, with whichever
key is then in `HEVY_API_KEY`. That is why step 1 replaces the erased player's.

### Erasing `owner`

`owner` also needs `--erase-owner-account`. The erase takes the notification
settings that every new database starts with. Until the app sends a Health
activity, the server can then neither read those settings nor score a Hevy
workout.

Do step 9 before the settings go back on, not after. With import on, the server
writes `workout_import_state` for `owner` as it starts, and whoever plays next is
`owner` too. Never erase again without checking whose rows they are.

The erase takes the row in `account` as well. The server makes it again, from
`READ_API_KEY`, the next time it starts. So one row there after a restart does not
mean that a phone is still sending.

## After restoring a backup

A snapshot or backup made before an erase brings the player back, and nothing in
it says that they were erased. After any restore, and before the server takes
traffic, run `account-erase` again for every account in the erase record whose
date is the day of the backup or later. Follow steps 1 to 6 above each time. Step
6 matters again, because a backup made between the restore and the new erase also
holds the account.

What a player deleted in Settings comes back with an older backup too, and so does
the note that kept it out. No record of those deletions is kept outside the
database, so tell every player the date of the backup and ask them to delete it
again. All this is part of step 6 of
[restoring the database](production-runbook.md#bad-data-or-sqlite-corruption-is-proven).

## What neither command reaches

Only Fly's daily snapshots are known to go by themselves. Copies made by hand must
be gone within 30 days of the erase.

| Where | What to do |
| --- | --- |
| Webhook archive files in `/data/webhook-archive` (`WEBHOOK_ARCHIVE_DIR`) | Each file holds whatever Hevy sent, so it can name the player and what they did. Read them, and delete this player's straight away. An erase request overrides the 30 days of the [archive rule](production-runbook.md#8-backup-retention-and-disk-monitoring). |
| The key a player gave to their own Hevy | Closing or erasing the account deletes it from the live database. A backup from before still holds it, sealed with a secret that is not in the backup. The player should also revoke the key in Hevy. |
| The server's `HEVY_API_KEY` and `BODY_MASS_KG`, if they are this player's | Step 1 replaces both. The player should also revoke the key in Hevy. |
| Copies of the database in `/data`, such as `/data/reattribute.rehearsal.sqlite` | List `/data` and delete each copy with its `-wal` and `-shm` files. Never delete `ironroad.sqlite` or its own two. |
| Fly's daily volume snapshots | They go after 14 days. Fly gives no way to delete one sooner. |
| Manual snapshots, the encrypted backup kept off Fly, downloaded copies such as `restore-drill/` or the one kept from the [deployment retired in September](2026-09-13-legacy-deployment-retirement.md), and volumes left from rehearsals and restores | Delete them within the 30 days. |
| `.git/ironroad-rehearsals/<label>/` in the checkout, where `tools/scripts/snapshot_rehearsal.py` keeps several whole copies of the database for each rehearsal and deletes none. An entry there can be a link to a release folder on another drive | Delete every one made before the erase within the 30 days. That overrides a `.fleet-keep` marker and any longer time in a release record. |
| Extracts made with `tools/scripts/analyst_export.py` | Delete them within the 30 days. |
| Files made by `account-export` | Delete them within the 30 days, once the player has theirs. |
| On an operator's computer: `.env`, `.git/ironroad-updates/push-config.json` and the receipts in `.git/ironroad-updates/runs` in the checkout, and `~/.config/ironroad/last-grant.json` | They can hold the player's Hevy key, the ids of their iPhone and Watch, and their account id. Take the player out of each. |
| Any other server's database and settings | The dev server and a QA server (`tools/qa/data` in a checkout) have neither command. `ironroad-qa reset` [wipes all of a server's data](dev-server.md#its-credentials-are-its-own), but not its own `BODY_MASS_KG`. |
| The source repository and its history | `tools/qa/fixtures` and `tools/qa/calibration/fixtures` hold real workouts of `owner`, and `HANDOVER.md` and some records under `docs/` quote that player's weight or results. [The fixtures' own page](../../tools/qa/fixtures/README.md) says how to take them out. |
| The player's iPhone and Watch, their device backups, and Apple Health | Only the player can clear these. Deleting the app can leave its Keychain entries behind: the server's address and keys, the ids it uses for notifications, and, for the Watch face, the player's levels and last readings. |
| App Store Connect | It holds a TestFlight tester's details and feedback. Remove them there, and delete any copies saved from it. |
| The player's Hevy account | Only the player can clear this. |
| Server logs, which hold user, workout and device ids | Fly says they can be searched for 7 days and that a copy in the United States is deleted after 30. |
| Fly's samples of traffic to the server, which include the player's internet address | Fly says they go within 60 days. |
| The player's written yes and the messages about their information | Keep them for a year after the erase, with health details taken out, then delete them. The year is proposed in the privacy audit and waits for Ollie. |

## When a migration adds a table or a column

Add one line for a new table to `tables` in
`game/sources/IronroadPersistence/AccountTableManifest.swift`. A new column on a table
listed there as shared or special goes on that table's line. Until then
`AccountTableManifestTests` fails and says what to write, and both commands
refuse to run.

## What is settled, and what is not

Claude settled these for Ollie on 22 December 2026. Ollie can overrule any of
them by its number in the
[decisions record](../product/2026-12-22-decisions-made-for-ollie.md).

- **D7, grace period.** None: an erase happens at once.
- **D7, backups.** The server's own snapshots go after 14 days, and any copy made
  by hand within 30.
- **D8, coming back.** Someone who returns after an erase starts again like any
  new player. The server scores their latest workout from the last 14 days and
  every later one, and copies older ones for counting only, so the XP they had
  does not come back.
- **D9, who runs these.** Ollie, by command at first. AI assistants never see
  friends' records, or a copy of the live database once a friend is on it. A player
  who signs in with Apple deletes their own account with the button in the app.
- **Taking a Hevy key back.** It is deleted at once, and nothing more is read. What
  was already read stays, with the XP it earned.
