"""The page that says what a release was. No git, Fly or Apple: only receipts in a temporary folder."""

from contextlib import redirect_stderr, redirect_stdout
import datetime
import io
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).parents[1]))
import release_evidence as evidence
import snapshot_rehearsal as rehearsal

SERVER, APP = "a" * 40, "b" * 40
TODAY = datetime.date(2026, 12, 29)


def git(*arguments, check=True, echo=False):
    """fly.toml and the content as they were; nothing in Sources differs."""
    shown = {"fly.toml": '[env]\nIRONROAD_SCORING_VERSION = "8"\n'}
    text = shown.get(arguments[1].split(":")[-1], "content") if arguments[0] == "show" else ""
    return rehearsal.Result(0, text, "")


class EvidenceTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.base, self.runs = Path(temporary.name) / "rehearsals", Path(temporary.name) / "runs"
        for name, stand_in in {"rehearsal_base": lambda: self.base, "git": git}.items():
            self.enterContext(patch.object(rehearsal, name, stand_in))
        rehearsal.State("v55").update(
            release_image_source=SERVER, release_image_digest_ref="registry@sha256:1", newest_migration="v101",
            appended_migrations=["v101"], post_deploy_verified_at="2026-12-29T01:00:00+00:00",
            predeploy_checks=[{"phase": "after deploy", "release_version": 55}],
            bootcheck={"status": "passed", "previous_image": {"status": "passed"}})
        self.send("early", serverSource="c" * 40)
        self.send("ours", serverSource=SERVER)

    def send(self, name, **state):
        run = self.runs / name
        run.mkdir(parents=True)
        (run / "receipt.json").write_text(json.dumps({"audit": {"bundles": ["app", "app.watch"]}}))
        (run / "upload-state.json").write_text(json.dumps(
            {"uploadPerformed": True, "revision": APP, "version": "0.2.0", "buildNumber": "3641"} | state))

    def page(self, today=TODAY):
        """What it says is shown, and what it says is not."""
        text = evidence.page("v55", evidence.app_run(SERVER, self.runs), today)
        _, _, rest = text.partition("## Shown")
        good, _, open_ = rest.partition("## Not shown")
        return text, good, open_

    def record(self, *arguments):
        with redirect_stdout(io.StringIO()):
            evidence.record(*arguments)

    def test_it_names_both_halves_and_all_that_nobody_has_shown(self):
        text, good, open_ = self.page()
        for fact in ("v55", SERVER, APP, "0.2.0 (3641), the Watch app is in it", "`v101`, and this release brings `v101`"):
            self.assertIn(fact, text)
        self.assertIn("The upgrade on a copy of the live data | passed", good)
        for missing in ("Drill, cut off", "warning email", "iPhone and its Watch were updated"):
            self.assertIn(missing, open_)

    def test_a_note_for_one_release_is_none_for_the_next_and_a_quarterly_one_grows_old(self):
        self.record("devices", "both signed in", "v54", TODAY)
        self.record("alert", "it came after 4 minutes", "v54", TODAY)
        _, good, open_ = self.page()
        self.assertIn("it came after 4 minutes", good)
        self.assertIn("iPhone and its Watch were updated", open_)
        self.record("devices", "both signed in", "v55", TODAY)
        self.assertIn("both signed in", self.page()[1])
        self.assertIn("91 days ago, and it is due every 90", self.page(TODAY + datetime.timedelta(days=91))[2])

    def test_the_drills_answers_are_read(self):
        drills = evidence.recovery_drill.folder("v55")
        drills.mkdir(parents=True)
        (drills / evidence.recovery_drill.RECEIPT).write_text(json.dumps(
            {"parts": {"cut off": {"status": "passed", "words": "it finished"}, "upgrade": {"status": "differs", "words": "pets: 1 of 9"}}}))
        _, good, open_ = self.page()
        self.assertIn("Drill, cut off | passed: it finished", good)
        self.assertIn("Drill, upgrade | differs: pets: 1 of 9", open_)

    def test_only_the_page_goes_to_the_output(self):
        with redirect_stdout(io.StringIO()) as page, redirect_stderr(io.StringIO()):
            self.assertEqual(evidence.main(["--run", str(self.runs / "ours")]), 0)
            self.assertEqual(evidence.main(["--label", "v1"]), 1)
        self.assertTrue(page.getvalue().startswith("# What release v55 was"))


if __name__ == "__main__":
    unittest.main()
