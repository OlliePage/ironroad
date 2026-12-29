"""The first ten things of the Lowlands road, each built from nothing.

Every length is in metres. A thing's front is its +Z and its foot is at the
origin. The size each is drawn at is the scene's (`WorldThingSize`); what
matters here is that the proportions are right, because the phone scales a
model evenly to its height.
"""
from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass

import numpy as np

from .shape import Piece, pole, rock, sheet, slab, turn, unit


@dataclass(frozen=True)
class Prop:
    name: str
    #: The ids a scene asks for that this model answers.
    assets: tuple[str, ...]
    build: Callable[[], list[Piece]]
    #: The world contract's most triangles for its kind (§11.3).
    limit: int
    pixels: int = 512
    bump: float = 1.5


def cobbles(spots, paint_seed: int, height: float = 0.11, **how) -> list[Piece]:
    """Small stones half in the ground, at `(x, z, width)`."""
    out = []
    for i, (x, z, wide) in enumerate(spots):
        seed = paint_seed + i
        rng = np.random.default_rng(seed)
        stone = rock(wide, height * rng.uniform(0.85, 1.2) * wide / 0.16, wide * rng.uniform(0.75, 0.95), "stone", seed,
                     steps=2, cuts=3, square=0.45, grain=2.4, **{"calm": 0.9, "moss": 0.25, "damp": 0.3, **how})
        out.append(stone.moved(turn("y", rng.uniform(0, 360)), (x, stone.size[1] * 0.24, z)).without_buried())
    return out


# MARK: Stone

def cairn() -> list[Piece]:
    """A walker's cairn: flat stones laid in rings, a tall one on top."""
    pieces: list[Piece] = []
    rng = np.random.default_rng(12)
    y, ring = 0.0, 0
    for count, radius, wide, high in ((6, 0.285, 0.37, 0.24), (5, 0.200, 0.33, 0.20), (3, 0.125, 0.31, 0.17), (2, 0.070, 0.28, 0.13)):
        for i in range(count):
            a = 2 * np.pi * (i + 0.5 * ring + rng.uniform(-0.12, 0.12)) / count
            seed = 100 + ring * 10 + i
            stone = rock(wide * rng.uniform(0.92, 1.14), high * rng.uniform(0.92, 1.1), wide * rng.uniform(0.72, 0.9), "stone", seed,
                         steps=2, cuts=4, square=0.55, grain=1.7, calm=0.75, moss=0.40 - 0.07 * ring, pale=rng.uniform(-0.14, 0.14))
            spin = turn("z", rng.uniform(-7, 7)) @ turn("x", rng.uniform(-6, 6)) @ turn("y", -np.degrees(a) + 90 + rng.uniform(-20, 20))
            pieces.append(stone.moved(spin, (np.cos(a) * radius, y + high / 2 - 0.02, np.sin(a) * radius)))
        y += high * 0.88
        ring += 1
    top = rock(0.21, 0.36, 0.17, "stone", 151, steps=2, cuts=5, square=0.5, grain=1.7, calm=0.75, moss=0.2, pale=0.10)
    pieces.append(top.moved(turn("z", 5) @ turn("y", 25), (0.01, y + 0.15, 0)))
    return [p.without_buried(0.0) for p in pieces]


def milestone() -> list[Piece]:
    """A waymark: a round-headed stone with a hammer cut in its face."""
    half, tall, deep, edge = 0.19, 0.70, 0.075, 0.022
    arch = np.radians(np.linspace(0, 180, 8))
    outline = np.array([(-half * 1.06, -0.12), (half * 1.06, -0.12), (half, tall - half * 0.62)]
                       + [(np.cos(a) * half, tall - half * 0.62 + np.sin(a) * half * 0.62) for a in arch[1:-1]]
                       + [(-half, tall - half * 0.62)])
    middle = np.array([0, tall * 0.45])
    inner = middle + (outline - middle) * (1 - edge / half)
    rings = [np.column_stack([ring, np.full(len(ring), z)])
             for ring, z in ((inner, deep), (outline, deep - edge), (outline, -deep + edge), (inner, -deep))]
    n = len(outline)
    points = np.concatenate(rings)
    faces = []
    for r in range(3):
        for i in range(n):
            j = (i + 1) % n
            a, b, c, d = r * n + i, r * n + j, r * n + n + i, r * n + n + j
            faces += [[a, c, b], [b, c, d]]
    faces += [[0, i, i + 1] for i in range(1, n - 1)]
    faces += [[3 * n, 3 * n + i + 1, 3 * n + i] for i in range(1, n - 1)]
    faces = np.array(faces)
    faces = faces[~((points[faces][:, :, 1] <= -0.119).all(axis=1))]
    size = np.array([2 * half, 2 * tall, 2 * deep])
    body = Piece(points, faces, "stone", points.copy(), size, 210,
                 dict(grain=1.5, calm=0.85, moss=0.34, pale=0.06, carve="hammer", damp=0.8))
    lean = turn("z", -2.5) @ turn("x", -2)
    return [body.moved(lean)] + cobbles([(-0.20, 0.09, 0.16), (0.17, 0.12, 0.13), (0.21, -0.05, 0.12)], 220)


def boulder(seed: int, size, sink: float, moss: float, square: float, clefts: int, steps: int = 9, cuts: int = 7,
            by=(0, 0), spin: float = 0, detail: float = 1.0) -> Piece:
    stone = rock(*size, "stone", seed, steps=steps, cuts=cuts, square=square, clefts=clefts, lumps=0.8, spread=True, moss=moss, pale=0.10)
    stone.detail = detail
    return stone.moved(turn("y", spin), (by[0], size[1] / 2 - sink, by[1])).without_buried()


def boulder_dome() -> list[Piece]:
    return [boulder(5, (1.44, 1.10, 1.24), 0.36, 0.40, 0.22, 2, cuts=6)]


def boulder_pair() -> list[Piece]:
    return [boulder(26, (1.08, 1.26, 0.98), 0.42, 0.36, 0.22, 2, steps=8, cuts=6, by=(-0.14, -0.06), spin=20),
            boulder(33, (0.62, 0.62, 0.54), 0.22, 0.44, 0.24, 1, steps=5, cuts=4, by=(0.38, 0.26), spin=-30)]


def boulder_ledge() -> list[Piece]:
    return [boulder(44, (1.30, 1.08, 0.98), 0.32, 0.46, 0.44, 2, steps=8, cuts=8),
            boulder(47, (0.42, 0.40, 0.36), 0.14, 0.30, 0.26, 0, steps=4, cuts=4, by=(-0.52, 0.46), spin=50)]


def _course(pieces: list[Piece], x0: float, x1: float, y: float, high: float, deep: float, rng, seed: int, ends=(True, True),
            moss: float = 0.3) -> int:
    """One course of a dry-stone wall, both faces of it."""
    for face in (1, -1):
        x = x0 + rng.uniform(0, 0.04)
        while x < x1 - 0.10:
            wide = min(rng.uniform(0.24, 0.52), x1 - x)
            if x1 - (x + wide) < 0.16:
                wide = x1 - x
            seed += 1
            thick = deep * 0.56
            stone = slab(wide - 0.014, high * rng.uniform(0.92, 1.03), thick, "stone", seed, chamfer=0.030, rough=0.10,
                         block=True, rim=0.024, grain=1.6, calm=0.6, moss=moss + rng.uniform(-0.12, 0.14), pale=rng.uniform(-0.16, 0.13))
            stone = stone.moved(turn("z", rng.uniform(-1.6, 1.6)) @ turn("y", rng.uniform(-3, 3)),
                                (x + wide / 2, y + high / 2, face * (deep / 2 - thick / 2 + rng.uniform(-0.012, 0.018))))
            stone = stone.without_facing((0, 0, -face)).without_facing((0, -1, 0))
            if x > x0 + 0.1 or not ends[0]:
                stone = stone.without_facing((-1, 0, 0), 0.97)
            if x + wide < x1 - 0.1 or not ends[1]:
                stone = stone.without_facing((1, 0, 0), 0.97)
            pieces.append(stone)
            x += wide
    return seed


def _heart(x0: float, x1: float, high: float, deep: float) -> Piece:
    return slab(x1 - x0 - 0.12, high - 0.05, deep * 0.55, "dark", 1).moved(by=((x0 + x1) / 2, high / 2, 0)).without_facing((0, -1, 0))


def _cope(pieces: list[Piece], x0: float, x1: float, y: float, deep: float, rng, seed: int, lean: float = 9) -> None:
    """The stones set on edge along the top."""
    x = x0
    while x < x1 - 0.05:
        wide = rng.uniform(0.11, 0.19)
        seed += 1
        high = rng.uniform(0.17, 0.25)
        stone = slab(wide, high, deep * rng.uniform(0.86, 1.08), "stone", seed, chamfer=0.026, rough=0.09, taper=0.10, block=True,
                     rim=0.022, grain=1.7, calm=0.6, moss=rng.uniform(0.26, 0.52), pale=rng.uniform(-0.10, 0.14))
        pieces.append(stone.moved(turn("z", lean + rng.uniform(-5, 5)), (x + wide / 2, y + high / 2 - 0.02, rng.uniform(-0.015, 0.015)))
                      .without_facing((0, -1, 0)))
        x += wide + 0.004


def drystone() -> list[Piece]:
    """A length of field wall, one end of it fallen."""
    rng = np.random.default_rng(300)
    pieces: list[Piece] = []
    y, seed = 0.0, 300
    # Each course stops shorter than the one below at the fallen end.
    for high, deep, right in ((0.24, 0.62, 1.50), (0.21, 0.57, 1.40), (0.20, 0.52, 1.08), (0.18, 0.47, 0.84), (0.16, 0.43, 0.42)):
        seed = _course(pieces, -1.60, right, y, high, deep, rng, seed, moss=0.24)
        y += high
    pieces.append(_heart(-1.60, 0.45, 0.99, 0.43))
    pieces.append(_heart(0.30, 1.10, 0.64, 0.50))
    _cope(pieces, -1.60, 0.30, y, 0.42, rng, 380)
    for i, (x, z, wide, high, up) in enumerate(((1.42, 0.40, 0.36, 0.20, 0.0), (1.16, 0.50, 0.24, 0.15, 0.0), (1.52, -0.30, 0.30, 0.18, 0.0),
                                               (0.86, 0.46, 0.20, 0.13, 0.0), (1.22, 0.02, 0.32, 0.17, 0.42), (0.66, 0.05, 0.28, 0.15, 0.80))):
        stone = slab(wide, high, wide * 0.72, "stone", 400 + i, chamfer=0.03, rough=0.12, block=True, rim=0.024, grain=1.7, calm=0.6, moss=0.35)
        spin = turn("x", rng.uniform(-16, 16)) @ turn("z", rng.uniform(-14, 14)) @ turn("y", rng.uniform(0, 180))
        pieces.append(stone.moved(spin, (x, up + high * 0.42, z)).without_buried())
    return pieces


def stile() -> list[Piece]:
    """A way over a field wall: long stones left standing out of it as steps,
    and a post to hold."""
    rng = np.random.default_rng(500)
    pieces: list[Piece] = []
    y, seed = 0.0, 500
    for row, (high, deep) in enumerate(((0.23, 0.60), (0.20, 0.55), (0.19, 0.50), (0.17, 0.46))):
        seed = _course(pieces, -1.40, 1.40, y, high, deep, rng, seed, moss=0.24)
        y += high
    # The gap to step through, two courses down from the cope on either side.
    for x0, x1 in ((-1.40, -0.36), (0.36, 1.40)):
        seed = _course(pieces, x0, x1, y, 0.16, 0.42, rng, seed + 20, moss=0.24)
        pieces.append(_heart(x0, x1, y + 0.16, 0.42))
        _cope(pieces, x0, x1, y + 0.16, 0.42, rng, seed + 40, lean=9 if x0 < 0 else -9)
    pieces.append(_heart(-0.5, 0.5, y, 0.46))
    sill = slab(0.74, 0.09, 0.56, "stone", 590, chamfer=0.022, rough=0.03, block=True, grain=1.6, calm=0.65, moss=0.15, pale=0.16)
    pieces.append(sill.moved(by=(0, y + 0.045, 0)))
    for i, (x, up) in enumerate(((0.24, 0.24), (-0.04, 0.50))):
        for face in (1, -1):
            tread = slab(0.36, 0.085, 0.46, "stone", 592 + i * 2 + (face > 0), chamfer=0.020, rough=0.05, block=True, grain=1.6, calm=0.65, moss=0.12, pale=0.18)
            pieces.append(tread.moved(turn("z", rng.uniform(-2, 2)), (x * face, up, face * 0.36)).without_facing((0, 0, -face)))
    post = pole([(0, -0.02, 0), (0.01, 0.8, 0), (0.0, 1.62, 0.0)], [0.062, 0.058, 0.050], "timber", 598, sides=7, caps=(False, True))
    pieces.append(post.moved(turn("z", 2), (0.46, 0, 0.36)))
    return pieces


# MARK: Wood

def _post(high: float, thick: float, seed: int, **how) -> Piece:
    """A squared post with a weathered, sloping top."""
    post = slab(high, thick, thick, "timber", seed, chamfer=thick * 0.16, rough=0.03, block=True, damp=0.9, **how)
    return post.moved(turn("z", 90), (0, high / 2, 0)).without_facing((0, -1, 0))


def _board(a, b, high: float, thick: float, seed: int, **how) -> Piece:
    """A board from `a` to `b`, `high` across its face."""
    a, b = np.asarray(a, float), np.asarray(b, float)
    along = b - a
    long = np.linalg.norm(along)
    board = slab(long, high, thick, "timber", seed, chamfer=min(high, thick) * 0.22, rough=0.05, block=True, **how)
    x = along / long
    z = unit(np.cross(x, (0, 1, 0))) if abs(x[1]) < 0.95 else np.array([0, 0, 1.0])
    z = z if z[2] >= 0 else -z
    return board.moved(np.array([x, np.cross(z, x), z]), (a + b) / 2)


def gate() -> list[Piece]:
    """A five-barred field gate between two posts."""
    pieces = [_post(1.42, 0.19, 601, moss=0.18).moved(turn("z", 1.2), (-1.08, 0, 0)),
              _post(1.34, 0.17, 602, moss=0.14).moved(turn("z", -1.6), (1.08, 0, 0))]
    left, right = -0.93, 0.93
    for i, y in enumerate((0.24, 0.42, 0.60, 0.80, 1.04)):
        sag = 0.015 * (i % 2) - 0.03
        pieces.append(_board((left, y, 0), (right, y + sag, 0), 0.095 if i < 4 else 0.12, 0.042, 610 + i, pale=0.04 * (i % 3)))
    for i, x in enumerate((left + 0.05, right - 0.05)):
        pieces.append(_board((x, 0.15, 0.034), (x, 1.13 if i == 0 else 1.10, 0.034), 0.11, 0.045, 620 + i))
    pieces.append(_board((left + 0.10, 0.24, 0.036), (0.20, 1.00, 0.036), 0.085, 0.036, 630, pale=0.05))
    pieces.append(_board((0.22, 0.20, 0.036), (0.22, 1.06, 0.036), 0.085, 0.036, 631))
    for y in (0.36, 0.98):
        strap = slab(0.52, 0.050, 0.014, "iron", 640 + int(y * 10), chamfer=0.005, block=True)
        pieces.append(strap.moved(by=(-0.78, y, 0.068)))
        pieces.append(slab(0.06, 0.10, 0.05, "iron", 645 + int(y * 10), chamfer=0.012, block=True).moved(by=(-1.02, y, 0.085)))
    ring = [(np.cos(a) * 0.055, np.sin(a) * 0.055, 0) for a in np.linspace(0, 2 * np.pi, 9)]
    pieces.append(pole(np.array(ring) + (0.93, 0.80, 0.085), [0.011] * 9, "iron", 650, sides=4, caps=(False, False)))
    return pieces + cobbles([(-1.24, 0.12, 0.20), (-0.98, 0.17, 0.15), (-1.12, -0.17, 0.17), (1.22, 0.10, 0.18), (1.02, 0.16, 0.14),
                             (1.14, -0.15, 0.16)], 660)


def lantern() -> list[Piece]:
    """A post by the road with a lit lantern hung from its arm."""
    high, reach = 2.05, 0.36
    pieces = [_post(high, 0.115, 701, moss=0.10).moved(turn("z", 1.0))]
    arm = _board((-0.13, high - 0.17, 0), (reach + 0.06, high - 0.12, 0), 0.075, 0.07, 702, pale=0.05)
    pieces.append(arm)
    brace = pole([(0.03, high - 0.52, 0), (reach * 0.68, high - 0.17, 0)], [0.028, 0.026], "timber", 703, sides=4, caps=(False, False))
    pieces.append(brace)
    foot = high - 0.54
    pieces.append(pole([(reach, high - 0.15, 0), (reach, foot + 0.30, 0)], [0.009, 0.009], "iron", 704, sides=3, caps=(False, False)))
    # The lantern: a lit box, narrower at the foot, under a pitched cap.
    low, top, wide = foot, foot + 0.20, 0.082
    corners = [(-1, 1), (1, 1), (1, -1), (-1, -1)]
    points = [(reach + x * wide * 0.80, low, z * wide * 0.80) for x, z in corners] + [(reach + x * wide, top, z * wide) for x, z in corners]
    faces = []
    for i in range(4):
        j = (i + 1) % 4
        faces += [[i, j, 4 + j], [i, 4 + j, 4 + i]]
    for side in range(4):
        two = faces[side * 2:side * 2 + 2]
        ring = [side, (side + 1) % 4, 4 + (side + 1) % 4, 4 + side]
        flat = {ring[0]: (-0.8, -1), ring[1]: (0.8, -1), ring[2]: (1, 1), ring[3]: (-1, 1)}
        pts = np.array([points[r] for r in ring])
        loc = np.array([(flat[r][0] * wide, flat[r][1] * 0.10, 0) for r in ring])
        pane = Piece(pts, np.array([[0, 1, 2], [0, 2, 3]]), "lamplight", loc, np.array([2 * wide, 0.20, 0.001]), 710 + side,
                     dict(frame=0.016), detail=2.2)
        pieces.append(pane)
    eaves = [(reach + x * wide * 1.38, top - 0.004, z * wide * 1.38) for x, z in corners]
    peak = (reach, top + 0.115, 0)
    pieces.append(sheet(eaves + [peak], [[i, (i + 1) % 4, 4] for i in range(4)] + [[0, 2, 1], [0, 3, 2]], "iron", 720))
    return pieces + cobbles([(-0.08, 0.10, 0.15), (0.11, 0.05, 0.13), (0.02, -0.12, 0.14)], 730)


# MARK: Fire

def campfire() -> list[Piece]:
    """A ring of river stones, logs leaned together, and the fire in them."""
    rng = np.random.default_rng(800)
    pieces = []
    for i in range(10):
        a = 2 * np.pi * (i + rng.uniform(-0.12, 0.12)) / 10
        wide = rng.uniform(0.17, 0.23)
        stone = rock(wide, wide * 0.78, wide * 0.80, "stone", 810 + i, steps=2, cuts=2, square=0.42, grain=2.2, calm=0.95, moss=0.0,
                     pale=rng.uniform(-0.10, 0.10), damp=0.35, soot=True)
        pieces.append(stone.moved(turn("y", np.degrees(-a) + 90), (np.cos(a) * 0.335, wide * 0.24, np.sin(a) * 0.335)).without_buried())
    ash = [(0, 0.035, 0)] + [(np.cos(a) * 0.29, 0.012, np.sin(a) * 0.29) for a in np.linspace(0, 2 * np.pi, 9)[:-1]]
    pieces.append(sheet(ash, [[0, 1 + (i + 1) % 8, 1 + i] for i in range(8)], "ash", 830))
    for i in range(6):
        a = 2 * np.pi * (i + 0.3 + rng.uniform(-0.14, 0.14)) / 6
        out, tip = rng.uniform(0.24, 0.29), rng.uniform(0.33, 0.43)
        over = np.array([np.cos(a + 2.7), 0, np.sin(a + 2.7)]) * 0.05
        foot = np.array([np.cos(a) * out, 0.045, np.sin(a) * out])
        pieces.append(pole([foot, over + (0, tip, 0)], [0.041, 0.031], "charred", 840 + i, sides=5, caps=(True, False)))
    for i, (x, z, wide, tall, lean, cool) in enumerate(((0.0, 0.0, 0.125, 0.70, 0.02, 0.0), (0.095, 0.06, 0.080, 0.46, 0.05, 0.12),
                                                        (-0.095, 0.045, 0.085, 0.52, -0.05, 0.10), (0.03, -0.10, 0.075, 0.42, 0.03, 0.14),
                                                        (-0.03, 0.12, 0.065, 0.34, -0.02, 0.10))):
        up = np.linspace(0, 1, 5)
        path = np.column_stack([x + lean * up * 1.6 + 0.030 * np.sin(up * 7 + i * 2), 0.10 + up * tall, z + 0.022 * np.sin(up * 6 + i)])
        thick = wide * np.array([0.72, 1.0, 0.66, 0.30, 0.012])
        tongue = pole(path, thick, "flame", 850 + i, sides=5, caps=(False, False), cool=cool)
        tongue.local = np.column_stack([tongue.points[:, 0] - x, tongue.points[:, 1] - 0.10 - tall / 2, tongue.points[:, 2] - z])
        tongue.size = np.array([2 * wide, tall, 2 * wide])
        pieces.append(tongue)
    return pieces


# MARK: Trees

def bough(long: float, wide: float, droop: float, lift: float, seed: int, teeth: int = 4, **how) -> Piece:
    """One bough of a spruce, running out along +X from the trunk: a drooping
    fan, highest along its middle, with a ragged edge. Its many small twigs are
    painted on it (`needles`), which is where the detail is."""
    rng = np.random.default_rng(seed)
    fall = lambda s: -droop * long * s ** 1.25 + lift * long * s ** 3.5
    half = lambda s: wide / 2 * np.interp(s, (0, 0.18, 0.45, 0.72, 0.90, 1.0), (0.30, 0.80, 1.0, 0.80, 0.42, 0.04))
    at = lambda s, v: (s * long, fall(s) - 0.42 * abs(v), v)
    points = [at(s, 0.0) for s in (0.0, 0.36, 0.70, 1.0)]
    faces = []
    for way in (1, -1):
        edge = [(0.02, 0.30)]
        for k in range(teeth):
            s = 0.16 + 0.70 * (k + 0.5) / teeth
            edge.append((s + 0.11 + rng.uniform(-0.03, 0.03), rng.uniform(0.98, 1.28)))
            if k < teeth - 1:
                edge.append((s + 0.10 + rng.uniform(-0.02, 0.02), rng.uniform(0.46, 0.62)))
        first = len(points)
        points += [at(min(s, 0.91), way * half(min(s, 0.91)) * min(v, 1.0 if s > 0.85 else 9)) for s, v in edge]
        # Up the edge and up the middle together, whichever is behind.
        i, j = 0, 0
        while i < len(edge) - 1 or j < 3:
            ahead = edge[i + 1][0] if i < len(edge) - 1 else 9
            if j < 3 and (0.36, 0.70, 1.0)[j] <= ahead:
                faces.append((j, first + i, j + 1))
                j += 1
            else:
                faces.append((j, first + i, first + i + 1))
                i += 1
    points, faces = np.array(points), np.array(faces)
    area = np.cross(points[faces[:, 1]] - points[faces[:, 0]], points[faces[:, 2]] - points[faces[:, 0]])
    faces[area[:, 1] < 0] = faces[area[:, 1] < 0][:, ::-1]
    local = np.column_stack([points[:, 0], points[:, 2], half(points[:, 0] / long)])
    piece = Piece(points, faces, "needles", local, np.array([long, wide, 1.0]), seed, how)
    piece.flat, piece.charts = local[faces][:, :, :2], np.zeros(len(faces), int)
    return piece


def spruce(seed: int, tall: float, reach: float, rows: int, lowest: float, full: float, most: int, bend: float = 0.0) -> list[Piece]:
    """A moor spruce. `full` rounds out its sides; `most` is the boughs in its lowest row."""
    rng = np.random.default_rng(seed)
    lean = lambda y: bend * (y / tall) ** 2
    pieces = [pole([(0, -0.02, 0), (lean(tall * 0.3), tall * 0.3, 0)], [0.075, 0.055], "bark", seed, sides=6, caps=(False, False))]
    # The dark inside of the tree, which its boughs stand out of.
    heights = np.array([lowest - 0.05, lowest + 0.25, tall * 0.55, tall * 0.95])
    girth = reach * np.array([0.22, 0.44, 0.22, 0.012])
    pieces.append(pole([(lean(y), y, 0) for y in heights], girth, "thicket", seed + 3, sides=7, caps=(False, False)))
    boughs = []
    for row in range(rows):
        s = row / (rows - 1)
        y = lowest + (tall - 0.17 - lowest) * s ** 0.90
        long = reach * ((1 - s) ** full) + 0.15
        count = int(round(most + (5 - most) * s ** 0.8))
        start = rng.uniform(0, 360)
        for i in range(count):
            size = long * rng.uniform(0.82, 1.14)
            piece = bough(size, 0.40 * size + 0.13, 0.62 - 0.42 * s + rng.uniform(-0.08, 0.08), 0.16, seed * 100 + row * 20 + i,
                          teeth=4 if s < 0.5 else 3 if s < 0.8 else 2, pale=0.07 * s + rng.uniform(-0.06, 0.06))
            spin = turn("x", rng.uniform(-9, 9)) @ turn("y", start + 360 * (i + rng.uniform(-0.18, 0.18)) / count)
            boughs.append(piece.moved(spin, (lean(y), y + rng.uniform(-0.07, 0.07) * (1 - s), 0)))
    top = pole([(lean(tall), tall - 0.30, 0), (lean(tall), tall, 0)], [0.026, 0.005], "thicket", seed + 7, sides=4, caps=(False, False), pale=0.35)
    # Lit as one soft cone, so that boughs read as a tree and not as blades.
    for piece in boughs:
        own = piece.smooth()
        away = piece.points - np.column_stack([lean(piece.points[:, 1]), 0 * piece.points[:, 1], 0 * piece.points[:, 1]])
        cone = unit(np.column_stack([away[:, 0], np.full(len(away), 0.50 * reach), away[:, 2]]))
        piece.normals = unit(own * 0.45 + cone * 0.70)
    return pieces + boughs + [top]


# Both spruces are a first version, to be made again (AD-062): their boughs end
# in points where the approved picture's end in soft, blunt twigs.
def spruce_full() -> list[Piece]:
    return spruce(9, 3.2, 0.92, 10, 0.50, 0.88, 11)


def spruce_wind() -> list[Piece]:
    """Thinner, and leaning from the moor's wind."""
    return spruce(17, 3.2, 0.72, 10, 0.70, 0.98, 10, bend=0.26)


# MARK: The bothy

def _wall(points, across, seed: int, **how) -> Piece:
    """A flat stretch of rubble wall: its corners, anticlockwise from outside,
    and the way that runs along it."""
    points = np.asarray(points, float)
    along = unit(np.asarray(across, float))
    out = unit(np.cross(points[1] - points[0], points[2] - points[0]))
    local = np.column_stack([points @ along, points[:, 1], points @ out])
    faces = [[0, i, i + 1] for i in range(1, len(points) - 1)]
    piece = sheet(points, faces, "rubble", seed, local=local, **how)
    piece.normals = np.tile(out, (len(points), 1))
    return piece


def bothy() -> list[Piece]:
    """A shepherd's hut: rubble walls, big corner stones, a sagging slate roof
    grown with moss, one chimney, and a light left on."""
    rng = np.random.default_rng(900)
    half, deep, eaves, ridge = 1.42, 1.02, 1.58, 2.46
    pieces: list[Piece] = []
    # Walls lean in a little as they rise.
    b = 0.05
    foot = {(x, z): (x * half, -0.02, z * deep) for x in (-1, 1) for z in (-1, 1)}
    head = {(x, z): (x * (half - b), eaves, z * (deep - b)) for x in (-1, 1) for z in (-1, 1)}
    top = {x: (x * (half - b), ridge - 0.02, 0) for x in (-1, 1)}
    pieces.append(_wall([foot[-1, 1], foot[1, 1], head[1, 1], head[-1, 1]], (1, 0, 0), 901))
    pieces.append(_wall([foot[1, -1], foot[-1, -1], head[-1, -1], head[1, -1]], (-1, 0, 0), 902))
    pieces.append(_wall([foot[1, 1], foot[1, -1], head[1, -1], top[1], head[1, 1]], (0, 0, -1), 903))
    pieces.append(_wall([foot[-1, -1], foot[-1, 1], head[-1, 1], top[-1], head[-1, -1]], (0, 0, 1), 904))
    # Corner stones, laid long and short by turns.
    seed = 910
    for sx in (-1, 1):
        for sz in (-1, 1):
            y, row = 0.0, 0
            while y < eaves - 0.12:
                high = rng.uniform(0.20, 0.27)
                long, short = (0.42, 0.25) if (row + (sx * sz > 0)) % 2 else (0.25, 0.42)
                in_ = b * (y / eaves)
                seed += 1
                stone = slab(long, high - 0.012, short, "stone", seed, chamfer=0.026, rough=0.05, block=True, rim=0.022, grain=1.6, calm=0.65,
                             moss=0.22, pale=rng.uniform(-0.04, 0.16), damp=0.8)
                at = (sx * (half - in_ - long / 2 + 0.030), y + high / 2, sz * (deep - in_ - short / 2 + 0.030))
                pieces.append(stone.moved(by=at).without_facing((-sx, 0, 0), 0.9).without_facing((0, 0, -sz), 0.9))
                y += high
                row += 1
    # The door, set back under a long lintel, and one small window.
    face = lambda y: deep - b * y / eaves
    door = -0.30
    pieces.append(slab(0.66, 1.26, 0.03, "dark", 960).moved(by=(door, 0.62, face(0.6) + 0.004)).without_facing((0, 0, -1)))
    for i in range(4):
        x = door - 0.225 + i * 0.150
        pieces.append(_board((x, 0.03, face(0) + 0.030), (x, 1.20 + 0.012 * (i % 2), face(1.2) + 0.030), 0.142, 0.035, 961 + i,
                             pale=0.06 * (i % 2)).without_facing((0, 0, -1)))
    for y in (0.30, 0.92):
        pieces.append(slab(0.54, 0.045, 0.014, "iron", 966 + int(y * 10), chamfer=0.005, block=True).moved(by=(door - 0.01, y, face(y) + 0.056)))
    pieces.append(slab(0.045, 0.045, 0.05, "iron", 969, chamfer=0.012, block=True).moved(by=(door + 0.20, 0.62, face(0.62) + 0.07)))
    pieces.append(slab(0.98, 0.17, 0.20, "stone", 970, chamfer=0.025, rough=0.05, block=True, grain=1.6, calm=0.65, moss=0.1, pale=0.16)
                  .moved(by=(door, 1.32, face(1.3) - 0.02)))
    pieces.append(slab(0.80, 0.07, 0.30, "stone", 971, chamfer=0.02, rough=0.05, block=True, grain=1.6, calm=0.65, moss=0.1, pale=0.14)
                  .moved(by=(door, 0.03, deep + 0.08)))
    glass = sheet([(0.44, 0.72, 0), (0.86, 0.72, 0), (0.86, 1.10, 0), (0.44, 1.10, 0)], [[0, 1, 2], [0, 2, 3]], "lamplight", 972,
                  local=[(-0.21, -0.19, 0), (0.21, -0.19, 0), (0.21, 0.19, 0), (-0.21, 0.19, 0)], frame=0.040)
    pieces.append(glass.moved(by=(0, 0, face(0.9) + 0.012)))
    pieces.append(slab(0.62, 0.13, 0.17, "stone", 973, chamfer=0.022, rough=0.05, block=True, grain=1.6, calm=0.65, moss=0.1, pale=0.16)
                  .moved(by=(0.65, 1.17, face(1.17) - 0.02)))
    pieces.append(slab(0.58, 0.08, 0.19, "stone", 974, chamfer=0.020, rough=0.05, block=True, grain=1.6, calm=0.65, moss=0.2, pale=0.16)
                  .moved(by=(0.65, 0.68, face(0.68) + 0.01)))
    # The roof: rows of slates, each lying on the one below, and a sag between the gables.
    over, rows, wide = 0.17, 8, half + 0.12
    sag = lambda x: -0.055 * (1 - (x / wide) ** 2)
    slope = np.array([0, ridge - eaves, -(deep - b)])
    for side in (1, -1):
        for row in range(rows):
            low, high_ = (row - 0.55) / (rows - 0.55), (row + 1) / (rows - 0.55)
            x, k = -wide - rng.uniform(0, 0.1), 0
            while x < wide - 0.02:
                step_ = min(rng.uniform(0.24, 0.40), wide + 0.03 - x)
                if wide - (x + step_) < 0.12:
                    step_ = wide + 0.03 - x
                x0, x1 = max(x, -wide - 0.03), x + step_ - 0.010
                drop = rng.uniform(-0.020, 0.022)
                lift = 0.040 + rng.uniform(-0.006, 0.012)
                corner = []
                for s, up in ((low + drop, lift), (high_, 0.004)):
                    for xx in (x0, x1):
                        p = np.array([xx, eaves + 0.03, deep - b]) + slope * s + (0, sag(xx) * (0.4 + 0.6 * max(s, 0)) + up, 0)
                        corner.append(p)
                a, b_, c, d = corner
                under = np.array([0, -0.040, -0.012])
                points = np.array([a, b_, d, c, a + under, b_ + under])
                faces = np.array([[0, 1, 2], [0, 2, 3], [4, 5, 1], [4, 1, 0]])
                if side < 0:
                    points[:, 2] *= -1
                    faces = faces[:, ::-1]
                size = np.array([x1 - x0, 0.03, np.linalg.norm(c - a)])
                along = np.linalg.norm(points - (a if side > 0 else a * (1, 1, -1)), axis=1)
                local = np.column_stack([points[:, 0] - (x0 + x1) / 2, np.where(np.arange(6) < 4, 0.015, -0.015),
                                         np.where(np.arange(6) < 4, np.where(np.isin(np.arange(6), (0, 1)), size[2] / 2, -size[2] / 2), size[2] / 2)])
                seed += 1
                piece = Piece(points, faces, "slate", local, size, seed, dict(moss=0.30 + 0.05 * (rows - row) + 0.12 * (side < 0),
                              pale=rng.uniform(-0.20, 0.20), block=True))
                # Each slate is lit flat: top and edge do not round into one another.
                corners = points[faces].reshape(-1, 3)
                flat_n = np.repeat(unit(np.cross(points[faces[:, 1]] - points[faces[:, 0]], points[faces[:, 2]] - points[faces[:, 0]])), 3, axis=0)
                piece = Piece(corners, np.arange(12).reshape(4, 3), "slate", local[faces].reshape(-1, 3), size, seed, piece.how, flat_n)
                pieces.append(piece)
                x += step_
                k += 1
    for i in range(9):
        x = -wide + (i + 0.5) * 2 * wide / 9
        cap = slab(2 * wide / 9 + 0.02, 0.085, 0.24, "stone", 1500 + i, chamfer=0.024, rough=0.07, block=True, rim=0.02, grain=1.7, calm=0.6,
                   moss=rng.uniform(0.3, 0.6))
        pieces.append(cap.moved(turn("z", rng.uniform(-2, 2)), (x, ridge + 0.075 + sag(x), 0)).without_facing((0, -1, 0)))
    # The chimney on the right gable.
    cx, low, up = half - 0.30, 2.12, 2.98
    stack = [(-0.21, 0.25), (0.21, 0.25), (0.21, -0.25), (-0.21, -0.25)]
    for i in range(4):
        (x0, z0), (x1, z1) = stack[i], stack[(i + 1) % 4]
        pieces.append(_wall([(cx + x0, low, z0), (cx + x1, low, z1), (cx + x1 * 0.94, up, z1 * 0.94), (cx + x0 * 0.94, up, z0 * 0.94)],
                            (x1 - x0, 0, z1 - z0), 1520 + i, pale=0.05))
    pieces.append(slab(0.54, 0.09, 0.62, "stone", 1530, chamfer=0.022, rough=0.03, block=True, grain=1.6, calm=0.65, moss=0.42).moved(by=(cx, up + 0.03, 0)))
    pieces.append(pole([(cx, up + 0.07, 0), (cx, up + 0.27, 0)], [0.105, 0.085], "clay", 1531, sides=7, caps=(False, True)))
    return pieces + cobbles([(-1.50, 0.80, 0.26), (-1.36, 1.12, 0.20), (1.46, 1.06, 0.24), (1.56, 0.70, 0.18), (0.42, 1.14, 0.16)], 1540)


# MARK: Growth

def _blade(foot, way: float, high: float, reach: float, wide: float, paint: str, seed: int, **how) -> Piece:
    """A blade of three thin sides, so that it can be seen from anywhere."""
    out = np.array([np.cos(way), 0.0, np.sin(way)])
    ring = [np.asarray(foot, float) + wide / 2 * np.array([np.cos(way + a), 0, np.sin(way + a)]) for a in np.radians((60, 180, 300))]
    points = np.array(ring + [np.asarray(foot, float) + out * reach + (0, high, 0)])
    faces = np.array([[1, 0, 3], [2, 1, 3], [0, 2, 3]])
    local = np.array([(0, -1, 0), (0, 0, 1), (0, 1, 0), (1, 0, 0)], float)
    piece = Piece(points, faces, paint, local, np.array([1.0, 2.0, 1.0]), seed, how)
    lit = unit(out * 0.5 + (0, 1, 0))
    piece.normals = np.tile(lit, (4, 1))
    flat = np.array([[(0, 0), (0, wide), (high, wide / 2)]] * 3)
    piece.flat, piece.charts = flat, np.arange(3)
    return piece


def grass(look: int) -> list[Piece]:
    """A tuft of eight blades, a metre tall as made."""
    rng = np.random.default_rng(1600 + look)
    pieces = []
    for i in range(8):
        a = 2 * np.pi * (i + rng.uniform(-0.3, 0.3)) / 8
        out = rng.uniform(0.02, 0.10)
        high = 1.0 if i == 0 else rng.uniform(0.55, 0.95)
        pieces.append(_blade((np.cos(a) * out, -0.02, np.sin(a) * out), a, high, rng.uniform(0.24, 0.72) * (1.25 - 0.5 * high), 0.15, "blade",
                             1600 + look * 10 + i, dry=(0.15, 0.45, 0.75)[look]))
    return pieces


def flower(look: int) -> list[Piece]:
    """Four blades and four heads: yellow, white and heather."""
    rng = np.random.default_rng(1700 + look)
    pieces = []
    for i in range(4):
        a = 2 * np.pi * (i + rng.uniform(-0.25, 0.25)) / 4
        high, lean = (0.94 if i == 0 else rng.uniform(0.58, 0.86)), rng.uniform(0.10, 0.34)
        pieces.append(_blade((0, -0.02, 0), a, high, lean, 0.055, "blade", 1700 + look * 10 + i, dry=0.2))
        top = np.array([np.cos(a) * lean, high, np.sin(a) * lean])
        size, tall = ((0.115, 0.07), (0.100, 0.06), (0.060, 0.26))[look]
        ring = [top + (np.cos(t) * size, -tall * 0.75, np.sin(t) * size) for t in np.radians((20, 140, 260))]
        head = sheet(ring + [top + (0, tall * 0.25, 0)], [[1, 0, 3], [2, 1, 3], [0, 2, 3]], "petals", 1750 + look * 10 + i, look=look)
        head.normals = np.tile((0.0, 1.0, 0.0), (4, 1))
        pieces.append(head)
    return pieces


def shrub(look: int) -> list[Piece]:
    """A low bush: six sprigs from one root, the inner ones tallest, each with
    two sides so that none is missing from any direction."""
    rng = np.random.default_rng(1800 + look)
    pieces = []
    for i in range(6):
        a = 2 * np.pi * (i * 0.382 + rng.uniform(-0.06, 0.06))
        away = np.sqrt((i + 0.4) / 6)
        out, side = np.array([np.cos(a), 0, np.sin(a)]), np.array([-np.sin(a), 0, np.cos(a)])
        high, reach, wide = 1.0 - 0.52 * away ** 2 + (rng.uniform(-0.10, 0.06) if i else 0), 0.10 + 0.52 * away, rng.uniform(0.18, 0.25)
        at = lambda up, across: out * (0.03 + reach * up ** 1.3) + side * wide * across + np.array([0, high * up - 0.02, 0])
        piece = sheet([at(0.0, 0.0), at(0.52, 1.0), at(1.0, 0.1), at(0.60, -1.0)], [[0, 1, 2], [0, 2, 3], [0, 2, 1], [0, 3, 2]], "leaves", 1800 + look * 20 + i, look=look)
        piece.normals = np.tile(unit(out * 0.5 + (0, 1, 0)), (4, 1))
        pieces.append(piece)
    return pieces


def pebble(look: int) -> list[Piece]:
    """A stone on the road."""
    stone = rock((1.5, 1.7, 1.35)[look], 1.15, (1.2, 1.1, 1.3)[look], "stone", 1900 + look, steps=1, cuts=2, square=0.5, lumps=0.6,
                 grain=0.34, calm=0.9, moss=0.0, damp=0.0, pale=(0.0, 0.20, -0.14)[look])
    return [stone.moved(turn("y", 40 * look), (0, 0.42, 0))]


# MARK: The set

PROPS = [
    Prop("cairn", ("cairn",), cairn, 600),
    Prop("milestone", ("trailStone", "marker_moor_01", "marker_moor_02"), milestone, 200, pixels=256),
    Prop("campfire", ("fire",), campfire, 600),
    Prop("field_gate", ("gate",), gate, 3_000),
    Prop("stile", ("ruin_moor_03",), stile, 4_000, pixels=768),
    Prop("drystone_wall", ("ruin_moor_02",), drystone, 4_000, pixels=768),
    Prop("bothy", ("ruin_moor_01",), bothy, 4_000, pixels=1024),
    Prop("lantern_post", ("marker_moor_03",), lantern, 200),
    Prop("spruce_full", ("tree_moor_01", "tree_moor_03"), spruce_full, 1_500, pixels=1024, bump=1.0),
    Prop("spruce_wind", ("tree_moor_02",), spruce_wind, 1_500, pixels=1024, bump=1.0),
    Prop("boulder_dome", ("rock_moor_01",), boulder_dome, 800, bump=2.6),
    Prop("boulder_pair", ("rock_moor_02",), boulder_pair, 800, bump=2.6),
    Prop("boulder_ledge", ("rock_moor_03",), boulder_ledge, 800, bump=2.6),
]

#: What grows on the land and lies on the road: thousands of each, so very little of it.
GROWTH = [
    Prop(f"{kind}_{look}", (f"{kind}_{look}",), lambda shape=shape, look=look: shape(look), 24, pixels=pixels, bump=1.0)
    for kind, shape, pixels in (("grass", grass, 64), ("flower", flower, 64), ("shrub", shrub, 128), ("pebble", pebble, 32))
    for look in range(3)
]
