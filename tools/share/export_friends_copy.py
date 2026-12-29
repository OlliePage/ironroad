#!/usr/bin/env python3
"""Write the copy of Ironroad that friends are given.

    python3 tools/share/export_friends_copy.py <new-folder>

Takes the committed files at HEAD, keeps only what `INCLUDE` names, and lays
`tools/share/overlay/` on top (the friends' README and agent instructions). A new file in this repository therefore stays private until it
is named here. No Git history is written: this repository's history, release
receipts, design reviews and handover belong to one person.

The export refuses to finish if a kept file holds a home-folder path, an email
address or something shaped like a live credential. See tools/share/README.md.
"""

from __future__ import annotations

import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OVERLAY = ROOT / "tools" / "share" / "overlay"

# A trailing slash keeps a whole folder; anything else is one exact file.
INCLUDE = (
    "Apps/", "AppsTests/", "Sources/", "Tests/", "Ironroad.xcodeproj/",
    "assets/", "content/", "qa/", "design/items/approved/armoury-v1/balance-draft/catalogue.json",
    "tools/calibration/", "tools/character/", "tools/connection/", "tools/content/", "tools/world/",
    "Package.swift", "Package.resolved", "project.yml", "Dockerfile", "Dockerfile.dev",
    ".dockerignore", ".gitignore", ".gitattributes", "fly.toml", "fly.dev.toml",
    "docs/ironroad-app-spec.md",
    "docs/setup.md", "scripts/try-it.sh", "scripts/make-env.py", "scripts/personalise.py",
    "scripts/test.sh", "scripts/check_brand.py", "scripts/regenerate-project.sh",
    "scripts/image_stub_sources.py", "scripts/make-qa-certificate.sh", "scripts/qa-teardown.sh",
    "scripts/approved_ssd.py", "scripts/verify-hevy.sh", "scripts/linux-migration-gate.sh", "scripts/verify-sqlite-backup.sh",
    "scripts/tests/test_regenerate_project.py", "scripts/tests/test_image_stub_sources.py",
    "docs/operations/qa-rig.md", "docs/operations/content.md", "docs/operations/account-data.md",
    "docs/character/character-contract.md", "docs/world/world-contract.md",
    "docs/product/2026-09-02-energy-and-sleep-recovery.md",
    "docs/product/2026-09-02-world-map-and-journey-progression.md",
    "docs/product/2026-09-03-fights-monsters-and-loot.md",
    "docs/product/2026-09-03-journey-view-and-living-world.md",
    "docs/product/2026-09-06-grill-session-decisions.md",
    "docs/product/2026-09-06-ironroad-pitch.md",
    "docs/product/2026-09-08-intent-only-combat.md",
    "docs/product/2026-09-10-equipment-led-progression-and-loot.md",
    "docs/product/2026-09-10-kinetics-forging.md",
    "docs/product/2026-09-14-random-events.md",
    "docs/product/2026-09-22-diaries.md",
)

# These check the owner's design archive, audit records and TestFlight tool, which stay behind.
EXCLUDE = {
    "Tests/IronroadCoreTests/AppAuditRegisterTests.swift",
    "Tests/IronroadCoreTests/ApprovedArmouryRegisterTests.swift",
    "Tests/Allowlists/armoury-v1-deferred.txt",
    "tools/content/test_content.py",
}

# The technical guide is mostly server reference; friends get that part of it.
REFERENCE = "docs/technical-guide.md"
REFERENCE_STARTS = "### Running the webhook receiver\n"
REFERENCE_INTRO = """# Server reference

Every setting and address the server has, with the reasons behind them. It comes from
the owner's working notes, so it names their server and some files that are not in
this copy. To set up your own, start with [the setup guide](setup.md).

"""

# source -> destination, for files that move.
COPIES = {
    REFERENCE: REFERENCE,
    "design/branding/exports/iron-road-icon-256.png": "docs/images/icon.png",
    "design/reviews/2026-10-14-live-proof/home/home-routes.jpg": "docs/images/home.jpg",
    "design/reviews/2026-10-14-live-proof/skills/skills-grid.jpg": "docs/images/skills.jpg",
    "design/reviews/2026-10-14-live-proof/inventory-rig/bag.jpg": "docs/images/bag.jpg",
    "design/style/fight.png": "docs/images/fight.png",
}

REWRITES = (("/Users/olliepage/Developer/ironroad/", ""),)

# A home folder, an email address, or the shape of a live credential.
PRIVATE = re.compile(
    rb"/Users/(?!<)[a-z]+|[\w.+-]+@(?:gmail|icloud|hotmail|outlook|me)\.com"
    rb"|-----BEGIN [A-Z ]*PRIVATE KEY|sk-ant-\w{8}|gh[pousr]_\w{20}|github_pat_\w{10}"
    rb"|AKIA[0-9A-Z]{16}|FlyV1 fm|\bfo1_\w{20}"
)
# Checked by eye: a throwaway signing key and made-up paths, both in tests.
KNOWN_SAFE = {
    "Tests/APNsKitTests/APNsPushProviderTests.swift",
    "Tests/IronroadQATests/QAResetPlanTests.swift",
}
LINK = re.compile(r"(!?)\[([^\]]*)\]\(([^)\s]+)\)")


def kept(path: str) -> bool:
    if path in EXCLUDE:
        return False
    return any(path.startswith(i) if i.endswith("/") else path == i for i in INCLUDE)


def unlink_missing(target: Path, moved_from: Path | None = None) -> None:
    """Turn Markdown links to files that stayed behind into plain text."""
    def fix(match: re.Match[str]) -> str:
        bang, label, link = match.groups()
        path, hash_, anchor = link.partition("#")
        if not path or re.match(r"[a-z]+:", link):
            return match.group(0)
        if moved_from is not None:
            path = os.path.relpath(OUT / moved_from.parent / path, target.parent)
        if (target.parent / path).exists():
            return f"{bang}[{label}]({path}{hash_}{anchor})"
        return label
    text = target.read_text(encoding="utf-8")
    fixed = LINK.sub(fix, text)
    if fixed != text:
        target.write_text(fixed, encoding="utf-8")


def main() -> int:
    global OUT
    if len(sys.argv) != 2 or sys.argv[1].startswith("-"):
        print(__doc__)
        return 64
    OUT = Path(sys.argv[1]).resolve()
    if OUT.exists() or OUT.is_relative_to(ROOT):
        sys.exit(f"{OUT} must be a new folder outside this repository")

    listed = subprocess.check_output(["git", "-C", str(ROOT), "ls-files", "-z"], text=True)
    if subprocess.check_output(["git", "-C", str(ROOT), "status", "--porcelain"], text=True).strip():
        sys.exit("commit or stash your changes first, so the copy matches a commit")
    tracked = [p for p in listed.split("\0") if p]
    unused = [i for i in (*INCLUDE, *EXCLUDE, *COPIES) if not any(p == i or p.startswith(i) for p in tracked)]
    if unused:
        sys.exit("listed but no longer in the repository: " + ", ".join(unused))

    for path in filter(kept, tracked):
        place(ROOT / path, OUT / path)
    for source, destination in COPIES.items():
        place(ROOT / source, OUT / destination)
    _, found, reference = (OUT / REFERENCE).read_text(encoding="utf-8").partition(REFERENCE_STARTS)
    if not found:
        sys.exit(f"{REFERENCE} no longer has the heading {REFERENCE_STARTS.strip()!r}")
    (OUT / REFERENCE).write_text(REFERENCE_STARTS[1:] + reference, encoding="utf-8")
    for source in (p for p in OVERLAY.rglob("*") if p.is_file()):
        place(source, OUT / source.relative_to(OVERLAY))
    shutil.copyfile(OUT / "CLAUDE.md", OUT / "AGENTS.md")

    private = []
    for path in sorted(OUT.rglob("*")):
        name = path.relative_to(OUT).as_posix()
        if path.is_symlink():
            if not path.exists():
                sys.exit(f"{name} links to {path.readlink()}, which is not in the copy")
            continue
        if not path.is_file():
            continue
        data = path.read_bytes()
        for old, new in REWRITES:
            if old.encode() in data:
                data = data.replace(old.encode(), new.encode())
                path.write_bytes(data)
        if name not in KNOWN_SAFE and (hit := PRIVATE.search(data)):
            private.append(f"  {name}: {hit.group().decode(errors='replace')[:24]}")
        # Tests compare the generated reports under qa/ with their generators, letter for letter.
        if path.suffix == ".md" and not name.startswith("qa/"):
            unlink_missing(path)
    (OUT / REFERENCE).write_text(REFERENCE_INTRO + (OUT / REFERENCE).read_text(encoding="utf-8"), encoding="utf-8")
    if private:
        shutil.rmtree(OUT)
        sys.exit("nothing exported; these files look private:\n" + "\n".join(private))

    files = [p for p in OUT.rglob("*") if p.is_file()]
    print(f"{len(files)} files, {sum(p.stat().st_size for p in files) / 1e6:.0f} MB, in {OUT}")
    return 0


def place(source: Path, destination: Path) -> None:
    destination.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(source, destination, follow_symlinks=False)


if __name__ == "__main__":
    raise SystemExit(main())
