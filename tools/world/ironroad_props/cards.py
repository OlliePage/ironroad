"""Grass, flowers, shrubs, fire and the boughs of spruces.

Grass and flowers, of which there are thousands, are solid blades, and a flame
is three closed shells. The rest is
painted on see-through cards: a shrub is two that cross at the root, each cut
close round what is painted on it and drawn once for both its sides. The phone throws away every pixel under the
mask's half (`CustomMaterial.opacityThreshold`), so nothing has to be sorted and
nothing is blended; but it has to look at each one first, which is why a card
has as little empty round its edge as five corners can manage.
"""
from __future__ import annotations

import numpy as np

from . import raster
from .bake import Model
from .paint import linear, screen, tint
from .shape import unit

SIDE = 128        # pixels across one card
FINE = 4          # painted this much larger, then shrunk
WIDE = 1.3        # a card's width; its height is 1


class Card:
    """A sheet to paint on. Across runs from -0.5 to 0.5 of the width and up
    from 0 to 1, whatever is painted last on top."""

    def __init__(self, side: int = SIDE, wide: float = WIDE):
        self.side, self.wide = side, wide
        size = side * FINE
        self.colour, self.there = np.zeros((size, size, 3)), np.zeros((size, size), bool)

    def stroke(self, line: np.ndarray, wide: np.ndarray, colours: np.ndarray, round_: float = 0.35) -> None:
        """A tapering stroke along `line`, lit along its middle."""
        size = self.side * FINE
        flat = np.column_stack([(line[:, 0] / self.wide + 0.5) * size, (1 - line[:, 1]) * size])
        half = np.maximum(wide * size / 2, 0.8)
        for i in range(len(flat) - 1):
            a, b = flat[i], flat[i + 1]
            reach = max(half[i], half[i + 1]) + 1
            x0, y0 = np.maximum(np.floor(np.minimum(a, b) - reach).astype(int), 0)
            x1, y1 = np.minimum(np.ceil(np.maximum(a, b) + reach).astype(int), size)
            if x1 <= x0 or y1 <= y0:
                continue
            y, x = np.mgrid[y0:y1, x0:x1] + 0.5
            way = b - a
            t = np.clip(((x - a[0]) * way[0] + (y - a[1]) * way[1]) / max(way @ way, 1e-6), 0, 1)
            off = np.hypot(x - a[0] - t * way[0], y - a[1] - t * way[1]) / (half[i] + (half[i + 1] - half[i]) * t)
            on = off <= 1
            shade = (1 + round_ * (0.5 - off * off))[..., None]
            self.colour[y0:y1, x0:x1][on] = ((colours[i] + (colours[i + 1] - colours[i]) * t[..., None]) * shade)[on]
            self.there[y0:y1, x0:x1] |= on

    def dot(self, at, wide: float, colour, squash: float = 0.8) -> None:
        size = self.side * FINE
        x_, y_ = (at[0] / self.wide + 0.5) * size, (1 - at[1]) * size
        r = max(wide * size / 2, 1.0)
        x0, y0 = max(int(x_ - r - 1), 0), max(int(y_ - r - 1), 0)
        x1, y1 = min(int(x_ + r + 2), size), min(int(y_ + r + 2), size)
        if x1 <= x0 or y1 <= y0:
            return
        y, x = np.mgrid[y0:y1, x0:x1] + 0.5
        off = np.hypot((x - x_) / r, (y - y_) / (r * squash))
        on = off <= 1
        # Lit from above.
        self.colour[y0:y1, x0:x1][on] = (np.asarray(colour) * (1.12 - 0.5 * np.clip((y - y_) / r + 0.4 * off, -0.4, 1))[..., None])[on]
        self.there[y0:y1, x0:x1] |= on

    def small(self) -> tuple[np.ndarray, np.ndarray]:
        size = self.side
        there = self.there.reshape(size, FINE, size, FINE).astype(float)
        share = there.mean(axis=(1, 3))
        colour = (self.colour * self.there[..., None]).reshape(size, FINE, size, FINE, 3).mean(axis=(1, 3)) / np.maximum(share, 1e-6)[..., None]
        # The colour runs on past the edge, so that none of the empty part shows.
        colour = raster.spread(colour, share > 0, 24)
        # Thin blades must not vanish where the picture is drawn small.
        return colour, np.clip(share * 1.7, 0, 1)


def _bend(rng, foot: float, high: float, lean: float, steps: int = 5) -> np.ndarray:
    t = np.linspace(0, 1, steps)
    return np.column_stack([foot + lean * t ** 1.8, high * (t - 0.10 * abs(lean) * t ** 3)])


def tuft(kind: str, look: int) -> Model:
    """Grass, or grass with flowers over it: every blade a triangle of its own,
    solid, so the phone draws only the one in front and smooths its edges."""
    rng = np.random.default_rng((1600 if kind == "grass" else 1700) + look)
    side, wide = 64, 8
    skin = np.zeros((side, side, 3))
    up = np.linspace(1, 0, side)
    ramps = ((0x10140B, 0x36401F, 0x626B34, 0x959450), (0x16170C, 0x474423, 0x7C713C, 0xB3A05E), (0x211A0F, 0x5C4929, 0xA08250, 0xDCBC84))
    for c in range(6):
        ramp_ = np.array([tint(v) for v in ramps[c // 2]]) * (0.82, 1.12)[c % 2]
        skin[:, c * wide:(c + 1) * wide] = np.stack([np.interp(up, (0, 0.30, 0.70, 1), ramp_[:, k]) for k in range(3)], axis=1)[:, None]
    petals = [tint(v) for v in ((0xB07A1C, 0xFFD052), (0xA99B82, 0xFFF8EA), (0x5A3A5E, 0xBE90B6))[look]]
    skin[:, 6 * wide:] = (petals[0] + (petals[1] - petals[0]) * up[:, None])[:, None]
    points, normals, uv = [], [], []

    def face(corners, normal, places):
        points.append(corners)
        normals.append(np.tile(unit(np.asarray(normal, float)), (3, 1)))
        uv.append(np.array(places) / side)
    dry, many = (0.10, 0.24, 0.46)[look], 10 if kind == "grass" else 7
    for i in range(many):
        a = np.radians(137.5 * i + rng.uniform(-25, 25))
        out, far = np.array([np.cos(a), 0, np.sin(a)]), ((i + 0.4) / many) ** 0.5
        foot = out * 0.17 * far + (0, -0.03, 0)
        high = rng.uniform(0.62, 1.0) * (1 - 0.30 * far) if i else 1.0
        tip = foot + out * high * (0.10 + 0.55 * far) * rng.uniform(0.6, 1.3) + (0, high, 0)
        b = a + np.pi / 2 + rng.uniform(-0.7, 0.7)
        half = np.array([np.cos(b), 0, np.sin(b)]) * rng.uniform(0.042, 0.068)
        c = 4 + rng.integers(2) if rng.random() < dry else rng.integers(4)
        face(np.array([foot - half, foot + half, tip]), out * 0.45 * far + (0, 1, 0), [(c * wide + 1, side - 1), (c * wide + wide - 1, side - 1), ((c + 0.5) * wide, 1)])
    for i in range(5 if kind == "flower" else 0):
        a, far = np.radians(137.5 * i + 40 + rng.uniform(-30, 30)), 0.08 + 0.30 * ((i + 0.3) / 5) ** 0.5
        at = np.array([np.cos(a) * far, rng.uniform(0.70, 0.96) - 0.35 * far, np.sin(a) * far])
        b, size = rng.uniform(0, np.pi), rng.uniform(0.032, 0.050)
        x, z = np.array([np.cos(b), 0.15, np.sin(b)]) * size, np.array([-np.sin(b), 0.10, np.cos(b)]) * size
        if look == 2:         # Heather: a spike of small bells, not a round head.
            x, z = x * 0.75, np.array([rng.uniform(-0.03, 0.03), 0.13, rng.uniform(-0.03, 0.03)])
        spots = [(6.2 * wide, side - 2), (7 * wide, side / 2), (7 * wide, 2), (7.8 * wide, side / 2)]
        four = [at - z, at + x, at + z, at - x]
        for three in ((0, 1, 2), (0, 2, 3)):
            face(np.array([four[k] for k in three]), (0.2 * np.cos(a), 1, 0.2 * np.sin(a)), [spots[k] for k in three])
    points = np.array(points)
    points[..., 1] /= points[..., 1].max()
    skin = np.round(np.clip(screen(skin), 0, 1) * 255).astype(np.uint8)
    return Model(f"{kind}_{look}", points, np.array(normals), np.array(uv), skin, np.zeros(len(points), bool))


def shrub_card(rng, look: int) -> Card:
    card = Card()
    leaf = np.array([tint(c) for c in ((0x0E130A, 0x29331A, 0x55602F, 0x8E8A49), (0x12160B, 0x33381D, 0x626434, 0xA0924E), (0x10140B, 0x2E351C, 0x5A5F31, 0x948A49))[look]])
    turned = [tint(c) for c in ((0xC98A1E, 0xF0BE3C), (0xD8C8A0, 0xFFF6E0), (0x5E3C58, 0x94688A))[look]]
    for i in range(26):
        back = 1 - i / 26
        foot = rng.normal(0, 0.10)
        tall = (0.42 + 0.55 * back ** 0.8) * rng.uniform(0.82, 1.02)
        lean = np.clip(rng.normal(0, 0.30) + foot, -0.56 - foot, 0.56 - foot)
        line = _bend(rng, foot, min(tall, 0.96) * (1 - 0.35 * lean ** 2), lean, 9)
        dim = rng.uniform(0.75, 1.1) * (0.55 + 0.45 * (1 - back))
        card.stroke(line, np.full(9, 0.013), np.tile(leaf[1] * dim, (9, 1)))
        # Leaves up both sides of the sprig, smaller towards its end.
        for k in range(3, 19):
            t = k / 19
            at = np.array([np.interp(t, np.linspace(0, 1, 9), line[:, j]) for j in (0, 1)])
            side = 1 if k % 2 else -1
            long = 0.105 * (1.12 - 0.62 * t) * rng.uniform(0.8, 1.2)
            end = at + (side * long * 0.80, long * 0.62)
            light = np.clip(0.25 + 0.55 * t + rng.uniform(-0.12, 0.16), 0, 1) * 3
            tone = leaf[int(light)] + (leaf[min(int(light) + 1, 3)] - leaf[int(light)]) * (light % 1)
            card.stroke(np.array([at, (at + end) / 2 + (0, 0.008), end]), np.array([0.012, 0.042, 0.010]) * (1.15 - 0.45 * t), np.stack([tone * 0.7, tone, tone * 1.15]) * dim)
        if rng.random() < (0.85, 0.45, 0.30)[look]:
            for _ in range(5):
                t = rng.uniform(0.70, 1.0)
                at = np.array([np.interp(t, np.linspace(0, 1, 9), line[:, j]) for j in (0, 1)])
                card.dot(at + (rng.uniform(-0.035, 0.035), rng.uniform(-0.01, 0.03)), rng.uniform(0.026, 0.044), turned[rng.integers(2)])
    return card


def hull(there: np.ndarray, corners: int = 5) -> np.ndarray:
    """The smallest outline found of at most so many corners round all that is
    painted, in pixels, inside the card."""
    y, x = np.nonzero(there)
    dots = np.unique(np.concatenate([np.column_stack([x + a, y + b]) for a in (0, 1) for b in (0, 1)]), axis=0).astype(float)
    turn_ = lambda o, a, b: (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])

    def half(points):
        out: list = []
        for p in points:
            while len(out) > 1 and turn_(out[-2], out[-1], p) <= 0:
                out.pop()
            out.append(p)
        return out[:-1]
    ring = half(dots) + half(dots[::-1])
    while len(ring) > corners:
        best = None
        for i in range(len(ring)):
            a, b, c, d = (ring[(i + k) % len(ring)] for k in (-1, 0, 1, 2))
            # The edge from b to c goes, and its two neighbours run on until they meet.
            u, v = b - a, c - d
            cross = u[0] * v[1] - u[1] * v[0]
            if abs(cross) < 1e-9:
                continue
            t = ((c - b)[0] * v[1] - (c - b)[1] * v[0]) / cross
            meet = b + u * t
            if t < 0 or (meet < 0).any() or (meet > len(there)).any():
                continue
            more = abs(turn_(b, meet, c))
            if best is None or more < best[0]:
                best = (more, i, meet)
        if best is None:
            break
        _, i, meet = best
        after = (i + 1) % len(ring)
        ring[i] = meet
        ring.pop(after)
    return np.array(ring)


def _dusk(colour: np.ndarray, root: float = 0.42) -> np.ndarray:
    """Dark at the root, where a tuft shades itself, and warm at the tips."""
    up = 1 - (np.arange(len(colour)) + 0.5)[:, None, None] / len(colour)
    rise = np.clip(up / 0.75, 0, 1)
    warm = np.clip((up - 0.5) / 0.4, 0, 1) * np.array([0.22, 0.10, -0.10])
    return colour * (root + (1 - root) * rise * rise * (3 - 2 * rise)) * (1 + warm)


KINDS = ("grass", "flower", "shrub")
CROSS = 2         # cards in a shrub


def plant(kind: str, look: int) -> Model:
    """A metre tall as made."""
    if kind != "shrub":
        return tuft(kind, look)
    skin, mask = np.zeros((SIDE * 2, SIDE * 2, 3)), np.zeros((SIDE * 2, SIDE * 2))
    points, normals, uv = [], [], []
    for i in range(CROSS):
        colour, there = shrub_card(np.random.default_rng(1800 + look * 10 + i), look).small()
        col, row = i % 2 * SIDE, i // 2 * SIDE
        skin[row:row + SIDE, col:col + SIDE], mask[row:row + SIDE, col:col + SIDE] = _dusk(colour), there
        ring = hull(there >= 0.5)
        flat = np.column_stack([ring[:, 0] / SIDE - 0.5, 1 - ring[:, 1] / SIDE])
        turn = np.radians(180 / CROSS * i + 12)
        along, out = np.array([np.cos(turn), 0, np.sin(turn)]), np.array([-np.sin(turn), 0, np.cos(turn)])
        # Leaning back a little, so that the camera above sees more of it.
        spots = np.array([along * WIDE * x + out * (0.10 * y - 0.03) + np.array([0, y * 1.03 - 0.03, 0]) for x, y in flat])
        lit = unit(np.stack([along * x * 0.5 + np.array([0, 1.0, 0]) for x, _ in flat]))
        place = (np.clip(ring, 1.5, SIDE - 1.5) + (col, row)) / (2 * SIDE)
        for k in range(1, len(ring) - 1):
            face = [0, k, k + 1]
            points.append(spots[face])
            normals.append(lit[face])
            uv.append(place[face])
    skin = np.round(np.clip(screen(skin), 0, 1) * 255).astype(np.uint8)
    return Model(f"{kind}_{look}", np.array(points), np.array(normals), np.array(uv), skin, np.zeros(len(points), bool),
                 np.round(mask * 255).astype(np.uint8))


# MARK: Fire

#: The fire, from outside in: its colour at the foot and at the tip, then its
#: widest reach at each height, in metres. Each layer closes at both ends and lies
#: well inside the one before it. The heart starts where the logs cross, so that
#: they do not cut it in two.
FLAME = (
    (0xDD4E10, 0xB5330A, ((0.07, 0), (0.14, 0.125), (0.26, 0.185), (0.42, 0.160), (0.60, 0.075), (0.81, 0))),
    (0xFF9426, 0xF97316, ((0.12, 0), (0.19, 0.085), (0.29, 0.140), (0.42, 0.115), (0.55, 0.055), (0.68, 0))),
    (0xFFEDB0, 0xFFD873, ((0.25, 0), (0.30, 0.060), (0.38, 0.085), (0.47, 0.055), (0.57, 0))),
)
SIDES = 9


def flame() -> list[np.ndarray]:
    """One body of fire in three closed layers, each of `(F, 3, 3)` corners. The
    outer two are wound inwards: only the far wall of each is drawn, so from every
    side the heart is seen inside the orange, and the orange inside the red."""
    foot, tip = FLAME[0][2][0][0], FLAME[0][2][-1][0]

    def spot(high, reach, k):
        s, a = (high - foot) / (tip - foot), 2 * np.pi * (k % SIDES) / SIDES
        # Three tongues wind up it, and the whole leans a little.
        reach = reach * (1 + 0.14 * np.sin(3 * a + 7 * s))
        return np.cos(a) * reach + 0.05 * s * s, high, np.sin(a) * reach + 0.02 * s * s
    layers = []
    for depth, (_, _, rings) in enumerate(FLAME):
        faces = []
        for low, high in zip(rings, rings[1:]):
            for k in range(SIDES):
                if low[1]:
                    faces.append((spot(*low, k), spot(*high, k), spot(*low, k + 1)))
                if high[1]:
                    faces.append((spot(*low, k + 1), spot(*high, k), spot(*high, k + 1)))
        faces = np.array(faces)
        layers.append(faces if depth == len(FLAME) - 1 else faces[:, ::-1])
    return layers


def campfire() -> Model:
    """The ring of stones and the logs, with the flame standing in it."""
    from . import props
    from .bake import bake
    base, side = bake("campfire", props.campfire(), 384), 512
    skin = np.zeros((side, side, 3), np.uint8)
    skin[:384, :384] = base.skin
    points, normals, uv = [base.points], [base.normals], [base.uv * 384 / side]
    up = np.linspace(1, 0, 128)[:, None, None]
    for i, (corners, (low, high, _)) in enumerate(zip(flame(), FLAME)):
        skin[i * 128:(i + 1) * 128, 384:] = np.round(np.clip(screen(tint(low) + (tint(high) - tint(low)) * up), 0, 1) * 255)
        out = np.cross(corners[:, 1] - corners[:, 0], corners[:, 2] - corners[:, 0])
        rise = (corners[..., 1] - corners[..., 1].min()) / np.ptp(corners[..., 1])
        points.append(corners)
        normals.append(unit(out)[:, None].repeat(3, axis=1))
        uv.append(np.stack([np.full(rise.shape, 448.0), i * 128 + 126 - 124 * rise], axis=-1) / side)
    lit = np.concatenate([base.glow, np.ones(sum(len(p) for p in points[1:]), bool)])
    return Model("campfire", np.concatenate(points), np.concatenate(normals), np.concatenate(uv), skin, lit)


# MARK: Spruces

BOUGH = 0.86          # a bough's card, as wide as this much of its length


def bough_card(rng, light: float) -> Card:
    """A bough from above, running up the card from the trunk: small plump
    fingers of needles down both sides of every twig, light at their ends."""
    card = Card(192, BOUGH)
    deep, mid, lit, gold = (tint(c) for c in (0x0B0F09, 0x232B18, 0x666A38, 0xCB9C48))
    wood = tint(0x33251A)
    reach = lambda t: 0.40 * np.interp(t, (0, 0.14, 0.42, 0.78, 1.0), (0.30, 0.74, 1.0, 0.62, 0.16))
    card.stroke(np.array([(0, 0), (0.004, 0.5), (0, 0.93)]), np.array([0.030, 0.020, 0.010]), np.tile(wood, (3, 1)) * light)

    def finger(at, way, long, wide, value):
        end = at + way * long
        tip = gold if rng.random() < 0.22 * value + 0.02 else lit * rng.uniform(0.85, 1.35)
        inner = deep + (mid - deep) * value
        outer = mid + (tip - mid) * np.clip(value + rng.uniform(-0.15, 0.2), 0, 1)
        card.stroke(np.array([at, at + way * long * 0.45, end]), np.array([0.6, 1.0, 0.82]) * wide, np.stack([inner, (inner + outer) / 2, outer]) * light, 0.55)

    twigs = [(t + rng.uniform(-0.012, 0.012), side) for t in np.linspace(0.05, 0.93, 15) for side in (1, -1)]
    # Those nearest the trunk are underneath, and in the shade.
    for t, side in sorted(twigs):
        long = reach(t) * rng.uniform(0.84, 1.12)
        angle = np.radians(np.interp(t, (0, 1), (66, 34)) + rng.uniform(-6, 6))
        way = np.array([side * np.sin(angle), np.cos(angle)])
        root = np.array([0.0, t])
        value = np.interp(t, (0, 0.5, 1), (0.25, 0.7, 1.0))
        count = max(3, int(round(long / 0.052)))
        for k in range(count):
            u = (k + 0.4) / count
            at = root + way * long * u * 0.90
            for turn in (-0.62, 0.62):
                spread = np.array([way[0] * np.cos(turn) - way[1] * np.sin(turn), way[0] * np.sin(turn) + way[1] * np.cos(turn)])
                finger(at, spread, 0.078 * rng.uniform(0.8, 1.2) * (1.05 - 0.35 * u), 0.036, np.clip(value * (0.45 + 0.6 * u), 0, 1))
        finger(root + way * long * 0.86, way, 0.085, 0.038, np.clip(value + 0.15, 0, 1))
    for turn in (-0.5, 0.5, 0.0):
        finger(np.array([0.0, 0.90]), np.array([np.sin(turn), np.cos(turn)]), 0.085, 0.038, 1.0)
    return card


def spruce(name: str, seed: int, tall: float, reach: float, rows: int, lowest: float, full: float, most: int, bend: float = 0.0) -> Model:
    """A moor spruce: a trunk, a dark inside, and some hundred boughs. `full`
    rounds out its sides; `most` is the boughs in its lowest row."""
    rng = np.random.default_rng(seed)
    lean = lambda y: bend * (y / tall) ** 2
    side = 512
    skin, mask = np.zeros((side, side, 3)), np.zeros((side, side))
    # Six boughs, three in the light and three below them, then bark and shade.
    cells = [(col * 170, row * 170) for row in (0, 1) for col in (0, 1, 2)]
    for i, (x, y) in enumerate(cells):
        colour, there = bough_card(np.random.default_rng(seed * 10 + i), 1.0 if i < 3 else 0.68).small()
        pick = (np.arange(170) * 192 / 170).astype(int)
        skin[y:y + 170, x:x + 170], mask[y:y + 170, x:x + 170] = colour[pick][:, pick], there[pick][:, pick]
    grain = rng.uniform(0.6, 1.25, (1, 100, 1)).repeat(150, axis=0) * rng.uniform(0.9, 1.1, (150, 100, 1))
    skin[350:500, 10:110], mask[350:500, 10:110] = tint(0x46331F) * grain, 1
    speck = rng.uniform(0.5, 1.5, (30, 60, 1)).repeat(5, axis=0).repeat(5, axis=1)
    skin[350:500, 130:430], mask[350:500, 130:430] = tint(0x10170F) * speck, 1
    points, normals, uv = [], [], []

    def add(corners, lit, places):
        points.append(corners)
        normals.append(lit)
        uv.append((np.asarray(places) + 0.5) / side)

    def tube(heights, girths, sides, corner, size):
        ring = [np.array([(lean(y) + np.cos(a) * r, y, np.sin(a) * r) for a in np.linspace(0, 2 * np.pi, sides + 1)]) for y, r in zip(heights, girths)]
        out = np.array([(np.cos(a), 0.35, np.sin(a)) for a in np.linspace(0, 2 * np.pi, sides + 1)])
        spot = lambda i, k: (corner[0] + size[0] * k / sides, corner[1] + size[1] * (1 - i / (len(heights) - 1)))
        for i in range(len(heights) - 1):
            for k in range(sides):
                for three in (((i, k), (i + 1, k), (i, k + 1)), ((i, k + 1), (i + 1, k), (i + 1, k + 1))):
                    add(np.array([ring[a][b] for a, b in three]), unit(np.array([out[b] for _, b in three])), [spot(a, b) for a, b in three])

    tube((-0.03, tall * 0.32), (0.080, 0.055), 6, (12, 352), (94, 144))
    tube((lowest - 0.02, lowest + 0.28, tall * 0.55, tall * 0.93), reach * np.array([0.20, 0.42, 0.21, 0.012]), 7, (134, 354), (290, 140))
    for row in range(rows):
        s = row / (rows - 1)
        height = lowest + (tall - 0.14 - lowest) * s ** 0.90
        long = reach * (1 - s) ** full + 0.17
        count = int(round(most + (4 - most) * s ** 0.8))
        start = rng.uniform(0, 360)
        for i in range(count):
            size = long * rng.uniform(0.84, 1.14)
            droop, lift = (0.60 - 0.50 * s + rng.uniform(-0.08, 0.08)) * size, 0.17 * size
            wide = BOUGH * size * np.interp(s, (0, 1), (0.92, 1.15)) / 2
            turn = np.radians(start + 360 * (i + rng.uniform(-0.18, 0.18)) / count)
            roll = rng.uniform(-0.12, 0.12)
            foot = np.array([lean(height), height + rng.uniform(-0.07, 0.07) * (1 - s), 0])
            cx, cy = cells[rng.integers(3) + (3 if rng.random() < 0.55 * (1 - s) else 0)]

            def corner(t, v):
                x, y, z = t * size, -droop * t ** 1.25 + lift * t ** 3.2 - 0.36 * wide * abs(v) + roll * wide * v, wide * v
                return foot + (x * np.cos(turn) - z * np.sin(turn), y, x * np.sin(turn) + z * np.cos(turn))
            spot = lambda t, v: (cx + 85 + 84 * v, cy + 169 - 168 * t)
            # As wide as the bough is there, so that little of the card is empty.
            edge = {0: 0.70, 0.52: 1.0, 1: 0.55}
            for v in (1, -1):
                for low, high in ((0, 0.52), (0.52, 1)):
                    four = [(low, 0), (high, 0), (high, v * edge[high]), (low, v * edge[low])]
                    if v > 0:
                        four = [four[0], four[3], four[2], four[1]]
                    for three in ((0, 1, 2), (0, 2, 3)):
                        corners = np.array([corner(*four[k]) for k in three])
                        # Lit as one soft cone, so that boughs read as a tree and not as blades.
                        away = corners - np.column_stack([lean(corners[:, 1]), 0 * corners[:, 1], 0 * corners[:, 1]])
                        cone = unit(np.column_stack([away[:, 0], np.full(3, 0.55 * reach), away[:, 2]]))
                        own = np.cross(corners[1] - corners[0], corners[2] - corners[0])
                        own = own / np.linalg.norm(own)
                        add(corners, unit(cone * 0.75 + own * 0.40), [spot(*four[k]) for k in three])
    tube((tall - 0.24, tall), (0.020, 0.004), 4, (134, 354), (60, 30))
    skin = np.round(np.clip(screen(raster.spread(skin, mask > 0, 6)), 0, 1) * 255).astype(np.uint8)
    points = np.array(points)
    return Model(name, points, np.array(normals), np.array(uv), skin, np.zeros(len(points), bool), np.round(mask * 255).astype(np.uint8))


#: The second version, and the one in the app (AD-062).
SPRUCES = {
    "spruce_full_2": (("tree_moor_01", "tree_moor_03"), lambda: spruce("spruce_full_2", 9, 3.2, 0.95, 11, 0.42, 0.86, 13)),
    # Thinner, and leaning from the moor's wind.
    "spruce_wind_2": (("tree_moor_02",), lambda: spruce("spruce_wind_2", 17, 3.2, 0.74, 11, 0.58, 0.96, 11, bend=0.26)),
}
