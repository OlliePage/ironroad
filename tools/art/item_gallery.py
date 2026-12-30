"""Index the proposed art alongside the catalogue. Read pixels only to find framing bounds.
All viewing, including the early Armoury drawings, works locally without a web server.
"""
import argparse
import csv
from hashlib import sha256
import json
from pathlib import Path
import re
import sys

from PIL import Image

import item_audit as audit
import own_body

ROOT = audit.ROOT
GALLERY = ROOT / "docs/art/item-gallery-data.js"
PACK = Path("design/items/candidates/field-guide-v1")
SKETCHES = Path("design/concepts/items/2026-09-23-armoury")
SINGLES = {"lotus_band", "stew", "bread", "pie"}
# Drawings are authored at this scale. The gallery frames each cell on its own.
SHEETS = ("mail", "road", "abbey", "games", "foundry", "moor", "lost", "supper", "tavern", "dairy",
          "bell", "relic", "bast", "roots", "market", "chalk")
SQUARE = "heirloom"


def inspect(file, columns, rows):
    """Record the visible rectangle plus the native size. Never resample the masters."""
    with Image.open(file) as image:
        w, h = image.size
        audit.require(image.mode == "RGBA" and w * rows == h * columns, f"Wrong canvas {file}")
        alpha = image.getchannel("A")
        audit.require(alpha.getextrema()[0] == 0, f"No transparency in {file}")
        solid = alpha.point(lambda a: 255 if a >= 64 else 0)
        cells = []
        for j in range(rows):
            for i in range(columns):
                x, y = w * i // columns, h * j // rows
                right, bottom = w * (i+1) // columns, h * (j+1) // rows
                box = solid.crop((x, y, right, bottom)).getbbox()
                audit.require(box, f"Blank drawing in {file} at {i},{j}")
                l, t, r, b = box
                audit.require(l and t and r < right-x and b < bottom-y, f"Check gutters in {file} at {i},{j}")
                cells.append([w, h, x+l, y+t, r-l, b-t])
        return cells


def drawings(ids):
    art, hashes = {}, {}
    for stem in (*SHEETS, SQUARE, *sorted(SINGLES)):
        source = PACK / (stem + ".png")
        prompt = source.with_suffix(".prompt.txt")
        notes = (ROOT / prompt).read_text()
        refs = re.findall(r"^reference \d+: (.+)$", notes, re.M)
        audit.require(refs and all((ROOT / f).is_file() for f in refs), f"Check references for {source}")
        audit.require("status: proposed" in notes and "prompt: " in notes, f"Check provenance for {source}")
        for path in (source, prompt):
            hashes[str(path)] = sha256((ROOT / path).read_bytes()).hexdigest()
        if stem in SINGLES:
            keys, bounds = [stem], inspect(ROOT / source, 1, 1)
        else:
            keys = next(s for s in notes.splitlines() if s.startswith("cells: ")).split()[1:]
            bounds = inspect(ROOT / source, 2 if stem == SQUARE else 3, 2)
        for key, box in zip(keys, bounds, strict=True):
            alternative = (stem, key) == (SQUARE, "chalk_block")
            audit.require(key in ids and (key not in art or (stem == key and key in SINGLES) or alternative),
                          f"Check allocation of {key}")
            art.setdefault(key, []).insert(int(alternative), dict(src=str(source), box=box))
    return art, hashes


def cycling(rows):
    """Assemble from the same layer selection as the wardrobe checker."""
    book = json.loads((own_body.ART / "book.json").read_text())
    layers = book["pictures"]["TrainRideTurn"]
    choices = {}
    for row in rows:
        if int(row.get("poses", 0)) == 0:
            continue
        key = row["id"]
        drawing = book.get("sharedFits", {}).get(key, key)
        if not any(drawing in layer.get("items", []) for layer in layers):
            continue
        kit = dict(body="leather_jerkin", legs="leather_leggings", feet="wooden_heeled_boots")
        if key.startswith("plate_"):
            kit = dict(body="plate_cuirass", legs="plate_greaves", feet="plate_sabatons")
        kit[row["slot"]] = key
        choices[key] = []
        for level in (1, 99):
            files = own_body.files(layers, dict.fromkeys(own_body.SKILLS, level), kit, book.get("sharedFits"))
            audit.require(any(drawing in name for name in files), f"Missing {key} in preview")
            audit.require(all((own_body.ART / "TrainRideTurn" / file).is_file() for file in files),
                          f"Missing cycling source for {key}")
            choices[key].append(files)
    return choices


def resting():
    """Keep the review's seated and stretching layers in the same order as the app."""
    pictures = json.loads((own_body.ART / "book.json").read_text())["pictures"]
    outfits = {
        "Plain": {},
        "Leather": dict(head="leather_hood", body="leather_jerkin", legs="leather_leggings", feet="wooden_heeled_boots"),
        "Plate": dict(head="plate_helm", body="plate_cuirass", legs="plate_greaves", feet="plate_sabatons"),
    }
    poses = {}
    for shape in ("Tall", "Wide"):
        for stance in ("Sitting", "Standing"):
            name = "RestRoad" + shape + stance
            poses[name] = {}
            for outfit, worn in outfits.items():
                frames = [own_body.files(pictures[name], dict.fromkeys(own_body.SKILLS, level), worn)
                          for level in (1, 99)]
                for frame in frames:
                    audit.require(frame and all((own_body.ART / name / file).is_file() for file in frame),
                                  f"Incomplete rest layers for {name}, {outfit}")
                poses[name][outfit] = frames
    return poses


def generate():
    with (ROOT / audit.ITEMS).open() as f:
        rows = list(csv.DictReader(f))
    ids = {row["id"] for row in rows}
    observations = {}
    with (ROOT / "docs/art/item-notes.csv").open() as f:
        for entry in csv.DictReader(f):
            for key in entry["items"].split():
                audit.require(key not in observations and entry["observation"].strip(), f"Check note for {key}")
                observations[key] = entry["observation"]
    audit.reconcile("Update the visual notes", set(observations), ids)
    sketches = {p.stem: str(p.relative_to(ROOT)) for p in (ROOT / SKETCHES / "icons").glob("*.svg")}
    concepts = {r["id"]: r for r in json.loads((ROOT / SKETCHES / "items.json").read_text())}
    for row in rows:
        row["observation"] = observations[row["id"]]
    with (ROOT / audit.EXPORTS).open() as f:
        for record in csv.DictReader(f):
            if record["status"] == "deferred":
                rows.append(dict(id=record["id"], name=record["name"], group="reserve",
                                 origin=record["approval"], master=record["source"], phone="", watch=""))
    remaining = set(sketches) - {row["id"] for row in rows}
    for key in sorted(remaining):
        rows.append(dict(id=key, name=concepts[key]["name"], group="concept", origin="Armoury"))
    all_ids = {r["id"] for r in rows}
    audit.require(len(rows) == len(all_ids), "Duplicate item in gallery")
    art, hashes = drawings(all_ids)
    for row in rows:
        key = row["id"]
        row["art"] = art.get(key, [])
        if key in ids:
            row["group"] = {"field-guide-v1": "new", "retired": "retired"}.get(
                row["origin"], "redraw" if row["art"] else "keep")
            if row["group"] != "retired":
                audit.require(row["phone"] and row["watch"], f"Missing app picture for {key}")
        if row["group"] != "keep":
            audit.require(row["art"], f"Missing field guide illustration for {key}")
        row["sketch"] = sketches.get(key, "")
        row.setdefault("kind", concepts.get(key, {}).get("kind", "concept"))
    book = json.loads((own_body.ART / "book.json").read_text())
    data = dict(rows=rows, hashes=hashes, cycling=cycling(rows), rest=resting(),
                pictures=book["pictures"], sharedFits=book.get("sharedFits", {}), frames=own_body.DRAWINGS)
    return "// Generated by tools/art/item_gallery.py from the item audit and prompt files.\n" + \
        "const catalogue = " + json.dumps(data, ensure_ascii=False, indent=2) + ";\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--check", action="store_true")
    mode.add_argument("--write", action="store_true")
    args = parser.parse_args()
    text = generate()
    if args.write:
        GALLERY.write_text(text)
    else:
        audit.require(GALLERY.read_text() == text, "Gallery has changed. Review before running --write.")
    print(f"{len(SHEETS) + 1} plates and {len(SINGLES)} individual studies checked")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, KeyError) as error:
        sys.exit(str(error))
