"""Prove the packaged data can supply the app's chosen layers, including offline."""
import hashlib
import json
import os
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import wardrobe_delivery as delivery  # noqa: E402


class WardrobeDelivery(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        tmp = tempfile.TemporaryDirectory()
        cls.addClassCleanup(tmp.cleanup)
        cls.root = Path(tmp.name)
        cls.package = cls.root / "export"
        cls.local = cls.package / "local"
        cls.remote = cls.package / "remote"
        cls.source = delivery.body.ART
        cls.version = delivery.export(cls.source, cls.package)

    def test_every_promised_layer_round_trips_and_only_equipment_leaves_the_bundle(self):
        book = (self.local / "own-body/book.json").read_bytes()
        self.assertEqual(book, (self.source / "book.json").read_bytes())
        catalog = (self.local / "wardrobe.json").read_bytes()
        self.assertEqual(self.version, hashlib.sha256(catalog).hexdigest())
        self.assertEqual((self.remote / f"catalogues/{self.version}.json").read_bytes(), catalog)
        index = json.loads(catalog)
        self.assertEqual(index["schema"], 1)
        self.assertEqual(index["bookSHA256"], hashlib.sha256(book).hexdigest())
        paths = {p.relative_to(self.source).as_posix() for p in self.source.glob("*/*.png")}
        self.assertEqual(set(index["files"]), paths)
        objects = set()
        for path, info in index["files"].items():
            bundled = self.local / "own-body" / path
            if "item" in info:
                self.assertFalse(bundled.exists())
                self.assertIn("-" + info["item"], path)
                item = self.remote / "objects" / (info["sha256"] + ".png")
                objects.add(item)
            else:
                item = bundled
            data = item.read_bytes()
            self.assertEqual((self.source / path).read_bytes(), data)
            self.assertEqual(info["bytes"], len(data))
            self.assertEqual(info["sha256"], hashlib.sha256(data).hexdigest())
        self.assertEqual(objects, set((self.remote / "objects").glob("*")))

    def test_watch_only_fetches_the_selected_fit_and_rejects_damaged_cached_data(self):
        cache = self.root / "cache"
        cache.mkdir()
        selection = dict(device="watch", poses=["RestRoadTallSitting"], items=["plate_cuirass"],
                         levels={"back": 99, "chest": 99, "core": 99}, cache=cache)
        plan = delivery.plan(self.local, **selection)
        path, = plan["downloads"]
        self.assertEqual(plan["bytes"], (self.remote / path).stat().st_size)
        self.assertEqual((self.remote / path).read_bytes(),
                         (self.source / "RestRoadTallSitting/chestpiece-plate_cuirass-20.png").read_bytes())
        cached = cache / path
        cached.parent.mkdir()
        cached.write_bytes(b"x" * plan["bytes"])
        self.assertEqual(plan, delivery.plan(self.local, **selection))
        cached.write_bytes((self.remote / path).read_bytes())
        self.assertEqual(delivery.plan(self.local, **selection), {"bytes": 0, "downloads": []})
        selection["levels"] = {}
        self.assertNotEqual(plan["downloads"], delivery.plan(self.local, **selection)["downloads"])
        selection["poses"] = ["RestRoadWideStanding"]
        with self.assertRaisesRegex(ValueError, "watch"):
            delivery.plan(self.local, **selection)

    def test_an_empty_outfit_needs_no_network_and_a_conflicting_slot_is_rejected(self):
        self.assertEqual(delivery.plan(self.local)["downloads"], [])
        with self.assertRaisesRegex(ValueError, "body"):
            delivery.plan(self.local, items=["leather_jerkin", "plate_cuirass"])

    def test_mismatched_book_and_existing_destination_are_refused(self):
        with self.assertRaises(FileExistsError):
            delivery.export(self.source, self.package)
        broken = self.root / "broken"
        (broken / "own-body").mkdir(parents=True)
        (broken / "own-body/book.json").write_text("{}")
        (broken / "wardrobe.json").write_bytes((self.local / "wardrobe.json").read_bytes())
        with self.assertRaisesRegex(ValueError, "book"):
            delivery.plan(broken)

    def test_duplicate_and_unsafe_layer_names_never_create_a_package(self):
        bad = self.root / "malformed"
        bad.mkdir()
        target = self.root / "unpublished"
        for name, error in (("same", "Duplicate"), ("../other", "Invalid name")):
            data = {"pictures": {"TrainRideTurn": [{"name": "same"}, {"name": name}]}}
            (bad / "book.json").write_text(json.dumps(data))
            with self.assertRaisesRegex(ValueError, error):
                delivery.export(bad, target)
            self.assertFalse(target.exists())

    def test_watch_export_refuses_uncompiled_phone_drawings(self):
        target = self.root / "wrong-platform"
        with self.assertRaisesRegex(ValueError, "Watch"):
            delivery.export(self.source, target, watch=True)
        self.assertFalse(target.exists())

    @unittest.skipUnless(os.environ.get("IRONROAD_WATCH_BODY"), "needs the host compiler's own-body folder")
    def test_the_watch_build_has_a_distinct_index_and_only_its_own_rest_pose(self):
        source = Path(os.environ["IRONROAD_WATCH_BODY"])
        wrist = self.root / "watch"
        version = delivery.export(source, wrist, watch=True)
        self.assertNotEqual(version, self.version)
        local = wrist / "local"
        index = json.loads((local / "wardrobe.json").read_bytes())
        raw = (source / "book.json").read_bytes()
        self.assertEqual((local / "own-body/book.json").read_bytes(), raw)
        self.assertEqual(index["bookSHA256"], hashlib.sha256(raw).hexdigest())
        rest = {p.split("/")[0] for p in index["files"] if p.startswith("RestRoad")}
        self.assertEqual(rest, {"RestRoadTallSitting"})
        self.assertEqual(set(index["files"]), {p.relative_to(source).as_posix() for p in source.glob("*/*.png")})
        for path, entry in index["files"].items():
            self.assertEqual(entry["sha256"], hashlib.sha256((source / path).read_bytes()).hexdigest())
        plan = delivery.plan(local, device="watch", items=["plate_cuirass"])
        self.assertGreater(plan["bytes"], 0)
        self.assertEqual(delivery.plan(local, device="watch", items=["plate_cuirass"],
                                       cache=wrist / "remote")["bytes"], 0)
