# A release rehearsal that copies nobody's data

29 December 2026. **Built and tested on made-up data. Never run on Fly.** Ollie
has said yes to trying it at the next server release, beside the ordinary one that he
runs: `tools/scripts/snapshot_rehearsal.py` stays the way to release until he says
otherwise. Since the first friend joined, that one refuses to run for an AI
assistant, so until then Ollie runs each rehearsal himself.

Today every server release copies the whole live database to the Mac that
releases, and agents work on that copy. The privacy policy says the assistants
"are not given players' records, or a copy of them". With a friend in the
database, the old way breaks that promise. `tools/scripts/rehearse_on_fly.py` does the
same rehearsal, and the data stays on Fly.

```sh
python3 tools/scripts/rehearse_on_fly.py all --label v<N> --preapprove-rehearsal
python3 tools/scripts/rehearse_on_fly.py freshsnapshot --label v<N>
python3 tools/scripts/rehearse_on_fly.py predeploy --label v<N>     # before and after the deploy
```

It is the old script with parts exchanged, loaded under another name. The
questions it asks first, resuming, the snapshot, the deploy command and the
checks around the deploy are the old code. Its receipts are in
`.git/ironroad-rehearsals-on-fly`. It needs no Docker, but `predeploy` still stops while
a running Docker holds the release image, as it does after the ordinary rehearsal.

## Each step: what it proves, and where it runs

| Step | What it proves | Old way | New way |
|---|---|---|---|
| Inventory | Which image and release are live. Asked again later, it proves nobody deployed in between | Fly's lists | The same |
| Snapshot | There is a finished snapshot to rehearse on and to go back to | Fly | The same |
| Restore | That snapshot can really be restored | A volume, and a Machine running today's image | The same volume, without daily snapshots of its own. The Machine runs "the room" (below) |
| Fetch | Nothing | **The database comes to the Mac** | **Gone** |
| A sound copy | The file is whole and every reference is met | `verify-sqlite-backup.sh` on the Mac | The same script in the room. The volume is only read |
| Migrations | The new image knows this commit's list, and what it will add to the live one | Mac and Docker | The same functions in the room |
| Two starts | The new server upgrades the data and starts again on the result. Each start has the same eight checks: it listens, ends with 0, closes tidily, the file is whole, references are met, the migrations are the expected ones, the protected tables are unchanged, and each account's two XP logs agree | Docker on the Mac, no network | The new image's own files in the room, no network |
| The way back | Today's server starts on the upgraded data. When the release changes only settings, it starts with the settings it has today, and the command to go back puts those back | Docker | The same, in the room. Those settings come from the repository when the room is built |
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
same check twice (`tools/scripts/rehearsal_room/facts.py`): in the room before it is
written, and on the Mac before it is shown or kept. The check is a list of what is
allowed. Anything else stops the rehearsal, and the refusal says where, not what.

### When a comparison fails

These may be shown:

- which check, at which start, which table and which columns;
- how many rows are gone, new or different, and per column how many are now empty,
  were empty before, or went up or down;
- whether the sum of XP is the same, higher or lower (not the sum);
- in how many skills an account's two XP logs differ and which skills those are, and
  how many accounts were not compared;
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

Ollie decides about these. None has been deleted, and none was opened: this list was
made on 29 December 2026 at 20:46 from names, dates and sizes alone. The privacy policy
promises that a copy made by hand goes within 30 days, so by then a copy that holds a
friend must be gone. The first friend joined on 29 December 2026: copies from before
that day hold only Ollie's records, and those of that day may hold the friend's.

| Where | From 29 December 2026 | 23 to 28 December | September and October |
|---|---|---|---|
| M5 Mac mini, `ironroad-rehearsals` (465 MB) | `v65` 26 MB, `v66` 24 MB | `v44` 25, `v48` 18, `v49` 21, `v50` 21, `v51` 20, `v52` 19, `v53` 24, `fadespeed` 18, `fadinghome` 18, `fadenotice` 18 MB, and `decayon` 8 KB | `0925b` 12, `0927` 10, `0927b` 12, `0927c` 8, `0927-lh` 13, `0928a` 14, `0928b` 9, `0928c` 9, `0928d` 12, `0928lh` 9, `1002a` 23, `grant1004` 14, `xpf1004` 10, `rel1012` 13, `rel1014` 16, `e1014` 30 MB. `2026-09-25` is 4 KB, and seven are empty |
| M4 Mac mini, `ironroad-rehearsals` (468 MB) | `v56` 20, `v57` 24, `v58` 25, `v59` 32, `v60` 26, `v61` 28, `v62` 29, `v63` 29, `v64` 25, `v67` 18 MB | `rel1223` 49, `rel1224` 39, `rel1225` 21, `2026-12-27` 22, `12-27-2` 19, `v54` 23, `v55` 39 MB | None |
| Fly, 22 volumes of 1 GB, each with a stopped Machine | `ironroad_rehearsal_v56` to `_v67`, twelve | `ironroad_rehearsal_12272`, `_v44`, and `_v48` to `_v55`, ten | None |

Both folders are in `/Users/olliepage/Developer/ironroad/.git`. Other Macs were not
looked at. `v67` was being made on the M4 while this list was written.

Fly is set to take a snapshot of each of those 22 volumes every day and keep it for five days,
so each copy is copied again. `state.json` in each folder is the release's receipt and
holds no row, only counts, the sum of XP and a fingerprint of the game's events. It
could stay when the rest goes. The newest release's folder is needed until that release
is live and checked, because it holds the way back.

## Before it can take over

1. **One real run beside an old one**, with Ollie's go-ahead, because it makes a
   volume and a Machine. Four things can only be tried on Fly: building the room on
   its builder; the rights that `enter.sh` needs, which a Machine should have;
   reading an answer through `fly ssh console`; and whether it fits in the 20
   minutes. Both ways must say the same of the same commit.
2. **Ollie says so.** Then the runbook names this script.

Done on 29 December 2026: the way back for a release that only changes settings, the
XP logs, and the refusal in the old script (below).

### Tried in Docker, with the real servers and a made-up database

On 29 December 2026, on the M5 Mac mini. The room was built from its own `Dockerfile`
with the images of versions 65 and 66. The database was one that an older server had
made, with an invented friend added. The container had full rights and a made-up "live"
key. The room itself ran without the Intel emulator, which Fly does not have; the
servers in it ran with it.

- A release of settings alone passed in about 20 seconds: 21 migrations added, both
  starts and the way back passed every check, and today's server had today's settings.
  No server had a network or saw the "live" key.
- A workout that points at nothing, and a migration nobody knows, each stopped it. The
  friend's name was in no answer.
- It found one fault, now mended: a second run on the same Machine was never begun,
  because the first one still counted as running.

A second commit in one release needs a new `--label`, because the Machine holds the
room of the first.

## The old way refuses an assistant

Decision D9 says that AI assistants never see other players' records, or a copy of the
live database once one is on it. `snapshot_rehearsal.py` now keeps to that by itself.
Before `restore`, `fetch`, `rehearse` and `bootcheck`, and again right before the
download, it looks at who started it. For an AI assistant it asks the live server how
many people have an account, and shows only the number. If anybody but Ollie has one, or
if it cannot tell, it stops before anything is made, and prints the command for Ollie.
`all` stops there too, before the snapshot. The count was tried on the live server on
29 December 2026, and gave its number.

An assistant is known by the marks that Claude Code and Codex put on every command they
run, or by there being no person at a terminal. Ollie in a terminal is asked nothing
new. Like the rest it is a rule and not a lock: an assistant could take the marks off,
and is told not to.

`tools/scripts/recovery_drill.py` still opens the copy of the last rehearsal, and has no
such refusal. A rehearsal in the room leaves no copy for it, so the quarterly drill is
Ollie's to run, on a rehearsal of his own.

## Tests

`tools/scripts/tests/test_rehearsal_room.py` runs the real checks on a made-up database
with made-up servers: a good release, a lost workout, a changed weight, an orphan,
a ruined file, a missing migration, a crash, a server that never listens one
that never stops, two XP logs that differ, and a release of settings alone. After each, no planted name, title or weight may be in the
answer. `tools/scripts/tests/test_rehearse_on_fly.py` runs the Mac's side against a
stand-in for Fly, from the inventory to the check after the deploy, and looks
through everything printed and kept for the same words.
