"""Small real-file integrity tests; no historical source or media fixtures."""
import contextlib
import copy
import hashlib
import importlib.util
import io
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest import mock


SCRIPT = Path(__file__).resolve().parents[1] / "traveller_source_preflight.py"
if SCRIPT.is_file():
    spec = importlib.util.spec_from_file_location("traveller_preflight", SCRIPT)
    tool = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(tool)
else:
    tool = None


class PreflightTests(unittest.TestCase):
    def setUp(self):
        self.assertIsNotNone(tool, "The check-only utility is not implemented")
        self.temp = tempfile.TemporaryDirectory(
            prefix="traveller-preflight-", dir=os.environ.get("IRONROAD_PREFLIGHT_TEST_SCRATCH")
        )
        self.addCleanup(self.temp.cleanup)
        self.home = Path(self.temp.name)
        self.source = self.home / "source root with spaces"
        self.refs = self.home / "reference root with spaces"
        self.source.mkdir()
        self.refs.mkdir()
        self.blend = self.home / "retained v5.blend"
        self.blend.write_bytes(b"retained")
        self.manifest = {"schema_version": 1, "source_commit": tool.SOURCE_COMMIT, "entries": []}
        self.add("source", "driver.py", "legacy-code", b"raise RuntimeError('NEVER IMPORT')\n")
        self.add("source", "fit99.json", "rebuild-data", b"{}\n")
        self.add("references", "R01.png", "projection-reference", b"projection")
        self.add("references", "R06.png", "retained-reference", b"linen")
        self.add("references", "R05-rejected.png", "rejected-reference", b"rejected")
        self.add("blend", ".", "retained-checkpoint", b"retained")

    def add(self, root, path, role, data):
        target = self.blend if root == "blend" else {"source": self.source, "references": self.refs}[root] / path
        target.write_bytes(data)
        self.manifest["entries"].append({
            "root": root, "path": path, "role": role, "bytes": len(data),
            "sha256": hashlib.sha256(data).hexdigest(),
        })

    def check(self, manifest=None, **roots):
        return tool.check_inputs(manifest or self.manifest,
                                 roots.get("source_root", self.source),
                                 roots.get("references", self.refs),
                                 roots.get("blend", self.blend))

    def assert_failed(self, fragment, **roots):
        result = self.check(**roots)
        self.assertTrue(result["errors"])
        self.assertIn(fragment, "\n".join(result["errors"]))

    def test_exact_bytes_with_spaces_pass_without_import_or_filesystem_writes(self):
        before = sorted(str(p.relative_to(self.home)) for p in self.home.rglob("*"))
        with mock.patch.object(Path, "mkdir", side_effect=AssertionError("output creation")):
            result = self.check()
        self.assertEqual(result["errors"], [])
        self.assertEqual(result["checked"], 6)
        self.assertEqual(result["roles"]["retained-checkpoint"], 1)
        self.assertEqual(result["roles"]["rejected-reference"], 1)
        self.assertEqual(before, sorted(str(p.relative_to(self.home)) for p in self.home.rglob("*")))

    def test_same_size_corruption_fails_sha256(self):
        (self.refs / "R01.png").write_bytes(b"corruption")
        self.assert_failed("SHA-256 mismatch")

    def test_size_drift_fails(self):
        (self.source / "fit99.json").write_bytes(b"longer")
        self.assert_failed("size mismatch")

    def test_missing_conditional_fit_is_required(self):
        (self.source / "fit99.json").unlink()
        self.assert_failed("fit99.json")

    def test_missing_rejected_reference_is_not_silently_skipped(self):
        (self.refs / "R05-rejected.png").unlink()
        self.assert_failed("R05-rejected.png")

    def test_missing_retained_v5_fails_even_though_not_rebuilt(self):
        self.blend.unlink()
        self.assert_failed("retained-checkpoint")

    def test_directory_cannot_replace_file(self):
        (self.source / "fit99.json").unlink()
        (self.source / "fit99.json").mkdir()
        self.assert_failed("regular file")

    def test_symlink_cannot_escape_declared_root(self):
        outside = self.home / "outside.json"
        outside.write_bytes(b"{}\n")
        (self.source / "fit99.json").unlink()
        (self.source / "fit99.json").symlink_to(outside)
        self.assert_failed("escapes")

    def test_relative_or_missing_roots_fail(self):
        self.assert_failed("absolute", source_root=Path("relative"))
        self.assert_failed("root", references=self.home / "absent")

    def test_unsafe_manifest_paths_fail_before_file_read(self):
        for unsafe in [".", "../outside", "/absolute", "a/../b", "a//b", "a\\b", "a\x00b"]:
            with self.subTest(unsafe=unsafe):
                manifest = copy.deepcopy(self.manifest)
                manifest["entries"][0]["path"] = unsafe
                with self.assertRaises(tool.PreflightError):
                    self.check(manifest)

    def test_rebuild_mode_is_not_an_execution_escape_hatch(self):
        with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit) as error:
            tool.main(["--rebuild", "--source-root", str(self.source), "--references", str(self.refs), "--blend", str(self.blend)])
        self.assertEqual(error.exception.code, 2)

    def test_invalid_role_and_role_root_pair_fail(self):
        for role in ["approved", "retained-checkpoint", "rejected-reference"]:
            manifest = copy.deepcopy(self.manifest)
            manifest["entries"][0]["role"] = role
            with self.assertRaises(tool.PreflightError):
                self.check(manifest)

    def test_rejected_reference_cannot_be_relabelled_projection(self):
        self.manifest["entries"][-2]["role"] = "projection-reference"
        with self.assertRaises(tool.PreflightError):
            self.check()

    def test_duplicate_identity_or_malformed_hash_fail(self):
        manifest = copy.deepcopy(self.manifest)
        manifest["entries"].append(copy.deepcopy(manifest["entries"][0]))
        with self.assertRaises(tool.PreflightError):
            self.check(manifest)
        self.manifest["entries"][0]["sha256"] = "not-a-hash"
        with self.assertRaises(tool.PreflightError):
            self.check()

    def test_production_manifest_pins_cannot_be_silently_replaced_or_relabelled(self):
        pinned = tool.load_manifest()
        self.assertEqual(len(pinned["entries"]), 69)
        self.assertEqual(sum(e["bytes"] for e in pinned["entries"]), 66672011)
        changed = copy.deepcopy(pinned)
        changed["entries"][0]["role"] = "rebuild-data"
        path = self.home / "changed.json"
        path.write_text(json.dumps(changed))
        with self.assertRaises(tool.PreflightError):
            tool.load_manifest(path)

    def test_cli_default_and_explicit_check_report_separate_roles_and_limits(self):
        args = ["--source-root", str(self.source), "--references", str(self.refs), "--blend", str(self.blend)]
        for extra in [[], ["--check-inputs"]]:
            out = io.StringIO()
            with mock.patch.object(tool, "load_manifest", return_value=self.manifest), contextlib.redirect_stdout(out):
                self.assertEqual(tool.main(args + extra), 0)
            self.assertIn("Input integrity PASS", out.getvalue())
            self.assertIn("rejected-reference: 1", out.getvalue())
            self.assertIn("NOT QUALIFIED", out.getvalue())
            self.assertIn("retained-only", out.getvalue())

    def test_cli_failure_is_nonzero_and_has_no_pass_claim(self):
        (self.refs / "R06.png").unlink()
        out = io.StringIO()
        with mock.patch.object(tool, "load_manifest", return_value=self.manifest), contextlib.redirect_stdout(out):
            status = tool.main(["--source-root", str(self.source), "--references", str(self.refs), "--blend", str(self.blend)])
        self.assertEqual(status, 1)
        self.assertIn("Input integrity FAIL", out.getvalue())
        self.assertNotIn("Input integrity PASS", out.getvalue())


if __name__ == "__main__":
    unittest.main()
