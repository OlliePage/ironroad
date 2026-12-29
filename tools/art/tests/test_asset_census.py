"""Focused source-census regressions; no live data, environment or native build."""

import hashlib
import importlib.util
import json
from pathlib import Path
import sqlite3
import unittest


MODULE_PATH = Path(__file__).resolve().parents[1] / "asset_census.py"
MODULE = None
if MODULE_PATH.exists():
    SPEC = importlib.util.spec_from_file_location("asset_census", MODULE_PATH)
    MODULE = importlib.util.module_from_spec(SPEC)
    SPEC.loader.exec_module(MODULE)


class AssetCensusTests(unittest.TestCase):
    def setUp(self):
        self.assertIsNotNone(MODULE, "asset_census query API is not implemented")

    def test_exercise_ids_are_opaque_and_duplicates_do_not_disappear(self):
        source = 'let assetNames = ["32HKJ34K": "ExerciseWalk", "a93618dd-a9e7": "ExerciseTwist"]'
        self.assertEqual(MODULE.exercise_mapping(source), {
            "32HKJ34K": "ExerciseWalk", "a93618dd-a9e7": "ExerciseTwist",
        })
        with self.assertRaises(ValueError):
            MODULE.exercise_mapping('["same": "ExerciseA", "same": "ExerciseB"]')

    def test_native_duplicate_names_remain_two_catalogue_entries(self):
        files = {
            "app/sources/A.xcassets/Shared.imageset/Contents.json": json.dumps({"images": [{"filename": "a.png"}]}).encode(),
            "app/sources/A.xcassets/Shared.imageset/a.png": b"a",
            "app/sources/B.xcassets/Shared.imageset/Contents.json": json.dumps({"images": [{"filename": "b.png"}]}).encode(),
            "app/sources/B.xcassets/Shared.imageset/b.png": b"b",
        }
        rows = MODULE.native_rows(files, files.__getitem__)
        self.assertEqual(len(rows), 2)
        self.assertEqual({row["asset_name"] for row in rows}, {"Shared"})
        broken = dict(files)
        del broken["app/sources/A.xcassets/Shared.imageset/a.png"]
        with self.assertRaises(ValueError):
            MODULE.native_rows(broken, broken.__getitem__)

    def test_bundled_sqlite_is_read_from_bytes_without_modifying_them(self):
        connection = sqlite3.connect(":memory:")
        connection.execute("CREATE TABLE item(id TEXT, position INT, name TEXT, kind TEXT, asset_name TEXT)")
        connection.execute("INSERT INTO item VALUES('b',2,'B','food','Shared')")
        connection.execute("INSERT INTO item VALUES('a',1,'A','food','Shared')")
        content = connection.serialize()
        connection.close()
        before = hashlib.sha256(content).hexdigest()
        self.assertEqual(MODULE.read_items(content), [
            {"id": "a", "position": 1, "name": "A", "kind": "food", "asset_name": "Shared"},
            {"id": "b", "position": 2, "name": "B", "kind": "food", "asset_name": "Shared"},
        ])
        self.assertEqual(hashlib.sha256(content).hexdigest(), before)

    def test_item_override_and_reuse_are_not_missing_art_orders(self):
        rows = MODULE.item_coverage([
            {"id": "a", "name": "A", "kind": "food", "asset_name": "obsolete"},
            {"id": "b", "name": "B", "kind": "food", "asset_name": "Shared"},
            {"id": "c", "name": "C", "kind": "food", "asset_name": "Missing"},
        ], {"Shared"}, {"a": "Shared"})
        self.assertEqual([(r["item_id"], r["native_present"], r["reuse_count"]) for r in rows],
                         [("a", True, 2), ("b", True, 2), ("c", False, 1)])

    def test_hash_mismatch_is_rejected_instead_of_becoming_approval(self):
        self.assertEqual(MODULE.verify_pin(lambda _: b"a", "image.png", hashlib.sha256(b"a").hexdigest()), 1)
        with self.assertRaises(ValueError):
            MODULE.verify_pin(lambda _: b"b", "image.png", hashlib.sha256(b"a").hexdigest())

    def test_held_and_unknown_native_are_distinct_from_selected_sources(self):
        statuses = {"held.png": "QA HOLD", "selected.png": "approved_source"}
        self.assertEqual(MODULE.classify_path("held.png", statuses), "QA HOLD")
        self.assertEqual(MODULE.classify_path("selected.png", statuses), "approved_source")
        self.assertEqual(MODULE.classify_path("app/sources/A.xcassets/New.imageset/a.png", statuses),
                         "native_derivative_approval_not_joined")
        self.assertEqual(MODULE.classify_path("design/authoring/x-provenance/source-tree/a.png", statuses),
                         "archival_source")

    def test_csv_sorting_and_serialisation_are_deterministic(self):
        rows = [{"path": "b", "value": 2}, {"path": "a", "value": 1}]
        self.assertEqual(MODULE.csv_bytes(rows, ["path", "value"]), b"path,value\na,1\nb,2\n")
        self.assertEqual(MODULE.compare_outputs({"a": b"same", "b": b"new"},
                                                {"a": b"same", "b": b"old"}), ["b"])

    def test_new_media_formats_are_not_silently_lost_to_the_old_scope(self):
        self.assertTrue(callable(getattr(MODULE, "is_media", None)), "current-media classification is not implemented")
        for path in ("capture.JPG", "proof.usdz", "comparison.pdf", "future.jpeg", "sound.wav"):
            self.assertTrue(MODULE.is_media(path), path)
        self.assertFalse(MODULE.is_media("Source.swift"))


if __name__ == "__main__":
    unittest.main()
