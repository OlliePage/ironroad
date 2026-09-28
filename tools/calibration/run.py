#!/usr/bin/env python3
"""Paste-safe local calibration runner; no production operations."""
import argparse
from pathlib import Path
import plistlib
import shlex
import shutil
import subprocess
import sys


def execute(command, **kwargs):
    print(shlex.join(command), flush=True)
    return subprocess.run(command, **kwargs)


def check_build_storage(directory):
    internal_free = shutil.disk_usage("/").free
    if internal_free < 20 * 1024**3:
        raise SystemExit("Internal free space is below 20 GiB; defer this build.")
    if internal_free < 30 * 1024**3:
        print("[WARN] Internal free space is below 30 GiB; the target is 40 GiB.", flush=True)
    elif internal_free < 40 * 1024**3:
        print("[INFO] Internal free space is below the 40 GiB target.", flush=True)
    volume = Path("/Volumes/1TB_SSD_Storage")
    build = directory.resolve()
    if build.is_relative_to(volume):
        scratch_root = volume / "MacOffload/Development/Scratch/ironroad"
        if build == scratch_root or not build.is_relative_to(scratch_root):
            raise SystemExit(
                "External build directories must be scoped below "
                "/Volumes/1TB_SSD_Storage/MacOffload/Development/Scratch/ironroad."
            )
        info = execute(["diskutil", "info", "-plist", str(volume)], capture_output=True, check=True)
        state = plistlib.loads(info.stdout)
        if state.get("VolumeUUID") != "F4A058E2-EB97-4268-A3B0-E4D8147C3AD2" or state.get("MountPoint") != str(volume) or state.get("ReadOnlyVolume"):
            raise SystemExit("The approved external build volume is unavailable or mismatched.")
        if shutil.disk_usage(volume).free < 20 * 1024**3:
            raise SystemExit("External free space is below the 20 GiB build reserve.")
        build.mkdir(parents=True, exist_ok=True)
        execute(["tmutil", "addexclusion", str(build)], check=True)
    elif build.is_relative_to(Path("/Volumes")):
        raise SystemExit("Use the approved 1TB SSD or a local build directory.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", nargs="?", choices=("run", "test"), default=None)
    args = parser.parse_args()
    action = args.action or input("Action [run/test, default run]: ").strip() or "run"
    if action not in {"run", "test"}:
        parser.error("Choose run or test")
    root = Path(__file__).resolve().parents[2]
    scratch = input("Swift build directory [blank for this worktree's .build]: ").strip()
    build_directory = (Path(scratch) if scratch else root / ".build").resolve()
    check_build_storage(build_directory)
    shared = ["--scratch-path", str(build_directory)]
    if action == "test":
        command = ["./scripts/test.sh", *shared, "--jobs", "4", "--filter", "Calibration|IncrementalProjection"]
    else:
        manifest = input("Manifest [blank for qa/calibration/equipment-xp-v1.json]: ").strip() or "qa/calibration/equipment-xp-v1.json"
        output = input("New output directory: ").strip()
        if not output:
            parser.error("An explicit new output directory is required")
        command = ["swift", "run", "-c", "release", *shared, "--jobs", "4", "ironroad-calibrate", "--manifest", manifest, "--output", output]
    result = execute(command, cwd=root)
    if action == "run" and result.returncode == 0:
        report = (root / output / "report.html").resolve()
        if report.is_file():
            print(f"Visual report: {report}", flush=True)
            if sys.platform == "darwin":
                opened = execute(["open", str(report)])
                if opened.returncode:
                    print("The report is saved. Open report.html in your browser.", flush=True)
    raise SystemExit(result.returncode)


if __name__ == "__main__":
    main()
