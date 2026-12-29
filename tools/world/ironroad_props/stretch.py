"""A made-up stretch of the Lowlands beside the approved picture, laid out as
that picture is and grown by the app's own rules.

The road, the land and the things on it are written here by hand. How the road
gives way to the land, where growth takes root and how thick it is are the
composer's (`WorldSurface`, `WorldGrowth` and `thickness` in
`WorldSceneLook.swift`), and the surface is `vista_land`'s (`land.py`).
"""
from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from . import land, light, paint, view
from .bake import Model
from .shape import unit

CELL = 0.5                                      # metres between two corners
LOW, HIGH = np.array([-24.0, -16.0]), np.array([24.0, 64.0])
FAR = light.far()                               # as far as a scene is drawn, metres
PER_TILE, HEIGHTS = light.growth()
#: `WorldThingSize.spreadMM`, for what darkens the ground round it.
SPREAD = {"spruce": 1.05, "boulder": 0.75, "bothy": 1.65, "drystone": 1.65, "stile": 1.45}


@dataclass
class Thing:
    model: str
    x: float
    z: float
    facing: float
    tall: float
    foot: float          # `WorldThingSize.rootMM`


# The approved picture's own layout, +X to the traveller's left: a fork ahead, boulders on the left, a gate
# and a wall on the right, trees at the corners, a fire near the camera.
ROADS = [[(-1.5, -9), (-1, -5), (-0.25, -1.5), (0.1, 1.5), (0.0, 4), (0.9, 7.5), (2.4, 11), (3.6, 15), (4, 20), (3, 26), (1, 34), (0.0, 43), (1, 54), (0, 66)],
         [(0.0, 4), (-1, 7.0), (-2.4, 9.6), (-3.3, 13), (-2.8, 17), (-1.2, 21), (-0.2, 26), (-2, 34), (-4, 43), (-6, 54), (-7, 66)]]
THINGS = [
    Thing("spruce_full", 0.6, -4.9, 40, 3.0, 0.15), Thing("spruce_wind", -3.35, -0.6, 80, 2.9, 0.15), Thing("spruce_full", -3.9, 1.6, 200, 2.6, 0.15),
    Thing("spruce_wind", 3.4, 7.4, 10, 2.8, 0.15), Thing("spruce_full", -4.8, 6.6, 90, 2.9, 0.15), Thing("spruce_full", -0.9, 12.6, 20, 2.7, 0.15),
    Thing("spruce_wind", 0.9, 14.8, 130, 2.9, 0.15), Thing("spruce_full", 6.4, 14.5, 60, 3.1, 0.15), Thing("spruce_full", -6.2, 14.2, 10, 3.2, 0.15),
    Thing("spruce_wind", 0.6, 20.0, 70, 2.9, 0.15), Thing("spruce_full", -5.2, 19.5, 45, 3.0, 0.15), Thing("spruce_full", 7, 20.5, 160, 3.2, 0.15),
    Thing("boulder_dome", 2.6, 5.4, 20, 0.78, 0.56), Thing("boulder_pair", 2.1, -0.9, 170, 0.76, 0.56), Thing("boulder_ledge", -2.6, -3.4, 120, 0.72, 0.56),
    Thing("boulder_dome", -0.1, 10.4, 300, 0.74, 0.56), Thing("boulder_pair", -1.6, 14.6, 40, 0.78, 0.56), Thing("boulder_ledge", 3.4, 0.9, 210, 0.7, 0.56),
    Thing("boulder_dome", -5, 10.6, 100, 0.7, 0.56),
    Thing("lantern_post", -0.35, 6.6, 175, 2.05, 0.10), Thing("campfire", 2.0, -2.5, 0, 0.80, 0.40), Thing("cairn", 2.75, 2.7, 0, 1.0, 0.45),
    Thing("milestone", -1.75, 2.6, 165, 0.66, 0.20), Thing("field_gate", -3.1, 4.6, 205, 1.45, 0.35), Thing("drystone_wall", 4.2, 10.6, 35, 1.22, 0.35),
    Thing("bothy", -5.4, 16.6, 215, 3.25, 1.0),
]


def _rise(value, low, high):
    return np.clip((value - low) / (high - low), 0, 1)


class Land:
    """The corners of the ground, and everything read off them."""

    def __init__(self):
        x, z = np.meshgrid(np.arange(LOW[0], HIGH[0] + CELL / 2, CELL), np.arange(LOW[1], HIGH[1] + CELL / 2, CELL))
        at = np.stack([x.ravel(), z.ravel()], axis=1)
        self.shape = x.shape
        far = np.full(len(at), np.inf)
        across = np.zeros(len(at))
        for road in ROADS:
            line = np.array(road, float)
            t = np.linspace(0, len(line) - 1, 400)
            whole = np.arange(len(line))
            # A smooth curve through the points.
            curve = np.stack([_through(whole, line[:, k], t) for k in (0, 1)], axis=1)
            way = np.gradient(curve, axis=0)
            way /= np.linalg.norm(way, axis=1, keepdims=True)
            off = at[:, None] - curve[None]
            gap = np.linalg.norm(off, axis=2)
            near = gap.argmin(axis=1)
            mine = gap[np.arange(len(at)), near]
            side = off[np.arange(len(at)), near]
            sign = np.sign(side[:, 1] * way[near, 0] - side[:, 0] * way[near, 1])
            closer = mine < far
            far, across = np.where(closer, mine, far), np.where(closer, mine * np.where(sign == 0, 1, sign), across)
        ragged = land.noise(at / 1.5 + 40)
        self.road = np.clip(0.5 - (far - 0.50 - 0.45 * ragged) / 1.0, 0, 1)
        self.across = across
        swell = (land.noise(at / 9 + 11) * 2 - 1) * 1.5
        # `wornMM` and `vergeMM` of `WorldSurface`.
        self.high = swell * _rise(far, 1.2, 13.2) + 0.075 * _rise(far, 0.9, 1.6) - 0.040 * self.road
        dz, dx = np.gradient(across.reshape(self.shape), CELL)
        self.left = np.stack([dx.ravel(), dz.ravel()], axis=1)
        # `WorldGrowth.Foot.shade`.
        open_ = np.ones(len(at))
        for t in THINGS:
            spread = SPREAD.get(t.model.split("_")[0])
            if spread is not None:
                reach = spread - t.foot + 0.40
                away = np.maximum(np.hypot(at[:, 0] - t.x, at[:, 1] - t.z) - t.foot, 0)
                open_ = np.minimum(open_, 1 - 0.52 * np.maximum(0, reach - away) / reach)
        patch = land.noise(at / 5 + 90) * 0.7
        ground, middle = paint.tint(0x6B5D34), paint.tint(0x4A4327)
        self.ground = (ground + (middle - ground) * patch[:, None]) * open_[:, None]
        self.earth = paint.tint(0xAF845D) * open_[:, None]
        high = self.high.reshape(self.shape)
        dz, dx = np.gradient(high, CELL)
        self.up = unit(np.stack([-dx.ravel(), np.ones(len(at)), -dz.ravel()], axis=1))

    def read(self, values: np.ndarray, at: np.ndarray) -> np.ndarray:
        """A corner value at a point, over whichever triangle it is on."""
        fx, fz = (at[:, 0] - LOW[0]) / CELL, (at[:, 1] - LOW[1]) / CELL
        i = np.clip(np.floor(fx).astype(int), 0, self.shape[1] - 2)
        j = np.clip(np.floor(fz).astype(int), 0, self.shape[0] - 2)
        u, v = np.clip(fx - i, 0, 1), np.clip(fz - j, 0, 1)
        if values.ndim == 2:
            u, v = u[:, None], v[:, None]
        four = [values[(j + b) * self.shape[1] + i + a] for a, b in ((0, 0), (1, 0), (0, 1), (1, 1))]
        near = four[0] + u * (four[1] - four[0]) + v * (four[2] - four[0])
        last = four[3] + (1 - u) * (four[2] - four[3]) + (1 - v) * (four[1] - four[3])
        return np.where(u + v <= 1, near, last)

    # What `view.picture` asks of the ground.

    def met(self, eye, ray):
        t = -eye[1] / ray[:, 1]
        for _ in range(8):
            p = eye + ray * t[:, None]
            t = 0.35 * t + 0.65 * (self.read(self.high, p[:, [0, 2]]) - eye[1]) / ray[:, 1]
        return eye + ray * t[:, None]

    def height(self, p):
        return self.read(self.high, p[:, [0, 2]]) - 0.004

    def normal(self, p):
        return unit(self.read(self.up, p[:, [0, 2]]))

    def colour(self, p):
        at = p[:, [0, 2]]
        return np.clip(land.land(at, *(self.read(v, at) for v in (self.ground, self.earth, self.road, self.across, self.left)), view.TO_SUN), 0, None)


def _through(t0, values, t):
    """A Catmull-Rom curve through `values`."""
    i = np.clip(np.floor(t).astype(int), 0, len(values) - 2)
    u = t - i
    get = lambda k: values[np.clip(k, 0, len(values) - 1)]
    a, b, c, d = get(i - 1), get(i), get(i + 1), get(i + 2)
    return 0.5 * (2 * b + (c - a) * u + (2 * a - 5 * b + 4 * c - d) * u ** 2 + (3 * b - a - 3 * c + d) * u ** 3)


def thickness(kind: str, road, beside, thing, clump):
    """`thickness(at:)` in `WorldSceneLook.swift`, in metres, 0 to 1."""
    huddle = 1 - _rise(thing, 0.15, 0.70)
    far = _rise(beside, 2.8, 6.5)
    beyond, between = 1 - 0.85 * far, 0.80 - 0.65 * far
    verge = 1 - _rise(road, 0.40, 0.88)
    if kind == "grass":
        thick = verge * np.maximum(huddle, beyond * (between + (1 - between) * _rise(clump, 0.25, 0.60)))
    elif kind == "flower":
        thick = verge * np.maximum(0.55 * huddle, beyond * (0.10 + 0.90 * _rise(clump, 0.42, 0.66)))
    elif kind == "shrub":
        thick = _rise(beside, 1.05, 1.50) * np.maximum(0.8 * huddle, 0.8 * beyond * (0.12 + 0.88 * _rise(clump, 0.40, 0.62)))
    else:
        thick = np.maximum(_rise(road, 0.05, 0.35) * (1 - 0.72 * _rise(road, 0.70, 0.98)), 0.25 * beyond)
    return np.where(thing > 0, thick, 0)


def grown(ground: Land, models: dict[str, Model]) -> list[view.Placed]:
    rng = np.random.default_rng(29)
    tiles = np.prod(HIGH - LOW) / 64
    feet = np.array([(t.x, t.z, t.foot) for t in THINGS])
    placed = []
    for index, (kind, count) in enumerate(PER_TILE.items()):
        n = int(count * tiles)
        at = rng.uniform(LOW, HIGH, (n, 2))
        thing = (np.linalg.norm(at[:, None] - feet[None, :, :2], axis=2) - feet[None, :, 2]).min(axis=1)
        clump = land.noise(at / 1.7 + (index + 1) * 50)
        thick = thickness(kind, ground.read(ground.road, at), np.abs(ground.read(ground.across, at)), thing, clump)
        kept = np.flatnonzero(rng.random(n) < thick)
        look = np.clip(np.floor(land.noise(at / 3.5 + 200) * 5 - 1), 0, 2).astype(int)
        look = np.where(rng.random(n) < 0.25, rng.integers(0, 3, n), look)
        high, turns, talls = ground.read(ground.high, at), rng.uniform(0, 360, n), rng.uniform(*HEIGHTS[kind], n)
        placed += [view.Placed(models[f"{kind}_{look[i]}"], at[i], turns[i], talls[i], foot=high[i], casts=False) for i in kept]
    return placed


def stretch(models: dict[str, Model], scale: float = view.PICTURE, fine: int = 2, window=(0, 0, *view.OPENING)):
    """The picture, what it costs in triangles over every tile in view, and how
    many see-through cards lie over a pixel: of all, and of the thickest quarter."""
    ground = Land()
    things = []
    for t in THINGS:
        round_ = np.array([(t.x, t.z), (t.x + t.foot, t.z), (t.x - t.foot, t.z), (t.x, t.z + t.foot), (t.x, t.z - t.foot)])
        things.append(view.Placed(models.get(f"{t.model}_2", models[t.model]), (t.x, t.z), t.facing, t.tall, foot=ground.read(ground.high, round_).min()))
    growth = grown(ground, models)
    cost, tiles = price(ground, things, growth)
    shown = [p for p in growth if abs(p.points[..., 0].mean()) < 10 and -9 < p.points[..., 2].mean() < 27]
    count: dict = {}
    image = view.picture(things + shown, window=window, scale=scale, fine=fine, terrain=ground, count=count)
    layers = np.sort(count["layers"].ravel())
    print(tiles, "tiles")
    return image, cost, (float(layers.mean()), float(layers[-len(layers) // 4:].mean()))


def price(ground: Land, things: list[view.Placed], growth: list[view.Placed]) -> tuple[dict[str, int], int]:
    """Triangles by kind, as `VistaCost.of` counts them, and how many tiles."""
    # The tiles a scene draws, by `WorldView.seesGround` and `isBelowTheTop`: all that the camera could see any of,
    # and a metre more.
    side, reach = 8, 8 * 0.7072 + 1
    level = np.hypot(*(view.AIM - view.EYE)[[0, 2]]) / np.linalg.norm(view.AIM - view.EYE)
    half = np.tan(np.radians(20)) * view.OPENING[0] / view.OPENING[1]

    def seen(x, z):
        ahead = z - view.EYE[2]
        deep = max(0, ahead) * level + (view.EYE[1] + 3) * np.sqrt(1 - level ** 2)
        if not (2 - reach < ahead < FAR + reach and abs(x) <= deep * half + reach):
            return False
        nine = np.array([(x + a, z + b) for a in (-4, 0, 4) for b in (-4, 0, 4)], float)
        rel = np.column_stack([nine[:, 0], ground.read(ground.high, nine), nine[:, 1]]) - view.EYE
        into = unit(view.AIM - view.EYE)
        up = np.cross(unit(np.cross(into, (0, 1, 0))), into)
        return bool((rel @ up <= np.maximum(rel @ into, 0) * np.tan(np.radians(20)) + 1.2).any())
    tiles = {(x, z) for x in range(-5, 5) for z in range(-4, 9) if seen((x + 0.5) * side, (z + 0.5) * side)}
    where = [tuple(np.floor(p.points[..., [0, 2]].mean(axis=(0, 1)) / side).astype(int)) for p in growth]
    cost = {
        "land": 512 * len(tiles),
        "growth": sum(p.model.triangles for p, tile in zip(growth, where) if tile in tiles),
        "things": sum(p.model.triangles for p in things),
    }
    return cost, len(tiles)
