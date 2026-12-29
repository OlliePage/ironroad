#!/usr/bin/env python3
"""Per-process roadmap scratch; explicit machine override, never silent fallback."""
from __future__ import annotations

import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile

# Each Mac's approved drive: a copy of tools/scripts/approved_ssd.py, because this file
# also runs alone. test_storage.py keeps the two the same.
APPROVED_VOLUMES = (("/Volumes/2TB_SSD_Storage", "74D12A56-7E2E-3D69-8DC7-16D8FA0AA851"),
                    ("/Volumes/1TB_SSD_Storage", "F4A058E2-EB97-4268-A3B0-E4D8147C3AD2"))
_drive, VOLUME_UUID = next(
    (volume for volume in APPROVED_VOLUMES if Path(volume[0]).is_mount()), APPROVED_VOLUMES[0])
VOLUME = Path(_drive)
SCRATCH = VOLUME / "MacOffload/Development/Scratch/ironroad/roadmap"
# Reserve 100 MiB for bounded copies, plus 1 GiB for concurrent work.
MINIMUM_FREE = 1024**3 + 100 * 1024**2


def volume_info() -> dict:
    return plistlib.loads(subprocess.check_output(
        ["diskutil", "info", "-plist", str(VOLUME)], stderr=subprocess.PIPE, timeout=15))


def scratch_root() -> Path:
    # Ollie's laptop has no external SSD (2026-09-15). A caller may explicitly
    # select storage authorised for that machine; the SSD remains the default.
    override = os.environ.get("IRONROAD_ROADMAP_SCRATCH_ROOT")
    if override is not None:
        if not override or not Path(override).is_absolute():
            raise ValueError("roadmap storage: IRONROAD_ROADMAP_SCRATCH_ROOT must be an absolute path")
        destination = Path(override).resolve()
    elif sys.platform == "darwin":
        if not VOLUME.is_mount():
            raise ValueError(f"roadmap storage: approved SSD is not mounted at {VOLUME}")
        info = volume_info()
        if (info.get("VolumeUUID") != VOLUME_UUID or info.get("MountPoint") != str(VOLUME)
                or not info.get("Writable")):
            raise ValueError("roadmap storage: SSD identity or write permission differs; no internal fallback")
        destination = SCRATCH.resolve()
        if not destination.is_relative_to(VOLUME.resolve()):
            raise ValueError("roadmap storage: scratch resolves outside approved SSD")
    else:
        value = os.environ.get("TMPDIR", "")
        if not value or not Path(value).is_absolute():
            raise ValueError("roadmap storage: set an absolute TMPDIR for this Linux/CI process")
        destination = Path(value).resolve() / "ironroad-roadmap"
    ancestor = destination
    while not ancestor.exists():
        ancestor = ancestor.parent
    if not ancestor.is_dir() or not os.access(ancestor, os.W_OK | os.X_OK):
        raise ValueError(f"roadmap storage: destination is not writable: {destination}")
    if shutil.disk_usage(ancestor).free < MINIMUM_FREE:
        raise ValueError(f"roadmap storage: need {MINIMUM_FREE} free bytes at {destination}")
    destination.mkdir(parents=True, exist_ok=True)
    return destination


def create_run() -> Path:
    return Path(tempfile.mkdtemp(prefix="run-", dir=scratch_root()))


if __name__ == "__main__":
    try:
        print(create_run() if sys.argv[1:] == ["create"] else scratch_root())
    except (OSError, ValueError, subprocess.SubprocessError) as exc:
        print(str(exc), file=sys.stderr)
        raise SystemExit(1)
