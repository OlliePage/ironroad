#!/usr/bin/env python3
"""The rehearsal itself, on the machine on Fly that holds the restored volume.

It does what `rehearse` and `bootcheck` in tools/scripts/snapshot_rehearsal.py do on a
Mac, with their own functions: the new server upgrades a copy of the snapshot,
starts a second time, and today's server starts on the result. Docker is not
here, so each server image is unpacked beside this program and starts with its
own files as its root (`enter.sh`).

The volume is only read. Every copy is made under /work, on the machine's own
disk, which is empty again whenever the machine starts. Logs, and whatever the
servers answer, stay there too. What leaves is the answer that facts.py allows.

    inside.py start --run 1 [--compare-routines]   # begins, and returns at once
    inside.py answer                               # how far it is, and what it found
"""

import argparse
import contextlib
import http.client
import json
import os
from pathlib import Path
import re
import shutil
import signal
import sqlite3
import subprocess
import sys
import time

HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE), str(HERE.parent), str(HERE.parents[1] / "qa")]

import facts
import snapshot_rehearsal as old
from migration_ledger import expected_applied_identifiers

DATABASE = old.DATABASE
OWNER = "owner"
# What the two shells in enter.sh add by themselves.
SHELLS_OWN = {"PWD", "OLDPWD", "SHLVL", "_"}
PATH_IN_IMAGE = "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"


class Stop(Exception):
    """A check failed, and the answer says which."""


class Room:
    """How a server image starts on this machine. The tests have one of their own."""

    source = Path("/data")
    work = Path("/work")
    made_from = Path("/room/made-from.json")
    # What today's server is set to, when the release changes only settings.
    todays_settings = Path("/room/todays-settings.json")
    itself = (sys.executable, str(Path(__file__).resolve()))
    processes = Path("/proc")
    user = 10001
    pause = 1.0

    def start(self, image, data, settings, program, log):
        for path in (data, *data.rglob("*")):
            os.chown(path, self.user, self.user)
        return subprocess.Popen(
            ["unshare", "--net", "--mount", str(HERE / "enter.sh"), f"/{image}", str(data), *program],
            # Nothing of this machine's own: Fly gives it the live server's keys.
            env={"PATH": PATH_IN_IMAGE, "HOME": "/nonexistent", **settings},
            stdin=subprocess.DEVNULL,
            stdout=log,
            stderr=subprocess.STDOUT,
        )

    def ask(self, process, settings, paths):
        """What that server says to each path. It can only be reached from its
        own network."""
        said = subprocess.run(
            ["nsenter", "--net", "--target", str(process.pid), *self.itself, "ask"],
            input=json.dumps([int(settings["PORT"]), settings["READ_API_KEY"], paths]),
            capture_output=True,
            text=True,
            timeout=600,
        )
        return json.loads(said.stdout)


def ask(port, key, paths):
    """As `ask_server` does through Docker: the status and the JSON, by path."""
    answers = {}
    for path in paths:
        try:
            connection = http.client.HTTPConnection("127.0.0.1", port, timeout=300)
            connection.request("GET", "/" + path, headers={"Authorization": key})
            response = connection.getresponse()
            answers[path.split("?")[0]] = [response.status, json.loads(response.read())]
        except (OSError, ValueError, http.client.HTTPException):
            answers[path.split("?")[0]] = [0, None]
    return answers


# ------------------------------------------------------------ what may be told


def schema_names(database):
    """The names of the tables, their columns and their indexes."""
    with contextlib.closing(sqlite3.connect(database)) as db:
        tables = [name for (name,) in db.execute("SELECT name FROM sqlite_schema WHERE type IN ('table', 'index')")]
        columns = [
            name
            for (name,) in db.execute(
                "SELECT DISTINCT c.name FROM sqlite_schema m JOIN pragma_table_info(m.name) c WHERE m.type = 'table'"
            )
        ]
    return set(tables) | set(columns)


def quoted(name):
    return '"' + name.replace('"', '""') + '"'


def explain(before, after, table):
    """How a table that should be the same is not: how many rows and of how many
    players, in which columns and which way. Never a value, and never a key."""
    told = {"table": table}
    with contextlib.closing(sqlite3.connect(after)) as db:
        db.execute("ATTACH ? AS was", (str(before),))

        def number(sql):
            return db.execute(sql).fetchone()[0]

        name = quoted(table)
        now = {row[1]: row[5] for row in db.execute(f"PRAGMA main.table_info({name})")}
        then = {row[1]: row[5] for row in db.execute(f"PRAGMA was.table_info({name})")}
        told["before"] = number(f"SELECT COUNT(*) FROM was.{name}")
        if not now:
            return told | {"after": 0, "gone": told["before"], "readable": True}
        told["after"] = number(f"SELECT COUNT(*) FROM main.{name}")
        keys = [column for column in then if then[column]]
        if not keys or not set(keys) <= now.keys():
            keys = ["rowid"]
        same_row = " AND ".join(f"n.{quoted(key)} IS o.{quoted(key)}" for key in keys)
        lost = f"was.{name} o WHERE NOT EXISTS (SELECT 1 FROM main.{name} n WHERE {same_row})"
        added = f"main.{name} n WHERE NOT EXISTS (SELECT 1 FROM was.{name} o WHERE {same_row})"
        both = f"was.{name} o JOIN main.{name} n ON {same_row}"
        shared = [column for column in then if column in now and column not in keys]
        differ = " OR ".join(f"o.{quoted(c)} IS NOT n.{quoted(c)}" for c in shared) or "0"
        told |= {
            "gone": number(f"SELECT COUNT(*) FROM {lost}"),
            "new": number(f"SELECT COUNT(*) FROM {added}"),
            "changed": number(f"SELECT COUNT(*) FROM {both} WHERE {differ}"),
            "columns": {},
            "readable": True,
        }
        for column in shared:
            o, n = f"o.{quoted(column)}", f"n.{quoted(column)}"
            numbers = f"typeof({o}) IN ('integer', 'real') AND typeof({n}) IN ('integer', 'real')"
            row = db.execute(
                f"SELECT COUNT(*), SUM({n} IS NULL), SUM({o} IS NULL), SUM({numbers} AND {n} > {o}), "
                f"SUM({numbers} AND {n} < {o}) FROM {both} WHERE {o} IS NOT {n}"
            ).fetchone()
            if row[0]:
                told["columns"][column] = dict(
                    zip(("changed", "emptied", "filled", "higher", "lower"), (value or 0 for value in row))
                )
        if "user_id" in then and "user_id" in now:
            touched = {
                user
                for sql in (f"SELECT o.user_id FROM {lost}", f"SELECT n.user_id FROM {added}")
                for (user,) in db.execute(sql)
            } | {user for pair in db.execute(f"SELECT o.user_id, n.user_id FROM {both} WHERE {differ}") for user in pair}
            told |= {"players": len(touched), "owner": OWNER in touched}
    return told


def damage(database, words):
    """What is wrong with a file that SQLite cannot vouch for."""
    try:
        with contextlib.closing(sqlite3.connect(database)) as db:
            found = [str(line) for (line,) in db.execute("PRAGMA integrity_check")]
        named = {word for line in found for word in re.findall(r"\w+", line)} & schema_names(database) & words["names"]
        return {"lines": len(found), "names": sorted(named), "readable": True}
    except sqlite3.DatabaseError:
        return {"readable": False}


def orphans(database, words):
    """Rows that point at one that is not there: how many, from which table to which."""
    with contextlib.closing(sqlite3.connect(database)) as db:
        found = db.execute("SELECT \"table\", parent, COUNT(*) FROM pragma_foreign_key_check GROUP BY 1, 2").fetchall()
    return [
        {"table": table, "parent": parent, "rows": rows}
        for table, parent, rows in found
        if {table, parent} <= words["names"]
    ]


def xp_logs(database, checked, words):
    """What old.xp_checks finds: whose two XP logs the server found to differ since
    the check with that number. Here only how many, and in which skills."""
    with contextlib.closing(sqlite3.connect(database)) as db:
        differ = [skill for (skill,) in db.execute(
            "SELECT skill FROM xp_check WHERE id > ? AND ABS(phone_xp - books_xp) > 1 ORDER BY id", (checked,))]
        missing = db.execute(
            "SELECT COUNT(*) FROM account WHERE closed_at IS NULL "
            "AND user_id NOT IN (SELECT user_id FROM xp_check WHERE id > ?)", (checked,)).fetchone()[0]
        any_at_all = db.execute("SELECT COUNT(*) FROM xp_check WHERE id > ?", (checked,)).fetchone()[0]
    if not differ and not missing and any_at_all:
        return {}
    return {"differ": len(differ), "not_compared": missing, "skills": sorted(set(differ) & words["names"])}


def read_log(text, names, words):
    """A server's log, in Ironroad's own words. A message with a value in it is
    only counted. Of an error: which it was, and where in the code."""
    told = {}
    crash = old.CRASH.search(text)
    if crash:
        told["crash"] = crash[1]
    messages, others, failures, places, codes, named = {}, {}, set(), set(), set(), set()
    for line in text.splitlines():
        # How far it had got.
        told["last"] = max((said for said in words["messages"] if said in line), key=len, default=told.get("last"))
        level = re.match(r"\S+ (notice|warning|error|critical)\b", line)
        if level:
            known = max((said for said in words["messages"] if said in line), key=len, default=None)
            if known:
                messages[level[1], known] = messages.get((level[1], known), 0) + 1
            else:
                others[level[1]] = others.get(level[1], 0) + 1
        if "Fatal error" in line or level and level[1] in ("error", "critical"):
            failures |= set(re.findall(r"\w+", line)) & words["failures"]
            codes |= {int(code) for code in re.findall(r"SQLite error (\d{1,5})\b", line)}
            named |= {word for word in re.findall(r"\w+", line) if "_" in word} & names & words["names"]
        places |= {(file, int(at)) for file, at in re.findall(r"\b(\w+\.swift):(\d{1,6})\b", line) if file in words["files"]}
    if told.get("last") is None:
        told.pop("last", None)
    if messages:
        told["messages"] = [
            {"level": level, "message": said, "times": times} for (level, said), times in sorted(messages.items())
        ]
    for name, found in {
        "others": others,
        "failures": sorted(failures),
        "places": [{"file": file, "line": at} for file, at in sorted(places)],
        "sqlite": sorted(codes),
        "names": sorted(named),
    }.items():
        if found:
            told[name] = found
    return told


# ---------------------------------------------------------------- one start


def sound(database):
    """What the old way asks of a file: whole, and every reference met."""
    try:
        whole = old.sqlite(database, "PRAGMA integrity_check;").strip() == "ok"
        met = old.sqlite(database, "PRAGMA foreign_key_check;").strip() == ""
    except old.CommandFailed as error:
        if not old.says_damaged(error.result):
            raise
        return False, False
    return whole, met


def copy_database(source, target):
    with contextlib.closing(sqlite3.connect(source)) as here, contextlib.closing(sqlite3.connect(target)) as there:
        here.backup(there)


def boot(room, image, name, data, plan, own=None):
    """Start one server image on a copy of the snapshot, wait until it listens,
    stop it, then read what it left behind, as `boot_on_copy` does with Docker.
    Returns what may be told, and what the server said of the routines."""
    database, log_path = data / DATABASE, room.work / f"{name}.log"
    before = room.work / f"{name}.before.sqlite"
    copy_database(database, before)
    fingerprints, words = plan["fingerprints"], plan["words"]
    exercises = old.exercise_rows(database)
    checked_before = old.xp_checks(database) if plan["compares_xp"] else None
    began = time.monotonic()
    with open(log_path, "wb") as log:
        process = room.start(image, data, plan["settings"], ["./ironroad-server"], log)

    def said():
        return log_path.read_text(encoding="utf-8", errors="replace")

    def watch(seconds, words_to_hear=None):
        """Follow the server until it says them, has crashed, has ended or is out
        of time, and return which of these it was."""
        crashed, deadline = False, time.monotonic() + seconds
        while time.monotonic() < deadline:
            text = said()
            # Asked first, because it can crash right after it has said them.
            if old.CRASH.search(text):
                if old.GAVE_UP in text:
                    return "crashed"
                crashed, deadline = True, min(deadline, time.monotonic() + 60)
            elif words_to_hear and words_to_hear in text:
                return "said"
            if process.poll() is not None:
                return "ended"
            time.sleep(room.pause)
        return "crashed" if crashed else "out of time"

    routines = None
    try:
        started = watch(plan["limit"], old.LISTENING)
        if started == "said" and plan["questions"]:
            routines = room.ask(process, plan["settings"], plan["questions"])
        if started == "said" and plan["compares_xp"]:
            watch(plan["compare_limit"], old.COMPARED)
        if started in ("said", "out of time") and process.poll() is None:
            process.send_signal(signal.SIGTERM)
            watch(plan["stop_limit"])
    finally:
        if process.poll() is None:
            process.kill()
        process.wait()
    text = said()
    code = process.returncode
    told = {"exit_code": code if code >= 0 else 128 - code, "seconds": int(time.monotonic() - began)}
    whole, met = sound(database)
    changed, applied, read = [], None, True
    if not whole:
        told["damaged"] = damage(database, words)
    try:
        applied, after = old.ledger(database), old.fingerprints(database, list(fingerprints))
        judged = [table for table in fingerprints if exercises is None or table != old.EXERCISES]
        for table in judged:
            if fingerprints[table] != "absent" and fingerprints[table] != after[table]:
                changed.append(explain(before, database, table))
                if table == "xp_event" and after[table] != "absent":
                    was, now = (float(value[table].split(":")[1]) for value in (fingerprints, after))
                    changed[-1]["xp"] = "the same" if was == now else "higher" if now > was else "lower"
        if exercises is not None:
            faults = old.exercise_faults(exercises, old.exercise_rows(database), own or {})
            told["exercises"] = [len(exercises), len(old.exercise_rows(database) or {})]
            if faults:
                changed.append({"table": old.EXERCISES, "exercises": faults})
        if whole and not met:
            told["orphans"] = orphans(database, words)
        names = schema_names(database)
    except (old.CommandFailed, sqlite3.DatabaseError) as error:
        if whole or isinstance(error, old.CommandFailed) and not old.says_damaged(error.result):
            raise
        read, applied, names = False, None, set()
    if applied != plan["ledger"]:
        found, wanted = applied or [], plan["ledger"]
        told["ledger"] = {
            "missing": [name for name in wanted if name not in found],
            "extra": [name for name in found if name not in wanted and name in words["migrations"]],
            "unknown": sum(name not in words["migrations"] for name in found),
            "order": found != wanted and sorted(found) == sorted(wanted),
        }
    if changed:
        told["changed"] = changed
    if plan["compares_xp"]:
        # A database without the server's migrations has no such log to read.
        found = xp_logs(database, checked_before, words) if applied == plan["ledger"] else {}
        if found:
            told["xp_logs"] = found
    told["checks"] = {
        "listened": old.LISTENING in text and started != "out of time",
        "exit_code_0": code == 0,
        "shut_down_cleanly": old.CLEAN_SHUTDOWN in text,
        "integrity_ok": whole,
        "foreign_keys_ok": met,
        "ledger_matches_rehearsal": applied == plan["ledger"],
        "protected_tables_unchanged": read and not changed,
    }
    if plan["compares_xp"]:
        told["checks"]["xp_logs_agree"] = not found
    log = read_log(text, names, words)
    if log:
        told["log"] = log
    return told, routines


# ------------------------------------------------------------ the whole of it


def shut_in(room, image, data, settings):
    """Whether a program of an image gets no network and no setting but its own,
    seen from where the server will stand. Asked before any server starts."""

    def output(*program):
        path = room.work / "room.log"
        with open(path, "wb") as log:
            code = room.start(image, data, settings, list(program), log).wait(timeout=120)
        if code:
            raise OSError("the room could not be entered")
        return path.read_text(errors="replace")

    routes = output("/bin/cat", "/proc/self/net/route").splitlines()[1:]
    routes6 = output("/bin/cat", "/proc/self/net/ipv6_route").splitlines()
    names = {entry.split("=", 1)[0] for entry in output("/usr/bin/env", "-0").split("\0") if entry.strip()}
    return {
        "no_network": not routes and all(route.split()[-1:] == ["lo"] for route in routes6),
        "only_its_own_settings": names <= settings.keys() | SHELLS_OWN | {"PATH", "HOME"},
    }


def read_settings(path):
    return dict(line.split("=", 1) for line in path.read_text().splitlines())


@contextlib.contextmanager
def exchanged(module, **parts):
    """The old script with another part or two, for as long as this lasts."""
    kept = {name: getattr(module, name) for name in parts}
    vars(module).update(parts)
    try:
        yield
    finally:
        vars(module).update(kept)


def rehearse(room, run, compare_routines, tell):
    """Every check of the old way, in its order. `tell` writes how far it is."""
    work, words = room.work, tell.words
    raw, base = work / "raw", work / "base.sqlite"
    raw.mkdir()
    for name in old.DATABASE_FILES:
        if (room.source / name).exists():
            shutil.copyfile(room.source / name, raw / name)
    if not (raw / DATABASE).exists() or not (raw / DATABASE).stat().st_size:
        raise FileNotFoundError("no database on the volume")
    copied = {"bytes": (raw / DATABASE).stat().st_size}
    if (raw / (DATABASE + "-wal")).exists():
        copied["wal_bytes"] = (raw / (DATABASE + "-wal")).stat().st_size
    try:
        # Held open meanwhile: the script reads only, and SQLite cannot open a file
        # that a server closed tidily for reading alone.
        with contextlib.closing(sqlite3.connect(raw / DATABASE)) as held:
            held.execute("SELECT COUNT(*) FROM sqlite_schema").fetchone()
            old.run([old.ROOT / "tools/scripts/verify-sqlite-backup.sh", raw / DATABASE, base], timeout=900)
    except (old.CommandFailed, sqlite3.DatabaseError) as error:
        if isinstance(error, sqlite3.OperationalError) or (
            # 65 is the script's own word for a copy that is not sound.
            isinstance(error, old.CommandFailed) and error.result.returncode != 65 and not old.says_damaged(error.result)
        ):
            raise
        whole, met = sound(base) if base.exists() else (False, False)
        tell(copy=copied | {"integrity_ok": whole, "foreign_keys_ok": met})
        raise Stop from None
    with contextlib.closing(sqlite3.connect(base)) as db:
        copied["tables"] = db.execute("SELECT COUNT(*) FROM sqlite_schema WHERE type = 'table'").fetchone()[0]
    tell(copy=copied | {"integrity_ok": True, "foreign_keys_ok": True}, stage="room")

    old.boot_environment(work / "boot.env", database=base)
    settings = read_settings(work / "boot.env")
    todays = settings
    if tell.answer.get("settings"):
        # A release that changes only settings is undone by putting today's back.
        kept, here = json.loads(room.todays_settings.read_text()), old.server_settings
        with exchanged(old, server_settings=lambda commit=None: dict(kept) if commit else here()):
            old.boot_environment(work / "today.env", tell.answer["settings"], keys_from=work / "boot.env")
        # The port is the room's own, and not one of the settings.
        todays = read_settings(work / "today.env") | {"PORT": settings["PORT"]}
    registered = old.registered_migrations((old.ROOT / "game/sources/IronroadPersistence/Database.swift").read_text())
    nothing = work / "nothing"
    nothing.mkdir()
    shut = shut_in(room, "release", nothing, settings)
    # A server is never started where it could reach Hevy, Apple or the live one.
    if all(shut.values()):
        with open(work / "ledger.log", "wb") as log:
            code = room.start("release", nothing, settings, ["./ironroad-server", "--print-migrations"], log).wait(timeout=120)
        printed = (work / "ledger.log").read_text(errors="replace").splitlines()
        shut["knows_the_checkouts_migrations"] = code == 0 and [line for line in printed if line.strip()] == registered
    tell(room=shut, policy=settings.get("WORKOUT_XP_FINALIZATION_POLICY", "energyEvidence"))
    if not all(shut.values()):
        raise Stop

    tell(stage="ledger")
    applied = old.ledger(base)
    try:
        wanted = expected_applied_identifiers(applied, registered)
    except ValueError:
        tell(ledger={"before": len(applied), "agrees": False})
        raise Stop from None
    tell(ledger={"before": len(applied), "appended": wanted[len(applied) :], "agrees": True})

    data = work / "upgraded"
    data.mkdir()
    copy_database(base, data / DATABASE)
    if compare_routines:
        old.tie_routines_to_practice_key(data / DATABASE, work / "boot.env")
    tables = old.protected_tables(data / DATABASE)
    plan = {
        "settings": settings,
        "fingerprints": old.fingerprints(data / DATABASE, tables),
        "ledger": wanted,
        "words": words,
        "questions": old.routine_questions() if compare_routines else None,
        "compares_xp": old.XP_HISTORY in wanted,
        "limit": 900,
        "compare_limit": 300,
        "stop_limit": 120,
    } | getattr(room, "limits", {})
    pending = [old.pending_outcome_count(data / DATABASE)]
    tell(
        rows={table: int(value.split(":")[0]) for table, value in plan["fingerprints"].items() if value != "absent"},
        pending=pending,
    )
    own = old.own_exercises()
    boots, new_routines = [], None
    for number in (1, 2):
        tell(stage=f"boot {number}")
        told, routines = boot(room, "release", f"boot{number}", data, plan, own)
        new_routines = new_routines or routines
        boots.append(told)
        if told["checks"]["integrity_ok"]:
            pending.append(old.pending_outcome_count(data / DATABASE))
        tell(boots=boots, pending=pending)
        if not all(told["checks"].values()):
            raise Stop

    tell(stage="today's server on the result")
    made_from = tell.answer
    back_routines = None
    # Today's server knows nothing of a log it may be older than.
    plan |= {"settings": todays, "compares_xp": False}
    if made_from["today"] == made_from["release"] and not made_from.get("settings"):
        tell(way_back={"status": "same image"})
    else:
        previous = work / "previous"
        shutil.copytree(data, previous)
        told, back_routines = boot(room, "today", "previous", previous, plan)
        # Nothing here emulates another processor, so a crash is that server's own.
        passed = all(told["checks"].values())
        tell(way_back={"status": "passed" if passed else "failed", "boot": told})
    if compare_routines:
        compare(room, base, plan, new_routines, back_routines, tell)
    tell(status="passed")


def compare(room, base, plan, new, back, tell):
    """As `check_routines` does: today's server and the new one must show the same
    routines, last times and plans, and today's still all of them afterwards."""
    tell(stage="today's server on its own copy")
    if tell.answer["way_back"]["status"] != "passed":
        raise Stop
    data = room.work / "today"
    data.mkdir()
    copy_database(base, data / DATABASE)
    old.tie_routines_to_practice_key(data / DATABASE, room.work / "boot.env")
    held = old.hevys_routines_kept(data / DATABASE)
    _, today = boot(room, "today", "today", data, plan | {"ledger": old.ledger(data / DATABASE)})
    tell(stage="routines")

    def failed(difference):
        tell(routines={"status": "failed", "differences": [difference]})
        raise Stop

    if today is None or any(status != 200 or not isinstance(body, dict) for status, body in today.values()):
        failed("today's server did not answer")
    folders = today["forecast/routines"][1]["folders"]
    shown = sum(len(folder["routines"]) for folder in folders)
    if not today["train"][1]["routines"] or not shown:
        failed("today's server lists no routines")
    if shown < held:
        # Two servers that both leave them out agree, and prove nothing.
        failed(f"today's server lists {shown} of the {held} routines from Hevy")
    found, moved = old.routine_differences(today, new)
    lost = old.routines_lost(today, back)
    if lost:
        found.append(f"{lost} routines are missing once today's server is put back")
    tell(
        routines={
            "status": "failed" if found else "passed",
            "listed": len(today["train"][1]["routines"]),
            "plans": len(today["forecast/plans"][1]["plans"]),
            "estimates_moved": moved,
            "differences": found,
        }
    )
    if found:
        raise Stop


class Tell:
    """The answer as it grows. Each time it is checked and then written whole."""

    def __init__(self, room, run, words):
        self.path, self.words = room.work / "answer.json", words
        self.answer = {"run": run, **json.loads(room.made_from.read_text()), "status": "running", "stage": "copy"}
        self()

    def __call__(self, **more):
        answer = self.answer | more
        facts.check(answer, self.words)
        self.answer = answer
        self.write(answer)

    def write(self, answer):
        beside = self.path.with_suffix(".writing")
        beside.write_text(json.dumps(answer))
        os.replace(beside, self.path)


def whole_run(room, run, compare_routines):
    tell = Tell(room, run, facts.vocabulary(old.ROOT))
    try:
        rehearse(room, run, compare_routines, tell)
    except Stop:
        tell(status="failed")
    except Exception as error:
        import traceback

        traceback.print_exc()  # into the private log
        # Its name and not its words: those can quote what it was working on.
        tell(status="broken", fault=re.sub(r"[^A-Za-z]", "", type(error).__name__)[:40])


def is_running(room):
    try:
        number = int((room.work / "run.pid").read_text())
        os.kill(number, 0)
    except (OSError, ValueError):
        return False
    try:
        # A program that has ended stays listed, as a Z, until the machine's first
        # program asks after it, and `sleep` never does.
        return (room.processes / str(number) / "stat").read_text().rsplit(")", 1)[1].split()[0] != "Z"
    except OSError:
        return True


def current(room):
    answer = json.loads((room.work / "answer.json").read_text())
    if answer["status"] == "running" and not is_running(room):
        # Killed, most likely for want of memory. Asked again, as it may just have finished.
        answer = json.loads((room.work / "answer.json").read_text())
        if answer["status"] == "running":
            answer |= {"status": "broken", "fault": "Ended"}
    return answer


def is_waiting(room, run):
    """Whether this run is done and its answer not fetched: the Mac lost its
    connection, and counts on only once it has an answer."""
    try:
        answer = json.loads((room.work / "answer.json").read_text())
    except (OSError, ValueError):
        return False
    return answer["run"] == run and answer["status"] in ("passed", "failed")


def start(room, arguments):
    if not is_running(room) and not is_waiting(room, arguments.run):
        # An earlier run's copies: this program made them, from the volume beside it.
        shutil.rmtree(room.work, ignore_errors=True)
        room.work.mkdir(mode=0o700, parents=True)
        Tell(room, arguments.run, facts.vocabulary(old.ROOT))
        flags = ["--compare-routines"] if arguments.compare_routines else []
        with open(room.work / "private.log", "wb") as log:
            process = subprocess.Popen(
                [*room.itself, "run", "--run", str(arguments.run), *flags],
                env={"PATH": os.environ.get("PATH", PATH_IN_IMAGE)},
                stdin=subprocess.DEVNULL,
                stdout=log,
                stderr=subprocess.STDOUT,
                start_new_session=True,
            )
        (room.work / "run.pid").write_text(str(process.pid))
    return current(room)


def main(argv, room=None):
    room = room or Room()
    parser = argparse.ArgumentParser()
    parser.add_argument("verb", choices=("start", "answer", "run", "ask"))
    parser.add_argument("--run", type=int, default=1)
    parser.add_argument("--compare-routines", action="store_true")
    arguments = parser.parse_args(argv)
    os.umask(0o077)
    if arguments.verb == "ask":
        print(json.dumps(ask(*json.load(sys.stdin))))
        return 0
    if arguments.verb == "run":
        whole_run(room, arguments.run, arguments.compare_routines)
        return 0
    try:
        answer = start(room, arguments) if arguments.verb == "start" else current(room)
        print(json.dumps(answer))
    except Exception as error:
        print(json.dumps({"status": "broken", "fault": re.sub(r"[^A-Za-z]", "", type(error).__name__)[:40]}))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
