"""Caller contract only: no network, real Swift, or database copies."""
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).parents[1]))
import snapshot_rehearsal as rehearsal


class FakeState:
    def __init__(self, directory):
        self.directory = directory
        self.values = {"label": "test", "downloaded": True, "download_dir": str(directory)}

    def __getitem__(self, key):
        return self.values.get(key)

    def require(self, *keys):
        assert all(self[key] for key in keys)

    def update(self, **values):
        self.values.update(values)


class SnapshotRehearsalWorkdirTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="caller contract ")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.state = FakeState(self.root)
        self.options = SimpleNamespace(build_work_root=False)

    def test_rehearse_passes_per_attempt_workdir_and_records_it(self):
        build_root = self.root / "build root with spaces"
        with patch.object(rehearsal, "select_build_work_root", return_value=build_root), \
             patch.object(rehearsal, "check_path"), \
             patch.object(rehearsal, "check_git_tree", return_value=("head", "head", ["v1"])), \
             patch.object(rehearsal, "ledger", return_value=["v1"]), \
             patch.object(rehearsal, "run", return_value=subprocess.CompletedProcess([], 0)) as run:
            rehearsal.rehearse(self.state, self.options)
        command = run.call_args_list[-1].args[0]
        work = build_root / "test" / "attempt-1"
        self.assertEqual(command[-2:], ["--work-dir", work])
        self.assertEqual(self.state["rehearsal_attempts"][0]["work_dir"], str(work))

    def test_explicit_prompted_local_root_is_persisted_and_reused(self):
        local = self.root / "laptop build root"
        with patch.object(rehearsal, "answer", return_value=str(local)), \
             patch.object(rehearsal, "BUILD_SSD", Path("/Volumes/test-only-other-volume")), \
             patch.object(rehearsal, "run") as run:
            selected = rehearsal.select_build_work_root(self.state, SimpleNamespace(build_work_root=True))
            reused = rehearsal.select_build_work_root(self.state, self.options)
        self.assertEqual(selected, local)
        self.assertEqual(reused, local)
        self.assertEqual(self.state["build_work_root"], str(local))
        run.assert_not_called()

    def test_missing_ssd_does_not_fall_back_or_create_attempt(self):
        with patch.object(rehearsal, "run", side_effect=rehearsal.RehearsalError("missing disk")), \
             patch.object(rehearsal, "check_path"), \
             patch.object(rehearsal, "check_git_tree", return_value=("head", "head", ["v1"])):
            with self.assertRaises(rehearsal.RehearsalError):
                rehearsal.rehearse(self.state, self.options)
        self.assertFalse((self.root / "attempts").exists())
        self.assertIsNone(self.state["build_work_root"])

    def test_relative_or_empty_prompt_is_rejected(self):
        for value in ["relative", "", "/"]:
            with self.subTest(value=value), patch.object(rehearsal, "answer", return_value=value):
                with self.assertRaises(rehearsal.RehearsalError):
                    rehearsal.select_build_work_root(self.state, SimpleNamespace(build_work_root=True))

    def test_ssd_identity_capacity_and_writability_fail_before_saving(self):
        valid = dict(MountPoint=str(rehearsal.BUILD_SSD), VolumeUUID=rehearsal.BUILD_SSD_UUID,
                     Writable=True, WritableMedia=True, WritableVolume=True, FreeSpace=7 * 1024**3)
        for changed in [dict(VolumeUUID="wrong"), dict(MountPoint="/"),
                        dict(WritableVolume=False), dict(FreeSpace=1024)]:
            result = subprocess.CompletedProcess([], 0, plistlib.dumps(dict(valid, **changed)).decode())
            with self.subTest(changed=changed), patch.object(rehearsal, "run", return_value=result), \
                 patch.object(rehearsal.os.path, "ismount", return_value=True), \
                 patch.object(rehearsal.os, "access", return_value=True):
                with self.assertRaises(rehearsal.RehearsalError):
                    rehearsal.select_build_work_root(self.state, self.options)
                self.assertIsNone(self.state["build_work_root"])

    def test_insufficient_local_space_does_not_save_choice(self):
        with patch.object(rehearsal, "answer", return_value=str(self.root / "laptop")), \
             patch.object(rehearsal, "BUILD_SSD", Path("/Volumes/test-only-other-volume")), \
             patch.object(rehearsal.shutil, "disk_usage", return_value=SimpleNamespace(free=1024)):
            with self.assertRaises(rehearsal.RehearsalError):
                rehearsal.select_build_work_root(self.state, SimpleNamespace(build_work_root=True))
        self.assertIsNone(self.state["build_work_root"])

    def test_malformed_volume_record_fails_closed(self):
        for value in [[], {"FreeSpace": "many"}]:
            result = subprocess.CompletedProcess([], 0, plistlib.dumps(value).decode())
            with self.subTest(value=value), patch.object(rehearsal, "run", return_value=result):
                with self.assertRaises(rehearsal.RehearsalError):
                    rehearsal.select_build_work_root(self.state, self.options)
            self.assertIsNone(self.state["build_work_root"])


if __name__ == "__main__":
    unittest.main()
