"""The hills, road, river and milestone keep their full detail on the way to both apps."""
import json
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import train_run_assets as art  # noqa: E402


class Scenery(unittest.TestCase):
    def test_shared_catalogue_matches_the_four_paintings(self):
        for name, source in art.PICTURES.items():
            if source not in art.SCENERY:
                continue
            with self.subTest(name=name):
                folder = art.OUT / f"{name}.imageset"
                contents = json.loads((folder / "Contents.json").read_text())
                entry, = contents["images"]
                self.assertEqual(entry["idiom"], "universal")
                with art.Image.open(art.ART / f"{source}.png") as original, art.Image.open(folder / entry["filename"]) as shipped:
                    art.check_scenery(source, shipped)
                    self.assertEqual(original.size, shipped.size)
                    self.assertTrue(original.convert("RGBA").tobytes() == shipped.convert("RGBA").tobytes(),
                                    f"Run train_run_assets.py --scenery-only to update {name}")

    def test_a_squashed_landscape_or_an_uncut_milestone_is_rejected(self):
        with self.assertRaisesRegex(ValueError, "ground.png"):
            art.check_scenery("ground", art.Image.new("RGBA", (1608, 66)))
        with self.assertRaisesRegex(ValueError, "transparent"):
            art.check_scenery("stone", art.Image.new("RGB", (360, 504)))


if __name__ == "__main__":
    unittest.main()
