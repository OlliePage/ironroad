"""Exercise the offline drill with synthetic players, including damaged comparisons."""

from contextlib import closing
import json
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).parents[1]))
import snapshot_rehearsal as rehearsal
import xp_check_drill as drill


class XPCheckDrillTests(unittest.TestCase):
    def setUp(self):
        self.db = self.enterContext(closing(drill.samples()))

    def read(self, now=100):
        return drill.status(self.db, now=now, maximum_age=60)

    def test_changes_do_not_hide_a_missed_full_check(self):
        drill.compare(self.db, "first", 39, "day")
        drill.compare(self.db, "first", 99, "change")
        drill.compare(self.db, "second", 40, "start")
        state = self.read()
        self.assertEqual(state["overdue"], 1)
        self.assertEqual(state["oldest_good_seconds"], 60)
        self.assertEqual(state["oldest_good_full_seconds"], 61)
        self.assertTrue(state["alarm"])
        drill.compare(self.db, "first", 100, "start")
        self.assertFalse(self.read()["alarm"])

    def test_same_account_and_skill_must_disagree_twice(self):
        for player in ("first", "second"):
            drill.compare(self.db, player, 50, "day")
        drill.compare(self.db, "first", 60, "change", {"back": 2, "chest": -1})
        drill.compare(self.db, "second", 60, "change", {"chest": -2})
        drill.compare(self.db, "first", 70, "change", {"chest": 2})
        self.assertEqual(self.read()["different"], 2)
        self.assertFalse(self.read()["alarm"])
        drill.compare(self.db, "first", 80, "change", {"chest": -1.1})
        self.assertEqual(self.read()["persistent"], 1)
        self.assertTrue(self.read()["alarm"])
        drill.compare(self.db, "first", 90, "change", {"chest": 1})
        self.assertFalse(self.read()["alarm"])

    def test_missing_and_incomplete_cannot_show_green(self):
        drill.compare(self.db, "second", 50, "start")
        self.assertEqual(self.read()["missing_full"], 1)
        drill.compare(self.db, "first", 51, "day")
        self.db.execute("UPDATE xp_check SET skill='back' WHERE user_id='first' AND skill='chest'")
        self.assertEqual(self.read()["incomplete"], 1)
        self.assertTrue(self.read()["alarm"])
        drill.compare(self.db, "first", 95, "day")
        self.assertFalse(self.read()["alarm"])

    def test_closed_account_is_out_of_scope_and_report_is_anonymous(self):
        drill.compare(self.db, "first", 50, "start")
        self.db.execute("UPDATE account SET closed_at=80 WHERE user_id='second'")
        state = self.read()
        self.assertEqual(state["accounts"], 1)
        self.assertFalse(state["alarm"])
        for secret in ("first", "second", "chest", "user_id", "workout_id"):
            self.assertNotIn(json.dumps(secret), json.dumps(state))

    def test_existing_rehearsal_still_rejects_a_single_mismatch(self):
        # Run the release check's SQL on exactly the same in-memory rows.
        def sql(db, query):
            return "\n".join(str(row[0]) for row in db.execute(query))

        with patch.object(rehearsal, "sqlite", sql):
            drill.compare(self.db, "first", 50, "start")
            drill.compare(self.db, "second", 50, "start")
            watermark = rehearsal.xp_checks(self.db)
            drill.compare(self.db, "first", 70, "day", {"chest": -2})
            drill.compare(self.db, "second", 70, "day", {"chest": 1})
            self.assertEqual(len(rehearsal.xp_checks(self.db, watermark)), 1)
            state = self.read()
            self.assertEqual((state["different"], state["persistent"]), (1, 0))
            self.assertFalse(state["alarm"])

    def test_drill_reports_both_incidents_and_both_recoveries(self):
        self.assertEqual([state["alarm"] for _, state in drill.exercise()], [False, True, False, True, False])


if __name__ == "__main__":
    unittest.main()
