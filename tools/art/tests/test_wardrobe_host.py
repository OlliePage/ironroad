"""Prove static host staging is complete, immutable and fail-closed."""
import hashlib
import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import wardrobe_delivery as delivery  # noqa: E402
import wardrobe_host as host  # noqa: E402


class WardrobeHost(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        temp = tempfile.TemporaryDirectory()
        cls.addClassCleanup(temp.cleanup)
        cls.root = Path(temp.name).resolve()
        cls.phone = cls.root / "phone"
        cls.watch = cls.root / "watch"
        delivery.export(delivery.body.ART, cls.phone)
        # The client contract is per-export, so a second exact book is a valid
        # fixture for shared-digest and union behaviour without compiling an app.
        delivery.export(delivery.body.ART, cls.watch)

    def test_stage_is_complete_and_verification_is_read_only(self):
        output = self.root / "host"
        summary = host.stage(self.phone, self.watch, output)
        self.assertGreater(summary["catalogues"], 0)
        self.assertEqual(host.verify(output, self.phone, self.watch), {
            "ok": True,
            "clients": {
                "phone": {"ok": True, "missing": [], "corrupt": []},
                "watch": {"ok": True, "missing": [], "corrupt": []},
            },
        })
        for file in output.rglob("*"):
            if file.is_file():
                self.assertEqual(file.read_bytes(), (self.phone / "remote" / file.relative_to(output)).read_bytes())
        self.assertEqual(host.verify(output, self.phone, self.watch)["ok"], True)

    def test_previous_generation_objects_and_catalogues_are_retained(self):
        previous = self.root / "previous"
        previous.mkdir()
        digest = hashlib.sha256(b"old supported client object").hexdigest()
        (previous / "objects").mkdir()
        (previous / "objects" / f"{digest}.png").write_bytes(b"old supported client object")
        old_index = json.dumps({"schema": 1, "files": {}}, sort_keys=True, separators=(",", ":")).encode()
        version = hashlib.sha256(old_index).hexdigest()
        (previous / "catalogues").mkdir()
        (previous / "catalogues" / f"{version}.json").write_bytes(old_index)
        output = self.root / "with-previous"
        host.stage(self.phone, self.watch, output, previous)
        self.assertEqual((output / "objects" / f"{digest}.png").read_bytes(), b"old supported client object")
        self.assertEqual((output / "catalogues" / f"{version}.json").read_bytes(), old_index)

    def test_corrupt_source_aborts_without_partial_output(self):
        damaged = self.root / "damaged"
        import shutil
        shutil.copytree(self.watch, damaged)
        object_path = next((damaged / "remote/objects").glob("*.png"))
        object_path.write_bytes(b"corrupt")
        output = self.root / "never-published"
        with self.assertRaisesRegex(ValueError, "Corrupt object"):
            host.stage(self.phone, damaged, output)
        self.assertFalse(output.exists())
        self.assertEqual(list(self.root.glob(".wardrobe-host-*")), [])

    def test_existing_output_and_symlink_inputs_are_refused(self):
        output = self.root / "exists"
        output.mkdir()
        with self.assertRaisesRegex(ValueError, "Output already exists"):
            host.stage(self.phone, self.watch, output)
        link = self.root / "linked-remote"
        link.symlink_to(self.phone / "remote", target_is_directory=True)
        with self.assertRaisesRegex(ValueError, "Symlink path component refused"):
            host.read_remote(link)

    def test_symlink_ancestor_and_concurrent_output_claim_are_refused(self):
        alias = self.root / "alias"
        alias.symlink_to(self.root, target_is_directory=True)
        with self.assertRaisesRegex(ValueError, "Symlink path component refused"):
            host.read_remote(alias / "phone/remote")
        output = self.root / "claimed"
        (self.root / ".claimed.wardrobe-host-lock").mkdir()
        with self.assertRaisesRegex(ValueError, "owns output lock"):
            host.stage(self.phone, self.watch, output)
        self.assertFalse(output.exists())

    def test_corrupt_bundled_base_layer_is_rejected(self):
        damaged = self.root / "bad-base"
        import shutil
        shutil.copytree(self.phone, damaged)
        index = json.loads((damaged / "local/wardrobe.json").read_bytes())
        logical = next(path for path, info in index["files"].items() if "item" not in info)
        (damaged / "local/own-body" / logical).write_bytes(b"changed base bytes")
        with self.assertRaisesRegex(ValueError, "corrupt base layer"):
            host.stage(damaged, self.watch, self.root / "bad-base-output")

    def test_verify_reports_missing_and_corrupt_assets(self):
        output = self.root / "incomplete"
        host.stage(self.phone, self.watch, output)
        object_path = next((output / "objects").glob("*.png"))
        expected = (self.phone / "remote" / object_path.relative_to(output)).read_bytes()
        object_path.write_bytes(b"damaged staged bytes")
        report = host.verify(output, self.phone, self.watch)
        self.assertFalse(report["ok"])
        self.assertIn(object_path.relative_to(output).as_posix(), report["clients"]["phone"]["corrupt"])
        object_path.write_bytes(expected)
        object_path.unlink()
        report = host.verify(output, self.phone, self.watch)
        self.assertFalse(report["ok"])
        self.assertTrue(any(path.startswith("objects/") for path in report["clients"]["phone"]["missing"]))

    def test_zero_trust_names_and_catalogue_bytes(self):
        with self.assertRaisesRegex(ValueError, "Unsafe path"):
            host.checked_file(self.phone, "../outside")
        with self.assertRaisesRegex(ValueError, "Symlink refused"):
            (self.phone / "link.json").symlink_to(self.phone / "local/wardrobe.json")
            host.checked_file(self.phone, "link.json")
        copy = self.root / "bad-catalogue"
        import shutil
        shutil.copytree(self.phone / "remote", copy)
        catalog = next((copy / "catalogues").glob("*.json"))
        catalog.write_bytes(catalog.read_bytes() + b" ")
        with self.assertRaisesRegex(ValueError, "Corrupt or misnamed catalogue"):
            host.read_remote(copy)


if __name__ == "__main__":
    unittest.main()
