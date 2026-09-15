"""Storage guard regression tests; no mounts, directories or exclusions changed."""
import importlib.util
from pathlib import Path
import plistlib
from types import SimpleNamespace
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("calibration_run", Path(__file__).with_name("run.py"))
runner = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runner)


class BuildStorageTests(unittest.TestCase):
    volume = Path("/Volumes/2TB SSD_Storage")
    build = volume / "MacOffload/Development/Scratch/ironroad/test-storage-guard"
    metadata = {
        "VolumeUUID": "74D12A56-7E2E-3D69-8DC7-16D8FA0AA851",
        "MountPoint": str(volume),
        "ReadOnlyVolume": False,
    }

    def check(self, metadata):
        with patch.object(runner.shutil, "disk_usage", return_value=SimpleNamespace(free=50 * 1024**3)), \
                patch.object(runner, "execute", return_value=SimpleNamespace(stdout=plistlib.dumps(metadata))), \
                patch.object(Path, "mkdir"):
            runner.check_build_storage(self.build)

    def test_diskutil_mount_point_proves_approved_volume_is_mounted(self):
        # diskutil on the supported Mac supplies MountPoint, not a Mounted key.
        self.check(self.metadata)

    def test_wrong_volume_location_identity_or_writability_is_rejected(self):
        for key, value in (("MountPoint", "/Volumes/Other"), ("VolumeUUID", "wrong"), ("ReadOnlyVolume", True)):
            with self.subTest(key=key), self.assertRaises(SystemExit):
                self.check({**self.metadata, key: value})
        with self.subTest(key="unmounted"), self.assertRaises(SystemExit):
            self.check({key: value for key, value in self.metadata.items() if key != "MountPoint"})


class VisualReportLaunchTests(unittest.TestCase):
    def test_successful_simulation_opens_its_visual_report(self):
        inputs = iter(["/tmp/test-build", "", "relative-results"])
        commands = []
        def execute(command, **kwargs):
            commands.append(command)
            return SimpleNamespace(returncode=0)
        with patch("sys.argv", ["run.py", "run"]), patch("builtins.input", side_effect=lambda _: next(inputs)), \
                patch.object(runner, "check_build_storage"), patch.object(runner, "execute", side_effect=execute), \
                patch("sys.platform", "darwin"), patch.object(Path, "is_file", return_value=True):
            with self.assertRaises(SystemExit) as outcome:
                runner.main()
        self.assertEqual(outcome.exception.code, 0)
        root = Path(runner.__file__).resolve().parents[2]
        self.assertEqual(commands[-1], ["open", str(root / "relative-results/report.html")])

    def test_failed_simulation_does_not_open_a_report(self):
        inputs = iter(["/tmp/test-build", "", "relative-results"])
        commands = []
        def execute(command, **kwargs):
            commands.append(command)
            return SimpleNamespace(returncode=7)
        with patch("sys.argv", ["run.py", "run"]), patch("builtins.input", side_effect=lambda _: next(inputs)), \
                patch.object(runner, "check_build_storage"), patch.object(runner, "execute", side_effect=execute):
            with self.assertRaises(SystemExit) as outcome:
                runner.main()
        self.assertEqual(outcome.exception.code, 7)
        self.assertEqual(len(commands), 1)


if __name__ == "__main__":
    unittest.main()
