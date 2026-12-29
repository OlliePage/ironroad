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
        "skills": [200, {"skills": [{"skill": "chest", "totalXP": 1250.04, "level": 9}, {"skill": "back", "totalXP": 80.0, "level": 1}],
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
        self.starts_upgrading_after = 3
        self.sign_out_ends_with = 0

    def new_server(self, database):
        for migration in LEDGER:
            boot.change(database, f"INSERT OR IGNORE INTO grdb_migrations VALUES ('{migration}')")
        return rehearsal.LISTENING, None

    def docker(self, arguments):
        if arguments[:2] == ["image", "inspect"] and "@" in arguments[-1]:
            return 0, ""
        if arguments[0] == "wait":
            return 0, f"{self.sign_out_ends_with}\n"
        if arguments[:2] == ["run", "-d"] and "account-sign-out" in arguments:
            return 0, ""
        name = arguments[-1]
        if arguments[:2] == ["run", "-d"] and "-cut-" in arguments[3]:
            self.cutting = Path(next(a for a in arguments if a.startswith("type=bind")).split("source=")[1].split(",")[0]), self.seconds
            return 0, ""
        if arguments[:3] == ["kill", "--signal", "KILL"]:
            data, began = self.cutting
            for number, migration in enumerate(LEDGER[2:]):
                if self.seconds - began >= self.starts_upgrading_after + number:
                    boot.change(data / rehearsal.DATABASE, f"INSERT INTO grdb_migrations VALUES ('{migration}')")
            return 0, ""
        return super().docker(arguments)


class DrillTests(boot.BootCheckCase):
    def setUp(self):
        with patch.object(boot, "Host", Host):
            super().setUp()
        self.enterContext(patch.object(drill, "time", self.host))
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
        self.assertNotIn("secret", output.getvalue())
        return json.loads((self.directory / drill.RECEIPT).read_text())["parts"]

    def test_all_four_parts_on_copies_of_their_own(self):
        parts = self.drill()
        self.assertEqual([part["status"] for part in parts.values()], ["passed"] * 4)
        # 1, 2 and 4 seconds: the third is between the two migrations.
        self.assertIn("killed with 1 of 2 migrations done", parts["cut off"]["words"])
        self.assertIn("2 workouts and their XP", parts["restore"]["words"])
        with closing(sqlite3.connect(self.download)) as untouched:
            self.assertEqual(untouched.execute("SELECT COUNT(*) FROM grdb_migrations").fetchone()[0], 2)
        # A rehearsal's own receipt is how a release finds its way back, so it stays as it was.
        self.assertIsNone(rehearsal.State("test")["drill"])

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
        self.host.starts_upgrading_after = 10_000
        self.assertIn("never caught between two", self.drill()["cut off"]["words"])

    def test_what_a_player_would_miss_is_a_difference_and_is_not_named(self):
        def lost(change):
            answers = copy.deepcopy(pages())
            change(answers)
            return drill.differences(drill.kept(pages()), drill.kept(answers))

        self.assertEqual(lost(lambda new: None), [])
        self.assertEqual(lost(lambda new: new["skills"][1]["skills"].reverse()), [])
        for change, words in (
            (lambda new: new["skills"][1]["skills"][0].update(level=8), "skills, their XP and levels: 1 of 2 changed or gone"),
            (lambda new: new["workouts"][1]["workouts"].pop(), "workouts and their XP: 1 of 2 changed or gone"),
            (lambda new: new["bag"][1]["stacks"].append({"itemID": "lamp_lesser", "quantity": 2}), "things in the bag: 1 more than there were"),
            (lambda new: new["drops"][1]["bundles"][0].update(state="opened"), "chests: 1 of 1 changed or gone"),
            (lambda new: new["skills"][1]["kinetics"].update(balance=11), "Kinetics: 1 of 1 changed or gone"),
            (lambda new: new.update(pets=[503, None]), "pets: no answer"),
        ):
            self.assertEqual(lost(change), [words])
        self.host.routines[boot.NEW_DIGEST]["workouts"][1]["workouts"].pop()
        self.assertEqual(self.drill(expected=1)["upgrade"],
                         {"status": "differs", "words": "the new server: workouts and their XP: 1 of 2 changed or gone"})

    def test_a_failed_sign_out_is_said(self):
        self.host.sign_out_ends_with = 64
        self.assertEqual(self.drill(expected=1)["sign out"]["status"], "failed")

    def test_without_a_passed_boot_check_nothing_is_tried(self):
        rehearsal.State("test").update(bootcheck={"status": "failed"})
        with redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()) as said:
            self.assertEqual(drill.main([]), 1)
        self.assertIn("has not passed", said.getvalue())
        self.assertEqual(self.host.commands, [])


if __name__ == "__main__":
    unittest.main()
