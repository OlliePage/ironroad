"""The player's own body on the training screens: what to draw over, whether a delivery fits, and how it looks.

    python3 tools/art/own_body.py templates <folder>   today's figure in frames of the right size, to draw over
    python3 tools/art/own_body.py check                does everything in design/assets/own-body fit?
    python3 tools/art/own_body.py preview <file.png>   assembled at native resolution or at least 4× the template

`docs/art/own-body-brief.md` says what is wanted. Needs Pillow. `BodyArtBook` in
`game/sources/IronroadCore/Train/OwnBody.swift` is the app's reading of the same book.
"""
import json
import re
import sqlite3
import sys
from contextlib import closing
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
ART = ROOT / "design/assets/own-body"
SWIFT = ROOT / "game/sources/IronroadCore/Train/OwnBody.swift"
CONTENT = ROOT / "game/content/ironroad-content.sqlite"
STAGES = 20
SKILLS = ("chest", "back", "shoulders", "biceps", "triceps", "forearms", "core", "quads", "hamstrings", "glutes", "calves")
# Hands are on handlebars and oars, and a ring or an arrow is smaller than a pixel.
SLOTS = ("head", "cape", "neck", "body", "legs", "hands", "feet")
# Shown one after another on one screen, so one without the rest would turn back into the stand-in half way.
TOGETHER = (("TrainRunStride", "TrainWalkStride", "TrainRunPaused", "TrainGhostCheer", "TrainGhostBeaten"),
            ("RestRoadTallSitting", "RestRoadTallStanding"), ("RestRoadWideSitting", "RestRoadWideStanding"))


def app_table() -> tuple[dict[str, int], int]:
    """The pictures, how many drawings each has, and the margin, as the app has them."""
    text = SWIFT.read_text()
    table = text[text.index("public static let drawings"):text.index("public static let margin")]
    return ({name: int(count) for name, count in re.findall(r'"(\w+)": (\d+)', table)},
            int(re.search(r"margin = (\d+)", text)[1]))


DRAWINGS, MARGIN = app_table()


def stand_in(name: str) -> Image.Image:
    """Today's figure by daylight, in frames as large as a body's."""
    sheet = Image.open(next((ROOT / "app/sources").glob(f"**/{name}.imageset/{name}.png"))).convert("RGBA")
    if name.startswith("RestRoad"):
        sheet = sheet.crop((0, sheet.height * 8 // 9, sheet.width, sheet.height))
    count = DRAWINGS[name]
    width = sheet.width // count
    out = Image.new("RGBA", ((width + 2 * MARGIN) * count, sheet.height + MARGIN))
    for index in range(count):
        out.paste(sheet.crop((index * width, 0, (index + 1) * width, sheet.height)), (index * (width + 2 * MARGIN) + MARGIN, MARGIN))
    return out


def stage(level: int) -> int:
    return min(STAGES, max(1, 1 + (level - 1) * STAGES // 99))


def files(layers: list[dict], levels: dict[str, int], worn: dict[str, str]) -> list[str]:
    """`BodyArtBook.files`: the pictures that make up one body, the furthest back first."""
    def item(layer):
        return worn.get(layer.get("slot")) if worn.get(layer.get("slot")) in layer.get("items", []) else None

    drawn = {layer["slot"] for layer in layers if item(layer)}
    out = []
    for layer in layers:
        if drawn & set(layer.get("hiddenBy", [])) or (layer.get("slot") and not item(layer)):
            continue
        parts = [layer["name"]] + ([item(layer)] if layer.get("slot") else [])
        if layer.get("skills"):
            middle = sum(stage(levels.get(skill, 1)) for skill in layer["skills"]) / len(layer["skills"])
            parts.append(f"{min(sorted(layer['stages']), key=lambda drawn: abs(drawn - middle)):02}")
        out.append("-".join(parts) + ".png")
    return out


def promised(layers: list[dict]) -> list[str]:
    return ["-".join([layer["name"], *([item] if item else []), *([f"{step:02}"] if step else [])]) + ".png"
            for layer in layers for item in (layer.get("items", []) if layer.get("slot") else [None])
            for step in (layer.get("stages", []) if layer.get("skills") else [None])]


def pixel_scale(book: dict, name: str) -> int:
    scale = book.get("scales", {}).get(name, 1)
    if type(scale) is not int or not 1 <= scale <= 6:
        raise ValueError(f"{name}: scale must be an integer from 1 to 6")
    return scale


def assembled(name: str, layers: list[dict], levels: dict[str, int], worn: dict[str, str], art: Path = ART, scale: int = 1) -> Image.Image:
    width, height = stand_in(name).size
    out = Image.new("RGBA", (width * scale, height * scale))
    for file in files(layers, levels, worn):
        out.alpha_composite(Image.open(art / name / file).convert("RGBA"))
    return out


def soles(sheet: Image.Image, count: int) -> list[int]:
    """The lowest row of each drawing that has something solid in it, or -1."""
    width = sheet.width // count
    solid = sheet.getchannel("A").point(lambda alpha: 255 if alpha > 128 else 0)
    boxes = [solid.crop((index * width, 0, (index + 1) * width, sheet.height)).getbbox() for index in range(count)]
    return [box[3] - 1 if box else -1 for box in boxes]


def wearable() -> dict[str, list[str]]:
    with closing(sqlite3.connect(f"file:{CONTENT}?mode=ro", uri=True)) as content:
        rows = content.execute("SELECT slot, id FROM item WHERE slot IS NOT NULL ORDER BY position").fetchall()
    return {slot: [item for place, item in rows if place == slot] for slot in SLOTS}


def problems(book: dict, art: Path = ART) -> list[str]:
    pictures, gear, out = book["pictures"], wearable(), []
    for name, layers in pictures.items():
        if name not in DRAWINGS:
            out.append(f"{name}: the app has no such picture")
            continue
        before = len(out)
        for layer in layers:
            where, stages = f"{name}, layer {layer.get('name')}", layer.get("stages", [])
            out += [f"{where}: no field is called {key}" for key in layer.keys() - {"name", "skills", "stages", "slot", "items", "hiddenBy"}]
            out += [f"{where}: {skill} is not a lifting skill" for skill in layer.get("skills", []) if skill not in SKILLS]
            if layer.get("skills") and (not {1, STAGES} <= set(stages) or not set(stages) <= set(range(1, STAGES + 1))):
                out.append(f"{where}: stages run from 1 to {STAGES}, and both of those have to be drawn")
            if layer.get("slot") and layer["slot"] not in SLOTS:
                out.append(f"{where}: nothing worn as {layer['slot']} is drawn")
            elif layer.get("slot"):
                out += [f"{where}: {item} is not worn there" for item in layer.get("items", []) if item not in gear[layer["slot"]]]
        try:
            scale = pixel_scale(book, name)
        except ValueError as error:
            out.append(str(error))
            continue
        size = tuple(length * scale for length in stand_in(name).size)
        wanted = set(promised(layers))
        there = {path.name for path in (art / name).glob("*.png")}
        out += [f"{name}/{file} is missing" for file in sorted(wanted - there)]
        out += [f"{name}/{file} is not in the book" for file in sorted(there - wanted)]
        for file in sorted(wanted & there):
            with Image.open(art / name / file) as image:
                found = image.size
            if found != size:
                out.append(f"{name}/{file} is {found[0]} by {found[1]}, and has to be {size[0]} by {size[1]}")
        if len(out) > before:
            continue
        # Weedy, and as large as they come: on their feet both times, and inside the frame.
        for level in (1, 99):
            body, count = assembled(name, layers, dict.fromkeys(SKILLS, level), {}, art, scale), DRAWINGS[name]
            for index, (own, today) in enumerate(zip(soles(body, count), soles(stand_in(name), count)), 1):
                if own < 0:
                    out.append(f"{name}, drawing {index} at level {level} is empty")
                elif abs(own // scale - today) > 2:
                    out.append(f"{name}, drawing {index} at level {level}: the feet are on row {own // scale}, and today's figure stands on {today}")
            width, alpha = body.width // count, body.getchannel("A")
            for index in range(count):
                left, right = index * width, (index + 1) * width
                if any(alpha.crop(edge).getbbox() for edge in ((left, 0, left + 1, body.height), (right - 1, 0, right, body.height), (left, 0, right, 1))):
                    out.append(f"{name}, drawing {index + 1} at level {level} touches the edge of its frame, so part of it is probably cut off")
    for group in TOGETHER:
        there = [name for name in group if name in pictures]
        if there and len(there) < len(group):
            out.append(f"{', '.join(there)} cannot go in without {', '.join(name for name in group if name not in there)}")
    return out


def undrawn(book: dict) -> list[str]:
    """What the app goes on showing without, which is no fault."""
    out = [f"{name}: today's figure" for name in DRAWINGS if name not in book["pictures"]]
    for name, layers in book["pictures"].items():
        drawn = {item for layer in layers if layer.get("slot") for item in layer.get("items", [])}
        missing = [item for items in wearable().values() for item in items if item not in drawn]
        if missing:
            out.append(f"{name}: worn but not seen: {', '.join(missing)}")
    return out


def preview(book: dict, out: Path, art: Path = ART) -> None:
    """Every picture at six levels, then with the largest set of gear that has been drawn."""
    rows = []
    for name, layers in book["pictures"].items():
        dressed = {layer["slot"]: layer["items"][-1] for layer in layers if layer.get("slot") and layer.get("items")}
        looks = [(level, {}) for level in (1, 20, 40, 60, 80, 99)] + [(level, dressed) for level in (1, 99) if dressed]
        scale = pixel_scale(book, name)
        for level, worn in looks:
            row = assembled(name, layers, dict.fromkeys(SKILLS, level), worn, art, scale)
            if scale < 4:
                row = row.resize((row.width * 4 // scale, row.height * 4 // scale), Image.Resampling.NEAREST)
            rows.append(row)
    if not rows:
        sys.exit("Nothing has been drawn yet.")
    sheet = Image.new("RGBA", (max(row.width for row in rows), sum(row.height for row in rows)), (43, 43, 69, 255))
    top = 0
    for row in rows:
        sheet.alpha_composite(row, (0, top))
        top += row.height
    sheet.save(out)


def main(words: list[str]) -> None:
    book = json.loads((ART / "book.json").read_text())
    if words[:1] == ["templates"] and len(words) == 2:
        folder = Path(words[1])
        folder.mkdir(parents=True, exist_ok=True)
        for name in DRAWINGS:
            stand_in(name).save(folder / f"{name}.png")
        print(f"{len(DRAWINGS)} pictures are in {folder}")
    elif words == ["check"]:
        print("\n".join(["Not drawn yet:", *(f"  {line}" for line in undrawn(book))]))
        wrong = problems(book)
        if wrong:
            sys.exit("\n".join(["Does not fit:", *(f"  {line}" for line in wrong)]))
        print("Everything that has been drawn fits.")
    elif words[:1] == ["preview"] and len(words) == 2:
        preview(book, Path(words[1]))
        print(f"Look at {words[1]}")
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main(sys.argv[1:])
