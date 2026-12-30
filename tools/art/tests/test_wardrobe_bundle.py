"""Exercise optional packaging and mode changes against disposable build products."""

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import wardrobe_bundle as bundle  # noqa: E402
import wardrobe_delivery as delivery  # noqa: E402


class WardrobeBundleTests(unittest.TestCase):
    def test_origin_must_be_an_absolute_unadorned_https_url(self):
        url = "https://art.example.test:8443/ironroad/"
        self.assertEqual(bundle.origin_bytes(url), url.encode())
        for url in ("http://art.example.test", "//art.example.test", "https:///art",
                    "https://art.example.test?", "https://art.example.test#",
                    "https://user@art.example.test", "https://art.example.test:bad",
                    "https://art.example.test :443", "https://art.example.test/\n",
                    " https://art.example.test", "https://art.example.test\\test",
                    "https://art.example.test/%0a", "https://[::1]junk", "https://{bad}"):
            with self.subTest(url=url), self.assertRaises(ValueError):
                bundle.origin_bytes(url)

    def test_phone_mode_switches_replace_only_the_body_folder_and_metadata(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            app = root / "Ironroad.app"
            app.mkdir()
            (app / "RestSeated.png").write_bytes(b"fallback painting")
            phase = Path(bundle.__file__).with_name("wardrobe-bundle.sh")
            settings = dict(os.environ, TARGET_BUILD_DIR=str(root), TARGET_TEMP_DIR=str(root),
                            FULL_PRODUCT_NAME=app.name, UNLOCALIZED_RESOURCES_FOLDER_PATH=app.name,
                            IRONROAD_WARDROBE_PYTHON=sys.executable)
            source = delivery.body.ART
            book = (source / "book.json").read_bytes()
            full = {p.relative_to(source) for p in source.glob("*/*.png")}
            url = "https://art.example.test/v1"
            for origin in ("", url, "", url):
                with self.subTest(origin=origin):
                    subprocess.run(["/bin/bash", phase, "phone"],
                                   env=dict(settings, IRONROAD_WARDROBE_BASE_URL=origin), check=True,
                                   stdout=subprocess.PIPE)
                    installed = app / "own-body"
                    self.assertEqual((installed / "book.json").read_bytes(), book)
                    self.assertEqual((app / "RestSeated.png").read_bytes(), b"fallback painting")
                    paths = {p.relative_to(installed) for p in installed.glob("*/*.png")}
                    index = app / "wardrobe.json"
                    marker = app / "wardrobe-origin.txt"
                    if origin:
                        self.assertEqual(marker.read_bytes(), url.encode())
                        entries = json.loads(index.read_bytes())["files"]
                        self.assertEqual(paths, {Path(p) for p, entry in entries.items() if "item" not in entry})
                        self.assertLess(paths, full)
                        stale = next(iter(full - paths))
                        (installed / stale).write_bytes(b"stale wearable")
                    else:
                        self.assertFalse(index.exists())
                        self.assertFalse(marker.exists())
                        self.assertEqual(paths, full)
            previous_index = (app / "wardrobe.json").read_bytes()
            invalid = subprocess.run(["/bin/bash", phase, "phone"], capture_output=True,
                                     env=dict(settings, IRONROAD_WARDROBE_BASE_URL=url + "?secret"))
            self.assertNotEqual(invalid.returncode, 0)
            self.assertIn(b"absolute HTTPS URL", invalid.stderr)
            self.assertNotIn(b"secret", invalid.stderr)
            self.assertEqual((app / "wardrobe.json").read_bytes(), previous_index)
            self.assertEqual((app / "wardrobe-origin.txt").read_bytes(), url.encode())
            self.assertEqual({p.relative_to(source) for p in source.glob("*/*.png")}, full)
            self.assertEqual((source / "book.json").read_bytes(), book)

    def test_refuses_to_sync_a_symlinked_build_destination(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            app = root / "Ironroad.app"
            app.mkdir()
            outside = root / "unrelated"
            outside.mkdir()
            keep = outside / "evidence"
            keep.write_text("keep")
            (app / "own-body").symlink_to(outside, target_is_directory=True)
            phase = Path(bundle.__file__).with_name("wardrobe-bundle.sh")
            result = subprocess.run(
                ["/bin/bash", phase, "phone"],
                env=dict(os.environ, TARGET_BUILD_DIR=str(root), TARGET_TEMP_DIR=str(root),
                         FULL_PRODUCT_NAME=app.name, UNLOCALIZED_RESOURCES_FOLDER_PATH=app.name,
                         IRONROAD_WARDROBE_BASE_URL=""),
                capture_output=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn(b"own-body", result.stderr)
            self.assertEqual(keep.read_text(), "keep")
