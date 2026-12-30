"""Catalogue and approval checks. The full renderer runs with wardrobe.py verify."""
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
        self.assertEqual(len(batch), 18)
        self.assertEqual(sum(j["count"] for j in batch), 130)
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

    def test_no_made_up_slots_and_no_implicit_cape_support(self):
        for item in ("no_such_item", "../a", "plate_helm"):
            with self.assertRaises(ValueError):
                shop.plan(item, "leather_jerkin")
        _, names = shop.plan("belted_plaid", "tattered_cape")
        self.assertEqual(names, ["TrainRideTurn"])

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
