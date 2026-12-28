"""Run: python3 -m unittest tools/content/test_compare_exercises.py"""
import contextlib
import io
import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import compare_exercises  # noqa: E402


def as_hevy_sends(exercises):
    return [{"id": i, "title": e[0], "type": e[1], "primary_muscle_group": e[2], "secondary_muscle_groups": list(e[3]), "is_custom": False}
            for i, e in exercises.items()]


class CompareExercisesTests(unittest.TestCase):
    def setUp(self):
        ours, replaced = compare_exercises.kept()
        self.rows = as_hevy_sends({i: e for i, e in ours.items() if i not in replaced})

    def run_with(self, *documents):
        with tempfile.TemporaryDirectory() as folder:
            files = []
            for number, document in enumerate(documents):
                files.append(str(Path(folder, f"{number}.json")))
                Path(files[-1]).write_text(json.dumps(document), encoding="utf-8")
            printed = io.StringIO()
            with contextlib.redirect_stdout(printed), contextlib.redirect_stderr(printed):
                code = compare_exercises.main(files)
        return code, printed.getvalue()

    def test_the_same_list_in_pages_differs_in_nothing(self):
        pages = [{"page": n + 1, "page_count": 5, "exercise_templates": self.rows[n * 100:(n + 1) * 100]} for n in range(5)]
        self.assertEqual(self.run_with(*pages)[0], 0)
        self.assertEqual(self.run_with(self.rows)[0], 0)
        code, printed = self.run_with(*pages[:4])
        self.assertEqual(code, 2, "a page is missing, which must not read as exercises gone")
        self.assertIn("only 4 of Hevy's 5 pages", printed)

    def test_new_renamed_changed_and_gone_are_said_and_a_private_one_is_not_named(self):
        by_id = {row["id"]: row for row in self.rows}
        by_id["79D0BB3A"]["title"] = "Barbell Bench"
        by_id["3BC06AD3"]["secondary_muscle_groups"] = ["forearms"]
        plank = next(row for row in self.rows if row["title"] == "Plank")
        self.rows.remove(plank)
        self.rows += [dict(plank, id="NEWPLANK", type="reps_only"),
                      {"id": "0f0f", "title": "Somebody's own", "type": "weight_reps", "is_custom": True}]
        code, printed = self.run_with(self.rows)
        self.assertEqual(code, 1)
        self.assertIn('RENAMED  79D0BB3A Bench Press (Barbell): name was "Bench Press (Barbell)", now "Barbell Bench"', printed)
        self.assertIn('CHANGED  3BC06AD3 21s Bicep Curl: other muscles was "", now "forearms"', printed)
        self.assertIn("NEW      NEWPLANK | Plank | reps_only", printed)
        self.assertIn(f"It takes the place of {plank['id']}, whose line becomes: {plank['id']} | Plank | duration", printed)
        self.assertIn(f"GONE     {plank['id']} Plank", printed)
        self.assertIn("1 that somebody made are left out", printed)
        self.assertNotIn("Somebody's own", printed)

    def test_what_is_not_hevys_list_is_refused(self):
        self.assertEqual(self.run_with({"error": "no"})[0], 2)


if __name__ == "__main__":
    unittest.main()
