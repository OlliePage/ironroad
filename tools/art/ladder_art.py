"""Cut a picture of the ladder out of its cream background, and put it into the bag's picture sets.

    <python with numpy and Pillow> tools/art/ladder_art.py            every original that is here
    <python with numpy and Pillow> tools/art/ladder_art.py --look FOLDER    only cut, into FOLDER, to be judged

An original is the file that Image Playground's Share gave, kept as it came in
`design/concepts/items/2026-12-29-ladder-pictures/originals/<item id>.<png, heic or jpg>`, with its labelled working copy
beside it as `<item id>.label.png`. The shipped files get the label from there (tools/art/picture_label.py).

Image Playground draws a wide dark red edge round a piece; the bag's own pictures have a thin near-black one. So only the
inner RIM pixels of that edge are kept, and they take the bag's colour. Nothing inside the edge is touched.
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import sys

import numpy as np
from PIL import Image, ImageFilter

import picture_label
import visitor_art

ROOT = Path(__file__).resolve().parents[2]
HERE = ROOT / "design/concepts/items/2026-12-29-ladder-pictures"
ORIGINALS = HERE / "originals"
RIM = 3                     # pixels of edge kept, where the piece is 614 long: today's have 1 to 4
INK = np.array([22, 14, 9]) # the middle of today's edges
LONG = 614                  # the longer side of a piece in the 768 picture, as the bag's others
ALL = "every patch of cream"  # for a piece with nothing cream-coloured of its own
# A point near each hole that the background shows through, in a picture 980 across, and how uneven the cream may be.
PIECES = {
    "star_iron_barbell": ([(186, 892)], 30),
    "lodestone_barbell": ([(155, 893)], 30),
    "chalked_hatchet": ([], 30),
    "sandbag_cosh": ([(270, 845)], 75),
    "skipping_rope_lash": ([(490, 480)], 30),
    "hex_bar_halberd": ([(705, 245)], 30),
    "larch_caber": ([], 30),
    "wheelwrights_axle": (ALL, 50),
    "linen_vest": ([], 30),
    "hobnailed_boots": ([(700, 285)], 30),
    "linen_wrist_wraps": ([(382, 804)], 30),
    "bumper_plate_buckler": ([(581, 455)], 60),
    "iron_plate_targe": ([], 30),
    "basalt_tower_shield": ([], 30),
}


def grow(mask, by):
    """The mask, `by` pixels larger all round (smaller when `by` is below 0)."""
    picture = Image.fromarray(mask.astype(np.uint8) * 255)
    for turn in range(abs(by)):         # a cross and a square by turns come close to a circle
        if turn % 2:
            picture = picture.filter(ImageFilter.MaxFilter(3) if by > 0 else ImageFilter.MinFilter(3))
        else:
            near = np.asarray(picture) > 0
            wide = np.pad(near, 1, constant_values=False)
            parts = (wide[1:-1, 1:-1], wide[:-2, 1:-1], wide[2:, 1:-1], wide[1:-1, :-2], wide[1:-1, 2:])
            picture = Image.fromarray((np.logical_or if by > 0 else np.logical_and).reduce(parts).astype(np.uint8) * 255)
    return np.asarray(picture) > 0


def thin(piece):
    """Keep the inner part of the painted edge only, in the bag's near-black."""
    box = piece.getchannel("A").point(lambda a: 255 if a > 16 else 0).getbbox()
    piece = piece.crop(box)
    scale = max(piece.size) / LONG
    wide = Image.new("RGBA", (piece.width + 8, piece.height + 8), (0, 0, 0, 0))
    wide.paste(piece, (4, 4))
    colour, solid = np.asarray(wide)[..., :3].astype(float), np.asarray(wide)[..., 3] > 127
    first = solid & ~grow(solid, -round(3 * scale))
    red = np.median(colour[first], axis=0)
    edge, front, depth, sizes_of_steps = np.zeros_like(solid), ~solid, 0, []
    like = solid & (np.abs(colour - red).max(axis=2) < 26)
    while depth < round(13 * scale):    # walk in from outside, over the edge's own colour and no further
        step = grow(front, 1) & like & ~edge
        sizes_of_steps.append(int(step.sum()))
        if sizes_of_steps[-1] < sizes_of_steps[0] * .45:        # most of the edge is behind us: the rest is the piece
            break
        edge |= step
        front = edge | ~solid
        depth += 1
    inside = grow(grow(solid & ~edge, -1), 1)                   # without the specks left in the edge
    kept = grow(inside, max(1, round(RIM * scale))) & solid
    soft = Image.fromarray(kept.astype(np.uint8) * 255).filter(ImageFilter.GaussianBlur(.7 * scale))
    alpha = np.clip((np.asarray(soft).astype(float) / 255 - .25) * 2, 0, 1)
    share = np.asarray(Image.fromarray((~inside).astype(np.uint8) * 255).filter(ImageFilter.GaussianBlur(.6 * scale))).astype(float) / 255
    share = np.where(inside, 0, share)[..., None]
    shade = np.clip(colour.mean(axis=2, keepdims=True) / max(1, red.mean()), .6, 1.5)
    colour = colour * (1 - share) + np.clip(INK * shade, 0, 255) * share
    return Image.fromarray(np.dstack([colour, alpha * 255]).round().astype(np.uint8), "RGBA")


def cut(picture, holes, uneven):
    """The piece alone, from a square picture on cream."""
    picture = picture.convert("RGB").resize((980, 980), Image.Resampling.LANCZOS)
    visitor_art.NEAR = uneven
    px, points = picture.load(), []
    if holes is ALL:
        seen = np.asarray(picture).astype(int)
        cream = grow(np.abs(seen - seen[6, 6]).max(axis=2) < uneven * .7, -1)
        holes, points = [], [(int(x), int(y)) for y, x in np.argwhere(cream)[::3]]
    for x, y in holes:
        near = [(a, b) for a in range(x - 40, x + 41) for b in range(y - 40, y + 41) if visitor_art.far(px[a, b], px[6, 6]) < uneven * .7]
        if not near:
            raise SystemExit(f"No background near the hole at {(x, y)}")
        points.append(min(near, key=lambda p: abs(p[0] - x) + abs(p[1] - y)))
    return thin(visitor_art.cut_out(picture, points))


def sizes(piece):
    piece = piece.crop(piece.getchannel("A").point(lambda a: 255 if a > 16 else 0).getbbox())
    for scale in (1, 2, 3):
        side = 256 * scale
        size = [round(length * side * visitor_art.FILL / max(piece.size)) for length in piece.size]
        canvas = Image.new("RGBA", (side, side), (0, 0, 0, 0))
        canvas.paste(piece.convert("RGBa").resize(size, Image.Resampling.LANCZOS).convert("RGBA"), ((side - size[0]) // 2, (side - size[1]) // 2))
        yield scale, canvas


def export(item):
    """Into the app, with the label of the working copy. It stops when there is none."""
    source = ORIGINALS / f"{item}.label.png"
    folder = ROOT / f"Apps/Shared/SkillAssets.xcassets/Items/Item_{item}.imageset"
    made, images = [], []
    for scale, canvas in sizes(cut(Image.open(source), *PIECES[item])):
        file = f"Item_{item}{'' if scale == 1 else f'@{scale}x'}.png"
        made.append(visitor_art.save(canvas, folder / file, source))
        images.append({"filename": file, "idiom": "universal", "scale": f"{scale}x"})
    visitor_art.contents(folder, images)
    return {"asset": f"Item_{item}", "source": source.name, "files": made}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--look", nargs=2, metavar=("FROM", "TO"), help="cut the pictures in FROM into TO and nowhere else")
    parser.add_argument("--only", nargs="*", default=[], metavar="ITEM", help="with --look: these pieces alone")
    options = parser.parse_args()
    if options.look:
        start, end = map(Path, options.look)
        for item, how in PIECES.items():
            found = next(iter(start.glob(f"{item}.*")), None)
            if found and (not options.only or item in options.only):
                *_, (_, largest) = sizes(cut(Image.open(found), *how))
                largest.save(end / f"{item}.png")
        return 0
    here = [item for item in PIECES if (ORIGINALS / f"{item}.label.png").exists()]
    if not here:
        print("No original has been saved yet. See GALLERY.md.")
        return 1
    record = {"tool": "tools/art/ladder_art.py", "exports": [export(item) for item in here]}
    (HERE / "exports.json").write_text(json.dumps(record, indent=2) + "\n", encoding="utf-8")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except picture_label.LabelError as error:
        sys.exit(f"PROBLEM: {error}")
