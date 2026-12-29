#!/usr/bin/env python3
"""Make the bag pictures of the diary rewards, two visitors' rewards and the three draughts.

Each starts from an approved picture and keeps its drawing. The cloth, leather or glass takes
new colours, and most gain a detail of their own: a barbell across the vest, snow on the hood,
blue patches on the cape. Only the necklace's sea glass is drawn from nothing.

    python3 tools/design/compose_item_pictures.py            write the image sets
    python3 tools/design/compose_item_pictures.py --check    prove they match their sources

Needs numpy and Pillow. See design/items/composed-v1/README.md.
"""
import argparse
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

from recolour_lifting_outfits import (APPROVED, ROOT, SCALES, SHIPPED, STEPS, along, between, blend, chroma, contents,
                                      hue, image_path, load, rise, shade, to_lab, to_rgb)

SIZE = 768      # everything is composed at the largest size; the other two are reductions of it
CELL = 3.4      # the side of one painted square in the three approved capes
Y, X = np.mgrid[0:SIZE, 0:SIZE].astype(float)


def colours(names):
    """A ramp from dark to light through the named colours."""
    given = np.array([to_lab(np.array([[int(name[i:i + 2], 16) / 255 for i in (0, 2, 4)]]))[0] for name in names.split()])
    at = np.linspace(0, 1, len(given))
    return np.stack([np.interp(np.linspace(0, 1, STEPS), at, given[:, k]) for k in range(3)], 1)


CHALK = colours("3a3633 7d766f b3aca4 d9d3c9 f3efe6 fffdf6")
SNOW = colours("2c3440 6f7e90 a7b6c4 d5dee6 f2f6f9 ffffff")
GOLD = colours("2a1708 6b4218 a5722c cf9d47 ecc777 fbe7ab")
STEEL = colours("15171b 3a3e45 666b73 949aa2 c3c8cd f2f4f3")
CHARCOAL = colours("0b0b0d 1d1e22 33353b 4e5159 757983 b4b8c0")
SOOT = colours("0a0908 1a1715 2e2926 49423d 6f655c a89a8b")
NAVY = colours("090b11 161b27 283145 414d66 68758f a8b3c6")
WINE = colours("14080a 35121a 5f1f2b 8c3440 b85a5e e3a398")
SLATE = colours("0e1014 23272e 3f4751 606b77 8a97a3 c6d0d8")
EMBER = colours("1c0703 4f1407 8e2b0b c9500f f08a26 ffd073")
RAG = colours("110c08 2c2118 4a3a2a 6d583f 937a59 bda47d")
OLD_HEM = colours("1a120b 40301f 6b5337 917552 b69a72 dcc49b")
MENDING = colours("0a0e1a 18233f 2b3c68 435a92 6b84bd a9bce2")
THREAD = colours("6b5a40 c9b58a efe2bf")
HEMP = colours("1d140c 4a3822 7d6440 b0935f dcc290 f6e8c4")
SEA_GLASS = colours("04201f 0b4643 1d7a72 46ada0 8fd9c9 eafff6")
RED_GLASS = colours("1a0405 4d0a0c 8f1716 cf3524 f4754a ffd9b0")
TEAL_GLASS = colours("03161b 07343d 0d626b 1f9a9c 62d0c6 d6fff2")
STONE = colours("24272a 53595d 838a8c aeb4b2 d3d5cd f6f4e8")
INK, CAPE_INK, GLASS_INK = (colours(name + " " + name)[0] for name in ("140d08", "0e0a08", "0d1211"))


class Picture:
    """An approved picture taken apart: its colours, how solid each pixel is, and hue, strength and light."""

    def __init__(self, item, folder=APPROVED):
        pixels = load(folder, item, "@3x")
        self.alpha = pixels[..., 3]
        self.seen = self.alpha > .02
        self.repaint(to_lab(pixels[..., :3]))

    def repaint(self, lab):
        self.lab = lab
        self.hue, self.chroma, self.light = hue(lab), chroma(lab), lab[..., 0]

    def dyed(self, start, end, soft, weak, strong):
        """Where the hue lies between two angles and is stronger than a grey."""
        return between(self.hue, start, end, soft) * rise(self.chroma, weak, strong) * self.seen


# ---- cloth, stitching and metal

def dye(lab, where, ramp, darkest=1, lightest=99, power=1):
    return blend(lab, along(ramp, shade(lab, where > .5, darkest, lightest) ** power), where)


def fill(lab, colour, where):
    return blend(lab, np.broadcast_to(colour, lab.shape), where)


def soften(mask, radius):
    picture = Image.fromarray((np.clip(mask, 0, 1) * 255).astype(np.uint8))
    return np.asarray(picture.filter(ImageFilter.GaussianBlur(radius))) / 255


def smooth(values, radius):
    """A blur that keeps the values exact, for light and noise."""
    reach = int(3 * radius) + 1
    weights = np.exp(-np.arange(-reach, reach + 1) ** 2 / (2 * radius * radius))
    weights /= weights.sum()
    padded = np.pad(values, reach, mode="edge")
    for axis in (0, 1):
        padded = np.apply_along_axis(lambda line: np.convolve(line, weights, "valid"), axis, padded)
    return padded


def shape(draw, finer=4):
    """What `draw(pen, scale)` draws, from 0 to 1 with clean edges."""
    canvas = Image.new("L", (SIZE * finer, SIZE * finer), 0)
    draw(ImageDraw.Draw(canvas), finer)
    return np.asarray(canvas.resize((SIZE, SIZE), Image.LANCZOS)) / 255


def outline(points):
    return shape(lambda pen, k: pen.polygon([(x * k, y * k) for x, y in points], fill=255))


def in_squares(mask):
    """The mask as the approved capes are painted, in small squares."""
    side = round(SIZE / CELL)
    small = Image.fromarray((np.clip(mask, 0, 1) * 255).astype(np.uint8)).resize((side, side), Image.BOX)
    return np.asarray(small.resize((SIZE, SIZE), Image.NEAREST)) > 127


def round_bar(pen, k, start, end, near, far, half):
    """A flat bar with round corners, from `near` to `far` along the line between two points."""
    start, end = np.array(start, float), np.array(end, float)
    along_, corner = (end - start) / np.hypot(*(end - start)), 3
    across = np.array([-along_[1], along_[0]])
    points = [tuple((start + along_ * t + across * h) * k) for t, h in
              ((near, -half), (far, -half), (far, half), (near, half))]
    pen.polygon(points, fill=255)
    pen.line(points + points[:1], fill=255, width=int(corner * 2 * k), joint="curve")
    for x, y in points:
        pen.ellipse([x - corner * k, y - corner * k, x + corner * k, y + corner * k], fill=255)


def sew_on(lab, mask, ramp, folds, base, edge, roundness):
    """A raised metal shape on cloth: dark round the edge, lit from the top left, creased with the cloth."""
    lab = fill(lab, INK, soften(np.clip(soften(mask, 2.2) * 3, 0, 1), .7) * .85)
    down, right = np.gradient(soften(mask, roundness))
    lit = np.clip((right * .6 + down * .8) * roundness * 2.2, -1, 1)
    return blend(lab, along(ramp, base + edge * lit + folds), mask)


def folds(picture, amount):
    return (smooth(picture.light, 3) - smooth(picture.light, 25)) * amount


def fellrunner(item):
    """The Fellrunner outfit's green cloth and purple trim, told apart as in `recolour_lifting_outfits`."""
    picture = Picture(item)
    strength = rise(picture.chroma, .006, .016)
    dull = (between(picture.hue, 62, 140, 4) * strength * (1 - rise(picture.chroma, .056, .066))
            * (1 - rise(picture.light, .58, .66)))
    green = np.maximum(between(picture.hue, 84, 140, 8) * strength, dull) * picture.seen
    return picture, green, picture.dyed(300, 352, 8, .006, .016)


# ---- the diaries' rewards

def barbell_vest():
    picture, cloth, band = fellrunner("fellrunners_vest")
    lab = dye(dye(picture.lab, cloth, NAVY), band, WINE)
    halves = (((250, 344), (424, 369)), ((608, 343), (466, 373)))   # the band, from each side to the lacing

    def bar(pen, k):
        for start, end in halves:
            round_bar(pen, k, start, end, 14, np.hypot(end[0] - start[0], end[1] - start[1]), 5)

    def plates(pen, k):
        for start, end in halves:
            for at, half, thick in ((30, 24, 7), (48, 36, 8), (68, 46, 9)):
                round_bar(pen, k, start, end, at - thick + 3, at + thick - 3, half - 3)

    creases = folds(picture, 1.2)
    lab = sew_on(lab, shape(bar), STEEL, creases, .52, .6, 2.5)
    return sew_on(lab, shape(plates), STEEL, creases, .5, .65, 3), picture.alpha


def twin_bell_gloves():
    picture, cloth, cord = fellrunner("fellrunners_gloves")
    lab = dye(dye(picture.lab, cloth, CHARCOAL), cord, WINE)

    def dumbbell(pen, k, x, y, lean, size):
        reach = np.array([np.cos(lean), np.sin(lean)]) * 60 * size
        start, end = np.array([x, y]) - reach, np.array([x, y]) + reach
        round_bar(pen, k, start, end, 20 * size, 100 * size, 6 * size)
        for at, half in ((22, 22), (36, 33), (84, 33), (98, 22)):
            round_bar(pen, k, start, end, (at - 5) * size + 2, (at + 5) * size - 2, half * size - 2)

    def both(pen, k):
        dumbbell(pen, k, 466, 350, .28, 1.1)
        dumbbell(pen, k, 275, 455, -.08, .95)

    return sew_on(lab, shape(both), GOLD, folds(picture, 1), .5, .6, 2.5), picture.alpha


def heal(lab, hole, weave_from):
    """Fill a hole from the folds above and below it, with the weave found `weave_from` pixels lower."""
    ys, xs = np.where(hole)
    top, bottom, left, right = ys.min() - 2, ys.max() + 3, xs.min() - 2, xs.max() + 3
    part, gap = lab[top:bottom, left:right].copy(), hole[top:bottom, left:right]
    part[gap] = part[~gap].mean(0)
    for _ in range(4000):
        part[gap] = (.42 * (np.roll(part, 1, 0) + np.roll(part, -1, 0))
                     + .08 * (np.roll(part, 1, 1) + np.roll(part, -1, 1)))[gap]
    cloth = lab[top + weave_from:bottom + weave_from, left:right]
    part[gap] += (cloth - np.dstack([smooth(cloth[..., k], 3) for k in range(3)]))[gap]
    healed = lab.copy()
    healed[top:bottom, left:right] = part
    return healed


def chalk_cape():
    """The Cape of the Iron Bar without its mace, in white."""
    picture = Picture("cape_of_the_iron_bar")
    near_mace = outline([(325, 335), (395, 235), (445, 240), (445, 310), (375, 360), (335, 362)]) > .5
    mace = (picture.dyed(62, 110, 6, .03, .045) > .3) | (picture.light < .235)
    picture.repaint(heal(picture.lab, near_mace & (soften(near_mace & mace, 6) > .03), 130))
    trim = np.maximum(picture.dyed(62, 110, 6, .03, .045), picture.dyed(20, 60, 6, .03, .05))
    cloth = picture.seen * (1 - trim) * rise(picture.light, .17, .23)
    return dye(picture.lab, cloth, CHALK, darkest=6), picture.alpha


def marathon_leggings():
    picture = Picture("tidewalker_breeches")
    return dye(picture.lab, picture.dyed(215, 290, 12, .008, .02), WINE, lightest=99.5), picture.alpha


def mountain_hood():
    """Slate blue, as the hood in the diary's celebration is, with snow on the peak."""
    picture = Picture("tidewalker_hood")
    cloth = picture.dyed(215, 290, 12, .008, .02)
    snowline = [(180, 340), (215, 300), (232, 322), (262, 268), (284, 290), (318, 226), (338, 252), (360, 214),
                (384, 236), (410, 200), (440, 226), (470, 190), (600, 190), (600, 60), (180, 60)]
    peak = outline([(180, 520), (180, 60), (425, 60), (425, 140), (470, 215), (290, 290), (255, 520)]) > .5
    scuffs = soften(picture.seen * (picture.light > .62) * (1 - cloth) * (X < 440) * peak, 1.6)
    snowed = np.maximum(cloth, np.clip(scuffs * 2.5, 0, 1)) * soften(outline(snowline), 1.2)
    lit = np.clip(smooth(picture.light, 1.5) - .25, 0, 1) * 1.15
    lab = dye(picture.lab, cloth, SLATE, lightest=99.5)
    return blend(lab, along(SNOW, np.clip(.18 + 1.3 * lit, 0, .98)), snowed), picture.alpha


def noise(random, radius):
    grain = smooth(random.normal(0, 1, (SIZE, SIZE)), radius)
    return grain / grain.std()


def sea_glass_necklace():
    """The Road Amulet's cord and clasp in hemp, holding a frosted pebble in place of the road."""
    picture = Picture("road_amulet", SHIPPED)
    lab = dye(picture.lab, picture.dyed(25, 72, 8, .025, .045) * (Y < 486), HEMP)
    clasp = picture.seen & (Y < 492) & (np.abs(X - 370) < 26)
    kept = (Y < 470) | ((np.abs(X - 370) < 24) & (Y < 492))
    across, down = (X - 372) / 82, (Y - 578) / 98
    out = (np.abs(across / np.maximum(1 + .2 * down, .2)) ** 2.4 + np.abs(down) ** 2.4) ** (1 / 2.4)  # 1 at the edge
    dome = np.sqrt(np.clip(1 - out ** 2.2, 0, 1))
    lit = np.clip(-.55 * across - .6 * down + .55 * dome, -1, 1)
    through = np.clip(.5 * across + .7 * down, 0, 1) ** 1.5 * (out < .97) * np.clip((out - .35) / .4, 0, 1)
    random = np.random.RandomState(7)   # its numbers never change from one numpy to the next
    glass = .24 + .36 * lit + .62 * through + .018 * noise(random, 2.2) + .035 * noise(random, 14)
    u, v = across + .36, down + .42
    glass += .42 * np.exp(-((u * np.cos(.7) + v * np.sin(.7)) / .20) ** 2 - ((v * np.cos(.7) - u * np.sin(.7)) / .10) ** 2)
    glass = np.where(out > .93, glass * .55, glass)
    edge = np.clip((1.055 - out) * 40, 0, 1)
    lab = fill(lab, GLASS_INK, edge * (1 - (kept & (Y < 492) & picture.seen)))
    lab = blend(lab, along(SEA_GLASS, glass), np.clip((1 - out) * 60 + .5, 0, 1) * ~clasp)
    return lab, np.maximum(picture.alpha * kept, edge)


# ---- the visitors' rewards

def stokers_gauntlets():
    picture = Picture("tidewalker_gloves")
    leather = picture.dyed(25, 72, 8, .02, .035)
    brass = leather * rise(picture.light, .62, .72) * rise(picture.chroma, .07, .09)
    lab = dye(picture.lab, picture.dyed(215, 290, 12, .008, .02), EMBER, lightest=99.5)
    return dye(lab, leather * (1 - brass), SOOT), picture.alpha


def tattered_cape():
    """ "The last owner mended it in blue. You can count where they ran out." """
    picture = Picture("cape_of_the_long_road")
    road = (X > 340) & (X < 460) & (Y < 330)     # the emblem, which the largest patch covers
    hem = picture.dyed(55, 95, 6, .045, .06) * (Y > 140) * ~road
    lab = dye(picture.lab, picture.dyed(95, 150, 8, .01, .02), RAG)
    lab = dye(dye(lab, hem, OLD_HEM), hem * (X < 300) * (Y < 560), MENDING)
    light = np.clip((smooth(picture.light, 9) - .22) / .42, 0, 1) * .62 + .28
    side = round(SIZE / CELL)
    weave = np.random.RandomState(7).normal(0, .035, (side, side)).astype(np.float32)
    weave = np.asarray(Image.fromarray(weave).resize((SIZE, SIZE), Image.NEAREST))
    for corners in ([(342, 214), (428, 200), (446, 312), (352, 326)], [(494, 452), (546, 440), (562, 520), (512, 532)],
                    [(262, 498), (322, 512), (310, 580), (250, 564)]):
        lab = patch(lab, np.array(corners, float), light + weave)
    lost = in_squares(np.maximum.reduce([outline(points) for points in (
        [(330, 700), (338, 628), (352, 600), (362, 640), (384, 700)], [(452, 700), (466, 612), (480, 640), (500, 700)],
        [(226, 700), (214, 612), (236, 584), (252, 622), (270, 700)], [(575, 640), (548, 582), (566, 566), (600, 600)])]))
    return fill(lab, CAPE_INK, rim(lost) * .95), picture.alpha * ~lost


def rim(mask):
    """A thin line of squares round the outside of a mask."""
    return in_squares(np.clip(soften(mask, 3) * 4, 0, 1)) & ~mask


def patch(lab, corners, light):
    mask = in_squares(outline(corners))
    lab = blend(fill(lab, CAPE_INK, rim(mask) * .9), along(MENDING, light), mask.astype(float))
    middle, gap = corners.mean(0), 9

    def stitches(pen, k):
        for start, end in zip(corners, np.roll(corners, -1, 0)):
            length = np.hypot(*(end - start))
            inward = middle - (start + end) / 2
            inward /= np.hypot(*inward)
            for at in np.arange(gap, length - 3, 2.1 * gap):
                point = start + (end - start) / length * at
                pen.line([tuple((point - inward * 4.5) * k), tuple((point + inward * 8) * k)], fill=255, width=int(4.2 * k))

    return blend(lab, along(THREAD, np.full(light.shape, .75)), in_squares(shape(stitches)).astype(float))


# ---- the draughts

def strength_draught():
    picture = Picture("preservation_potion", SHIPPED)
    return dye(picture.lab, picture.dyed(95, 175, 10, .012, .03), RED_GLASS, lightest=99.7), picture.alpha


def hawkeye_tonic():
    picture = Picture("bonus_xp_potion", SHIPPED)
    return dye(picture.lab, picture.dyed(40, 110, 6, .03, .06) * (Y > .36 * SIZE), TEAL_GLASS, lightest=99.7), picture.alpha


def stoneskin_draught():
    picture = Picture("red_mist_draught")
    surface = 430 - 27 * np.sqrt(np.clip(1 - ((X - 350) / 174) ** 2, 0, 1))
    liquid = (((X - 350) / 193) ** 2 + ((Y - 505) / 153) ** 2 < 1) & (Y > surface)
    cord = picture.dyed(40, 95, 5, .028, .045) * (X > 438) * (Y < 525) * (picture.light > .2)
    where = (soften(liquid, 1.2) * (1 - np.clip(soften(cord, 1.2) * 1.6, 0, 1)) * picture.seen
             * rise(picture.light, .14, .2))
    return dye(picture.lab, where, STONE, lightest=99.5, power=.8), picture.alpha


PICTURES = {"knurled_tabard": barbell_vest, "twinbell_bracers": twin_bell_gloves, "chalked_cape": chalk_cape,
            "mile_eaters_leggings": marathon_leggings, "summit_hood": mountain_hood,
            "tidewater_amulet": sea_glass_necklace, "stoker_gauntlets": stokers_gauntlets, "tattered_cape": tattered_cape,
            "strength_draught": strength_draught, "hawkeye_tonic": hawkeye_tonic, "stoneskin_draught": stoneskin_draught}


def sizes(lab, alpha):
    pixels = (np.clip(np.dstack([to_rgb(lab), alpha]), 0, 1) * 255 + .5).astype(np.uint8)
    pixels[pixels[..., 3] == 0] = 0
    largest = Image.fromarray(pixels, "RGBA")
    return {"": largest.resize((256, 256), Image.LANCZOS), "@2x": largest.resize((512, 512), Image.LANCZOS), "@3x": largest}


def main(pictures=PICTURES, summary=__doc__):
    """Write or check a table of pictures. `draw_item_pictures` shares it."""
    parser = argparse.ArgumentParser(description=summary.split("\n")[0])
    parser.add_argument("--check", action="store_true", help="compare with the committed pictures instead of writing them")
    parser.add_argument("item", nargs="*", choices=[[], *pictures], help="only these; every one if none is named")
    given = parser.parse_args()
    check, wrong, items = given.check, [], given.item or list(pictures)
    for item in items:
        for scale, picture in sizes(*pictures[item]()).items():
            path = image_path(SHIPPED, item, scale)
            listing = path.parent / "Contents.json"
            if not check:
                path.parent.mkdir(exist_ok=True)
                picture.save(path, optimize=True)
                listing.write_text(contents(item))
                continue
            shipped = np.asarray(Image.open(path)).astype(int) if path.exists() else None
            # Another maths library may round the last bit differently; nobody can see two steps in 255.
            same = shipped is not None and shipped.shape == np.asarray(picture).shape and np.abs(
                shipped - np.asarray(picture)).max() <= 2
            if not same or listing.read_text() != contents(item):
                wrong.append(str(path.relative_to(ROOT)))
    if wrong:
        sys.exit("These no longer match their approved sources:\n  " + "\n  ".join(wrong))
    print(f"{'Checked' if check else 'Wrote'} {len(items)} pictures at {len(SCALES)} sizes.")


if __name__ == "__main__":
    main()
