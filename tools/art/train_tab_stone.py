"""Draws the riveted stone behind the iPhone's Train tab, shut and open. Ollie chose it
on 30 December 2026: board A of https://claude.ai/artifact/Cq1t6CrG6Yfj6Apho3TxDE.

The face is the Skills grid's stone in a darker cut with the same broad tan edge, and the
rivets are cut from the closed gate behind it. Outside the cut corners it is clear, so the
bar's own stone shows.

    python3 tools/art/train_tab_stone.py    # rewrites the two tiles in the app
"""
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
GATE = ROOT / 'app/sources/iOS/WorldMapAssets.xcassets/WorldClosedGate.imageset/WorldClosedGate.png'
OUT = ROOT / 'app/sources/iOS/TrainAssets.xcassets'
SIZE = (225, 249)    # the tab on an iPhone 17 Pro, three pixels to the point
WIDE, TALL = 112, 124    # drawn on a grid of two pixels, like the gate's own grain


def moved(mask, dx, dy):
    out = np.zeros_like(mask)
    out[max(0, dy):TALL + min(0, dy), max(0, dx):WIDE + min(0, dx)] = \
        mask[max(0, -dy):TALL + min(0, -dy), max(0, -dx):WIDE + min(0, -dx)]
    return out


def inside(mask, steps=1):
    for _ in range(steps):
        mask = mask & moved(mask, 1, 0) & moved(mask, -1, 0) & moved(mask, 0, 1) & moved(mask, 0, -1)
    return mask


def outline(inset=1, cut=13):
    right, foot, image = WIDE - 1 - inset, TALL - 1 - inset, Image.new('L', (WIDE, TALL))
    ImageDraw.Draw(image).polygon([(inset + cut, inset), (right - cut, inset), (right, inset + cut), (right, foot - cut),
                                   (right - cut, foot), (inset + cut, foot), (inset, foot - cut), (inset, inset + cut)], fill=255)
    return np.asarray(image) > 127


def face(is_open):
    """Soft square flecks, lit from the top left. Open, it takes the bronze of a chosen tile."""
    chance, flecks = np.random.default_rng(9), np.zeros((TALL, WIDE))
    for _ in range(110):
        side = int(chance.integers(2, 8))
        y, x = chance.integers(0, TALL - side), chance.integers(0, WIDE - side)
        flecks[y:y + side, x:x + side] += chance.choice([4.5, -6])
    y, x = np.mgrid[0:TALL, 0:WIDE]
    stone = np.clip(np.array((80., 79, 75)) + (flecks + 9 - (x / WIDE + y / TALL) * 10)[..., None], 0, 255)
    if not is_open:
        return stone
    grey = stone.mean(2, keepdims=True)
    return np.clip(stone * .28 + np.array((0x77, 0x50, 0x2B)) * (grey / grey.mean()) * .72, 0, 255)


def edged(stone, mask, is_open):
    """The gate's edge (a dark outline, then a broken line of light), and within it the Skills grid's tan bevel."""
    chance = np.random.default_rng(3)
    stone[mask & ~inside(mask)] = (14, 11, 8)
    light, line = np.array((255, 205, 96) if is_open else (178, 146, 100)), inside(mask) & ~inside(mask, 2)
    nicks = np.kron(chance.random((TALL // 3 + 1, WIDE // 5 + 1)), np.ones((3, 5)))[:TALL, :WIDE]
    top = line & ~moved(inside(mask), 0, 1)
    left = line & ~moved(inside(mask), 1, 0) & ~top
    for part, strength in ((top, .95), (left, .6), (line & ~top & ~left, .55)):
        amount = (part * strength * .85 * np.where(nicks < .16, .2, .75 + .25 * nicks))[..., None]
        stone = stone * (1 - amount) + light * amount
    within = inside(mask, 2)
    stone[within & ~inside(mask, 3) & ~moved(within, 0, -1)] *= .62
    bevel = within & ~inside(mask, 4)
    stone[bevel] = (0x9A, 0x6E, 0x34) if is_open else (0x7E, 0x69, 0x51)
    stone[bevel & ~moved(within, 0, 2)] *= 1.22
    stone[bevel & ~moved(within, 0, -2)] *= .72
    stone[inside(mask, 4) & ~inside(mask, 5)] = (0x2A, 0x24, 0x1B)
    return stone


def rivet():
    cut = Image.open(GATE).convert('RGB').crop((345, 764, 366, 787))
    shape = Image.new('L', cut.size)
    ImageDraw.Draw(shape).ellipse((1, 1, cut.width - 2, cut.height - 2), fill=255)
    size = (26, round(cut.height * 26 / cut.width))
    cut = cut.resize(size, Image.BILINEAR).convert('RGBA')
    cut.putalpha(shape.resize(size, Image.BILINEAR))
    return cut


def tile(is_open):
    mask = outline()
    pixels = edged(face(is_open), mask, is_open).clip(0, 255).astype('uint8')
    stone = Image.fromarray(np.dstack([pixels, mask * np.uint8(255)])).resize((WIDE * 2, TALL * 2), Image.NEAREST)
    image, head = Image.new('RGBA', SIZE), rivet()
    image.alpha_composite(stone)
    for x in (33, SIZE[0] - 34):
        for y in (34, SIZE[1] - 34):
            image.alpha_composite(head, (x - head.width // 2, y - head.height // 2))
    return image


if __name__ == '__main__':
    for name, is_open in (('TrainTabStone', False), ('TrainTabStoneOpen', True)):
        folder = OUT / f'{name}.imageset'
        folder.mkdir(exist_ok=True)
        tile(is_open).save(folder / f'{name}@3x.png', optimize=True)
        (folder / 'Contents.json').write_text(json.dumps({
            'images': [{'filename': f'{name}@3x.png', 'idiom': 'universal', 'scale': '3x'}],
            'info': {'author': 'xcode', 'version': 1}}, indent=2) + '\n')
