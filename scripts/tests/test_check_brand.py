"""Exercise the brand gate against real temporary Git working trees."""

import importlib.util
from pathlib import Path
import subprocess
import shutil
import tempfile
import unittest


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
        self.write("Sources/app.swift", b"Ironroad")
        self.assertEqual([], brand.scan(self.root)[0])
        self.write("Sources/app.swift", brand.FORBIDDEN_NAMES[1])
        self.assertEqual(1, len(brand.scan(self.root)[0]))

    def test_retirement_inventory_exception_is_one_exact_row_in_one_record(self):
        record = self.write(brand.RETIREMENT_RECORD, brand.RETIREMENT_INVENTORY_LINE + b"\n")
        self.assertEqual([], brand.scan(self.root)[0])
        with record.open("ab") as stream:
            stream.write(brand.RETIREMENT_INVENTORY_LINE + b"\n")
        self.write("other.md", brand.RETIREMENT_INVENTORY_LINE)
        self.assertEqual(2, len(brand.scan(self.root)[0]))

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
