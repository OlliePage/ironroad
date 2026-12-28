#!/usr/bin/env python3
"""Prove that the friends' copy stands on its own, as far as that goes without a build.

    python3 tools/share/try_friends_copy.py <new-folder>

Exports the copy, gives it a friend's names and checks that:

- nothing in it needs a file that stayed behind;
- every folder Package.swift names is there;
- none of the owner's names is left, not even encoded inside a longer text;
- the Xcode project can be made again under the new names.

It builds nothing. At the end it prints the two trial runs that do, to be typed by
hand: the practice server, and the app under another name.
"""

from __future__ import annotations

import base64
import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.dont_write_bytecode = True  # The export wants a clean checkout.
sys.path.insert(0, str(ROOT / "tools" / "share"))
import export_friends_copy as export  # noqa: E402

OWNERS = ("uk.co.ollie.ironroad", "4YXXQUP56L", "ironroad.fly.dev", "ironroad-dev.fly.dev")
FRIENDS = ("--bundle-id", "com.example.ironroad", "--team-id", "ABCDE12345", "--fly-app", "jo-practice")
# These name the old values on purpose (KEEP and SKIP in overlay/scripts/personalise.py).
STILL_NAMED = {"README.md", "SETUP.md", "CLAUDE.md", "AGENTS.md", "scripts/personalise.py", "AppsTests/Shared/SetupCodeTests.swift"}

# Files that name something left behind and do well without it. Look before adding one: a test
# or a script that opens the missing file fails for every friend.
ONLY_MENTIONS = {
    "Sources/IronroadPersistence/AccountTableManifest.swift": "tells an operator where copies may lie",
    "Sources/IronroadCalibration/Economy/EconomyReport.swift": "gives a page to read",
    "Sources/IronroadCalibration/Gear/GearPacingReport.swift": "gives a page to read",
    "Tests/IronroadPersistenceTests/SQLiteAccountErasureTests.swift": "checks that sentence",
    "Tests/IronroadCoreTests/RoutineTitleCaseScanTests.swift": "gives a board as a reason",
    "Tests/iOSUITests/IronroadNotificationSurfaceAcceptanceTests.swift": "names the owner's tool that runs it",
    "Tests/iOSUITests/PracticeServer.swift": "skips itself without the owner's tool",
    "Tests/watchOSUITests/WatchCelebrationHostAcceptanceTests.swift": "gives a page to read",
    "scripts/check_brand.py": "knows one old file by its checksum",
    "scripts/linux-migration-gate.sh": "gives a page to read",
    "scripts/test.sh": "--python, which the friends' CLAUDE.md says does not work",
    "tools/character/blender/_rig.py": "gives a page to read",
    "tools/character/ironroad_bake/__init__.py": "gives a page to read",
}


def run(*command: object, where: Path) -> str:
    done = subprocess.run([str(part) for part in command], cwd=where, capture_output=True, text=True)
    if done.returncode:
        sys.exit(f"{' '.join(map(str, command))} failed:\n{(done.stderr or done.stdout).strip()}")
    return done.stdout


def text_of(path: Path) -> str | None:
    try:
        return path.read_text(encoding="utf-8")
    except UnicodeDecodeError:
        return None


def left_behind(copy: Path) -> dict[str, list[str]]:
    """Each file of code in the copy, with what it names that is only in this repository."""
    tracked = set(filter(None, run("git", "ls-files", where=ROOT).split("\n")))
    here = tracked | {str(folder) for path in tracked for folder in Path(path).parents}
    found: dict[str, list[str]] = {}
    for path in sorted(copy.rglob("*")):
        if path.suffix not in {".swift", ".py", ".sh", ".yml"} or not path.is_file():
            continue
        lines = [line for line in (text_of(path) or "").split("\n") if "/" in line and not line.lstrip().startswith(("//", "#", "*"))]
        names = {name.strip("./") for line in lines for name in re.findall(r"[\w.+@/-]+", line) if "/" in name.strip("./")}
        if gone := sorted(name for name in names if name in here and not (copy / name).exists()):
            found[path.relative_to(copy).as_posix()] = gone
    return found


def missing_targets(copy: Path) -> list[str]:
    package = (copy / "Package.swift").read_text(encoding="utf-8")
    folders = []
    for kind, rest in re.findall(r"\n        \.(target|testTarget|executableTarget)\((.*?)(?=\n        \.|\Z)", package, re.S):
        name = re.search(r'name: "([^"]+)"', rest)
        path = re.search(r'\bpath: "([^"]+)"', rest)
        folders.append(path[1] if path else f"{'Tests' if kind == 'testTarget' else 'Sources'}/{name[1]}")
    if len(folders) < 20:
        sys.exit("Package.swift is written in a way this check cannot read")
    return [folder for folder in folders if not (copy / folder).is_dir()]


def owners_names(copy: Path) -> list[str]:
    needles = {name: name for name in OWNERS}
    for name in OWNERS:
        needles[name.encode().hex()] = f"{name}, in hexadecimal"
        for shift in range(3):  # Base64 looks different at each of three places.
            core = base64.b64encode(b"\0" * shift + name.encode()).decode().rstrip("=")[(0, 2, 3)[shift]:-1]
            needles[core] = needles[core.replace("+", "-").replace("/", "_")] = f"{name}, in Base64"
    pattern = re.compile(r"(?<![\w-])(?:" + "|".join(map(re.escape, OWNERS)) + ")|" + "|".join(
        map(re.escape, (needle for needle in needles if needle not in OWNERS))))
    found = []
    for path in sorted(copy.rglob("*")):
        name = path.relative_to(copy).as_posix()
        if name in STILL_NAMED or name.startswith("docs/") or path.is_symlink() or not path.is_file():
            continue
        if hit := pattern.search(text_of(path) or ""):
            found.append(f"{name}: {needles[hit.group()]}")
    return found


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1].startswith("-"):
        print(__doc__)
        return 64
    copy = Path(sys.argv[1]).resolve()
    export.main()
    # A friend's copy is a Git repository of its own, and some scripts ask Git what is there.
    # Nothing is signed, and no hook of this computer runs.
    git = ("git", "-c", "core.hooksPath=/dev/null", "-c", "commit.gpgsign=false", "-c", "user.name=Friend", "-c", "user.email=friend@example.com")
    run("git", "init", "-q", where=copy)
    run(*git, "add", "-A", where=copy)
    run(*git, "commit", "-q", "-m", "The copy as it was given", where=copy)

    faults = [f"{name} needs {', '.join(gone)}" for name, gone in left_behind(copy).items() if name not in ONLY_MENTIONS]
    faults += [f"Package.swift names {folder}, which is not in the copy" for folder in missing_targets(copy)]
    run(sys.executable, "scripts/check_brand.py", where=copy)
    print("Nothing it needs stayed behind." if not faults else "Something it needs stayed behind.")

    print(run(sys.executable, "scripts/personalise.py", *FRIENDS, where=copy).strip())
    faults += [f"still the owner's: {name}" for name in owners_names(copy)]
    run("scripts/regenerate-project.sh", where=copy)
    run(*git, "commit", "-q", "-a", "-m", "A friend's own names", where=copy)
    run("scripts/regenerate-project.sh", "--check", where=copy)
    print("The Xcode project is made again under the new names.")

    if faults:
        sys.exit("\n" + "\n".join(faults))
    print(f"""
All of that holds. Two trial runs are left, and both build. In {copy}:

1. The practice server in one command. Needs Docker; 10 to 30 minutes the first time.
     ./scripts/try-it.sh && ./scripts/try-it.sh stop
2. Everything under another name. Needs Xcode.
     ./scripts/test.sh
     xcodebuild -project Ironroad.xcodeproj -scheme Ironroad -configuration Debug \\
         -destination 'generic/platform=iOS Simulator' -derivedDataPath .build/DerivedData build""")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
