#!/usr/bin/env python3
"""Draw the Lotus Ring, the bread, the stew and the pie, which no approved picture is near enough to become.

Only the bread's cloth is an approved drawing: the paper under the whey, turned to linen. The rest is
worked out from shapes and one light from the top left, then given the bag's own dark edge.

    python3 tools/design/draw_item_pictures.py            write the image sets
    python3 tools/design/draw_item_pictures.py --check    prove they are what this file draws

Needs numpy and Pillow. See design/items/composed-v1/README.md.
"""
import numpy as np
from PIL import Image

from compose_item_pictures import (CELL, GOLD, INK, SHIPPED, SIZE, STEEL, X, Y, Picture, along, blend, colours, dye, fill,
                                   main, noise, rise, shade, shape, smooth, soften, to_lab, to_rgb)

CRUST = colours("220e05 5a2a0d 95501d c57c34 e6b46a fae6bb")
CRUMB = colours("6b4420 b98a4e e0bd84 f5e2b8 fdf4dc fffaf0")
LINEN = colours("241c14 5c4d3b 97866d c4b498 e4d9c2 faf4e6")
STRIPE = colours("0a0e1a 1c2a4d 35508a 5a79b4 8fa8d2 cddaf0")
WOOD = colours("1a0d06 43240f 6f4220 9a6433 c08a4f e3ba80")
BROTH = colours("1f0a04 4a1d0b 74340f 9a511c bd7833 e3ae6c")
CARROT = colours("431705 87350c b95a1c d98339 eeb171 fbdfb9")
POTATO = colours("4d361b 8f6f3e bd9d60 dcc389 eedfb8 faf3df")
MEAT = colours("160805 3a1a10 5f3020 824a33 a86d50 d3a285")
PEA = colours("0e1d08 213b14 3d6026 5f8639 8db05c c6db9c")
BERRY = colours("16040a 3d0a16 6d1424 9c2636 cb5257 f0a69a")
PETAL = colours("34122a 6e2a50 a34c79 cb7f9f e6b4c5 fcf0f1")
POLLEN = colours("4a2a06 9a6312 d79a2b f6cf5e fff0a8 fffbe0")
PLUM = colours("240a1a 240a1a")[0]
LIGHT = np.array([-.52, -.62, .59]) / np.linalg.norm([-.52, -.62, .59])
GRAIN, MOTTLE, CLOUD = (noise(np.random.RandomState(seed), radius) for seed, radius in ((1, 1.5), (2, 7), (5, 22)))


def canvas():
    return np.broadcast_to(INK, (SIZE, SIZE, 3)).copy(), np.zeros((SIZE, SIZE))


def lit(height):
    """How brightly each point of a height map faces the light, from 0 to 1."""
    down, right = np.gradient(height)
    return np.clip((LIGHT[2] - right * LIGHT[0] - down * LIGHT[1]) / np.sqrt(right ** 2 + down ** 2 + 1), 0, 1)


def add(lab, alpha, inside, ramp, light, line=3.6, ink=INK):
    """Lay a shape on the picture with a dark line round it. `inside` is the distance in from its edge."""
    edge = np.clip((inside + line) / 1.8, 0, 1)
    return blend(fill(lab, ink, edge), along(ramp, light), np.clip(inside + .5, 0, 1)), np.maximum(alpha, edge)


def oval(x, y, wide, high):
    """The distance in from an oval's edge, and how far out each point is, where 1 is the edge."""
    out = np.hypot((X - x) / wide, (Y - y) / high)
    return (1 - out) * min(wide, high), out


# ---- the ring

def unit(vector):
    return vector / np.sqrt((vector * vector).sum(-1, keepdims=True))


def gold_band(x, y, radius, wide, thick, pitch, yaw, roll):
    """A round band seen at an angle: follow each pixel's line of sight until it meets the metal."""
    c, s = np.cos(roll), np.sin(roll)
    across, up = (X - x) / SIZE * 2, (y - Y) / SIZE * 2
    turned = np.stack([across * c + up * s, up * c - across * s, np.full_like(X, 2)], -1)
    turn = (np.array([[np.cos(yaw), 0, -np.sin(yaw)], [0, 1, 0], [np.sin(yaw), 0, np.cos(yaw)]])
            @ np.array([[1, 0, 0], [0, np.cos(pitch), np.sin(pitch)], [0, -np.sin(pitch), np.cos(pitch)]]))
    start, sight = turned @ turn.T, turn @ np.array([0, 0, -1.])

    def gap(point):
        rim = np.abs(np.hypot(point[..., 0], point[..., 1]) - radius) - thick * .45
        side = np.abs(point[..., 2]) - wide
        return np.hypot(np.maximum(rim, 0), np.maximum(side, 0)) + np.minimum(np.maximum(rim, side), 0) - thick * .55

    far = np.zeros_like(X)
    for _ in range(70):
        far += np.clip(gap(start + sight * far[..., None]), -1, .3) * .9
    point = start + sight * far[..., None]
    step = np.eye(3) * .003
    facing = unit(np.stack([gap(point + step[k]) - gap(point - step[k]) for k in range(3)], -1)) @ turn
    facing = np.stack([facing[..., 0] * c - facing[..., 1] * s, facing[..., 0] * s + facing[..., 1] * c, facing[..., 2]], -1)
    return (gap(point) < .004) & (far < 4), facing, np.hypot(point[..., 0], point[..., 1]) < radius - .01


def petal(lab, alpha, x, y, angle, length, width, lighter):
    c, s = np.cos(angle), np.sin(angle)
    out, side = ((X - x) * c + (Y - y) * s) / length, (Y - y) * c - (X - x) * s
    t = np.clip(out, 0, 1)
    half = width * 2.05 * t ** .62 * (1 - t) ** .62 * (1 - .22 * t)
    inside = np.where((out > 0) & (out < 1), half - np.abs(side), -9)
    side = side / np.maximum(half, 1)
    towards = -side * c     # above 0 on the edge that faces the light
    light = (.34 + .40 * (1 - t) ** .9 + .10 * (1 - side ** 2) + .13 * towards + lighter
             - .10 * np.exp(-(side / .10) ** 2) * (t < .86) + .12 * np.cos(side * 9) * t * (1 - t)
             + .14 * np.clip(1 - inside / 3.5, 0, 1) * (towards > 0))
    return add(lab, alpha, inside - .5, PETAL, light, 4.1, PLUM)


def lotus_ring():
    metal, facing, within = gold_band(322, 462, .555, .088, .078, .34, -.78, -.50)
    light = unit(np.array([-.55, .65, .55]))
    glare = np.clip(facing @ unit(light + np.array([0, 0, 1.])), 0, 1)
    faces = np.clip(facing @ light, 0, 1)
    room = .5 + .5 * np.sin(facing[..., 1] * 6.5 + facing[..., 0] * 3.4 + .6)     # the room, seen in the metal
    shine = .05 + .44 * faces + .52 * glare ** 16 + .34 * room * (.25 + faces)
    shine = np.where(within, .03 + .60 * shine + .22 * room ** 2, shine)
    shine += noise(np.random.RandomState(3), 1.6) * .012 + noise(np.random.RandomState(4), 9) * .022
    lab, alpha = canvas()
    lab = blend(lab, along(GOLD, smooth(shine, 1)), np.clip((soften(metal, .8) - .35) * 2.2, 0, 1))
    alpha = np.maximum(np.clip(soften(metal, 2.4) * 3.2, 0, 1), soften(metal, .8))
    x, y, size = 472, 262, 1.25
    for count, length, width, first, lighter, rise_by in ((8, 166, 45, .20, -.10, 0), (8, 130, 40, .60, -.02, 8),
                                                         (5, 84, 31, .20, .09, 14)):
        for angle in sorted((first + k * 2 * np.pi / count for k in range(count)), key=np.sin):
            right, down = np.cos(angle), np.sin(angle) * .8
            reach = length * size * np.hypot(right, down) * (1 if down < 0 else .97)
            lab, alpha = petal(lab, alpha, x + right * 8 * size, y + (down * 8 - rise_by) * size,
                               np.arctan2(down, right), reach, width * size, lighter)
    inside, out = oval(x, y - 14 * size, 24 * size, 20.6 * size)
    seeds = .10 * np.cos((X - x) / size * .62) * np.cos((Y - y) / size * .62)
    towards = ((X - x) + (Y - y + 14 * size)) / (24 * size)
    return add(lab, alpha, inside, POLLEN, .78 - .42 * out ** 2 - .10 * towards + seeds, 3.6, PLUM)


# ---- the food

def in_painted_squares(lab, alpha):
    """Repaint in the small squares of the approved pixel pictures, so the loaf matches its cloth."""
    side = round(SIZE / CELL)
    at = np.minimum((np.arange(SIZE) / SIZE * side).astype(int), side - 1)

    def squares(values):
        return np.asarray(Image.fromarray(values.astype(np.float32)).resize((side, side), Image.BOX))[at][:, at]

    solid = squares(alpha)
    rgb = np.dstack([squares(to_rgb(lab)[..., k] * alpha) / np.maximum(solid, 1e-3) for k in range(3)])
    return to_lab(np.clip(rgb, 0, 1)), (solid > .5).astype(float)


def bread():
    """ "Wrapped in a cloth someone would like back." """
    whey = Picture("whey_lump", SHIPPED)
    cloth = whey.seen * rise(whey.light, .2, .28)

    def stripes(pen, k):
        middle = np.array([385., 410.])
        for start, end in (((112, 416), (330, 262)), ((112, 416), (462, 596)), ((462, 596), (650, 322)),
                           ((650, 322), (505, 255)), ((180, 466), (300, 500))):
            start, end = np.array(start, float), np.array(end, float)
            along_ = (end - start) / np.hypot(*(end - start))
            inward = np.array([-along_[1], along_[0]])
            inward *= np.sign((middle - (start + end) / 2) @ inward)
            for off, width in ((20, 7), (33, 4)):
                pen.line([tuple((start + inward * off - along_ * 30) * k), tuple((end + inward * off + along_ * 30) * k)],
                         fill=255, width=int(width * k))

    lab = dye(whey.lab, cloth, LINEN)
    lab = blend(lab, along(STRIPE, shade(whey.lab, cloth > .5, 1, 99)), shape(stripes) * cloth * .95)
    crumb = ((X - 515) / 29) ** 2 + ((Y - 468) / 32) ** 2 < 1
    lab = dye(lab, (crumb & (whey.light > .45)).astype(float), CRUST)
    x, y, wide, high = 380, 326, 196, 168
    out = (np.abs((X - x) / wide) ** 2.25 + np.abs((Y - y) / high) ** 2.25) ** (1 / 2.25)
    height = 150 * np.sqrt(np.clip(1 - out ** 2, 0, 1)) + MOTTLE * 1.6 + CLOUD * 2.2
    light = (.17 + .62 * lit(smooth(height, 2)) + .03 * MOTTLE + .02 * GRAIN
             - .16 * np.clip((out - .88) / .12, 0, 1) - .06 * np.clip((Y - y) / high, 0, 1))
    lab, alpha = add(lab, whey.alpha, (1 - out) * 165, CRUST, light, 4.5)
    c, s = np.cos(.42), np.sin(.42)
    down_loaf, over_loaf = (X - x) * c + (Y - y) * s, (Y - y) * c - (X - x) * s
    for off, half in ((-76, 92), (-8, 128), (60, 104)):     # three cuts, each with a dark lip and a pale crumb
        at = over_loaf - off - 12 * np.cos(down_loaf / half * 1.4)
        width = 18 * np.sqrt(np.clip(1 - (down_loaf / half) ** 2, 0, 1))
        cut = width - np.abs(at)
        near = np.abs(down_loaf) < half * 1.02
        lab = blend(lab, along(CRUST, np.full_like(X, .10)), np.clip(cut + 5, 0, 1) * near)
        depth = np.clip(at / np.maximum(width, 1), -1, 1)
        lab = blend(lab, along(CRUMB, .52 + .26 * depth + .05 * GRAIN + .07 * MOTTLE), np.clip(cut, 0, 1))
        lip = np.clip(3 - np.abs(at + width + 5), 0, 1) * (np.abs(down_loaf) < half * .92)
        lab = blend(lab, along(CRUST, np.full_like(X, .93)), lip)
    return in_painted_squares(lab, alpha)


def vessel(lab, alpha, x, y, wide, deep, foot, foot_curve, ramp, grain):
    """The outside of a round dish seen a little from above."""
    down = np.clip((Y - y) / deep, 0, 1)
    half = wide * (1 - down ** 2.4 * (1 - foot))
    floor = y + deep + foot_curve * np.sqrt(np.clip(1 - ((X - x) / (wide * foot)) ** 2, 0, 1))
    round_ = np.clip((X - x) / np.maximum(half, 1), -1, 1)
    light = .60 - .24 * round_ - .30 * np.abs(round_ + .25) ** 3 - .16 * down + grain(round_, down)
    return add(lab, alpha, np.minimum(np.minimum(half - np.abs(X - x), floor - Y), Y - y + 1), ramp, light)


def stew():
    lab, alpha = canvas()
    x, y, wide, high = 372, 350, 250, 92
    lab, alpha = vessel(lab, alpha, x, y, wide, 205, .44, 32, WOOD,
                        lambda a, d: .05 * np.sin(d * 26 + 3 * a * a + CLOUD * 1.3) + .02 * MOTTLE + .015 * GRAIN)
    rings = .05 * np.sin(np.arctan2(Y - y, X - x) * 9 + CLOUD)
    lab, alpha = add(lab, alpha, oval(x, y, wide + 4, high + 4)[0], WOOD, .74 - .18 * (X - x) / wide + rings + .03 * MOTTLE)
    lab, alpha = add(lab, alpha, oval(x, y + 3, wide - 20, high - 15)[0], WOOD, .20 + .22 * (X - x) / wide + .03 * MOTTLE, 2.4)
    surface, out = oval(x, y + 13, wide - 27, high - 23)
    shine = .22 * np.clip((out - .86) / .1, 0, 1) * (out < .97)
    lab, alpha = add(lab, alpha, surface, BROTH, .46 + .07 * CLOUD + .04 * MOTTLE - .10 * (Y - y) / high + shine, 1.5)

    def lump(lab, alpha, at_x, at_y, long, short, turn, ramp, squareness, base=.13):
        c, s = np.cos(turn), np.sin(turn)
        u, v = ((X - at_x) * c + (Y - at_y) * s) / long, ((Y - at_y) * c - (X - at_x) * s) / short
        out = (np.abs(u) ** squareness + np.abs(v) ** squareness) ** (1 / squareness)
        height = min(long, short) * .9 * np.sqrt(np.clip(1 - out ** 2.6, 0, 1)) + MOTTLE * .7
        inside = np.minimum((1 - out) * min(long, short), surface + 9)
        return add(lab, alpha, inside, ramp, base + .70 * lit(smooth(height, 1.2)) + .045 * MOTTLE + .03 * GRAIN, 3)

    for piece in ((250, 342, 44, 30, .3, MEAT, 3.2), (330, 326, 40, 27, -.2, POTATO, 3.6), (425, 326, 42, 28, .35, MEAT, 3.0),
                  (505, 346, 38, 27, -.3, POTATO, 3.4), (290, 376, 33, 25, .2, CARROT, 2.2), (388, 370, 46, 31, .1, POTATO, 3.4),
                  (468, 382, 34, 25, -.2, CARROT, 2.2), (205, 362, 26, 20, 0, CARROT, 2.2), (548, 370, 25, 18, .2, MEAT, 2.6),
                  (345, 396, 32, 20, -.1, MEAT, 3.0), (425, 404, 28, 18, .1, CARROT, 2.2)):
        lab, alpha = lump(lab, alpha, *piece)
    for at_x, at_y in ((362, 348), (300, 350), (452, 354), (236, 370), (520, 376), (318, 402), (410, 344), (388, 402), (484, 362)):
        lab, alpha = lump(lab, alpha, at_x, at_y, 11, 9, 0, PEA, 2, .24)

    def spoon(pen, k):
        pen.line([(505 * k, 338 * k), (640 * k, 118 * k)], fill=255, width=26 * k)
        pen.ellipse([622 * k, 97 * k, 660 * k, 135 * k], fill=255)

    handle = shape(spoon)
    along_, over = ((X - 505) * 135 - (Y - 338) * 220) / 258, ((X - 505) * 220 + (Y - 338) * 135) / 258
    edge = np.clip(soften(handle, 2.2) * 3.2, 0, 1)
    light = .68 - .022 * over + .04 * MOTTLE + .06 * np.sin(over * .9 + along_ * .02)
    return blend(fill(lab, INK, edge), along(WOOD, light), handle), np.maximum(alpha, edge)


def pie():
    lab, alpha = canvas()
    x, y, wide, high = 384, 372, 268, 128
    lab, alpha = vessel(lab, alpha, x, y, wide - 22, 98, .74, 77, STEEL,
                        lambda a, d: .05 * np.sin(a * 24) - .10 * d + .02 * MOTTLE)
    lab, alpha = add(lab, alpha, oval(x, y, wide + 6, high + 6)[0], STEEL, .60 - .24 * (X - x) / wide + .03 * MOTTLE)
    around = np.arctan2((Y - y) / high, (X - x) / wide) / (2 * np.pi) * 26      # 26 pinches round the edge
    pinch = np.cos((around % 1 - .5) * 2 * np.pi)
    inside, out = oval(x, y - 6, wide - 2, high - 2)
    ridge = 26 * np.sqrt(np.clip(1 - ((out - .90) / .11) ** 2, 0, 1)) * (.72 + .28 * pinch)
    brown = .03 * MOTTLE + .02 * GRAIN
    lab, alpha = add(lab, alpha, inside + 5 * pinch, CRUST, .20 + .66 * lit(smooth(ridge, 1.4)) + brown + .05 * CLOUD)
    inside, out = oval(x, y - 22, wide - 40, high + 4)
    dome = 120 * np.sqrt(np.clip(1 - out ** 2, 0, 1)) + CLOUD * 2.5 + MOTTLE * 1.2
    lab, alpha = add(lab, alpha, inside, CRUST, .22 + .60 * lit(smooth(dome, 2)) + brown + .04 * CLOUD, 3.2)
    berries = .40 + .13 * MOTTLE + .16 * noise(np.random.RandomState(8), 4)
    for k in range(5):      # five cuts in a star, with the berries showing
        c, s = np.cos(k * 2 * np.pi / 5 - np.pi / 2), np.sin(k * 2 * np.pi / 5 - np.pi / 2)
        across, down = (X - x) / 1.72, Y - (y - 30)
        cut = (1 - np.abs((across * c + down * s - 44) / 32) ** 1.7 - np.abs((down * c - across * s) / 13) ** 1.7) * 12
        lab = blend(lab, along(CRUST, np.full_like(X, .93)), np.clip(cut + 5.5, 0, 1) * .9)
        lab = blend(lab, along(BERRY, np.full_like(X, .12)), np.clip(cut + 2, 0, 1))
        lab = blend(lab, along(BERRY, berries), np.clip(cut - 1, 0, 1))
    return lab, alpha


PICTURES = {"lotus_band": lotus_ring, "bread": bread, "stew": stew, "pie": pie}

if __name__ == "__main__":
    main(PICTURES, __doc__)
