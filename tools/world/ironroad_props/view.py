"""A picture of models from the approved camera, to hold beside the approved
picture at the same size. It is a check on the drawing, not proof of the game:
the phone's own renderer has the last word (visual standard, `VS-06`).

The camera, the light and the ground are the scene's own (`WorldSceneComposer`,
`WorldSceneLook.swift`, `VistaShaders.metal`): 10.2 m behind the traveller,
8.25 m up, 40 degrees tall. The sun, the sky and the curve are read out of the
app's source each time (`light.py`), so there is no second set to keep.
"""
from __future__ import annotations

import numpy as np

from . import light, paint, raster
from .bake import Model
from .shape import turn, unit

EYE, AIM = np.array([0, 8.25, -10.2]), np.array([0, 1.1, 0.0])
OPENING = (367, 609)                      # points, on the 402 pt phone
PICTURE = 851 / 402                       # the approved picture's pixels to a point
DAY = light.day()
TO_SUN = DAY.to_sun


class Placed:
    """A model where a scene would stand it."""

    def __init__(self, model: Model, at=(0, 0), facing: float = 0, tall: float | None = None, foot: float = 0, casts: bool = True):
        scale = 1 if tall is None else tall / model.height
        spin = turn("y", facing)
        self.model, self.casts = model, casts
        self.points = model.points @ spin * scale + (at[0], foot, at[1])
        self.normals = model.normals @ spin


def _value(q, seed=0):
    return paint.noise(np.stack([q[:, 0], np.full(len(q), seed * 7.31), q[:, 1]], axis=1), seed) * 0.5 + 0.5


def ground(at: np.ndarray, road: int, grass: int, mid: int, bends: bool = True) -> np.ndarray:
    """The land's colour at points on the level, as the phone lays it."""
    middle = np.sin(at[:, 1] * 0.22 + 0.6) * 0.8 if bends else 0
    on = paint.step(1.75, 1.1, np.abs(at[:, 0] - middle) + 0.35 * (_value(at * 0.9, 3) - 0.5))
    patch = _value(at * 0.35, 5) * 0.7
    colour = paint.blend(paint.blend(np.tile(paint.tint(grass), (len(at), 1)), paint.tint(mid), patch), paint.tint(road), on)
    grain = _value(at * (3 + 6 * on[:, None]), 1) * 0.6 + _value(at * 23, 2) * 0.4
    return colour * (0.78 + 0.40 * grain)[:, None]


class Level:
    """Flat ground with a road down it, for a model on its own."""

    def __init__(self, road: int, grass: int, mid: int, bends: bool):
        self.look = (road, grass, mid, bends)

    def met(self, eye, ray):
        return eye + ray * (-eye[1] / ray[:, 1])[:, None]

    def height(self, at):
        return np.zeros(len(at))

    def normal(self, at):
        return np.tile((0.0, 1.0, 0.0), (len(at), 1))

    def colour(self, at):
        return ground(at[:, [0, 2]], *self.look)


def picture(things: list[Placed], window=(0, 0, *OPENING), scale: float = PICTURE, fine: int = 2,
            land: tuple[int, int, int] = (0xAF845D, 0x6B5D34, 0x4A4327), bends: bool = True, terrain=None,
            count: dict | None = None) -> np.ndarray:
    """`window` is left, top, width and height in points of the opening. `count`
    is given how many see-through cards lie over each pixel, drawn or not."""
    terrain = terrain or Level(*land, bends)
    left, top, wide, high = window
    dots = scale * fine
    W, H = round(wide * dots), round(high * dots)
    into = unit(AIM - EYE)
    right = unit(np.cross(into, (0, 1, 0)))
    up = np.cross(right, into)
    lens = OPENING[1] / 2 / np.tan(np.radians(20))        # points

    def seen(p):
        rel = p - EYE
        deep = rel @ into
        x = ((rel @ right) / deep * lens + OPENING[0] / 2 - left) * dots
        y = (-(rel @ up) / deep * lens + OPENING[1] / 2 - top) * dots
        return np.stack([x, y], axis=-1), deep

    y, x = np.mgrid[0:H, 0:W]
    ray = unit(into + (((x + 0.5) / dots + left - OPENING[0] / 2) / lens)[..., None] * right
               - (((y + 0.5) / dots + top - OPENING[1] / 2) / lens)[..., None] * up).reshape(-1, 3)
    foot = terrain.met(EYE, ray)
    points = np.concatenate([t.points for t in things]) if things else np.zeros((0, 3, 3))
    normals = np.concatenate([t.normals for t in things]) if things else np.zeros((0, 3, 3))
    owner = np.concatenate([np.full(t.model.triangles, i) for i, t in enumerate(things)]) if things else np.zeros(0, int)

    # What the sun sees.
    side = unit(np.cross(TO_SUN, (0, 1, 0)))
    over = np.cross(side, TO_SUN)
    S, span = 3072, 13.0
    centre = foot.reshape(H, W, 3)[H // 2, W // 2]

    def from_sun(p):
        p = p - centre
        return np.stack([(p @ side / span + 1) * S / 2, (p @ over / span + 1) * S / 2], axis=-1), -(p @ TO_SUN)

    casts = np.array([t.casts for t in things])[owner] if things else np.zeros(0, bool)
    _, _, shade = raster.draw(*from_sun(points[casts]), S, S) if casts.any() else (0, 0, np.full((S, S), np.inf, np.float32))

    def sunlit(p, out):
        flat, far = from_sun(p + out * 0.012)
        clear = np.zeros(len(p))
        for dx in (-1.2, 0, 1.2):
            for dy in (-1.2, 0, 1.2):
                cell = np.clip((flat + (dx, dy)).astype(int), 0, S - 1)
                clear += far <= shade[cell[:, 1], cell[:, 0]] + 0.02
        return clear / 9

    def lit(colour, p, out):
        sun = np.clip(out @ TO_SUN, 0, None) * sunlit(p, out)
        return colour * (sun[:, None] * DAY.sun + DAY.fill(out))

    def edge(colour, p, out):
        """`vista_edge`."""
        turned = 1 - np.clip((out * unit(EYE - p)).sum(axis=1), 0, 1)
        return colour * (1.0, 0.78, 0.46) * (turned ** 3 * np.clip(0.25 + out @ TO_SUN, 0, 1) * DAY.edge)[:, None]

    image = lit(terrain.colour(foot), foot, terrain.normal(foot))
    if len(points):
        uvs = np.concatenate([t.model.uv for t in things])
        glows = np.concatenate([t.model.glow for t in things])
        kinds = list({id(t.model): t.model for t in things}.values())
        kind = np.array([next(k for k, model in enumerate(kinds) if model is t.model) for t in things])[owner]
        holes = [k for k, model in enumerate(kinds) if model.mask is not None]
        sides = np.array([len(kinds[k].mask) for k in holes], int)
        sheets = np.zeros((len(holes), sides.max(initial=1), sides.max(initial=1)), np.uint8)
        for i, k in enumerate(holes):
            sheets[i, :sides[i], :sides[i]] = kinds[k].mask
        sheet = np.full(len(kinds), -1)
        sheet[holes] = np.arange(len(holes))
        flat, far = seen(points)
        # Of what gives light only the walls that face the eye are drawn, as on the phone (`VistaMaterials`).
        turned = np.cross(points[:, 1] - points[:, 0], points[:, 2] - points[:, 0])
        flat[glows & ((turned * (EYE - points[:, 0])).sum(axis=1) <= 0)] = -1

        layers = np.zeros(H * W, np.int32)

        def held(which, weights, pixel):
            """Every pixel under the mask's half is thrown away, as on the phone."""
            stays = np.ones(len(which), bool)
            ask = np.flatnonzero(sheet[kind[which]] >= 0)
            np.add(layers, np.bincount(pixel[ask], minlength=H * W), out=layers, casting="unsafe")
            some = which[ask]
            w = weights[ask] / far[some]
            w /= w.sum(axis=1, keepdims=True)
            mine = sheet[kind[some]]
            side = sides[mine][:, None]
            at = np.clip(((uvs[some] * w[..., None]).sum(axis=1) * side).astype(int), 0, side - 1)
            stays[ask] = sheets[mine, at[:, 1], at[:, 0]] >= 128
            return stays

        face, weight, _ = raster.draw(flat, far, H, W, held if holes else None)
        if count is not None:
            count["layers"] = layers.reshape(H, W)
        hit = np.flatnonzero(face.reshape(-1) >= 0)
        f, w = face.reshape(-1)[hit], weight.reshape(-1, 3)[hit].astype(float)
        deep = seen(points)[1][f]
        w = w / deep
        w /= w.sum(axis=1, keepdims=True)
        p, out = (points[f] * w[..., None]).sum(axis=1), unit((normals[f] * w[..., None]).sum(axis=1))
        colour, glow = np.zeros((len(f), 3)), glows[f]
        for k, model in enumerate(kinds):
            mine = np.flatnonzero(kind[f] == k)
            if not len(mine):
                continue
            skin = paint.linear(model.skin / 255.0)
            uv = (uvs[f[mine]] * w[mine][..., None]).sum(axis=1) * len(skin) - 0.5
            cell = np.floor(uv).astype(int)
            part = uv - cell
            for dx in (0, 1):
                for dy in (0, 1):
                    at = np.clip(cell + (dx, dy), 0, len(skin) - 1)
                    share = np.abs(1 - dx - part[:, 0]) * np.abs(1 - dy - part[:, 1])
                    colour[mine] += skin[at[:, 1], at[:, 0]] * share[:, None]
        shown = lit(colour, p, out) + edge(colour, p, out)
        # What is under the ground is hidden by it.
        above = p[:, 1] >= terrain.height(p)
        image[hit[above]] = np.where(glow[:, None], colour, shown)[above]
    image = image.reshape(H, W, 3)
    image = image[:H // fine * fine, :W // fine * fine]
    image = image.reshape(H // fine, fine, W // fine, fine, 3).mean(axis=(1, 3))
    return np.round(np.clip(paint.screen(DAY.curve(image)), 0, 1) * 255).astype(np.uint8)


def drawn_faces(points: np.ndarray, normals: np.ndarray) -> np.ndarray:
    """Which faces are wound the way their normals point."""
    out = np.cross(points[:, 1] - points[:, 0], points[:, 2] - points[:, 0])
    return (out * normals.mean(axis=1)).sum(axis=1) > 0
