#!/usr/bin/env python3
"""Draw the gold border the skill grid wears once a whole diary is done.

A twist of gold with a riveted plate at each corner, one painted square to a point, in the gold of a
finished diary's crest (`DiaryCrest` in the app). The app keeps the corners and repeats the sides.

    python3 tools/design/draw_skill_grid_border.py            write the image set
    python3 tools/design/draw_skill_grid_border.py --check    prove the committed files are what this draws

Needs Pillow.
"""
import io
import json
import sys
from pathlib import Path

from PIL import Image

FOLDER = Path(__file__).resolve().parents[2] / "Apps/Shared/SkillAssets.xcassets/SkillGridBorder.imageset"
CORNER, BAND, TWIST, TURNS = 10, 6, 6, 3    # squares; `SkillGridBorder` in the app keeps CORNER
SIDE = 2 * CORNER + TWIST * TURNS
INK, SHADE, BODY, LIGHT, GLINT = "171109", "6e4d10", "b8861c", "f2cc3c", "fff0b0"
# Down the slope of one strand, from its lit edge to the groove before the next.
STRAND = [GLINT, LIGHT, "d8a92a", BODY, "8f6714", SHADE]
PLATE = [".kkkkkkkk.", "kggggggglk", "kglllllbsk", "kglbkkbbsk", "kglkglkbsk", "kglkbskbsk", "kglbkkbbsk", "kglbbbbbsk",
         "klssssssdk", ".kkkkkkkk."]
PAINT = {"k": INK, "g": GLINT, "l": LIGHT, "b": BODY, "s": "8f6714", "d": SHADE}


def border():
    picture = Image.new("RGBA", (SIDE, SIDE), (0, 0, 0, 0))

    def put(x, y, colour):
        picture.putpixel((x, y), tuple(int(colour[i:i + 2], 16) for i in (0, 2, 4)) + (255,))

    inset = (CORNER - BAND) // 2
    for along in range(CORNER, SIDE - CORNER):
        for across in range(BAND):
            edge = across in (0, BAND - 1)
            colour = INK if edge else STRAND[(along + across) % TWIST]
            for far in (False, True):
                at = SIDE - 1 - inset - across if far else inset + across
                put(along, at, colour)
                put(at, along, colour)
    for y, row in enumerate(PLATE):
        for x, name in enumerate(row):
            if name != ".":
                for left, top in ((0, 0), (SIDE - CORNER, 0), (0, SIDE - CORNER), (SIDE - CORNER, SIDE - CORNER)):
                    put(left + x, top + y, PAINT[name])
    return picture


def files():
    names = {scale: f"SkillGridBorder{'' if scale == 1 else f'@{scale}x'}.png" for scale in (1, 2, 3)}
    for scale, name in names.items():
        data = io.BytesIO()
        border().resize((SIDE * scale, SIDE * scale), Image.NEAREST).save(data, "PNG")
        yield name, data.getvalue()
    images = [{"filename": name, "idiom": "universal", "scale": f"{scale}x"} for scale, name in names.items()]
    yield "Contents.json", (json.dumps({"images": images, "info": {"author": "xcode", "version": 1}}, indent=2,
                                       separators=(",", " : ")) + "\n").encode()


def pixels(data):
    return Image.open(io.BytesIO(data)).convert("RGBA").tobytes()


if __name__ == "__main__":
    if "--check" in sys.argv:
        stale = [name for name, data in files() if not (FOLDER / name).exists() or (
            (FOLDER / name).read_bytes() != data if name.endswith(".json")
            else pixels((FOLDER / name).read_bytes()) != pixels(data))]
        sys.exit("Not what this script draws: " + ", ".join(stale) if stale else "The border matches.")
    FOLDER.mkdir(parents=True, exist_ok=True)
    for name, data in files():
        (FOLDER / name).write_bytes(data)
