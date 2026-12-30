"""Keep inventory and rest previews tied to the same art that the app can load."""
import json
from pathlib import Path
import sys
import unittest

from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import item_gallery as gallery  # noqa: E402


class GalleryTests(unittest.TestCase):
    def test_registered_retired_and_outside_items_have_pictures(self):
        index = gallery.generate()
        self.assertTrue(gallery.GALLERY.read_text() == index, "Refresh the gallery after the audit")
        data = json.loads(index.split("const catalogue = ", 1)[1].strip().removesuffix(";"))
        for row in data["rows"]:
            if row.get("asset") and row["group"] != "retired":
                self.assertTrue(row["phone"] and row["watch"], row["id"])
            else:
                self.assertTrue(row["art"], row["id"])
                self.assertTrue(row["art"][0]["src"].endswith(".png"))
        self.assertEqual(len(data["rest"]), 4)

    def test_valley_and_weight_resolutions(self):
        root = gallery.ROOT / "app/sources"
        ios = root / "iOS/TrainAssets.xcassets"
        for shape, minimum, bar, dumbbells in (
            ("Tall", (1024, 1536), (155, 36), (115, 37)),
            ("Wide", (1536, 1024), (167, 39), (126, 40)),
        ):
            source = gallery.ROOT / "design/concepts/train/rest-valley" / (shape.lower() + ".png")
            folder = ios if shape == "Wide" else root / "Shared/TrainRoad.xcassets"
            name = "RestRoad" + shape + "Valley"
            asset = folder / (name + ".imageset") / (name + ".png")
            self.assertTrue(source.read_bytes() == asset.read_bytes(), name)
            with Image.open(asset) as picture:
                self.assertGreaterEqual(picture.width, minimum[0])
                self.assertGreaterEqual(picture.height, minimum[1])
            for suffix, dimensions in (("Barbell", bar), ("Dumbbells", dumbbells)):
                piece = "RestRoad" + shape + suffix
                with Image.open(ios / (piece + ".imageset") / (piece + ".png")) as strip:
                    self.assertEqual(strip.size, (dimensions[0] * 6, dimensions[1] * 6 * 9))
