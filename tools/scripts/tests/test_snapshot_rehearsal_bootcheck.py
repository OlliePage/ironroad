"""The boot check and the way back, with stand-ins for Docker and Fly.

Only sqlite3 and the backup script really run, on a synthetic database in a
temporary folder. Nothing here reaches Docker, Fly or a registry.
"""

from contextlib import closing, contextmanager, redirect_stderr, redirect_stdout
import datetime
import hashlib
import io
import itertools
import json
import os
from pathlib import Path
import re
import shutil
import sqlite3
import sys
import tempfile
import tomllib
from types import SimpleNamespace
import unittest
from unittest.mock import patch
import warnings

sys.path.insert(0, str(Path(__file__).parents[1]))
import snapshot_rehearsal as rehearsal

REAL_RUN = rehearsal.run
HEAD = "c" * 40
MIGRATIONS = ["v1", "v2", "v3-new"]
NEW_DIGEST = "sha256:" + "a" * 64
OLD_DIGEST = "sha256:" + "b" * 64
NEW_IMAGE = f"registry.fly.io/ironroad@{NEW_DIGEST}"
OLD_IMAGE = f"registry.fly.io/ironroad@{OLD_DIGEST}"
NEW_TAG = "registry.fly.io/ironroad:rehearsed-cccccccccccc"
OLD_TAG = "registry.fly.io/ironroad:deployment-old"
# What production was built from, once its image came from this script too.
TODAY = "d" * 12
TODAY_TAG = f"registry.fly.io/ironroad:rehearsed-{TODAY}"
# Without the file's name Fly would use the settings that the live server has now, and say nothing.
CONFIG = "--config game/deploy/fly.toml"
BUILD_ONLY = ["deploy", *CONFIG.split(), "--build-only"]
GO_BACK = (
    f"fly deploy -a ironroad --image {OLD_TAG} {CONFIG} --only-machines serving01 "
    "--ha=false --strategy immediate"
)


# What a server does to the database it is started on. It returns its log and,
# if it gives up by itself, its exit code; None if Docker cannot start it.


def change(database, sql):
    with closing(sqlite3.connect(database)) as connection, connection:
        connection.execute(sql)


def release_server(database):
    change(database, "INSERT OR IGNORE INTO grdb_migrations VALUES ('v3-new')")
    change(database, "CREATE TABLE IF NOT EXISTS added_by_v3 (id INTEGER)")
    (database.parent / "webhook-archive").mkdir(exist_ok=True)
    return rehearsal.LISTENING, None


def server_that_compares_xp(phone, log=rehearsal.COMPARED):
    """The release server from v121 on: one skill of one account, at each start."""

    def server(database):
        said = release_server(database)[0]
        change(database, f"INSERT OR IGNORE INTO grdb_migrations VALUES ('{rehearsal.XP_HISTORY}')")
        change(database, "CREATE TABLE IF NOT EXISTS account (user_id TEXT, closed_at DOUBLE)")
        change(database, "INSERT INTO account SELECT 'owner', NULL WHERE NOT EXISTS (SELECT 1 FROM account)")
        change(database, """CREATE TABLE IF NOT EXISTS xp_check (id INTEGER PRIMARY KEY, user_id TEXT, skill TEXT, books_xp DOUBLE,
            phone_xp DOUBLE, parted_at DOUBLE, books_body_mass_kg DOUBLE, phone_body_mass_kg DOUBLE)""")
        if log:
            change(database, f"""INSERT INTO xp_check (user_id, skill, books_xp, phone_xp, parted_at, books_body_mass_kg, phone_body_mass_kg)
                VALUES ('owner', 'chest', 1000, {phone}, 1788393600, 71.5, 80)""")
        return f"{said}\n{log}", None

    return server


def older_server(database):
    return rehearsal.LISTENING, None


def server_that_exits(database):
    change(database, "UPDATE recovery_energy_xp_outcome SET status = 'applied'")
    return "Cannot start", 78


def server_that_never_listens(database):
    return "Still starting", None


# What the release of 23 December 2026 printed. Its process never ended.
CRASH_LOG = (
    "swift-runtime: failed to suspend thread 7 while processing a crash; "
    "backtraces will be missing information\n\n"
    "*** Signal 4: Backtracing from 0x4005a32ce0... failed ***\n"
)


def server_that_crashes_and_hangs(database):
    return CRASH_LOG, None


def server_that_listens_and_then_crashes(database):
    return f"{rehearsal.LISTENING}\n{CRASH_LOG}", None


def server_that_changes_a_protected_table(database):
    change(database, "DELETE FROM xp_award WHERE id = 1")
    return rehearsal.LISTENING, None


def server_that_loses_a_migration(database):
    change(database, "DELETE FROM grdb_migrations WHERE identifier = 'v3-new'")
    return rehearsal.LISTENING, None


def server_that_ruins_the_file(database):
    database.write_bytes(b"not a database" * 100)
    return rehearsal.LISTENING, None


def server_that_breaks_a_rule(database):
    change(database, "CREATE TABLE ruled (number INTEGER CHECK (number > 0))")
    with closing(sqlite3.connect(database)) as connection, connection:
        connection.execute("PRAGMA ignore_check_constraints = ON")
        connection.execute("INSERT INTO ruled VALUES (0)")
    return rehearsal.LISTENING, None


def server_that_leaves_an_orphan(database):
    change(database, "CREATE TABLE child (parent TEXT REFERENCES game_event (id))")
    change(database, "INSERT INTO child VALUES ('missing')")
    return rehearsal.LISTENING, None


def server_killed_for_memory(database):
    return "", 137


def server_docker_cannot_start(database):
    return None


# The tests put a stand-in in its place.
original_run_by_an_assistant = rehearsal.run_by_an_assistant


class Host:
    """Answers what the script asks of Docker and Fly, and keeps every command.

    Anything it does not expect, a real `fly deploy` above all, fails the test.
    """

    def __init__(self):
        self.commands = []
        self.docker_running = True
        self.architecture = "amd64"
        # Docker 29 keeps its images in containerd's store. An Apple Silicon Mac's
        # then says nothing of an Intel image's platform unless asked for it.
        self.containerd_store = False
        self.knows_only_machines = True
        self.registry = {NEW_TAG: NEW_DIGEST, OLD_TAG: OLD_DIGEST}
        self.servers = {NEW_DIGEST: release_server, OLD_DIGEST: older_server}
        self.containers = {}
        self.booted = []
        self.interrupt_on = None
        self.crashes_when_stopped = None
        self.ledger = 0, "\n".join(MIGRATIONS) + "\n"
        # What a crash report goes on to say when its log is read a second time.
        self.rest_of_report = None
        # For each read after the old server has run: None, an exit code, or a
        # function that makes the exception to raise.
        self.read_faults = []
        self.snapshots = []
        self.seconds = 0.0
        self.serving = {"digest": OLD_DIGEST, "version": 37, "tag": OLD_TAG}
        self.rehearsal_digest = OLD_DIGEST
        # What the live server answers to someone without a key. None: nothing.
        self.answers = {"/health": 200, "/operator/summary": 503}
        self.asked = []
        # What each image says of the routines, by path.
        self.routines = {}
        self.rehearsed = (rehearsal.ROOT / rehearsal.FLY_TOML).read_text()
        # Production's own, one switch apart, and whether the server's code differs.
        self.today = self.rehearsed.replace("[env]", '[env]\n  IRONROAD_OLD_SWITCH = "true"')
        self.server_changed = False
        self.exercise_list = ""
        # What `list-users` prints on the live server, and its exit code.
        self.players = 0, "owner\tbag items: 9\ttables: 40\n"
        self.settings = {k: str(v) for k, v in tomllib.loads(self.rehearsed)["env"].items()}

    # The script's clock, so a server that never listens costs no real time.
    def monotonic(self):
        return self.seconds

    def sleep(self, seconds):
        self.seconds += max(seconds, 1)

    def run(self, arguments, *, check=True, timeout=600, **_):
        arguments = [str(argument) for argument in arguments]
        if arguments[0] == "sqlite3" or arguments[0].endswith("verify-sqlite-backup.sh"):
            if self.read_faults and self.booted[-1:] and self.booted[-1][0] == OLD_DIGEST:
                fault = self.read_faults.pop(0)
                if callable(fault):
                    raise fault(arguments)
                if fault:
                    return self.finish(arguments, fault, "", check)
            return REAL_RUN(arguments, echo=False, check=check, timeout=timeout)
        self.commands.append(arguments)
        self.timeout = timeout
        if self.interrupt_on and arguments[: len(self.interrupt_on)] == self.interrupt_on:
            self.interrupt_on = None
            raise KeyboardInterrupt
        programs = {rehearsal.DOCKER: self.docker, "curl": self.curl, "git": self.git}
        code, output = programs.get(arguments[0], self.fly)(arguments[1:])
        return self.finish(arguments, code, output, check)

    def finish(self, arguments, code, output, check):
        result = rehearsal.Result(code, output, "")
        if check and code:
            raise rehearsal.CommandFailed(arguments, result)
        return result

    def docker(self, arguments):
        if not self.docker_running:
            return 1, ""
        verb, last = arguments[0], arguments[-1]
        if verb == "version":
            return 0, "27.0\n"
        if verb == "context":
            return 0, "unix:///Volumes/disk/colima/docker.sock\n"
        if verb == "pull":
            return (0 if last in self.registry else 1), ""
        if arguments[:2] == ["image", "inspect"]:
            digest = self.registry[last]
            asked = "--platform" in arguments
            if asked and not self.containerd_store:
                return 125, ""
            named = asked or not self.containerd_store
            image = {
                "Architecture": self.architecture if named else "",
                "Os": "linux" if named else "",
                "RepoDigests": [f"registry.fly.io/ironroad@{digest}"],
            }
            return 0, json.dumps([image])
        if verb == "run" and "-d" in arguments:
            return self.start(arguments)
        if verb == "run":
            if callable(self.ledger):
                raise self.ledger(arguments)
            return self.ledger
        if verb == "exec":
            container = self.containers[arguments[1]]
            assert container["running"] and "$READ_API_KEY" in arguments[4], arguments
            status, body = self.routines[container["digest"]][last.split("?")[0]]
            return 0, f"HTTP/1.1 {status} OK\r\ncontent-length: 1\r\n\r\n{json.dumps(body)}"
        container = self.containers.get(last)
        if container is None:
            return 1, ""
        if verb == "logs":
            container["reads"] += 1
            if self.rest_of_report and container["running"] and container["reads"] == 2:
                container["log"] += self.rest_of_report
                container.update(running=False, exit_code=132)
            return 0, container["log"]
        if arguments[:3] == ["kill", "--signal", "TERM"]:
            if self.crashes_when_stopped == container["digest"]:
                container["log"] += "\n" + CRASH_LOG
            elif rehearsal.LISTENING in container["log"] and CRASH_LOG not in container["log"]:
                container.update(running=False, exit_code=0)
                container["log"] += rehearsal.CLEAN_SHUTDOWN
            return 0, ""
        if verb == "stop":
            if container["running"]:
                container.update(running=False, exit_code=137)
            return 0, ""
        if arguments[:3] == ["inspect", "--format", "{{.State.Running}}"]:
            return 0, f"{container['running']}\n".lower()
        if arguments[:3] == ["inspect", "--format", "{{.State.ExitCode}}"]:
            return 0, f"{container['exit_code'] or 0}\n"
        raise AssertionError(f"unexpected docker command: {arguments}")

    def start(self, arguments):
        data = re.search(r"source=(.*),target=/data", " ".join(arguments)).group(1)
        running_here = [
            name
            for name, other in self.containers.items()
            if other["running"] and other["data"] == data
        ]
        if running_here:
            raise AssertionError(f"{running_here} still has this copy open")
        name = arguments[arguments.index("--name") + 1]
        if name in self.containers:
            return 125, ""
        digest = arguments[-1].split("@")[1]
        database = Path(data) / rehearsal.DATABASE
        outcome = self.servers[digest](database)
        if outcome is None:
            return 125, ""
        self.booted.append((digest, str(database)))
        log, exit_code = outcome
        self.containers[name] = {
            "data": data,
            "digest": digest,
            "reads": 0,
            "log": log,
            "running": exit_code is None,
            "exit_code": exit_code,
        }
        return 0, name

    def git(self, arguments):
        # The settings and the exercises the release image was rehearsed with.
        if arguments[2] == "diff":
            assert arguments[3:7] == ["--quiet", TODAY, HEAD, "--"] and "game/sources" in arguments, arguments
            return int(self.server_changed), ""
        if arguments[2] == "cat-file":
            return (0 if arguments[4] == f"{TODAY}:{rehearsal.FLY_TOML}" else 128), ""
        if arguments[2:] == ["show", f"{TODAY}:{rehearsal.FLY_TOML}"]:
            return 0, self.today
        files = {rehearsal.FLY_TOML: self.rehearsed, rehearsal.EXERCISE_LIST: self.exercise_list}
        assert arguments[2] == "show" and arguments[3].startswith(f"{HEAD}:"), arguments
        return 0, files[arguments[3].partition(":")[2]]

    def curl(self, arguments):
        path = arguments[-1].removeprefix("https://ironroad.fly.dev")
        self.asked.append(path)
        answer = self.answers.get(path, 401)
        return (0, str(answer)) if answer else (7, "000")

    def fly(self, arguments):
        if arguments == ["auth", "docker"]:
            return 0, ""
        if arguments == ["deploy", "--help"]:
            answers = {True: (0, "--only-machines"), False: (0, "--image"), None: (1, "")}
            return answers[self.knows_only_machines]
        if arguments[:3] == ["volumes", "snapshots", "list"]:
            return 0, json.dumps(self.snapshots)
        if arguments[:3] == ["volumes", "snapshots", "create"]:
            fresh = {"created_at": rehearsal.now(), "status": "created", "size": 1}
            self.snapshots.append({"id": f"vs_fresh{len(self.snapshots) + 1}", **fresh})
            return 0, ""
        if arguments[:2] == ["machine", "list"]:
            return 0, json.dumps(
                [
                    {
                        "id": "serving01",
                        "state": "started",
                        "image_ref": {"digest": self.serving["digest"]},
                        "config": {
                            "mounts": [{"volume": "vol_canonical"}],
                            "env": self.settings,
                        },
                        "checks": [{"name": "health", "status": "passing"}],
                    },
                    {
                        "id": "rehearsal01",
                        "state": "stopped",
                        "image_ref": {"digest": self.rehearsal_digest},
                        "config": {"mounts": [{"volume": "vol_rehearsal"}]},
                    },
                ]
            )
        if arguments[:2] == ["volumes", "list"]:
            return 0, json.dumps(
                [
                    {
                        "id": "vol_canonical",
                        "name": "ironroad_data",
                        "attached_machine_id": "serving01",
                    }
                ]
            )
        if arguments[:2] == ["ssh", "console"]:
            assert "serving01" in arguments and arguments[-1].endswith("/app/ironroad-server list-users"), arguments
            return self.players
        if arguments[0] == "releases":
            release = {"Version": self.serving["version"], "ImageRef": self.serving["tag"]}
            return 0, json.dumps([release])
        raise AssertionError(f"unexpected fly command: {arguments}")

    def started(self):
        """The `docker run -d` commands, in order: one for each server start."""
        return [c for c in self.commands if c[1] == "run" and "-d" in c]


@unittest.skipUnless(shutil.which("sqlite3"), "SQLite CLI is required")
class BootCheckCase(unittest.TestCase):
    def setUp(self):
        # run() leaves closing its pipes to the garbage collector.
        warnings.simplefilter("ignore", ResourceWarning)
        temporary = tempfile.TemporaryDirectory(prefix="boot check ")
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        self.host = Host()
        self.answers = []
        self.options = SimpleNamespace(skip_bootcheck=False, preapprove_rehearsal=False)
        # Whatever the person running these tests has set must not decide them.
        self.enterContext(patch.dict(os.environ))
        os.environ.pop("IRONROAD_SLOW_MAC", None)
        self.prompted = 0
        for name, stand_in in {
            "run": self.host.run,
            "answer": self.answer,
            "rehearsal_base": lambda: self.root,
            "check_git_tree": lambda: (HEAD, HEAD, MIGRATIONS),
            "time": self.host,
            # Ollie at his own terminal, whoever runs these tests.
            "run_by_an_assistant": lambda: False,
        }.items():
            patcher = patch.object(rehearsal, name, stand_in)
            patcher.start()
            self.addCleanup(patcher.stop)
        # Never root, even when the tests are, so a server started as root shows.
        for name, number in {"getuid": 501, "getgid": 20}.items():
            patcher = patch.object(rehearsal.os, name, return_value=number)
            patcher.start()
            self.addCleanup(patcher.stop)
        self.directory = self.root / "test"
        self.download = self.directory / "download-1" / rehearsal.DATABASE
        self.copy = self.directory / "bootcheck-1/data" / rehearsal.DATABASE
        taken = datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(minutes=5)
        rehearsal.State("test").update(
            serving_machine="serving01",
            canonical_volume="vol_canonical",
            image_ref={"tag": "deployment-old", "digest": OLD_DIGEST},
            image_digest_ref=OLD_IMAGE,
            release_version=37,
            snapshot_id="vs_rehearsal",
            snapshot_created_at=taken.isoformat(),
            rehearsal_machine="rehearsal01",
            rehearsal_volume="vol_rehearsal",
            download_dir=str(self.download.parent),
            rehearsal_passed_attempt=1,
            rehearsal_exit=0,
            rehearsal_source=HEAD,
            rehearsed_ledger=MIGRATIONS,
            release_image_source=HEAD,
            release_image_pushed_at="2026-12-22T09:00:00+00:00",
            release_image_tag_ref=NEW_TAG,
        )
        self.download.parent.mkdir()
        with closing(sqlite3.connect(self.download)) as connection:
            connection.executescript("""
                CREATE TABLE grdb_migrations (identifier TEXT NOT NULL PRIMARY KEY);
                INSERT INTO grdb_migrations VALUES ('v1'), ('v2');
                CREATE TABLE xp_award (id INTEGER PRIMARY KEY);
                INSERT INTO xp_award VALUES (1), (2);
                CREATE TABLE xp_event (id INTEGER PRIMARY KEY, xp DOUBLE NOT NULL);
                INSERT INTO xp_event VALUES (1, 12.5), (2, 30);
                CREATE TABLE game_event (id TEXT PRIMARY KEY);
                INSERT INTO game_event VALUES ('result');
                CREATE TABLE recovery_energy_xp_outcome (status TEXT);
                INSERT INTO recovery_energy_xp_outcome VALUES ('pending'), ('applied');
            """)

    def answer(self, prompt):
        self.prompted += 1
        reply = self.answers.pop(0) if self.answers else "yes"
        if reply is KeyboardInterrupt:
            raise KeyboardInterrupt
        return reply

    def step(self, name):
        """One invocation of the script: the receipt is read back from disk."""
        with redirect_stdout(io.StringIO()) as output:
            getattr(rehearsal, name)(rehearsal.State("test"), self.options)
        return output.getvalue()

    def main(self, *arguments):
        """The same, as the operator types it, choosing the rehearsal as well."""
        with redirect_stdout(io.StringIO()) as output, redirect_stderr(output):
            self.assertEqual(rehearsal.main(list(arguments)), 0, output.getvalue())
        return output.getvalue()

    def saved(self, key="bootcheck"):
        return rehearsal.State("test")[key]

    def way_back(self):
        return self.saved()["previous_image"]

    def predeploy(self):
        self.host.docker_running = False
        return self.step("predeploy")

    def deploy(self):
        self.host.serving = {"digest": NEW_DIGEST, "version": 38, "tag": NEW_TAG}

    def answer_in(self, output):
        """The one paragraph about going back. Something always follows it."""
        self.assertEqual(output.count("Going back to "), 1)
        answer, _, rest = output[output.index("Going back to ") :].partition(
            "\nReady to deploy" if "\nReady to deploy" in output else "\n\n"
        )
        self.assertTrue(rest)
        return answer


class XPLogTests(BootCheckCase):
    def boot(self, server):
        rehearsal.State("test").update(image_digest_ref=NEW_IMAGE, rehearsed_ledger=[*MIGRATIONS, rehearsal.XP_HISTORY])
        self.host.servers[NEW_DIGEST] = server
        return self.step("bootcheck")

    def test_a_release_whose_xp_logs_agree_goes_on(self):
        self.boot(server_that_compares_xp(phone=1000.9))
        for boot in self.saved()["boots"]:
            self.assertIs(boot["checks"]["xp_logs_agree"], True)

    def test_a_release_stops_on_a_difference_and_says_where_but_not_whose(self):
        with self.assertRaises(rehearsal.RehearsalError) as stopped:
            self.boot(server_that_compares_xp(phone=1084))
        said = str(stopped.exception)
        self.assertIn("chest +84.0 XP on the phone, first on 2026-09-03, scored with another body weight", said)
        for private in ("owner", "71.5"):
            self.assertNotIn(private, said)
        self.assertEqual(self.saved()["status"], "failed")

    def test_a_release_that_compared_nothing_stops_too(self):
        with self.assertRaises(rehearsal.RehearsalError) as stopped:
            self.boot(server_that_compares_xp(phone=1000, log=""))
        self.assertIn("not compared", str(stopped.exception))


class ReleaseImageBootTests(BootCheckCase):
    def test_the_two_boots_run_and_record_exactly_what_they_always_did(self):
        # Written against the script as it was before it could also start
        # today's image. Production already runs this image, so nothing follows.
        rehearsal.State("test").update(image_digest_ref=NEW_IMAGE)
        output = self.step("bootcheck")
        folder = self.directory / "bootcheck-1"
        isolated = ["--platform", "linux/amd64", "--pull", "never", "--network", "none"]

        def boot(number):
            name = f"ironroad-bootcheck-test-1-boot{number}"
            exit_code = ["docker", "inspect", "--format", "{{.State.ExitCode}}", name]
            return [
                ["docker", "run", "-d", "--name", name, *isolated]
                + ["--user", f"{os.getuid()}:{os.getgid()}"]
                + ["--env-file", f"{folder}/boot.env"]
                + ["--mount", f"type=bind,source={folder}/data,target=/data"]
                + [NEW_IMAGE],
                ["docker", "logs", name],
                ["docker", "kill", "--signal", "TERM", name],
                ["docker", "logs", name],
                ["docker", "inspect", "--format", "{{.State.Running}}", name],
                ["docker", "stop", "--time", "1", name],
                exit_code,
                ["docker", "logs", name],
            ]

        self.assertEqual(
            self.host.commands,
            [
                ["docker", "version", "--format", "{{.Server.Version}}"],
                ["docker", "context", "inspect", "--format", "{{.Endpoints.docker.Host}}"],
                ["fly", "auth", "docker"],
                ["docker", "pull", "--platform", "linux/amd64", NEW_TAG],
                ["docker", "image", "inspect", NEW_TAG],
                ["docker", "run", "--name", "ironroad-bootcheck-test-1-ledger", *isolated]
                + [NEW_IMAGE, "./ironroad-server", "--print-migrations"],
                *boot(1),
                *boot(2),
            ],
        )
        self.assertIn(
            "\nLOCAL CHANGE: log Docker in to registry.fly.io and pull the release image for "
            "linux/amd64. This writes a registry credential to ~/.docker/config.json and downloads "
            f"the image into Docker's disk:\n  fly auth docker\n  docker pull --platform linux/amd64 {NEW_TAG}\n",
            output,
        )
        self.assertIn("  boot 2: protected_tables_unchanged   pass\n", output)
        record = self.saved()
        record.pop("previous_image", None)
        self.assertEqual(
            record["boots"],
            [
                {
                    "boot": number,
                    "container": f"ironroad-bootcheck-test-1-boot{number}",
                    "log": f"{folder}/boot{number}.log",
                    "exit_code": "0",
                    "checks": {
                        "listened": True,
                        "exit_code_0": True,
                        "shut_down_cleanly": True,
                        "integrity_ok": True,
                        "foreign_keys_ok": True,
                        "ledger_matches_rehearsal": True,
                        "protected_tables_unchanged": True,
                    },
                    "changed_tables": {},
                    "ledger_last": ["v3-new"],
                }
                for number in (1, 2)
            ],
        )
        self.assertEqual(
            sorted(record),
            ["attempt", "boots", "directory", "environment_names", "fingerprints_before"]
            + ["finished_at", "image", "number", "pending_outcome_count"]
            + ["pending_outcome_count_after_boot", "protected_tables", "source", "started_at"]
            + ["status", "workout_xp_finalization_policy"],
        )
        self.assertEqual((record["status"], record["image"]), ("passed", NEW_IMAGE))
        self.assertEqual(record["pending_outcome_count_after_boot"], 1)
        self.assertEqual(self.saved("release_image_digest_ref"), NEW_IMAGE)

    def test_a_docker_that_names_a_platform_only_when_asked_is_asked(self):
        self.host.containerd_store = True
        output = self.step("bootcheck")
        self.assertEqual(self.saved()["status"], "passed")
        self.assertIn("Going back to release v37 is PROVEN", output)
        inspect = ["docker", "image", "inspect"]
        self.assertEqual(
            [command for command in self.host.commands if command[:3] == inspect],
            [
                [*inspect, *asked, tag]
                for tag in (NEW_TAG, OLD_TAG)
                for asked in ([], ["--platform", "linux/amd64"])
            ],
        )

    def test_an_image_for_another_platform_is_refused_by_either_docker(self):
        self.host.architecture = "arm64"
        for store in (False, True):
            self.host.containerd_store = store
            with self.subTest(containerd_store=store):
                with self.assertRaisesRegex(
                    rehearsal.RehearsalError, "linux/arm64, not linux/amd64"
                ):
                    self.step("bootcheck")
                self.assertEqual(self.host.booted, [])

    def test_a_failed_release_boot_stops_there(self):
        self.host.servers[NEW_DIGEST] = server_that_changes_a_protected_table
        with self.assertRaises(rehearsal.RehearsalError) as stop:
            self.step("bootcheck")
        self.assertIn("Boot 1 of the release image failed a check", str(stop.exception))
        self.assertIn("'xp_award': ['2', '1']", str(stop.exception))
        self.assertEqual(self.saved()["status"], "failed")
        self.assertNotIn("previous_image", self.saved())
        self.assertEqual(len(self.host.started()), 1)


    def test_a_crashed_server_is_not_waited_for(self):
        # On a slow Mac the wait would have been three hours, and then as long
        # again for a server that could not hear that it should stop.
        self.host.servers[NEW_DIGEST] = server_that_crashes_and_hangs
        with patch.dict(os.environ, {"IRONROAD_SLOW_MAC": "12"}):
            with self.assertRaises(rehearsal.RehearsalError) as stop:
                self.step("bootcheck")
        self.assertLess(self.host.seconds, 60)
        [stopped] = [c for c in self.host.commands if c[1] == "stop"]
        self.assertEqual(stopped[2:4], ["--time", "1"])
        self.assertIn("The server crashed", str(stop.exception))
        self.assertIn("\"Signal 4\"", str(stop.exception))
        self.assertFalse(self.saved()["boots"][0]["checks"]["listened"])

    def test_a_crash_before_the_first_boot_is_named_as_well(self):
        self.host.ledger = 132, CRASH_LOG
        with self.assertRaises(rehearsal.RehearsalError) as stop:
            self.step("bootcheck")
        self.assertIn("The server crashed (\"Signal 4\"); where Docker emulates Intel", str(stop.exception))
        self.host.ledger = 1, "no such command"
        with self.assertRaises(rehearsal.CommandFailed):
            self.step("bootcheck")

    def test_one_that_hangs_there_is_put_away(self):
        limits = []
        def hangs(arguments):
            limits.append(self.host.timeout)
            return rehearsal.CommandTimedOut(arguments, 0, rehearsal.Result(-9, "", CRASH_LOG))
        self.host.ledger = hangs
        with self.assertRaises(rehearsal.RehearsalError) as stop:
            self.step("bootcheck")
        self.assertIn("The server crashed", str(stop.exception))
        self.assertLessEqual(limits[0], 120)
        self.assertEqual(self.host.commands[-1][1:], ["stop", "--time", "1", "ironroad-bootcheck-test-1-ledger"])

    def test_a_crash_is_given_time_to_say_where_it_was(self):
        self.host.servers[NEW_DIGEST] = lambda database: ("*** Signal 4: Backtracing from 0x4005a32ce0...", None)
        self.host.rest_of_report = " done ***\n\nThread 7 crashed:\n0 migrate() at Database.swift:18\n"
        with self.assertRaises(rehearsal.RehearsalError) as stop:
            self.step("bootcheck")
        self.assertIn("The server crashed", str(stop.exception))
        self.assertIn("Database.swift:18", Path(self.saved()["boots"][0]["log"]).read_text())

    def test_nor_is_one_that_crashes_later(self):
        # It can happen at any moment, and the time to stop is as long on a slow Mac.
        for change in ({"servers": {NEW_DIGEST: server_that_listens_and_then_crashes}}, {"crashes_when_stopped": NEW_DIGEST}):
            with self.subTest(change=change), patch.multiple(self.host, seconds=0.0, **change):
                with patch.dict(os.environ, {"IRONROAD_SLOW_MAC": "12"}):
                    with self.assertRaises(rehearsal.RehearsalError) as stop:
                        self.step("bootcheck")
                self.assertLess(self.host.seconds, 60)
                self.assertIn("The server crashed", str(stop.exception))


EXERCISE_LIST = '''public enum ExerciseLibrary {
    private static let rows = """
        AAAA0001 | Bench Press (Barbell) | weight_reps | chest | triceps shoulders
        AAAA0002 | Farmer's Walk | weight_distance | forearms
        AAAA0003 | Old Curl | weight_reps | biceps | | AAAA0001
        """
}
'''
EXERCISES = """
    CREATE TABLE exercise_template (id TEXT PRIMARY KEY NOT NULL, title TEXT, type TEXT, primary_muscle_group TEXT,
        secondary_muscle_groups TEXT, is_custom INTEGER, fetched_at DOUBLE NOT NULL);
    INSERT INTO exercise_template VALUES
        ('AAAA0001', 'Bench Press (Barbell)', 'weight_reps', 'chest', '["triceps","shoulders"]', 0, 1767000000.1234567),
        ('own-1', 'Secret' || char(10) || '"Curl"', 'weight_reps', NULL, NULL, 1, 1767000000.5);
"""


def fills_the_list(database):
    """What `SQLiteExerciseTemplateCache.fill` does to a database without Hevy."""
    for row in (
        ("AAAA0002", "Farmer's Walk", "weight_distance", "forearms", "[]", 0, 0.0),
        ("AAAA0003", "Old Curl", "weight_reps", "biceps", "[]", 0, 0.0),
    ):
        with closing(sqlite3.connect(database)) as connection, connection:
            connection.execute("INSERT OR IGNORE INTO exercise_template VALUES (?, ?, ?, ?, ?, ?, ?)", row)


class ExerciseListTests(BootCheckCase):
    """The server writes Ironroad's own exercises at every start. Nothing else
    may happen to that table."""

    def setUp(self):
        super().setUp()
        self.list = self.root / "ExerciseLibrary.swift"
        self.list.write_text(EXERCISE_LIST)
        self.enterContext(patch.object(rehearsal, "EXERCISE_LIST", str(self.list)))
        with closing(sqlite3.connect(self.download)) as connection:
            connection.executescript(EXERCISES)

    def server(self, *later, first=(), fills=True):
        """One that fills the list, then does `first` at its first start and
        `later` at every one after it."""
        def start(database):
            again = "v3-new" in rehearsal.ledger(database)
            if fills:
                fills_the_list(database)
            for sql in later if again else first:
                change(database, sql)
            return release_server(database)
        self.host.servers[NEW_DIGEST] = start

    def refused(self, boot, words):
        with self.assertRaises(rehearsal.RehearsalError) as stop, redirect_stdout(io.StringIO()) as output:
            rehearsal.bootcheck(rehearsal.State("test"), self.options)
        self.assertIn(f"Boot {boot} of the release image failed a check; do not deploy", str(stop.exception))
        self.assertIn(words, str(stop.exception))
        self.assertEqual(self.saved()["status"], "failed")
        self.assertFalse(self.saved()["boots"][-1]["checks"]["protected_tables_unchanged"])
        # A player names exercises too.
        self.assertNotIn("Secret", output.getvalue() + str(stop.exception) + json.dumps(self.saved()))

    def test_the_whole_list_may_arrive_once(self):
        self.server()
        output = self.step("bootcheck")
        self.assertIn("  boot 1: exercises in the database  2 before, 4 after\n", output)
        self.assertIn("  boot 2: exercises in the database  4 before, 4 after\n", output)
        self.assertIn("Going back to release v37 is PROVEN", output)
        self.assertEqual([boot["changed_tables"] for boot in self.saved()["boots"]], [{}, {}])

    def test_a_database_that_has_them_all_stays_as_it_is(self):
        fills_the_list(self.download)
        self.server()
        self.step("bootcheck")
        self.assertEqual([boot["exercises"] for boot in self.saved()["boots"]], [[4, 4], [4, 4]])

    def test_no_column_of_an_exercise_that_was_there_may_change(self):
        for column, value in {
            "title": "'Secret \"Curl\"'",
            "type": "'reps_only'",
            "primary_muscle_group": "''",
            "secondary_muscle_groups": "'[]'",
            "is_custom": "0",
            "fetched_at": "fetched_at + 0.001",
        }.items():
            with self.subTest(column=column):
                self.server(first=[f"UPDATE exercise_template SET {column} = {value} WHERE id = 'own-1'"])
                self.refused(1, f"1 exercises read differently ({column})")

    def test_one_of_the_list_is_no_exception_if_it_was_there(self):
        # Hevy sent it, so what Hevy said stays.
        self.server(first=["UPDATE exercise_template SET fetched_at = 0 WHERE id = 'AAAA0001'"])
        self.refused(1, "1 exercises read differently (fetched_at)")

    def test_none_may_go(self):
        self.server(first=["DELETE FROM exercise_template WHERE id = 'own-1'"])
        self.refused(1, "1 of 2 exercises are gone")

    def test_a_count_that_comes_out_right_hides_nothing(self):
        stranger = "INSERT INTO exercise_template VALUES ('own-2', 'Secret Row', 'weight_reps', 'lats', '[]', 1, 5)"
        self.server(first=["DELETE FROM exercise_template WHERE id = 'own-1'", stranger])
        self.refused(1, "1 of 2 exercises are gone")
        self.assertIn("1 new exercises are not in Ironroad's own list", str(self.saved()["boots"]))

    def test_a_new_one_that_is_not_in_the_list_is_refused(self):
        self.server(first=["INSERT INTO exercise_template VALUES ('BBBB0001', 'Secret Row', 'weight_reps', 'lats', '[]', 0, 0)"])
        self.refused(1, "1 new exercises are not in Ironroad's own list")

    def test_a_new_one_must_read_as_the_list_has_it(self):
        for change_to in ("title = 'Farmers Walk'", "type = 'duration'", "primary_muscle_group = 'lats'",
                          "secondary_muscle_groups = '[\"lats\"]'", "is_custom = 1", "fetched_at = 7"):
            with self.subTest(change_to=change_to):
                self.server(first=[f"UPDATE exercise_template SET {change_to} WHERE id = 'AAAA0002'"])
                self.refused(1, "1 new exercises are not as Ironroad's own list has them")

    def test_the_list_must_arrive_whole(self):
        self.server(first=["DELETE FROM exercise_template WHERE id = 'AAAA0003'"])
        self.refused(1, "only 2 of the 3 in Ironroad's own list are there")
        self.server(fills=False)
        self.refused(1, "only 1 of the 3 in Ironroad's own list are there")

    def test_a_second_start_may_change_nothing(self):
        for sql, words in {
            "UPDATE exercise_template SET fetched_at = 7 WHERE id = 'AAAA0002'": "1 exercises read differently (fetched_at)",
            "DELETE FROM exercise_template WHERE id = 'AAAA0003'": "1 of 4 exercises are gone",
            "INSERT INTO exercise_template VALUES ('BBBB0001', 'Row', 'reps_only', 'lats', '[]', 0, 0)":
                "1 new exercises are not in Ironroad's own list",
        }.items():
            with self.subTest(sql=sql):
                self.server(sql)
                self.refused(2, words)

    def test_the_table_may_not_go(self):
        self.server(first=["DROP TABLE exercise_template"])
        self.refused(1, "the table is gone")

    def test_a_release_without_a_list_may_add_none(self):
        self.list.unlink()
        self.server()
        self.refused(1, "2 new exercises are not in Ironroad's own list")

    def test_todays_server_must_leave_the_list_alone(self):
        self.server()
        def takes_them_out(database):
            change(database, "DELETE FROM exercise_template WHERE fetched_at = 0")
            return rehearsal.LISTENING, None
        self.host.servers[OLD_DIGEST] = takes_them_out
        self.step("bootcheck")
        self.assertEqual(self.way_back()["status"], "failed")
        self.assertEqual(self.way_back()["changed_tables"], {"exercise_template": ["2 of 4 exercises are gone"]})

    def test_a_list_that_cannot_be_read_stops_the_rehearsal(self):
        line = "        AAAA0002 | Farmer's Walk | weight_distance | forearms\n"
        for other in ("        AAAA0002 | Farmer's Walk\n", line + line, "        AAAA0002 | | weight_distance | forearms\n", "\n"):
            with self.subTest(line=other):
                self.list.write_text(EXERCISE_LIST.replace(line, other))
                self.server()
                with self.assertRaisesRegex(rehearsal.RehearsalError, "cannot be read"):
                    self.step("bootcheck")
        self.list.write_text("public enum ExerciseLibrary {}")
        with self.assertRaisesRegex(rehearsal.RehearsalError, "cannot be read"):
            self.step("bootcheck")
        self.assertEqual(self.host.booted, [])


class PreviousImageTests(BootCheckCase):
    def test_todays_server_starts_third_on_its_own_copy_of_the_upgraded_database(self):
        before = hashlib.sha256(self.download.read_bytes()).hexdigest()
        output = self.step("bootcheck")
        own = self.directory / "bootcheck-1/previous-1/data" / rehearsal.DATABASE
        self.assertEqual(
            self.host.booted,
            [(NEW_DIGEST, str(self.copy))] * 2 + [(OLD_DIGEST, str(own))],
        )
        self.assertEqual(hashlib.sha256(self.download.read_bytes()).hexdigest(), before)
        self.assertEqual(own.parent.stat().st_mode & 0o777, 0o700)
        self.assertEqual(own.stat().st_mode & 0o777, 0o600)
        self.assertTrue((own.parent / "webhook-archive").is_dir())
        # Isolated, mounted and configured as the release image was.
        _, second, third = self.host.started()
        name = "ironroad-bootcheck-test-1-previous1"
        swapped = {
            "ironroad-bootcheck-test-1-boot2": name,
            NEW_IMAGE: OLD_IMAGE,
            f"type=bind,source={self.copy.parent},target=/data": (
                f"type=bind,source={own.parent},target=/data"
            ),
        }
        self.assertEqual(third, [swapped.get(part, part) for part in second])
        self.assertEqual(self.saved()["status"], "passed")
        self.assertEqual(len(self.saved()["boots"]), 2)
        answer = self.way_back()
        self.assertEqual((answer["status"], answer["release_version"]), ("passed", 37))
        self.assertEqual((answer["image"], answer["container"]), (OLD_IMAGE, name))
        self.assertEqual(set(answer["checks"]), set(self.saved()["boots"][0]["checks"]))
        self.assertTrue(all(answer["checks"].values()))
        self.assertTrue(Path(answer["log"]).read_text().startswith(rehearsal.LISTENING))
        self.assertIn("release v37: protected_tables_unchanged   pass\n", output)
        # Docker was logged in again, so this is still the last thing said.
        self.assertTrue(output.endswith("and quit Docker before deploying.\n"))

    def test_it_is_pulled_for_amd64_behind_the_same_kind_of_prompt(self):
        output = self.step("bootcheck")
        self.assertEqual(self.prompted, 2)
        self.assertIn(
            "\nLOCAL CHANGE: log Docker in to registry.fly.io and pull the image of release v37, "
            "which production ran at inventory, for linux/amd64.",
            output,
        )
        second_boot = self.host.commands.index(self.host.started()[1])
        later = self.host.commands[second_boot:]
        self.assertIn(["fly", "auth", "docker"], later)
        self.assertIn(["docker", "pull", "--platform", "linux/amd64", OLD_TAG], later)

    def test_the_approval_given_at_the_start_covers_both_pulls(self):
        self.options.preapprove_rehearsal = True
        self.step("bootcheck")
        self.assertEqual(self.prompted, 0)
        approved = self.saved("preapproved")
        self.assertEqual([item["kind"] for item in approved], ["LOCAL CHANGE"] * 2)
        self.assertEqual([item["action"].split()[-1] for item in approved], [NEW_TAG, OLD_TAG])

    def assert_recorded_as_failed(self, server, *broken):
        self.host.servers[OLD_DIGEST] = server
        self.assertIn("does NOT WORK", self.main("bootcheck", "--label", "test"))
        self.assertEqual(self.saved()["status"], "passed")
        answer = self.way_back()
        self.assertEqual(answer["status"], "failed")
        failed = {name for name, ok in answer.get("checks", {}).items() if not ok}
        self.assertEqual(failed, set(broken))
        # Still what the release image left, whatever this server did to it.
        self.assertEqual(self.saved()["pending_outcome_count_after_boot"], 1)
        # Asked again, it starts from a copy that the first try never touched.
        self.host.servers[OLD_DIGEST] = older_server
        self.assertIn("is PROVEN", self.step("bootcheck"))

    def test_a_server_that_exits_is_recorded_as_failed(self):
        self.assert_recorded_as_failed(
            server_that_exits, "listened", "exit_code_0", "shut_down_cleanly"
        )

    def test_a_server_that_never_listens_is_recorded_as_failed(self):
        self.assert_recorded_as_failed(
            server_that_never_listens, "listened", "exit_code_0", "shut_down_cleanly"
        )

    def test_a_crash_of_the_emulator_is_not_taken_for_a_dead_way_back(self):
        for server in (server_that_crashes_and_hangs, server_that_listens_and_then_crashes):
            self.host.servers[OLD_DIGEST] = server
            output = self.step("bootcheck")
            self.assertIn("was NOT TESTED: The server crashed", output)
            self.assertIn('("Signal 4"); where Docker emulates Intel, section 3', output)
            self.assertIn(self.way_back()["log"], output)
            self.assertIn("To test it, start Docker and run", output)

    def test_a_server_that_changes_a_protected_table_is_recorded_as_failed(self):
        self.assert_recorded_as_failed(
            server_that_changes_a_protected_table, "protected_tables_unchanged"
        )

    def test_a_server_that_loses_a_migration_is_recorded_as_failed(self):
        self.assert_recorded_as_failed(server_that_loses_a_migration, "ledger_matches_rehearsal")

    def test_a_server_that_breaks_a_rule_is_recorded_as_failed(self):
        self.assert_recorded_as_failed(server_that_breaks_a_rule, "integrity_ok")

    def test_a_server_that_leaves_an_orphan_is_recorded_as_failed(self):
        self.assert_recorded_as_failed(server_that_leaves_an_orphan, "foreign_keys_ok")

    def test_a_server_that_leaves_an_unreadable_file_is_recorded_as_failed(self):
        self.assert_recorded_as_failed(server_that_ruins_the_file)
        # 26 or 1: which one depends on the sqlite3 that runs this test.
        self.assertRegex(self.step("report"), r"An earlier try failed: .* exited (26|1)\. Only to undo")

    def test_a_server_that_leaves_a_damaged_page_is_recorded_as_failed(self):
        # What sqlite3 exits with then: SQLITE_CORRUPT.
        self.host.read_faults = [11]
        self.assert_recorded_as_failed(older_server)

    def test_a_newer_sqlite3_says_in_words_that_a_page_is_damaged(self):
        self.host.read_faults = [
            lambda arguments: rehearsal.CommandFailed(
                arguments,
                rehearsal.Result(
                    1, "", "Error in 4th command line argument: database disk image is malformed\n"
                ),
            )
        ]
        self.assert_recorded_as_failed(older_server)

    def test_a_failed_answer_stands_until_there_is_a_new_one(self):
        self.host.servers[OLD_DIGEST] = server_killed_for_memory
        self.step("bootcheck")
        self.assertIn("previous-1/boot.log", self.way_back()["log"])
        # Another failure is a new answer too, with a log of its own.
        self.step("bootcheck")
        failed = self.way_back()
        self.assertEqual(failed["status"], "failed")
        self.assertIn("previous-2/boot.log", failed["log"])
        # Docker has more memory now, but the test is refused, impossible or cut short.
        self.host.servers[OLD_DIGEST] = older_server
        for reason, trouble in (
            ("Stopped at your answer", patch.object(self, "answers", ["no"])),
            ("Docker is not running", patch.object(self.host, "docker_running", False)),
        ):
            with trouble:
                output = self.step("bootcheck")
            self.assertIn("Last time it did not work: its image does not start", output)
            self.assertIn(f"Not tested again: {reason}", output)
            self.assertIn("does NOT WORK", self.answer_in(output))
            self.assertEqual(self.way_back(), failed)
        self.host.interrupt_on = ["docker", "logs", "ironroad-bootcheck-test-1-previous3"]
        with self.assertRaises(KeyboardInterrupt):
            self.step("bootcheck")
        self.assertEqual(self.way_back(), failed)
        self.assertIn("is PROVEN", self.answer_in(self.step("bootcheck")))
        # What failed is still in the receipt, and still said.
        self.assertEqual(self.way_back()["failed_before"], failed)
        self.assertIn("An earlier try failed: its image does not start", self.step("report"))

    def test_a_fault_on_this_mac_is_no_answer(self):
        def timed_out(arguments):
            return rehearsal.CommandTimedOut(arguments, 600, rehearsal.Result(-9, "", ""))

        def not_installed(arguments):
            return rehearsal.RehearsalError("`sqlite3` is not installed or not on PATH.")

        def no_memory(arguments):
            return OSError("Cannot allocate memory")

        def answer_after(faults):
            self.host.read_faults = faults
            return self.answer_in(self.step("bootcheck"))

        # Killed, a plain error, a locked file: none is SQLite calling the file damaged.
        for fault in (timed_out, not_installed, no_memory, -9, 1, 5):
            with self.subTest(fault=fault):
                self.assertIn("was NOT TESTED", answer_after([fault]))
                self.assertEqual(self.way_back()["status"], "not run")
        # The first read after the old server has run, the second, and so on
        # until there is none left to fail.
        for before in itertools.count():
            answer = answer_after([None] * before + [timed_out])
            if self.host.read_faults:
                break
            self.assertIn("was NOT TESTED", answer)
        self.assertGreater(before, 5)
        self.assertIn("is PROVEN", answer)

    def test_a_boot_check_saved_before_this_step_runs_only_what_is_missing(self):
        self.answers = ["yes", "no"]
        self.step("bootcheck")
        saved = self.saved()
        del saved["previous_image"]
        rehearsal.State("test").update(bootcheck=saved)
        self.host.commands.clear()
        self.assertIn("Boot check passed at", self.step("bootcheck"))
        self.assertEqual([c[-1] for c in self.host.started()], [OLD_IMAGE])
        self.assertNotIn(NEW_TAG, [part for c in self.host.commands for part in c])
        self.assertEqual(self.way_back()["status"], "passed")
        self.assertEqual({**self.saved(), "previous_image": None}, {**saved, "previous_image": None})
        # Once it is known, there is nothing left to run.
        self.host.commands.clear()
        self.assertIn("is PROVEN", self.step("bootcheck"))
        self.assertEqual(self.host.commands, [])

    def test_a_check_cut_short_is_run_again_once_its_server_is_stopped(self):
        self.answers = ["yes", KeyboardInterrupt]
        with self.assertRaises(KeyboardInterrupt):
            self.step("bootcheck")
        self.assertEqual(self.saved()["status"], "passed")
        # Then again with the old server up, which Docker leaves running.
        first, second = (f"ironroad-bootcheck-test-1-previous{n}" for n in (1, 2))
        self.host.interrupt_on = ["docker", "logs", first]
        with self.assertRaises(KeyboardInterrupt):
            self.step("bootcheck")
        self.assertIn("NOT TESTED", self.step("report"))
        self.answers = ["no"]
        self.step("bootcheck")
        self.assertTrue(self.host.containers[first]["running"])
        self.step("bootcheck")
        self.assertFalse(self.host.containers[first]["running"])
        self.assertEqual((self.way_back()["status"], self.way_back()["container"]), ("passed", second))
        self.assertEqual([c[-1] for c in self.host.started()], [NEW_IMAGE] * 2 + [OLD_IMAGE] * 2)

    def test_the_same_image_is_said_and_skipped(self):
        rehearsal.State("test").update(image_digest_ref=NEW_IMAGE)
        said = "production already runs this exact image"
        self.assertIn(said, self.step("bootcheck"))
        self.assertEqual(len(self.host.started()), 2)
        self.assertEqual(self.prompted, 1)
        self.assertEqual(self.saved()["status"], "passed")
        self.assertEqual(self.way_back()["status"], "same image")
        self.assertIn(said, self.step("report"))

    def test_what_stopped_the_check_is_recorded_and_it_is_tried_again(self):
        @contextmanager
        def copy_moved_away():
            self.copy.rename(self.root / "elsewhere")
            yield
            (self.root / "elsewhere").rename(self.copy)

        registry, servers = self.host.registry, self.host.servers
        for reason, trouble in (
            ("Stopped at your answer", patch.object(self, "answers", ["yes", "no"])),
            ("Docker is not running", patch.object(self.host, "docker_running", False)),
            ("linux/arm64, not linux/amd64", patch.object(self.host, "architecture", "arm64")),
            ("docker pull", patch.dict(registry, clear=True)),
            (
                f"{OLD_TAG} now names ['{NEW_IMAGE}'], not the image of release v37",
                patch.dict(registry, {OLD_TAG: NEW_DIGEST}),
            ),
            ("docker run", patch.dict(servers, {OLD_DIGEST: server_docker_cannot_start})),
            (str(self.copy), copy_moved_away()),
        ):
            with self.subTest(reason=reason):
                with trouble:
                    output = self.step("bootcheck")
                self.assertEqual(self.saved()["status"], "passed")
                self.assertEqual(self.way_back()["status"], "not run")
                self.assertIn(reason, self.way_back()["reason"])
                self.assertIn(reason, output.split("NOT TESTED")[1])
                self.assertEqual([digest for digest, _ in self.host.booted], [NEW_DIGEST] * 2)
        self.step("bootcheck")
        self.assertEqual(self.way_back()["status"], "passed")

    def test_what_is_needed_to_test_it_and_has_gone_is_said(self):
        self.answers = ["yes", "no"]
        self.assertIn("To test it, start Docker and run", self.step("bootcheck"))
        for name in ("data/ironroad.sqlite", "boot.env"):
            needed = self.directory / "bootcheck-1" / name
            with self.subTest(name=name):
                needed.rename(self.root / "elsewhere")
                # Said at once, not only after following advice that cannot work.
                self.assertNotIn("start Docker", self.answer_in(self.step("report")))
                output = self.step("bootcheck")
                self.assertIn(f"{needed} is no longer there", self.way_back()["reason"])
                self.assertNotIn("start Docker", self.answer_in(output))
                self.assertIn("a new one with a new --label can", self.answer_in(output))
                (self.root / "elsewhere").rename(needed)
        self.assertEqual(len(self.host.started()), 2)

    def test_a_skipped_boot_check_does_not_start_it(self):
        self.options.skip_bootcheck = True
        self.step("bootcheck")
        self.assertEqual(self.host.commands, [])


class SettingsReleaseTests(BootCheckCase):
    """A release that only switches something on. Undone with the settings it
    brought, it would still be on."""

    def setUp(self):
        super().setUp()
        self.production_runs(NEW_DIGEST)

    def production_runs(self, digest):
        self.host.registry[TODAY_TAG] = digest
        self.host.serving = {"digest": digest, "version": 37, "tag": TODAY_TAG}
        self.host.rehearsal_digest = digest
        rehearsal.State("test").update(
            image_ref={"tag": f"rehearsed-{TODAY}", "digest": digest},
            image_digest_ref=f"registry.fly.io/ironroad@{digest}",
            settings_commit=TODAY,
        )

    def settings_of(self, start):
        return dict(line.split("=", 1) for line in Path(start[start.index("--env-file") + 1]).read_text().splitlines())

    def assert_undone_with_todays_settings(self, output, digest):
        self.assertEqual([booted for booted, _ in self.host.booted], [NEW_DIGEST] * 2 + [digest])
        _, new, old = map(self.settings_of, self.host.started())
        self.assertEqual(old.pop("IRONROAD_OLD_SWITCH"), "true")
        # Its practice keys too, or the copy of Hevy's routines is not its own.
        self.assertEqual(old, new)
        file = self.directory / "bootcheck-1/previous-1/fly.toml"
        self.assertEqual(file.read_text(), self.host.today)
        answer = self.answer_in(output)
        self.assertIn("Going back to release v37 is PROVEN on snapshot vs_rehearsal", answer)
        self.assertIn(f"with its own settings, those of commit {TODAY}, and leaves", answer)
        command = answer[answer.index("fly deploy ") :].split()
        self.assertEqual(command[command.index("--image") + 1], TODAY_TAG)
        self.assertIn(f"--config '{file}'", answer)

    def test_the_same_image_starts_again_with_the_settings_it_has_today(self):
        self.step("bootcheck")
        self.assert_undone_with_todays_settings(self.step("report"), NEW_DIGEST)

    def test_so_does_another_image_of_the_same_server(self):
        # The line of a test that names the setting is copied into the build.
        self.production_runs(OLD_DIGEST)
        self.step("bootcheck")
        self.assert_undone_with_todays_settings(self.step("report"), OLD_DIGEST)

    def test_a_new_server_is_undone_with_the_settings_it_brought(self):
        self.production_runs(OLD_DIGEST)
        self.host.server_changed = True
        self.step("bootcheck")
        _, new, old = map(self.settings_of, self.host.started())
        self.assertEqual(old, new)
        answer = self.answer_in(self.step("report"))
        self.assertIn("is PROVEN", answer)
        self.assertIn("with this release's settings, and leaves", answer)
        self.assertIn(CONFIG, answer)

    def test_predeploy_passes_before_and_after_as_for_any_release(self):
        self.host.settings["IRONROAD_OLD_SWITCH"] = "true"
        self.step("bootcheck")
        self.step("freshsnapshot")
        self.assertIn("TO DEPLOY NOW", self.predeploy())
        self.deploy()
        # Fly has a new release and still the old settings: not live yet.
        with self.assertRaisesRegex(rehearsal.RehearsalError, ": IRONROAD_OLD_SWITCH"):
            self.predeploy()
        del self.host.settings["IRONROAD_OLD_SWITCH"]
        after = self.predeploy()
        self.assertIn("Post-deploy check passed", after)
        self.assertIn("fly.toml'", self.answer_in(after))

    def test_settings_of_unknown_origin_are_said_and_not_called_a_way_back(self):
        rehearsal.State("test").update(settings_commit=None)
        output = self.step("bootcheck")
        self.assertIn("was NOT TESTED: production already runs this exact image, and which commit", output)

    def test_a_commit_is_believed_only_with_exactly_its_settings(self):
        def serving(tag=f"rehearsed-{TODAY}", **settings):
            running = {k: str(v) for k, v in tomllib.loads(self.host.today)["env"].items()}
            return {"image_ref": {"tag": tag}, "config": {"env": running | {"FLY_REGION": "lhr"} | settings}}

        with redirect_stdout(io.StringIO()):
            self.assertEqual(rehearsal.settings_commit(serving()), TODAY)
            self.assertIsNone(rehearsal.settings_commit(serving(IRONROAD_OLD_SWITCH="false")))
            self.assertIsNone(rehearsal.settings_commit(serving(IRONROAD_NEWER_SWITCH="true")))
            for tag in ("deployment-old", "rehearsed-" + "e" * 12, None):
                self.assertIsNone(rehearsal.settings_commit(serving(tag)))


class WayBackAnswerTests(BootCheckCase):
    """What the operator reads, before and after a deploy."""

    def test_a_proven_way_back_comes_with_the_exact_command(self):
        self.step("bootcheck")
        # Not the snapshot that was tested, although the deploy relies on it.
        self.step("freshsnapshot")
        report, before = self.step("report"), self.predeploy()
        self.assertIn("The newest snapshot, vs_fresh1, is ", before)
        self.assertIn(f"--image {NEW_TAG} {CONFIG} --only-machines serving01", before)
        self.deploy()
        after = self.predeploy()
        self.assertIn("Post-deploy check passed", after)
        self.assertNotIn("LATER", after)
        for output, gap in (report, " "), (before, " "), (after, "\n  "):
            answer = self.answer_in(output)
            self.assertIn(
                "Going back to release v37 is PROVEN on snapshot vs_rehearsal (rehearsal test): ",
                answer,
            )
            end = f"this checkout at {HEAD[:12]}:{gap}{GO_BACK}"
            self.assertTrue(answer.endswith(end), answer)
        # Printed, never run. Host.fly also refuses every other `fly deploy`.
        deploys = [c for c in self.host.commands if c[:2] == ["fly", "deploy"]]
        self.assertEqual(deploys, [["fly", "deploy", "--help"]])

    def test_before_a_deploy_only_the_deploy_command_has_a_line_to_itself(self):
        def alone(output):
            return re.findall(r"^ *(fly deploy .*)$", output, re.M)

        # From the next release on, both images carry a rehearsed-<commit> tag.
        tag = "registry.fly.io/ironroad:rehearsed-8382c51f9f35"
        self.host.registry[tag] = OLD_DIGEST
        rehearsal.State("test").update(image_ref={"tag": tag.split(":")[1]})
        for output in (self.step("bootcheck"), self.step("report")):
            self.assertEqual(alone(output), [])
            self.assertIn(f"fly deploy -a ironroad --image {tag} ", self.answer_in(output))
        undo, deploy = self.predeploy().split("\nTO DEPLOY NOW\n")
        self.assertEqual(alone(undo), [])
        self.assertIn(tag, undo.split("\nLATER, ONLY TO UNDO THE DEPLOY\n")[1])
        [command] = alone(deploy)
        self.assertIn(f"--image {NEW_TAG} ", command)
        # With a deploy to undo, it is the way back that is there to paste.
        self.deploy()
        for output in (self.predeploy(), self.step("report")):
            [command] = alone(output)
            self.assertIn(f"--image {tag} ", command)

    def test_the_command_follows_what_predeploy_last_found_about_flyctl(self):
        self.step("bootcheck")
        for finding in (False, True, None, False):
            with self.subTest(finding=finding):
                self.host.knows_only_machines = finding
                undo, deploy = self.predeploy().split("Pre-deploy check passed")
                for command in (undo, deploy):
                    self.assertEqual("--only-machines serving01" in command, finding is not False)
        # Nothing is asked of flyctl after the deploy, so the last answer stands.
        self.deploy()
        for output in (self.predeploy(), self.step("report")):
            self.assertIn(f"--image {OLD_TAG} {CONFIG} --ha=false", self.answer_in(output))

    def test_a_server_that_does_not_start_leaves_only_the_snapshot(self):
        self.host.servers[OLD_DIGEST] = server_that_exits
        self.step("bootcheck")
        for output in (self.step("report"), self.predeploy()):
            answer = self.answer_in(output)
            self.assertIn("Going back to release v37 does NOT WORK on snapshot vs_rehearsal", answer)
            self.assertIn("does not start on the upgraded copy (exit code 78)", answer)
            self.assertIn("Prefer a forward fix. The only way back is snapshot vs_rehearsal", answer)
            self.assertIn("everything recorded after it would be lost", answer)
            self.assertIn("tools/scripts/snapshot_rehearsal.py bootcheck --label test", answer)
            self.assertNotIn("fly deploy", answer)
        self.assertIn("Pre-deploy check passed", output)

    def test_a_server_that_starts_but_harms_the_copy_is_not_called_a_way_back(self):
        self.host.servers[OLD_DIGEST] = server_that_changes_a_protected_table
        self.step("bootcheck")
        output = self.step("report")
        answer = self.answer_in(output)
        self.assertIn("does NOT WORK on snapshot vs_rehearsal", answer)
        self.assertNotIn("does not start", answer)
        self.assertIn("protected_tables_unchanged", answer)
        self.assertIn("Ready to deploy: yes", output)

    def test_an_untested_way_back_is_said_and_does_not_stop_a_deploy(self):
        self.answers = ["yes", "no"]
        self.step("bootcheck")
        for output in (self.step("report"), self.predeploy()):
            answer = self.answer_in(output)
            self.assertIn("Going back to release v37 was NOT TESTED", answer)
            self.assertIn("vs_rehearsal", answer)
            self.assertIn("everything recorded after it would be lost", answer)
            self.assertIn("tools/scripts/snapshot_rehearsal.py bootcheck --label test", answer)
            self.assertNotIn("fly deploy", answer)
        self.assertIn("Pre-deploy check passed", output)

    def assert_names_the_snapshot_from_before_the_deploy(self, words):
        self.step("freshsnapshot")
        # The newest, until `predeploy` has looked.
        self.assertIn(f"{words} snapshot vs_fresh1", self.answer_in(self.step("report")))
        self.predeploy()
        # The deploy had to wait, so another was taken first.
        self.step("freshsnapshot")
        self.predeploy()
        self.deploy()
        # Section 7 asks for one more before any recovery. It holds the
        # database as the new server left it.
        taken = self.step("freshsnapshot")
        self.assertEqual(self.saved("predeploy_snapshot_id"), "vs_fresh3")
        for output in (self.step("report"), self.predeploy()):
            self.assertIn(f"{words} snapshot vs_fresh2", self.answer_in(output))
        self.assertNotIn("rollback point for this deploy", taken)

    def test_a_snapshot_taken_after_the_deploy_is_never_the_only_way_back(self):
        self.host.servers[OLD_DIGEST] = server_that_exits
        self.step("bootcheck")
        self.assert_names_the_snapshot_from_before_the_deploy("The only way back is")

    def test_a_snapshot_taken_after_the_deploy_is_never_the_one_to_count_on(self):
        self.answers = ["yes", "no"]
        self.step("bootcheck")
        self.assert_names_the_snapshot_from_before_the_deploy("count only on")

    def test_a_check_that_was_not_passed_still_saw_the_snapshot(self):
        # Deployed all the same: what it saw was there before the deploy.
        self.host.servers[OLD_DIGEST] = server_that_exits
        self.step("bootcheck")
        self.step("freshsnapshot")
        with patch.object(rehearsal, "SNAPSHOT_MAX_AGE", datetime.timedelta(-1)):
            with self.assertRaisesRegex(rehearsal.RehearsalError, "over the 30-minute limit"):
                self.predeploy()
        self.deploy()
        self.step("freshsnapshot")
        self.assertIn("The only way back is snapshot vs_fresh1", self.step("report"))

    def test_an_untested_way_back_can_still_be_tested_after_the_deploy(self):
        self.answers = ["yes", "no"]
        self.step("bootcheck")
        self.deploy()
        output = self.step("bootcheck")
        # By then production runs the new server, so this one is only "release v37".
        self.assertNotIn("production runs", output)
        self.assertIn("release v37 is PROVEN", self.answer_in(self.predeploy()))

    def test_an_answer_from_an_earlier_attempt_does_not_count(self):
        self.step("bootcheck")
        rehearsal.State("test").update(rehearsal_passed_attempt=2)
        self.assertIn("release v37 was NOT TESTED", self.answer_in(self.step("report")))

    def test_a_receipt_with_nothing_in_it_can_still_be_reported(self):
        with redirect_stdout(io.StringIO()) as output:
            rehearsal.report(rehearsal.State("empty"), self.options)
        answer = self.answer_in(output.getvalue())
        self.assertIn("was NOT TESTED", answer)
        self.assertIn("To test it, start Docker and run", answer)
        self.assertNotIn("None", output.getvalue())


class AfterTheDeployTests(BootCheckCase):
    """The app is uploaded as soon as this check passes. So it asks first what
    section 5 of the runbook asks without a key."""

    def setUp(self):
        super().setUp()
        self.step("bootcheck")

    def assert_not_called_live(self, *words):
        with self.assertRaises(rehearsal.RehearsalError) as stop:
            self.predeploy()
        for word in words:
            self.assertIn(word, str(stop.exception))
        self.assertIsNone(self.saved("post_deploy_verified_at"))

    def test_the_live_server_is_asked_what_the_runbook_asks(self):
        self.step("freshsnapshot")
        self.predeploy()
        self.assertEqual(self.host.asked, [])
        self.deploy()
        output = self.predeploy()
        section = RunbookTests.runbook.split("### Public and negative checks")[1].split("\n### ")[0]
        reads = re.findall(r"https://ironroad\.fly\.dev(/[^\s']+)", section)
        self.assertGreaterEqual(len(reads), 5)
        self.assertEqual(self.host.asked, reads)
        self.assertIn(f"has all {len(self.host.settings)} settings of fly.toml", output)
        self.assertIn("Post-deploy check passed", output)
        self.assertTrue(self.saved("post_deploy_verified_at"))

    def test_a_server_that_answers_anyone_is_not_called_live(self):
        self.deploy()
        self.host.answers["/skills"] = 200
        self.assert_not_called_live("/skills answers 200 without a key, not 401")

    def test_a_server_nobody_can_reach_is_not_called_live(self):
        self.deploy()
        self.host.answers["/health"] = None
        self.assert_not_called_live("/health answers nothing without a key, not 200")

    def test_a_server_with_other_settings_is_not_called_live(self):
        # `fly deploy` takes them from the fly.toml that it is given.
        self.deploy()
        self.host.settings.update(IRONROAD_SCORING_VERSION="7")
        del self.host.settings["DIARIES_ENABLED"]
        self.assert_not_called_live("DIARIES_ENABLED", "IRONROAD_SCORING_VERSION")

    def test_a_setting_nobody_rehearsed_is_not_called_live(self):
        # A newer folder's fly.toml usually differs by a line more. Fly adds some of its own.
        self.deploy()
        self.host.settings.update(FLY_PROCESS_GROUP="app", FLY_LATER="1", PRIMARY_REGION="lhr", IRONROAD_NEW_SWITCH="true")
        with self.assertRaises(rehearsal.RehearsalError) as stop:
            self.predeploy()
        self.assertIn(": IRONROAD_NEW_SWITCH.", str(stop.exception))
        self.assertIsNone(self.saved("post_deploy_verified_at"))

    def test_a_folder_that_has_moved_on_is_not_deployed_from(self):
        self.step("freshsnapshot")
        self.host.rehearsed = self.host.rehearsed.replace("[env]", '[env]\n  IRONROAD_OLD_SWITCH = "true"')
        with self.assertRaises(rehearsal.RehearsalError) as stop:
            self.predeploy()
        self.assertIn(f"commit {HEAD[:12]}", str(stop.exception))
        self.assertIn("fly.toml", str(stop.exception))

    def test_a_folder_that_moves_on_later_says_nothing_about_the_live_server(self):
        self.host.rehearsed = self.host.rehearsed.replace("[env]", '[env]\n  IRONROAD_OLD_SWITCH = "true"')
        self.host.settings["IRONROAD_OLD_SWITCH"] = "true"
        self.deploy()
        self.assertIn("Post-deploy check passed", self.predeploy())

    def test_the_rehearsal_is_over_once_production_has_changed(self):
        # Another release, or this one: its snapshot and answers no longer hold.
        rehearsal.State("test").update(inventory_at="2026-12-23T22:58:36+00:00")
        self.assertIn("Checking it still holds", self.step("inventory"))
        self.deploy()
        with self.assertRaises(rehearsal.RehearsalError) as stop:
            self.step("inventory")
        self.assertIn("release v37 then, v38 now", str(stop.exception))
        self.assertIn("--label <new name>", str(stop.exception))

    def test_undoing_the_deploy_starts_with_the_waiting_app(self):
        self.step("freshsnapshot")
        self.assertNotIn("make -C tools update-after-server", self.answer_in(self.predeploy()))
        self.deploy()
        self.assertIn("First stop `make -C tools update-after-server`", self.answer_in(self.predeploy()))

    def test_the_deploy_command_says_where_to_run_it(self):
        self.step("freshsnapshot")
        self.assertIn(f"in {rehearsal.ROOT}", self.predeploy().split("TO DEPLOY NOW")[1])


class WhichRehearsalTests(BootCheckCase):
    """`report` without a --label, typed in a hurry after a bad deploy."""

    def deploy_from(self, label):
        self.host.docker_running = False
        self.main("predeploy", "--label", label)
        self.deploy()
        self.assertIn("Post-deploy check passed", self.main("predeploy", "--label", label))

    def test_it_answers_for_the_release_just_deployed(self):
        started = datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(days=3)
        rehearsal.State("test").update(inventory_at=started.isoformat())
        self.main("bootcheck", "--label", "test")
        self.deploy_from("test")
        prompted = self.prompted
        output = self.main("report")
        self.assertIn("Using --label test, the most recently used rehearsal", output)
        self.assertIn("release v37 is PROVEN", self.answer_in(output))
        # It resumes nothing, so there is nothing to ask, and nothing to deploy.
        self.assertEqual(self.prompted, prompted)
        self.assertIn("Ready to deploy: no, production has changed since the inventory", output)
        self.assertNotIn("Next:", output)
        # Every other step still leaves a rehearsal alone once it is verified.
        self.assertNotIn("--label test", self.main("status"))

    def test_it_never_answers_from_a_rehearsal_that_was_set_aside(self):
        # One try, proven, then set aside for a newer commit.
        self.main("bootcheck", "--label", "test")
        first = {k: v for k, v in rehearsal.State("test").values.items() if k != "bootcheck"}
        rehearsal.State("second").update(**{**first, "label": "second"})
        # The one that is deployed: here the old server does not start.
        self.host.servers[OLD_DIGEST] = server_that_exits
        self.main("bootcheck", "--label", "second")
        self.deploy_from("second")
        # The external drive keeps file times to the second, and the two are a day apart in life.
        earlier = (self.directory / "state.json").stat().st_mtime - 86_400
        os.utime(self.directory / "state.json", (earlier, earlier))
        answer = self.answer_in(self.main("report"))
        self.assertIn("does NOT WORK on snapshot vs_rehearsal (rehearsal second)", answer)


class DeployNobodyPlannedTests(BootCheckCase):
    """Production changed before `predeploy` ever looked, so nothing recorded
    which snapshot was the newest from before."""

    def push_that_reaches_production(self):
        rehearsal.State("test").update(
            release_image_source=None, release_image_pushed_at=None, release_image_tag_ref=None
        )
        fly = self.host.fly

        def fly_that_deploys(arguments):
            if arguments[:4] == BUILD_ONLY:
                self.deploy()
                return 0, ""
            return fly(arguments)

        self.host.fly = fly_that_deploys
        with redirect_stdout(io.StringIO()) as output, redirect_stderr(output):
            code = rehearsal.main(["bootcheck", "--label", "test"])
        self.assertNotEqual(code, 0)
        self.assertIn("A DEPLOY MAY HAVE HAPPENED", output.getvalue())
        self.assertIn("with the rehearsal snapshot", output.getvalue())
        # Section 7: take another snapshot before any recovery.
        self.main("freshsnapshot", "--label", "test")

    def test_the_rehearsal_snapshot_is_the_way_back_after_a_push_went_too_far(self):
        self.push_that_reaches_production()
        answer = self.answer_in(self.main("report", "--label", "test"))
        self.assertIn("count only on snapshot vs_rehearsal", answer)
        self.assertNotIn("vs_fresh1", answer)

    def test_it_does_not_advise_a_boot_check_that_would_refuse_to_run(self):
        self.push_that_reaches_production()
        answer = self.answer_in(self.main("report", "--label", "test"))
        self.assertNotIn("start Docker and run", answer)
        self.assertIn("can no longer test it", answer)

    def test_the_rehearsal_snapshot_is_the_way_back_after_a_deploy_by_hand(self):
        self.host.servers[OLD_DIGEST] = server_that_exits
        self.main("bootcheck", "--label", "test")
        self.deploy()
        self.host.docker_running = False
        # Its first look is already after the deploy.
        with redirect_stdout(io.StringIO()) as output, redirect_stderr(output):
            rehearsal.main(["predeploy", "--label", "test"])
        self.main("freshsnapshot", "--label", "test")
        answer = self.answer_in(self.main("report", "--label", "test"))
        self.assertIn("way back is snapshot vs_rehearsal", answer)


class AssistantTests(BootCheckCase):
    """Decision D9: an AI assistant gets no copy that holds another player's records."""

    others = "owner\tbag items: 9\ttables: 40\nrowan\tbag items: 2\ttables: 31\n"

    def by_an_assistant(self, step):
        said = io.StringIO()
        self.host.commands.clear()
        with patch.object(rehearsal, "run_by_an_assistant", return_value=True), redirect_stdout(said), redirect_stderr(said):
            code = rehearsal.main([step, "--label", "test", "--preapprove-rehearsal"])
        self.assertNotIn("rowan", said.getvalue())
        return code, said.getvalue()

    def nothing_was_made_or_read(self):
        for command in self.host.commands:
            self.assertFalse({"create", "sftp", "docker", "run", "deploy"} & set(command), command)

    def test_every_step_that_makes_or_uses_a_copy_refuses_while_a_friend_has_an_account(self):
        self.host.players = 0, self.others
        for step in rehearsal.COPY_STEPS:
            with self.subTest(step=step):
                code, said = self.by_an_assistant(step)
                self.assertEqual(code, 1)
                self.assertIn("1 person besides Ollie has an account", said)
                self.assertIn(f"snapshot_rehearsal.py {step} --label test", said)
                self.nothing_was_made_or_read()

    def test_a_whole_rehearsal_stops_before_it_takes_a_snapshot_or_builds(self):
        self.host.players = 0, self.others
        rehearsal.State("test").update(inventory_at=rehearsal.now())
        with patch.object(rehearsal, "preflight"):
            code, said = self.by_an_assistant("all")
        self.assertEqual(code, 1)
        self.assertIn("An AI assistant may not do this step", said)
        self.nothing_was_made_or_read()

    def test_it_refuses_too_when_nobody_can_say_who_has_an_account(self):
        for answer in ((1, ""), (0, ""), (255, self.others), (0, "rowan\tbag items: 2\ttables: 31\n")):
            with self.subTest(answer=answer):
                self.host.players = answer
                code, said = self.by_an_assistant("bootcheck")
                self.assertEqual(code, 1)
                self.assertIn("could not be read", said)

    def test_the_download_itself_asks_again(self):
        # Somebody can sign up while the snapshot is taken.
        rehearsal.State("test").update(download_dir=None)
        self.host.players = 0, self.others
        with patch.object(rehearsal, "run_by_an_assistant", return_value=True), redirect_stdout(io.StringIO()):
            with self.assertRaisesRegex(rehearsal.RehearsalError, "may not do this step"):
                rehearsal.fetch(rehearsal.State("test"), self.options)
        self.nothing_was_made_or_read()

    def test_with_only_the_owner_an_assistant_may_and_ollie_always_may(self):
        self.assertEqual(self.by_an_assistant("bootcheck")[0], 0)
        self.host.commands.clear()
        self.host.players = 0, self.others
        self.main("bootcheck", "--label", "test")
        self.assertFalse([c for c in self.host.commands if "ssh" in c], "nobody is asked who plays")

    def test_who_counts_as_an_assistant(self):
        asked = original_run_by_an_assistant
        with patch.dict(os.environ, clear=True), patch.object(rehearsal.sys, "stdin") as stdin:
            stdin.isatty.return_value = True
            self.assertFalse(asked())
            for name in ("CLAUDECODE", "AI_AGENT", "CODEX_SANDBOX"):
                with patch.dict(os.environ, {name: "1"}):
                    self.assertTrue(asked(), name)
            stdin.isatty.return_value = False
            self.assertTrue(asked(), "nobody at a terminal")


class RunbookTests(unittest.TestCase):
    runbook = (rehearsal.ROOT / "docs/operations/production-runbook.md").read_text()

    def test_every_deploy_command_names_an_image_and_one_machine(self):
        # A bare `fly deploy` builds a fresh image that nobody has boot-checked.
        commands = re.findall(r"^ *fly deploy (?:.*\\\n)*.*$", self.runbook, re.M)
        self.assertTrue(commands)
        for command in commands:
            self.assertRegex(command, r"--image \S+[\s\\]+--only-machines \S+")

    def test_how_going_back_went_is_asked_of_a_named_rehearsal(self):
        # Without a label the answer can be another release's.
        asked = re.findall(r"snapshot_rehearsal\.py report\b.*", self.runbook)
        self.assertGreater(len(asked), 1)
        for command in asked:
            self.assertIn("report --label <label>", command)

    def test_the_migration_list_has_one_source(self):
        self.assertNotRegex(self.runbook, r"(?m)^\s*\d+\. `v\d")
        self.assertIn("ironroad-server --print-migrations", self.runbook)


if __name__ == "__main__":
    unittest.main()
