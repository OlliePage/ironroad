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
# A point near each hole that the background shows through, in middle() at 980 across, and how uneven the cream may be.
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
    "hobnailed_boots": ([], 30),
    "linen_wrist_wraps": ([(382, 804)], 30),
    "bumper_plate_buckler": ([(581, 455)], 60),
    "iron_plate_targe": ([], 30),
    "basalt_tower_shield": ([], 30),
    "heather_kilt": ([], 45),
    "mug_of_raw_eggs": ([(780, 385)], 30),
    "bowl_of_porridge": ([], 30),
    "kipper": ([], 30),
    "roast_hen_and_barley": ([], 30),
    "fell_haggis": ([], 30),
    "oxblood_draught": ([], 30),
    "bent_collar_clip": ([(348, 288)], 30),
    "frayed_skipping_rope": (ALL, 95),
    "cracked_iron_plate": (ALL, 40),
    "sweat_stained_towel": ([], 30),
    "odd_glove": (ALL, 45),
    "empty_shaker_flask": ([], 30),
    "bog_iron_lump": ([], 30),
    "wolf_chewed_boot": ([], 45),
    "drowned_hymnal": ([], 30),
    "gilded_laurel": ([], 30),
    "belted_plaid": (ALL, 30),
    "moor_cudgel": ([], 30),
    "rusted_dirk": ([], 30),
    "pitch_torch": ([], 30),
    "iron_maul": ([], 30),
    "ash_spear": ([], 45),
    "quarry_blade": ([], 45),
    "ember_brand": ([], 30),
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


def patches_of(mask):
    """Number the patches of the mask that hang together: 0 is no patch. Row by row, one stretch at a time."""
    rows = np.diff(np.pad(mask, ((0, 0), (1, 1))).astype(np.int8), axis=1)
    (row, start), end = np.nonzero(rows == 1), np.nonzero(rows == -1)[1]
    first = np.searchsorted(row, np.arange(len(mask) + 1))
    parent = list(range(len(row)))

    def top(n):
        while parent[n] != n:
            parent[n] = parent[parent[n]]
            n = parent[n]
        return n

    for y in range(1, len(mask)):
        above, here = first[y - 1], first[y]
        while above < first[y] and here < first[y + 1]:
            if start[above] < end[here] and start[here] < end[above]:
                parent[top(above)] = top(here)
            if end[above] < end[here]:
                above += 1
            else:
                here += 1
    numbers = np.zeros(mask.shape, int)
    for n in range(len(row)):
        numbers[row[n], start[n]:end[n]] = top(n) + 1
    return numbers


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
    while depth < round(24 * scale):    # walk in from outside, over the edge's own colour and no further
        step = grow(front, 1) & like & ~edge
        sizes_of_steps.append(int(step.sum()))
        if sizes_of_steps[-1] < sizes_of_steps[0] * .45:        # most of the edge is behind us: the rest is the piece
            break
        edge |= step
        front = edge | ~solid
        depth += 1
    inside = grow(grow(solid & ~edge, -1), 1)                   # without the specks left in the edge
    inside = np.asarray(Image.fromarray(inside.astype(np.uint8) * 255).filter(ImageFilter.MedianFilter(5))) > 0    # and its nicks
    kept = grow(inside, max(1, round(RIM * scale))) & solid
    parts = patches_of(kept)
    big = np.bincount(parts.ravel())
    big[0] = 0
    kept &= (big * 500 >= big.max())[parts]                     # a loose scrap of thread is not worth its place
    soft = Image.fromarray(kept.astype(np.uint8) * 255).filter(ImageFilter.GaussianBlur(.7 * scale))
    alpha = np.clip((np.asarray(soft).astype(float) / 255 - .25) * 2, 0, 1)
    share = np.asarray(Image.fromarray((~inside).astype(np.uint8) * 255).filter(ImageFilter.GaussianBlur(.6 * scale))).astype(float) / 255
    share = np.where(inside, 0, share)[..., None]
    shade = np.clip(colour.mean(axis=2, keepdims=True) / max(1, red.mean()), .6, 1.5)
    colour = colour * (1 - share) + np.clip(INK * shade, 0, 255) * share
    return Image.fromarray(np.dstack([colour, alpha * 255]).round().astype(np.uint8), "RGBA")


def at_the_border(patches):
    return set(patches[0]) | set(patches[-1]) | set(patches[:, 0]) | set(patches[:, -1])


def middle(picture):
    """Without the outermost strip, where the app's window rounds the corners: the holes are counted in this part."""
    strip = round(picture.width * 22 / 1024)
    return picture.crop((strip, strip, picture.width - strip, picture.height - strip))


def cut(picture, holes, uneven):
    """The piece alone, from a square picture on cream."""
    seen = np.asarray(picture.convert("RGB").resize((980, 980), Image.Resampling.LANCZOS)).astype(float)
    paper = np.median(seen[30:60, 30:-30].reshape(-1, 3), axis=0)
    far = np.abs(seen - paper).max(axis=2)
    patches = patches_of(far <= uneven)
    outside = at_the_border(patches)
    if holes is ALL:
        outside |= {n for n, size in enumerate(np.bincount(patches.ravel())) if size > 60}
    else:
        for x, y in holes:
            ys, xs = np.nonzero(patches[y - 40:y + 41, x - 40:x + 41])
            if not len(xs):
                raise SystemExit(f"No background near the hole at {(x, y)}")
            near = np.argmin(np.abs(xs - 40) + np.abs(ys - 40))
            outside.add(patches[y - 40 + ys[near], x - 40 + xs[near]])
    clear = np.isin(patches, list(outside - {0}))
    rest = patches_of(~clear)           # a frame that Image Playground drew round the paper is no part of the piece
    piece = np.bincount(rest.ravel())[1:].argmax() + 1      # the piece may reach the edge itself
    clear |= np.isin(rest, list(at_the_border(rest) - {0, piece}))
    # On the rim a pixel is part outline, part paper: take the paper out. The outline is the darkest colour beside it.
    darkest = np.asarray(Image.fromarray(seen.astype(np.uint8)).filter(ImageFilter.MinFilter(5))).astype(float)
    ink = np.maximum(1, np.abs(darkest - paper).max(axis=2))
    rim = grow(grow(clear, 1), 2) & ~clear
    share = np.where(clear, 0, np.where(rim, np.minimum(1, far / ink), 1))
    share[share <= .02] = 0
    pure = (seen - (1 - share[..., None]) * paper) / np.maximum(share, .02)[..., None]
    colour = np.where(rim[..., None], pure, seen)
    return thin(Image.fromarray(np.dstack([colour, share * 255]).clip(0, 255).round().astype(np.uint8), "RGBA"))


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
    for scale, canvas in sizes(cut(middle(Image.open(source)), *PIECES[item])):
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
