"""The checks beside the rehearsal of Server v60 (2026-12-29-night-2-note.md, section 3).

    copy BEFORE AFTER TODAY   three databases of the rehearsal: did the deploy itself change anything of the player's?
    delete AFTER              deletes workouts on the PRACTICE server `ironroad-figures`, and holds each answer to its question
    left AFTER FIGURES        after `docker stop`: what is left of them in the practice server's own database
    back                      the same database under v59's image, on the practice server again

It prints names of tables, names of skills and counts: never a workout's name, an id, a key or a figure of a player's.
It has no address but the practice container's, which has no network.
"""
import json, os, sqlite3, subprocess, sys, time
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
    """For each player: the levels now, the best that v59 names (all that was ever paid) and the best really stood at."""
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
    status, page = http("GET", "skills", header)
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


def delete(after):
    ask = opened(a=after)
    newest = lambda more: [r[0] for r in ask(f"""SELECT l.workout_id FROM a.workout_log l JOIN a.kinetics_forge k ON k.user_id = l.user_id
        AND k.workout_id = l.workout_id AND k.current_units > 0 WHERE l.deleted_at IS NULL AND {more} ORDER BY l.ended_at DESC""")]
    lifts = newest("""l.workout_id NOT LIKE 'activity-%' AND l.workout_id NOT LIKE 'derived-%' AND EXISTS (SELECT 1 FROM a.session_drop d
        WHERE d.user_id = l.user_id AND d.workout_id = l.workout_id AND d.opened_at IS NOT NULL)""")
    mixed = newest("""EXISTS (SELECT 1 FROM a.activity_record r WHERE r.user_id = l.user_id AND r.source_workout_id = l.workout_id AND r.source = 'hevy'
        AND r.link_state IN ('founding', 'linked'))""")
    solved = newest("EXISTS (SELECT 1 FROM a.clue_scroll s WHERE s.user_id = l.user_id AND s.completed_workout_id = l.workout_id)")
    outings = newest("l.workout_id LIKE 'activity-%'")
    # The best of each skill, as the server says it and as it is worked out here.
    page = skills("X-Ironroad-Bests-Held: 1")
    say(not any("bestHeldLevel" in s for s in skills()["skills"]), "an app from before is not sent the new bests")
    held, mine = {s["skill"]: s.get("bestHeldLevel") for s in page["skills"]}, max(standing(ask, "a").values(), key=lambda one: len(one["now"]))
    say(held == {s: max(mine["held"].get(s, 1), levels(page)[s]) for s in held} and page.get("bestPower") == mine["powerHeld"],
        "the server's bests are the levels really stood at")

    deleted = set()

    def one(what, workouts):
        workouts = [w for w in workouts if w not in deleted]
        if not workouts:
            print("look", what, "is not on this copy, or was deleted above")
            return
        for workout in workouts:  # 404: it is a part of another workout, or went with one above.
            path, start = f"my-data/workouts/{quote(workout, safe='')}", skills()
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
        deleted.add(workout)
        told = [{k: v for k, v in (page or {}).items() if k not in ("xpBefore", "xpAfter")} for page in (asked, done)]
        say(status == 200 and told[0] == told[1], f"{what}: what was done is what was asked", f"status {status}")
        end = skills()
        say(abs(total(end) - total(start) - asked["xpAfter"] + asked["xpBefore"]) < 3, f"{what}: XP falls by what the page said")
        fell = {s: (levels(start)[s], levels(end)[s]) for s in levels(end) if levels(start)[s] != levels(end)[s]}
        say(fell == {r["skill"]: (r["before"], r["after"]) for r in asked["levels"]}, f"{what}: levels fall as the page said")
        say(purse(end) == asked["balanceThousandths"], f"{what}: the purse is what the page said", "below nothing" if purse(end) < 0 else "")
        say(http("GET", path)[0] == 404 and http("GET", f"workouts/{quote(workout, safe='')}")[0] == 404, f"{what}: it is gone")

    one("a lift with a run, ride or row in it", mixed)
    one("a lift that solved a clue scroll", solved)
    one("a lift", lifts)
    one("a run, ride or row", outings)
    # The older apps' Delete, which hides.
    start = skills()
    say(any(http("DELETE", f"workouts/{quote(o, safe='')}")[0] == 204 for o in outings) and purse(skills()) <= purse(start), "the older apps' Delete still hides")
    status, hidden = http("GET", "my-data/hidden-workouts")
    known = ask("SELECT COUNT(*) FROM a.workout_log WHERE deleted_at IS NOT NULL")[0][0]
    say(status == 200 and hidden["count"] == known + 1, "Settings counts the hidden ones")
    if status == 200:
        start = skills()
        say(http("DELETE", f"my-data/hidden-workouts?stamp={quote(hidden['stamp'], safe='')}")[0] == 200 and alike(start, skills()),
            "deleting the hidden ones changes nothing else")


def left(after, figures):
    ask = opened(a=after, f=figures)
    gone = [r[0] for r in ask("SELECT workout_id FROM f.workout_log WHERE deleted_at IS NOT NULL")]
    new = [i for i in gone if ask("SELECT 1 FROM a.workout_log WHERE workout_id = ? AND deleted_at IS NULL", i)]
    marks = lambda ids: ",".join("?" * len(ids))
    # A run, ride or row that was a part of one has an id of its own.
    parts = [i for r in ask(f"""SELECT activity_id, record_id FROM a.activity_record WHERE link_state IN ('founding', 'linked')
        AND source_workout_id IN ({marks(new)})""", *new) for i in r]
    new += [i for i in dict.fromkeys(parts) if i not in new]
    say(len(new) >= 3, "deleted on the practice server", str(len(new)))
    # The one that the older Delete hid keeps what it won: that is no second deletion.
    hid = [i for i in new if ask("SELECT 1 FROM f.kinetics_forge WHERE workout_id = ?", i)]
    say(len(hid) == 1, "only the hidden one keeps its loot", str(len(hid)))
    say(not ask(f"SELECT 1 FROM f.workout_log WHERE workout_id IN ({marks(gone)}) AND (title <> 'Workout' OR started_at IS NOT NULL)", *gone),
        "of each, no name and no start")
    must = """workout_exercise workout_set workout_set_xp workout_revision activity activity_record activity_track derived_award logged_workout
        game_event session_drop skill_pet gear_wear muscle_memory_event diary_outing energy_history_source""".split()
    names = {"workout_id", "source_workout_id", "activity_id", "award_id", "source_id", "record_id", "outing_id", "energy_workout_id"}
    for t in sorted(tables(ask, "f") - {"workout_log"}):
        held = [c for c in columns(ask, "f", t) if c in names]
        those = [i for i in new if i not in hid] if t in ("session_drop", "skill_pet") else new
        rows = sum(ask(f'SELECT COUNT(*) FROM f."{t}" WHERE {c} IN ({marks(those)})', *those)[0][0] for c in held)
        if rows and t in must:
            say(False, t, f"{rows} rows still name one")
        elif rows:
            print("look", t, rows, "rows still name one")
    say(not ask(f"SELECT 1 FROM f.xp_event WHERE kind = 'earned' AND workout_id IN ({marks(new)})", *new), "no XP of theirs")
    say(not ask(f"SELECT 1 FROM f.kinetics_forge WHERE current_units > 0 AND workout_id IN ({marks(new)})", *new), "no Kinetics of theirs")
    for t in ("workout_set", "workout_exercise"):
        rows = ask(f"SELECT COUNT(*) FROM (SELECT * FROM a.{t} WHERE workout_id NOT IN ({marks(gone)}) EXCEPT SELECT * FROM f.{t})", *gone)
        say(rows[0][0] == 0, f"every row of the other workouts in {t}")
    say(not ask("PRAGMA f.foreign_key_check") and ask("PRAGMA f.integrity_check") == [("ok",)], "foreign keys, no damage")


def back():
    page = skills()
    say(len(page["skills"]) == 15 and page["kinetics"]["balance"] >= 0, "v59 reads what v60 wrote")
    say(http("GET", "workouts")[0] == 200, "v59 shows the Log")
    say(http("GET", "my-data/workouts/none")[0] == 404, "v59 deletes nothing when the new app asks it to")


if __name__ == "__main__":
    {"copy": copy, "delete": delete, "left": left, "back": back}[sys.argv[1]](*sys.argv[2:])
    print("GO" if not bad else "DO NOT DEPLOY: " + "; ".join(bad))
