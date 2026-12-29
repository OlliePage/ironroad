# What to try in the release with Server v57

For Ollie, written on 29 December 2026. Train is still for the owner alone. The second half is for whoever runs the release.

**New since the sign-in release**

- A run, walk, ride or row on its own hand-drawn map. On a wide iPad a square in the corner swaps the map and the road.
- One screen for planning a workout and for starting one. A run, a row or one lift can be planned for a day by itself.
- A treadmill or a gym bike with Bluetooth gives its distance and speed.
- A row or a ride on the iPhone shows on the Watch too: the river or road, your ghost and your zones.
- Your medals run along on the Watch, the river, the iPad and the map.
- While you rest, one line of your own past with the next exercise.
- Mended: every choice and medal fits above START, finished exercises stay green on the iPad, and the iPad's figures are whole while
  you type.

**Six things to try**

1. Go for a run and open the map: does your route turn red behind you?
2. Plan a 5 km run or one lift for tomorrow, and start it from TRAIN on the day. Does the plan tick?
3. Pick your gym's treadmill or bike in Train: do the distance and the speed come by themselves?
4. Row or ride on the iPhone with the Watch on: does the wrist show the river or the road, and your ghost?
5. In a rest on the Watch, swipe up for the next set and down to go back.
6. Switch your medals on before a run: do the coins run along on the Watch and on the map?

**Known**

- No real treadmill or gym bike has been tried. If yours does not appear, start without it and type the distance.
- 49 screens have not yet been compared with their drawings.
- An hour of a run on its map has not been measured for heat or battery.

---

# For whoever runs the release

What it is: `claude/pl-train-next` (pull request 588), read here with master `de4ec6340` (v56 and its mends)
joined. The rehearsal takes the label `v57`. Fly's own number for the release is the one that counts: if it is not 57, change it in the commands and in the label.

**Before the go-ahead**

1. Compile it once, tests and all, before the merge. The M5 last compiled this branch at 23:55 on 28 December, just before
   `deea421a8`. What came after, and all of it together with Sign in with Apple, has only been read and parsed.
2. Build the app into a new folder: saved types changed shape, and a build over an older one may crash.
3. If master has moved past `de4ec6340`, join it again.

Done already: master with `v102-sign-in-devices` is in, the What's new lines are mended, their label is `Server v57`, the project file is the
script's own, and the cards are on `branch`.

## 1. What changes on the server

**Database steps: none.** The release itself changes no row of Ollie's.

**Settings in `fly.toml`: none.** Only a comment about Train changes. `machines` has been on since v55.

| New or changed | What it does |
|---|---|
| `GET /train/plans/:planID`, `GET /train/past/:pastSessionID` | TRAIN starts from a plan, or from a workout already done |
| `GET /forecast/exercise`, and two new fields in `POST /forecast/plans` | One exercise or one lift is planned by itself. It is stored in the shape of a repeated workout, so v56 reads it too |
| `POST /train/workouts` | Takes the plan that a workout was started from |
| `GET /train/figures` | Also reads the whole history of each exercise asked for |
| The diary | Refuses an outing that another player already has |
| The message about today's workout | Still comes when one workout is done and another is still planned |

**Order: the server first, then the app.** v56 refuses a workout that names its plan.

**The way back**

- **No device has the new app yet:** go back to v56 by its image. `report --label v57` prints the command, and says PROVEN if v56 started on the
  upgraded copy.
- **A device has the new app: do not go back to v56.** It answers 400 to every workout started from a plan. The app then puts that workout
  aside and never sends it again by itself. Switch the faulty part off instead: take its name out of `IRONROAD_TRAIN_PARTS` and deploy the
  same image. With `lift` out, a finished workout waits on its device and goes once `lift` is back.
- The app: the build before it works with v57.

## 2. The checks on a migrated copy

```sh
python3 scripts/snapshot_rehearsal.py all --label v57 --preapprove-rehearsal --compare-routines
```

Expected, near the end: `N routines and M saved plans compared; K estimates moved, which stops nothing.` and `They are the same on both`.
`--compare-routines` belongs to this release because planning changed.

Run these from the checkout that made the rehearsal, after `all` has passed. They print names of tables and counts, never a name, a title or
a figure of a player's. If a step was repeated, take the highest number of its folder.
`BEFORE` is the live data as it was copied, `AFTER` the same after the new server has started on it, and `TODAY` after today's server, to compare.

```sh
R=.git/ironroad-rehearsals/v57
BEFORE=$R/attempts/attempt-1/ironroad-v57.attempt-1.rehearsal.sqlite
AFTER=$R/bootcheck-1/data/ironroad.sqlite
TODAY=$R/bootcheck-1/today-1/data/ironroad.sqlite
```

**a. No database step.** Expected: `diff` prints nothing, and the last line is `v102-sign-in-devices`.

```sh
for f in "$BEFORE" "$AFTER"; do
  sqlite3 -cmd "PRAGMA query_only=ON;" "file:$f?mode=rw" "SELECT identifier FROM grdb_migrations ORDER BY rowid;" > "$f.steps"
done
diff "$BEFORE.steps" "$AFTER.steps"
tail -1 "$AFTER.steps"
```

**b. Nothing of the player's changed.** Expected: `new tables: none`, then `NOTHING OF THE PLAYER'S CHANGED`. A `STOP` line means do not deploy.
A `look` line is fine if today's server shows about the same numbers beside it.

```sh
python3 - "$BEFORE" "$AFTER" "$TODAY" <<'E'
import sqlite3, sys
NEVER = set("""xp_event xp_award workout_base_award workout_set_xp rolling_best game_event game_event_skill_award game_event_progression
game_event_reward workout_log workout_exercise workout_exercise_attribution workout_set logged_workout logged_workout_repeat own_exercise
lift_history_workout lift_history_exercise lift_history_set activity activity_record activity_award_skill activity_track derived_award
train_library train_library_folder train_library_place train_library_routine train_routine xp_forecast_plan body_mass_reading bag_item
equipment_drop equipment_discovery session_drop skill_pet kinetics_forge lamp_spend clue_scroll journey_spend fight pile_item diary_outing
diary_reward_claim""".split())
db = sqlite3.connect(":memory:", uri=True)
for name, path in zip(("b", "a", "t"), sys.argv[1:4]): db.execute(f"ATTACH 'file:{path}?mode=rw' AS {name}")
db.execute("PRAGMA query_only=ON")
tables = lambda s: {r[0] for r in db.execute(f"SELECT name FROM {s}.sqlite_schema WHERE type='table'")}
columns = lambda s, t: [r[1] for r in db.execute(f"PRAGMA {s}.table_info('{t}')")]
def gone(x, y, t, cols): return db.execute(f"SELECT COUNT(*) FROM (SELECT {cols} FROM {x}.\"{t}\" EXCEPT SELECT {cols} FROM {y}.\"{t}\")").fetchone()[0]
def moved(t, s): cols = ",".join(f'"{c}"' for c in columns("b", t) if c in columns(s, t)); return gone("b", s, t, cols), gone(s, "b", t, cols)
bad = sorted((NEVER | tables("b")) - tables("a"))
for t in sorted(tables("b") & tables("a")):
    now, today = moved(t, "a"), moved(t, "t") if t in tables("t") else None
    if now != (0, 0): print("STOP" if t in NEVER else "look", t, "rows gone or changed, rows new:", now, "today's server:", today)
    if t in NEVER and now != (0, 0): bad.append(t)
print("new tables:", ", ".join(sorted(tables("a") - tables("b"))) or "none")
print("NOTHING OF THE PLAYER'S CHANGED" if not bad else "DO NOT DEPLOY: " + ", ".join(bad))
E
```

**c. Damage and links.** Expected: `ok`, and nothing after it.

```sh
sqlite3 -cmd "PRAGMA query_only=ON;" "file:$AFTER?mode=rw" "PRAGMA integrity_check; PRAGMA foreign_key_check;"
```

**d. Outings that stand in two diaries.** Expected: `0`. There has only been one player.

```sh
sqlite3 -cmd "PRAGMA query_only=ON;" "file:$AFTER?mode=rw" \
  "SELECT COUNT(*) FROM (SELECT outing_id FROM diary_outing GROUP BY outing_id HAVING COUNT(DISTINCT user_id) > 1);"
```

**After the deploy,** the runbook's section 5, and this. It is for `bash`, not zsh. It asks for `READ_API_KEY` and prints only a time. Expected:
under `0.5` (the plan allows the server 0.3, and the rest is the way there). Slower stops nothing: write it down for the next release.

```sh
read -rsp 'READ_API_KEY: ' k; printf '\n'
ids=$(printf 'Authorization: %s\n' "$k" | curl -fsS --header @- https://ironroad.fly.dev/train/exercises | jq -r '[.exercises[:8][].id] | join(",")')
printf 'Authorization: %s\n' "$k" | curl -fsS --header @- -o /dev/null -w '%{time_total}\n' "https://ironroad.fly.dev/train/figures?ids=$ids"
unset k ids
```

**Never changes:** XP, levels, workouts, routines, folders and their order, saved plans, the bag, pets, chests and Kinetics.

**May change:** an estimate in the plan on a day with two workouts; what the server writes at every start (its hours, Energy checks that ran
out of time, skills that fade by the clock, notices). A level that falls because a skill faded also falls on today's server.

## 3. What to try

The six lines at the top.

## 4. What's new

The entry of 29 December has 23 lines and the label `Server v57`. All are under 100 characters (the longest has 97), none stands twice, and none
repeats a line of the entry before it. The line about another player's diary is taken out: only the owner can sign in, so nobody can meet it. It
goes in with the first friend.

- **The date is right** if the release goes out on 29 December. If it goes out on the 30th, change the entry's date to that day.

## 5. The cards

Merge first, then from `master`, in a branch of its own. The teardown of each card comes before this, or `claim.py` refuses it.

```sh
for id in sh-one-routine-screen sh-diary-outings-one-player sh-plan-exercises sh-plan-one-lift \
  sh-train-watch-row-ride sh-train-medals-everywhere sh-train-medals-fit sh-train-watch-medals \
  sh-train-needs-distance sh-train-history-lines sh-train-map sh-train-map-painter sh-train-map-mends \
  sh-train-set-pace-road sh-train-pad-finished sh-train-treadmill pr-xp-forecast-wait-ends pl-release-notes-next \
  pl-train-next qa-train-canvas-rest qa-train-compare-wrist qa-train-second-player; do
  python3 tools/roadmap/claim.py $id --release merged --evidence docs/operations/2026-12-29-train-next-note.md
done
```

Then look at the moves. With the real commits in place this prints `24 cards moved`. Without `--dry-run` it writes them.

```sh
python3 tools/roadmap/shipped.py --app-commit <sha> --server-commit <sha> \
  --label "Server v57, TestFlight build N" \
  --also sh-one-routine-screen sh-diary-outings-one-player sh-plan-exercises sh-plan-one-lift \
    sh-train-watch-row-ride sh-train-medals-everywhere sh-train-medals-fit sh-train-watch-medals \
    sh-train-needs-distance sh-train-history-lines sh-train-map sh-train-map-painter sh-train-map-mends \
    sh-train-map-layout sh-train-set-pace-road sh-train-beside-link sh-train-pad-finished sh-train-treadmill \
    pr-xp-forecast-wait-ends \
  --behind-the-scenes pl-release-notes-next pl-train-next qa-train-canvas-rest qa-train-compare-wrist \
    qa-train-second-player \
  --dry-run
```

**Two of them are not in the command:** `sh-train-machines` and `sh-train-treadmill-bike`. `shipped.py` moves every card that is merged, but these are
not finished until a real machine has been tried. The receipt of v55 kept them back. Unless Ollie has tried one by then, set them back after the write:

```sh
for id in sh-train-machines sh-train-treadmill-bike; do
  python3 tools/roadmap/claim.py $id --release merged --evidence docs/operations/2026-12-29-train-next-note.md \
    --keep-resources "Waits for a real machine"
done
```

`qa-train-compare` stays open until the 49 screens are compared. If the receipts of v55 and v56 have not moved their own cards yet, do that first.

**The public page after v57: 88.5 %** (87.8 % after v56). Worked out on a copy of the map with every card above moved, that of v56 before
them, and the two machine cards kept back. The receipt of v55 has moved `sh-train-map-layout` and `sh-train-beside-link` already, so the loop leaves them out.
