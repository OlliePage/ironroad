"""Read the catalogue and fitted strip manifest. No image dependencies in the pre-build gate."""
from contextlib import closing
import json
import re
import sqlite3

# Mirrors BodyArtBook.fit(for:). The published book contains only distinct drawings.
SHARED_FITS = {"silver_stag_cuirass": "plate_cuirass", "golden_stag_cuirass": "blackiron_cuirass"}

# Hands are on handlebars and oars, and a ring or an arrow is smaller than a pixel.
SLOTS = ("head", "cape", "neck", "body", "legs", "hands", "feet")


def app_table(swift) -> tuple[dict[str, int], int]:
    """The pictures, how many drawings each has, and the margin, as the app has them."""
    text = swift.read_text()
    table = text[text.index("public static let drawings"):text.index("public static let margin")]
    return ({name: int(count) for name, count in re.findall(r'"(\w+)": (\d+)', table)},
            int(re.search(r"margin = (\d+)", text)[1]))


def promised(layers: list[dict]) -> list[str]:
    return ["-".join([layer["name"], *([item] if item else []), *([f"{step:02}"] if step else [])]) + ".png"
            for layer in layers for item in (layer.get("items", []) if layer.get("slot") else [None])
            for step in (layer.get("stages", []) if layer.get("skills") else [None])]


def wearable(content_path) -> dict[str, list[str]]:
    with closing(sqlite3.connect(content_path.resolve().as_uri() + "?mode=ro", uri=True)) as content:
        rows = content.execute("SELECT slot, id FROM item WHERE slot IS NOT NULL ORDER BY position").fetchall()
    return {slot: [item for place, item in rows if place == slot] for slot in SLOTS}


def coverage_cell(name, layers, item, slot, available, fit=None):
    possible = [layer for layer in layers if layer.get("slot") == slot]
    if not possible:
        return "needs pose support"
    required = {
        "head": {"headgear"}, "body": {"chestpiece"}, "neck": {"pendant"},
        "hands": {"gloves", "far-gloves"}, "feet": {"near-shoe", "far-shoe"},
        "cape": {"sash" if item == "ironbelly_sash" else "mantle"},
        "legs": {"belt", "near-breeches", "far-breeches"},
    }[slot]
    if slot == "legs":
        if name != "TrainRideTurn":
            required.update(("near-bootleg", "far-bootleg"))
        elif fit == "plate_greaves" or any(layer["name"].endswith("-shin") and item in layer["items"]
                                           for layer in possible):
            required.update(("near-shin", "far-shin"))
    selected = [dict(layer, items=[item]) for layer in possible if item in layer["items"]]
    if not required.issubset(layer["name"] for layer in selected):
        return "needs art"
    if any(layer.get("skills") and not layer.get("stages") for layer in selected):
        return "needs art"
    return "drawn" if set(promised(selected)) <= available else "needs art"


def coverage_rows(root):
    art = root / "design/assets/own-body"
    drawings, _ = app_table(root / "game/sources/IronroadCore/Train/OwnBody.swift")
    gear = wearable(root / "game/content/ironroad-content.sqlite")
    fits = {p.parent.name: json.loads(p.read_text())["like"]
            for p in (root / "design/concepts/train/wardrobe/items").glob("*/fit.json")}
    book = json.loads((art / "book.json").read_text())
    pictures = book["pictures"]
    for name in drawings:
        pictures.setdefault(name, [])
    available = {name: {p.name for p in (art / name).glob("*.png")} for name in pictures}
    yield ["item", "slot", *pictures]
    for slot, items in sorted(gear.items()):
        for item in sorted(items):
            drawing = SHARED_FITS.get(item, item)
            yield [item, slot, *(coverage_cell(name, layers, drawing, slot, available[name], fits.get(drawing, drawing))
                                 for name, layers in pictures.items())]
