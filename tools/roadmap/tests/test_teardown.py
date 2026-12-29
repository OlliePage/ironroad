"""Build output and a claimed worktree must be gone before an item counts as merged/live."""

import contextlib
from datetime import datetime, timedelta
import io
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import claim
import teardown


def setUpModule():
    """No test here may look in the real ~/Library/Caches or ask the real simctl."""
    folder = tempfile.TemporaryDirectory(prefix="teardown-caches-")
    unittest.addModuleCleanup(folder.cleanup)
    for name, value in (
        ("MAC_CACHES_ROOT", Path(folder.name)),
        ("_simctl", FakeSimctl()),
    ):
        replaced = patch.object(teardown, name, value)
        replaced.start()
        unittest.addModuleCleanup(replaced.stop)


class FakeSimctl:
    """Answers `simctl list` and `simctl delete` from a list held in memory."""

    def __init__(self, *devices):
        self.devices = [
            {
                "name": name,
                "udid": f"UDID-{number}",
                "state": state,
                "dataPath": f"/fake-simulators/UDID-{number}/data",
                "dataPathSize": 1_000_000_000,
            }
            for number, (name, state) in enumerate(devices)
        ]

    def __call__(self, *arguments):
        if arguments[0] == "delete":
            self.devices = [d for d in self.devices if d["udid"] != arguments[1]]
            return ""
        assert arguments == ("list", "devices", "--json"), arguments
        return json.dumps({"devices": {"iOS-27-2": self.devices}})

    def names(self):
        return [device["name"] for device in self.devices]


def make_dir_with_file(path: Path, size: int = 1024) -> Path:
    path.mkdir(parents=True, exist_ok=True)
    (path / "object.o").write_bytes(b"x" * size)
    return path


def age(path: Path, hours_ago: float) -> None:
    """Backdates mtime only. The OS always refreshes ctime to "now" as a
    side effect of the utime() call itself — there is no portable way to
    backdate ctime — so this simulates exactly the "freshly copied tree
    with a preserved old mtime" case the ctime check exists to catch
    (see StalenessTests), not genuine multi-day staleness."""
    stamp = (datetime.now() - timedelta(hours=hours_ago)).timestamp()
    os.utime(path, (stamp, stamp))
    for child in path.rglob("*"):
        os.utime(child, (stamp, stamp))


def push_mtime_ahead(path: Path, hours_ahead: float) -> None:
    """Sets mtime into the future — always legal, unlike ctime — far enough
    past a sweep's advanced fake `now` that the entry reads as fresh
    regardless of its real (unfakeable) ctime. Pairs with SweepTests, which
    advances `now` so untouched fixtures read as stale without needing to
    falsify ctime."""
    stamp = (datetime.now() + timedelta(hours=hours_ahead)).timestamp()
    os.utime(path, (stamp, stamp))
    for child in path.rglob("*"):
        os.utime(child, (stamp, stamp))


FAKE_SSD_KWARGS = dict(
    volume=Path("/fake-volume"),
    uuid="FAKE-UUID",
    is_mount=lambda p: True,
    volume_info=lambda: {
        "VolumeUUID": "FAKE-UUID",
        "MountPoint": "/fake-volume",
        "Writable": True,
    },
)

GITIGNORE = """\
.DS_Store
.build/
DerivedData/
__pycache__/
.pytest_cache/
.env
Secrets/
*.p8
tools/qa/data/
.superpowers/
.claude/worktrees/
.claude/settings.local.json
"""


class GitFixtureMixin:
    """A disposable bare origin plus a clean master with a realistic
    .gitignore, for tests that create worktrees off it. Real git, no
    GitHub, no credentials — matches this repo's existing test style
    (tools/roadmap/tests/test_push_safety.py)."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="teardown-git-test-")
        self.addCleanup(self.tmp.cleanup)
        self.folder = Path(self.tmp.name)
        self.worktrees_patch = patch.object(
            teardown, "WORKTREES_ROOT", self.folder / "Worktrees"
        )
        self.worktrees_patch.start()
        self.addCleanup(self.worktrees_patch.stop)
        self.process_patch = patch.object(
            teardown, "_list_open_paths", return_value=set()
        )
        self.process_patch.start()
        self.addCleanup(self.process_patch.stop)
        teardown._open_paths_cache = None
        self.origin = self.folder / "origin.git"
        self.main = self.folder / "main"
        self.env = dict(
            os.environ,
            GIT_CONFIG_GLOBAL=os.devnull,
            GIT_CONFIG_NOSYSTEM="1",
            GIT_AUTHOR_NAME="test",
            GIT_AUTHOR_EMAIL="test@example.invalid",
            GIT_COMMITTER_NAME="test",
            GIT_COMMITTER_EMAIL="test@example.invalid",
        )
        subprocess.run(
            ["git", "init", "-q", "--bare", str(self.origin)], check=True, env=self.env
        )
        subprocess.run(
            ["git", "clone", "-q", str(self.origin), str(self.main)],
            check=True,
            env=self.env,
        )
        (self.main / "README.md").write_text("root")
        (self.main / ".gitignore").write_text(GITIGNORE)
        self.git(self.main, "checkout", "-q", "-b", "master")
        self.git(self.main, "add", ".")
        self.git(self.main, "commit", "-q", "-m", "init")
        self.git(self.main, "push", "-q", "-u", "origin", "master")

    def git(self, cwd, *args):
        return subprocess.run(
            ["git", "-C", str(cwd), *args],
            env=self.env,
            capture_output=True,
            text=True,
            check=True,
        ).stdout.strip()

    def add_worktree(self, name):
        path = self.folder / "Worktrees" / "ironroad" / name
        self.git(
            self.main, "worktree", "add", "-q", "-b", name, str(path), "origin/master"
        )
        return path


class SafetyRegressions(GitFixtureMixin, unittest.TestCase):
    def run_node(self, path, **kwargs):
        return teardown.run_teardown(
            path.name,
            scratch_root=self.folder / "Scratch",
            worktrees_root=path.parent.parent,
            cwd=self.main,
            **FAKE_SSD_KWARGS,
            **kwargs,
        )

    def test_open_build_keeps_entire_worktree(self):
        path = self.add_worktree("pl-busy")
        build = make_dir_with_file(path / ".build")
        result = self.run_node(path, lsof=lambda p: True, recheck_lsof=lambda p: True)
        self.assertTrue(path.exists(), result)
        self.assertTrue(build.exists(), result)
        self.assertFalse(result["worktree_removed"])

    def test_untrusted_process_snapshot_keeps_clean_worktree(self):
        path = self.add_worktree("pl-unknown-processes")
        build = make_dir_with_file(path / ".build")
        with patch.object(teardown, "_list_open_paths", return_value=None):
            result = self.run_node(path)
        self.assertTrue(path.exists(), result)
        self.assertFalse(result["worktree_removed"])
        self.assertEqual((build / "object.o").read_bytes(), b"x" * 1024)

    def test_clean_merged_worktree_can_still_be_torn_down(self):
        path = self.add_worktree("pl-safe")
        make_dir_with_file(path / ".build")
        result = self.run_node(path, lsof=lambda p: False, recheck_lsof=lambda p: False)
        self.assertTrue(result["worktree_removed"], result)
        self.assertFalse(path.exists())

    def test_process_using_tracked_source_keeps_clean_worktree(self):
        path = self.add_worktree("pl-source-open")
        build = make_dir_with_file(path / ".build")
        with patch.object(
            teardown, "_list_open_paths", return_value={str(path / "README.md")}
        ):
            result = self.run_node(path)
        self.assertTrue(path.exists(), result)
        self.assertTrue((build / "object.o").exists(), result)

    def test_worktree_preservation_holds_keep_build_bytes(self):
        for hold in ("dirty", "locked", "unmerged", "ignored"):
            with self.subTest(hold=hold):
                path = self.add_worktree("pl-" + hold)
                build = make_dir_with_file(path / ".build")
                if hold == "dirty":
                    (path / "README.md").write_text("unfinished changes")
                elif hold == "locked":
                    self.git(self.main, "worktree", "lock", str(path))
                elif hold == "unmerged":
                    (path / "README.md").write_text("unmerged changes")
                    self.git(path, "add", "README.md")
                    self.git(path, "commit", "-q", "-m", "unmerged")
                else:
                    (path / ".env").write_text("preserved credentials")
                result = self.run_node(
                    path, lsof=lambda p: False, recheck_lsof=lambda p: False
                )
                self.assertTrue((build / "object.o").exists(), result)
                self.assertEqual((build / "object.o").read_bytes(), b"x" * 1024, result)
                self.assertEqual(result["deleted"], [])

    def test_worktree_hold_preserves_node_scratch_build_bytes(self):
        path = self.add_worktree("pl-shared-hold")
        (path / "README.md").write_text("unfinished task")
        build = make_dir_with_file(
            self.folder / "Scratch" / "ironroad" / path.name / ".build"
        )
        result = self.run_node(path, lsof=lambda p: False, recheck_lsof=lambda p: False)
        self.assertTrue((build / "object.o").exists(), result)
        self.assertEqual((build / "object.o").read_bytes(), b"x" * 1024)
        self.assertEqual(result["deleted"], [])

    def test_symlinked_node_never_removes_target(self):
        path = self.add_worktree("pl-real")
        link = path.parent / "pl-link"
        link.symlink_to(path)
        try:
            self.run_node(link, lsof=lambda p: False, recheck_lsof=lambda p: False)
        except SystemExit:
            pass
        self.assertTrue(path.exists())

    def test_ignored_nested_build_basename_is_preserved(self):
        (self.main / "qa").mkdir()
        (self.main / "qa" / "README.md").write_text("QA documentation")
        self.git(self.main, "add", "qa")
        self.git(self.main, "commit", "-q", "-m", "QA directory")
        self.git(self.main, "push", "-q", "origin", "master")
        path = self.add_worktree("pl-nested-cache")
        exclude = self.main / ".git" / "info" / "exclude"
        with exclude.open("a") as handle:
            handle.write("\nqa/cache/\n")
        make_dir_with_file(path / "qa" / "cache")
        with patch.object(teardown, "fresh_lsof", return_value=False):
            result = self.run_node(
                path, lsof=lambda p: False, recheck_lsof=lambda p: False
            )
        self.assertTrue((path / "qa" / "cache" / "object.o").exists(), result)

    def test_ignored_file_named_cache_is_preserved(self):
        path = self.add_worktree("pl-cache-file")
        with (self.main / ".git" / "info" / "exclude").open("a") as handle:
            handle.write("\ncache\n")
        (path / "cache").write_text("unique QA record")
        result = self.run_node(path, lsof=lambda p: False, recheck_lsof=lambda p: False)
        self.assertTrue((path / "cache").exists(), result)

    def test_tracked_file_inside_ignored_build_root_is_preserved(self):
        path = self.add_worktree("pl-tracked-build")
        build = make_dir_with_file(path / ".build")
        self.git(path, "add", "-f", ".build/object.o")
        self.git(path, "commit", "-q", "-m", "tracked source in ignored root")
        result = self.run_node(path, lsof=lambda p: False, recheck_lsof=lambda p: False)
        self.assertTrue((build / "object.o").exists(), result)

    def test_nested_worktree_under_build_is_preserved(self):
        path = self.add_worktree("pl-parent")
        child = path / ".build" / "child"
        self.git(
            self.main,
            "worktree",
            "add",
            "-q",
            "-b",
            "nested",
            str(child),
            "origin/master",
        )
        result = self.run_node(path, lsof=lambda p: False, recheck_lsof=lambda p: False)
        self.assertTrue((child / "README.md").exists(), result)


class FindBuildOutputTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="teardown-find-test-")
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)

    def test_finds_only_named_build_output_and_leaves_everything_else(self):
        scratch = self.root / "pl-x"
        make_dir_with_file(scratch / "sub" / ".build")
        make_dir_with_file(scratch / "DerivedData")
        make_dir_with_file(scratch / "spm-packages")
        (scratch / "receipt.log").write_text("keep me")
        (scratch / "reports").mkdir(parents=True)
        (scratch / "reports" / "QA-NOTES.md").write_text("keep me too")
        (scratch / "screenshots").mkdir()
        (scratch / "screenshots" / "shot.png").write_bytes(b"png")

        found = teardown.find_build_output(scratch, max_depth=3)
        names = sorted(p.relative_to(scratch).as_posix() for p in found)
        self.assertEqual(names, ["DerivedData", "spm-packages", "sub/.build"])
        self.assertTrue((scratch / "receipt.log").exists())
        self.assertTrue((scratch / "reports" / "QA-NOTES.md").exists())
        self.assertTrue((scratch / "screenshots" / "shot.png").exists())

    def test_respects_max_depth(self):
        scratch = self.root / "pl-depth"
        make_dir_with_file(scratch / "a" / "b" / "c" / "build")  # depth 4, beyond 3
        make_dir_with_file(scratch / "a" / "b" / "build")  # depth 3
        found = teardown.find_build_output(scratch, max_depth=3)
        names = sorted(p.relative_to(scratch).as_posix() for p in found)
        self.assertEqual(names, ["a/b/build"])

    def test_missing_root_returns_nothing(self):
        self.assertEqual(
            teardown.find_build_output(self.root / "does-not-exist", max_depth=3), []
        )

    def test_symlinked_root_yields_nothing(self):
        real = self.root / "real"
        make_dir_with_file(real / ".build")
        link = self.root / "link"
        link.symlink_to(real)
        self.assertEqual(teardown.find_build_output(link, max_depth=3), [])

    def test_allowed_root_rejects_a_root_that_resolves_outside_it(self):
        outside = self.root / "outside"
        make_dir_with_file(outside / ".build")
        allowed = self.root / "allowed"
        allowed.mkdir()
        found = teardown.find_build_output(outside, max_depth=3, allowed_root=allowed)
        self.assertEqual(found, [])

    def test_exclude_top_level_skips_named_entries_entirely(self):
        make_dir_with_file(self.root / "fleet-qa" / "worker" / "cache")
        make_dir_with_file(self.root / "ironroad" / "pl-x" / "cache")
        found = teardown.find_build_output(
            self.root, max_depth=4, exclude_top_level=frozenset({"fleet-qa"})
        )
        names = {p.relative_to(self.root).as_posix() for p in found}
        self.assertEqual(names, {"ironroad/pl-x/cache"})


class DeleteBuildOutputTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="teardown-delete-test-")
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)

    def test_deletes_and_reports_freed_size(self):
        scratch = self.root / "pl-y"
        make_dir_with_file(scratch / ".build", size=5000)
        found = teardown.find_build_output(scratch, max_depth=3)
        deleted, skipped, errors = teardown.delete_build_output(
            found, lsof=lambda p: False, recheck_lsof=lambda p: False
        )
        self.assertEqual(skipped, [])
        self.assertEqual(errors, [])
        self.assertEqual(len(deleted), 1)
        self.assertFalse((scratch / ".build").exists())
        self.assertGreaterEqual(deleted[0][1], 5000)

    def test_open_directory_is_kept_and_reported_not_deleted(self):
        scratch = self.root / "pl-z"
        make_dir_with_file(scratch / "build")
        busy = {scratch / "build"}
        found = teardown.find_build_output(scratch, max_depth=3)
        deleted, skipped, errors = teardown.delete_build_output(
            found, lsof=lambda p: p in busy, recheck_lsof=lambda p: False
        )
        self.assertEqual(deleted, [])
        self.assertEqual(skipped, [scratch / "build"])
        self.assertEqual(errors, [])
        self.assertTrue((scratch / "build").exists())

    def test_recheck_lsof_catches_a_directory_that_became_open_after_the_first_check(
        self,
    ):
        scratch = self.root / "pl-race"
        make_dir_with_file(scratch / "cache")
        found = teardown.find_build_output(scratch, max_depth=3)
        deleted, skipped, errors = teardown.delete_build_output(
            found, lsof=lambda p: False, recheck_lsof=lambda p: True
        )
        self.assertEqual(deleted, [])
        self.assertEqual(skipped, [scratch / "cache"])
        self.assertEqual(errors, [])
        self.assertTrue((scratch / "cache").exists())

    def test_rmtree_error_is_recorded_and_does_not_raise(self):
        scratch = self.root / "pl-err"
        make_dir_with_file(scratch / "cache")
        found = teardown.find_build_output(scratch, max_depth=3)
        with patch.object(teardown.shutil, "rmtree", side_effect=OSError("boom")):
            deleted, skipped, errors = teardown.delete_build_output(
                found, lsof=lambda p: False, recheck_lsof=lambda p: False
            )
        self.assertEqual(deleted, [])
        self.assertEqual(skipped, [])
        self.assertEqual(len(errors), 1)
        self.assertEqual(errors[0][0], scratch / "cache")
        self.assertTrue((scratch / "cache").exists())


class EvidenceLineTests(unittest.TestCase):
    def test_freed_and_worktree_removed(self):
        line = teardown.evidence_line(
            {
                "freed_bytes": 2_500_000_000,
                "worktree_removed": True,
                "worktree_reason": "clean and merged into origin/master",
            },
            "2026-09-28",
        )
        self.assertEqual(line, "teardown 2026-09-28: freed 2.5 GB; worktree removed")

    def test_freed_zero_and_worktree_kept_with_reason(self):
        line = teardown.evidence_line(
            {
                "freed_bytes": 0,
                "worktree_removed": False,
                "worktree_reason": "worktree has uncommitted or untracked changes",
            },
            "2026-09-28",
        )
        self.assertEqual(
            line,
            "teardown 2026-09-28: freed 0.0 GB; worktree kept "
            "(worktree has uncommitted or untracked changes)",
        )


class NodeIdValidationTests(unittest.TestCase):
    def test_accepts_lowercase_alnum_and_hyphen(self):
        for ok in ("pl-teardown-gate", "a", "a1-b2", "sh-workout-log"):
            teardown.validate_node_id(ok)  # must not raise

    def test_rejects_bad_ids(self):
        for bad in (
            "",
            "-leading-dash",
            "UPPER",
            "with space",
            "with/slash",
            "with.dot",
            "../escape",
        ):
            with self.assertRaises(SystemExit):
                teardown.validate_node_id(bad)

    def test_run_teardown_rejects_invalid_node_id(self):
        with self.assertRaises(SystemExit):
            teardown.run_teardown("Bad_ID!", **FAKE_SSD_KWARGS)

    def test_gate_status_rejects_invalid_node_id(self):
        with self.assertRaises(SystemExit):
            teardown.gate_status("Bad_ID!", **FAKE_SSD_KWARGS)


class GateStatusTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="teardown-gate-test-")
        self.addCleanup(self.tmp.cleanup)
        self.scratch_root = Path(self.tmp.name) / "Scratch"
        self.worktrees_root = Path(self.tmp.name) / "Worktrees"
        self.scratch_root.mkdir()
        self.worktrees_root.mkdir()

    def gate(self, node_id, **kwargs):
        defaults = dict(
            scratch_root=self.scratch_root, worktrees_root=self.worktrees_root
        )
        defaults.update(FAKE_SSD_KWARGS)
        defaults.update(kwargs)
        return teardown.gate_status(node_id, **defaults)

    def test_clear_when_nothing_remains(self):
        self.assertEqual(self.gate("pl-clear"), [])

    def test_flags_remaining_scratch_build_output(self):
        make_dir_with_file(self.scratch_root / "ironroad" / "pl-x" / ".build")
        reasons = self.gate("pl-x")
        self.assertTrue(any("build output" in r for r in reasons))

    def test_flags_remaining_worktree_when_not_current_checkout(self):
        wt = self.worktrees_root / "ironroad" / "pl-y"
        wt.mkdir(parents=True)
        reasons = self.gate("pl-y", cwd=Path(self.tmp.name))
        self.assertTrue(any("worktree still exists" in r for r in reasons))

    def test_worktree_not_gated_when_it_is_the_current_checkout(self):
        wt = self.worktrees_root / "ironroad" / "pl-z"
        wt.mkdir(parents=True)
        self.assertEqual(self.gate("pl-z", cwd=wt), [])

    def test_missing_ssd_refuses(self):
        with self.assertRaises(SystemExit):
            self.gate("pl-clear", is_mount=lambda p: False)


class RunTeardownTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="teardown-run-test-")
        self.addCleanup(self.tmp.cleanup)
        self.scratch_root = Path(self.tmp.name) / "Scratch"
        self.worktrees_root = Path(self.tmp.name) / "Worktrees"
        self.scratch_root.mkdir()
        self.worktrees_root.mkdir()

    def test_deletes_build_output_and_reports_missing_worktree(self):
        make_dir_with_file(
            self.scratch_root / "ironroad" / "pl-solo" / ".build", size=2048
        )
        result = teardown.run_teardown(
            "pl-solo",
            scratch_root=self.scratch_root,
            worktrees_root=self.worktrees_root,
            lsof=lambda p: False,
            recheck_lsof=lambda p: False,
            **FAKE_SSD_KWARGS,
        )
        self.assertEqual(result["skipped"], [])
        self.assertEqual(result["errors"], [])
        self.assertGreaterEqual(result["freed_bytes"], 2048)
        self.assertFalse(result["worktree_removed"])
        self.assertIn("no worktree", result["worktree_reason"])
        self.assertFalse(
            (self.scratch_root / "ironroad" / "pl-solo" / ".build").exists()
        )

    def test_missing_ssd_refuses_without_touching_anything(self):
        build = make_dir_with_file(self.scratch_root / "ironroad" / "pl-ssd" / ".build")
        with self.assertRaises(SystemExit):
            teardown.run_teardown(
                "pl-ssd",
                scratch_root=self.scratch_root,
                worktrees_root=self.worktrees_root,
                lsof=lambda p: False,
                recheck_lsof=lambda p: False,
                **{**FAKE_SSD_KWARGS, "is_mount": lambda p: False},
            )
        self.assertTrue(build.exists())


class MacDiskTests(unittest.TestCase):
    """The compiled apps and the simulators that an item keeps on the Mac's own disk."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="teardown-mac-disk-test-")
        self.addCleanup(self.tmp.cleanup)
        self.folder = Path(self.tmp.name)
        self.caches = self.folder / "Caches"
        self.caches.mkdir()
        self.use("MAC_CACHES_ROOT", self.caches)
        self.simctl = self.use("_simctl", FakeSimctl())

    def use(self, name, value):
        replaced = patch.object(teardown, name, value)
        replaced.start()
        self.addCleanup(replaced.stop)
        return value

    def roots(self):
        return dict(
            scratch_root=self.folder / "Scratch",
            worktrees_root=self.folder / "Worktrees",
            **FAKE_SSD_KWARGS,
        )

    def teardown(self, node_id="sh-x", lsof=lambda p: False, recheck_lsof=None):
        return teardown.run_teardown(
            node_id, lsof=lsof, recheck_lsof=recheck_lsof or lsof, **self.roots()
        )

    def gate(self, node_id="sh-x"):
        return teardown.gate_status(node_id, **self.roots())

    def derived_data(self, path):
        """What `xcodebuild -derivedDataPath` leaves behind."""
        for name in ("Build", "Logs", "ModuleCache.noindex", "TestResults"):
            make_dir_with_file(path / name)
        (path / "info.plist").write_text("made by Xcode")
        return path

    # The folder

    def test_the_build_folder_is_deleted(self):
        build = self.derived_data(self.caches / "ironroad-sh-x")
        result = self.teardown()
        self.assertFalse(build.exists())
        self.assertGreaterEqual(result["freed_bytes"], 4 * 1024)
        self.assertEqual(self.gate(), [])

    def test_a_build_one_folder_down_is_deleted(self):
        self.derived_data(self.caches / "ironroad-sh-x" / "join")
        make_dir_with_file(self.caches / "ironroad-sh-x" / "SourcePackages")
        self.teardown()
        self.assertFalse((self.caches / "ironroad-sh-x").exists())

    def test_test_results_beside_a_build_are_kept_and_named(self):
        join = self.derived_data(self.caches / "ironroad-sh-x" / "join")
        results = make_dir_with_file(join / "result-phone.xcresult")
        result = self.teardown()
        self.assertTrue((results / "object.o").exists())
        self.assertFalse((join / "Build").exists())
        self.assertEqual(result["mac_folder_left"], [results])
        self.assertTrue(any(str(results.parents[1]) in r for r in self.gate()))

    def test_test_results_inside_build_output_are_kept_and_named(self):
        # In a build folder with a generic name, and where Xcode puts them unasked.
        for inside in ("dd/result.xcresult", "Logs/Test/run.xcresult"):
            with self.subTest(inside):
                build = self.derived_data(self.caches / "ironroad-sh-x")
                results = make_dir_with_file(build / inside)
                result = self.teardown()
                self.assertTrue((results / "object.o").exists())
                self.assertEqual(result["mac_folder_left"], [results])
                self.assertFalse((build / "Build").exists())
                shutil.rmtree(build)

    def test_an_empty_folder_that_holds_the_gate_is_named(self):
        empty = self.caches / "ironroad-sh-x" / "notes"
        empty.mkdir(parents=True)
        self.assertEqual(self.teardown()["mac_folder_left"], [empty])

    def test_what_is_kept_is_not_tidied(self):
        folder = self.caches / "ironroad-sh-x"
        (folder / "r.xcresult" / "Data").mkdir(parents=True)
        (folder / "empty.xcresult").mkdir()
        self.teardown()
        self.assertTrue((folder / "r.xcresult" / "Data").is_dir())
        self.assertTrue((folder / "empty.xcresult").is_dir())

    def test_a_build_that_starts_during_the_teardown_stops_it(self):
        build = self.derived_data(self.caches / "ironroad-sh-x")

        def a_build_opens_one_file(path):
            return (build / "Logs").is_relative_to(path)

        result = self.teardown(recheck_lsof=a_build_opens_one_file)
        self.assertTrue(result["skipped"])
        self.assertEqual(len(list(build.iterdir())), 5)

    def test_a_folder_with_an_xcode_name_outside_a_build_is_kept(self):
        logs = make_dir_with_file(self.caches / "ironroad-sh-x" / "Logs")
        self.assertEqual(self.teardown()["mac_folder_left"], [logs])
        self.assertTrue(logs.exists())

    def test_a_folder_in_use_is_kept_whole(self):
        build = self.derived_data(self.caches / "ironroad-sh-x")
        result = self.teardown(lsof=lambda p: p == build)
        self.assertEqual(result["skipped"], [build])
        self.assertTrue((build / "Build").exists())

    def test_a_folder_opened_after_the_first_look_is_kept(self):
        build = self.derived_data(self.caches / "ironroad-sh-x")
        result = self.teardown(recheck_lsof=lambda p: True)
        self.assertTrue((build / "Build").exists())
        self.assertTrue(result["skipped"])

    def test_another_items_folder_is_left_alone(self):
        for name in ("ironroad-sh-x-two", "ironroad-app-check", "sh-x"):
            self.derived_data(self.caches / name)
        self.teardown()
        self.assertEqual(len(list(self.caches.iterdir())), 3)
        self.assertEqual(self.gate(), [])

    def test_a_link_is_refused_and_its_target_kept(self):
        target = self.derived_data(self.folder / "elsewhere")
        (self.caches / "ironroad-sh-x").symlink_to(target)
        for look in (self.teardown, self.gate):
            with self.assertRaises(SystemExit):
                look()
        self.assertTrue((target / "Build").exists())

    def test_the_gate_names_a_folder_that_remains(self):
        build = self.derived_data(self.caches / "ironroad-sh-x")
        self.assertTrue(any(str(build) in reason for reason in self.gate()))

    def test_folders_named_after_no_item_are_listed(self):
        for name in ("ironroad-sh-x", "ironroad-app-check", "ironroad-x", "other"):
            (self.caches / name).mkdir()
        self.assertEqual(
            teardown.unowned_mac_folders({"sh-x"}), [self.caches / "ironroad-x"]
        )

    # The simulators

    def test_only_the_items_own_simulators_are_deleted(self):
        others = ["sh-x-two iPhone", "sh-xy", "my sh-x iPhone", "Ironroad release check"]
        self.simctl.devices = FakeSimctl(
            *[(n, "Shutdown") for n in ["sh-x", "sh-x iPhone", *others]]
        ).devices
        result = self.teardown()
        self.assertEqual(self.simctl.names(), others)
        self.assertEqual(result["simulators_deleted"], ["sh-x", "sh-x iPhone"])
        self.assertEqual(result["freed_bytes"], 2_000_000_000)

    def test_simulators_named_after_no_item_are_listed(self):
        self.simctl.devices = FakeSimctl(
            ("sh-x iPhone", "Shutdown"),
            ("x iPhone", "Shutdown"),
            ("Ironroad release check Watch", "Shutdown"),
            ("iPad Pro 11-inch (M5)", "Shutdown"),
        ).devices
        self.simctl.devices[3]["deviceTypeIdentifier"] = (
            "com.apple.CoreSimulator.SimDeviceType.iPad-Pro-11-inch-M5-12GB"
        )
        self.assertEqual(teardown.unowned_simulators({"sh-x"}), ["x iPhone"])

    def test_a_running_simulator_is_kept(self):
        self.simctl.devices = FakeSimctl(("sh-x iPhone", "Booted")).devices
        result = self.teardown()
        self.assertEqual(self.simctl.names(), ["sh-x iPhone"])
        self.assertEqual([n for n, _ in result["simulators_kept"]], ["sh-x iPhone"])
        self.assertIn("simctl shutdown UDID-0", result["simulators_kept"][0][1])

    def test_a_simulator_that_starts_after_the_first_look_is_kept(self):
        self.simctl.devices = FakeSimctl(("sh-x iPhone", "Shutdown")).devices

        def starts_while_being_checked(path):
            self.simctl.devices[0]["state"] = "Booted"
            return False

        result = self.teardown(lsof=starts_while_being_checked)
        self.assertEqual(self.simctl.names(), ["sh-x iPhone"])
        self.assertEqual(result["simulators_deleted"], [])

    def test_a_simulator_with_open_files_is_kept(self):
        self.simctl.devices = FakeSimctl(("sh-x iPhone", "Shutdown")).devices
        result = self.teardown(lsof=lambda p: p == Path("/fake-simulators/UDID-0"))
        self.assertEqual(self.simctl.names(), ["sh-x iPhone"])
        self.assertIn("in use", result["simulators_kept"][0][1])

    def test_simulators_stay_while_the_build_folder_is_in_use(self):
        build = self.derived_data(self.caches / "ironroad-sh-x")
        self.simctl.devices = FakeSimctl(("sh-x iPhone", "Shutdown")).devices
        self.teardown(lsof=lambda p: p == build)
        self.assertEqual(self.simctl.names(), ["sh-x iPhone"])

    def test_one_failed_delete_does_not_stop_the_next(self):
        self.simctl.devices = FakeSimctl(
            ("sh-x iPhone", "Shutdown"), ("sh-x Watch", "Shutdown")
        ).devices

        def refuses_the_first(*arguments):
            if arguments == ("delete", "UDID-0"):
                raise teardown.SimulatorError("simctl delete failed")
            return self.simctl(*arguments)

        self.use("_simctl", refuses_the_first)
        result = self.teardown()
        self.assertEqual(result["simulators_deleted"], ["sh-x Watch"])
        self.assertEqual(
            result["simulators_kept"], [("sh-x iPhone", "simctl delete failed")]
        )

    def test_the_gate_names_a_simulator_that_remains(self):
        self.simctl.devices = FakeSimctl(("sh-x iPhone", "Shutdown")).devices
        self.assertTrue(any("sh-x iPhone" in reason for reason in self.gate()))

    def test_simulators_that_cannot_be_listed_hold_the_gate(self):
        def broken(*arguments):
            raise teardown.SimulatorError("simctl list gave no answer")

        self.use("_simctl", broken)
        self.assertTrue(any("gave no answer" in reason for reason in self.gate()))
        self.assertIn("gave no answer", self.teardown()["simulators_kept"][0][1])

    # Both, when the work is not safely merged

    def test_a_protected_worktree_keeps_the_folder_and_the_simulators(self):
        build = self.derived_data(self.caches / "ironroad-sh-x")
        self.simctl.devices = FakeSimctl(("sh-x iPhone", "Shutdown")).devices
        (self.folder / "Worktrees" / "ironroad" / "sh-x").mkdir(parents=True)
        with patch.object(teardown, "_worktree_hold_reason", return_value="not merged"):
            result = self.teardown()
        self.assertTrue((build / "Build").exists())
        self.assertEqual(self.simctl.names(), ["sh-x iPhone"])
        self.assertIn("not merged", result["simulators_kept"][0][1])

    def test_the_evidence_line_counts_simulators(self):
        line = teardown.evidence_line(
            {
                "freed_bytes": 0,
                "worktree_removed": True,
                "simulators_deleted": ["sh-x", "sh-x iPhone"],
                "simulators_kept": [("sh-x Watch", "it is running")],
            },
            "2026-12-27",
        )
        self.assertTrue(line.endswith("worktree removed; simulators: 2 removed, 1 kept"))


class SimctlTests(unittest.TestCase):
    """The real call, with the program itself replaced."""

    def setUp(self):
        # setUpModule put a fake in its place; this is the one that runs.
        self.simctl = teardown.run_simctl

    def test_a_failure_is_reported_in_its_own_words(self):
        failed = subprocess.CompletedProcess([], 1, "", "Invalid device\n")
        with patch.object(teardown.subprocess, "run", return_value=failed):
            with self.assertRaisesRegex(teardown.SimulatorError, "Invalid device"):
                self.simctl("delete", "UDID")

    def test_no_answer_is_a_failure(self):
        late = subprocess.TimeoutExpired("xcrun", 1)
        with patch.object(teardown.subprocess, "run", side_effect=late):
            with self.assertRaises(teardown.SimulatorError):
                self.simctl("list", "devices", "--json")

    def test_a_computer_without_xcode_has_no_simulators(self):
        with (
            patch.object(teardown, "_simctl", teardown.run_simctl),
            patch.object(teardown.subprocess, "run", side_effect=FileNotFoundError),
        ):
            self.assertEqual(teardown.node_simulators("sh-x"), [])


class SymlinkEscapeTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="teardown-symlink-test-")
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.scratch_root = self.root / "Scratch"
        self.worktrees_root = self.root / "Worktrees"
        self.scratch_root.mkdir()
        self.worktrees_root.mkdir()
        self.outside = self.root / "outside-secret"
        make_dir_with_file(self.outside / ".build")

    def test_symlinked_scratch_dir_is_not_scanned(self):
        node_dir = self.scratch_root / "ironroad"
        node_dir.mkdir()
        (node_dir / "pl-escape").symlink_to(self.outside)
        found = teardown.find_build_output(
            self.scratch_root / "ironroad" / "pl-escape",
            max_depth=3,
            allowed_root=self.scratch_root,
        )
        self.assertEqual(found, [])

    def test_gate_status_does_not_follow_a_symlinked_scratch_dir(self):
        node_dir = self.scratch_root / "ironroad"
        node_dir.mkdir()
        (node_dir / "pl-escape").symlink_to(self.outside)
        with self.assertRaisesRegex(SystemExit, "symlinked"):
            teardown.gate_status(
                "pl-escape",
                scratch_root=self.scratch_root,
                worktrees_root=self.worktrees_root,
                **FAKE_SSD_KWARGS,
            )


class StalenessTests(unittest.TestCase):
    """is_stale must weigh ctime as well as mtime (should-fix 6): a tree
    copied with `cp -p`/`rsync -a` keeps the source's old mtime but gets a
    fresh ctime at the moment of the copy. os.utime's own side effect (it
    always refreshes ctime) reproduces that case exactly, with no special
    staging needed — see age()'s docstring."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="teardown-stale-test-")
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)

    def test_old_mtime_but_fresh_ctime_is_not_stale(self):
        d = make_dir_with_file(self.root / "cache", size=100)
        age(d, 72)
        cutoff = (datetime.now() - timedelta(hours=48)).timestamp()
        self.assertFalse(teardown.is_stale(d, cutoff))

    def test_genuinely_untouched_directory_is_stale_against_a_later_cutoff(self):
        # An untouched fixture's mtime and ctime both equal "now" (real
        # test-run time); comparing against a cutoff in the future makes
        # both read as stale without needing to falsify ctime, which the OS
        # will not allow.
        d = make_dir_with_file(self.root / "cache", size=100)
        cutoff = (datetime.now() + timedelta(hours=1)).timestamp()
        self.assertTrue(teardown.is_stale(d, cutoff))

    def test_find_command_checks_both_mtime_and_ctime(self):
        d = make_dir_with_file(self.root / "cache", size=100)
        captured = {}
        real_run = subprocess.run

        def spy(cmd, *a, **kw):
            captured["cmd"] = cmd
            return real_run(cmd, *a, **kw)

        with patch.object(teardown.subprocess, "run", side_effect=spy):
            teardown.is_stale(d, datetime.now().timestamp())
        self.assertIn("-newermt", captured["cmd"])
        self.assertIn("-newerct", captured["cmd"])


class LsofPlausibilityTests(unittest.TestCase):
    def test_partial_snapshot_is_untrusted_even_with_many_paths(self):
        lines = "\n".join(f"n/fake/path/{i}" for i in range(200))
        fake = subprocess.CompletedProcess(
            ["lsof"], 1, stdout=lines, stderr="permission denied"
        )
        with patch.object(teardown.subprocess, "run", return_value=fake):
            self.assertIsNone(teardown._list_open_paths())

    def setUp(self):
        patcher = patch.object(teardown, "_open_paths_cache", None)
        patcher.start()
        self.addCleanup(patcher.stop)

    def test_implausibly_small_snapshot_is_untrusted(self):
        fake = subprocess.CompletedProcess(
            ["lsof"], 0, stdout="p1\nftxt\nn/only/one/file\n", stderr=""
        )
        with patch.object(teardown.subprocess, "run", return_value=fake):
            self.assertIsNone(teardown._list_open_paths())
            self.assertTrue(teardown.default_lsof(Path("/anything")))

    def test_plausible_snapshot_is_trusted(self):
        lines = "\n".join(f"n/fake/path/{i}" for i in range(200))
        fake = subprocess.CompletedProcess(["lsof"], 0, stdout=lines, stderr="")
        with patch.object(teardown.subprocess, "run", return_value=fake):
            paths = teardown._list_open_paths()
            self.assertIsNotNone(paths)
            self.assertEqual(len(paths), 200)


class CliParsingTests(unittest.TestCase):
    def test_dry_run_alone(self):
        dry_run, root = teardown._parse_sweep_args(["--dry-run"])
        self.assertTrue(dry_run)
        self.assertIsNone(root)

    def test_root_with_value(self):
        dry_run, root = teardown._parse_sweep_args(["--root", "/tmp/somewhere"])
        self.assertFalse(dry_run)
        self.assertEqual(root, Path("/tmp/somewhere"))

    def test_unknown_flag_raises(self):
        with self.assertRaises(SystemExit):
            teardown._parse_sweep_args(["--dryrun"])

    def test_root_missing_value_raises(self):
        with self.assertRaises(SystemExit):
            teardown._parse_sweep_args(["--root"])

    def test_cli_rejects_unknown_sweep_flag_without_running_a_real_sweep(self):
        with patch.object(teardown, "sweep") as sweep_mock:
            with self.assertRaises(SystemExit):
                teardown.main(["sweep", "--dryrun"])
            sweep_mock.assert_not_called()

    def test_cli_rejects_extra_argument_to_install_schedule(self):
        with patch.object(teardown, "install_schedule") as install_mock:
            self.assertEqual(teardown.main(["install-schedule", "extra"]), 2)
            install_mock.assert_not_called()


class InstallScheduleTests(unittest.TestCase):
    def test_refuses_outside_primary_checkout(self):
        with self.assertRaises(SystemExit):
            teardown.install_schedule(primary_checkout=Path("/nonexistent/elsewhere"))

    def test_writes_plist_and_bootouts_before_bootstrap(self):
        calls = []

        def fake_run(args, **kwargs):
            calls.append(list(args))
            return subprocess.CompletedProcess(args, 0)

        here = Path(teardown.__file__).resolve()
        primary_checkout = here.parents[2]  # tools/roadmap/teardown.py -> repo root
        with tempfile.TemporaryDirectory() as d:
            fake_plist = Path(d) / "agent.plist"
            with patch.object(teardown, "LAUNCH_AGENT_PATH", fake_plist):
                teardown.install_schedule(
                    run=fake_run, primary_checkout=primary_checkout
                )
                self.assertTrue(fake_plist.exists())
                content = plistlib.loads(fake_plist.read_bytes())
        self.assertEqual(content["ProgramArguments"][-2:], ["sweep", "--dry-run"])
        self.assertEqual(content["Label"], teardown.LAUNCH_AGENT_LABEL)
        self.assertEqual(content["StartCalendarInterval"], {"Hour": 4, "Minute": 30})
        self.assertEqual(calls[0][:2], ["launchctl", "bootout"])
        self.assertEqual(calls[1][:2], ["launchctl", "bootstrap"])

    def test_uninstall_bootouts_and_removes_plist(self):
        calls = []

        def fake_run(args, **kwargs):
            calls.append(list(args))
            return subprocess.CompletedProcess(args, 0)

        with tempfile.TemporaryDirectory() as d:
            fake_plist = Path(d) / "agent.plist"
            fake_plist.write_text("placeholder")
            with patch.object(teardown, "LAUNCH_AGENT_PATH", fake_plist):
                teardown.uninstall_schedule(run=fake_run)
                self.assertFalse(fake_plist.exists())
        self.assertEqual(calls[0][:2], ["launchctl", "bootout"])


class GitWorktreeRemovalTests(GitFixtureMixin, unittest.TestCase):
    def test_clean_merged_worktree_is_removed(self):
        path = self.add_worktree("pl-clean")
        removed, reason = teardown.remove_worktree(path, cwd=self.main)
        self.assertTrue(removed, reason)
        self.assertFalse(path.exists())

    def test_dirty_worktree_is_kept(self):
        path = self.add_worktree("pl-dirty")
        (path / "scratch.txt").write_text("uncommitted")
        removed, reason = teardown.remove_worktree(path, cwd=self.main)
        self.assertFalse(removed)
        self.assertIn("uncommitted", reason)
        self.assertTrue(path.exists())

    def test_worktree_ahead_of_origin_master_is_kept(self):
        path = self.add_worktree("pl-ahead")
        (path / "new.txt").write_text("work")
        self.git(path, "add", ".")
        self.git(path, "commit", "-q", "-m", "ahead of master")
        removed, reason = teardown.remove_worktree(path, cwd=self.main)
        self.assertFalse(removed)
        self.assertIn("not contained", reason)
        self.assertTrue(path.exists())

    def test_current_checkout_is_left_with_a_command_to_run_elsewhere(self):
        path = self.add_worktree("pl-current")
        removed, reason = teardown.remove_worktree(path, cwd=path)
        self.assertFalse(removed)
        self.assertIn(str(path), reason)
        self.assertTrue(path.exists())

    def test_missing_worktree_path_reports_none_to_remove(self):
        removed, reason = teardown.remove_worktree(
            self.folder / "Worktrees" / "ironroad" / "no-such-worktree", cwd=self.main
        )
        self.assertFalse(removed)
        self.assertIn("no worktree", reason)

    # ---- the blocker: ignored files `git status --porcelain` alone can't see ----

    def test_worktree_holding_qa_credentials_and_database_is_kept(self):
        # The real case: Worktrees/ironroad/log-lifts held tools/qa/data/qa.env
        # and qa.sqlite. `git worktree remove` deletes ignored files along
        # with everything else, and plain `git status --porcelain` never
        # lists them, so without the --ignored check this worktree looked
        # "clean" and the credentials and database would have been
        # destroyed the moment it was also merged and stale.
        path = self.add_worktree("pl-qa-data")
        (path / "tools" / "qa" / "data").mkdir(parents=True)
        (path / "tools" / "qa" / "data" / "qa.env").write_text("SECRET=1")
        (path / "tools" / "qa" / "data" / "qa.sqlite").write_bytes(b"fake-db")
        removed, reason = teardown.remove_worktree(path, cwd=self.main)
        self.assertFalse(removed)
        self.assertIn("ignored files", reason)
        self.assertTrue(path.exists())
        self.assertTrue((path / "tools" / "qa" / "data" / "qa.sqlite").exists())

    def test_worktree_with_only_regenerable_ignored_output_is_removed(self):
        path = self.add_worktree("pl-only-build")
        (path / ".build").mkdir()
        (path / ".build" / "obj.o").write_bytes(b"x")
        removed, reason = teardown.remove_worktree(path, cwd=self.main)
        self.assertTrue(removed, reason)
        self.assertFalse(path.exists())

    def test_the_two_built_roadmap_pages_do_not_hold_a_worktree_but_a_neighbour_does(
        self,
    ):
        roadmap = self.main / "docs" / "roadmap"
        roadmap.mkdir(parents=True)
        (roadmap / "tech-tree.json").write_text("{}")
        (self.main / ".gitignore").write_text(GITIGNORE + "\ndocs/roadmap/*.html\n")
        self.git(self.main, "add", ".")
        self.git(self.main, "commit", "-q", "-m", "a roadmap with ignored pages")
        self.git(self.main, "push", "-q", "origin", "master")
        for name, extra in (("pl-pages", ()), ("pl-pages-and-more", ("notes.html",))):
            path = self.add_worktree(name)
            for page in ("index.html", "tech-tree.html", *extra):
                (path / "docs" / "roadmap" / page).write_text("x")
            removed, reason = teardown.remove_worktree(path, cwd=self.main)
            self.assertEqual(removed, not extra, reason)
            if extra:
                self.assertTrue(reason.endswith(": docs/roadmap/notes.html"), reason)

    def test_worktree_with_a_nested_worktree_is_kept(self):
        path = self.add_worktree("pl-outer")
        nested = path / ".claude" / "worktrees" / "inner"
        self.git(
            self.main,
            "worktree",
            "add",
            "-q",
            "-b",
            "pl-inner",
            str(nested),
            "origin/master",
        )
        try:
            removed, reason = teardown.remove_worktree(path, cwd=self.main)
            self.assertFalse(removed)
            self.assertIn("nested worktree", reason)
            self.assertTrue(path.exists())
        finally:
            self.git(self.main, "worktree", "remove", "-f", str(nested))


class WorktreeCandidatesTests(GitFixtureMixin, unittest.TestCase):
    def test_only_ignored_build_and_deriveddata_are_candidates(self):
        path = self.add_worktree("pl-candidates")
        make_dir_with_file(path / ".build")
        make_dir_with_file(path / "DerivedData")
        make_dir_with_file(path / "build")  # not in WORKTREE_TEARDOWN_NAMES at all
        make_dir_with_file(path / "cache")
        candidates = teardown._worktree_top_level_candidates(path)
        self.assertEqual({p.name for p in candidates}, {".build", "DerivedData"})

    def test_a_build_output_name_that_is_not_actually_ignored_is_not_a_candidate(self):
        # A worktree whose .gitignore does not cover .build/: a stray
        # .build here is untracked, not ignored, so check-ignore must
        # refuse it even though the name matches.
        (self.main / ".gitignore").write_text("DerivedData/\n")
        self.git(self.main, "add", ".gitignore")
        self.git(self.main, "commit", "-q", "-m", "narrower gitignore")
        self.git(self.main, "push", "-q", "origin", "master")
        path = self.add_worktree("pl-not-ignored")
        make_dir_with_file(path / ".build")
        self.assertEqual(teardown._worktree_top_level_candidates(path), [])

    def test_symlinked_worktree_dir_yields_no_candidates(self):
        path = self.add_worktree("pl-real")
        link = self.folder / "link-to-worktree"
        link.symlink_to(path)
        self.assertEqual(teardown._worktree_top_level_candidates(link), [])

    def test_run_teardown_keeps_all_worktree_output_when_dirty(
        self,
    ):
        path = self.add_worktree("pl-run-teardown")
        make_dir_with_file(path / ".build")
        make_dir_with_file(path / "DerivedData")
        make_dir_with_file(path / "build")
        make_dir_with_file(path / "cache")
        (path / "dirty.txt").write_text(
            "keep the worktree itself around for inspection"
        )
        with tempfile.TemporaryDirectory(
            prefix="teardown-empty-scratch-"
        ) as scratch_dir:
            result = teardown.run_teardown(
                "pl-run-teardown",
                scratch_root=Path(scratch_dir),
                worktrees_root=path.parent.parent,
                lsof=lambda p: False,
                recheck_lsof=lambda p: False,
                cwd=self.main,
                **FAKE_SSD_KWARGS,
            )
        self.assertTrue((path / ".build").exists())
        self.assertTrue((path / "DerivedData").exists())
        self.assertTrue((path / "build").exists())
        self.assertTrue((path / "cache").exists())
        self.assertFalse(result["worktree_removed"])  # dirty.txt keeps it


class GateStatusWorktreeTests(GitFixtureMixin, unittest.TestCase):
    def test_flags_genuinely_ignored_worktree_build_output(self):
        path = self.add_worktree("pl-gate-w")
        make_dir_with_file(path / ".build")
        with tempfile.TemporaryDirectory(
            prefix="teardown-empty-scratch-"
        ) as scratch_dir:
            reasons = teardown.gate_status(
                "pl-gate-w",
                scratch_root=Path(scratch_dir),
                worktrees_root=path.parent.parent,
                cwd=self.main,
                **FAKE_SSD_KWARGS,
            )
        self.assertTrue(
            any("build output remains at the top level" in r for r in reasons)
        )

    def test_does_not_flag_build_or_cache_names_in_a_worktree(self):
        path = self.add_worktree("pl-gate-safe")
        make_dir_with_file(path / "build")
        make_dir_with_file(path / "cache")
        with tempfile.TemporaryDirectory(
            prefix="teardown-empty-scratch-"
        ) as scratch_dir:
            reasons = teardown.gate_status(
                "pl-gate-safe",
                scratch_root=Path(scratch_dir),
                worktrees_root=path.parent.parent,
                cwd=path,
                **FAKE_SSD_KWARGS,
            )
        self.assertEqual(reasons, [])


class ClaimTeardownWiringTests(unittest.TestCase):
    """claim.py --teardown and the merged/live gate, with teardown's own logic stubbed."""

    def make_tree(self, status="branch", evidence=None):
        return {
            "statuses": [
                {"id": s}
                for s in (
                    "active",
                    "branch",
                    "merged",
                    "live",
                    "done",
                    "dark",
                    "paused",
                    "designed",
                    "open",
                    "blocked",
                    "out",
                )
            ],
            "nodes": [
                {
                    "id": "pl-demo",
                    "area": "platform",
                    "title": "demo",
                    "status": status,
                    "size": "M",
                    "summary": "demo",
                    "branch": "claude/pl-demo",
                    "evidence": evidence or [],
                    "updated": "2026-09-01",
                }
            ],
        }

    def test_teardown_flag_runs_and_records_evidence(self):
        tree = self.make_tree()
        fake_result = {
            "deleted": [Path("/scratch/.build")],
            "skipped": [],
            "errors": [],
            "freed_bytes": 5_000_000_000,
            "worktree_removed": True,
            "worktree_reason": "clean and merged into origin/master",
        }
        with (
            patch.object(claim, "load", return_value=tree),
            patch.object(claim, "save") as save,
            patch.object(claim, "rebuild", return_value=0),
            patch.object(teardown, "run_teardown", return_value=fake_result) as run,
        ):
            self.assertEqual(claim.main(["pl-demo", "--teardown"]), 0)
            run.assert_called_once_with("pl-demo")
        evidence = tree["nodes"][0]["evidence"]
        self.assertEqual(len(evidence), 1)
        self.assertIn("freed 5.0 GB", evidence[0])
        self.assertIn("worktree removed", evidence[0])
        save.assert_called_once()

    def test_teardown_says_what_it_kept_on_the_macs_disk_and_why(self):
        result = {
            "deleted": [],
            "skipped": [],
            "errors": [],
            "freed_bytes": 0,
            "worktree_removed": True,
            "worktree_reason": "",
            "mac_folder_left": [Path("/caches/ironroad-pl-demo/a.xcresult")],
            "simulators_deleted": ["pl-demo iPhone"],
            "simulators_kept": [("pl-demo Watch", "it is running")],
        }
        with (
            patch.object(claim, "load", side_effect=self.make_tree),
            patch.object(claim, "save"),
            patch.object(claim, "rebuild", return_value=0),
            patch.object(teardown, "run_teardown", return_value=result),
            contextlib.redirect_stdout(io.StringIO()) as output,
        ):
            claim.main(["pl-demo", "--teardown"])
        for words in (
            "/caches/ironroad-pl-demo/a.xcresult",
            "deleted simulator: pl-demo iPhone",
            "pl-demo Watch: it is running",
        ):
            self.assertIn(words, output.getvalue())

    def test_a_release_names_what_no_teardown_will_find(self):
        with (
            tempfile.TemporaryDirectory() as folder,
            patch.object(claim, "load", side_effect=self.make_tree),
            patch.object(claim, "branch", return_value="claude/pl-demo"),
            patch.object(claim, "save"),
            patch.object(claim, "rebuild", return_value=0),
            patch.object(teardown, "gate_status", return_value=[]),
            patch.object(teardown, "MAC_CACHES_ROOT", Path(folder)),
            patch.object(teardown, "_simctl", FakeSimctl(("demo Watch", "Shutdown"))),
            contextlib.redirect_stdout(io.StringIO()) as output,
        ):
            (Path(folder) / "ironroad-demo").mkdir()
            claim.main(["pl-demo", "--release", "merged", "--evidence", "tests"])
        self.assertIn(f"{folder}/ironroad-demo", output.getvalue())
        self.assertIn("demo Watch", output.getvalue())

    def test_teardown_and_release_together_is_refused(self):
        with (
            patch.object(claim, "load", return_value=self.make_tree()),
            patch.object(claim, "save") as save,
            patch.object(claim, "rebuild") as rebuild,
            patch.object(teardown, "run_teardown") as run,
            patch.object(teardown, "gate_status") as gate,
        ):
            with self.assertRaises(SystemExit):
                claim.main(["pl-demo", "--teardown", "--release", "merged"])
            save.assert_not_called()
            rebuild.assert_not_called()
            run.assert_not_called()
            gate.assert_not_called()

    def test_merged_release_refused_while_gate_finds_remaining_resources(self):
        tree = self.make_tree()
        with (
            patch.object(claim, "load", return_value=tree),
            patch.object(claim, "branch", return_value="claude/pl-demo"),
            patch.object(claim, "save") as save,
            patch.object(claim, "rebuild", return_value=0),
            patch.object(
                teardown,
                "gate_status",
                return_value=["build output remains under Scratch/ironroad/pl-demo"],
            ),
        ):
            with self.assertRaises(SystemExit):
                claim.main(["pl-demo", "--release", "merged", "--evidence", "tests"])
            save.assert_not_called()

    def test_merged_release_allowed_once_gate_is_clear(self):
        tree = self.make_tree()
        with (
            patch.object(claim, "load", return_value=tree),
            patch.object(claim, "branch", return_value="claude/pl-demo"),
            patch.object(claim, "save") as save,
            patch.object(claim, "rebuild", return_value=0),
            patch.object(teardown, "gate_status", return_value=[]) as gate,
        ):
            self.assertEqual(
                claim.main(["pl-demo", "--release", "merged", "--evidence", "tests"]), 0
            )
            gate.assert_called_once_with("pl-demo")
            save.assert_called_once()
        self.assertEqual(tree["nodes"][0]["status"], "merged")

    def test_a_release_says_where_it_looked_when_it_found_nothing(self):
        # A worktree may have a name of its own, or be on the other Mac's drive.
        with (
            tempfile.TemporaryDirectory() as folder,
            patch.object(claim, "load", side_effect=self.make_tree),
            patch.object(claim, "branch", return_value="claude/pl-demo"),
            patch.object(claim, "save"),
            patch.object(claim, "rebuild", return_value=0),
            patch.object(teardown, "gate_status", return_value=[]),
            patch.object(teardown, "SCRATCH_ROOT", Path(folder) / "Scratch"),
            patch.object(teardown, "WORKTREES_ROOT", Path(folder) / "Worktrees"),
        ):
            for looked_at_something in (False, True):
                with contextlib.redirect_stdout(io.StringIO()) as output:
                    claim.main(["pl-demo", "--release", "merged", "--evidence", "tests"])
                said = output.getvalue()
                self.assertEqual("git worktree list" in said, not looked_at_something)
                self.assertEqual(f"{folder}/Worktrees/ironroad/pl-demo" in said, not looked_at_something)
                (Path(folder) / "Scratch/ironroad/pl-demo").mkdir(parents=True, exist_ok=True)

    def test_every_finished_status_is_gated(self):
        for status in ("merged", "live", "done", "dark"):
            with (
                self.subTest(status),
                patch.object(claim, "load", side_effect=self.make_tree),
                patch.object(claim, "branch", return_value="claude/pl-demo"),
                patch.object(claim, "save") as save,
                patch.object(claim, "rebuild", return_value=0),
                patch.object(teardown, "gate_status", return_value=["simulators remain"]),
            ):
                with self.assertRaisesRegex(SystemExit, "simulators remain"):
                    claim.main(["pl-demo", "--release", status, "--switched-off-by", "x"])
                save.assert_not_called()

    def test_live_release_is_gated_too(self):
        tree = self.make_tree()
        with (
            patch.object(claim, "load", return_value=tree),
            patch.object(claim, "branch", return_value="claude/pl-demo"),
            patch.object(claim, "save") as save,
            patch.object(claim, "rebuild", return_value=0),
            patch.object(
                teardown, "gate_status", return_value=["worktree still exists"]
            ),
        ):
            with self.assertRaises(SystemExit):
                claim.main(["pl-demo", "--release", "live", "--evidence", "tests"])
            save.assert_not_called()

    def test_keep_resources_bypasses_gate_and_records_reason(self):
        tree = self.make_tree()
        with (
            patch.object(claim, "load", return_value=tree),
            patch.object(claim, "branch", return_value="claude/pl-demo"),
            patch.object(claim, "save") as save,
            patch.object(claim, "rebuild", return_value=0),
            patch.object(teardown, "gate_status") as gate,
        ):
            self.assertEqual(
                claim.main(
                    [
                        "pl-demo",
                        "--release",
                        "merged",
                        "--evidence",
                        "tests",
                        "--keep-resources",
                        "rehearsal",
                        "machine",
                        "kept",
                        "for",
                        "sign-off",
                    ]
                ),
                0,
            )
            gate.assert_not_called()
            save.assert_called_once()
        self.assertTrue(
            any(
                "kept resources" in e and "rehearsal machine kept for sign-off" in e
                for e in tree["nodes"][0]["evidence"]
            )
        )

    def test_empty_keep_resources_reason_is_refused(self):
        tree = self.make_tree()
        with (
            patch.object(claim, "load", return_value=tree),
            patch.object(claim, "branch", return_value="claude/pl-demo"),
            patch.object(claim, "save") as save,
        ):
            with self.assertRaises(SystemExit):
                claim.main(
                    [
                        "pl-demo",
                        "--release",
                        "merged",
                        "--evidence",
                        "tests",
                        "--keep-resources",
                    ]
                )
            save.assert_not_called()

    def test_keep_resources_with_non_merged_live_status_is_refused(self):
        tree = self.make_tree()
        with (
            patch.object(claim, "load", return_value=tree),
            patch.object(claim, "branch", return_value="claude/pl-demo"),
            patch.object(claim, "save") as save,
        ):
            with self.assertRaises(SystemExit):
                claim.main(
                    [
                        "pl-demo",
                        "--release",
                        "branch",
                        "--evidence",
                        "tests",
                        "--keep-resources",
                        "not applicable",
                    ]
                )
            save.assert_not_called()

    def test_branch_release_is_never_gated(self):
        tree = self.make_tree()
        with (
            patch.object(claim, "load", return_value=tree),
            patch.object(claim, "branch", return_value="claude/pl-demo"),
            patch.object(claim, "save") as save,
            patch.object(claim, "rebuild", return_value=0),
            patch.object(teardown, "gate_status") as gate,
        ):
            self.assertEqual(
                claim.main(["pl-demo", "--release", "branch", "--evidence", "tests"]), 0
            )
            gate.assert_not_called()
            save.assert_called_once()

    def test_paused_and_designed_and_open_and_blocked_and_out_are_never_gated(self):
        for status, extra in (
            ("paused", ["--reason", "checkpoint"]),
            ("designed", []),
            ("open", []),
            ("blocked", ["--blocker", "ollie: pick a design"]),
            ("out", []),
        ):
            tree = self.make_tree()
            with (
                patch.object(claim, "load", return_value=tree),
                patch.object(claim, "branch", return_value="claude/pl-demo"),
                patch.object(claim, "save") as save,
                patch.object(claim, "rebuild", return_value=0),
                patch.object(teardown, "gate_status") as gate,
            ):
                self.assertEqual(
                    claim.main(["pl-demo", "--release", status, *extra]), 0
                )
                gate.assert_not_called()
                save.assert_called_once()

    def test_new_rejects_invalid_node_id(self):
        tree = {"nodes": [], "areas": [{"id": "platform"}]}
        with (
            patch.object(claim, "load", return_value=tree),
            patch.object(claim, "branch", return_value="claude/x"),
            patch.object(claim, "save") as save,
        ):
            with self.assertRaises(SystemExit):
                claim.main(["--new", "Bad_ID!", "--area", "platform", "doing work"])
            save.assert_not_called()


class SweepTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="teardown-sweep-test-")
        self.addCleanup(self.tmp.cleanup)
        self.volume = Path(self.tmp.name) / "FakeSSD"
        self.volume.mkdir()
        self.scratch = self.volume / "MacOffload" / "Development" / "Scratch"
        self.scratch.mkdir(parents=True)
        self.fake_info = {
            "VolumeUUID": "FAKE-UUID",
            "MountPoint": str(self.volume),
            "Writable": True,
        }
        # Fixtures created "now" (untouched) read as stale against this
        # advanced cutoff, without needing to falsify their real ctime.
        self.future_now = datetime.now() + timedelta(hours=100)

    def sweep(self, **kwargs):
        defaults = dict(
            root=self.scratch,
            lsof=lambda p: False,
            recheck_lsof=lambda p: False,
            now=self.future_now,
            volume=self.volume,
            uuid="FAKE-UUID",
            is_mount=lambda p: True,
            volume_info=lambda: self.fake_info,
            scratch_root=self.scratch,
        )
        defaults.update(kwargs)
        return teardown.sweep(**defaults)

    def test_destructive_sweep_refused_without_retention_proof(self):
        build = make_dir_with_file(self.scratch / "ironroad" / "unresolved" / ".build")
        with self.assertRaisesRegex(SystemExit, "retention|report-only"):
            self.sweep(dry_run=False)
        self.assertTrue(build.exists())

    def test_report_lists_old_candidates_but_preserves_everything(self):
        old = make_dir_with_file(self.scratch / "ironroad" / "pl-old" / ".build")
        fresh = make_dir_with_file(self.scratch / "ironroad" / "pl-fresh" / "build")
        push_mtime_ahead(fresh, 200)
        evidence = make_dir_with_file(self.scratch / "ironroad" / "pl-old" / "evidence")
        result = self.sweep(dry_run=True)
        self.assertEqual([p for p, _ in result["held"]], [old])
        self.assertEqual(result["deleted"], [])
        self.assertEqual(result["total_bytes"], 0)
        for p in (old, fresh, evidence):
            self.assertTrue((p / "object.o").exists())
        self.assertFalse((self.scratch / "_sweeps").exists())

    def test_report_keeps_open_candidates_separate(self):
        path = make_dir_with_file(self.scratch / "ironroad" / "pl-open" / "cache")
        result = self.sweep(dry_run=True, lsof=lambda p: True)
        self.assertEqual(result["held"], [])
        self.assertEqual(result["skipped"], [path])
        self.assertTrue(path.exists())

    def test_report_refuses_wrong_or_unmounted_ssd(self):
        for overrides in ({"uuid": "wrong"}, {"is_mount": lambda p: False}):
            with self.subTest(overrides=overrides), self.assertRaises(SystemExit):
                self.sweep(dry_run=True, **overrides)

    def test_report_refuses_symlink_or_outside_root(self):
        outside = self.volume / "Archives"
        outside.mkdir()
        link = self.scratch / "link"
        link.symlink_to(outside)
        for root in (outside, link):
            with self.subTest(root=root), self.assertRaises(SystemExit):
                self.sweep(dry_run=True, root=root)

    def test_report_excludes_fleet_and_worktrees(self):
        paths = [
            self.scratch / "fleet-qa" / "worker" / "cache",
            self.scratch.parent / "Worktrees" / "ironroad" / "pl-a" / "DerivedData",
        ]
        for path in paths:
            make_dir_with_file(path)
        self.assertEqual(self.sweep(dry_run=True)["held"], [])
        self.assertTrue(all(path.exists() for path in paths))

    def test_no_destructive_code_or_receipt_is_reached(self):
        make_dir_with_file(self.scratch / "ironroad" / "pl-hold" / "cache")
        with patch.object(
            teardown.shutil, "rmtree", side_effect=AssertionError("delete")
        ):
            result = self.sweep(dry_run=True)
        self.assertTrue(result["report_only"])
        self.assertFalse((self.scratch / "_sweeps").exists())


if __name__ == "__main__":
    unittest.main()
