"""Whether a release leaves the player's routines, last times and plans as they were."""

from contextlib import closing
import copy
import json
from pathlib import Path
import sqlite3
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).parents[1]))
sys.path.insert(0, str(Path(__file__).parent))
import snapshot_rehearsal as rehearsal
import test_snapshot_rehearsal_bootcheck as bootcheck


def answers():
    """What a server says of two routines in a folder and one in none."""

    def card(name, folder, xp, done):
        return {"routineID": name.lower(), "title": name, "folderTitle": folder, "lastXP": xp, "lastDoneAt": done}

    def routine(name, xp):
        return {"id": name.lower(), "title": name, "estimate": {"xp": xp}}

    return {
        "train": [200, {
            "routines": [card("Push", "Split", 11571.0, "2026-12-20T09:00:00Z"), card("Legs", "Split", None, None),
                         card("Mine", "No folder", 900.0, "2026-12-22T09:00:00Z")]}],
        "forecast/plans": [200, {"plans": [
            {"id": "one", "routineTitle": "Push", "folderTitle": "Split", "day": "2026-12-29", "source": "current", "overrides": []}]}],
        "forecast/routines": [200, {
            "weekXP": 42646.2,
            "folders": [{"title": "Split", "routines": [routine("Push", 11000.0), routine("Legs", 8000.0)]},
                        {"title": "No folder", "routines": [routine("Mine", 700.0)]}]}],
    }


def keep_hevys_copy(database, count):
    """Hevy's routines as the live server keeps them. It names the key that read
    them twice, and goes by the one inside `body_json`."""
    body = {"connection": "the live key", "folders": [], "routines": [{"id": str(number), "weight": 62.5} for number in range(count)]}
    with closing(sqlite3.connect(database)) as connection, connection:
        connection.execute("CREATE TABLE xp_forecast_library (user_id TEXT, connection TEXT, body_json TEXT)")
        connection.execute("INSERT INTO xp_forecast_library VALUES ('owner', 'the live key', ?)", (json.dumps(body),))
    return body


class RoutineComparison(unittest.TestCase):
    def differences(self, change):
        old, new = answers(), answers()
        change(new)
        found, _ = rehearsal.routine_differences(old, new)
        for name in ("Push", "Legs", "Mine", "Split"):
            self.assertNotIn(name, " ".join(found))
        return found

    def test_the_same_answers_differ_in_nothing(self):
        self.assertEqual(rehearsal.routine_differences(answers(), answers()), ([], 0))

    def test_an_estimate_may_move_and_is_counted(self):
        new = answers()
        new["forecast/routines"][1]["folders"][0]["routines"][0]["estimate"]["xp"] = 12500.0
        new["forecast/routines"][1]["weekXP"] += 0.4
        self.assertEqual(rehearsal.routine_differences(answers(), new), ([], 1))

    def test_anything_a_player_would_miss_is_a_difference(self):
        def home(new):
            return new["train"][1]["routines"]

        def library(new):
            return new["forecast/routines"][1]

        def plan(new):
            return new["forecast/plans"][1]["plans"][0]

        for change in (
            lambda new: home(new).pop(),
            lambda new: home(new).reverse(),
            lambda new: home(new)[0].update(title="Other"),
            lambda new: home(new)[0].update(folderTitle="No folder"),
            lambda new: home(new)[0].update(lastXP=None),
            lambda new: home(new)[2].update(lastXP=950.0),
            lambda new: home(new)[0].update(lastDoneAt="2026-12-21T09:00:00Z"),
            lambda new: library(new)["folders"].pop(),
            lambda new: library(new)["folders"][0]["routines"].reverse(),
            lambda new: library(new).update(weekXP=42000.0),
            lambda new: library(new).update(weekXP=None),
            lambda new: plan(new).update(source="deleted"),
            lambda new: plan(new).update(routineTitle="Other"),
            lambda new: new["forecast/plans"][1]["plans"].pop(),
            lambda new: new.update({"train": [500, None]}),
        ):
            self.assertEqual(len(self.differences(change)), 1)

    def test_a_server_that_lists_nothing_proves_nothing(self):
        empty = copy.deepcopy(answers())
        empty["train"][1]["routines"] = []
        with self.assertRaises(rehearsal.RehearsalError):
            rehearsal.routine_differences(empty, empty)

    def test_the_way_back_must_still_list_every_routine(self):
        self.assertEqual(rehearsal.routines_lost(answers(), answers()), 0)
        back = answers()
        back["train"][1]["routines"] = back["train"][1]["routines"][1:]
        self.assertEqual(rehearsal.routines_lost(answers(), back), 1)

    def test_the_copy_is_tied_to_the_practice_key_as_the_server_does_it(self):
        # `XPForecastService.connectionTag`: 64-bit FNV-1a, in hexadecimal.
        self.assertEqual(rehearsal.connection_tag("a"), "af63dc4c8601ec8c")
        with tempfile.TemporaryDirectory() as folder:
            database, environment = Path(folder) / "copy.sqlite", Path(folder) / "boot.env"
            body = keep_hevys_copy(database, 2)
            environment.write_text("HEVY_API_KEY=a\n")
            rehearsal.tie_routines_to_practice_key(database, environment)
            with closing(sqlite3.connect(database)) as connection:
                column, kept = connection.execute("SELECT connection, body_json FROM xp_forecast_library").fetchone()
        self.assertEqual(column, "af63dc4c8601ec8c")
        self.assertEqual(json.loads(kept), body | {"connection": "af63dc4c8601ec8c"})


class RoutinesInTheBootCheck(bootcheck.BootCheckCase):
    def setUp(self):
        super().setUp()
        keep_hevys_copy(self.download, 2)
        rehearsal.State("test").update(compare_routines=True)
        self.host.routines = {bootcheck.OLD_DIGEST: answers(), bootcheck.NEW_DIGEST: answers()}

    def test_each_server_is_asked_on_a_copy_of_its_own(self):
        output = self.step("bootcheck")
        self.assertIn("3 routines and 1 saved plans compared", output)
        self.assertNotIn("Legs", output + (self.directory / "state.json").read_text())
        self.assertEqual(rehearsal.State("test")["bootcheck"]["routines"]["status"], "passed")
        self.assertEqual([digest for digest, _ in self.host.booted],
                         [bootcheck.NEW_DIGEST] * 2 + [bootcheck.OLD_DIGEST] * 2)
        self.assertEqual(len({database for _, database in self.host.booted}), 3)
        # Once it has passed, it is not done again.
        self.step("bootcheck")
        self.assertEqual(len(self.host.booted), 4)

    def test_a_settings_release_is_compared_with_the_settings_of_today(self):
        new = bootcheck.NEW_DIGEST
        self.host.registry[bootcheck.TODAY_TAG] = new
        rehearsal.State("test").update(
            image_ref={"tag": f"rehearsed-{bootcheck.TODAY}", "digest": new},
            image_digest_ref=f"registry.fly.io/ironroad@{new}",
            settings_commit=bootcheck.TODAY,
        )
        self.assertIn("3 routines and 1 saved plans compared", self.step("bootcheck"))
        files = [Path(start[start.index("--env-file") + 1]) for start in self.host.started()]
        self.assertEqual(["IRONROAD_OLD_SWITCH=true" in file.read_text() for file in files], [False, False, True, True])

    def test_servers_that_leave_out_hevys_routines_prove_nothing(self):
        # On 28 December both listed one of 35, and so agreed.
        with closing(sqlite3.connect(self.download)) as connection, connection:
            connection.execute("DROP TABLE xp_forecast_library")
        keep_hevys_copy(self.download, 34)
        with self.assertRaisesRegex(rehearsal.RehearsalError, "lists 3 routines, and the copy holds 34 of Hevy's"):
            self.step("bootcheck")
        self.assertNotEqual((rehearsal.State("test")["bootcheck"].get("routines") or {}).get("status"), "passed")

    def test_a_lost_plan_stops_the_release(self):
        self.host.routines[bootcheck.NEW_DIGEST]["forecast/plans"][1]["plans"][0]["source"] = "deleted"
        with self.assertRaisesRegex(rehearsal.RehearsalError, "saved plans: 1 of 1 differ"):
            self.step("bootcheck")
        self.assertEqual(rehearsal.State("test")["bootcheck"]["status"], "failed")


if __name__ == "__main__":
    unittest.main()
