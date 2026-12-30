"""Optional full import test, using the locked Node dependencies in docs/art/wardrobe.md."""
import os
from pathlib import Path
import shutil
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import wardrobe as shop  # noqa: E402


@unittest.skipUnless(os.environ.get("IRONROAD_TEST_WARDROBE") == "1", "needs the wardrobe renderer")
class Import(unittest.TestCase):
    def test_review_failure_retry_and_rebuild(self):
        item = "fellrunners_vest"
        example = shop.SOURCE / "examples" / item
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            art = root / "art"
            source = root / "source"
            shutil.copytree(shop.ART, art)
            shutil.copytree(shop.SOURCE, source, ignore=shutil.ignore_patterns("examples"))
            with patch.object(shop, "ART", art), patch.object(shop, "SOURCE", source):
                # This remains a new-item test once the example is in the game.
                if (source / "items" / item).is_dir():
                    draft = shop.book()
                    for job in shop.jobs(draft, item, "leather_jerkin"):
                        (art / job["picture"] / job["file"]).unlink()
                    for layers in draft["pictures"].values():
                        for layer in layers:
                            if item in layer.get("items", []):
                                layer["items"].remove(item)
                    (art / "book.json").write_text(shop.describe_book(draft))
                    shutil.rmtree(source / "items" / item)
                previous = (art / "book.json").read_bytes()
                before = shop.pngs(art)
                (root / "rejected").mkdir()
                (root / "approved").mkdir()
                code = shop.build(example, root / "preview")
                self.assertTrue((root / "preview/review.html").is_file())
                with patch.object(shop.body, "problems", return_value=["Rejected"]):
                    with self.assertRaisesRegex(ValueError, "Rejected"):
                        shop.install(example, code, root / "rejected")
                self.assertEqual((art / "book.json").read_bytes(), previous)
                self.assertEqual(shop.pngs(art), before)
                self.assertFalse((source / "items" / item).exists())
                shop.install(example, code, root / "approved")
                self.assertEqual(shop.pngs(art) - before, shop.pngs(root / "preview"))
                self.assertTrue((source / "items" / item / "fit.json").exists())
                with self.assertRaisesRegex(ValueError, "already exists"):
                    shop.install(example, code, root)
                shop.verify(root / "rebuild")


if __name__ == "__main__":
    unittest.main()
