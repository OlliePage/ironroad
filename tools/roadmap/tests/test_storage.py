"""Temporary roadmap copies must have a validated external destination on macOS."""
import importlib
import os
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import git_hooks
import storage
from types import SimpleNamespace
import tempfile
import shutil
import subprocess


class SnapshotStorageTests(unittest.TestCase):
    def test_snapshot_supplies_explicit_destination(self):
        class StopBeforeCopy(Exception):
            pass
        validated = Path("/validated-external-test-destination")
        with patch.object(storage, "scratch_root", return_value=validated), patch.object(git_hooks.tempfile, "TemporaryDirectory", side_effect=StopBeforeCopy) as make:
            with self.assertRaises(StopBeforeCopy):
                git_hooks.check_snapshot(Path.cwd(), "unused")
        self.assertEqual(make.call_args.kwargs.get("dir"), validated, "snapshot must use validated storage")


class StoragePreflightTests(unittest.TestCase):
    def setUp(self):
        self.environment = patch.dict(os.environ)
        self.environment.start()
        self.addCleanup(self.environment.stop)
        os.environ.pop("IRONROAD_ROADMAP_SCRATCH_ROOT", None)

    def test_explicit_laptop_override_still_checks_space_and_writability(self):
        with tempfile.TemporaryDirectory() as directory, patch.object(storage.sys, "platform", "darwin"):
            destination = Path(directory) / "laptop-roadmap"
            with patch.dict(os.environ, IRONROAD_ROADMAP_SCRATCH_ROOT=str(destination)), patch.object(storage, "volume_info") as disk_info:
                with patch.object(storage.shutil, "disk_usage", return_value=SimpleNamespace(free=0)):
                    with self.assertRaisesRegex(ValueError, "free bytes"):
                        storage.scratch_root()
                    self.assertFalse(destination.exists())
                with patch.object(storage.os, "access", return_value=False):
                    with self.assertRaisesRegex(ValueError, "not writable"):
                        storage.scratch_root()
                    self.assertFalse(destination.exists())
                self.assertEqual(storage.scratch_root(), destination.resolve())
                disk_info.assert_not_called()

    def test_explicit_override_rejects_empty_and_relative_paths(self):
        for value in ["", "relative"]:
            with patch.dict(os.environ, IRONROAD_ROADMAP_SCRATCH_ROOT=value), patch.object(Path, "mkdir") as mkdir:
                with self.assertRaisesRegex(ValueError, "absolute path"):
                    storage.scratch_root()
                mkdir.assert_not_called()

    def test_each_mac_uses_the_drive_its_releases_use(self):
        # Copied: this file also runs alone, in the few files a publication checks out.
        with patch.object(sys, "path", [str(Path(__file__).resolve().parents[3] / "tools" / "scripts"), *sys.path]):
            import approved_ssd
        self.assertEqual(storage.APPROVED_VOLUMES, approved_ssd.APPROVED_VOLUMES)
        self.addCleanup(importlib.reload, storage)
        for mounted, uuid in approved_ssd.APPROVED_VOLUMES:
            with self.subTest(mounted=mounted), patch.object(Path, "is_mount", lambda path: str(path) == mounted):
                importlib.reload(storage)
                self.assertEqual((storage.VOLUME, storage.VOLUME_UUID), (Path(mounted), uuid))
                self.assertTrue(storage.SCRATCH.is_relative_to(mounted))

    def test_macos_refuses_missing_mount_before_writing(self):
        with patch.object(storage.sys, "platform", "darwin"), patch.object(Path, "is_mount", return_value=False), patch.object(Path, "mkdir") as mkdir:
            with self.assertRaisesRegex(ValueError, "not mounted"):
                storage.scratch_root()
            mkdir.assert_not_called()

    def test_macos_refuses_wrong_uuid_or_read_only_before_writing(self):
        correct = dict(VolumeUUID=storage.VOLUME_UUID, MountPoint=str(storage.VOLUME), Writable=True)
        for change in [dict(VolumeUUID="wrong"), dict(Writable=False), dict(MountPoint="/wrong")]:
            with self.subTest(change=change), patch.object(storage.sys, "platform", "darwin"), patch.object(Path, "is_mount", return_value=True), patch.object(storage, "volume_info", return_value=correct | change), patch.object(Path, "mkdir") as mkdir:
                with self.assertRaisesRegex(ValueError, "identity or write"):
                    storage.scratch_root()
                mkdir.assert_not_called()

    def test_explicit_linux_tmpdir_and_free_space(self):
        with tempfile.TemporaryDirectory() as directory, patch.object(storage.sys, "platform", "linux"), patch.dict(os.environ, TMPDIR=directory):
            expected = Path(directory).resolve() / "ironroad-roadmap"
            with patch.object(storage.shutil, "disk_usage", return_value=SimpleNamespace(free=0)):
                with self.assertRaisesRegex(ValueError, "free bytes"):
                    storage.scratch_root()
                self.assertFalse(expected.exists())
            with patch.object(storage.os, "access", return_value=False):
                with self.assertRaisesRegex(ValueError, "not writable"):
                    storage.scratch_root()
                self.assertFalse(expected.exists())
            self.assertEqual(storage.scratch_root(), expected)

    def test_linux_requires_explicit_absolute_tmpdir(self):
        for value in ["", "relative"]:
            with patch.object(storage.sys, "platform", "linux"), patch.dict(os.environ, TMPDIR=value):
                with self.assertRaisesRegex(ValueError, "absolute TMPDIR"):
                    storage.scratch_root()

    def test_macos_rejects_scratch_symlink_outside_volume(self):
        correct = dict(VolumeUUID=storage.VOLUME_UUID, MountPoint=str(storage.VOLUME), Writable=True)
        with patch.object(storage.sys, "platform", "darwin"), patch.object(Path, "is_mount", return_value=True), patch.object(storage, "volume_info", return_value=correct), patch.object(storage, "SCRATCH", Path("/private/tmp")), patch.object(Path, "mkdir") as mkdir:
            with self.assertRaisesRegex(ValueError, "outside approved"):
                storage.scratch_root()
            mkdir.assert_not_called()


class PublicationStorageTests(unittest.TestCase):
    def test_sparse_roadmap_publication_runs_offline_without_internal_build_copy(self):
        tools = Path(__file__).resolve().parents[1]
        with tempfile.TemporaryDirectory() as directory:
            folder = Path(directory)
            root, origin, mirror = [folder / name for name in ("repo", "origin.git", "mirror.git")]
            root.mkdir()
            env = dict(os.environ, GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1",
                       GIT_AUTHOR_NAME="test", GIT_AUTHOR_EMAIL="test@example.invalid",
                       GIT_COMMITTER_NAME="test", GIT_COMMITTER_EMAIL="test@example.invalid",
                       ROADMAP_PAGES_REMOTE=str(mirror), PYTHONDONTWRITEBYTECODE="1")
            def git(*args):
                return subprocess.check_output(["git", "-C", str(root), *args], env=env, stderr=subprocess.PIPE, text=True).strip()
            git("init", "-q", "-b", "master")
            for name in (*git_hooks.SNAPSHOT_FILES, "tools/roadmap/merge_graph.py", "tools/roadmap/publish_pages.sh", "tools/roadmap/storage.py"):
                target = root / name
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(tools.parents[1] / name, target)
            subprocess.run([sys.executable, str(root / git_hooks.SNAPSHOT_FILES[-1])], env=env, check=True, capture_output=True)
            (root / "unrelated-source.txt").write_text("must not populate the sparse workspace")
            git("add", ".")
            git("commit", "-qm", "fixture")
            initial = git("rev-parse", "HEAD")
            for remote in (origin, mirror):
                subprocess.run(["git", "init", "-q", "--bare", str(remote)], env=env, check=True)
            git("remote", "add", "origin", str(origin))
            git("push", "-q", "origin", "master")
            result = subprocess.run(["bash", str(tools / "push_roadmap_to_master.sh"), "fixture"], cwd=root, env=env, capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertIn("artifact preview at", result.stdout)
            self.assertFalse((root / ".build").exists())
            self.assertEqual(git("rev-parse", "HEAD"), initial)
            self.assertEqual(git("worktree", "list", "--porcelain").count("worktree "), 1)


if __name__ == "__main__":
    unittest.main()
