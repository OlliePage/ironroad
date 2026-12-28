"""The gate must say no for every way a built screen can slip past its board."""

import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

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

    def accept(self, checked="checker", built=("1",), commit="abc1234", **verdicts):
        results = {k: v if isinstance(v, dict) else {"verdict": v} for k, v in verdicts.items()}
        tc.record(self.home, "Main", self.photos / "Main.png", results, checked, "builder", commit, set(built))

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
        self.accept(tick="match")
        for name in ("Builder ", " "):
            with self.assertRaises(SystemExit):
                self.accept(checked=name, tick="match")
            path = self.home / "verdicts/Main.json"
            path.write_text(json.dumps({**json.loads(path.read_text()), "checkedBy": name}))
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

    def test_a_board_whose_motion_changed_is_asked_again(self):
        self.accept(tick="match")
        (self.home / "source/Main.dc.html").write_text("<x-dc> slower")
        self.contract["canvas"]["boards"]["Main.dc.html"] = tc.sha(self.home / "source/Main.dc.html")
        self.save()
        self.assertRefused("the board changed")

    def test_a_part_cannot_be_passed_before_it_is_due(self):
        with self.assertRaisesRegex(SystemExit, "rosette"):
            self.accept(tick="match", rosette="match")
        self.accept(built=("1", "4"), tick="match", rosette="match")
        self.assertEqual(tc.gate_problems(self.home, {"1", "4"}), [])

    def test_a_bad_record_leaves_the_kept_one_alone(self):
        self.accept(tick="match")
        kept = [(self.home / f).read_bytes() for f in ("built/Main.jpg", "verdicts/Main.json")]
        Image.new("RGB", (874, 402)).save(self.photos / "wide.png")
        args = (self.home, "Main")
        good, photo = {"tick": {"verdict": "match"}}, self.photos / "Main.png"
        self.draw(photo, (0, 0, 90, 90))
        for bad in (
            (photo, {"tick": "match"}, "checker", "builder", "abc1234"),
            (photo, {"tick": {"note": "fine"}}, "checker", "builder", "abc1234"),
            (photo, good, "checker", "builder", "nonsense"),
            (self.photos / "wide.png", good, "checker", "builder", "abc1234"),
        ):
            with self.assertRaises(SystemExit):
                tc.record(*args, *bad, {"1"})
        self.assertEqual(kept, [(self.home / f).read_bytes() for f in ("built/Main.jpg", "verdicts/Main.json")])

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

    def test_one_small_control_gone_from_a_full_size_screen_is_caught(self):
        big = (1206, 2622)
        for path in (self.home / "boards/Main.jpg", self.photos / "Main.png"):
            Image.open(path).resize(big).save(path)
        self.contract["states"]["Main"]["picture"] = tc.sha(self.home / "boards/Main.jpg")
        self.save()
        self.accept(tick="match")
        self.assertEqual(tc.gate_problems(self.home, {"1"}, self.photos), [])
        picture = Image.open(self.photos / "Main.png")
        ImageDraw.Draw(picture).rectangle((555, 1555, 644, 1644), fill=(255, 233, 63))  # 30 points square
        picture.save(self.photos / "Main.png")
        self.assertRefused("has changed since it was accepted", photos=self.photos)

    def test_the_watchs_own_clock_is_not_a_change(self):
        a, b = self.photos / "a.png", self.photos / "b.png"
        Image.new("RGB", (416, 496)).save(a)
        picture = Image.new("RGB", (416, 496))
        ImageDraw.Draw(picture).rectangle((320, 12, 395, 40), fill=(255, 255, 255))
        picture.save(b)
        self.assertEqual(tc.worst_square(a, b, "watch")[0], 0)
        self.assertGreater(tc.worst_square(a, b, "iphone")[0], tc.CHANGED)

    def test_check_refuses_a_slice_called_built_without_a_verdict(self):
        self.assertEqual(tc.check_problems(self.home, self.graph), [])
        # A part waiting to merge must not stop everybody else's tests.
        self.roadmap("branch", "designed")
        self.assertEqual(tc.check_problems(self.home, self.graph), [])
        self.roadmap("merged", "designed")
        self.assertIn("nobody has compared it", " ".join(tc.check_problems(self.home, self.graph)))
        self.accept(tick="match")
        self.assertEqual(tc.check_problems(self.home, self.graph), [])
        self.roadmap("live", "merged")
        self.assertIn("rosette", " ".join(tc.check_problems(self.home, self.graph)))

    def test_a_screen_not_yet_compared_stops_no_release_but_a_broken_contract_does(self):
        self.roadmap("live", "live")
        self.assertNotEqual(tc.check_problems(self.home, self.graph), [])
        self.assertEqual(tc.whole_problems(self.home, self.graph), [])
        for picture in (self.home / "boards").glob("*.jpg"):
            picture.unlink()
        self.assertNotEqual(tc.whole_problems(self.home, self.graph), [])

    def test_a_dropped_node_does_not_hide_the_rest_of_its_slice(self):
        self.contract["slices"]["1"].append("records")
        self.save()
        self.roadmap("live", "active")
        self.assertEqual(tc.check_problems(self.home, self.graph), [])
        self.roadmap("live", "out")
        self.assertIn("nobody has compared it", " ".join(tc.check_problems(self.home, self.graph)))

    def test_only_a_named_simulator_is_photographed(self):
        with self.assertRaises(SystemExit):
            tc.capture(self.home, "booted", "iphone", {"1"}, self.photos, 0)

    def photograph(self, simctl, device="iphone"):
        """`capture` with `simctl` for the simulator, and what it leaves in the Mac's own caches folder."""
        caches = self.home / "Library/Caches"
        caches.mkdir(parents=True)
        bundle = self.home / "Installed/Ironroad.app"
        bundle.mkdir(parents=True)
        (bundle / "Ironroad").write_text("the app")

        def phone(command, **_):
            if "get_app_container" in command:
                return subprocess.CompletedProcess(command, 0, f"{bundle}\n")
            return simctl(command)

        with mock.patch.dict(os.environ, HOME=str(self.home)), mock.patch.object(tc.subprocess, "run", phone):
            try:
                tc.capture(self.home, "0" * 8 + "-0000-0000-0000-" + "0" * 12, device, {"1"}, self.home / "out", 0)
            finally:
                self.assertEqual(list(caches.iterdir()), [])

    def test_a_photo_comes_by_a_file_on_the_macs_own_disk(self):
        used = []

        def simctl(command):
            if "screenshot" in command:
                used.append(Path(command[-1]))
                if command[-1] != "-":  # through the pipe simctl sends nothing, and says nothing
                    used[-1].write_bytes(b"a photo")
            return subprocess.CompletedProcess(command, 0, b"")

        self.photograph(simctl)
        self.assertEqual((self.home / "out/Main.png").read_bytes(), b"a photo")
        self.assertTrue(used[0].is_relative_to(self.home / "Library/Caches"), used)

    def test_every_photo_starts_with_nothing_kept(self):
        """Home shows the last Log it read, so what was open before would show in its photo."""
        phone = []  # what the simulator holds, in order
        self.contract["states"]["Home"] = self.contract["states"]["Main"]
        self.save()

        def simctl(command):
            if "uninstall" in command:
                phone.clear()
            if "install" in command:
                self.assertEqual((Path(command[-1]) / "Ironroad").read_text(), "the app")
                phone.append("installed")
            if "launch" in command:
                self.assertEqual(phone, ["installed"], "opened over what the last one left")
                phone.append(command[-1])
            if "screenshot" in command:
                Path(command[-1]).write_bytes(b"a photo")
            return subprocess.CompletedProcess(command, 0, "")

        self.photograph(simctl)
        self.assertEqual(phone, ["installed", "Home"])

    def test_an_ipads_photo_does_not_change_with_the_day(self):
        """An iPad writes the date beside its clock, so without one of its own every photo is old by morning."""
        told = []
        self.contract["states"]["Main"]["device"] = "ipad"
        self.save()

        def simctl(command):
            if "--time" in command:
                told.append(command[-1])
            if "screenshot" in command:
                Path(command[-1]).write_bytes(b"a photo")
            return subprocess.CompletedProcess(command, 0, "")

        self.photograph(simctl, "ipad")
        self.assertEqual([when[:16] for when in told], ["2026-12-28T18:04"])

    def test_a_photo_that_fails_leaves_nothing_behind(self):
        def simctl(command):
            if "screenshot" in command:
                Path(command[-1]).write_bytes(b"half a ph")
                raise subprocess.CalledProcessError(1, command)
            return subprocess.CompletedProcess(command, 0, b"")

        with self.assertRaises(subprocess.CalledProcessError):
            self.photograph(simctl)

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
