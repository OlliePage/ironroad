# A release rehearsal that copies nobody's data

29 December 2026. **Built and tested on made-up data. Never run on Fly, and not
in use:** `scripts/snapshot_rehearsal.py` stays the way to release until Ollie
says otherwise.

Today every server release copies the whole live database to the Mac that
releases, and agents work on that copy. The privacy policy says the assistants
"are not given players' records, or a copy of them". With a friend in the
database, the old way breaks that promise. `scripts/rehearse_on_fly.py` does the
same rehearsal, and the data stays on Fly.

```sh
python3 scripts/rehearse_on_fly.py all --label v<N> --preapprove-rehearsal
python3 scripts/rehearse_on_fly.py freshsnapshot --label v<N>
python3 scripts/rehearse_on_fly.py predeploy --label v<N>     # before and after the deploy
```

It is the old script with parts exchanged, loaded under another name. The
questions it asks first, resuming, the snapshot, the deploy command and the
checks around the deploy are the old code. Its receipts are in
`.git/ironroad-rehearsals-on-fly`. It needs no Docker.

## Each step: what it proves, and where it runs

| Step | What it proves | Old way | New way |
|---|---|---|---|
| Inventory | Which image and release are live. Asked again later, it proves nobody deployed in between | Fly's lists | The same |
| Snapshot | There is a finished snapshot to rehearse on and to go back to | Fly | The same |
| Restore | That snapshot can really be restored | A volume, and a Machine running today's image | The same volume, without daily snapshots of its own. The Machine runs "the room" (below) |
| Fetch | Nothing | **The database comes to the Mac** | **Gone** |
| A sound copy | The file is whole and every reference is met | `verify-sqlite-backup.sh` on the Mac | The same script in the room. The volume is only read |
| Migrations | The new image knows this commit's list, and what it will add to the live one | Mac and Docker | The same functions in the room |
| Two starts | The new server upgrades the data and starts again on the result. Each start has the same seven checks: it listens, ends with 0, closes tidily, the file is whole, references are met, the migrations are the expected ones, and the protected tables are unchanged | Docker on the Mac, no network | The new image's own files in the room, no network |
| The way back | Today's server starts on the upgraded data | Docker | The same, in the room |
| Routines, if asked | Both servers show the same routines, times and plans | Docker | The same functions in the room |
| Before and after the deploy | The checked image is what goes live, and nothing else changed | Fly's lists | The same |

**The room** is an image built on Fly from three things: the new server image,
today's server image, and the checks. The checks are the old script itself, so
"unchanged" means what it means today: the same tables, the same row counts, the
same sum of XP and the same fingerprint of the game's events. A server in the
room sees only its own image's files and one working copy. It has no network but
its own loopback, and only the made-up settings the old boot check uses. The
Machine holds the live server's keys, as every Machine of the app does; they are
never handed on, and the room checks both points before it starts a server.

Two things differ from the old way:

- A crash of today's server counts as a real failure. On the Mac it could be the
  emulator's fault; on Fly there is no emulator.
- A volume whose server had been closed tidily can be read. The old way fails
  on one, as a made-up one showed here. It has not happened, because a running
  server leaves a `-wal` file.

## What comes back

One answer of counts, yes or no, and words from Ironroad's own code. It passes the
same check twice (`scripts/rehearsal_room/facts.py`): in the room before it is
written, and on the Mac before it is shown or kept. The check is a list of what is
allowed. Anything else stops the rehearsal, and the refusal says where, not what.

### When a comparison fails

These may be shown:

- which check, at which start, which table and which columns;
- how many rows are gone, new or different, and per column how many are now empty,
  were empty before, or went up or down;
- whether the sum of XP is the same, higher or lower (not the sum);
- how many players it touches, and whether Ollie is among them;
- migrations missing or extra, by name;
- the exit code, a crash's signal, SQLite's error number, the name of Ironroad's
  own error, and the file and line in the code;
- a log message word for word, if it stands in the code without a value in it. All
  others are only counted.

These never are: a row, a key, a name, a weight, a workout, a date, a fingerprint,
a sum, or any line of the log as it was written.

### If that is not enough to find the fault

In this order:

1. Make the case in a test, on made-up data. Table, column, direction and the line
   in the code usually say what to make.
2. Add a count to `inside.py` and `facts.py` that would tell, and rehearse again.
3. Ollie reads the log on the Machine. It stays there, in `/work`, until the
   Machine is stopped. An agent does not open it, and does not ask for its text.

## What it cannot promise

- **It is a rule and not a lock.** Whoever is signed in to `fly` on this Mac can
  still open a shell on the live server or the rehearsal's Machine. The script
  gives no agent a reason to. A real lock would be a separate Fly app and token
  for rehearsals, which is Ollie's to decide.
- **Counts say a little.** With two players, whoever knows how many workouts are
  Ollie's can work out how many are the friend's.
- The check knows words and shapes. It cannot know that a number is a count; that
  rests on `inside.py`, which sends no others.

## Afterwards

Nothing here deletes anything.

- **The Machine** is stopped when all has passed. Its working copies and logs are
  on its temporary disk, which Fly empties whenever it starts. After a failure it stays on, so that
  the log can be read, and it costs money until `stop` is run.
- **The volume** stays, with one whole copy of the live database. Fly is told to
  take no daily snapshots of it, or every rehearsal would leave copies of a copy.
  It should go once the release has been live for a day, and within 30 days at the
  latest: the policy promises that copies made by hand are gone within 30 days
  after somebody is deleted. `report` prints the date and the two commands.
- **The room's image** stays in Fly's registry. It holds code and no data.
- **The receipt on the Mac** holds the answer and nothing private.

### Copies there are today, from the old way

Ollie decides about these. None has been deleted, and none was opened for this work.

- **On this Mac: nine folders** in `.git/ironroad-rehearsals` of the main checkout,
  about 256 MB: `rel1223`, `rel1224`, `rel1225`, `2026-12-27`, `12-27-2`, `v54`,
  `v55`, `v56`, `v57`. Each holds several copies of the database, server logs and,
  in some, what the servers answered. `state.json` in each is the release's
  receipt. It holds no row, but row counts, the sum of XP and a fingerprint of the
  game's events. It could stay when the rest goes. `v57` is
  needed until that release is live and checked.
- **On Fly: a volume and a stopped Machine for each of the nine**, by their
  receipts. Whether all are still there was not looked up. Fly takes daily
  snapshots of a volume unless told not to, and these were not made with that
  option, so each may be copied again every day.
- **On the M5 Mac mini:** releases were made there too, so it probably has folders
  of its own. Nobody has looked.

The 30 days matter from the day a friend is in the database. A copy made before
that holds only Ollie's data.

## Before it can take over

1. **One real run beside an old one**, with Ollie's go-ahead, because it makes a
   volume and a Machine. Four things can only be tried on Fly: building an image
   from two private ones; shutting a server in (`enter.sh` needs rights that a
   Machine should have); reading an answer through `fly ssh console`; and whether
   it fits in the 20 minutes. Both ways must say the same of the same commit.
2. **Join `claude/pl-rehearsal-settings` (#716).** Its exercise check is already
   used here as soon as it is in the script. Its way back for a release that only
   changes settings is not: that needs its `settings_to_go_back_to` in the room.
   Until then such a release says "same image" here, as the old way does now.
3. **Ollie says so.** Then the runbook names this script, and the old one keeps its
   functions but refuses to fetch.

A second commit in one release needs a new `--label`, because the Machine holds the
room of the first.

## Tests

`scripts/tests/test_rehearsal_room.py` runs the real checks on a made-up database
with made-up servers: a good release, a lost workout, a changed weight, an orphan,
a ruined file, a missing migration, a crash, a server that never listens and one
that never stops. After each, no planted name, title or weight may be in the
answer. `scripts/tests/test_rehearse_on_fly.py` runs the Mac's side against a
stand-in for Fly, from the inventory to the check after the deploy, and looks
through everything printed and kept for the same words.
