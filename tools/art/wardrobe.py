"""Build and review training kit. See docs/art/wardrobe.md for the artist workflow."""
from __future__ import annotations

import argparse
import copy
import csv
from contextlib import closing
import hashlib
import json
import os
from pathlib import Path
import re
import sqlite3
import subprocess
import sys
import tempfile

from PIL import Image

import own_body as body
import validate_art
import wardrobe_coverage

HERE = Path(__file__).resolve().parent / "wardrobe"
SOURCE = body.ROOT / "design/concepts/train/wardrobe"
ART = body.ART
# Each rectangle names one painting in the source atlas, in the rig's original coordinates.
# Both sides of a joint and both sides of the body share it. A chest includes its neck.
FITS = {
    "leather_jerkin": (2, {"ride": ["busts", 0, 627, 627, 627], "upright": ["upright", 159, 605, 322, 601]}),
    "plate_cuirass": (3, {"ride": ["busts", 627, 627, 627, 627], "upright": ["upright", 734, 605, 322, 601]}),
    "leather_hood": (2, {"head": ["upper", 880, 625, 284, 289]}),
    "plate_helm": (3, {"head": ["upper", 880, 920, 284, 309]}),
    "wooden_heeled_boots": (2, {"shoe": ["parts", 860, 710, 321, 220]}),
    "plate_sabatons": (3, {"shoe": ["parts", 860, 1005, 321, 220]}),
    "leather_palm_guards": (2, {"grip": ["upper", 687, 831, 138, 86]}),
    "plate_gauntlets": (3, {"grip": ["upper", 611, 1076, 201, 152]}),
    "tattered_cape": (2, {"cape": ["extras", 0, 0, 828, 646]}),
    "road_amulet": (2, {"amulet": ["extras", 851, 67, 377, 549]}),
}
for _name, _fit, _y, _height in (("leather_leggings", 2, 625, 283), ("plate_greaves", 3, 920, 329)):
    FITS[_name] = (_fit, {"belt": ["extras", 638, 785, 604, 307], "thigh": ["parts", 35, _y, 399, 303],
                          "shin": ["parts", 540, _y, 221, _height]})
SLOTS = {item: slot for slot, items in body.wearable().items() for item in items}


def require(test, reason):
    if not test:
        raise ValueError(reason)


def book():
    return json.loads((ART / "book.json").read_text())


def safe(name):
    require(isinstance(name, str) and re.fullmatch(r"[A-Za-z0-9_-]+", name), f"Invalid name {name!r}")
    return name


def plan(item, like, *, draft=None):
    require(safe(like) in FITS, f"Choose one of {', '.join(FITS)}")
    require(safe(item) in SLOTS, f"{item} is not wearable in the game catalogue")
    slot = SLOTS[item]
    require(slot == SLOTS[like], f"{item} belongs on {slot}, {like} belongs on {SLOTS[like]}")
    require(item not in FITS or item == like, "An original painting needs its own fit")
    if draft is None:
        draft = book()
    pictures = []
    for name, layers in draft["pictures"].items():
        # The sash occupies the cape slot in game, but sits over the waist.
        if item == "ironbelly_sash":
            require(like == "tattered_cape", "Use the cape atlas for the sash")
            if not any(layer["name"] == "sash" for layer in layers):
                belt = next(i for i, layer in enumerate(layers) if layer["name"] == "belt")
                layers.insert(belt + 1, dict(name="sash", slot=slot, items=[]))
        for layer in layers:
            items = layer.get("items", [])
            matches = layer["name"] == "sash" if item == "ironbelly_sash" else like in items
            if matches:
                require(layer.get("slot") == slot, f"{name} has the wrong slot for {like}")
                if item not in items:
                    items.append(item)
                if name not in pictures:
                    pictures.append(name)
            elif item in items:
                raise ValueError(f"{name} already uses {item} on another fit")
    require(pictures, f"No animation uses {like}")
    return draft, pictures


def geometry(draft, name):
    safe(name)
    scale = body.pixel_scale(draft, name)
    require(scale == 6, f"{name} needs a 6× rig")
    w, h = body.stand_in(name).size
    count = body.DRAWINGS[name]
    return dict(picture=name, width=w * scale // count, height=h * scale, count=count)


def jobs(draft, item=None, like=None, source=None):
    """The book decides what to paint, including far limbs, hidden layers and size groups."""
    results = []
    remaining = set()
    if source and (source / "corrections").exists():
        remaining = {p for p in (source / "corrections").rglob("*") if p.is_file() and not p.name.endswith(".prompt.txt")}
    for name, layers in draft["pictures"].items():
        size = geometry(draft, name)
        for layer in layers:
            for worn in layer.get("items", [None]):
                if item and worn != item:
                    continue
                template = like or worn
                require(not template or template in FITS, f"Missing source for {template}")
                for i, stage in enumerate(layer.get("stages", [None])):
                    stem = safe(layer["name"]) + (f"-{worn}" if worn else "") + (f"-{stage:02}" if stage else "")
                    fixes = {}
                    for j in range(size["count"]):
                        if remaining:
                            file = source / "corrections" / name / stem / f"{j + 1:02}.png"
                            if file in remaining:
                                fixes[j] = str(file)
                                remaining.remove(file)
                    results.append(dict(**size, file=stem + ".png", layer=layer["name"], index=i,
                                        fit=FITS[template][0] if template else None, worn=worn, fixes=fixes))
    require(not remaining, f"Unknown correction paths {sorted(remaining)}")
    require(len({(j["picture"], j["file"]) for j in results}) == len(results), "Duplicate layer output")
    return results


def render(action, out, **values):
    request = dict(action=action, source=str(SOURCE), out=str(out), **values)
    result = subprocess.run(["node", str(HERE / "render.cjs")], input=json.dumps(request), text=True,
                            stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    require(not result.returncode, result.stderr.strip() or "Renderer failed")


def pngs(folder):
    return {p.relative_to(folder) for p in folder.glob("*/*.png")}


def check_strips(batch, out, item=None, like=None):
    """A valid bare body alone says nothing about a dropped sleeve or an empty helmet frame."""
    for job in batch:
        path = Path(job["picture"]) / job["file"]
        w, h = job["width"], job["height"]
        with Image.open(out / path) as sheet:
            require(sheet.size == (w * job["count"], h) and sheet.mode == "RGBA", f"Bad sheet {path}")
            alpha = sheet.getchannel("A")
        if not item:
            continue
        ref = ART / path.parent / path.name.replace(f"-{item}", f"-{like}")
        if job.get("layer") == "sash":
            ref = ref.with_name("belt-leather_leggings" + ("-01" if job["picture"] == "TrainRideTurn" else "") + ".png")
        with Image.open(ref) as template:
            expected = template.getchannel("A")
        for i in range(job["count"]):
            rect = (w * i, 0, w * (i + 1), h)
            label = f"{path} frame {i + 1}"
            mask = alpha.crop(rect)
            bounds = mask.getbbox()
            require(bounds, f"Empty {label}")
            left, top, right, bottom = bounds
            require(left > 0 and top > 0 and right < w and bottom < h, f"Clipped {label}")
            require(mask.crop(expected.crop(rect).getbbox()).getbbox(), f"Detached {label}")


def verify(out):
    """Rebuild without writing to the checkout. Compare decoded pixels, independent of PNG compression."""
    draft = book()
    issues = body.problems(draft, ART)
    require(not issues, "\n".join(issues))
    out.mkdir()
    registered = {p.parent.name: p.parent for p in (SOURCE / "items").glob("*/fit.json")}
    base = copy.deepcopy(draft)
    for layers in base["pictures"].values():
        for layer in layers:
            if "items" in layer:
                layer["items"] = [s for s in layer["items"] if s not in registered]
    batch = jobs(base)
    render("build", out, jobs=batch)
    for name, folder in registered.items():
        item, like, _, changes = read_source(folder)
        require(item == name and plan(item, like)[0] == draft, f"Unregistered or incomplete {item}")
        paint(folder, out, item, like, changes)
    require(pngs(ART) == pngs(out), "Generated and shipped file lists differ")
    for path in sorted(pngs(out)):
        with Image.open(ART / path) as old, Image.open(out / path) as new:
            require(old.size == new.size and old.convert("RGBA").tobytes() == new.convert("RGBA").tobytes(),
                    f"Changed pixels in {path}")
    print(f"Matched {len(pngs(out))} sheets in {len(draft['pictures'])} animations")


def describe(item, like):
    draft, pictures = plan(item, like)
    batch = jobs(draft, item, like)
    print(f"{item} on {SLOTS[item]} using {like}")
    for key, (_, _, _, w, h) in FITS[like][1].items():
        print(f"  {key}.png   {w} × {h}")
    for name in pictures:
        selected = [job for job in batch if job["picture"] == name]
        print(f"  {name}   {len(selected)} sheets × {selected[0]['count']} frames")
    print(f"{len(batch)} sheets, {sum(j['count'] for j in batch)} layer frames")
    missing = draft["pictures"].keys() - set(pictures)
    if missing:
        print("No fit in " + ", ".join(sorted(missing)))


def coverage():
    writer = csv.writer(sys.stdout, lineterminator="\n")
    writer.writerows(wardrobe_coverage.coverage_rows(body.ROOT))


def extract(folder, sheet, frame):
    """Seed a single frame override, retaining the transparent margin and the registration."""
    item, like, _, batch = read_source(folder)
    job = next((j for j in batch if (j["picture"], j["file"]) == (sheet.parent.name, sheet.name)), None)
    require(job and 1 <= frame <= job["count"], f"Unknown sheet or frame for {item} on {like}")
    target = folder / "corrections" / sheet.parent.name / sheet.stem / f"{frame:02}.png"
    w, h = job["width"], job["height"]
    with Image.open(sheet) as src:
        require(src.mode == "RGBA" and src.size == (w * job["count"], h), "Unexpected sheet dimensions or mode")
        target.parent.mkdir(parents=True, exist_ok=True)
        with target.open("xb") as out:
            src.crop((w * (frame - 1), 0, w * frame, h)).save(out, "PNG")
    print(f"Redraw {target} and add {target.with_suffix('.prompt.txt')}")


def start(item, like, folder):
    describe(item, like)
    folder.mkdir()
    (folder / "guides").mkdir()
    (folder / "paint").mkdir()
    settings = {"item": item, "like": like, "credit": ""}
    (folder / "fit.json").write_text(json.dumps(settings, indent=2) + "\n")
    render("guide", folder, parts=FITS[like][1], inputs=str(folder / "guides"))


def read_source(folder):
    require(not any(p.is_symlink() for p in folder.rglob("*")), "Source files must be local to the drawing folder")
    spec = json.loads((folder / "fit.json").read_text())
    require(set(spec) == {"item", "like", "credit"}, "fit.json needs item, like and credit")
    require(isinstance(spec["credit"], str) and spec["credit"].strip(), "Record the artwork source in credit")
    item, like = spec["item"], spec["like"]
    draft, _ = plan(item, like)
    parts = {f"{key}.png" for key in FITS[like][1]}
    require(parts == {p.name for p in (folder / "paint").glob("*.png")}, f"Expected only {sorted(parts)} in paint/")
    return item, like, draft, jobs(draft, item, like, folder)


def paint(folder, out, item, like, batch):
    render("build", out, jobs=batch, parts=FITS[like][1], inputs=str(folder / "paint"))
    check_strips(batch, out, item, like)


def looks(draft, item, name, out):
    """Use the same item visibility and level selection as the app's art checker."""
    layers = draft["pictures"][name]
    result = []
    kit = {"legs": "leather_leggings", "feet": "wooden_heeled_boots", "body": "leather_jerkin",
           SLOTS[item]: item}
    # Include every painted size. With the hood off the collar remains visible.
    sizes = [1, 20, 40, 60, 80, 99] if name == "TrainRideTurn" else [1, 99]
    for level in sizes:
        selected = body.files(layers, dict.fromkeys(body.SKILLS, level), kit)
        sources = [out / name / file if (out / name / file).is_file() else ART / name / file for file in selected]
        require(any(out in path.parents for path in sources), f"{item} is invisible in {name}")
        result.append(dict(label={1: "Lean", 99: "Strong"}.get(level, f"Level {level}"), layers=list(map(str, sources))))
    return result


def describe_book(draft):
    # Preserve the book's one-line layers so review shows only the affected item lists.
    rows = []
    for name, layers in draft["pictures"].items():
        contents = ",\n".join("      " + json.dumps(layer) for layer in layers)
        rows.append(f'    "{name}": [\n{contents}\n    ]')
    header = "".join(f'  "{key}": {json.dumps(draft[key])},\n' for key in ("scales", "sharedFits") if key in draft)
    return "{\n" + header + '  "pictures": {\n' + ",\n".join(rows) + "\n  }\n}\n"


def inputs(folder, batch):
    yield folder / "fit.json"
    for source in [*(folder / "paint").glob("*.png"), *(Path(f) for j in batch for f in j["fixes"].values())]:
        yield source
        yield source.with_suffix(".prompt.txt")


def build(folder, out):
    item, like, draft, batch = read_source(folder)
    files = sorted(inputs(folder, batch))
    for file in files:
        if file.suffix == ".txt":
            require(file.is_file() and file.read_text().strip(), f"Missing art credit in {file}")
    out.mkdir()
    paint(folder, out, item, like, batch)
    (out / "book.json").write_text(describe_book(draft))
    pictures = []
    for name in dict.fromkeys(job["picture"] for job in batch):
        size = geometry(draft, name)
        size["name"] = size.pop("picture")
        pictures.append(dict(**size, looks=looks(draft, item, name, out)))
    with closing(sqlite3.connect(f"file:{body.CONTENT}?mode=ro", uri=True)) as content:
        title, = content.execute("SELECT name FROM item WHERE id = ?", (item,)).fetchone()
    render("review", out, pictures=pictures, item=item, title=title, like=like, slot=SLOTS[item])
    # Tie approval to the actual review, drawings, source attribution and current book.
    digest = hashlib.sha256()
    for directory, paths in ((folder, files), (out, sorted(p for p in out.rglob("*") if p.is_file()))):
        for file in paths:
            digest.update(str(file.relative_to(directory)).encode() + b"\0")
            digest.update(hashlib.sha256(file.read_bytes()).digest())
    return digest.hexdigest()


def write_new(target, data, created):
    for directory in reversed(target.parents):
        if not directory.exists():
            directory.mkdir()
            created.append(directory)
    with target.open("xb") as f:
        created.append(target)
        f.write(data)


def install(folder, approval, scratch):
    """Only new items can be installed. Render again and promote the book last."""
    _, _, _, batch = read_source(folder)
    # Freeze only the files that will be installed, so edits during review cannot
    # change the source between the approval check and the write.
    snapshot = scratch / "input"
    snapshot.mkdir()
    for file in inputs(folder, batch):
        target = snapshot / file.relative_to(folder)
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(file.read_bytes())
    folder = snapshot
    item, _, draft, batch = read_source(folder)
    previous = (ART / "book.json").read_bytes()
    require(not any(item in layer.get("items", []) for layers in book()["pictures"].values() for layer in layers),
            f"{item} already exists. Update its original artwork and review the changes separately.")
    require(not (SOURCE / "items" / item).exists(), f"Existing source for {item}")
    out = scratch / "candidate"
    require(build(folder, out) == approval, "Review has changed. Build and inspect a fresh preview.")
    created = []
    try:
        for relative in sorted(pngs(out)):
            write_new(ART / relative, (out / relative).read_bytes(), created)
        dest = SOURCE / "items" / item
        for source in inputs(folder, batch):
            write_new(dest / source.relative_to(folder), source.read_bytes(), created)
        issues = body.problems(draft, ART) + validate_art.check_concept_sidecars(body.ROOT)
        require(not issues, "\n".join(issues))
        candidate = ART / f".book-{os.getpid()}.tmp"
        write_new(candidate, (out / "book.json").read_bytes(), created)
        require(previous == (ART / "book.json").read_bytes(), "Book changed during installation")
        os.replace(candidate, ART / "book.json")
    except BaseException:
        for file in reversed(created):
            if file.is_dir():
                if not any(file.iterdir()):
                    file.rmdir()
            else:
                file.unlink(missing_ok=True)
        raise
    print(f"Installed {item} in this checkout. Review the Git changes before committing.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="action", required=True)
    commands.add_parser("coverage", help="write a CSV of wardrobe gaps to stdout")
    extract_parser = commands.add_parser("extract", help="prepare one layer frame for a redraw")
    extract_parser.add_argument("source", type=Path)
    extract_parser.add_argument("sheet", type=Path)
    extract_parser.add_argument("frame", type=int)
    for name in ("plan", "start"):
        sub = commands.add_parser(name)
        sub.add_argument("item")
        sub.add_argument("like", choices=sorted(FITS))
        if name == "start":
            sub.add_argument("source", type=Path)
    for name in ("build", "install", "verify"):
        sub = commands.add_parser(name)
        if name != "verify":
            sub.add_argument("source", type=Path)
        if name == "build":
            sub.add_argument("out", type=Path)
        else:
            sub.add_argument("--scratch", type=Path, required=True)
        if name == "install":
            sub.add_argument("--approved", required=True)
    args = parser.parse_args()
    if args.action == "coverage":
        coverage()
    elif args.action == "extract":
        extract(args.source.resolve(), args.sheet.resolve(), args.frame)
    elif args.action == "plan":
        describe(args.item, args.like)
    elif args.action == "start":
        start(args.item, args.like, args.source.resolve())
    elif args.action == "build":
        folder, out = args.source.resolve(), args.out.resolve()
        require(folder not in out.parents, "Keep the output outside the source folder")
        approval = build(folder, out)
        print(f"{out / 'review.html'}\nReview ID {approval}")
    else:
        with tempfile.TemporaryDirectory(dir=args.scratch.resolve()) as temp:
            if args.action == "verify":
                verify(Path(temp) / "render")
            else:
                install(args.source.resolve(), args.approved, Path(temp))


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, KeyError, TypeError) as error:
        sys.exit(f"wardrobe: {error}")
