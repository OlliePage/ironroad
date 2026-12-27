"""The gate must say no for every way a built screen can slip past its board."""

import json
import sys
import tempfile
import unittest
from pathlib import Path

from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import train_contract as tc


class TrainContractTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.home = Path(folder.name)
        for sub in ("boards", "source", "photos"):
            (self.home / sub).mkdir()
        self.photos = self.home / "photos"
        (self.home / "source/Main.dc.html").write_text("<x-dc>")
        self.draw(self.home / "boards/Main.jpg")
        self.draw(self.photos / "Main.png")
        self.contract = {
            "canvas": {"boards": {"Main.dc.html": tc.sha(self.home / "source/Main.dc.html")}},
            "slices": {"1": ["log"], "4": ["records"]},
            "states": {
                "Main": {
                    "board": "Main", "device": "iphone", "slice": "1", "picture": tc.sha(self.home / "boards/Main.jpg"),
                    "must": [
                        {"id": "tick", "kind": "look", "text": "Logged rows are green with a tick"},
                        {"id": "rosette", "kind": "art", "text": "A rosette sits over the best rep", "slice": "4"},
                    ],
                }
            },
        }
        self.save()
        self.graph = self.home / "graph.json"
        self.roadmap("active", "designed")

    def draw(self, path, box=None):
        picture = Image.new("RGB", (402, 874), (20, 17, 9))
        ImageDraw.Draw(picture).rectangle((20, 100, 380, 300), fill=(27, 52, 33))
        if box:
            ImageDraw.Draw(picture).rectangle(box, fill=(255, 233, 63))
        picture.save(path)

    def save(self):
        (self.home / "contract.json").write_text(json.dumps(self.contract))

    def roadmap(self, log, records):
        nodes = [{"id": "log", "status": log}, {"id": "records", "status": records}]
        self.graph.write_text(json.dumps({"nodes": nodes}))

    def accept(self, checked="checker", **verdicts):
        results = {k: v if isinstance(v, dict) else {"verdict": v} for k, v in verdicts.items()}
        tc.record(self.home, "Main", self.photos / "Main.png", results, checked, "builder", "abc")

    def assertRefused(self, words, built=("1",), photos=None):
        found = tc.gate_problems(self.home, set(built), photos)
        self.assertEqual(len(found), 1, found)
        self.assertIn(words, found[0])

    def test_a_screen_nobody_compared_is_refused(self):
        self.assertRefused("nobody has compared it")

    def test_a_matching_screen_passes(self):
        self.accept(tick="match")
        self.assertEqual(tc.gate_problems(self.home, {"1"}, self.photos), [])

    def test_a_difference_is_refused(self):
        self.accept(tick={"verdict": "differs", "note": "rows are brown"})
        self.assertRefused("rows are brown")

    def test_a_builder_cannot_pass_their_own_work(self):
        self.accept(checked="Builder ", tick="match")
        self.assertRefused("checked their own work")

    def test_an_agreed_change_needs_ollies_words(self):
        self.accept(tick={"verdict": "agreed"})
        self.assertRefused("without Ollie's words")
        self.accept(tick={"verdict": "agreed", "ollieSaid": "Drop the tick"})
        self.assertEqual(tc.gate_problems(self.home, {"1"}), [])

    def test_a_later_part_is_only_asked_for_when_it_is_due(self):
        self.accept(tick="match")
        self.assertRefused("A rosette sits over the best rep", built=("1", "4"))
        self.assertEqual(tc.gate_problems(self.home, {"4"}), [])

    def test_a_board_changed_after_the_check_reopens_it(self):
        self.accept(tick="match")
        self.draw(self.home / "boards/Main.jpg", (50, 400, 300, 500))
        self.contract["states"]["Main"]["picture"] = tc.sha(self.home / "boards/Main.jpg")
        self.save()
        self.assertRefused("the board changed")

    def test_a_reworded_must_is_asked_again(self):
        self.accept(tick="match")
        self.contract["states"]["Main"]["must"][0]["text"] = "Logged rows are green with a drawn tick"
        self.save()
        self.assertRefused("not compared")

    def test_a_swapped_photo_is_refused(self):
        self.accept(tick="match")
        self.draw(self.home / "built/Main.jpg", (0, 0, 50, 50))
        self.assertRefused("not the one that was compared")

    def test_a_later_slice_that_spoils_an_earlier_screen_is_caught(self):
        self.accept(tick="match")
        self.draw(self.photos / "Main.png", (100, 600, 200, 650))
        self.assertRefused("has changed since it was accepted", photos=self.photos)
        (self.photos / "Main.png").unlink()
        self.assertRefused("no photo", photos=self.photos)

    def test_check_refuses_a_slice_called_built_without_a_verdict(self):
        self.assertEqual(tc.check_problems(self.home, self.graph), [])
        self.roadmap("branch", "designed")
        self.assertIn("nobody has compared it", " ".join(tc.check_problems(self.home, self.graph)))
        self.accept(tick="match")
        self.assertEqual(tc.check_problems(self.home, self.graph), [])
        self.roadmap("live", "branch")
        self.assertIn("rosette", " ".join(tc.check_problems(self.home, self.graph)))

    def test_check_refuses_a_picture_or_board_that_was_swapped(self):
        self.draw(self.home / "boards/Main.jpg", (0, 0, 9, 9))
        (self.home / "source/Main.dc.html").write_text("other")
        self.assertEqual(len(tc.check_problems(self.home, self.graph)), 2)

    def test_live_names_what_moved_on_the_canvas(self):
        files = [{"path": "project/Main.dc.html", "sha256": "new"}, {"path": "project/Extra.dc.html", "sha256": "x"}]
        found = tc.live_problems(self.home, {"files": files})
        self.assertEqual(found, ["Main.dc.html: changed on the canvas", "Extra.dc.html: new on the canvas"])


if __name__ == "__main__":
    unittest.main()
