"""Check the same twelve poses and head socket for the whole rowing wardrobe."""
import sys
import unittest
from pathlib import Path

from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import wardrobe as shop  # noqa: E402


class Rowers(unittest.TestCase):
    def test_each_chest_keeps_the_travellers_head(self):
        # The book hides the base torso when you put on a top. A perfectly
        # valid, non-empty strip can therefore leave a cap floating in space.
        root = shop.ART / "TrainRowStroke"
        layers = shop.book()["pictures"][root.name]
        tops = next(layer["items"] for layer in layers if layer["name"] == "chestpiece")
        count = shop.body.DRAWINGS[root.name]
        for level in (1, 99):
            levels = dict.fromkeys(shop.body.SKILLS, level)
            plain = next(p for p in shop.body.files(layers, levels, {}) if p.startswith("torso-"))
            with Image.open(root / plain) as base:
                width = base.width // count
                heads = []
                for index in range(count):
                    x = index * width
                    _, top, _, _ = base.getchannel("A").crop((x, 0, x + width, base.height)).getbbox()
                    rect = (x, top, x + width, top + 48)
                    heads.append((rect, base.crop(rect)))
            for item in tops:
                fitted = shop.body.files(layers, levels, {"body": item})
                self.assertNotIn(plain, fitted)
                with Image.open(root / next(p for p in fitted if p.startswith("chestpiece-"))) as shirt:
                    for index, (rect, head) in enumerate(heads):
                        # Directional skin lighting may change the colour, never
                        # the silhouette or the seat-to-eye distance.
                        self.assertTrue(head.getchannel("A").tobytes() == shirt.crop(rect).getchannel("A").tobytes(),
                                        (item, level, index))

    def test_the_black_boat_and_traveller_move_at_the_same_registration(self):
        folder = shop.body.ROOT / "app/sources/Shared/TrainRunAssets.xcassets"
        count = shop.body.DRAWINGS["TrainRowStroke"]
        for name in ("TrainTravellerStroke", "TrainRookStroke"):
            with Image.open(folder / f"{name}.imageset" / f"{name}.png") as strip:
                self.assertEqual(strip.size, tuple(n * 3 for n in shop.body.stand_in("TrainRowStroke").size))
                width = strip.width // count
                poses = set()
                for i in range(count):
                    frame = strip.crop((i * width, 0, (i + 1) * width, strip.height))
                    head = frame.crop((0, 0, width, 105)).getchannel("A")
                    self.assertIsNotNone(head.getbbox(), (name, i))
                    poses.add(head.tobytes())
                self.assertGreaterEqual(len(poses), 8, name)
