#!/usr/bin/env python3
"""Paste-safe local calibration runner; no production operations."""
import argparse
from pathlib import Path
import plistlib
import shlex
import shutil
import subprocess


def execute(command, **kwargs):
    print(shlex.join(command), flush=True)
    return subprocess.run(command, **kwargs)


def check_build_storage(directory):
    if shutil.disk_usage("/").free < 20 * 1024**3:
        raise SystemExit("Internal free space is below 20 GiB; defer this build.")
    volume = Path("/Volumes/2TB SSD_Storage")
    build = directory.resolve()
    if build.is_relative_to(volume):
        info = execute(["diskutil", "info", "-plist", str(volume)], capture_output=True, check=True)
        state = plistlib.loads(info.stdout)
        if state.get("VolumeUUID") != "74D12A56-7E2E-3D69-8DC7-16D8FA0AA851" or not state.get("Mounted") or state.get("ReadOnlyVolume"):
            raise SystemExit("The approved external build volume is unavailable or mismatched.")
        if shutil.disk_usage(volume).free < 20 * 1024**3:
            raise SystemExit("External free space is below the 20 GiB build reserve.")
        build.mkdir(parents=True, exist_ok=True)
        execute(["tmutil", "addexclusion", str(build)], check=True)
    elif build.is_relative_to(Path("/Volumes")):
        raise SystemExit("Use the approved 2TB SSD or a local build directory.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", nargs="?", choices=("run", "test"), default=None)
    args = parser.parse_args()
    action = args.action or input("Action [run/test, default run]: ").strip() or "run"
    if action not in {"run", "test"}:
        parser.error("Choose run or test")
    root = Path(__file__).resolve().parents[2]
    scratch = input("Swift build directory [blank for this worktree's .build]: ").strip()
    check_build_storage(Path(scratch) if scratch else root / ".build")
    shared = ["--scratch-path", scratch] if scratch else []
    if action == "test":
        command = ["./scripts/test.sh", *shared, "--jobs", "4", "--filter", "Calibration|IncrementalProjection"]
    else:
        manifest = input("Manifest [blank for qa/calibration/equipment-xp-v1.json]: ").strip() or "qa/calibration/equipment-xp-v1.json"
        output = input("New output directory: ").strip()
        if not output:
            parser.error("An explicit new output directory is required")
        command = ["swift", "run", "-c", "release", *shared, "--jobs", "4", "ironroad-calibrate", "--manifest", manifest, "--output", output]
    raise SystemExit(execute(command, cwd=root).returncode)


if __name__ == "__main__":
    main()
