"""Draws the rusted stone a fading skill stands on: three tiles each of plain
rust, one crack and heavy cracks. The page Ollie approved on 27 December 2026
is `docs/superpowers/specs/2026-12-27-fading-redesign-design.md`.

    python3 tools/art/fading_stone.py    # rewrites the nine tiles in the app
"""
import json
import random
from pathlib import Path

from PIL import Image, ImageDraw

CATALOGUE = Path(__file__).resolve().parents[2] / 'app/sources/Shared/SkillIcons.xcassets'


def save(image, name):
    folder = CATALOGUE / f'{name}.imageset'
    folder.mkdir(exist_ok=True)
    image.save(folder / f'{name}.png')
    contents = {'images': [{'filename': f'{name}.png', 'idiom': 'universal', 'scale': '1x'}],
                'info': {'author': 'xcode', 'version': 1}}
    (folder / 'Contents.json').write_text(json.dumps(contents, indent=2) + '\n')


def noise(R,w,h,step):
    g=Image.new('L',(w//step+3,h//step+3)); g.putdata([R.randrange(256) for _ in range(g.width*g.height)])
    return g.resize((g.width*step,g.height*step),Image.BICUBIC).crop((0,0,w,h)).load()
def tile(name, w, h, seed, cracks, base=(94, 50, 40)):
    """Draw the bevel and fracture edges at the largest plate size."""
    scale = 8
    w, h = w * scale, h * scale
    rng = random.Random(seed)
    im = Image.new('RGB', (w, h))
    pixels = im.load()
    broad, grain = noise(rng, w, h, 65), noise(rng, w, h, 18)
    for y in range(h):
        for x in range(w):
            depth = (broad[x, y] - 128) * .12 + (grain[x, y] - 128) * .07
            depth += rng.randint(-5, 5) + 8 - 16 * y / h
            pixels[x, y] = tuple(int(c + depth * k) for c, k in zip(base, (1.15, .8, .65)))
    draw = ImageDraw.Draw(im)
    draw.rectangle((0, 0, w - 1, h - 1), outline=(49, 23, 17), width=5)
    draw.line([(0, h - 1), (0, 0), (w - 1, 0)], (154, 91, 68), width=9)
    for heavy, points in cracks:
        width = 10 if heavy else 6
        for start, end in zip(points, points[1:]):
            line = [tuple(v * scale for v in q) for q in (start, end)]
            draw.line([(x + 3, y + 5) for x, y in line], (171, 98, 73), width=width)
            draw.line(line, (28, 13, 9), width=width)
            width = max(2, width - 1)
    save(im, name)


# Each crack: whether it is thick, then its corners.
ONE=[[(1,[(0,33),(5,31),(8,33),(12,29)]),(0,[(12,29),(16,30),(19,27)]),(0,[(8,33),(10,37)])],
     [(1,[(22,0),(20,4),(23,8),(20,12)]),(0,[(20,12),(21,16),(18,19)]),(0,[(23,8),(27,10)])],
     [(1,[(57,10),(52,12),(50,10),(46,14)]),(0,[(46,14),(41,13),(39,16)]),(0,[(50,10),(49,6)])]]
BIG=[[(1,[(0,34),(6,31),(9,34),(15,29),(19,31),(25,26)]),(0,[(25,26),(29,27),(33,23)]),(0,[(9,34),(12,40),(11,44)]),(1,[(34,0),(32,5),(35,9),(31,15)]),(0,[(31,15),(32,20),(29,23)]),(0,[(35,9),(40,11),(42,9)]),(0,[(57,35),(52,34),(48,37),(44,36)])],
     [(1,[(18,0),(20,6),(17,10),(21,17),(18,23)]),(0,[(18,23),(20,30),(17,36),(19,44)]),(0,[(21,17),(27,19),(30,17)]),(1,[(57,24),(51,26),(48,23),(43,27)]),(0,[(43,27),(38,26),(35,29)]),(0,[(48,23),(47,18)]),(0,[(0,16),(5,18),(9,16)])],
     [(1,[(24,44),(26,38),(23,33),(27,27)]),(0,[(27,27),(25,21),(28,15)]),(0,[(23,33),(17,31),(13,33)]),(1,[(0,12),(6,10),(10,13),(16,11)]),(0,[(16,11),(20,13)]),(1,[(57,7),(51,9),(47,6)]),(0,[(51,9),(50,14),(46,17)])]]

for i in range(3):
    tile(f'FadingStone0{i}', 57, 44, 10 + i, [])
    tile(f'FadingStone1{i}', 57, 44, 20 + i, ONE[i])
    tile(f'FadingStone2{i}', 57, 44, 30 + i, BIG[i])
