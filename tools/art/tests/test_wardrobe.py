"""Catalogue and approval checks. The full renderer runs with wardrobe.py verify."""
import csv
import io
import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import wardrobe as shop  # noqa: E402


class Wardrobe(unittest.TestCase):
    def test_whole_figure_keeps_the_ground_and_yields_to_each_visible_item(self):
        book = shop.book()
        pictures, fits = book["pictures"], book.get("sharedFits", {})
        for pose in ("TrainRunPaused", "RestRoadTallStanding", "RestRoadWideStanding"):
            layers = pictures[pose]
            ground = ["ground.png"] if pose.startswith("Rest") else []
            for level in (1, 20, 40, 60, 80, 99):
                levels = dict.fromkeys(shop.body.SKILLS, level)
                plain = shop.body.files(layers, levels, {})
                self.assertEqual(plain, ground + [f"whole-{shop.body.stage(level):02}.png"])
                self.assertEqual(plain, shop.body.files(layers, levels, {"ring": "lotus_ring"}))
                for item, slot in shop.SLOTS.items():
                    dressed = shop.body.files(layers, levels, {slot: item}, fits)
                    self.assertFalse(any(name.startswith("whole-") for name in dressed))
                    self.assertTrue(any(fits.get(item, item) in name for name in dressed), (pose, level, item))

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)

    def test_new_top_covers_every_group_and_preserves_the_original(self):
        original = shop.book()
        draft, pictures = shop.plan("fellrunners_vest", "leather_jerkin")
        self.assertEqual(set(pictures), set(original["pictures"]))
        self.assertEqual(shop.book(), original)
        batch = shop.jobs(draft, "fellrunners_vest", "leather_jerkin")
        self.assertEqual(len(batch), 26)
        self.assertEqual(sum(j["count"] for j in batch), 138)
        self.assertEqual(json.loads(shop.describe_book(draft)), draft)
        for name in pictures:
            layers = draft["pictures"][name]
            chosen = shop.body.files(layers, {}, {"body": "fellrunners_vest"})
            self.assertTrue(any("fellrunners_vest" in file for file in chosen))
            self.assertFalse(any("torso-" in file for file in chosen))

    def test_greaves_need_a_belt_and_both_legs_on_both_sides(self):
        draft, _ = shop.plan("blackiron_greaves", "plate_greaves")
        jobs = shop.jobs(draft, "blackiron_greaves", "plate_greaves")
        self.assertEqual({j["layer"] for j in jobs if j["picture"] == "TrainRideTurn"},
                         {"far-shin", "near-shin", "far-breeches", "near-breeches", "belt"})

    def test_no_made_up_slots_and_capes_in_every_pose(self):
        for item in ("no_such_item", "../a", "plate_helm"):
            with self.assertRaises(ValueError):
                shop.plan(item, "leather_jerkin")
        _, names = shop.plan("belted_plaid", "tattered_cape")
        self.assertEqual(set(names), set(shop.body.DRAWINGS))

    def test_every_wearable_has_all_its_strips_and_the_report_is_current(self):
        with patch("sys.stdout", new_callable=io.StringIO) as report:
            shop.coverage()
            text = report.getvalue()
        header, *rows = csv.reader(io.StringIO(text))
        self.assertEqual(set(header[2:]), set(shop.body.DRAWINGS))
        self.assertEqual({r[0] for r in rows}, set(shop.SLOTS))
        self.assertGreaterEqual(len(rows), 66)
        for row in rows:
            self.assertEqual(row[2:], ["drawn"] * len(shop.body.DRAWINGS), row[0])
        self.assertEqual(text, (shop.body.ROOT / "docs/art/wardrobe-coverage.csv").read_text())

    def test_partial_pairs_and_missing_sizes_do_not_count(self):
        name = "TrainRideTurn"
        layers = shop.book()["pictures"][name]
        files = set(shop.body.promised(layers))
        files.remove("chestpiece-abbey_robe-08.png")
        self.assertEqual(shop.wardrobe_coverage.coverage_cell(name, layers, "abbey_robe", "body", files), "needs art")
        near = [l for l in layers if l["name"] != "far-gloves"]
        self.assertEqual(shop.wardrobe_coverage.coverage_cell(name, near, "abbey_handwraps", "hands", files), "needs art")
        shorts = [l for l in layers if not l["name"].endswith("-shin")]
        cell = shop.wardrobe_coverage.coverage_cell
        self.assertEqual(cell(name, shorts, "chain_leggings", "legs", files, "plate_greaves"), "needs art")
        self.assertEqual(cell(name, shorts, "heather_kilt", "legs", files, "leather_leggings"), "drawn")

    def test_sash_wraps_over_belt_instead_of_hanging_from_shoulders(self):
        for layers in shop.book()["pictures"].values():
            files = shop.body.files(layers, {}, {"cape": "ironbelly_sash", "legs": "plate_greaves"})
            belt = next(i for i, file in enumerate(files) if file.startswith("belt-"))
            self.assertEqual(files[belt+1], "sash-ironbelly_sash.png")
            self.assertFalse(any(file.startswith("mantle-") for file in files))

    def test_cloth_folds_instead_of_only_turning_at_a_pivot(self):
        # Translation and rotation preserve projected area apart from slight
        # edge rounding. A folding hem exposes and hides fabric as it moves.
        for pose in ("TrainRideTurn", "TrainRunStride", "TrainWalkStride", "TrainRowStroke"):
            layers = shop.book()["pictures"][pose]
            cloth = [layer for layer in layers if layer["name"] in ("linen", "mantle")]
            for file in shop.body.promised(cloth):
                with self.subTest(pose=pose, file=file), Image.open(shop.ART / pose / file) as strip:
                    alpha = strip.getchannel("A")
                    width = strip.width // shop.body.DRAWINGS[pose]
                    areas = []
                    for x in range(0, strip.width, width):
                        frame = alpha.crop((x, 0, x + width, strip.height))
                        areas.append(sum(frame.histogram()[128:]))
                    self.assertGreater(min(areas), 0)
                    self.assertGreater(max(areas) - min(areas), max(areas) * 0.01)

    def test_full_capes_trail_below_the_wrap_throughout_the_stride(self):
        for pose in ("TrainRunStride", "TrainWalkStride"):
            layers = shop.book()["pictures"][pose]
            capes = shop.body.promised([layer for layer in layers if layer["name"] == "mantle"])
            with Image.open(shop.ART / pose / "linen.png") as wrap:
                width = wrap.width // shop.body.DRAWINGS[pose]
                linen = wrap.getchannel("A")
                for file in capes:
                    with self.subTest(pose=pose, file=file), Image.open(shop.ART / pose / file) as strip:
                        cloth = strip.getchannel("A")
                        for x in range(0, wrap.width, width):
                            box = (x, 0, x + width, wrap.height)
                            self.assertGreater(cloth.crop(box).getbbox()[3], linen.crop(box).getbbox()[3])

    def test_one_correction_only_changes_the_named_pose_and_build(self):
        draft, _ = shop.plan("fellrunners_vest", "leather_jerkin")
        corrections = self.root / "corrections/TrainRideTurn/chestpiece-fellrunners_vest-01"
        corrections.mkdir(parents=True)
        target = corrections / "02.png"
        target.touch()
        batch = shop.jobs(draft, "fellrunners_vest", "leather_jerkin", self.root)
        self.assertEqual([j["fixes"] for j in batch if j["fixes"]], [{1: str(target)}])
        target.rename(corrections / "09.png")
        with self.assertRaisesRegex(ValueError, "Unknown correction"):
            shop.jobs(draft, "fellrunners_vest", "leather_jerkin", self.root)

    def test_blank_clipped_and_detached_frames_are_blocked(self):
        reference = self.root / "reference"
        (reference / "Test").mkdir(parents=True)
        (self.root / "Test").mkdir()
        job = dict(picture="Test", file="hat-new.png", width=20, height=20, count=2)
        image = Image.new("RGBA", (40, 20))
        image.paste("red", (5, 5, 10, 10))
        image.paste("red", (25, 5, 30, 10))
        image.save(reference / "Test/hat-old.png")
        with patch.object(shop, "ART", reference):
            for reason, x in (("Empty", None), ("Clipped", 20), ("Detached", 35)):
                bad = image.copy()
                bad.paste((0, 0, 0, 0), (20, 0, 40, 20))
                if x:
                    bad.paste("blue", (x, 6, x + 3, 10))
                bad.save(self.root / "Test/hat-new.png")
                with self.assertRaisesRegex(ValueError, f"{reason}.*frame 2"):
                    shop.check_strips([job], self.root, "new", "old")

    def test_extract_keeps_margins_and_never_overwrites_a_redraw(self):
        sheet = self.root / "Test/hat-new.png"
        sheet.parent.mkdir()
        image = Image.new("RGBA", (40, 20))
        image.paste("red", (23, 6, 30, 15))
        image.save(sheet)
        job = dict(picture="Test", file=sheet.name, width=20, height=20, count=2)
        with patch.object(shop, "read_source", return_value=("new", "old", {}, [job])):
            with self.assertRaisesRegex(ValueError, "Unknown sheet"):
                shop.extract(self.root, sheet, 0)
            with patch("builtins.print"):
                shop.extract(self.root, sheet, 2)
            with Image.open(self.root / "corrections/Test/hat-new/02.png") as correction:
                self.assertEqual(correction.size, (20, 20))
                self.assertEqual(correction.getbbox(), (3, 6, 10, 15))
            with self.assertRaises(FileExistsError):
                shop.extract(self.root, sheet, 2)

    def test_install_refuses_a_stale_review_before_writing(self):
        (self.root / "fit.json").write_text("{}")
        with patch.object(shop, "read_source", return_value=("test_vest", "leather_jerkin", {}, [])), \
                patch.object(shop, "build", return_value="changed"), patch.object(shop, "write_new") as write:
            with self.assertRaisesRegex(ValueError, "Review has changed"):
                shop.install(self.root, "old", self.root)
            write.assert_not_called()


if __name__ == "__main__":
    unittest.main()
