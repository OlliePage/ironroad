"""Check the same twelve poses and head socket for the whole rowing wardrobe."""
import sys
import unittest
from pathlib import Path

from PIL import Image, ImageChops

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
                        # Above the ears the silhouette must match exactly.
                        # A raised collar may add pixels beside the jaw, but
                        # every opaque head pixel must survive the swap.
                        bare = head.getchannel("A")
                        worn = shirt.crop(rect).getchannel("A")
                        crown = (0, 0, width, 32)
                        self.assertIsNone(ImageChops.difference(bare, worn).crop(crown).getbbox(), (item, level, index))
                        self.assertIsNone(ImageChops.subtract(bare, worn).getbbox(), (item, level, index))

    def test_arm_covers_armhole_and_connects_to_the_handle(self):
        # Landmarks on the dressed sheet, independent of the generator.
        # The former near arm exposed the centre of the cuirass socket and
        # left the deltoid above its rim, even though every head test passed.
        poses = [
            (0, (466, 234), (410, 257), (342, 250)),
            (4, (550, 237), (504, 277), (442, 250)),
            (7, (565, 241), (563, 302), (515, 253)),
            (10, (529, 234), (475, 262), (408, 277)),
        ]
        root = shop.ART / "TrainRowStroke"
        for stage in ("01", "20"):
            with Image.open(root / f"arm-{stage}.png") as arm:
                alpha = arm.getchannel("A")
                for i, socket, elbow, grip in poses:
                    x, y = socket
                    offset = i * (arm.width // 12)
                    x += offset
                    self.assertGreater(alpha.crop((x-10, y-10, x+11, y+11)).getextrema()[0], 127, (stage, i))
                    for (x0, y0), (x1, y1) in ((socket, elbow), (elbow, grip)):
                        for step in range(65):
                            x = offset + round(x0 + (x1-x0) * step / 64)
                            y = round(y0 + (y1-y0) * step / 64)
                            self.assertGreater(alpha.getpixel((x, y)), 127, (stage, i, x, y))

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
