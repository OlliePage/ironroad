#!/usr/bin/env python3
"""The Train in Ironroad boards are a contract; this checks the built app against them.

Ollie, 27 December 2026: "I want the Train and Ironroad Claude design artefact to be a sort of
contract where, when a subagent has built whatever slice has been given, it should be compared."

design/contract/train/ holds the contract: `contract.json` (each agreed screen, the slice that
builds it and what must be there), `boards/` (its picture), `source/` (the board's own file, byte
for byte as on the canvas), `built/` (the accepted photo of the real app) and `verdicts/`.

    capture --udid ID --device iphone --slice N --out DIR   photograph the app, one state at a time and each on
            [--only STATE ...]                              a clean start
    pair    --photos DIR --slice N --out DIR                board, photo and difference side by side
    record  --slice N --state S --photo FILE --results FILE keep a checker's verdict
            --checked-by WHO --built-by WHO --commit SHA
    gate    --slice N [--photos DIR]                        may this slice go out?
    check                                                   is the contract whole, and is every slice
                                                            the roadmap calls built signed off?
    live    FILE                                            has the canvas moved on? FILE is list_files

Slices are built in lanes, not in number order, so `gate --slice N` looks at the screens of N and of every
slice the roadmap already calls built: a later one cannot quietly spoil an earlier one. With --photos, a
screen that no longer looks like its accepted photo needs a fresh verdict. README.md beside the contract says
who does what.
"""

from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import json
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HOME = ROOT / "design/contract/train"
GRAPH = ROOT / "docs/roadmap/tech-tree.json"
BUNDLES = {
    "iphone": "uk.co.ollie.ironroad",
    "ipad": "uk.co.ollie.ironroad",
    "ipad-upright": "uk.co.ollie.ironroad",  # turn the simulator before photographing
    "ipad-mini": "uk.co.ollie.ironroad",  # an iPad mini, upright
    "watch": "uk.co.ollie.ironroad.watch",
}
KINDS = {"words", "layout", "look", "art", "behaviour", "motion"}
# Not "branch": that status reaches the main branch before the photos and verdicts do, and every other
# branch would be refused until they arrived. `gate` guards the slice on its way in.
BUILT = {"merged", "dark", "live", "done"}
DROPPED = "out"
LATER = "later"
VERDICTS = {"match", "agreed", "differs"}
# How much of any one small square (40 points a side) may differ from the accepted photo before somebody
# has to look again. Judged square by square, because a missing tick is nothing beside a whole screen.
CHANGED = 0.05
# The boards have no date, so any day will do as long as it is always the same one.
IPAD_DAY = "2026-12-28"
TILE = 40


def sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def load(home: Path) -> dict:
    return json.loads((home / "contract.json").read_text())


def due(state: dict, built: set[str]) -> dict[str, dict]:
    """What must be there once these slices are built. A must may arrive later than its screen."""
    if state["slice"] not in built:
        return {}
    return {m["id"]: m for m in state["must"] if m.get("slice", state["slice"]) in built}


def shape_problems(home: Path) -> list[str]:
    contract, out = load(home), []
    for name, state in contract["states"].items():
        board, picture = home / "source" / f"{state['board']}.dc.html", home / "boards" / f"{name}.jpg"
        if not picture.exists() or sha(picture) != state["picture"]:
            out.append(f"{name}: its board picture is missing or is not the one agreed")
        if not board.exists():
            out.append(f"{name}: the board's own file, {board.name}, is missing")
        ids = [m["id"] for m in state["must"]]
        if not ids:
            out.append(f"{name}: nothing is asked of it")
        if len(ids) != len(set(ids)):
            out.append(f"{name}: two musts share an id")
        out += [f"{name}: {m['id']} has no such kind: {m['kind']}" for m in state["must"] if m["kind"] not in KINDS]
        named = {state["slice"], *(m["slice"] for m in state["must"] if "slice" in m)}
        out += [f"{name}: slice {n} is not in the programme" for n in sorted(named - {*contract["slices"], LATER})]
    for board, pinned in contract["canvas"]["boards"].items():
        kept = home / "source" / board
        if kept.exists() and sha(kept) != pinned:
            out.append(f"{board}: the kept file is not the one pinned from the canvas")
    return out


def pin(home: Path, state: dict) -> str | None:
    """The board's own file as pinned. It holds the motion and timing a still picture cannot show."""
    return load(home)["canvas"]["boards"].get(f"{state['board']}.dc.html")


def verdict_problem(home: Path, name: str, state: dict, built: set[str]) -> str | None:
    musts = due(state, built)
    if not musts:
        return None
    path = home / "verdicts" / f"{name}.json"
    if not path.exists():
        return "nobody has compared it with its board"
    v = json.loads(path.read_text())
    if v["board"] != state["picture"] or v.get("source") != pin(home, state):
        return "the board changed after it was compared"
    photo = home / "built" / f"{name}.jpg"
    if not photo.exists() or sha(photo) != v["photo"]:
        return "the photo is not the one that was compared"
    if same_person(v["checkedBy"], v["builtBy"]):
        return "the builder checked their own work"
    for mid, must in musts.items():
        result = v["results"].get(mid)
        if result is None or result.get("asked") != must["text"]:
            return f"not compared: {must['text']}"
        if result["verdict"] == "agreed" and not result.get("ollieSaid", "").strip():
            return f"called agreed without Ollie's words: {must['text']}"
        if result["verdict"] not in ("match", "agreed"):
            return f"differs: {must['text']} ({result.get('note', '')})"
    return None


def same_person(checked: str, built: str) -> bool:
    checked, built = checked.strip().lower(), built.strip().lower()
    return not checked or not built or checked == built


def gate_problems(home: Path, built: set[str], photos: Path | None = None) -> list[str]:
    out = []
    for name, state in load(home)["states"].items():
        why = verdict_problem(home, name, state, built)
        if why is None and photos is not None and due(state, built):
            now = photos / f"{name}.png"
            if not now.exists():
                why = "no photo of it was taken this time"
            else:
                worst, where = worst_square(home / "built" / f"{name}.jpg", now, state["device"])
                if worst > CHANGED:
                    why = f"it has changed since it was accepted (most at {where[0]}, {where[1]})"
        if why:
            out.append(f"{name} (slice {state['slice']}): {why}")
    return out


def built_slices(home: Path, graph: Path) -> set[str]:
    status = {n["id"]: n["status"] for n in json.loads(graph.read_text())["nodes"]}
    slices = load(home)["slices"]
    # A node Ollie has dropped is no reason to stop looking at the rest of its slice.
    kept = {k: [status.get(n) for n in nodes if status.get(n) != DROPPED] for k, nodes in slices.items()}
    return {k for k, statuses in kept.items() if statuses and all(s in BUILT for s in statuses)}


def whole_problems(home: Path, graph: Path) -> list[str]:
    """What stops a release: a contract that is itself broken."""
    out = shape_problems(home)
    known = {n["id"] for n in json.loads(graph.read_text())["nodes"]}
    for number, nodes in load(home)["slices"].items():
        out += [f"slice {number}: {n} is not on the roadmap" for n in nodes if n not in known]
    return out


def check_problems(home: Path, graph: Path) -> list[str]:
    return whole_problems(home, graph) + [f"called built, but {p}" for p in gate_problems(home, built_slices(home, graph))]


def live_problems(home: Path, listing: dict) -> list[str]:
    pinned = load(home)["canvas"]["boards"]
    now = {
        f["path"].removeprefix("project/"): f["sha256"]
        for f in listing["files"]
        if f["path"].startswith("project/") and f["path"].endswith(".dc.html")
    }
    out = [f"{b}: changed on the canvas" for b in pinned if b in now and now[b] != pinned[b]]
    out += [f"{b}: gone from the canvas" for b in pinned if b not in now]
    aside = load(home)["canvas"].get("notScreens", [])
    return out + [f"{b}: new on the canvas" for b in now if b not in pinned and b not in aside]


def moved(a: Path, b: Path):
    """White where the colour moved by more than JPEG and text smoothing can explain, at a third of the size."""
    from PIL import Image, ImageChops, ImageFilter

    one, two = Image.open(a).convert("RGB"), Image.open(b).convert("RGB")
    size = (one.width // 3, one.height // 3)
    one, two = (i.resize(size, Image.Resampling.BOX).filter(ImageFilter.BoxBlur(1)) for i in (one, two))
    bands = ImageChops.difference(one, two).split()
    most = ImageChops.lighter(ImageChops.lighter(bands[0], bands[1]), bands[2])
    return most.point(lambda v: 255 if v >= 28 else 0)


def difference(a: Path, b: Path) -> float:
    marks = moved(a, b)
    return marks.histogram()[255] / (marks.width * marks.height)


def worst_square(a: Path, b: Path, device: str) -> tuple[float, tuple[int, int]]:
    """The most changed square and where it is, in pixels of the accepted photo."""
    marks = moved(a, b)
    if device == "watch":  # its clock is the real time, and simctl cannot set it
        marks.paste(0, (marks.width // 2, 0, marks.width, marks.height // 8))
    worst, where = 0.0, (0, 0)
    # Overlapping by half, so a small control cannot hide by lying across four squares.
    for y in range(0, max(1, marks.height - TILE // 2), TILE // 2):
        for x in range(0, max(1, marks.width - TILE // 2), TILE // 2):
            share = marks.crop((x, y, x + TILE, y + TILE)).histogram()[255] / TILE**2
            if share > worst:
                worst, where = share, (x * 3, y * 3)
    return worst, where


def same_shape(home: Path, name: str, photo: Path) -> None:
    from PIL import Image

    with Image.open(home / "boards" / f"{name}.jpg") as board, Image.open(photo) as real:
        if abs(real.width / real.height - board.width / board.height) > 0.02:
            raise SystemExit(f"{name}: the photo is {real.size}, a different shape from its board {board.size}")


def pair(home: Path, name: str, photo: Path, out: Path) -> float:
    from PIL import Image, ImageChops

    same_shape(home, name, photo)
    board, real = Image.open(home / "boards" / f"{name}.jpg").convert("RGB"), Image.open(photo).convert("RGB")
    real = real.resize(board.size, Image.Resampling.LANCZOS)
    apart = ImageChops.difference(board, real).point(lambda v: min(255, v * 3))
    sheet = Image.new("RGB", (board.width * 3 + 80, board.height), (90, 90, 90))
    for i, picture in enumerate((board, real, apart)):
        sheet.paste(picture, (i * (board.width + 40), 0))
    sheet.save(out / f"{name}.png")
    return difference(home / "boards" / f"{name}.jpg", photo)


def chosen(home: Path, built: set[str], device: str | None = None) -> list[str]:
    states = load(home)["states"].items()
    return [n for n, s in states if due(s, built) and device in (None, s["device"])]


def capture(
    home: Path, udid: str, device: str, built: set[str], out: Path, wait: float, only: list[str] | None = None
) -> None:
    """The DEBUG app opens its own screen, never a copy of it, fed with the board's figures.

    The app is emptied before each photo, so give it a simulator whose Ironroad nobody wants to keep."""
    # "booted" would photograph, and change the clock of, whichever simulator somebody else has running.
    if not re.fullmatch(r"[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}", udid):
        raise SystemExit(f"{udid}: give the simulator's own ID, from `xcrun simctl list devices`")
    out.mkdir(parents=True, exist_ok=True)
    states = load(home)["states"]
    # simctl can neither read from nor write to the SSD, and sends no photo down a pipe, so both pass through the Mac's own disk.
    with tempfile.TemporaryDirectory(prefix="ironroad-train-photo-", dir=Path.home() / "Library/Caches") as own:
        app, shot = Path(own) / "Ironroad.app", Path(own) / "photo.png"
        command = ["xcrun", "simctl", "get_app_container", udid, BUNDLES[device], "app"]
        installed = subprocess.run(command, check=True, capture_output=True, text=True).stdout.strip()
        shutil.copytree(installed, app, symlinks=True)
        try:
            for name in chosen(home, built, device):
                if only and name not in only:
                    continue
                clock = states[name].get("clock", "18:04")
                if device.startswith("ipad"):  # it writes the date as well, which would make every photo old by morning
                    clock = dt.datetime.fromisoformat(f"{IPAD_DAY}T{clock}").astimezone().isoformat(timespec="milliseconds")
                if device != "watch":
                    subprocess.run(["xcrun", "simctl", "status_bar", udid, "override", "--time", clock], check=True)
                # Taken off and put back, which empties it: Home shows the last Log it read, so a photo of it would
                # otherwise depend on the one before.
                subprocess.run(["xcrun", "simctl", "uninstall", udid, BUNDLES[device]], check=True)
                subprocess.run(["xcrun", "simctl", "install", udid, str(app)], check=True)
                command = ["xcrun", "simctl", "launch", "--terminate-running-process", udid, BUNDLES[device]]
                subprocess.run([*command, "--ironroad-train-state", name], check=True, capture_output=True)
                time.sleep(wait)
                subprocess.run(["xcrun", "simctl", "io", udid, "screenshot", str(shot)], check=True, capture_output=True)
                (out / f"{name}.png").write_bytes(shot.read_bytes())
                print(f"photographed {name}")
        finally:
            if device != "watch":
                subprocess.run(["xcrun", "simctl", "status_bar", udid, "clear"], check=False)


def record(
    home: Path, name: str, photo: Path, results: dict, checked: str, built_by: str, commit: str, built: set[str]
) -> None:
    from PIL import Image

    # Everything is looked at before anything is written, so a mistake cannot spoil a verdict already kept.
    state = load(home)["states"].get(name)
    if state is None:
        raise SystemExit(f"{name}: no such screen in the contract")
    if same_person(checked, built_by):
        raise SystemExit("say who built it and who checked it: two different names")
    if not re.fullmatch(r"[0-9a-f]{7,40}", commit):
        raise SystemExit(f"{commit}: not a commit")
    asked = {i: m["text"] for i, m in due(state, built).items()}
    if set(results) - set(asked):
        early = ", ".join(sorted(set(results) - set(asked)))
        raise SystemExit(f"{name}: no such must, or not due yet, so it cannot be answered: {early}")
    for mid, result in results.items():
        if not isinstance(result, dict) or result.get("verdict") not in VERDICTS:
            raise SystemExit(f'{name}: {mid} needs {{"verdict": "match", "agreed" or "differs", "note": "..."}}')
    same_shape(home, name, photo)
    for folder in ("built", "verdicts"):
        (home / folder).mkdir(exist_ok=True)
    kept = home / "built" / f"{name}.jpg"
    Image.open(photo).convert("RGB").save(kept, quality=80, subsampling=0, optimize=True)
    verdict = {
        "board": state["picture"],
        "source": pin(home, state),
        "photo": sha(kept),
        "commit": commit,
        "builtBy": built_by,
        "checkedBy": checked,
        "checkedOn": dt.date.today().isoformat(),
        "results": {k: {**v, "asked": asked[k]} for k, v in results.items()},
    }
    (home / "verdicts" / f"{name}.json").write_text(json.dumps(verdict, indent=1, ensure_ascii=False) + "\n")


def report(problems: list[str], fine: str) -> int:
    print("\n".join(problems) if problems else fine)
    return 1 if problems else 0


def main(argv: list[str]) -> int:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="do", required=True)
    sub.add_parser("check")
    sub.add_parser("whole")
    sub.add_parser("live").add_argument("listing", type=Path)
    for name in ("capture", "pair", "gate"):
        c = sub.add_parser(name)
        c.add_argument("--slice", required=True)
        if name == "capture":
            c.add_argument("--udid", required=True)
            c.add_argument("--device", choices=BUNDLES, required=True)
            c.add_argument("--wait", type=float, default=4)
            c.add_argument("--only", nargs="+", metavar="STATE")
        else:
            c.add_argument("--photos", type=Path, required=name == "pair")
        if name != "gate":
            c.add_argument("--out", type=Path, required=True)
    r = sub.add_parser("record")
    for flag in ("--slice", "--state", "--checked-by", "--built-by", "--commit"):
        r.add_argument(flag, required=True)
    for flag in ("--photo", "--results"):
        r.add_argument(flag, type=Path, required=True)
    a = p.parse_args(argv)

    if "slice" in a:
        if a.slice not in load(HOME)["slices"]:
            raise SystemExit(f"no slice {a.slice}; the contract has {', '.join(load(HOME)['slices'])}")
        built = built_slices(HOME, GRAPH) | {a.slice}
    if a.do == "whole":
        # Comparing goes on beside a release, and what it finds goes in the next (Ollie, 28 December 2026).
        waiting = len(gate_problems(HOME, built_slices(HOME, GRAPH)))
        return report(whole_problems(HOME, GRAPH), f"the contract is whole; {waiting} built screens still wait to be compared")
    if a.do == "check":
        return report(check_problems(HOME, GRAPH), "the contract is whole, and every built slice is signed off")
    if a.do == "live":
        return report(live_problems(HOME, json.loads(a.listing.read_text())), "the canvas is as pinned")
    if a.do == "gate":
        good = f"slice {a.slice} matches the boards, and so does all that was built before"
        return report(gate_problems(HOME, built, a.photos), good)
    if a.do == "capture":
        capture(HOME, a.udid, a.device, built, a.out, a.wait, a.only)
    if a.do == "record":
        record(HOME, a.state, a.photo, json.loads(a.results.read_text()), a.checked_by, a.built_by, a.commit, built)
    if a.do == "pair":
        a.out.mkdir(parents=True, exist_ok=True)
        for name in chosen(HOME, built):
            photo = a.photos / f"{name}.png"
            print(f"{name}: {pair(HOME, name, photo, a.out):.1%} apart" if photo.exists() else f"{name}: no photo")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
