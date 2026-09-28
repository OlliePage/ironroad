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
        up to 3, all ten names) and, in its worktree, only a top-level
        `.build` or `DerivedData` that `git check-ignore` confirms is
        actually ignored there — a worktree can hold real, tracked source
        directories literally named `build` or `cache`, so those names are
        never touched inside one. Refuses any directory a running process
        has open; removes the worktree with `git worktree remove` when it
        has no uncommitted, untracked *or ignored-but-not-regenerable* files
        (a stray `.env`, `qa/data/`, `Secrets/`, a nested worktree, ...) and
        is merged into origin/master; appends a teardown evidence line.
    python3 tools/roadmap/claim.py <node-id> --release merged|live
        refused while build output or the node's worktree remain; the message
        names what is left and the --teardown command.
    python3 tools/roadmap/claim.py <node-id> --release merged|live \
             --keep-resources "<reason>"
        bypasses the gate and records the reason as evidence instead.

    python3 tools/roadmap/teardown.py sweep --dry-run [--root PATH]
        report-only inventory of build-output names older than 48 hours under
        Scratch, excluding fleet-qa. All candidates are held: no owner,
        acceptance, preservation-hold or failure-retention proof contract is
        available. A sweep without --dry-run is refused before scanning.
    python3 tools/roadmap/teardown.py install-schedule
        installs a daily 04:30 report-only sweep from the primary checkout.
        Installation remains a separate operator action.
    python3 tools/roadmap/teardown.py uninstall-schedule
        reverses install-schedule.

Standard library only. The scratch root, the lsof check and the SSD identity
check are all parameters, so tests never touch the real SSD or spawn a real
lsof.
"""

from __future__ import annotations

import os
import plistlib
import re
import shutil
import subprocess
import sys
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta
from pathlib import Path

import storage

NATIVE_TIMEOUT = 120.0  # per directory, for the `find`/`du` calls below
SWEEP_WORKERS = 8

VOLUME = storage.VOLUME
VOLUME_UUID = storage.VOLUME_UUID
SCRATCH_ROOT = VOLUME / "MacOffload" / "Development" / "Scratch"
WORKTREES_ROOT = VOLUME / "MacOffload" / "Development" / "Worktrees"
PRIMARY_CHECKOUT = Path("/Users/olliepage/Developer/ironroad")
MIN_AGE_HOURS = 48
SCRATCH_SWEEP_DEPTH = 4
LAUNCH_AGENT_LABEL = "com.clonway.scratch-sweep"
LAUNCH_AGENT_PATH = (
    Path.home() / "Library" / "LaunchAgents" / f"{LAUNCH_AGENT_LABEL}.plist"
)

NODE_ID_RE = re.compile(r"^[a-z0-9][a-z0-9-]*$")

# Names considered build output in a node's Scratch directory.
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

# Inside a *worktree* only these two are ever touched by --teardown, and only
# when git itself confirms they are ignored there: a worktree is real tracked
# source, and `build` or `cache` could legitimately be a checked-in directory.
WORKTREE_TEARDOWN_NAMES = frozenset({".build", "DerivedData"})

# Directories under Scratch the sweep never enters: Fleet's own QA retention
# has its own lifecycle and is not this contract's to manage.
SWEEP_EXCLUDED_TOP_LEVEL = frozenset({"fleet-qa"})

MIN_PLAUSIBLE_OPEN_PATHS = 50  # a booted Mac always has far more than this


def validate_node_id(node_id: str) -> None:
    if not NODE_ID_RE.match(node_id):
        raise SystemExit(
            f"teardown: invalid node id {node_id!r}; expected {NODE_ID_RE.pattern}"
        )


def require_canonical_path(path: Path, root: Path) -> None:
    """Refuse symlinks in the path or its parents before using a resolved target."""
    absolute = path.absolute()
    root_absolute = root.absolute()
    if absolute != path.resolve() or root_absolute != root.resolve():
        raise SystemExit(f"teardown: symlinked or non-canonical path refused: {path}")
    if absolute == root_absolute or not absolute.is_relative_to(root_absolute):
        raise SystemExit(f"teardown: path outside owning root {root}: {path}")


# ------------------------------------------------------------- build output


def find_build_output(
    root: Path,
    max_depth: int,
    *,
    allowed_root: Path | None = None,
    exclude_top_level: frozenset[str] | None = None,
) -> list[Path]:
    """Directories named as build output, found at depth 1..max_depth under
    root (root itself is depth 0 and never matched). Does not descend into a
    matched directory looking for more build output inside it, and never
    follows a symlink — including root itself, which is also refused (an
    empty result) if it is a symlink or, when allowed_root is given, if it
    does not resolve inside allowed_root: a build-output name reached only
    by following a symlink out of its owning Scratch/Worktrees directory is
    never a candidate. exclude_top_level skips named entries at depth 1
    without scanning them at all (Scratch/fleet-qa: Fleet's own retention)."""
    found: list[Path] = []
    if root.is_symlink() or not root.is_dir():
        return found
    if allowed_root is not None:
        try:
            root.resolve().relative_to(allowed_root.resolve())
        except (ValueError, OSError):
            return found

    def walk(directory: Path, depth: int) -> None:
        if depth > max_depth:
            return
        try:
            entries = list(os.scandir(directory))
        except OSError:
            return
        for entry in entries:
            try:
                if entry.is_symlink() or not entry.is_dir():
                    continue
            except OSError:
                continue
            if depth == 1 and exclude_top_level and entry.name in exclude_top_level:
                continue
            child = Path(entry.path)
            if entry.name in BUILD_OUTPUT_NAMES:
                found.append(child)
                continue
            walk(child, depth + 1)

    walk(root, 1)
    return found


def _dir_size_python(path: Path) -> int:
    total = 0
    for p in path.rglob("*"):
        try:
            if p.is_file() and not p.is_symlink():
                total += p.stat().st_size
        except OSError:
            continue
    return total


def dir_size(path: Path, *, timeout: float = NATIVE_TIMEOUT) -> int:
    """Bytes used under path. Shells out to `du`, a native traversal that is
    far faster than statting every file one at a time from Python once a
    build-output directory (an Xcode DerivedData or an SPM checkout tree,
    say) holds tens of thousands of files. A timeout means the tree is too
    large to size within budget; report 0 rather than fall back to the even
    slower Python walk — the caller still deletes it, just under-reports the
    space freed. Any other failure (du missing, bad output) falls back to
    the Python walk, which is fine for the small trees that case implies."""
    try:
        result = subprocess.run(
            ["du", "-sk", str(path)], capture_output=True, text=True, timeout=timeout
        )
    except subprocess.TimeoutExpired:
        return 0
    except (OSError, subprocess.SubprocessError):
        return _dir_size_python(path)
    if result.returncode != 0:
        return _dir_size_python(path)
    try:
        return int(result.stdout.split()[0]) * 1024
    except (ValueError, IndexError):
        return _dir_size_python(path)


def newest_mtime(path: Path) -> float:
    """Latest of mtime and ctime found anywhere under path (including path
    itself). ctime matters as much as mtime: a tree copied with `cp -p` or
    `rsync -a` keeps the source's old mtimes, but its ctime is the moment of
    the copy, so mtime alone would misclassify a freshly landed tree as
    long-stale. Pure-Python fallback for when native `find` is unavailable."""
    try:
        st = path.stat()
        latest = max(st.st_mtime, st.st_ctime)
    except OSError:
        return 0.0
    for p in path.rglob("*"):
        try:
            st = p.stat()
        except OSError:
            continue
        m = max(st.st_mtime, st.st_ctime)
        if m > latest:
            latest = m
    return latest


def is_stale(path: Path, cutoff: float, *, timeout: float = NATIVE_TIMEOUT) -> bool:
    """True when nothing under path (including path itself) has an mtime or
    a ctime at or after cutoff (a POSIX timestamp). Checking ctime as well as
    mtime catches a tree copied with preserved old mtimes but a recent
    ctime — see newest_mtime. Shells out to `find -newermt -o -newerct`,
    which short-circuits the moment it meets one fresh file — an
    actively-touched directory returns almost immediately — and even a
    genuinely stale directory that needs a full traversal does it natively,
    far faster than Python restating every entry. A timeout means the tree
    could not be confirmed stale within budget, so it is treated as not
    stale (skipped this run; the next sweep tries again) rather than risking
    a wrong delete. Any other failure falls back to newest_mtime()."""
    cutoff_str = datetime.fromtimestamp(cutoff).strftime("%Y-%m-%d %H:%M:%S")
    try:
        result = subprocess.run(
            [
                "find",
                str(path),
                "(",
                "-newermt",
                cutoff_str,
                "-o",
                "-newerct",
                cutoff_str,
                ")",
                "-print",
                "-quit",
            ],
            capture_output=True,
            text=True,
            timeout=timeout,
        )
    except subprocess.TimeoutExpired:
        return False
    except (OSError, subprocess.SubprocessError):
        return newest_mtime(path) < cutoff
    if result.returncode != 0:
        return newest_mtime(path) < cutoff
    return result.stdout.strip() == ""


_open_paths_lock = threading.Lock()
_open_paths_cache: tuple[float, set[str] | None] | None = None
_OPEN_PATHS_TTL = 5.0  # seconds; covers one sweep's burst of candidate checks


def _list_open_paths(*, timeout: float = 30.0) -> set[str] | None:
    """Every absolute path with an open file descriptor, from one global
    `lsof` call. None means lsof could not be trusted; callers then treat
    every candidate conservatively (as open). An implausibly small result
    (fewer than MIN_PLAUSIBLE_OPEN_PATHS) is treated the same way: a booted
    Mac always has far more open files than that from system daemons alone,
    so a tiny count means lsof was sandboxed, restricted or malfunctioning,
    not that the system is nearly idle."""
    try:
        result = subprocess.run(
            ["lsof", "-n", "-P", "-Fn"], capture_output=True, text=True, timeout=timeout
        )
    except (OSError, subprocess.SubprocessError):
        return None
    # A partial snapshot cannot prove a candidate unused, regardless of how
    # many unrelated paths were visible. Fail closed on errors or warnings.
    if result.returncode != 0 or result.stderr.strip():
        return None
    paths = {line[1:] for line in result.stdout.splitlines() if line.startswith("n/")}
    if len(paths) < MIN_PLAUSIBLE_OPEN_PATHS:
        return None
    return paths


def _cached_open_paths() -> set[str] | None:
    global _open_paths_cache
    with _open_paths_lock:
        now = time.monotonic()
        if (
            _open_paths_cache is not None
            and now - _open_paths_cache[0] < _OPEN_PATHS_TTL
        ):
            return _open_paths_cache[1]
        paths = _list_open_paths()
        _open_paths_cache = (now, paths)
        return paths


def _fresh_open_paths() -> set[str] | None:
    global _open_paths_cache
    with _open_paths_lock:
        paths = _list_open_paths()
        _open_paths_cache = (time.monotonic(), paths)
        return paths


def _path_is_open(path: Path, open_paths: set[str] | None) -> bool:
    if open_paths is None:
        return True  # cannot confirm it is safe; treat as in use
    target = str(path.resolve())
    return any(p == target or p.startswith(target + os.sep) for p in open_paths)


def default_lsof(path: Path) -> bool:
    """True if any process has a file open under path.

    A per-directory `lsof +D <path>` walks the directory itself to compare
    every file's device/inode against every open file descriptor, so it
    costs as much as `find`/`du` on a large tree — measured at 45 seconds on
    one real SPM checkout, against a 30-second timeout, which made the first
    real dry run misreport large-but-idle directories as open. One global
    `lsof` snapshot (a fixed cost of well under a second, independent of any
    candidate's size) plus a Python prefix match avoids that walk entirely.
    Cached briefly (see fresh_lsof for the uncached version, used to
    re-check immediately before a delete)."""
    return _path_is_open(path, _cached_open_paths())


def fresh_lsof(path: Path) -> bool:
    """Like default_lsof, but always takes a brand-new lsof snapshot rather
    than reusing the cached one. Used to re-check immediately before a
    delete, closing the race between an earlier evaluation and the rmtree."""
    return _path_is_open(path, _fresh_open_paths())


def delete_build_output(
    paths: list[Path], *, lsof=default_lsof, recheck_lsof=None
) -> tuple[list[tuple[Path, int]], list[Path], list[tuple[Path, str]]]:
    """Delete each directory unless lsof reports it open, re-checking with a
    fresh snapshot (recheck_lsof, default fresh_lsof) immediately before the
    rmtree to close the race between the first check and the delete. Returns
    (deleted as (path, freed bytes), skipped, errors as (path, message)) —
    an rmtree failure is recorded and does not stop the rest of the batch."""
    recheck = recheck_lsof or fresh_lsof
    deleted: list[tuple[Path, int]] = []
    skipped: list[Path] = []
    errors: list[tuple[Path, str]] = []
    for p in paths:
        if not p.exists():
            continue
        if lsof(p):
            skipped.append(p)
            continue
        size = dir_size(p)
        if recheck(p):
            skipped.append(p)
            continue
        try:
            shutil.rmtree(p)
        except OSError as exc:
            errors.append((p, str(exc)))
            continue
        deleted.append((p, size))
    return deleted, skipped, errors


def evidence_line(result: dict, today: str) -> str:
    freed_gb = result["freed_bytes"] / 1e9
    if result["worktree_removed"]:
        worktree = "removed"
    else:
        worktree = f"kept ({result['worktree_reason']})"
    return f"teardown {today}: freed {freed_gb:.1f} GB; worktree {worktree}"


# --------------------------------------------------------------- worktrees


def _disallowed_ignored_entries(worktree_dir: Path) -> list[str] | None:
    """Ignored paths under worktree_dir that are not known regenerable build
    output — a stray .env, qa/data/, Secrets/, *.p8, a private settings
    file. `git worktree remove` deletes gitignored files along with
    everything else, and `git status --porcelain` (without --ignored) never
    lists them, so without this check a worktree holding real credentials
    or a QA database is silently destroyed the moment it looks "clean".
    Only top-level ignored .build/ and DerivedData/ directories qualify.
    None means the check itself failed and must not be trusted."""
    result = subprocess.run(
        ["git", "-C", str(worktree_dir), "status", "--porcelain", "--ignored", "-z"],
        capture_output=True,
        text=True,
        timeout=30,
    )
    if result.returncode != 0:
        return None
    disallowed = []
    allowed = {
        str(p.relative_to(worktree_dir)) + "/"
        for p in _worktree_top_level_candidates(worktree_dir)
    }
    for line in result.stdout.split("\0"):
        if not line.startswith("!! "):
            continue
        entry = line[3:]
        if entry not in allowed:
            disallowed.append(entry)
    return disallowed


def _worktree_registration_hold(target: Path, *, cwd: Path) -> str | None:
    result = subprocess.run(
        ["git", "-C", str(cwd), "worktree", "list", "--porcelain"],
        capture_output=True,
        text=True,
        timeout=30,
    )
    if result.returncode != 0:
        return "could not check worktree registration, locks or nested worktrees"
    target_r = target.resolve()
    registered = False
    for record in result.stdout.strip().split("\n\n"):
        lines = record.splitlines()
        if not lines or not lines[0].startswith("worktree "):
            continue
        path = Path(lines[0][len("worktree ") :]).resolve()
        if path == target_r:
            registered = True
            if any(
                line == "locked" or line.startswith("locked ") for line in lines[1:]
            ):
                return "worktree is locked"
        elif target_r in path.parents:
            return f"a nested worktree exists under this one: {path}"
    return (
        None if registered else "worktree is not registered in the caller's repository"
    )


def _worktree_hold_reason(
    worktree_dir: Path, *, run_from: Path, lsof=None
) -> str | None:
    """Shared preservation checks before deleting build bytes or a checkout."""
    check_open = lsof or fresh_lsof
    if check_open(worktree_dir):
        return "worktree is in use or process snapshot is untrusted"

    def git(*args: str, cwd_: Path) -> subprocess.CompletedProcess:
        return subprocess.run(
            ["git", "-C", str(cwd_), *args], capture_output=True, text=True, timeout=30
        )

    status = git("status", "--porcelain", cwd_=worktree_dir)
    if status.returncode != 0:
        return "git status failed in the worktree"
    if status.stdout.strip():
        return "worktree has uncommitted or untracked changes"

    # Checked before the ignored-files scan: a nested worktree often lives
    # under a gitignored path (.claude/worktrees/, historically), so it would
    # otherwise be reported as "ignored files" instead of by its own, more
    # actionable diagnosis.
    registration_hold = _worktree_registration_hold(worktree_dir, cwd=run_from)
    if registration_hold:
        return registration_hold

    disallowed = _disallowed_ignored_entries(worktree_dir)
    if disallowed is None:
        return "could not check the worktree for ignored files"
    if disallowed:
        sample = ", ".join(disallowed[:5]) + (" …" if len(disallowed) > 5 else "")
        return f"worktree holds ignored files that are not build output: {sample}"

    fetch = git("fetch", "-q", "origin", "master", cwd_=worktree_dir)
    if fetch.returncode != 0:
        return "git fetch origin master failed"

    ancestor = git(
        "merge-base", "--is-ancestor", "HEAD", "origin/master", cwd_=worktree_dir
    )
    if ancestor.returncode != 0:
        return "HEAD is not contained in origin/master"

    return None


def remove_worktree(
    worktree_dir: Path,
    *,
    cwd: Path | None = None,
    run_from: Path | None = None,
    allowed_root: Path | None = None,
    lsof=None,
    recheck_lsof=None,
) -> tuple[bool, str]:
    """Remove worktree_dir with `git worktree remove` when it has no
    uncommitted, untracked or non-regenerable ignored files, has no nested
    worktree under it, and its HEAD is contained in origin/master (after a
    fetch). Returns (removed, reason). Never uses --force. When worktree_dir
    is the current checkout, leaves it and names the command to run
    elsewhere."""
    require_canonical_path(worktree_dir, allowed_root or WORKTREES_ROOT / "ironroad")
    if not worktree_dir.exists():
        return False, "no worktree at that path"

    here = (cwd or Path.cwd()).resolve()
    target = worktree_dir.resolve()
    if here == target or target in here.parents:
        return False, (
            f"this is the current checkout; run from elsewhere: "
            f"git -C <other-checkout> worktree remove {target}"
        )

    hold = _worktree_hold_reason(worktree_dir, run_from=run_from or here, lsof=lsof)
    if hold:
        return False, hold
    recheck_open = recheck_lsof or fresh_lsof

    def git(*args: str, cwd_: Path) -> subprocess.CompletedProcess:
        return subprocess.run(
            ["git", "-C", str(cwd_), *args], capture_output=True, text=True, timeout=30
        )

    require_canonical_path(worktree_dir, allowed_root or WORKTREES_ROOT / "ironroad")
    if recheck_open(worktree_dir):
        return False, "worktree is in use or process snapshot is untrusted"
    removal = git("worktree", "remove", str(target), cwd_=run_from or here)
    if removal.returncode != 0:
        return False, f"git worktree remove failed: {removal.stderr.strip()}"
    return True, "clean and merged into origin/master"


def _worktree_top_level_candidates(
    worktree_dir: Path, *, allowed_root: Path | None = None
) -> list[Path]:
    """Only `.build` and `DerivedData` at the top level of a worktree, and
    only when `git check-ignore` confirms each is actually ignored there —
    a worktree is real tracked source, and a directory literally named
    `build` or `cache` could legitimately be checked in, unlike Scratch,
    which holds nothing but generated output."""
    if worktree_dir.is_symlink() or not worktree_dir.is_dir():
        return []
    if allowed_root is not None:
        try:
            worktree_dir.resolve().relative_to(allowed_root.resolve())
        except (ValueError, OSError):
            return []
    candidates = []
    for name in sorted(WORKTREE_TEARDOWN_NAMES):
        candidate = worktree_dir / name
        if candidate.is_symlink() or not candidate.is_dir():
            continue
        result = subprocess.run(
            ["git", "-C", str(worktree_dir), "check-ignore", "-q", name],
            capture_output=True,
            text=True,
            timeout=30,
        )
        if result.returncode == 0:  # 0 = ignored, 1 = not ignored, other = error
            candidates.append(candidate)
    return candidates


# -------------------------------------------------------------------- SSD


def verify_ssd_identity(
    *,
    volume: Path | None = None,
    uuid: str | None = None,
    is_mount=None,
    volume_info=None,
) -> None:
    """Confirm the approved SSD is mounted, correctly identified and
    writable, without asserting anything about a specific path. Shared by
    the sweep and the per-node teardown/gate, both of which trust an
    absence of files under the SSD as meaning there is nothing left — which
    is only true if this is actually the right, mounted disk."""
    volume = volume or VOLUME
    uuid = uuid or VOLUME_UUID
    is_mount = is_mount or (lambda p: p.is_mount())
    volume_info = volume_info or storage.volume_info
    if not is_mount(volume):
        raise SystemExit(f"teardown: approved SSD not mounted at {volume}")
    info = volume_info()
    if (
        info.get("VolumeUUID") != uuid
        or info.get("MountPoint") != str(volume)
        or not info.get("Writable")
    ):
        raise SystemExit(
            "teardown: SSD identity or write permission differs; no internal fallback"
        )


def verify_root_on_ssd(
    root: Path,
    *,
    volume: Path | None = None,
    uuid: str | None = None,
    is_mount=None,
    volume_info=None,
    scratch_root: Path | None = None,
) -> None:
    """verify_ssd_identity, plus: root must not be a symlink and must
    resolve inside scratch_root (the sweep's own root, not merely somewhere
    on the volume — a mistyped --root should not turn the sweep loose on
    Archives or Libraries just because they are on the same disk)."""
    verify_ssd_identity(
        volume=volume, uuid=uuid, is_mount=is_mount, volume_info=volume_info
    )
    scratch_root = scratch_root or SCRATCH_ROOT
    if root.is_symlink():
        raise SystemExit(f"teardown sweep: root must not be a symlink: {root}")
    try:
        root.resolve().relative_to(scratch_root.resolve())
    except (ValueError, OSError):
        raise SystemExit(
            f"teardown sweep: root {root} is outside the approved Scratch root {scratch_root}"
        )


# ------------------------------------------------------------- per-node ops


def run_teardown(
    node_id: str,
    *,
    scratch_root: Path = SCRATCH_ROOT,
    worktrees_root: Path = WORKTREES_ROOT,
    lsof=default_lsof,
    recheck_lsof=None,
    cwd: Path | None = None,
    volume: Path | None = None,
    uuid: str | None = None,
    is_mount=None,
    volume_info=None,
) -> dict:
    validate_node_id(node_id)
    verify_ssd_identity(
        volume=volume, uuid=uuid, is_mount=is_mount, volume_info=volume_info
    )
    scratch_dir = scratch_root / "ironroad" / node_id
    worktree_dir = worktrees_root / "ironroad" / node_id
    require_canonical_path(scratch_dir, scratch_root / "ironroad")
    require_canonical_path(worktree_dir, worktrees_root / "ironroad")

    worktree_hold = None
    if worktree_dir.exists():
        worktree_hold = _worktree_hold_reason(
            worktree_dir,
            run_from=cwd or Path.cwd(),
            lsof=recheck_lsof or fresh_lsof,
        )
    candidates = []
    if worktree_hold is None:
        candidates = find_build_output(
            scratch_dir, max_depth=3, allowed_root=scratch_root
        )
        candidates += _worktree_top_level_candidates(
            worktree_dir, allowed_root=worktrees_root
        )
    deleted, skipped, errors = delete_build_output(
        candidates, lsof=lsof, recheck_lsof=recheck_lsof
    )
    freed_bytes = sum(size for _, size in deleted)

    if worktree_hold:
        worktree_removed, worktree_reason = False, worktree_hold
    elif skipped or errors:
        worktree_removed = False
        worktree_reason = "resources remain in use, unverified, or failed to delete"
    else:
        worktree_removed, worktree_reason = remove_worktree(
            worktree_dir,
            cwd=cwd,
            allowed_root=worktrees_root / "ironroad",
            lsof=lsof,
            recheck_lsof=recheck_lsof,
        )

    return {
        "node_id": node_id,
        "scratch_dir": scratch_dir,
        "worktree_dir": worktree_dir,
        "deleted": [p for p, _ in deleted],
        "skipped": skipped,
        "errors": errors,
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
    volume: Path | None = None,
    uuid: str | None = None,
    is_mount=None,
    volume_info=None,
) -> list[str]:
    """Reasons a release to merged/live must be refused; [] when the gate is clear."""
    validate_node_id(node_id)
    verify_ssd_identity(
        volume=volume, uuid=uuid, is_mount=is_mount, volume_info=volume_info
    )
    reasons: list[str] = []
    scratch_dir = scratch_root / "ironroad" / node_id
    worktree_dir = worktrees_root / "ironroad" / node_id
    require_canonical_path(scratch_dir, scratch_root / "ironroad")
    require_canonical_path(worktree_dir, worktrees_root / "ironroad")

    if find_build_output(scratch_dir, max_depth=3, allowed_root=scratch_root):
        reasons.append(f"build output remains under {scratch_dir}")
    if _worktree_top_level_candidates(worktree_dir, allowed_root=worktrees_root):
        reasons.append(f"build output remains at the top level of {worktree_dir}")
    if worktree_dir.exists():
        here = (cwd or Path.cwd()).resolve()
        target = worktree_dir.resolve()
        if not (here == target or target in here.parents):
            reasons.append(f"worktree still exists at {worktree_dir}")
    return reasons


# -------------------------------------------------------------------- sweep


def sweep(
    *,
    root: Path | None = None,
    dry_run: bool = False,
    lsof=default_lsof,
    recheck_lsof=None,
    now: datetime | None = None,
    min_age_hours: int = MIN_AGE_HOURS,
    scratch_depth: int = SCRATCH_SWEEP_DEPTH,
    receipts_dir: Path | None = None,
    volume: Path | None = None,
    uuid: str | None = None,
    is_mount=None,
    volume_info=None,
    scratch_root: Path | None = None,
) -> dict:
    if not dry_run:
        raise SystemExit(
            "teardown sweep is report-only: owner, acceptance, holds and retention "
            "proof are not available. Use sweep --dry-run; no deletion is authorised."
        )
    scratch_root = scratch_root or SCRATCH_ROOT
    root = root or scratch_root
    verify_root_on_ssd(
        root,
        volume=volume,
        uuid=uuid,
        is_mount=is_mount,
        volume_info=volume_info,
        scratch_root=scratch_root,
    )
    now = now or datetime.now()
    cutoff = (now - timedelta(hours=min_age_hours)).timestamp()

    candidates = find_build_output(
        root, max_depth=scratch_depth, exclude_top_level=SWEEP_EXCLUDED_TOP_LEVEL
    )

    # Staleness (native `find`), the open-file check and sizing (native `du`)
    # are each one slow call per candidate; a real Scratch tree can hold a
    # hundred of them, some holding hundreds of thousands of files (an Xcode
    # DerivedData, an SPM checkout). Run them across a small thread pool so
    # the I/O overlaps instead of serialising a hundred multi-second calls.
    def evaluate(p: Path) -> tuple[Path, bool, bool, int]:
        stale = is_stale(p, cutoff)
        if not stale:
            return p, False, False, 0
        open_ = lsof(p)
        size = 0 if open_ else dir_size(p)
        return p, True, open_, size

    workers = min(SWEEP_WORKERS, len(candidates)) or 1
    with ThreadPoolExecutor(max_workers=workers) as pool:
        results = list(pool.map(evaluate, candidates))

    held = [(p, size) for p, stale, open_, size in results if stale and not open_]
    return {
        "deleted": [],
        "held": held,
        "skipped": [p for p, stale, open_, _ in results if stale and open_],
        "errors": [],
        "total_bytes": 0,
        "held_bytes": sum(size for _, size in held),
        "candidates": len(candidates),
        "stale": sum(stale for _, stale, _, _ in results),
        "report_only": True,
    }


# ------------------------------------------------------------------ install


def _plist_bytes(python: str, script: str, log: str) -> bytes:
    return plistlib.dumps(
        {
            "Label": LAUNCH_AGENT_LABEL,
            "ProgramArguments": [python, script, "sweep", "--dry-run"],
            "StartCalendarInterval": {"Hour": 4, "Minute": 30},
            "StandardOutPath": log,
            "StandardErrorPath": log,
        }
    )


def install_schedule(
    *, run=subprocess.run, primary_checkout: Path | None = None
) -> None:
    primary_checkout = primary_checkout or PRIMARY_CHECKOUT
    here = Path(__file__).resolve()
    try:
        here.relative_to(primary_checkout.resolve())
    except (ValueError, OSError):
        raise SystemExit(
            f"teardown install-schedule: must run from the primary checkout "
            f"{primary_checkout}, not {here}"
        )
    LAUNCH_AGENT_PATH.parent.mkdir(parents=True, exist_ok=True)
    log_path = Path.home() / "Library" / "Logs" / f"{LAUNCH_AGENT_LABEL}.log"
    print(f"writing {LAUNCH_AGENT_PATH}")
    LAUNCH_AGENT_PATH.write_bytes(
        _plist_bytes(sys.executable, str(here), str(log_path))
    )
    uid = os.getuid()
    # bootstrap fails if the label is already loaded; bootout first, ignoring
    # failure (it simply was not loaded), so install-schedule is idempotent.
    print(f"launchctl bootout gui/{uid}/{LAUNCH_AGENT_LABEL} (idempotent)")
    run(["launchctl", "bootout", f"gui/{uid}/{LAUNCH_AGENT_LABEL}"], check=False)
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


def _parse_sweep_args(argv: list[str]) -> tuple[bool, Path | None]:
    """(dry_run, root). Raises SystemExit on any unknown flag or a --root
    missing its value, so a typo like --dryrun can never fall through into a
    real, non-dry-run sweep."""
    dry_run = False
    root: Path | None = None
    i = 0
    while i < len(argv):
        a = argv[i]
        if a == "--dry-run":
            dry_run = True
            i += 1
        elif a == "--root":
            if i + 1 >= len(argv):
                raise SystemExit("teardown sweep: --root needs a path")
            root = Path(argv[i + 1])
            i += 2
        else:
            raise SystemExit(
                f"teardown sweep: unknown argument {a!r} (expected --dry-run or --root PATH)"
            )
    return dry_run, root


def main(argv: list[str]) -> int:
    if not argv:
        print(__doc__)
        return 2
    cmd = argv[0]
    if cmd == "sweep":
        dry_run, root = _parse_sweep_args(argv[1:])
        result = sweep(root=root, dry_run=dry_run)
        print("Report only: retention proof missing; every candidate is held.")
        for p, size in result["held"]:
            print(f"held: {p} ({size / 1e9:.2f} GB)")
        for p in result["skipped"]:
            print(f"kept (open): {p}")
        for p, msg in result["errors"]:
            print(f"error: {p}: {msg}")
        print(
            f"held: {result['held_bytes'] / 1e9:.2f} GB across {len(result['held'])} "
            f"director{'y' if len(result['held']) == 1 else 'ies'}"
            f" ({result['stale']} stale of {result['candidates']} found,"
            f" {len(result['errors'])} error(s))"
        )
        return 0
    if cmd == "install-schedule":
        if len(argv) > 1:
            print(f"teardown install-schedule: unknown argument {argv[1]!r}")
            return 2
        install_schedule()
        return 0
    if cmd == "uninstall-schedule":
        if len(argv) > 1:
            print(f"teardown uninstall-schedule: unknown argument {argv[1]!r}")
            return 2
        uninstall_schedule()
        return 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
