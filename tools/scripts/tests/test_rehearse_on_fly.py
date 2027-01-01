"""The Mac's side of the rehearsal on Fly, against a stand-in for Fly.

The stand-in keeps Machines, volumes and releases, and what it runs "in the room"
is the real `inside.py` on a made-up database. Nothing here reaches Fly.
"""

import base64
from contextlib import redirect_stderr, redirect_stdout
import io
import json
from pathlib import Path
import shlex
import shutil
import subprocess
import sys
import tempfile
import tomllib
import unittest
from unittest.mock import patch

TESTS = Path(__file__).resolve().parent
sys.path[:0] = [str(TESTS), str(TESTS.parent)]
import snapshot_rehearsal
import test_rehearsal_room as rooms
import rehearse_on_fly as on_fly

old = on_fly.old
HEAD = "c" * 40
LIVE = "0" * 12
ROOM = "sha256:" + "d" * 64
TAG = "registry.fly.io/ironroad:"


class Fly:
    """What Fly, git and the live server answer. A command it does not know fails the test."""

    def __init__(self, case):
        self.case, self.commands = case, []
        self.head = HEAD
        self.version, self.serving, self.release_ref = 57, rooms.TODAY, TAG + "deployment-old"
        self.volumes = [{"id": "vol_live", "name": "ironroad_data", "attached_machine_id": "serving1", "snapshot_retention": 14}]
        self.machines, self.snapshots = [], []
        self.settings = {key: str(value) for key, value in tomllib.loads((old.ROOT / old.FLY_TOML).read_text())["env"].items()}
        self.todays_toml, self.server_changed = None, False
        self.while_building = lambda label: None
        self.says = None  # instead of what the room says
        self.deaf = 0
        self.in_docker = None  # an image that this Mac's Docker still holds; None when Docker is off
        self.lost = set()  # commands that work and yet end with an error

    def run(self, arguments, *, check=True, log=None, **_):
        arguments = [str(argument) for argument in arguments]
        self.commands.append(arguments)
        if arguments[0] == "sqlite3":
            code, said = 0, "3.54"
        elif arguments[0] == "git":
            code, said = self.git(arguments[3:])
        elif arguments[0] == old.DOCKER:
            code = int(self.in_docker is None or arguments[1] == "image" and arguments[3] != self.in_docker)
            said = ""
        elif arguments[0] == "curl":
            path = arguments[-1].removeprefix("https://ironroad.fly.dev")
            code, said = 0, "200" if path == "/health" else "401"
        else:
            assert arguments[0] == old.FLY, arguments
            code, said = self.fly(arguments[1:])
        if log is not None:
            log.write(said)
        result = old.Result(code, said, "")
        if check and code:
            raise old.CommandFailed(arguments, result)
        return result

    def git(self, words):
        if words[0] == "rev-parse":
            return 0, self.head
        if words[0] == "show":
            commit, path = words[1].split(":")
            text = (old.ROOT / path).read_text()
            # The live server's own commit, when a test gives it other settings.
            return 0, self.todays_toml if commit == LIVE and path == old.FLY_TOML and self.todays_toml else text
        if words[0] == "cat-file":
            return 0, ""
        if words[0] == "diff":
            return int(self.server_changed), ""
        assert words[0] in ("status", "fetch", "merge-base"), words
        return 0, ""

    def fly(self, words):
        def option(name):
            return words[words.index(name) + 1]

        if words[:2] == ["machine", "list"]:
            live = {
                "id": "serving1",
                "state": "started",
                "image_ref": {"digest": self.serving, "tag": self.release_ref.removeprefix(TAG)},
                "config": {"mounts": [{"volume": "vol_live"}], "env": self.settings, "guest": {"cpus": 1, "memory_mb": 512}},
                "checks": [{"name": "health", "status": "passing"}],
            }
            return 0, json.dumps([live, *self.machines])
        if words[:2] == ["volumes", "list"]:
            return 0, json.dumps(self.volumes)
        if words[0] == "releases":
            return 0, json.dumps([{"Version": self.version, "Status": "complete", "ImageRef": self.release_ref}])
        if words[:3] == ["volumes", "snapshots", "list"]:
            return 0, json.dumps(self.snapshots)
        if words[:3] == ["volumes", "snapshots", "create"]:
            self.snapshots.append({"id": f"vs_{len(self.snapshots)}", "created_at": old.now(), "status": "created", "size": 5})
            return 0, ""
        if words[:2] == ["volumes", "create"]:
            self.volumes.append({"id": "vol_copy", "name": words[2], "snapshot_id": option("--snapshot-id"), "created_at": old.now()})
            return ("volume" in self.lost), ""
        if words == ["deploy", "--help"]:
            return 0, "--only-machines"
        if words[0] == "deploy" and "--build-only" in words:
            assert option("--config") == old.FLY_TOML, words
            label = option("--image-label")
            self.while_building(label)
            digest = rooms.RELEASE
            if label.startswith("room-"):
                digest = ROOM
                built = dict(words[at + 1].split("=", 1) for at, word in enumerate(words) if word == "--build-arg")
                made = {"commit": built["COMMIT"], "release": built["RELEASE"].split("@")[1], "today": built["TODAY"].split("@")[1]}
                if built.get("SETTINGS_COMMIT"):
                    made["settings"] = built["SETTINGS_COMMIT"]
                self.case.room.made_from.write_text(json.dumps(made))
                self.case.room.todays_settings.write_bytes(base64.b64decode(built.get("SETTINGS", "")))
            return 0, f"#9 exporting layers\n#9 pushing manifest for {TAG}{label}@{digest} 0.9s done\n"
        if words[:2] == ["machine", "run"]:
            assert words[2].startswith(TAG + "room-") and words[3:5] == ["sleep", "infinity"], words
            self.machines.append({
                "id": "room1",
                "state": "started",
                "image_ref": {"digest": ROOM},
                "config": {"mounts": [{"volume": option("--volume").removesuffix(":/data")}], "init": {"cmd": ["sleep", "infinity"]}},
            })
            return ("machine" in self.lost), ""
        if words[:2] == ["machine", "stop"]:
            assert words[2] == "room1"
            self.machines[0]["state"] = "stopped"
            return 0, ""
        if words[:2] == ["ssh", "console"]:
            assert option("--machine") == "room1" and self.machines[0]["state"] == "started"
            asked = shlex.split(option("-C"))
            assert asked[:2] == ["python3", on_fly.INSIDE], asked
            if self.deaf:
                self.deaf -= 1
                return 255, "Error: tunnel unavailable"
            if self.says is not None:
                return 0, self.says
            said = subprocess.run([*self.case.room.itself, *asked[2:]], capture_output=True, text=True, timeout=60)
            return said.returncode, said.stdout
        raise AssertionError(f"unexpected: {words}")

    def ran(self, *words):
        return [command for command in self.commands if command[1 : 1 + len(words)] == list(words)]


class OnFly(rooms.RoomCase):
    def setUp(self):
        super().setUp()
        self.make_program()
        self.fly = Fly(self)
        self.base = self.folder / "receipts"
        for name, part in {"run": self.fly.run, "rehearsal_base": lambda: self.base, "POLL_SECONDS": 0.05}.items():
            self.enterContext(patch.object(old, name, part))
        self.said = ""

    def do(self, *words, label="t1"):
        """One command as it is typed, and what it printed."""
        said = io.StringIO()
        with redirect_stdout(said), redirect_stderr(said):
            code = old.main([*words, "--label", label])
        self.said = said.getvalue()
        self.nothing_private()
        return code

    def nothing_private(self):
        """Neither what is printed nor what is kept may hold anybody's data."""
        kept = [path for path in self.base.rglob("*") if path.is_file()]
        # A release's folder is named after the second it began, and 14:24:25 has 4242 in it (1 January 2027).
        folders = [str(folder) for folder in (self.base.resolve(), self.base, Path(__file__).resolve().parents[3], Path(tempfile.gettempdir()))]

        def without_folders(words: bytes) -> bytes:
            for folder in folders:
                words = words.replace(folder.encode(), b"")
            return words

        for private in rooms.PRIVATE:
            self.assertNotIn(private.encode(), without_folders(self.said.encode()))
            for path in kept:
                self.assertNotIn(private.encode(), without_folders(path.read_bytes()), path)
        for path in kept:
            self.assertFalse(path.read_bytes().startswith(b"SQLite format 3"), path)
        for command in self.fly.commands:
            self.assertNotIn("sftp", command)
            self.assertNotIn("destroy", command)

    def rehearsed(self, *words):
        return self.do("all", "--preapprove-rehearsal", *words)

    def receipt(self):
        return json.loads((self.base / "t1/state.json").read_text())


class AWholeRelease(OnFly):
    def test_from_the_inventory_to_the_check_after_the_deploy(self):
        self.assertEqual(self.rehearsed("--compare-routines"), 0, self.said)
        self.assertIn("The data never left Fly.", self.said)
        self.assertIn("Going back to release v57 is PROVEN", self.said)
        self.assertIn("1 routines and 1 saved plans compared", self.said)
        self.assertIn("Ready to deploy: yes", self.said)
        # What is left there, until when, and who may take it away.
        self.assertIn("fly volumes destroy vol_copy -a ironroad", self.said)
        self.assertIn("fly machine destroy room1 -a ironroad", self.said)
        self.assertEqual(self.fly.machines[0]["state"], "stopped")

        (volume,), (machine,) = self.fly.ran("volumes", "create"), self.fly.ran("machine", "run")
        self.assertIn("--scheduled-snapshots=false", volume)
        for option in ("--skip-dns-registration", "--detach", "vol_copy:/data"):
            self.assertIn(option, machine)
        for name, value in {"--restart": "no", "--rootfs-persist": "never", "--vm-memory": "768"}.items():
            self.assertEqual(machine[machine.index(name) + 1], value)

        # All of it again makes nothing twice, and asks the room nothing.
        before = len(self.fly.ran("ssh", "console"))
        self.assertEqual(self.do("all"), 0, self.said)
        self.assertEqual([len(self.fly.ran(*words)) for words in
                          (("volumes", "create"), ("machine", "run"), ("deploy", "--config"), ("ssh", "console"))], [1, 1, 2, before])
        self.assertEqual(self.do("status"), 0)
        self.assertRegex(self.said, r"bootcheck +passed")

        # The old checks around the deploy read this receipt as their own.
        self.assertEqual(self.do("freshsnapshot", "--preapprove-rehearsal"), 0, self.said)
        self.assertEqual(self.do("predeploy"), 0, self.said)
        self.fly.in_docker = f"{TAG}rehearsed-cccccccccccc"  # the ordinary rehearsal's, of the same commit
        self.assertEqual(self.do("predeploy"), 1)
        self.assertIn("quit Docker before deploying", self.said)
        self.fly.in_docker = None
        self.assertEqual(self.do("predeploy"), 0, self.said)
        self.assertIn(f"fly deploy -a ironroad --image {TAG}rehearsed-cccccccccccc --config game/deploy/fly.toml --only-machines serving1", self.said)
        self.fly.version, self.fly.serving, self.fly.release_ref = 58, rooms.RELEASE, TAG + "rehearsed-cccccccccccc"
        self.assertEqual(self.do("predeploy"), 0, self.said)
        self.assertIn("Post-deploy check passed", self.said)
        self.assertIn(f"--image {TAG}deployment-old", self.said)

    def test_a_release_that_only_changes_settings_goes_back_with_todays(self):
        """The same server with something switched on: once built as the image that
        runs already, and once as another, because a test had changed."""
        now = (old.ROOT / old.FLY_TOML).read_text()
        self.fly.todays_toml = now.replace('IRONROAD_BONUS_WEEKENDS = "true"', 'IRONROAD_BONUS_WEEKENDS = "false"')
        self.assertNotEqual(self.fly.todays_toml, now)
        self.fly.settings["IRONROAD_BONUS_WEEKENDS"] = "false"
        self.fly.release_ref = TAG + "rehearsed-" + LIVE
        for number, serving in enumerate((rooms.RELEASE, rooms.TODAY)):
            with self.subTest(serving=serving):
                label = f"set{number}"
                shutil.rmtree(self.room.work, ignore_errors=True)
                self.fly.machines, self.fly.volumes[1:], self.fly.serving = [], [], serving
                self.assertEqual(self.do("all", "--preapprove-rehearsal", label=label), 0, self.said)
                self.assertIn("is PROVEN", self.said)
                self.assertIn(f"its own settings, those of commit {LIVE}", self.said)
                saw = json.loads((self.folder / "today/saw.json").read_text())
                self.assertEqual(saw["IRONROAD_BONUS_WEEKENDS"], "false")
                previous = json.loads((self.base / label / "state.json").read_text())["bootcheck"]["previous_image"]
                self.assertIn(f"--config {shlex.quote(previous['settings_file'])}", self.said)
                self.assertEqual(Path(previous["settings_file"]).read_text(), self.fly.todays_toml)

    def test_a_release_that_changes_the_server_too_goes_back_with_its_settings(self):
        self.fly.todays_toml = (old.ROOT / old.FLY_TOML).read_text().replace('IRONROAD_BONUS_WEEKENDS = "true"', 'IRONROAD_BONUS_WEEKENDS = "false"')
        self.fly.settings["IRONROAD_BONUS_WEEKENDS"], self.fly.server_changed = "false", True
        self.fly.release_ref = TAG + "rehearsed-" + LIVE
        self.assertEqual(self.rehearsed(), 0, self.said)
        self.assertIn("this release's settings", self.said)
        self.assertEqual(json.loads((self.folder / "today/saw.json").read_text())["IRONROAD_BONUS_WEEKENDS"], "true")

    def test_it_asks_before_everything_it_makes(self):
        for asked, answers in enumerate((["no"], ["yes", "no"], ["yes", "yes", "no"], ["yes"] * 3 + ["no"], ["yes"] * 4 + ["no"])):
            with patch.object(old, "answer", side_effect=answers):
                self.assertEqual(self.do("all", label=f"ask{asked}"), 1)
            self.fly.volumes[1:] = []
        self.assertEqual(self.fly.machines, [], "the fifth question is the Machine")

    def test_what_fly_made_though_it_said_no_is_found_and_used(self):
        self.fly.lost, self.fly.deaf = {"volume", "machine"}, 3
        self.assertEqual(self.rehearsed(), 0, self.said)
        self.assertEqual((len(self.fly.ran("volumes", "create")), len(self.fly.ran("machine", "run"))), (1, 1))


class WhenItFails(OnFly):
    def test_a_release_that_loses_a_workout_is_stopped_with_counts_alone(self):
        self.does("release", migrations=rooms.MIGRATIONS, sql=["DELETE FROM workout_log WHERE user_id = 'rowan';"])
        self.assertEqual(self.rehearsed(), 1)
        self.assertRegex(self.said, r"boot 1: protected_tables_unchanged +FAIL")
        self.assertIn("workout_log: 2 rows before, 1 after; 1 gone; of 1 players, Ollie not among them", self.said)
        self.assertIn("for Ollie's eyes alone", self.said)
        self.assertEqual(self.fly.machines[0]["state"], "started", "the logs are still there")
        self.assertEqual(self.do("stop", "--preapprove-rehearsal"), 0, self.said)
        self.assertEqual(self.do("predeploy"), 1)
        self.assertIn("there is no passed boot check", self.said)
        self.assertEqual(self.do("report"), 0)
        self.assertIn("Going back to release v57 was NOT TESTED", self.said)
        self.assertIn("Ready to deploy: no", self.said)
        # The mend is another commit, and that Machine holds the room of this one.
        self.fly.head = "e" * 40
        self.assertEqual(self.do("bootcheck", "--preapprove-rehearsal"), 1)
        self.assertIn("start a new one with --label <new name>", self.said)
        self.assertEqual(len(self.fly.ran("deploy", "--config")), 2)

    def test_a_way_back_that_does_not_work_is_said_and_stops_nothing(self):
        self.does("today", migrations=rooms.MIGRATIONS[:-1], exits=78)
        self.assertEqual(self.rehearsed(), 0, self.said)
        self.assertIn("Going back to release v57 does NOT WORK", self.said)
        self.assertIn("fails listened, exit_code_0, shut_down_cleanly", self.said)

    def test_whatever_the_room_says_that_it_may_not_is_neither_shown_nor_kept(self):
        good = {"run": 1, "commit": HEAD, "status": "running", "stage": "copy"}
        for said in (json.dumps(good | {"rows": {"Rowan Ash": 81}}), json.dumps(good | {"fault": "Heavy Tuesday"}),
                     json.dumps(good | {"note": "Heavy Tuesday"}), json.dumps(good) + " " * on_fly.facts.LARGEST_ANSWER):
            with self.subTest(said=said[:90].strip()):
                self.fly.says = said
                self.assertEqual(self.rehearsed(), 1)
                self.assertIn("not shown and not kept", self.said)
        # What is no answer at all, like an error with a line of the log in it.
        self.fly.says = "Traceback: could not read Heavy Tuesday of rowan"
        self.assertEqual(self.rehearsed(), 1)
        self.assertIn("The room does not answer", self.said)

    def test_a_room_made_of_other_images_and_one_that_broke_off_prove_nothing(self):
        good = {"run": 1, "commit": HEAD, "release": rooms.RELEASE, "today": rooms.RELEASE, "status": "passed", "stage": "boot 2"}
        for answer, why in ((good, "other images"), (good | {"commit": "e" * 40}, "other images"),
                            (good | {"status": "broken", "fault": "OSError"}, "broke off (OSError)"), ({"status": "broken", "fault": "KeyError"}, "broke off")):
            with self.subTest(why=why):
                self.fly.says = json.dumps(answer)
                self.assertEqual(self.rehearsed(), 1)
                self.assertIn(why, self.said)
                self.assertNotEqual(self.receipt()["bootcheck"]["status"], "passed")

    def test_a_deploy_while_the_room_is_built_stops_everything(self):
        def deploy(label):
            if label.startswith("room-"):
                self.fly.version = 58

        self.fly.while_building = deploy
        self.assertEqual(self.rehearsed(), 1)
        self.assertIn("A DEPLOY MAY HAVE HAPPENED", self.said)
        self.assertEqual(self.fly.ran("machine", "run"), [])
        self.assertEqual(self.do("bootcheck"), 1)
        self.assertIn("This rehearsal cannot vouch", self.said)

    def test_a_machine_that_is_not_shut_off_or_holds_another_image_is_not_used(self):
        self.assertEqual(self.rehearsed(), 0, self.said)
        machine = self.fly.machines[0]
        for change in ({"image_ref": {"digest": rooms.TODAY}}, {"config": machine["config"] | {"services": [{}]}}):
            with self.subTest(change=change), patch.dict(machine, change):
                self.assertEqual(self.do("predeploy"), 1)
                self.assertIn("Refusing to use room1", self.said)


class BesideTheOldWay(unittest.TestCase):
    def test_the_old_script_is_as_it_was_and_its_receipts_are_not_touched(self):
        self.assertIsNot(old, snapshot_rehearsal)
        self.assertEqual(snapshot_rehearsal.STEPS[3:6], ("fetch", "stop", "rehearse"))
        for name, part in on_fly.EXCHANGED.items():
            self.assertIs(getattr(old, name), part)
            self.assertIsNot(getattr(snapshot_rehearsal, name), part)
        self.assertEqual(on_fly.base().name, "ironroad-rehearsals-on-fly")
        self.assertEqual(on_fly.base().parent, snapshot_rehearsal.rehearsal_base().parent)

    def test_what_belongs_to_the_old_way_is_refused(self):
        for words in (["all", "--local-build"], ["bootcheck", "--skip-bootcheck"], ["fetch"], ["rehearse"]):
            with self.subTest(words=words), redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
                old.parse_arguments(words)

    def test_a_digest_is_read_from_the_build_only_if_there_is_just_one(self):
        line = f"pushing manifest for {TAG}room-1@"
        self.assertEqual(on_fly.digest_in(line + ROOM + "\n" + line + ROOM, TAG + "room-1"), ROOM)
        for text in ("", line.replace("room-1", "room-11") + ROOM, line + ROOM + "\n" + line + rooms.TODAY):
            with self.assertRaises(old.RehearsalError):
                on_fly.digest_in(text, TAG + "room-1")


if __name__ == "__main__":
    unittest.main()
