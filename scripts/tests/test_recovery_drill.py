"""The drill for a release that goes wrong, with the stand-ins for Docker of
test_snapshot_rehearsal_bootcheck. No network, and no server is really started."""

from contextlib import closing, redirect_stderr, redirect_stdout
import copy
import io
import json
from pathlib import Path
import sqlite3
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).parents[1]))
sys.path.insert(0, str(Path(__file__).parent))
import recovery_drill as drill
import snapshot_rehearsal as rehearsal
import test_snapshot_rehearsal_bootcheck as boot

LEDGER = [*boot.MIGRATIONS, "v4-new"]


def pages():
    return {
        "skills": [200, {"skills": [{"skill": "chest", "totalXP": 1250.04, "decayed": 40.0, "level": 9, "peakLevel": 10},
                                    {"skill": "back", "totalXP": 80.0, "decayed": 0.0, "level": 1, "peakLevel": 1}],
                         "kinetics": {"balance": 12, "remainderUnits": 3}}],
        "workouts": [200, {"workouts": [{"id": "secret-one", "totalXP": 900.0}, {"id": "secret-two", "totalXP": 430.0}]}],
        "bag": [200, {"stacks": [{"itemID": "lamp_lesser", "quantity": 2}], "worn": []}],
        "equipment": [200, {"items": [{"item": {"id": "barbell"}, "sourceWorkoutID": "secret-one", "isEquipped": True}]}],
        "pets": [200, {"pets": [{"skill": "chest", "owned": False}]}],
        "drops": [200, {"bundles": [{"workoutID": "secret-two", "state": "unopened"}]}],
    }


class Host(boot.Host):
    """Also upgrades one migration a second, so that a server can be caught half-way."""

    def __init__(self):
        super().__init__()
        self.routines = {boot.OLD_DIGEST: pages(), boot.NEW_DIGEST: pages()}
        self.servers[boot.NEW_DIGEST] = self.new_server
        self.starts_upgrading_after, self.seconds_a_migration = 3, 1
        self.sign_out_ends_with = 0
        # Whether a server is still there when it is to be cut off.
        self.cut_runs = "true"
        self.sign_out_crashes = False
        self.images_gone, self.left_over, self.removed = [], [], []

    def new_server(self, database):
        for migration in LEDGER:
            boot.change(database, f"INSERT OR IGNORE INTO grdb_migrations VALUES ('{migration}')")
        return rehearsal.LISTENING, None

    def docker(self, arguments):
        if not self.docker_running:
            return 1, ""
        if arguments[:2] == ["image", "inspect"]:
            return int(arguments[-1] in self.images_gone), ""
        if arguments[0] == "ps":
            return 0, "\n".join(self.left_over) + "\n"
        if arguments[0] == "rm":
            self.removed += arguments[2:]
            return 0, ""
        if arguments[0] == "wait":
            return 0, f"{self.sign_out_ends_with}\n"
        if arguments[:2] == ["run", "-d"] and "account-sign-out" in arguments:
            return 0, ""
        name = arguments[-1]
        if arguments[:2] == ["run", "-d"] and "-cut-" in arguments[3]:
            self.cutting = Path(next(a for a in arguments if a.startswith("type=bind")).split("source=")[1].split(",")[0]), self.seconds
            return 0, ""
        if arguments[0] == "inspect" and "-cut-" in name:
            return 0, self.cut_runs + "\n"
        if arguments[0] == "logs" and "-sign-out" in name:
            return 0, boot.CRASH_LOG if self.sign_out_crashes else ""
        if arguments[0] == "stop" and "-sign-out" in name:
            return 0, ""
        if arguments[:3] == ["kill", "--signal", "KILL"]:
            data, began = self.cutting
            for number, migration in enumerate(LEDGER[2:]):
                if self.seconds - began >= self.starts_upgrading_after + number * self.seconds_a_migration:
                    boot.change(data / rehearsal.DATABASE, f"INSERT INTO grdb_migrations VALUES ('{migration}')")
            return 0, ""
        return super().docker(arguments)


class DrillTests(boot.BootCheckCase):
    def setUp(self):
        with patch.object(boot, "Host", Host):
            super().setUp()
        self.enterContext(patch.object(drill, "time", self.host))
        self.enterContext(patch.object(drill, "folder", lambda label: self.root / "drills" / label))
        environment = self.directory / "bootcheck-1"
        environment.mkdir()
        (environment / "boot.env").write_text("")
        tables = ["xp_award", "xp_event", "game_event"]
        with redirect_stdout(io.StringIO()):
            before = rehearsal.fingerprints(self.download, tables)
        rehearsal.State("test").update(
            rehearsed_ledger=LEDGER,
            release_image_digest_ref=boot.NEW_IMAGE,
            bootcheck={"status": "passed", "directory": str(environment), "protected_tables": tables, "fingerprints_before": before},
        )

    def drill(self, expected=0):
        with redirect_stdout(io.StringIO()) as output, redirect_stderr(output):
            self.assertEqual(drill.main([]), expected, output.getvalue())
        self.said = output.getvalue()
        # Neither what a player did, nor what a server or Docker said.
        for private in ("secret", "1250", rehearsal.LISTENING, "$ docker"):
            self.assertNotIn(private, self.said)
        # Nothing is fetched, and nothing goes near Fly.
        self.assertEqual({command[0] for command in self.host.commands} - {rehearsal.DOCKER, "git"}, set())
        self.assertNotIn("pull", [command[1] for command in self.host.commands])
        self.assertEqual(self.prompted, 0)
        return json.loads((self.root / "drills/test" / drill.RECEIPT).read_text())["parts"]

    def rehearsals_files(self):
        return {str(path): (path.stat().st_mtime_ns, path.read_bytes() if path.is_file() else None)
                for path in [self.directory, *self.directory.rglob("*")]}

    def test_all_four_parts_on_copies_of_their_own(self):
        before = self.rehearsals_files()
        parts = self.drill()
        # A rehearsal's folder is how a release finds its way back, so it stays as it was.
        self.assertEqual(self.rehearsals_files(), before)
        self.assertIn("DRILL PASSED", self.said)
        self.assertEqual([part["status"] for part in parts.values()], ["passed"] * 4)
        # 1, 2 and 4 seconds: the third is between the two migrations.
        self.assertIn("killed with 1 of 2 migrations done", parts["cut off"]["words"])
        self.assertIn("2 newest workouts and their XP", parts["restore"]["words"])

    def test_the_exercises_that_the_new_server_brings_are_no_fault(self):
        with closing(sqlite3.connect(self.download)) as snapshot:
            snapshot.executescript(boot.EXERCISES)
        self.host.exercise_list = boot.EXERCISE_LIST
        whole = self.host.new_server

        def fills_the_list(database):
            boot.fills_the_list(database)
            return whole(database)

        self.host.servers[boot.NEW_DIGEST] = fills_the_list
        self.assertEqual([part["status"] for part in self.drill().values()], ["passed"] * 4)

    def test_a_server_that_cannot_go_on_after_a_cut(self):
        whole = self.host.new_server

        def refuses_halves(database):
            half = "v3-new" in rehearsal.ledger(database) and "v4-new" not in rehearsal.ledger(database)
            return ("Cannot start", 78) if half else whole(database)

        self.host.servers[boot.NEW_DIGEST] = refuses_halves
        parts = self.drill(expected=1)
        self.assertEqual(parts["cut off"]["status"], "failed")
        self.assertIn("did not finish", parts["cut off"]["words"])
        self.assertIn("The old server runs on what was half done too", parts["cut off"]["words"])

    def test_an_upgrade_too_quick_to_catch_is_said(self):
        self.host.seconds_a_migration = 0
        self.assertIn("never caught between two", self.drill()["cut off"]["words"])

    def test_a_server_that_never_begins_to_upgrade_is_a_failure(self):
        self.host.starts_upgrading_after = 10_000
        self.assertIn("had not begun to upgrade after 60 seconds", self.drill(expected=1)["cut off"]["words"])

    def test_what_a_player_would_miss_is_a_difference_and_is_not_named(self):
        def lost(change):
            answers = copy.deepcopy(pages())
            change(answers)
            return drill.differences(drill.kept(pages()), drill.kept(answers))

        self.assertEqual(lost(lambda new: None), [])
        self.assertEqual(lost(lambda new: new["skills"][1]["skills"].reverse()), [])
        # Between two starts a skill fades a little, and can lose a level by that.
        self.assertEqual(lost(lambda new: new["skills"][1]["skills"][0].update(totalXP=1248.04, decayed=42.0, level=8)), [])
        for change, words in (
            (lambda new: new["skills"][1]["skills"][0].update(totalXP=1150.0, decayed=140.04), "skills' XP after fading: 1 of 2 changed or gone"),
            (lambda new: new["skills"][1]["skills"][0].update(totalXP=1249.04), "skills, their XP and levels: 1 of 2 changed or gone"),
            (lambda new: new["skills"][1]["skills"][0].update(peakLevel=9), "skills, their XP and levels: 1 of 2 changed or gone"),
            (lambda new: new["workouts"][1]["workouts"].pop(), "newest workouts and their XP: 1 of 2 changed or gone"),
            (lambda new: new["bag"][1]["stacks"].append({"itemID": "lamp_lesser", "quantity": 2}), "things in the bag: 1 more than there were"),
            (lambda new: new["drops"][1]["bundles"][0].update(state="opened"), "chests: 1 of 1 changed or gone"),
            (lambda new: new["skills"][1]["kinetics"].update(balance=11), "Kinetics: 1 of 1 changed or gone"),
            (lambda new: new.update(pets=[503, None]), "pets: no answer"),
        ):
            self.assertEqual(lost(change), [words])
        self.host.routines[boot.NEW_DIGEST]["workouts"][1]["workouts"].pop()
        upgrade = self.drill(expected=1)["upgrade"]
        self.assertEqual(upgrade["status"], "differs")
        self.assertIn("the new server: newest workouts and their XP: 1 of 2 changed or gone. Look whether", upgrade["words"])
        self.assertIn("DRILL NOT PASSED", self.said)

    def test_a_failed_sign_out_is_said(self):
        self.host.sign_out_ends_with = 64
        self.assertEqual(self.drill(expected=1)["sign out"]["status"], "failed")

    def test_a_sign_out_that_crashes_twice_is_no_answer(self):
        self.host.sign_out_crashes = True
        self.assertEqual(self.drill(expected=1)["sign out"]["status"], "not known")

    def test_a_key_that_is_left_after_everyone_was_signed_out_is_a_failure(self):
        with closing(sqlite3.connect(self.download)) as snapshot, snapshot:
            snapshot.execute("CREATE TABLE watch_key (key TEXT)")
            snapshot.execute("INSERT INTO watch_key VALUES ('secret-key')")
        self.assertIn("there is still 1 in watch_key", self.drill(expected=1)["sign out"]["words"])

    def test_a_changed_table_is_named_with_its_counts(self):
        self.host.servers[boot.NEW_DIGEST] = lambda database: (boot.change(database, "DELETE FROM xp_award WHERE id = 1"), self.host.new_server(database))[1]
        parts = self.drill(expected=1)
        self.assertEqual(parts["upgrade"]["status"], "failed")
        self.assertIn("the new server: it changed xp_award (2 rows, then 1)", parts["upgrade"]["words"])

    def test_a_crash_is_tried_again_and_two_are_no_answer(self):
        whole, starts = self.host.new_server, []

        def crashes_at_first(database):
            starts.append(database)
            return (boot.CRASH_LOG, None) if len(starts) == 1 else whole(database)

        self.host.servers[boot.NEW_DIGEST] = crashes_at_first
        self.assertEqual([part["status"] for part in self.drill().values()], ["passed"] * 4)
        self.host.servers[boot.NEW_DIGEST] = lambda database: (boot.CRASH_LOG, None)
        parts = self.drill(expected=1)
        self.assertEqual([part["status"] for part in parts.values()], ["not known", "passed", "not known", "not tried"])
        self.assertIn("emulator", parts["upgrade"]["words"])

    def test_it_stops_before_anything_is_written_when_docker_has_nothing_to_run(self):
        for change, words in ((lambda: setattr(self.host, "docker_running", False), "Docker is not running"),
                              (lambda: self.host.images_gone.append(boot.OLD_IMAGE), "no longer has the image of the server before it")):
            change()
            with redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()) as said:
                self.assertEqual(drill.main([]), 1)
            self.assertIn(words, said.getvalue())
            self.assertFalse((self.root / "drills").exists())
            self.host.docker_running = True

    def test_clearing_up_takes_its_own_and_leaves_the_answers(self):
        self.drill()
        home = self.root / "drills/test"
        self.host.left_over = ["ironroad-drill-test-1-cut-1", "ironroad-drill-test-2-1-restore", "ironroad-bootcheck-test-1-boot1"]
        with redirect_stdout(io.StringIO()) as said:
            self.assertEqual(drill.main(["--label", "test", "--clear-up"]), 0)
        self.assertIn("1 containers and 1 folders", said.getvalue())
        # The second belongs to a rehearsal called test-2.
        self.assertEqual(self.host.removed, ["ironroad-drill-test-1-cut-1"])
        self.assertEqual([path.name for path in home.iterdir()], [drill.RECEIPT])

    def test_without_a_passed_boot_check_nothing_is_tried(self):
        rehearsal.State("test").update(bootcheck={"status": "failed"})
        with redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()) as said:
            self.assertEqual(drill.main([]), 1)
        self.assertIn("has not passed", said.getvalue())
        self.assertEqual(self.host.commands, [])


if __name__ == "__main__":
    unittest.main()
