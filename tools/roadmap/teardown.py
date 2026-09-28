#!/usr/bin/env python3
"""Tear down the build resources a roadmap item used, before it counts as done.

Each roadmap item builds in `MacOffload/Development/Scratch/ironroad/<node-id>/`
and, when it needs one, a worktree at `MacOffload/Development/Worktrees/ironroad/<node-id>`.
Build output means directories the tools regenerate on demand, identified by
name only: DerivedData, dd, derived, derived-data, .build, spm, spm-packages,
SourcePackages, build, cache. Logs, reports, receipts, screenshots, database
copies and anything else are never touched.

    python3 tools/roadmap/claim.py <node-id> --teardown
        deletes build output under the node's Scratch directory (at any depth
        up to 3) and at the top level of its worktree, refusing any directory
        a running process has open; removes the worktree with `git worktree
        remove` when it is clean and merged into origin/master; appends a
        teardown evidence line to the node.
    python3 tools/roadmap/claim.py <node-id> --release merged|live
        refused while build output or the node's worktree remain; the message
        names what is left and the --teardown command.
    python3 tools/roadmap/claim.py <node-id> --release merged|live \
             --keep-resources "<reason>"
        bypasses the gate and records the reason as evidence instead.

    python3 tools/roadmap/teardown.py sweep [--dry-run] [--root PATH]
        nightly sweep: deletes build output more than 48 hours old (by the
        newest mtime found anywhere inside it) under Scratch, at any depth up
        to 4, plus stale build output at the top level of every worktree under
        Worktrees. Never removes a worktree. Verifies the approved SSD's UUID
        first and touches nothing if it is missing.
    python3 tools/roadmap/teardown.py install-schedule
        writes ~/Library/LaunchAgents/com.clonway.scratch-sweep.plist to run
        the sweep daily at 04:30 and loads it with launchctl.
    python3 tools/roadmap/teardown.py uninstall-schedule
        reverses install-schedule.

Standard library only. The scratch root, worktrees root and the lsof check are
all parameters, so tests never touch the real SSD or spawn a real lsof.
"""

from __future__ import annotations

import os
import shutil
import subprocess
import sys
from datetime import datetime, timedelta
from pathlib import Path

import storage

VOLUME = storage.VOLUME
VOLUME_UUID = storage.VOLUME_UUID
SCRATCH_ROOT = VOLUME / "MacOffload" / "Development" / "Scratch"
WORKTREES_ROOT = VOLUME / "MacOffload" / "Development" / "Worktrees"
MIN_AGE_HOURS = 48
SCRATCH_SWEEP_DEPTH = 4
LAUNCH_AGENT_LABEL = "com.clonway.scratch-sweep"
LAUNCH_AGENT_PATH = (
    Path.home() / "Library" / "LaunchAgents" / f"{LAUNCH_AGENT_LABEL}.plist"
)

BUILD_OUTPUT_NAMES = frozenset(
    {
        "DerivedData",
        "dd",
        "derived",
        "derived-data",
        ".build",
        "spm",
        "spm-packages",
        "SourcePackages",
        "build",
        "cache",
    }
)


# ------------------------------------------------------------- build output


def find_build_output(root: Path, max_depth: int) -> list[Path]:
    """Directories named as build output, found at depth 1..max_depth under
    root (root itself is depth 0 and never matched). Does not descend into a
    matched directory looking for more build output inside it, and never
    follows a symlink."""
    found: list[Path] = []
    if not root.is_dir():
        return found

    def walk(directory: Path, depth: int) -> None:
        if depth > max_depth:
            return
        try:
            entries = list(directory.iterdir())
        except OSError:
            return
        for entry in entries:
            try:
                if entry.is_symlink() or not entry.is_dir():
                    continue
            except OSError:
                continue
            if entry.name in BUILD_OUTPUT_NAMES:
                found.append(entry)
                continue
            walk(entry, depth + 1)

    walk(root, 1)
    return found


def dir_size(path: Path) -> int:
    total = 0
    for p in path.rglob("*"):
        try:
            if p.is_file() and not p.is_symlink():
                total += p.stat().st_size
        except OSError:
            continue
    return total


def newest_mtime(path: Path) -> float:
    try:
        latest = path.stat().st_mtime
    except OSError:
        return 0.0
    for p in path.rglob("*"):
        try:
            m = p.stat().st_mtime
        except OSError:
            continue
        if m > latest:
            latest = m
    return latest


def default_lsof(path: Path) -> bool:
    """True if any process has a file open under path."""
    try:
        result = subprocess.run(
            ["lsof", "+D", str(path)], capture_output=True, text=True, timeout=30
        )
    except (OSError, subprocess.SubprocessError):
        return True  # cannot confirm it is safe; treat as in use
    return bool(result.stdout.strip())


def delete_build_output(
    paths: list[Path], *, lsof=default_lsof
) -> tuple[list[tuple[Path, int]], list[Path]]:
    """Delete each directory unless lsof reports it open. Returns
    (deleted as (path, freed bytes), skipped)."""
    deleted: list[tuple[Path, int]] = []
    skipped: list[Path] = []
    for p in paths:
        if not p.exists():
            continue
        if lsof(p):
            skipped.append(p)
            continue
        size = dir_size(p)
        shutil.rmtree(p)
        deleted.append((p, size))
    return deleted, skipped


def evidence_line(result: dict, today: str) -> str:
    freed_gb = result["freed_bytes"] / 1e9
    if result["worktree_removed"]:
        worktree = "removed"
    else:
        worktree = f"kept ({result['worktree_reason']})"
    return f"teardown {today}: freed {freed_gb:.1f} GB; worktree {worktree}"


# --------------------------------------------------------------- worktrees


def remove_worktree(
    worktree_dir: Path, *, cwd: Path | None = None, run_from: Path | None = None
) -> tuple[bool, str]:
    """Remove worktree_dir with `git worktree remove` when it has no
    uncommitted or untracked changes and its HEAD is contained in
    origin/master (after a fetch). Returns (removed, reason). Never uses
    --force. When worktree_dir is the current checkout, leaves it and names
    the command to run elsewhere."""
    if not worktree_dir.exists():
        return False, "no worktree at that path"

    here = (cwd or Path.cwd()).resolve()
    target = worktree_dir.resolve()
    if here == target or target in here.parents:
        return False, (
            f"this is the current checkout; run from elsewhere: "
            f"git -C <other-checkout> worktree remove {target}"
        )

    def git(*args: str, cwd_: Path) -> subprocess.CompletedProcess:
        return subprocess.run(
            ["git", "-C", str(cwd_), *args], capture_output=True, text=True, timeout=30
        )

    status = git("status", "--porcelain", cwd_=worktree_dir)
    if status.returncode != 0:
        return False, "git status failed in the worktree"
    if status.stdout.strip():
        return False, "worktree has uncommitted or untracked changes"

    fetch = git("fetch", "-q", "origin", "master", cwd_=worktree_dir)
    if fetch.returncode != 0:
        return False, "git fetch origin master failed"

    ancestor = git(
        "merge-base", "--is-ancestor", "HEAD", "origin/master", cwd_=worktree_dir
    )
    if ancestor.returncode != 0:
        return False, "HEAD is not contained in origin/master"

    removal = git("worktree", "remove", str(target), cwd_=run_from or here)
    if removal.returncode != 0:
        return False, f"git worktree remove failed: {removal.stderr.strip()}"
    return True, "clean and merged into origin/master"


# ------------------------------------------------------------- per-node ops


def run_teardown(
    node_id: str,
    *,
    scratch_root: Path = SCRATCH_ROOT,
    worktrees_root: Path = WORKTREES_ROOT,
    lsof=default_lsof,
    cwd: Path | None = None,
) -> dict:
    scratch_dir = scratch_root / "ironroad" / node_id
    worktree_dir = worktrees_root / "ironroad" / node_id

    candidates = find_build_output(scratch_dir, max_depth=3) + find_build_output(
        worktree_dir, max_depth=1
    )
    deleted, skipped = delete_build_output(candidates, lsof=lsof)
    freed_bytes = sum(size for _, size in deleted)

    worktree_removed, worktree_reason = remove_worktree(worktree_dir, cwd=cwd)

    return {
        "node_id": node_id,
        "scratch_dir": scratch_dir,
        "worktree_dir": worktree_dir,
        "deleted": [p for p, _ in deleted],
        "skipped": skipped,
        "freed_bytes": freed_bytes,
        "worktree_removed": worktree_removed,
        "worktree_reason": worktree_reason,
    }


def gate_status(
    node_id: str,
    *,
    scratch_root: Path = SCRATCH_ROOT,
    worktrees_root: Path = WORKTREES_ROOT,
    cwd: Path | None = None,
) -> list[str]:
    """Reasons a release to merged/live must be refused; [] when the gate is clear."""
    reasons: list[str] = []
    scratch_dir = scratch_root / "ironroad" / node_id
    worktree_dir = worktrees_root / "ironroad" / node_id

    if find_build_output(scratch_dir, max_depth=3):
        reasons.append(f"build output remains under {scratch_dir}")
    if find_build_output(worktree_dir, max_depth=1):
        reasons.append(f"build output remains at the top level of {worktree_dir}")
    if worktree_dir.exists():
        here = (cwd or Path.cwd()).resolve()
        target = worktree_dir.resolve()
        if not (here == target or target in here.parents):
            reasons.append(f"worktree still exists at {worktree_dir}")
    return reasons


# -------------------------------------------------------------------- sweep


def verify_root_on_ssd(
    root: Path,
    *,
    volume: Path | None = None,
    uuid: str | None = None,
    is_mount=None,
    volume_info=None,
) -> None:
    volume = volume or VOLUME
    uuid = uuid or VOLUME_UUID
    is_mount = is_mount or (lambda p: p.is_mount())
    volume_info = volume_info or storage.volume_info
    if not is_mount(volume):
        raise SystemExit(f"teardown sweep: approved SSD not mounted at {volume}")
    info = volume_info()
    if (
        info.get("VolumeUUID") != uuid
        or info.get("MountPoint") != str(volume)
        or not info.get("Writable")
    ):
        raise SystemExit(
            "teardown sweep: SSD identity or write permission differs; no internal fallback"
        )
    try:
        root.resolve().relative_to(volume.resolve())
    except ValueError:
        raise SystemExit(
            f"teardown sweep: root {root} is outside the approved SSD at {volume}"
        )


def write_receipt(
    receipts_dir: Path, when: datetime, deleted: list[tuple[Path, int]], total: int
) -> Path:
    receipts_dir.mkdir(parents=True, exist_ok=True)
    log_path = receipts_dir / f"{when:%Y-%m}.log"
    lines = [f"{when.isoformat()} sweep"]
    for p, size in deleted:
        lines.append(f"  {p}  {size} bytes")
    lines.append(f"  total freed: {total} bytes")
    with log_path.open("a", encoding="utf-8") as fh:
        fh.write("\n".join(lines) + "\n")
    return log_path


def sweep(
    *,
    root: Path | None = None,
    worktrees_root: Path = WORKTREES_ROOT,
    dry_run: bool = False,
    lsof=default_lsof,
    now: datetime | None = None,
    min_age_hours: int = MIN_AGE_HOURS,
    scratch_depth: int = SCRATCH_SWEEP_DEPTH,
    receipts_dir: Path | None = None,
    volume: Path | None = None,
    uuid: str | None = None,
    is_mount=None,
    volume_info=None,
) -> dict:
    root = root or SCRATCH_ROOT
    verify_root_on_ssd(
        root, volume=volume, uuid=uuid, is_mount=is_mount, volume_info=volume_info
    )

    now = now or datetime.now()
    cutoff = (now - timedelta(hours=min_age_hours)).timestamp()

    candidates = find_build_output(root, max_depth=scratch_depth)
    if worktrees_root.exists():
        for repo_dir in sorted(p for p in worktrees_root.iterdir() if p.is_dir()):
            for topic_dir in sorted(p for p in repo_dir.iterdir() if p.is_dir()):
                candidates += find_build_output(topic_dir, max_depth=1)

    stale = [p for p in candidates if newest_mtime(p) < cutoff]

    deleted: list[tuple[Path, int]] = []
    skipped: list[Path] = []
    for p in stale:
        if lsof(p):
            skipped.append(p)
            continue
        size = dir_size(p)
        if not dry_run:
            shutil.rmtree(p)
        deleted.append((p, size))

    total_bytes = sum(size for _, size in deleted)
    if not dry_run:
        write_receipt(receipts_dir or (root / "_sweeps"), now, deleted, total_bytes)

    return {
        "deleted": deleted,
        "skipped": skipped,
        "total_bytes": total_bytes,
        "candidates": len(candidates),
        "stale": len(stale),
    }


# ------------------------------------------------------------------ install

PLIST_TEMPLATE = """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>{label}</string>
    <key>ProgramArguments</key>
    <array>
        <string>{python}</string>
        <string>{script}</string>
        <string>sweep</string>
    </array>
    <key>StartCalendarInterval</key>
    <dict>
        <key>Hour</key>
        <integer>4</integer>
        <key>Minute</key>
        <integer>30</integer>
    </dict>
    <key>StandardOutPath</key>
    <string>{log}</string>
    <key>StandardErrorPath</key>
    <string>{log}</string>
</dict>
</plist>
"""


def install_schedule(*, run=subprocess.run) -> None:
    LAUNCH_AGENT_PATH.parent.mkdir(parents=True, exist_ok=True)
    log_path = Path.home() / "Library" / "Logs" / f"{LAUNCH_AGENT_LABEL}.log"
    plist = PLIST_TEMPLATE.format(
        label=LAUNCH_AGENT_LABEL,
        python=sys.executable,
        script=str(Path(__file__).resolve()),
        log=str(log_path),
    )
    print(f"writing {LAUNCH_AGENT_PATH}")
    LAUNCH_AGENT_PATH.write_text(plist, encoding="utf-8")
    uid = os.getuid()
    print(f"launchctl bootstrap gui/{uid} {LAUNCH_AGENT_PATH}")
    run(["launchctl", "bootstrap", f"gui/{uid}", str(LAUNCH_AGENT_PATH)], check=False)


def uninstall_schedule(*, run=subprocess.run) -> None:
    uid = os.getuid()
    print(f"launchctl bootout gui/{uid}/{LAUNCH_AGENT_LABEL}")
    run(["launchctl", "bootout", f"gui/{uid}/{LAUNCH_AGENT_LABEL}"], check=False)
    if LAUNCH_AGENT_PATH.exists():
        print(f"removing {LAUNCH_AGENT_PATH}")
        LAUNCH_AGENT_PATH.unlink()


# --------------------------------------------------------------------- CLI


def main(argv: list[str]) -> int:
    if not argv:
        print(__doc__)
        return 2
    cmd = argv[0]
    if cmd == "sweep":
        dry_run = "--dry-run" in argv
        root = None
        if "--root" in argv:
            root = Path(argv[argv.index("--root") + 1])
        result = sweep(root=root, dry_run=dry_run)
        verb = "would delete" if dry_run else "deleted"
        for p, size in result["deleted"]:
            print(f"{verb}: {p} ({size / 1e9:.2f} GB)")
        for p in result["skipped"]:
            print(f"kept (open): {p}")
        print(
            f"total: {result['total_bytes'] / 1e9:.2f} GB across {len(result['deleted'])} director{'y' if len(result['deleted']) == 1 else 'ies'}"
            f" ({result['stale']} stale of {result['candidates']} found)"
        )
        return 0
    if cmd == "install-schedule":
        install_schedule()
        return 0
    if cmd == "uninstall-schedule":
        uninstall_schedule()
        return 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
