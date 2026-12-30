"""The rehearsal on Fly, tried here on a made-up database with made-up servers.

`inside.py` really runs, with its copies, its comparisons and its answer. Only the
way a server is shut in (`enter.sh`) is not: that needs the Machine on Fly.
"""

from contextlib import closing
import json
import os
from pathlib import Path
import re
import shutil
import signal
import socket
import sqlite3
import subprocess
import sys
import tempfile
import textwrap
import time
import unittest
from unittest.mock import patch
import warnings

SCRIPTS = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(SCRIPTS), str(SCRIPTS / "rehearsal_room")]
import facts
import inside

RELEASE, TODAY = "sha256:" + "a" * 64, "sha256:" + "b" * 64
# What must never be seen outside the room, as a player might have it.
PRIVATE = ["rowan", "Rowan Ash", "Heavy Tuesday", "81.4", "wk-7781", "Granny's lunge", "4242"]
MIGRATIONS = inside.old.registered_migrations(
    (inside.old.ROOT / "game/sources/IronroadPersistence/Database.swift").read_text()
)

# A server that does to its database what `does.json` beside it says.
SERVER = '''
import json, os, signal, sqlite3, sys, time
CHECKS = [["owner", "chest", 12.5, 12.5], ["rowan", "legs", 4242, 4242]]
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
does = json.loads((Path(__file__).parent / "does.json").read_text())
if "--print-migrations" in sys.argv:
    print("\\n".join(does["migrations"]))
    sys.exit(0)
(Path(__file__).parent / "saw.json").write_text(json.dumps(dict(os.environ)))
db = sqlite3.connect(os.environ["DATABASE_PATH"])
if "v121-xp-history" in does["migrations"]:
    db.execute("CREATE TABLE IF NOT EXISTS xp_check (id INTEGER PRIMARY KEY AUTOINCREMENT, user_id TEXT, skill TEXT, phone_xp REAL, books_xp REAL)")
    db.executemany("INSERT INTO xp_check (user_id, skill, phone_xp, books_xp) VALUES (?, ?, ?, ?)", does.get("checks", CHECKS))
for name in does["migrations"]:
    db.execute("INSERT OR IGNORE INTO grdb_migrations VALUES (?)", (name,))
db.commit()
for sql in does.get("sql", []):
    db.executescript(sql)
db.close()
for line in does.get("says", []):
    print(line, flush=True)
if "ruins" in does:
    Path(os.environ["DATABASE_PATH"]).write_bytes(b"not a database" * 100)
if "exits" in does:
    sys.exit(does["exits"])
class Answers(BaseHTTPRequestHandler):
    def do_GET(self):
        ours = self.headers["Authorization"] == os.environ["READ_API_KEY"]
        status, body = does["answers"].get(self.path[1:].split("?")[0], [404, {}]) if ours else [401, {}]
        self.send_response(status)
        self.end_headers()
        self.wfile.write(json.dumps(body).encode())
    def log_message(self, *_):
        pass
server = HTTPServer(("127.0.0.1", int(os.environ["PORT"])), Answers)
def stop(*_):
    if does.get("stops", True):
        print("2026-12-29T02:00:09+0000 info ironroad: [server] Shut down cleanly", flush=True)
        os._exit(0)
signal.signal(signal.SIGTERM, stop)
if "stops" in does or "listens" in does:
    (Path(__file__).parent / f"armed-{os.getpid()}").touch()
if does.get("listens", True):
    print("2026-12-29T02:00:01+0000 info ironroad: [server] Server started and listening on 0.0.0.0:8080", flush=True)
    print("2026-12-29T02:00:02+0000 info ironroad: [server] Compared the XP logs", flush=True)
server.serve_forever()
'''


def free_port():
    with closing(socket.socket()) as here:
        here.bind(("127.0.0.1", 0))
        return here.getsockname()[1]


class PlainRoom(inside.Room):
    """A room without walls: the server is a program of this Mac."""

    wait_for_fault = False
    pause = 0.02
    limits = {"limit": 15, "compare_limit": 5, "stop_limit": 5}

    def __init__(self, folder):
        self.folder = Path(folder)
        self.source, self.work = self.folder / "volume", self.folder / "work"
        self.made_from = self.folder / "made-from.json"
        self.todays_settings = self.folder / "todays-settings.json"
        self.itself = (sys.executable, str(self.folder / "itself.py"))
        self.routes, self.adds = "Iface\tDestination\n", {}

    def start(self, image, data, settings, program, log):
        injecting = self.wait_for_fault and image == "release" and program == ["./ironroad-server"]
        settings = settings | {"DATABASE_PATH": str(data / "ironroad.sqlite")}
        if program == ["/usr/bin/env", "-0"]:
            # macOS and Python each add one of their own, which Fly's `env` does not.
            program = [sys.executable, "-c", "import os; print('\\0'.join(f'{k}={v}' for k, v in os.environ.items()"
                       " if k not in ('LC_CTYPE', '__CF_USER_TEXT_ENCODING')))"]
        elif program[0] == "/bin/cat":
            said = self.routes if program[1].endswith("net/route") else "::1 80 lo\n"
            program = [sys.executable, "-c", f"print({said!r}, end='')"]
        else:
            program = [sys.executable, str(self.folder / image / "server.py"), *program[1:]]
        process = subprocess.Popen(program, env={"PATH": inside.PATH_IN_IMAGE} | settings | self.adds,
                                   stdin=subprocess.DEVNULL, stdout=log, stderr=subprocess.STDOUT)
        if injecting:
            # Measure the simulated fault from when the fake can handle SIGTERM.
            # A loaded Mac may still be importing Python during the short test deadline.
            armed = self.folder / image / f"armed-{process.pid}"
            deadline = time.monotonic() + 15
            try:
                while not armed.exists():
                    if process.poll() is not None or time.monotonic() >= deadline:
                        raise AssertionError("The fake server did not reach its simulated fault")
                    time.sleep(self.pause)
                armed.unlink()
            except BaseException:
                process.kill()
                process.wait()
                raise
        return process

    def ask(self, process, settings, paths):
        return inside.ask(int(settings["PORT"]), settings["READ_API_KEY"], paths)


def routines(done="2026-12-20T09:00:00Z"):
    card = {"routineID": "a", "title": "Heavy Tuesday", "folderTitle": "Rowan Ash", "lastXP": 4242.0, "lastDoneAt": done}
    return {
        "train": [200, {"routines": [card]}],
        "forecast/plans": [200, {"plans": [{"id": "wk-7781", "routineTitle": "Heavy Tuesday"}]}],
        "forecast/routines": [200, {"weekXP": 4242.0, "folders": [
            {"title": "Rowan Ash", "routines": [{"id": "a", "title": "Heavy Tuesday", "estimate": {"xp": 4242.0}}]}]}],
    }


@unittest.skipUnless(shutil.which("sqlite3"), "SQLite CLI is required")
class RoomCase(unittest.TestCase):
    def setUp(self):
        warnings.simplefilter("ignore", ResourceWarning)
        temporary = tempfile.TemporaryDirectory(prefix="room ")
        self.addCleanup(temporary.cleanup)
        self.folder = Path(temporary.name).resolve()
        self.room = PlainRoom(self.folder)
        self.room.source.mkdir()
        self.room.made_from.write_text(json.dumps({"commit": "c" * 40, "release": RELEASE, "today": TODAY}))
        self.does("release", migrations=MIGRATIONS)
        self.does("today", migrations=MIGRATIONS[:-1])
        real = inside.old.boot_environment

        def with_a_free_port(path, *words, **more):
            names = real(path, *words, **more)
            path.write_text(path.read_text().replace("PORT=8080\n", f"PORT={free_port()}\n"))
            return names

        self.enterContext(patch.object(inside.old, "boot_environment", with_a_free_port))
        self.enterContext(patch.dict(os.environ, {"HEVY_API_KEY": "the live key", "APNS_KEY": "the live key too"}))
        made = self.folder / "made"
        made.mkdir()
        with closing(sqlite3.connect(made / "ironroad.sqlite")) as db:
            db.executescript("""
                PRAGMA journal_mode = WAL;
                CREATE TABLE grdb_migrations (identifier TEXT NOT NULL PRIMARY KEY);
                CREATE TABLE workout_log (user_id TEXT, workout_id TEXT, title TEXT, kilograms REAL, deleted_at REAL,
                                          PRIMARY KEY (user_id, workout_id));
                INSERT INTO workout_log VALUES ('owner', 'one', 'Push', 80, NULL), ('rowan', 'wk-7781', 'Heavy Tuesday', 81.4, NULL);
                CREATE TABLE account (user_id TEXT PRIMARY KEY, closed_at REAL);
                INSERT INTO account VALUES ('owner', NULL), ('rowan', NULL), ('gone', 5);
                CREATE TABLE xp_event (id INTEGER PRIMARY KEY, user_id TEXT, xp DOUBLE NOT NULL);
                INSERT INTO xp_event VALUES (1, 'owner', 12.5), (2, 'rowan', 4242);
                CREATE TABLE game_event (id TEXT PRIMARY KEY, user_id TEXT);
                INSERT INTO game_event VALUES ('wk-7781', 'rowan');
                CREATE TABLE event_receipt (event_id TEXT REFERENCES game_event (id));
                CREATE TABLE recovery_energy_xp_outcome (status TEXT);
                INSERT INTO recovery_energy_xp_outcome VALUES ('pending'), ('applied');
                CREATE TABLE exercise_template (id TEXT PRIMARY KEY, title TEXT, type TEXT, primary_muscle_group TEXT,
                                                secondary_muscle_groups TEXT, is_custom INTEGER, fetched_at REAL);
                INSERT INTO exercise_template VALUES ('mine', 'Granny''s lunge', 'reps_only', 'glutes', '[]', 1, 4242);
                CREATE TABLE xp_forecast_library (user_id TEXT, connection TEXT, body_json TEXT);
                INSERT INTO xp_forecast_library VALUES ('owner', 'live', '{"connection": "live", "routines": [{"id": "a"}]}');
            """)
            db.executemany("INSERT INTO grdb_migrations VALUES (?)", [(name,) for name in MIGRATIONS[:-2]])
            db.commit()
            # As a snapshot of a running server is: most of it still in the -wal.
            for path in made.iterdir():
                shutil.copy(path, self.room.source)

    def make_program(self):
        """What Fly runs, but with the room of these tests."""
        (self.folder / "itself.py").write_text(textwrap.dedent(f"""
            import sys
            sys.path.insert(0, {str(Path(__file__).parent)!r})
            import test_rehearsal_room as tests
            room = tests.PlainRoom({str(self.folder)!r})
            real = tests.inside.old.boot_environment
            def with_a_free_port(path, *words, **more):
                names = real(path, *words, **more)
                path.write_text(path.read_text().replace("PORT=8080\\n", f"PORT={{tests.free_port()}}\\n"))
                return names
            tests.inside.old.boot_environment = with_a_free_port
            sys.exit(tests.inside.main(sys.argv[1:], room))
        """))

    def does(self, image, **what):
        folder = self.folder / image
        folder.mkdir(exist_ok=True)
        (folder / "server.py").write_text(SERVER)
        if image == "release":
            what["sql"] = [self.own_list(), *what.get("sql", [])]
        (folder / "does.json").write_text(json.dumps({"answers": routines()} | what))

    @staticmethod
    def own_list():
        """A new server adds Ironroad's own exercises, which the old script looks for."""
        own = inside.old.own_exercises()
        return "".join(
            f"INSERT OR IGNORE INTO exercise_template (id, {', '.join(row)}) VALUES ({key}, {', '.join(row.values())});"
            for key, row in own.items())

    def rehearse(self, compare_routines=False):
        self.room.work.mkdir()
        before = {path.name: path.read_bytes() for path in self.room.source.iterdir()}
        with open(self.folder / "private.log", "w") as log, patch("sys.stdout", log), patch("sys.stderr", log):
            inside.whole_run(self.room, 1, compare_routines)
        self.assertEqual({path.name: path.read_bytes() for path in self.room.source.iterdir()}, before, "the volume is only read")
        answer = json.loads((self.room.work / "answer.json").read_text())
        self.assertNotIn("fault", answer, (self.folder / "private.log").read_text()[-3000:])
        self.is_clean(answer)
        return answer

    def is_clean(self, answer):
        facts.check(answer, facts.vocabulary(inside.old.ROOT))
        text = json.dumps(answer)
        for private in PRIVATE:
            self.assertNotIn(private, text)

    def failed(self, answer, *checks, stage="boot 1"):
        self.assertEqual((answer["status"], answer["stage"]), ("failed", stage))
        boot = answer["boots"][-1]
        self.assertEqual([name for name, ok in boot["checks"].items() if not ok], list(checks))
        return boot


class WhatIsProven(RoomCase):
    def test_a_good_release_passes_every_check_of_the_old_way(self):
        answer = self.rehearse()
        self.assertEqual(answer["status"], "passed")
        self.assertEqual(answer["room"], {"no_network": True, "only_its_own_settings": True, "knows_the_checkouts_migrations": True})
        self.assertEqual(answer["ledger"], {"before": len(MIGRATIONS) - 2, "appended": MIGRATIONS[-2:], "agrees": True})
        self.assertEqual([list(boot["checks"]) for boot in answer["boots"]], [list(facts.BOOT_CHECKS)] * 2)
        self.assertTrue(all(all(boot["checks"].values()) for boot in answer["boots"]))
        self.assertEqual(answer["way_back"]["status"], "passed")
        self.assertEqual(answer["pending"], [1, 1, 1])
        self.assertEqual(answer["rows"]["workout_log"], 2)

    def test_a_server_gets_made_up_keys_and_none_of_the_live_ones(self):
        self.rehearse()
        for image in ("release", "today"):
            saw = json.loads((self.folder / image / "saw.json").read_text())
            self.assertNotIn("the live key", saw.values())
            self.assertNotIn("APNS_KEY", saw)
            self.assertEqual(saw["PUSH_ENABLED"], "false")
            self.assertEqual(saw["IRONROAD_IMPORT_INTERVAL_SECONDS"], "0")

    def test_no_server_starts_where_it_could_reach_anything_or_has_a_setting_too_many(self):
        for change in ({"routes": "Iface\tDestination\neth0\t00000000\n"}, {"adds": {"FLY_APP_NAME": "ironroad"}}):
            with self.subTest(change=change):
                shutil.rmtree(self.room.work, ignore_errors=True)
                self.room.routes, self.room.adds = "Iface\tDestination\n", {}
                vars(self.room).update(change)
                answer = self.rehearse()
                self.assertEqual((answer["status"], answer["stage"]), ("failed", "room"))
                self.assertNotIn("boots", answer)
                self.assertFalse((self.folder / "release/saw.json").exists())

    def test_an_image_with_other_migrations_and_a_database_from_the_future_are_refused(self):
        self.does("release", migrations=MIGRATIONS[:-1])
        answer = self.rehearse()
        self.assertEqual((answer["status"], answer["stage"]), ("failed", "room"))
        shutil.rmtree(self.room.work)
        self.does("release", migrations=MIGRATIONS)
        with closing(sqlite3.connect(self.room.source / "ironroad.sqlite")) as db, db:
            db.execute("INSERT INTO grdb_migrations VALUES ('v999-Rowan Ash')")
        answer = self.rehearse()
        self.assertEqual((answer["status"], answer["stage"], answer["ledger"]["agrees"]), ("failed", "ledger", False))

    def test_a_snapshot_of_a_server_that_was_closed_tidily_is_read_too(self):
        with closing(sqlite3.connect(self.room.source / "ironroad.sqlite")) as db:
            db.execute("SELECT COUNT(*) FROM xp_event").fetchone()
        self.assertEqual([path.name for path in self.room.source.iterdir()], ["ironroad.sqlite"])
        self.assertEqual(self.rehearse()["status"], "passed")

    def test_a_snapshot_that_is_not_whole_stops_it_at_once(self):
        with closing(sqlite3.connect(self.room.source / "ironroad.sqlite")) as db, db:
            db.execute("INSERT INTO event_receipt VALUES ('wk-gone')")
        answer = self.rehearse()
        self.assertEqual((answer["status"], answer["stage"]), ("failed", "copy"))
        self.assertEqual((answer["copy"]["integrity_ok"], answer["copy"]["foreign_keys_ok"]), (True, False))
        shutil.rmtree(self.room.work)
        (self.room.source / "ironroad.sqlite").write_bytes(b"Heavy Tuesday" * 1000)
        answer = self.rehearse()
        self.assertEqual((answer["status"], answer["stage"]), ("failed", "copy"))
        self.assertEqual((answer["copy"]["integrity_ok"], answer["copy"]["foreign_keys_ok"]), (False, False))

    def test_a_release_that_only_changes_settings_is_undone_with_todays(self):
        """Today's server gets the settings it has today, the new one the release's,
        and both the same made-up keys: the copy belongs to those."""
        for today in (TODAY, RELEASE):
            with self.subTest(today=today):
                shutil.rmtree(self.room.work, ignore_errors=True)
                self.room.made_from.write_text(json.dumps(
                    {"commit": "c" * 40, "release": RELEASE, "today": today, "settings": "0" * 12}))
                self.room.todays_settings.write_text(json.dumps(
                    inside.old.server_settings() | {"IRONROAD_BONUS_WEEKENDS": "as today", "IRONROAD_SIGN_IN": "friends"}))
                answer = self.rehearse(compare_routines=True)
                self.assertEqual((answer["status"], answer["way_back"]["status"]), ("passed", "passed"))
                new, back = (json.loads((self.folder / image / "saw.json").read_text()) for image in ("release", "today"))
                self.assertEqual((new["IRONROAD_BONUS_WEEKENDS"], back["IRONROAD_BONUS_WEEKENDS"]), ("true", "as today"))
                self.assertEqual((back["PUSH_ENABLED"], back["IRONROAD_SIGN_IN"]), ("false", "owner"))
                for key in (*inside.old.PRACTICE_KEYS, "BODY_MASS_KG"):
                    self.assertEqual(new[key], back[key], key)

    def test_one_image_with_the_same_settings_has_nothing_to_go_back_to(self):
        self.room.made_from.write_text(json.dumps({"commit": "c" * 40, "release": RELEASE, "today": RELEASE}))
        self.assertEqual(self.rehearse()["way_back"], {"status": "same image"})

    def test_todays_server_failing_on_the_result_is_said_and_stops_nothing(self):
        self.does("today", migrations=MIGRATIONS[:-1], exits=78)
        answer = self.rehearse()
        self.assertEqual((answer["status"], answer["way_back"]["status"]), ("passed", "failed"))
        self.assertEqual(answer["way_back"]["boot"]["exit_code"], 78)


class WhatIsSaidOfAFault(RoomCase):
    def test_a_lost_and_a_changed_workout_are_counted_by_column_and_never_shown(self):
        self.does("release", migrations=MIGRATIONS, sql=[
            "INSERT OR IGNORE INTO workout_log VALUES ('rowan', 'wk-new', 'Granny''s lunge', 81.4, NULL);",
            "UPDATE workout_log SET kilograms = kilograms - 1, title = NULL WHERE workout_id = 'wk-7781';",
            "DELETE FROM xp_event WHERE user_id = 'rowan';"])
        boot = self.failed(self.rehearse(), "protected_tables_unchanged")
        self.assertEqual([table["table"] for table in boot["changed"]], ["xp_event", "workout_log"])
        xp, log = boot["changed"]
        self.assertEqual((xp["gone"], xp["xp"], xp["players"], xp["owner"]), (1, "lower", 1, False))
        self.assertEqual((log["before"], log["after"], log["new"], log["changed"]), (2, 3, 1, 1))
        self.assertEqual(log["columns"]["kilograms"], {"changed": 1, "emptied": 0, "filled": 0, "higher": 0, "lower": 1})
        self.assertEqual(log["columns"]["title"]["emptied"], 1)

    def test_two_xp_logs_that_differ_or_were_not_compared_stop_it_without_a_name_or_a_sum(self):
        self.does("release", migrations=MIGRATIONS, checks=[["owner", "chest", 12.5, 12.5], ["rowan", "legs", 4242, 4141]])
        boot = self.failed(self.rehearse(), "xp_logs_agree")
        self.assertEqual(boot["xp_logs"], {"differ": 1, "not_compared": 0, "skills": ["legs"]})
        shutil.rmtree(self.room.work)
        self.does("release", migrations=MIGRATIONS, checks=[["owner", "chest", 12.5, 12.5]])
        boot = self.failed(self.rehearse(), "xp_logs_agree")
        self.assertEqual(boot["xp_logs"], {"differ": 0, "not_compared": 1, "skills": []})

    def test_a_change_only_the_second_start_makes_is_found_there(self):
        self.does("release", migrations=MIGRATIONS, sql=[
            "CREATE TABLE IF NOT EXISTS started (at INTEGER); INSERT INTO started VALUES (1);"
            "DELETE FROM game_event WHERE (SELECT COUNT(*) FROM started) > 1;"])
        boot = self.failed(self.rehearse(), "protected_tables_unchanged", stage="boot 2")
        self.assertEqual((boot["changed"][0]["table"], boot["changed"][0]["gone"]), ("game_event", 1))

    def test_an_error_is_told_by_its_name_and_its_place_and_a_log_line_without_its_details(self):
        known = "Could not run Energy checks"
        self.does("release", migrations=MIGRATIONS, exits=1, says=[
            f"2026-12-29T02:00:00+0000 error ironroad: workoutID=wk-7781 title=Heavy Tuesday [server] {known}",
            "2026-12-29T02:00:00+0000 warning ironroad: [server] Could not read the workout Heavy Tuesday of rowan",
            "2026-12-29T02:00:00+0000 error ironroad: error=SQLite error 19: UNIQUE constraint failed: workout_log.workout_id - while executing `INSERT` with arguments [\"wk-7781\", 81.4] [server] nope",
            'IronroadPersistence/SQLiteProjectionStore.swift:254: Fatal error: Error raised at top level: IronroadServer.ServerCompositionError.activityScoringVersionAheadOfFlag("Rowan Ash")',
        ])
        boot = self.failed(self.rehearse(), "listened", "exit_code_0", "shut_down_cleanly")
        log = boot["log"]
        self.assertEqual(log["messages"], [{"level": "error", "message": known, "times": 1}])
        self.assertEqual(log["others"], {"warning": 1, "error": 1})
        self.assertIn("activityScoringVersionAheadOfFlag", log["failures"])
        self.assertEqual((log["sqlite"], log["names"]), ([19], ["workout_id", "workout_log"]))
        self.assertEqual(log["last"], known)

    def test_a_crash_a_server_that_never_listens_and_one_that_will_not_stop(self):
        self.does("release", migrations=MIGRATIONS, says=[f"{inside.old.LISTENING}\n*** Signal 4: Backtracing from 0x1... failed ***"])
        boot = self.failed(self.rehearse(), "exit_code_0", "shut_down_cleanly")
        self.assertEqual((boot["log"]["crash"], boot["exit_code"]), ("Signal 4", 137))
        self.room.wait_for_fault = True
        for what, checks in {"listens": ("listened",), "stops": ("exit_code_0", "shut_down_cleanly")}.items():
            with self.subTest(what=what), patch.dict(PlainRoom.limits, {"limit": 1.5, "stop_limit": 1.5}):
                shutil.rmtree(self.room.work)
                self.does("release", migrations=MIGRATIONS, **{what: False})
                self.failed(self.rehearse(), *checks)

    def test_a_ruined_file_an_orphan_and_a_lost_migration(self):
        self.does("release", migrations=MIGRATIONS, ruins=True)
        boot = self.failed(self.rehearse(), "integrity_ok", "foreign_keys_ok", "ledger_matches_rehearsal", "protected_tables_unchanged")
        self.assertEqual(boot["damaged"], {"readable": False})
        shutil.rmtree(self.room.work)
        self.does("release", migrations=MIGRATIONS, sql=["INSERT INTO event_receipt VALUES ('wk-7781x');"])
        boot = self.failed(self.rehearse(), "foreign_keys_ok", "protected_tables_unchanged")
        self.assertEqual(boot["orphans"], [{"table": "event_receipt", "parent": "game_event", "rows": 1}])
        shutil.rmtree(self.room.work)
        self.does("release", migrations=MIGRATIONS, sql=[
            f"DELETE FROM grdb_migrations WHERE identifier = '{MIGRATIONS[-1]}'; INSERT INTO grdb_migrations VALUES ('Heavy Tuesday');"])
        boot = self.failed(self.rehearse(), "ledger_matches_rehearsal")
        self.assertEqual(boot["ledger"], {"missing": MIGRATIONS[-1:], "extra": [], "unknown": 1, "order": False})


class Routines(RoomCase):
    def test_the_same_routines_pass_and_only_their_number_is_told(self):
        answer = self.rehearse(compare_routines=True)
        self.assertEqual(answer["status"], "passed")
        self.assertEqual(answer["routines"], {"status": "passed", "listed": 1, "plans": 1, "estimates_moved": 0, "differences": []})

    def test_a_last_time_that_moved_and_one_lost_on_the_way_back_fail(self):
        self.does("release", migrations=MIGRATIONS, answers=routines(done=None))
        answer = self.rehearse(compare_routines=True)
        self.assertEqual((answer["status"], answer["stage"]), ("failed", "routines"))
        self.assertEqual(answer["routines"]["differences"], ["when each was last done: 1 of 1 differ"])

    def test_a_server_that_does_not_answer_proves_nothing(self):
        self.does("today", migrations=MIGRATIONS[:-1], answers={})
        answer = self.rehearse(compare_routines=True)
        self.assertEqual((answer["status"], answer["routines"]["differences"]), ("failed", ["today's server did not answer"]))


class TheDoor(RoomCase):
    """facts.check: whatever is wrong further in, this is what stands before the Mac."""

    def test_nothing_private_gets_through_wherever_it_is_put(self):
        good = self.rehearse(compare_routines=True)
        words, tried = facts.vocabulary(inside.old.ROOT), 0

        def places(value, path=()):
            yield path
            for key, item in value.items() if isinstance(value, dict) else enumerate(value) if isinstance(value, list) else ():
                yield from places(item, (*path, key))

        for path in list(places(good)):
            for private in ("Heavy Tuesday", 81.4, -1, None, ["wk-7781"], {"rowan": 1}):
                answer = json.loads(json.dumps(good))
                if path:
                    inner = answer
                    for key in path[:-1]:
                        inner = inner[key]
                    inner[path[-1]] = private
                else:
                    answer = private
                with self.assertRaises(facts.Refused) as refused:
                    facts.check(answer, words)
                for said in PRIVATE:
                    self.assertNotIn(said, str(refused.exception))
                tried += 1
        self.assertGreater(tried, 400)

    def test_a_name_of_a_table_or_a_message_that_is_not_ours_does_not_get_through(self):
        words = facts.vocabulary(inside.old.ROOT)
        for part in ({"rows": {"Rowan Ash": 1}}, {"boots": [{"changed": [{"table": "Rowan"}]}]}, {"fault": "Rowan Ash"},
                     {"boots": [{"log": {"messages": [{"message": "Heavy Tuesday"}]}}]}, {"boots": [{"exit_code": True}]},
                     {"ledger": {"appended": ["v999-Rowan"]}}, {"routines": {"differences": ["Heavy Tuesday: 1 before, 2 after"]}}):
            with self.subTest(part=part), self.assertRaises(facts.Refused) as refused:
                facts.check(part, words)
            self.assertNotIn("Rowan", str(refused.exception))

    def test_a_program_that_breaks_says_which_kind_and_not_what_it_was_doing(self):
        with patch.object(inside, "boot", side_effect=ValueError("Heavy Tuesday of rowan")):
            self.room.work.mkdir()
            with open(os.devnull, "w") as log, patch("sys.stdout", log), patch("sys.stderr", log):
                inside.whole_run(self.room, 1, False)
        answer = json.loads((self.room.work / "answer.json").read_text())
        self.assertEqual((answer["status"], answer["fault"]), ("broken", "ValueError"))
        self.is_clean(answer)


class BeginAndAsk(RoomCase):
    """The two things the Mac says to the room, as separate programs."""

    def setUp(self):
        super().setUp()
        self.make_program()

    def say(self, *words):
        said = subprocess.run([*self.room.itself, *words], capture_output=True, text=True, timeout=60)
        self.assertEqual(said.stderr, "")
        return json.loads(said.stdout)

    def test_it_begins_returns_at_once_and_is_asked_until_it_is_done(self):
        answer = self.say("start", "--run", "3")
        self.assertEqual((answer["status"], answer["run"]), ("running", 3))
        self.assertEqual(self.say("start", "--run", "4")["run"], 3, "one at a time")
        deadline = time.monotonic() + 60
        while answer["status"] == "running" and time.monotonic() < deadline:
            time.sleep(0.2)
            answer = self.say("answer")
        self.assertEqual((answer["status"], answer["run"]), ("passed", 3), (self.room.work / "private.log").read_text()[-2000:])
        self.is_clean(answer)
        # The connection was lost at the end: the answer is still there, and is not made again.
        self.assertEqual(self.say("start", "--run", "3"), answer)
        self.assertEqual(self.say("start", "--run", "4")["status"], "running")
        os.killpg(int((self.room.work / "run.pid").read_text()), signal.SIGKILL)

    def test_a_run_that_was_killed_is_not_waited_for(self):
        self.does("release", migrations=MIGRATIONS, listens=False)
        self.say("start")
        os.killpg(int((self.room.work / "run.pid").read_text()), signal.SIGKILL)
        deadline = time.monotonic() + 20
        while (answer := self.say("answer"))["status"] == "running" and time.monotonic() < deadline:
            time.sleep(0.1)
        self.assertEqual((answer["status"], answer["fault"]), ("broken", "Ended"))

    def test_a_run_that_ended_and_is_still_listed_is_not_running(self):
        # Seen in Docker on 29 December 2026: the second run was never begun.
        self.room.processes = self.folder / "proc"
        listed = self.room.processes / str(os.getpid())
        listed.mkdir(parents=True)
        self.room.work.mkdir()
        (self.room.work / "run.pid").write_text(str(os.getpid()))
        for state, running in {"S": True, "Z": False}.items():
            (listed / "stat").write_text(f"{os.getpid()} (python3 (a) b) {state} 1 1 1")
            self.assertIs(inside.is_running(self.room), running)

    def test_asked_before_anything_began_it_says_so(self):
        self.assertEqual(self.say("answer"), {"status": "broken", "fault": "FileNotFoundError"})


class TheRoomItself(unittest.TestCase):
    """What can be read of the parts that only run on Fly."""

    def test_a_server_has_no_network_its_own_files_and_the_images_own_user(self):
        room, started = inside.Room(), []
        with patch.object(inside.subprocess, "Popen", lambda *a, **k: started.append((a[0], k))), patch.object(inside.os, "chown"):
            with patch.dict(os.environ, {"HEVY_API_KEY": "the live key"}), tempfile.TemporaryDirectory() as data:
                room.start("release", Path(data), {"HEVY_API_KEY": "made up"}, ["./ironroad-server"], None)
        (command, options), = started
        self.assertEqual(command[:3], ["unshare", "--net", "--mount"])
        self.assertEqual(command[4], "/release")
        self.assertEqual(options["env"], {"PATH": inside.PATH_IN_IMAGE, "HOME": "/nonexistent", "HEVY_API_KEY": "made up"})
        script = (SCRIPTS / "rehearsal_room/enter.sh").read_text()
        self.assertRegex(script, r'exec chroot --userspec=10001:10001 "\$root"')
        image = (inside.old.ROOT / "game/deploy/Dockerfile").read_text()
        self.assertIn("USER 10001:10001", image)
        self.assertIn("WORKDIR /app", image)
        subprocess.run(["bash", "-n", SCRIPTS / "rehearsal_room/enter.sh"], check=True)

    def test_every_file_the_room_needs_is_put_in_it(self):
        text = (SCRIPTS / "rehearsal_room/Dockerfile").read_text().replace("\\\n", " ")
        copied = [name for line in re.findall(r"^COPY (?!--from)(.*)$", text, re.M) for name in line.split()[:-1]]
        for name in copied:
            self.assertTrue((inside.old.ROOT / name).exists(), name)
        # A room with just those files can load the program that runs in it.
        with tempfile.TemporaryDirectory() as folder:
            for name in copied:
                target = Path(folder) / name
                target.parent.mkdir(parents=True, exist_ok=True)
                if name == "game/sources":
                    target.symlink_to(inside.old.ROOT / name)
                else:
                    (shutil.copytree if (inside.old.ROOT / name).is_dir() else shutil.copy)(inside.old.ROOT / name, target)
            asked = "import inside; print(len(inside.facts.vocabulary(inside.old.ROOT)['migrations']), len(inside.old.server_settings()), len(inside.old.re.findall('xp_award', (inside.old.ROOT / 'tools/scripts/rehearse-sqlite-migrations.sh').read_text())))"
            said = subprocess.run([sys.executable, "-B", "-c", asked], cwd=Path(folder) / "tools/scripts/rehearsal_room", capture_output=True, text=True)
            self.assertEqual(said.returncode, 0, said.stderr)
            self.assertTrue(all(int(number) for number in said.stdout.split()), said.stdout)


if __name__ == "__main__":
    unittest.main()
