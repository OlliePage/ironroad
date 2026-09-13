#!/usr/bin/env python3
"""Reject retired brand names in maintained files, filenames and symlink targets.

Git history, ignored local state and image lettering are outside this scan.
Tracked and new non-ignored files are checked from disk, including binary
metadata. The five literal definitions below make the rejection policy readable.
One exact inventory row may name the pre-cutover Fly app until it is retired;
that exception keeps a destructive operation's target explicit and reviewable.
Artwork still needs visual review when it changes.
"""

from __future__ import annotations

import argparse
from pathlib import Path
import re
import subprocess
import sys
import tempfile


FORBIDDEN_NAMES = (
    b"fitscape",
    b"fitnessxp",
    b"fitness-xp",
    b"fitness_xp",
    b"fitness xp",
)
PATTERN = re.compile(b"|".join(re.escape(name) for name in FORBIDDEN_NAMES), re.I)
POLICY_PATH = "scripts/check_brand.py"
RETIREMENT_RECORD = "docs/operations/2026-09-13-legacy-deployment-retirement.md"
# Remove this temporary exception when the remote app retirement is proven.
RETIREMENT_INVENTORY_LINE = b"| Fly app | `" + FORBIDDEN_NAMES[2] + b"` | `ironroad` |"


def list_files(root: Path) -> bytes:
    if (root / ".git").exists():
        return subprocess.check_output(
            ["git", "-C", str(root), "ls-files", "-z", "--cached", "--others", "--exclude-standard"]
        )
    # The Linux gate also runs on source exports without repository metadata.
    # A temporary index lets Git interpret .gitignore without changing the export.
    # Minimal compiler exports sometimes omit .gitignore; skip rebuildable caches
    # and local credentials there as well. History is never inspected.
    with tempfile.TemporaryDirectory(prefix="ironroad-brand-index-") as temporary:
        subprocess.run(["git", "init", "--bare", "-q", temporary], check=True)
        return subprocess.check_output([
            "git", "--git-dir", temporary, "--work-tree", str(root.resolve()),
            "ls-files", "-z", "--others", "--exclude-standard",
            "--exclude=.build/", "--exclude=.venv/", "--exclude=__pycache__/",
            "--exclude=.pytest_cache/", "--exclude=.env",
        ])


def scan(root: Path) -> tuple[list[str], int]:
    """Read working files without following symlinks outside the checkout."""
    listed = list_files(root)
    paths = sorted(set(name for name in listed.split(b"\0") if name))
    hits: list[str] = []
    checked = 0
    for raw_path in paths:
        name = raw_path.decode("utf-8", errors="surrogateescape")
        path = root / name
        # Missing tracked files are pending deletions, not maintained content.
        if not path.exists() and not path.is_symlink():
            continue
        checked += 1
        if PATTERN.search(raw_path):
            hits.append(f"{name}: retired brand in filename")
        if path.is_symlink():
            target = str(path.readlink()).encode("utf-8", errors="surrogateescape")
            if PATTERN.search(target):
                hits.append(f"{name}: retired brand in symlink target")
            continue
        if not path.is_file():
            hits.append(f"{name}: cannot inspect non-file Git entry")
            continue
        # Each exact definition line is allowed once, only in this policy file.
        definitions = {b'    b"' + token + b'",' for token in FORBIDDEN_NAMES}
        inventory_exception_available = name == RETIREMENT_RECORD
        for number, line in enumerate(path.read_bytes().splitlines(), 1):
            if name == POLICY_PATH and line in definitions:
                definitions.remove(line)
                continue
            if inventory_exception_available and line == RETIREMENT_INVENTORY_LINE:
                inventory_exception_available = False
                continue
            match = PATTERN.search(line)
            if match:
                # Never print surrounding content: a match could sit beside a secret.
                hits.append(f"{name}:{number}: retired brand token {match.group().decode('ascii')!r}")
    return hits, checked


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[1])
    args = parser.parse_args()
    try:
        hits, checked = scan(args.root)
    except (OSError, subprocess.CalledProcessError) as error:
        print(f"brand-check: unable to complete scan: {error}", file=sys.stderr)
        return 2
    if hits:
        print("brand-check: retired branding remains in maintained files:", file=sys.stderr)
        for hit in hits:
            print(f"  {hit}", file=sys.stderr)
        return 1
    print(f"brand-check: {checked} maintained files checked; only documented exact lines are exempt")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
