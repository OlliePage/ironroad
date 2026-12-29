"""The checks beside the rehearsal of Server v59 (2026-12-29-night-2-note.md, section 3).

    copy BEFORE AFTER TODAY   three databases of the rehearsal: did the deploy itself change anything of the player's?
    delete AFTER FIGURES      deletes workouts on the PRACTICE server `ironroad-figures`, and holds each answer to its question
    left AFTER FIGURES        after `docker stop`: what is left of them, their names too, in the practice server's own folder
    own REHEARSAL             v58's own settings beside the rehearsal, for the practice server and for a real way back. It prints that command
    back                      the same database under v58's image with v58's own settings, on the practice server again

It prints names of tables, names of skills and counts: never a workout's name, an id, a key or a figure of a player's.
It has no address but the practice container's, which has no network.
"""
import json, os, sqlite3, subprocess, sys, time
from pathlib import Path
from urllib.parse import quote

NAME = "ironroad-figures"
STEPS = ["v119-race-winner", "v120-journey-fork"]
COLUMNS = {"activity_track": "won_by", "journey_spend": "ways"}
# Everything a player has or did. A start of the server writes in none of them.
NEVER = set("""xp_event xp_award workout_base_award workout_set_xp rolling_best game_event game_event_skill_award game_event_progression
game_event_reward workout_log workout_exercise workout_exercise_attribution workout_set logged_workout logged_workout_repeat own_exercise
lift_history_workout lift_history_exercise lift_history_set activity activity_record activity_award_skill activity_track derived_award
train_library train_library_folder train_library_place train_library_routine train_routine xp_forecast_plan body_mass_reading bag_item
equipment_drop equipment_discovery session_drop skill_pet kinetics_forge kinetics_ledger lamp_spend clue_scroll journey_spend fight pile_item
diary_outing diary_reward_claim gear_wear whetstone_use whetstone_roll data_left_out hevy_workout_left_out player_name""".split())
SKILLS = """chest back shoulders biceps triceps forearms quads hamstrings glutes calves core endurance conditioning flexibility prayer""".split()
PRIMARY = {"chest", "back", "quads", "hamstrings", "glutes", "endurance", "conditioning"}
ENTRIES = """SELECT e.user_id u, e.occurred_at at, e.skill s, e.part part, e.xp * CASE WHEN e.kind <> 'earned' THEN 1.0
    WHEN o.status = 'pending' THEN 0.0 ELSE COALESCE(o.multiplier_numerator * 1.0 / o.multiplier_denominator, 1.0) END x FROM (
  SELECT user_id, workout_id, skill, kind, xp, occurred_at, 'paid' part FROM {0}.xp_event UNION ALL
  SELECT user_id, workout_id, skill, 'earned', xp_bonus, occurred_at, 'won back' FROM {0}.muscle_memory_event) e
  LEFT JOIN {0}.recovery_energy_xp_outcome o ON o.user_id = e.user_id AND o.workout_id = COALESCE((SELECT y.energy_workout_id
    FROM {0}.activity y WHERE y.user_id = e.user_id AND y.activity_id = e.workout_id), e.workout_id)
  UNION ALL SELECT user_id, occurred_at, skill, 'faded', -xp_removed FROM {0}.skill_decay_event ORDER BY at"""
bad = []


def say(good, what, more=""):
    print("ok  " if good else "STOP", what, more)
    good or bad.append(what)


def opened(**files):
    db = sqlite3.connect(":memory:", uri=True)
    for name, path in files.items():
        # Read as a still file, which leaves nothing beside it, unless its log still holds something.
        log = f"{path}-wal"
        still = "" if os.path.exists(log) and os.path.getsize(log) else "&immutable=1"
        db.execute(f"ATTACH 'file:{path}?mode=ro{still}' AS {name}")
    db.execute("PRAGMA query_only=ON")
    return lambda sql, *values: db.execute(sql, values).fetchall()


def tables(ask, s):
    return {r[0] for r in ask(f"SELECT name FROM {s}.sqlite_schema WHERE type='table'")}


def columns(ask, s, t):
    return [r[1] for r in ask(f"PRAGMA {s}.table_info('{t}')")]


CURVE, points = [0], 0
for n in range(1, 99):
    points += int(n + 300 * 2 ** (n / 7))
    CURVE.append(points // 4)


def level(xp):
    return max(1, sum(int(xp) >= need for need in CURVE))


def power(levels):
    weight = {s: 8 if s in PRIMARY else 3 for s in SKILLS}
    return (sum(weight[s] * levels.get(s, 1) for s in SKILLS) + sum(weight.values()) // 2) // sum(weight.values())


def standing(ask, s):
    """For each player: the levels now, the best that v58 names (all that was ever paid) and the best really stood at."""
    players = {}
    for user, at, skill, part, xp in ask(ENTRIES.format(s)):
        players.setdefault(user, []).append((at, skill, part, xp))
    for user, rows in players.items():
        total, paid, now, held, best = {}, {}, {}, {}, 1
        for i, (at, skill, part, xp) in enumerate(rows):
            total[skill] = total.get(skill, 0) + xp
            if part == "paid":
                paid[skill] = paid.get(skill, 0) + xp
            now[skill] = level(total[skill])
            if i + 1 < len(rows) and rows[i + 1][0] == at:
                continue
            best = max(best, power(now))
            for k, v in now.items():
                held[k] = max(held.get(k, 1), v)
        said = {k: level(paid.get(k, 0)) for k in total}
        players[user] = dict(now=now, said=said, held=held, powerSaid=power(said), powerHeld=best)
    return players


def copy(before, after, today):
    ask = opened(b=before, a=after, t=today)
    steps = lambda s: [r[0] for r in ask(f"SELECT identifier FROM {s}.grdb_migrations ORDER BY rowid")]
    say(steps("a") == steps("b") + STEPS, "the two steps, in order", f"last: {steps('a')[-1]}")
    say(not ask("PRAGMA a.foreign_key_check"), "foreign keys")
    say(ask("PRAGMA a.integrity_check") == [("ok",)], "no damage")
    say(tables(ask, "a") == tables(ask, "b") and NEVER <= tables(ask, "a"), "the same tables")
    if bad:
        return
    say(not any(ask(f"SELECT COUNT(*) FROM a.{t} WHERE {c} IS NOT NULL")[0][0] for t, c in COLUMNS.items()), "both new columns empty")

    def moved(t, s):
        cols = ",".join(f'"{c}"' for c in columns(ask, "b", t) if c in columns(ask, s, t))
        gone = lambda x, y: ask(f'SELECT COUNT(*) FROM (SELECT {cols} FROM {x}."{t}" EXCEPT SELECT {cols} FROM {y}."{t}")')[0][0]
        return gone("b", s), gone(s, "b")

    for t in sorted(tables(ask, "b") - {"grdb_migrations"}):
        now = moved(t, "a")
        if t in NEVER and now != (0, 0):
            say(False, t, f"rows gone or changed, rows new: {now}")
        elif now != (0, 0):
            print("look", t, "rows gone or changed, rows new:", now, "today's server:", moved(t, "t") if t in tables(ask, "t") else None)
    say(not bad, "XP, Kinetics, gear, runs, lifts, routines and plans: every row as it was", f"{len(NEVER)} tables")
    say(moved("exercise_template", "a")[0] == 0, "no exercise gone or rewritten")
    old, new, today = (standing(ask, s) for s in "bat")
    say(all(new[u]["said"] == old[u]["said"] for u in old), "the number that the rules use: what may be worn, where double XP ends")
    same, clock = (all(new[u]["now"] == other[u]["now"] for u in old) for other in (old, today))
    say(same or clock, "levels now", "" if same else "moved as on today's server: the clock")
    say(all(new[u]["held"] == old[u]["held"] and new[u]["powerHeld"] == old[u]["powerHeld"] for u in old), "bests really stood at")
    for one in new.values():
        lower = [s for s in SKILLS if one["held"].get(s, 1) < one["said"].get(s, 1)]
        gone = [s for s in lower if one["held"][s] <= one["now"][s]]
        higher = [s for s in SKILLS if one["held"].get(s, 1) > one["said"].get(s, 1)]
        print("WILL READ DIFFERENTLY, and is meant to. Best lower:", ", ".join(lower) or "none", "| so low that none is named:", ", ".join(gone) or "none",
              "| best higher:", ", ".join(higher) or "none", "| Power's best:",
              "lower" if one["powerHeld"] < one["powerSaid"] else "higher" if one["powerHeld"] > one["powerSaid"] else "the same")
    print("Runs with a track, which are all that the ghost's score counts:", ask("SELECT COUNT(*) FROM a.activity_track")[0][0])


HTTP = r"""exec 3<>/dev/tcp/127.0.0.1/8080; k=$READ_API_KEY; [ "$1" = GET ] || k=$APP_WRITE_API_KEY
printf '%s /%s HTTP/1.1\r\nHost: localhost\r\nAuthorization: %s\r\n%sConnection: close\r\n\r\n' "$1" "$2" "$k" "$3" >&3; cat <&3"""
INSIDE = ["docker", "exec", NAME]


def http(method, path, header=""):
    said = subprocess.run([*INSIDE, "bash", "-c", HTTP, "ask", method, path, header and header + "\r\n"],
                          capture_output=True, timeout=300).stdout.decode()
    head, _, body = said.partition("\r\n\r\n")
    if head.split()[1:2] == ["429"]:  # Thirty deletions or questions a minute.
        time.sleep(61)
        return http(method, path, header)
    try:
        return int(head.split()[1]), json.loads(body) if body.strip() else None
    except (IndexError, ValueError):
        return 0, None


def skills(header=""):
    # As the app asks: with XP faded to this second, which is also what the page of a deletion counts from. Without
    # this header the server answers with the XP of its last count, and sends no bests at all.
    status, page = http("GET", "skills", "X-Ironroad-Decay-Forecast: 1" + (header and "\r\n" + header))
    if status != 200:
        sys.exit(f"STOP: the practice server answers {status} to /skills")
    return page


def total(page):
    return sum(s["totalXP"] for s in page["skills"])


def levels(page):
    return {s["skill"]: s["level"] for s in page["skills"]}


def purse(page):
    k = page["kinetics"]
    return -k["shortThousandths"] if k.get("shortThousandths") else k.get("thousandths") or k["balance"] * 1000


def alike(one, two):
    return abs(total(one) - total(two)) < 3 and levels(one) == levels(two) and purse(one) == purse(two)


def switched():
    """What the three settings of this release turn on: stretches, the two lifting visitors and the three of Apple Health."""
    (one, train), (two, events) = http("GET", "train"), http("GET", "events")
    if (one, two) != (200, 200):
        say(False, "/train and /events answer", f"status {one} and {two}")
        return None
    return train["parts"].get("stretch", False), events.get("liftingEnabled", False), sorted(events.get("healthVisitors") or {})


def delete(after, figures):
    ask = opened(a=after)
    say(switched() == (True, True, ["floating_llama", "stoker", "willow"]), "stretches and the five visitors are on")
    ids = lambda sql, *values: [r[0] for r in ask(sql, *values)]
    newest = lambda more: ids(f"""SELECT l.workout_id FROM a.workout_log l JOIN a.kinetics_forge k ON k.user_id = l.user_id
        AND k.workout_id = l.workout_id AND k.current_units > 0 WHERE l.deleted_at IS NULL AND {more} ORDER BY l.ended_at DESC""")
    lifts = newest("""l.workout_id NOT LIKE 'activity-%' AND l.workout_id NOT LIKE 'derived-%' AND EXISTS (SELECT 1 FROM a.session_drop d
        WHERE d.user_id = l.user_id AND d.workout_id = l.workout_id AND d.opened_at IS NOT NULL)""")
    mixed = newest("""EXISTS (SELECT 1 FROM a.activity_record r WHERE r.user_id = l.user_id AND r.source_workout_id = l.workout_id AND r.source = 'hevy'
        AND r.link_state IN ('founding', 'linked'))""")
    solved = newest("EXISTS (SELECT 1 FROM a.clue_scroll s WHERE s.user_id = l.user_id AND s.completed_workout_id = l.workout_id)")
    outings = newest("""l.workout_id LIKE 'activity-%' AND NOT EXISTS (SELECT 1 FROM a.activity_record r WHERE r.user_id = l.user_id
        AND r.activity_id = l.workout_id AND r.source = 'hevy')""")
    did = {"deleted": [], "hidden": [], "stays": []}
    place = lambda workout: f"workouts/{quote(workout, safe='')}"
    # The best of each skill, as the server says it and as it is worked out here.
    page = skills("X-Ironroad-Bests-Held: 1")
    say(not any("bestHeldLevel" in s for s in skills()["skills"]), "an app from before is not sent the new bests")
    held, mine = {s["skill"]: s.get("bestHeldLevel") for s in page["skills"]}, max(standing(ask, "a").values(), key=lambda one: len(one["now"]))
    say(held == {s: max(mine["held"].get(s, 1), levels(page)[s]) for s in held} and page.get("bestPower") == mine["powerHeld"],
        "the server's bests are the levels really stood at")

    # The older apps' Delete, which hides. The run or row in a hidden lift then stands in the Log by itself.
    start, had = skills(), http("GET", "my-data/hidden-workouts")[1] or {}
    lift = [mixed.pop()] if mixed else []
    did["hidden"] = lift + ([outings.pop()] if outings else [])
    for workout in lift:
        did["stays"] = ids("SELECT activity_id FROM a.activity_record WHERE source_workout_id = ? AND link_state IN ('founding', 'linked')", workout)
    say(all(http("DELETE", place(w))[0] == 204 for w in did["hidden"]) and purse(skills()) <= purse(start), "the older apps' Delete still hides")
    status, hidden = http("GET", "my-data/hidden-workouts")
    say(status == 200 and hidden["count"] == had.get("count", 0) + len(did["hidden"]), "Settings counts the hidden ones")
    if status == 200:
        log = lambda: [(s, (page or {}).get("totalXP")) for s, page in (http("GET", place(w)) for w in did["stays"])]
        start, before = skills(), log()
        say(http("DELETE", f"my-data/hidden-workouts?stamp={quote(hidden['stamp'], safe='')}")[0] == 200 and alike(start, skills()),
            "deleting the hidden ones changes no XP, level or Kinetics")
        say(all(s == 200 for s, _ in before) and log() == before, "a run or row of a hidden lift stays, with its XP", str(len(before)))
        low = "SELECT 1 FROM a.recovery_energy_xp_outcome WHERE workout_id = ? AND multiplier_numerator <> multiplier_denominator"
        if not any(ids(low, w) for w in lift):
            print("look  no hidden run or row here was paid at another Energy than normal, so that was a weak try")
    did["hidden"] += ids("SELECT workout_id FROM a.workout_log WHERE deleted_at IS NOT NULL AND title <> 'Workout'")

    def one(what, workouts):
        workouts = [w for w in workouts if w not in did["deleted"] + did["hidden"]]
        if not workouts:
            print("look", what, "is not on this copy, or was deleted above")
            return
        for workout in workouts:  # 404: it is a part of another workout, or went with one above.
            path, start = f"my-data/{place(workout)}", skills()
            status, asked = http("GET", path)
            if status != 404:
                break
        say(status == 200, f"{what}: the question", f"status {status}")
        if status != 200:
            return
        print("     it names", ", ".join(f"{len(asked[k])} {k}" for k in ("levels", "items", "charges", "pets", "medals", "records")),
              "and", asked["achievements"], "achievements")
        say(alike(start, skills()), f"{what}: asking changes nothing")
        say(http("DELETE", path)[0] == 400, f"{what}: refused without the question")
        say(http("DELETE", path + "?stamp=0")[0] == 409, f"{what}: refused with another question's answer")
        status, done = http("DELETE", f"{path}?stamp={quote(asked['stamp'], safe='')}")
        # XP fades by the second, so its two totals may differ. Their difference is held to below.
        did["deleted"].append(workout)
        told = [{k: v for k, v in (page or {}).items() if k not in ("xpBefore", "xpAfter")} for page in (asked, done)]
        say(status == 200 and told[0] == told[1], f"{what}: what was done is what was asked", f"status {status}")
        end = skills()
        say(abs(total(end) - total(start) - asked["xpAfter"] + asked["xpBefore"]) < 3, f"{what}: XP falls by what the page said")
        fell = {s: (levels(start)[s], levels(end)[s]) for s in levels(end) if levels(start)[s] != levels(end)[s]}
        say(fell == {r["skill"]: (r["before"], r["after"]) for r in asked["levels"]}, f"{what}: levels fall as the page said")
        say(purse(end) == asked["balanceThousandths"], f"{what}: the purse is what the page said", "below nothing" if purse(end) < 0 else "")
        say(http("GET", path)[0] == 404 and http("GET", place(workout))[0] == 404, f"{what}: it is gone")

    one("a lift with a run, ride or row in it", mixed)
    one("a lift that solved a clue scroll", solved)
    one("a lift", lifts)
    one("a run, ride or row", outings)
    json.dump(did, open(f"{figures}/deleted.json", "w"))  # Ids alone, for `left`. It goes with the folder.


# Where the id of a deleted workout may stay: that it was there, that it is gone and what it cost. Of the last four, a
# plan is the known exception: one that repeats the workout keeps a copy of it, with its name.
STAY = set("""workout_log data_left_out hevy_workout_left_out diary_notice item_drink_source projection_run random_event random_event_reward
recovery_energy_debit_revision recovery_energy_workout_debit recovery_energy_check recovery_energy_xp_outcome workout_import_queue
workout_import_state workout_revision_application ingest xp_award xp_event kinetics_ledger worn_gear_record clue_scroll xp_forecast_plan""".split())
# What a workout that was only hidden loses as well, once the hidden ones are deleted. It keeps what it won.
NO_MORE = set("""workout_exercise workout_exercise_attribution workout_set workout_set_xp workout_base_award workout_scoring_input
workout_calculation_receipt workout_calculation_set workout_calculation_skill workout_revision muscle_memory_event game_event derived_award
logged_workout gear_wear energy_history_origin_amount energy_history_adjustment lifting_reattribution_operation""".split())
# These hold the names of routines and plans, which a workout often shares.
ROUTINES = set("""xp_forecast_plan xp_forecast_library xp_forecast_nudge train_library_routine train_library_folder train_library train_routine
own_exercise exercise_template""".split())


def texts(ask, s):
    """Every row that holds text: its table and its texts, in small letters. Lists within a report are taken apart."""
    for t in sorted(tables(ask, s) - {"grdb_migrations"}):
        for row in ask(f'SELECT * FROM {s}."{t}"'):
            whole, parts = [], []
            for value in row:
                value = value.decode("utf8", "ignore") if isinstance(value, bytes) else value
                if not isinstance(value, str):
                    continue
                try:
                    report = json.loads(value) if value[:1] in "{[" else None
                except ValueError:
                    report = None
                if t == "lifting_reattribution_operation" and isinstance(report, dict):
                    parts += [json.dumps(p, ensure_ascii=False).lower() for v in report.values() if isinstance(v, list) for p in v]
                else:
                    whole.append((json.dumps(report, ensure_ascii=False) if report is not None else value).lower())
            for piece in ([whole] if whole else []) + [[p] for p in parts]:
                yield t, piece


def left(after, figures):
    ask = opened(a=after, f=f"{figures}/ironroad.sqlite")
    did = json.load(open(f"{figures}/deleted.json"))
    deleted, hidden, stays = did["deleted"], did["hidden"], did["stays"]
    marks = lambda ids: ",".join("?" * len(ids))
    now = {r[0]: r for r in ask("SELECT workout_id, title, started_at, deleted_at FROM f.workout_log")}
    say(len(deleted) >= 2 and hidden and all(now[i][3] for i in deleted + hidden), "deleted on the practice server",
        f"{len(deleted)}, and {len(hidden)} of the hidden")
    say(all(r[1] == "Workout" and r[2] is None for r in now.values() if r[3]), "of each, no name and no start in the Log")
    # A run, ride or row has a record with an id of its own, and so has one that was a part of a lift.
    parts = {i.lower() for i in deleted} | {i.lower() for r in ask(f"""SELECT activity_id, record_id, source_workout_id FROM a.activity_record
        WHERE activity_id IN ({marks(deleted)}) OR source_workout_id IN ({marks(deleted)})""", *deleted, *deleted) for i in r}
    whole = {i.lower() for i in hidden}
    # The name of a lift may stand in other lifts' names too. There one of those, or its result, has to be named beside it.
    titles = {i: json.dumps(title, ensure_ascii=False)[1:-1].lower() for i, title in ask("SELECT workout_id, title FROM a.workout_log")}
    results = ask("SELECT workout_id, event_id FROM f.game_event")
    names = {}
    for name in {titles[i] for i in deleted + hidden if not i.startswith(("activity-", "derived-"))}:
        theirs = {i for i, title in titles.items() if name in title and not now[i][3]}
        names[name] = {i.lower() for i in theirs} | {event.lower() for i, event in results if i in theirs}
    ids, titled, plans = {}, {}, 0
    for t, piece in texts(ask, "f"):
        gone = any(i in v for v in piece for i in parts)
        was = any(v == i or f'"{i}"' in v for v in piece for i in whole)
        if gone or was:
            fault = gone and t not in STAY or was and t in NO_MORE
            ids[t, fault] = ids.get((t, fault), 0) + 1
        for name, theirs in names.items():
            if any(name in v for v in piece):
                if t in ROUTINES:
                    plans += 1
                elif not any(i in v for v in piece for i in theirs):
                    titled[t] = titled.get(t, 0) + 1
    for (t, fault), rows in sorted(ids.items()):
        say(False, t, f"{rows} rows still name one") if fault else print("look", t, rows, "rows keep the id of one")
    say(not any(fault for _, fault in ids), "nothing else of them, by id")
    say(not titled, "no name of a deleted lift is left", ", ".join(f"{t} {n}" for t, n in titled.items()))
    print("look  plans and routines of the same names:", plans)
    everyone = deleted + hidden
    say(not ask(f"SELECT 1 FROM f.xp_event WHERE kind = 'earned' AND workout_id IN ({marks(everyone)})", *everyone), "no XP of theirs")
    say(not ask(f"SELECT 1 FROM f.kinetics_forge WHERE current_units > 0 AND workout_id IN ({marks(everyone)})", *everyone), "no Kinetics of theirs")
    paid = f"""SELECT a.activity_id, o.status, o.pre_workout_balance, o.multiplier_numerator, o.multiplier_denominator FROM {{0}}.activity a
        LEFT JOIN {{0}}.recovery_energy_xp_outcome o ON o.workout_id = a.energy_workout_id WHERE a.activity_id IN ({marks(stays)}) ORDER BY 1"""
    say(ask(paid.format("a"), *stays) == ask(paid.format("f"), *stays) and all(ask("SELECT 1 FROM f.xp_event WHERE kind = 'earned' AND workout_id = ?", i)
        for i in stays), "the run or row of a hidden lift is still paid, at the same Energy", str(len(stays)))
    for t in ("workout_set", "workout_exercise"):
        rows = ask(f"""SELECT COUNT(*) FROM (SELECT * FROM a.{t} WHERE workout_id NOT IN (SELECT workout_id FROM f.workout_log
            WHERE deleted_at IS NOT NULL) EXCEPT SELECT * FROM f.{t})""")
        say(rows[0][0] == 0, f"every row of the other workouts in {t}")
    say(not ask("PRAGMA f.foreign_key_check") and ask("PRAGMA f.integrity_check") == [("ok",)], "foreign keys, no damage")


def own(folder):
    sys.path.insert(0, "scripts")
    import snapshot_rehearsal as tool
    folder = Path(folder).resolve()
    state = json.load(open(folder / "state.json"))
    commit, looks = state["settings_commit"], state["predeploy_checks"] or []
    if not commit:
        sys.exit("STOP: the rehearsal does not know which commit v58's settings are from")
    for name in ("v58.toml", "v58.env"):
        (folder / name).unlink(missing_ok=True)
    tool.private_file(folder / "v58.toml", subprocess.run(["git", "show", f"{commit}:fly.toml"], capture_output=True, text=True, check=True).stdout)
    tool.boot_environment(folder / "v58.env", commit, keys_from=Path(state["bootcheck"]["directory"]) / "boot.env")
    has = tool.server_settings(commit)
    say("stretch" not in has["IRONROAD_TRAIN_PARTS"].split(",") and not {"LIFTING_VISITORS_ENABLED", "HEALTH_VISITORS_ENABLED"} & set(has),
        "v58's settings have no stretches and none of the five visitors", f"commit {commit[:9]}")
    print("Only to undo Server v59, after `docker logout registry.fly.io`, and before any workout is deleted in the new app:\n ",
          tool.deploy_command(state, only_machines=not any(look.get("flyctl_only_machines") is False for look in looks),
                              image=tool.rehearsal_run_image(state), settings=str(folder / "v58.toml")))


def back():
    page = skills()
    say(len(page["skills"]) == 15 and page["kinetics"]["balance"] >= 0, "v58 reads what v59 wrote")
    say(http("GET", "workouts")[0] == 200, "v58 shows the Log")
    say(switched() == (False, False, []), "stretches and the five visitors are off")
    say(http("GET", "my-data/workouts/none")[0] == 404, "v58 deletes nothing when the new app asks it to")


if __name__ == "__main__":
    {"copy": copy, "delete": delete, "left": left, "own": own, "back": back}[sys.argv[1]](*sys.argv[2:])
    print("GO" if not bad else "DO NOT DEPLOY: " + "; ".join(bad))
