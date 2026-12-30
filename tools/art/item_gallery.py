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
SHEETS = ("mail", "road", "abbey", "games", "foundry", "moor", "lost", "supper", "tavern", "dairy")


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
    for stem in (*SHEETS, *sorted(SINGLES)):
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
            bounds = inspect(ROOT / source, 3, 2)
        for key, box in zip(keys, bounds, strict=True):
            audit.require(key in ids and (key not in art or (stem == key and key in SINGLES)),
                          f"Check allocation of {key}")
            art.setdefault(key, []).insert(0, dict(src=str(source), box=box))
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
        if not any(key in layer.get("items", []) for layer in layers):
            continue
        kit = dict(body="leather_jerkin", legs="leather_leggings", feet="wooden_heeled_boots")
        if key.startswith("plate_"):
            kit = dict(body="plate_cuirass", legs="plate_greaves", feet="plate_sabatons")
        kit[row["slot"]] = key
        choices[key] = []
        for level in (1, 99):
            files = own_body.files(layers, dict.fromkeys(own_body.SKILLS, level), kit)
            audit.require(any(key in name for name in files), f"Missing {key} in preview")
            audit.require(all((own_body.ART / "TrainRideTurn" / file).is_file() for file in files),
                          f"Missing cycling source for {key}")
            choices[key].append(files)
    return choices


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
    art, hashes = drawings(ids)
    sketches = {p.stem: str(p.relative_to(ROOT)) for p in (ROOT / SKETCHES / "icons").glob("*.svg")}
    concepts = {r["id"]: r for r in json.loads((ROOT / SKETCHES / "items.json").read_text())}
    for row in rows:
        row["observation"] = observations[row["id"]]
        row["group"] = {"missing": "gap", "retired": "retired"}.get(
            row["origin"], "redraw" if row["id"] in art else "keep")
    with (ROOT / audit.EXPORTS).open() as f:
        for record in csv.DictReader(f):
            if record["status"] == "deferred":
                rows.append(dict(id=record["id"], name=record["name"], group="reserve",
                                 origin=record["approval"], master=record["source"], phone="", watch=""))
    remaining = set(sketches) - {row["id"] for row in rows}
    for key in sorted(remaining):
        rows.append(dict(id=key, name=concepts[key]["name"], group="sketch", origin="2026-09-23"))
    for row in rows:
        key = row["id"]
        row["art"] = art.get(key, [])
        row["sketch"] = sketches.get(key, "")
        row.setdefault("kind", concepts.get(key, {}).get("kind", "concept"))
    # The old SVGs rely on their gallery's shared gradients. Keep them in inert
    # image documents and resolve locally so the review works over file:// too.
    defs = (ROOT / SKETCHES / "kit.svg").read_text().split("<defs>", 1)[1].split("</defs>", 1)[0]
    icons = {key: (ROOT / path).read_text() for key, path in sorted(sketches.items())}
    data = dict(rows=rows, hashes=hashes, defs=defs, icons=icons, cycling=cycling(rows))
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
    print(f"{len(SHEETS)} six-item plates and {len(SINGLES)} individual studies checked")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, KeyError) as error:
        sys.exit(str(error))
