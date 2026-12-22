"""The boot check and the way back, with stand-ins for Docker and Fly.

Only sqlite3 and the backup script really run, on a synthetic database in a
temporary folder. Nothing here reaches Docker, Fly or a registry.
"""

from contextlib import closing, contextmanager, redirect_stdout
import datetime
import hashlib
import io
import json
import os
from pathlib import Path
import re
import shutil
import sqlite3
import sys
import tempfile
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
GO_BACK = (
    f"fly deploy -a ironroad --image {OLD_TAG} --only-machines serving01 "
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
    return rehearsal.LISTENING, None


def older_server(database):
    return rehearsal.LISTENING, None


def server_that_exits(database):
    change(database, "UPDATE recovery_energy_xp_outcome SET status = 'applied'")
    return "Cannot start", 78


def server_that_never_listens(database):
    return "Still starting", None


def server_that_changes_a_protected_table(database):
    change(database, "DELETE FROM xp_award WHERE id = 1")
    return rehearsal.LISTENING, None


def server_that_loses_a_migration(database):
    change(database, "DELETE FROM grdb_migrations WHERE identifier = 'v3-new'")
    return rehearsal.LISTENING, None


def server_that_ruins_the_file(database):
    database.write_bytes(b"not a database" * 100)
    return rehearsal.LISTENING, None


def server_docker_cannot_start(database):
    return None


class Host:
    """Answers what the script asks of Docker and Fly, and keeps every command.

    Anything it does not expect, a real `fly deploy` above all, fails the test.
    """

    def __init__(self):
        self.commands = []
        self.docker_running = True
        self.architecture = "amd64"
        self.knows_only_machines = True
        self.registry = {NEW_TAG: NEW_DIGEST, OLD_TAG: OLD_DIGEST}
        self.servers = {NEW_DIGEST: release_server, OLD_DIGEST: older_server}
        self.containers = {}
        self.booted = []
        self.interrupt_on = None
        self.seconds = 0.0
        self.serving = {"digest": OLD_DIGEST, "version": 37, "tag": OLD_TAG}

    # The script's clock, so a server that never listens costs no real time.
    def monotonic(self):
        return self.seconds

    def sleep(self, seconds):
        self.seconds += max(seconds, 1)

    def run(self, arguments, *, check=True, timeout=600, **_):
        arguments = [str(argument) for argument in arguments]
        if arguments[0] == "sqlite3" or arguments[0].endswith("verify-sqlite-backup.sh"):
            return REAL_RUN(arguments, echo=False, check=check, timeout=timeout)
        self.commands.append(arguments)
        if self.interrupt_on and arguments[: len(self.interrupt_on)] == self.interrupt_on:
            self.interrupt_on = None
            raise KeyboardInterrupt
        answer = self.docker if arguments[0] == rehearsal.DOCKER else self.fly
        code, output = answer(arguments[1:])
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
            image = {
                "Architecture": self.architecture,
                "Os": "linux",
                "RepoDigests": [f"registry.fly.io/ironroad@{digest}"],
            }
            return 0, json.dumps([image])
        if verb == "run" and "-d" in arguments:
            return self.start(arguments)
        if verb == "run":
            return 0, "\n".join(MIGRATIONS) + "\n"
        container = self.containers.get(last)
        if container is None:
            return 1, ""
        if verb == "logs":
            return 0, container["log"]
        if verb == "stop":
            if container["running"]:
                listened = rehearsal.LISTENING in container["log"]
                container.update(running=False, exit_code=0 if listened else 137)
                container["log"] += rehearsal.CLEAN_SHUTDOWN if listened else ""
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
            "log": log,
            "running": exit_code is None,
            "exit_code": exit_code,
        }
        return 0, name

    def fly(self, arguments):
        if arguments == ["auth", "docker"]:
            return 0, ""
        if arguments == ["deploy", "--help"]:
            return 0, "--only-machines" if self.knows_only_machines else "--image"
        if arguments[:2] == ["machine", "list"]:
            return 0, json.dumps(
                [
                    {
                        "id": "serving01",
                        "state": "started",
                        "image_ref": {"digest": self.serving["digest"]},
                        "config": {"mounts": [{"volume": "vol_canonical"}]},
                        "checks": [{"name": "health", "status": "passing"}],
                    },
                    {
                        "id": "rehearsal01",
                        "state": "stopped",
                        "image_ref": {"digest": OLD_DIGEST},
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
        self.prompted = 0
        for name, stand_in in {
            "run": self.host.run,
            "answer": self.answer,
            "rehearsal_base": lambda: self.root,
            "check_git_tree": lambda: (HEAD, HEAD, MIGRATIONS),
            "time": self.host,
        }.items():
            patcher = patch.object(rehearsal, name, stand_in)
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

    def saved(self, key="bootcheck"):
        return rehearsal.State("test")[key]

    def way_back(self):
        return self.saved()["previous_image"]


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
                ["docker", "stop", "--time", "120", name],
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

    def test_a_failed_release_boot_stops_there(self):
        self.host.servers[NEW_DIGEST] = server_that_changes_a_protected_table
        with self.assertRaises(rehearsal.RehearsalError) as stop:
            self.step("bootcheck")
        self.assertIn("Boot 1 of the release image failed a check", str(stop.exception))
        self.assertIn("'xp_award': ['2', '1']", str(stop.exception))
        self.assertEqual(self.saved()["status"], "failed")
        self.assertNotIn("previous_image", self.saved())
        self.assertEqual(len(self.host.started()), 1)


class PreviousImageTests(BootCheckCase):
    def test_todays_server_starts_third_on_the_upgraded_copy_and_never_on_the_download(self):
        before = hashlib.sha256(self.download.read_bytes()).hexdigest()
        output = self.step("bootcheck")
        self.assertEqual(
            self.host.booted,
            [(digest, str(self.copy)) for digest in (NEW_DIGEST, NEW_DIGEST, OLD_DIGEST)],
        )
        self.assertEqual(hashlib.sha256(self.download.read_bytes()).hexdigest(), before)
        # Isolated, mounted and configured as the release image was.
        _, second, third = self.host.started()
        name = "ironroad-bootcheck-test-1-previous1"
        expected = [
            {"ironroad-bootcheck-test-1-boot2": name, NEW_IMAGE: OLD_IMAGE}.get(part, part)
            for part in second
        ]
        self.assertEqual(third, expected)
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
        with redirect_stdout(io.StringIO()):
            self.assertEqual(rehearsal.main(["bootcheck", "--label", "test"]), 0)
        self.assertEqual(self.saved()["status"], "passed")
        answer = self.way_back()
        self.assertEqual(answer["status"], "failed")
        failed = {name for name, ok in answer.get("checks", {}).items() if not ok}
        self.assertEqual(failed, set(broken))
        # Still what the release image left, whatever this server did to it.
        self.assertEqual(self.saved()["pending_outcome_count_after_boot"], 1)
        # The same image on the same copy would only say the same again.
        self.host.commands.clear()
        self.assertIn("does NOT WORK", self.step("bootcheck"))
        self.assertEqual(self.host.commands, [])

    def test_a_server_that_exits_is_recorded_as_failed(self):
        self.assert_recorded_as_failed(
            server_that_exits, "listened", "exit_code_0", "shut_down_cleanly"
        )

    def test_a_server_that_never_listens_is_recorded_as_failed(self):
        self.assert_recorded_as_failed(
            server_that_never_listens, "listened", "exit_code_0", "shut_down_cleanly"
        )

    def test_a_server_that_changes_a_protected_table_is_recorded_as_failed(self):
        self.assert_recorded_as_failed(
            server_that_changes_a_protected_table, "protected_tables_unchanged"
        )

    def test_a_server_that_loses_a_migration_is_recorded_as_failed(self):
        self.assert_recorded_as_failed(server_that_loses_a_migration, "ledger_matches_rehearsal")

    def test_a_server_that_leaves_an_unreadable_file_is_recorded_as_failed(self):
        self.assert_recorded_as_failed(server_that_ruins_the_file)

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
        # Host.start refuses a second server on a copy that is still open.
        self.step("bootcheck")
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

    def test_a_skipped_boot_check_does_not_start_it(self):
        self.options.skip_bootcheck = True
        self.step("bootcheck")
        self.assertEqual(self.host.commands, [])


class WayBackAnswerTests(BootCheckCase):
    """What the operator reads, before and after a deploy."""

    def predeploy(self):
        self.host.docker_running = False
        return self.step("predeploy")

    def answer_in(self, output):
        """The one paragraph about going back. What to do next always follows
        it, so the last command on the screen is never the one to go back."""
        self.assertEqual(output.count("Going back to "), 1)
        answer, _, rest = output[output.index("Going back to ") :].partition(
            "\nReady to deploy" if "\nReady to deploy" in output else "\n\n"
        )
        self.assertTrue(rest)
        return answer

    def test_a_proven_way_back_comes_with_the_exact_command(self):
        self.step("bootcheck")
        report, before = self.step("report"), self.predeploy()
        self.assertIn(f"--image {NEW_TAG} --only-machines serving01", before)
        self.host.serving = {"digest": NEW_DIGEST, "version": 38, "tag": NEW_TAG}
        after = self.predeploy()
        self.assertIn("Post-deploy check passed", after)
        for output in (report, before, after):
            answer = self.answer_in(output)
            self.assertIn("Going back to release v37 is PROVEN on this snapshot", answer)
            self.assertTrue(answer.endswith(f"this checkout at {HEAD[:12]}:\n  {GO_BACK}"), answer)
        # Printed, never run. Host.fly also refuses every other `fly deploy`.
        deploys = [c for c in self.host.commands if c[:2] == ["fly", "deploy"]]
        self.assertEqual(deploys, [["fly", "deploy", "--help"]])

    def test_the_command_leaves_out_a_flag_this_flyctl_does_not_know(self):
        self.step("bootcheck")
        self.host.knows_only_machines = False
        for output in (self.predeploy(), self.step("report")):
            self.assertIn(f"--image {OLD_TAG} --ha=false", self.answer_in(output))

    def test_a_server_that_does_not_start_leaves_only_the_snapshot(self):
        self.host.servers[OLD_DIGEST] = server_that_exits
        self.step("bootcheck")
        for output in (self.step("report"), self.predeploy()):
            answer = self.answer_in(output)
            self.assertIn("Going back to release v37 does NOT WORK on this snapshot", answer)
            self.assertIn("does not start on the upgraded copy (exit code 78)", answer)
            self.assertIn("vs_rehearsal", answer)
            self.assertIn("everything recorded after it would be lost", answer)
            self.assertNotIn("fly deploy", answer)
        self.assertIn("Pre-deploy check passed", output)

    def test_a_server_that_starts_but_harms_the_copy_is_not_called_a_way_back(self):
        self.host.servers[OLD_DIGEST] = server_that_changes_a_protected_table
        self.step("bootcheck")
        output = self.step("report")
        answer = self.answer_in(output)
        self.assertIn("does NOT WORK on this snapshot", answer)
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
            self.assertIn("scripts/snapshot_rehearsal.py bootcheck --label test", answer)
            self.assertNotIn("fly deploy", answer)
        self.assertIn("Pre-deploy check passed", output)

    def test_an_untested_way_back_can_still_be_tested_after_the_deploy(self):
        self.answers = ["yes", "no"]
        self.step("bootcheck")
        self.host.serving = {"digest": NEW_DIGEST, "version": 38, "tag": NEW_TAG}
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
        self.assertIn("was NOT TESTED", self.answer_in(output.getvalue()))
        self.assertNotIn("None", output.getvalue())


class RunbookTests(unittest.TestCase):
    runbook = (rehearsal.ROOT / "docs/operations/production-runbook.md").read_text()

    def test_every_deploy_command_names_an_image_and_one_machine(self):
        # A bare `fly deploy` builds a fresh image that nobody has boot-checked.
        commands = re.findall(r"^ *fly deploy (?:.*\\\n)*.*$", self.runbook, re.M)
        self.assertTrue(commands)
        for command in commands:
            self.assertRegex(command, r"--image \S+[\s\\]+--only-machines \S+")

    def test_the_migration_list_has_one_source(self):
        self.assertNotRegex(self.runbook, r"(?m)^\s*\d+\. `v\d")
        self.assertIn("ironroad-server --print-migrations", self.runbook)


if __name__ == "__main__":
    unittest.main()
