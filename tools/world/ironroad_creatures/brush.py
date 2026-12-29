"""A creature drawn as the fights are drawn: ink, a hard light and painted hair.

The camera, the light, the three bands, the line and the light at the edge are
the fight's own (`docs/art/fight-treatment.md`). What a phone could not do in a
moment is done here once: every lock of hair is a brush stroke of its own, laid
over the body from the one furthest away to the nearest.
"""
from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from ironroad_pets import body
from ironroad_props import paint, raster
from ironroad_props.shape import unit

from .stand import Coat, Stood

EYE, AIM = np.array([-2.2, 2.0, -4.0]), np.array([0, 0.95, 0.0])
INTO = unit(AIM - EYE)
RIGHT = unit(np.cross(INTO, (0, 1, 0)))
OVER = np.cross(RIGHT, INTO)
KEY = unit(np.array([0.62, 0.62, -0.48]))
#: The light at the edge of one who stands opposite comes from behind them.
EDGE = unit(np.array([-0.75, 0.15, 0.55]))
RIM = np.array([0.95, 0.85, 0.65])
INK = paint.linear(np.array([0.11, 0.05, 0.02]))
SHADE = np.array([1.0, 0.92, 0.84])
SUN = np.array([1.07, 1.0, 0.90])
LINE = 0.011                                # metres
SMOOTH, HAIR, NOSE, TOOTH, TONGUE, CLAW, EYEBALL, EAR, GUM = range(9)
_KIND = {"nose": NOSE, "tooth": TOOTH, "tongue": TONGUE, "claw": CLAW}
_TINT = {NOSE: 0x1B1614, TOOTH: 0xE9DDBF, TONGUE: 0x9C4A42, CLAW: 0x2B2421, GUM: 0x4A1D1B}


@dataclass
class Strokes:
    """Triangles to draw, each with what its pixels need."""
    points: np.ndarray      # (F, 3, 3)
    normals: np.ndarray     # (F, 3, 3)
    colour: np.ndarray      # (F, 3)
    kind: np.ndarray        # (F,)
    along: np.ndarray       # (F, 3): 0 at the root of a lock, 1 at its tip
    aside: np.ndarray       # (F, 3): -1 and 1 at its edges
    dark: np.ndarray        # (F,): how much of the sky is hidden from it
    #: Every lock is lit as one, so that the shade breaks along the hair.
    lit: np.ndarray         # (F,)
    #: Where it is on the creature at rest: bare skin is painted pixel by pixel.
    rest: np.ndarray        # (F, 3, 3)


def _spin(p: np.ndarray, degrees: float) -> np.ndarray:
    a = np.radians(degrees)
    return p @ np.array([[np.cos(a), 0, np.sin(a)], [0, 1, 0], [-np.sin(a), 0, np.cos(a)]]).T


def _cone(a, b, thick, sides=10, rings=5):
    """A tapering round between two points, closed at both ends."""
    way = unit(b - a)
    u = unit(np.cross(way, (0.31, 0.2, 0.93)))
    v = np.cross(way, u)
    rows = []
    for r, at in [(thick[0] * np.sin(np.pi / 2 * k / rings), a - way * thick[0] * np.cos(np.pi / 2 * k / rings)) for k in range(rings + 1)] + [
            (thick[1], b), (0, b + way * thick[1])]:
        turn = np.arange(sides) / sides * 2 * np.pi
        rows.append(at + r * (np.cos(turn)[:, None] * u + np.sin(turn)[:, None] * v))
    grid = np.array(rows)
    faces = []
    for i in range(len(grid) - 1):
        for j in range(sides):
            q = [i * sides + j, i * sides + (j + 1) % sides, (i + 1) * sides + (j + 1) % sides, (i + 1) * sides + j]
            faces += [(q[0], q[1], q[2]), (q[0], q[2], q[3])]
    points, faces = grid.reshape(-1, 3), np.array(faces)
    normals = body.smooth(points, faces)
    if ((points - points.mean(axis=0)) * normals).sum() < 0:
        normals = -normals
    return points[faces], normals[faces]


def _ear(stood: Stood, joint, root, tip, wide, torn):
    """A cupped leaf, open towards the front; the torn one has a piece out of its edge."""
    root, tip = np.array(root), np.array(tip)
    up = tip - root
    long = np.linalg.norm(up)
    up = up / long
    out = unit(np.array([np.sign(root[0]) * 0.80, -0.1, 0.55]))
    out = unit(out - up * (out @ up))
    front = np.cross(out, up)
    front = front if front[2] > 0 else -front
    rows, across = 44, 31
    v, u = np.meshgrid(np.linspace(0, 1, rows), np.linspace(-1, 1, across), indexing="ij")
    half = wide * np.clip(1 - v ** 1.7, 0, 1) ** 0.75 * (0.82 + v * (1 - v))
    grid = root + v[..., None] * long * up + (u * half)[..., None] * out + ((u ** 2 - 0.35) * half * 0.85 + 0.010)[..., None] * front
    grid = stood.out(joint, grid.reshape(-1, 3))
    faces, inside = [], []
    for i in range(rows - 1):
        for j in range(across - 1):
            high, side = (i + 0.5) / (rows - 1), (j + 0.5) / (across - 1) * 2 - 1
            if torn and abs(high - 0.55) < 0.17 * (side - 0.05) / 0.95:
                continue
            q = [i * across + j, i * across + j + 1, (i + 1) * across + j + 1, (i + 1) * across + j]
            faces += [(q[0], q[1], q[2]), (q[0], q[2], q[3])]
            inside += [abs(side)] * 2
    faces = np.array(faces)
    normals = body.smooth(grid, faces)
    if (normals @ (stood.turns[joint] @ front)).mean() < 0:
        normals = -normals
    return grid[faces], normals[faces], np.array(inside)


def model(page, pose, cell: float = 0.009, seed: int = 4, thickness: float = 1.0) -> Strokes:
    """Everything there is to draw, turned to face the traveller."""
    rng = np.random.default_rng(seed)
    stood = Stood(page.JOINTS, page.SOLES, pose)
    coat = Coat(page.FLESH, stood, page.JOINS)
    points, faces = coat.mesh(cell)
    normals = body.smooth(points, faces)

    def hidden(p, n):
        """How closed in a point is, from how soon the coat is met again."""
        shut = np.zeros(len(p))
        for reach, share in ((0.03, 0.30), (0.08, 0.35), (0.16, 0.35)):
            shut += share * np.clip(1 - coat.exact(p + n * reach) / reach, 0, 1)
        return shut

    out = []

    def add(p, n, colour, kind, dark, along=None, aside=None, lit=None, rest=None):
        count = len(p)
        n = _spin(n, page.TURN)
        out.append(Strokes(_spin(p, page.TURN), n, np.broadcast_to(colour, (count, 3)), np.broadcast_to(kind, count),
                           np.zeros((count, 3)) if along is None else along, np.zeros((count, 3)) if aside is None else aside,
                           np.broadcast_to(dark, count), unit(n.mean(axis=1)) @ KEY if lit is None else lit,
                           np.zeros((count, 3, 3)) if rest is None else rest))

    # The body under the hair, in the colour of the roots.
    corners = points[faces]
    middle = corners.mean(axis=1)
    held = coat.held(middle)
    rest = coat.rested(middle, held)
    level = unit(normals[faces].mean(axis=1))
    shut = hidden(middle, level)
    under = page.coat(rest, np.full(len(rest), 0.35)) * 0.72
    joint = np.array([f.joint for f in page.FLESH])[held.argmax(axis=1)]
    mouth = joint == "pet_lip"
    for name, way in (("pet_head", -1), ("pet_jaw", 1)):
        some = joint == name
        local = level[some] @ stood.turns[name]
        mouth[some] = (way * local[:, 1] > 0.55) & (rest[some, 2] > 0.60) & (np.abs(rest[some, 0]) < 0.034) & (np.abs(rest[some, 1] - 0.895) < 0.025)
    under[mouth] = paint.tint(_TINT[GUM])
    add(corners, normals[faces], under, np.where(mouth, GUM, SMOOTH), shut, rest=coat.rested(points, coat.held(points))[faces])

    # Locks of hair, as many as cover it, and none on the far side. Neighbours are
    # of one clump: one tone and one lean, so that the coat falls into planes.
    long = held @ np.array([f.hair for f in page.FLESH])
    area = np.linalg.norm(np.cross(corners[:, 1] - corners[:, 0], corners[:, 2] - corners[:, 0]), axis=1) / 2
    want = np.where(mouth | (long < 0.012), 0, area / np.maximum(long * (0.0050 + 0.17 * long), 1e-6) * 3.9 * thickness)
    want *= _spin(level, page.TURN) @ -INTO > -0.45
    of = np.repeat(np.arange(len(faces)), np.floor(want + rng.random(len(want))).astype(int))
    a, b = rng.random(len(of)), rng.random(len(of))
    a, b = np.where(a + b > 1, 1 - a, a), np.where(a + b > 1, 1 - b, b)
    root = corners[of, 0] + a[:, None] * (corners[of, 1] - corners[of, 0]) + b[:, None] * (corners[of, 2] - corners[of, 0])
    n0 = normals[faces[of]]
    n0 = unit(n0[:, 0] * (1 - a - b)[:, None] + n0[:, 1] * a[:, None] + n0[:, 2] * b[:, None])
    held = coat.held(root)
    rest = coat.rested(root, held)
    # Nothing hangs over an eye, and nothing grows on a scar.
    clear = page.grows(rest)
    for joint, middle, r, _ in page.EYES:
        clear &= np.linalg.norm(root - stood.out(joint, np.array([middle], float)), axis=1) > 1.5 * r
    of, root, n0, held, rest = of[clear], root[clear], n0[clear], held[clear], rest[clear]
    way, long, rise = coat.lies(held)
    # Clumps are as long as a hand on the body and a thumb on the face.
    small = long < 0.040
    cell_ = np.floor(rest * np.where(small[:, None], (30, 30, 20), (15, 15, 10)) + 0.35 * paint.noise(rest * 30, 71)[:, None])
    _, clump = np.unique(np.column_stack([small, cell_]).astype(int), axis=0, return_inverse=True)
    clump = clump.reshape(-1)
    shared = rng.random((clump.max() + 1, 4))[clump]
    own = 0.85 * shared[:, 0] + 0.15 * rng.random(len(of))
    way = way + 0.28 * np.stack([paint.noise(rest * 14, 60 + i) for i in range(3)], axis=1) + 0.20 * (shared[:, 1:] - 0.5) + 0.08 * (rng.random((len(of), 3)) - 0.5)
    way = unit(way - (way * n0).sum(axis=1, keepdims=True) * n0)
    size = long * (0.72 + 0.56 * own) * (0.85 + 0.3 * rng.random(len(of)))
    lift = rise * (0.8 + 0.4 * rng.random(len(of)))
    fall = np.array([0, -0.16, 0])
    spine = np.stack([root + size[:, None] * (s * way + (lift * (s - 0.55 * s * s))[:, None] * n0 + s * s * fall) for s in np.linspace(0, 1, 5)], axis=1)
    edge = unit(np.cross(np.gradient(spine, axis=1), _spin(-INTO, -page.TURN)))
    half = ((0.0050 + 0.17 * size) * (0.75 + 0.5 * rng.random(len(of))) / 2)[:, None] * np.array([0.75, 1.0, 0.88, 0.55, 0.0])
    left, right = spine - edge * half[..., None], spine + edge * half[..., None]
    tri, along, aside = [], [], []
    for i in range(4):
        for one, two, three, s, t in ((left[:, i], right[:, i], right[:, i + 1], (i, i, i + 1), (-1, 1, 1)),
                                      (left[:, i], right[:, i + 1], left[:, i + 1], (i, i + 1, i + 1), (-1, 1, -1))):
            tri.append(np.stack([one, two, three], axis=1))
            along.append(np.tile(np.array(s) / 4, (len(of), 1)))
            aside.append(np.tile(np.array(t, float), (len(of), 1)))
    # A lock is lit by the body it lies on, and a little by its own lean.
    leaning = unit(n0 + 0.30 * way + 0.34 * (shared[:, 1:] - 0.5))
    add(np.concatenate(tri), np.tile(n0[:, None], (8, 3, 1)), np.tile(page.coat(rest, own), (8, 1)), HAIR, np.tile(hidden(root + n0 * 0.004, n0), 8),
        np.concatenate(along), np.concatenate(aside), np.tile(_spin(leaning, page.TURN) @ KEY, 8))

    for joint, a, b, thick, what in page.HARD:
        a, b = stood.out(joint, np.array([a, b], float))
        p, n = _cone(a, b, thick)
        add(p, n, paint.tint(_TINT[_KIND[what]]), _KIND[what], 0.0)
    for joint, middle, r, looks in page.EYES if pose.sees else ():
        middle = stood.out(joint, np.array([middle], float))[0]
        # The lid comes down furthest towards the nose, which is what makes a scowl.
        lid = unit(stood.turns[joint] @ np.array([-0.62 * np.sign(looks[0]), 0.78, 0.05]))
        looks = unit(stood.turns[joint] @ np.array(looks))
        p, n = _cone(middle - looks * 1e-4, middle, (r, r), 16, 6)
        off = np.linalg.norm(n.mean(axis=1) - looks, axis=1)[:, None]
        add(p, n, np.where(off < 0.42, paint.tint(0x120A05), np.where((off < 0.98) & ((n.mean(axis=1) @ lid)[:, None] < 0.42), paint.tint(0xF0A526), paint.tint(0x1A0F0A))), EYEBALL, 0.0)
    for joint, a, b, wide, torn in page.EARS:
        p, n, side = _ear(stood, joint, a, b, wide, torn)
        for sign in (1, -1):
            tint = paint.blend(np.tile(paint.tint(0x3E2A25), (len(p), 1)), paint.tint(0x9B8C78), paint.step(0.55, 0.95, side)) if sign > 0 else np.tile(paint.tint(0x3B3533), (len(p), 1))
            facing = (_spin(n.mean(axis=1), page.TURN) @ -INTO) * sign > 0
            add((p + sign * 0.0015 * n)[facing], sign * n[facing], tint[facing], EAR, 0.25 if sign > 0 else 0.0)
    return Strokes(*[np.concatenate([getattr(s, f) for s in out]) for f in Strokes.__dataclass_fields__])


def _near(depth: np.ndarray, radius: float) -> np.ndarray:
    """The nearest depth within a round of each pixel."""
    r = int(np.ceil(radius))
    high, wide = depth.shape
    out = depth.copy()
    for dy in range(-r, r + 1):
        for dx in range(-r, r + 1):
            if (dx or dy) and dx * dx + dy * dy <= radius * radius:
                to = out[max(0, dy):high + min(0, dy), max(0, dx):wide + min(0, dx)]
                np.minimum(to, depth[max(0, -dy):high + min(0, -dy), max(0, -dx):wide + min(0, -dx)], out=to)
    return out


def picture(page, strokes: Strokes, window, scale: float, fine: int = 3, shadow: bool = True, line: float = 1.0) -> np.ndarray:
    """`window` is left, bottom, width and height in metres about the mark;
    `scale` is pixels to a metre. Returns light, with how solid each pixel is."""
    left, low, wide, high = window
    dots = scale * fine
    W, H = round(wide * scale) * fine, round(high * scale) * fine
    face, weight, depth = raster.draw(np.stack([(strokes.points @ RIGHT - left) * dots, H - (strokes.points @ OVER - low) * dots], axis=-1),
                                      strokes.points @ INTO, H, W)
    depth = depth.astype(float)
    light, solid = np.zeros((H, W, 3)), np.zeros((H, W))

    # What the light sees of it, for the shadow it throws on itself.
    side = unit(np.cross(KEY, (0, 1, 0)))
    top = np.cross(side, KEY)
    span, S = 1.4, 900

    def from_key(p):
        q = p - np.array([0, 0.6, 0])
        return np.stack([(q @ side / span + 1) * S / 2, (q @ top / span + 1) * S / 2], axis=-1), -(q @ KEY)

    _, _, first = raster.draw(*from_key(strokes.points[strokes.kind != HAIR]), S, S)

    if shadow:
        y, x = np.mgrid[0:H, 0:W]
        u, v = (x + 0.5) / dots + left, (H - y - 0.5) / dots + low
        flat = np.linalg.solve(np.array([RIGHT, OVER])[:, [0, 2]], np.stack([u.ravel(), v.ravel()])).T
        # As long and as wide as whatever stands or lies there.
        body_ = strokes.points[strokes.kind != HAIR].reshape(-1, 3)[:, [0, 2]]
        middle = body_.mean(axis=0)
        long = np.linalg.eigh(np.cov((body_ - middle).T))[1]
        off = (body_ - middle) @ long
        low_, high_ = np.percentile(off, 2, axis=0), np.percentile(off, 98, axis=0)
        spot = (flat - middle) @ long
        under = ((((spot - (low_ + high_) / 2) / np.maximum((high_ - low_) / 2, 0.26)) ** 2).sum(axis=1) < 1).reshape(H, W)
        light[under], solid[under] = paint.linear(np.array([0.10, 0.06, 0.04])), 0.6

    hit = np.flatnonzero(face.reshape(-1) >= 0)
    f, w = face.reshape(-1)[hit], weight.reshape(-1, 3)[hit].astype(float)
    p = (strokes.points[f] * w[..., None]).sum(axis=1)
    n = unit((strokes.normals[f] * w[..., None]).sum(axis=1))
    along, aside = (strokes.along[f] * w).sum(axis=1), (strokes.aside[f] * w).sum(axis=1)
    kind = strokes.kind[f]
    hair = kind == HAIR
    flat, far = from_key(p + KEY * 0.02 + n * 0.02)
    cell = np.clip(flat.astype(int), 0, S - 1)
    dim = far > first[cell[:, 1], cell[:, 0]] + 0.03
    level = np.where(hair, strokes.lit[f] + 0.04 * aside, (n * KEY).sum(axis=1))
    level = level + 0.05 * paint.noise(p * 70, 5) - 0.55 * strokes.dark[f] - 0.9 * dim * np.clip(level, 0, None)
    mid, high_ = paint.step(0.08, 0.20, level)[:, None], paint.step(0.40, 0.54, level)[:, None]
    tint = strokes.colour[f].copy()
    bare = np.flatnonzero(kind == SMOOTH)
    at = (strokes.rest[f[bare]] * w[bare][..., None]).sum(axis=1)
    tint[bare] = page.coat(at, 0.5 + 0.5 * paint.noise(at * (260, 260, 90), 31)) * 0.86
    colour = tint * (0.27 + 0.45 * mid + 0.58 * high_) * (SHADE + (1 - SHADE) * mid) * (1 + (SUN - 1) * high_)
    # A lock is dark where it leaves the skin and pale at its tip.
    colour *= np.where(hair, 0.72 + 0.36 * along, 1.0)[:, None]
    wet = np.isin(kind, (NOSE, EYEBALL, TOOTH, TONGUE))
    colour += (wet * paint.step(np.where(kind == EYEBALL, 0.982, 0.955), np.where(kind == EYEBALL, 0.992, 0.985), n @ unit(KEY - INTO)) * np.where(kind == EYEBALL, 0.8, 0.35))[:, None]
    bright = kind == EYEBALL
    colour[bright] = np.maximum(colour[bright], strokes.colour[f][bright] * 0.85)
    # What is further off is a little darker, and the light at the edge falls only
    # where there is nothing close behind.
    colour *= (1 - 0.30 * paint.step(0.10, 0.75, p @ INTO))[:, None]
    behind = np.where(np.isfinite(depth), depth, 9.0)
    for _ in range(round(LINE * dots * 1.2)):
        for axis in (0, 1):
            behind = np.maximum(behind, np.maximum(np.roll(behind, 1, axis), np.roll(behind, -1, axis)))
    open_ = paint.step(0.10, 0.30, (behind - np.where(np.isfinite(depth), depth, 0)).reshape(-1)[hit])
    rim = (1 - np.abs(n @ INTO)) ** 2 * np.clip(n @ EDGE, 0, 1) * open_
    colour += (paint.step(0.30, 0.42, rim) * 0.42 * np.where(hair, 0.4 + 0.6 * along, 1))[:, None] * RIM
    # The key catches the tips along the back, so that a dark coat stands off a dark place.
    crest = (1 - np.abs(n @ INTO)) * np.clip(n @ KEY, 0, 1) * open_
    colour += (paint.step(0.28, 0.55, crest) * 0.20 * np.where(hair, along, 1))[:, None] * RIM
    light.reshape(-1, 3)[hit], solid.reshape(-1)[hit] = colour, 1

    # The line: heavy round the outside, lighter where one part passes another,
    # and a hair's breadth under a lock.
    dot = LINE * dots * line
    outside = np.isinf(depth) & np.isfinite(_near(depth, dot * 0.85))
    for reach, gap, dark in ((dot * 0.22, 0.012, 0.45), (dot * 0.55, 0.045, 1.0)):
        behind = np.isfinite(depth) & (_near(depth, reach) < depth - gap)
        light[behind] += (INK - light[behind]) * dark
    light[outside], solid[outside] = INK, 1
    cut = np.concatenate([light * solid[..., None], solid[..., None]], axis=2)
    cut = cut.reshape(H // fine, fine, W // fine, fine, 4).mean(axis=(1, 3))
    paper = np.random.default_rng(1).random(cut.shape[:2])
    cut[..., :3] *= (1 + 0.10 * (paper - 0.5))[..., None]
    return cut


def over(under: np.ndarray, cut: np.ndarray, x: int, y: int) -> None:
    """Lays a drawing on a picture in light, its top left at `x`, `y`."""
    high, wide = cut.shape[:2]
    y0, x0 = max(0, y), max(0, x)
    y1, x1 = min(under.shape[0], y + high), min(under.shape[1], x + wide)
    part = cut[y0 - y:y1 - y, x0 - x:x1 - x]
    under[y0:y1, x0:x1] = under[y0:y1, x0:x1] * (1 - part[..., 3:]) + part[..., :3]
