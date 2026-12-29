"""Exercise the brand gate against real temporary Git working trees."""

import importlib.util
import hashlib
from pathlib import Path
import subprocess
import shutil
import tempfile
import unittest
from unittest.mock import patch


SCRIPT = Path(__file__).resolve().parents[1] / "check_brand.py"
SPEC = importlib.util.spec_from_file_location("check_brand", SCRIPT)
brand = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(brand)


class BrandGateTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.git("init", "-q")

    def git(self, *args):
        return subprocess.run(
            ["git", "-C", str(self.root), *args],
            capture_output=True, check=True,
        )

    def write(self, name, data):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        return path

    def test_dirty_tracked_content_and_new_files_are_checked(self):
        self.write("README.md", b"Ironroad\n")
        self.git("add", "README.md")
        self.write("README.md", brand.FORBIDDEN_NAMES[0].upper())
        self.write("new.swift", brand.FORBIDDEN_NAMES[1])
        hits, _ = brand.scan(self.root)
        self.assertEqual(2, len(hits))
        self.assertTrue(any("README.md:1:" in hit for hit in hits))
        self.assertTrue(any("new.swift:1:" in hit for hit in hits))

    def test_filenames_binary_metadata_and_symlink_targets_are_checked(self):
        self.write(brand.FORBIDDEN_NAMES[0].decode() + ".png", b"\0image")
        self.write("asset.png", b"\0metadata:" + brand.FORBIDDEN_NAMES[2])
        (self.root / "shortcut").symlink_to("/unavailable/" + brand.FORBIDDEN_NAMES[3].decode())
        hits, _ = brand.scan(self.root)
        self.assertEqual(3, len(hits))
        self.assertTrue(any("filename" in hit for hit in hits))
        self.assertTrue(any("asset.png:1:" in hit for hit in hits))
        self.assertTrue(any("symlink target" in hit for hit in hits))

    def test_ignored_state_and_pending_deletions_are_excluded(self):
        self.write(".gitignore", b".env\ncache/\n")
        self.write(".env", brand.FORBIDDEN_NAMES[0])
        self.write("cache/log", brand.FORBIDDEN_NAMES[1])
        retired = self.write("retired.txt", brand.FORBIDDEN_NAMES[2])
        self.git("add", "retired.txt")
        retired.unlink()
        self.assertEqual([], brand.scan(self.root)[0])

    def test_only_exact_single_policy_definitions_are_exempt(self):
        policy = self.write(brand.POLICY_PATH, SCRIPT.read_bytes())
        self.assertEqual([], brand.scan(self.root)[0])
        with policy.open("ab") as stream:
            stream.write(b'\n    b"' + brand.FORBIDDEN_NAMES[0] + b'",\n')
        self.assertEqual(1, len(brand.scan(self.root)[0]))

    def test_source_export_without_git_or_gitignore_skips_build_cache(self):
        shutil.rmtree(self.root / ".git")
        self.write(".build/output", brand.FORBIDDEN_NAMES[0])
        self.write("tools/__pycache__/cache", brand.FORBIDDEN_NAMES[0])
        self.write("game/sources/app.swift", b"Ironroad")
        self.assertEqual([], brand.scan(self.root)[0])
        self.write("game/sources/app.swift", brand.FORBIDDEN_NAMES[1])
        self.assertEqual(1, len(brand.scan(self.root)[0]))

    def test_retired_deployment_inventory_has_no_exception(self):
        row = b"| Fly app | `" + brand.FORBIDDEN_NAMES[2] + b"` | `ironroad` |"
        self.write("docs/operations/2026-09-13-legacy-deployment-retirement.md", row)
        self.write("other.md", row)
        self.assertEqual(2, len(brand.scan(self.root)[0]))

    def test_immutable_evidence_requires_exact_path_and_bytes(self):
        name = 'design/authoring/example/validation/historical.xml'
        data = b'<report path="' + brand.FORBIDDEN_NAMES[0] + b'/tool"/>'
        evidence = self.write(name, data)
        pins = {name: hashlib.sha256(data).hexdigest()}
        with patch.object(brand, 'IMMUTABLE_EVIDENCE', pins):
            self.assertEqual([], brand.scan(self.root)[0])
            self.write('design/authoring/example/validation/current.xml', data)
            self.assertEqual(1, len(brand.scan(self.root)[0]))
            evidence.write_bytes(data + b'changed')
            hits, _ = brand.scan(self.root)
            self.assertTrue(any('immutable evidence checksum mismatch' in hit for hit in hits))
            evidence.unlink()
            evidence.symlink_to('current.xml')
            self.assertTrue(any('immutable evidence must be a regular file' in hit for hit in brand.scan(self.root)[0]))

    def test_actual_historical_evidence_pins_match_preserved_sources(self):
        self.assertTrue(brand.IMMUTABLE_EVIDENCE)
        for name, expected in brand.IMMUTABLE_EVIDENCE.items():
            source = SCRIPT.parents[2] / name
            self.assertFalse(source.is_symlink())
            self.assertEqual(expected, hashlib.sha256(source.read_bytes()).hexdigest())

    def test_all_spellings_fail_without_exposing_surrounding_content(self):
        secret = b"private-value-must-not-be-printed"
        self.write("notes.txt", b"\n".join(name.upper() + secret for name in brand.FORBIDDEN_NAMES))
        result = subprocess.run(
            ["python3", str(SCRIPT), "--root", str(self.root)], capture_output=True,
        )
        self.assertEqual(1, result.returncode)
        self.assertEqual(len(brand.FORBIDDEN_NAMES), result.stderr.count(b"notes.txt:"))
        self.assertNotIn(secret, result.stderr)


if __name__ == "__main__":
    unittest.main()
