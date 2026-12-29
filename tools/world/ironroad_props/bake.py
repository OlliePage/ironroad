"""Turns a model's pieces into one mesh with one painted skin.

The phone draws a model with a base colour and nothing else (`vista_model` in
`VistaShaders.metal`), so what a sculpted surface would show is painted in: how
much sky each point can see, and how its small bumps catch light. Only light
that comes from above is painted, never light from one side, because a model
may be turned any way round; the sun is left to the scene.
"""
from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from . import paint, raster
from .shape import Piece, unit

GAP = 3          # pixels left between two patches
VIEWS = 72       # directions the sky is looked at from
MAP = 384        # pixels across each look


@dataclass
class Model:
    """One mesh, one skin. `uv` is from the picture's top left."""
    name: str
    points: np.ndarray    # (F, 3, 3)
    normals: np.ndarray   # (F, 3, 3)
    uv: np.ndarray        # (F, 3, 2)
    skin: np.ndarray      # (H, W, 3) uint8
    glow: np.ndarray      # (F,) bool
    #: Where the skin is there at all, for a plant on see-through cards.
    mask: np.ndarray | None = None      # (H, W) uint8

    @property
    def triangles(self) -> int:
        return len(self.points)

    @property
    def height(self) -> float:
        return float(self.points[..., 1].max())

    @property
    def reach(self) -> float:
        return float(np.abs(self.points[..., [0, 2]]).max())


# MARK: Patches

def _patches(piece: Piece) -> tuple[np.ndarray, np.ndarray]:
    """Which patch each face is on and where, in metres."""
    if piece.flat is not None:
        return piece.charts if piece.charts is not None else np.zeros(len(piece.faces), int), piece.flat
    corners = piece.local[piece.faces]
    out = np.cross(corners[:, 1] - corners[:, 0], corners[:, 2] - corners[:, 0])
    axis = np.abs(out).argmax(axis=1)
    sign = np.take_along_axis(out, axis[:, None], 1)[:, 0] > 0
    others = np.array([[2, 1], [0, 2], [0, 1]])[axis]
    flat = np.take_along_axis(corners, others[:, None, :].repeat(3, axis=1), axis=2)
    return axis * 2 + sign, flat


def _pack(sizes: np.ndarray, width: int) -> tuple[np.ndarray, int]:
    """Rows of patches, tallest first. Returns each one's corner and the height used."""
    places = np.zeros_like(sizes)
    x = y = row = 0
    for i in np.lexsort((np.arange(len(sizes)), -sizes[:, 0], -sizes[:, 1])):
        w, h = sizes[i]
        if x + w > width:
            x, y, row = 0, y + row, 0
        places[i] = (x, y)
        x += w
        row = max(row, h)
    return places, y + row


# MARK: Sky

def _sky(points: np.ndarray, at: np.ndarray, normals: np.ndarray, ground: float = 0.35) -> np.ndarray:
    """How much of the light of an open sky reaches each point, 0 to 1. The
    ground gives back a little of it from below."""
    k = np.arange(VIEWS) + 0.5
    high = 1 - k / VIEWS * 0.94            # even over the half ball, none along the ground
    turn = np.pi * (1 + 5 ** 0.5) * k
    ways = np.stack([np.cos(turn) * np.sqrt(1 - high ** 2), high, np.sin(turn) * np.sqrt(1 - high ** 2)], axis=1)
    got, could = np.zeros(len(at), np.float32), np.zeros(len(at), np.float32)
    middle = (points.min(axis=(0, 1)) + points.max(axis=(0, 1))) / 2
    span = np.linalg.norm(np.ptp(points.reshape(-1, 3), axis=0)) * 0.52 + 0.02
    slack = span / MAP * 2.4
    for way in ways:
        side = unit(np.cross(way, (0.0, 0.0, 1.0) if abs(way[2]) < 0.9 else (1.0, 0.0, 0.0)))
        up = np.cross(side, way)

        def seen_from(p):
            p = p - middle
            return np.stack([(p @ side / span + 1) * MAP / 2, (p @ up / span + 1) * MAP / 2], axis=-1), -(p @ way)

        flat, depth = seen_from(points)
        _, _, near = raster.draw(flat, depth, MAP, MAP)
        where, far = seen_from(at + normals * slack * 0.7)
        cell = np.clip(where.astype(int), 0, MAP - 1)
        clear = far <= near[cell[:, 1], cell[:, 0]] + slack
        facing = np.clip(normals @ way, 0, None)
        got += facing * clear
        could += facing
    open_ = got / np.maximum(could, 1e-3)
    # Overhangs see the ground, not the sky.
    under = np.clip(-normals[:, 1], 0, 1)
    return open_ * (1 - under) + under * ground * np.clip(0.4 + 0.6 * open_, 0, 1)


def _daylight(up: np.ndarray) -> np.ndarray:
    """What a face leaning `up` gets, with the sun halfway up and all ways round."""
    around = np.linspace(0, np.pi, 24)
    level = np.linspace(-1, 1, 201)
    sun = np.clip(0.7071 * level[:, None] + 0.7071 * np.sqrt(1 - level[:, None] ** 2) * np.cos(around), 0, None).mean(axis=1)
    return np.interp(up, level, 0.72 * sun + 0.30 * (0.5 + 0.5 * level))


# MARK: Paint

def bake(name: str, pieces: list[Piece], pixels: int = 512, bump: float = 1.0, shade: float = 0.85) -> Model:
    """`pixels` is the skin's side. `bump` is how strongly small relief is lit,
    `shade` how dark a corner the sky cannot see becomes."""
    faces, normals, kinds, charts, flats, owner = [], [], [], [], [], []
    patch_piece: list[int] = []
    for i, piece in enumerate(pieces):
        smooth = piece.normals if piece.normals is not None else piece.smooth()
        faces.append(piece.points[piece.faces])
        normals.append(smooth[piece.faces])
        chart, flat = _patches(piece)
        names, chart = np.unique(chart, return_inverse=True)
        charts.append(chart.reshape(-1) + len(patch_piece))
        patch_piece += [i] * len(names)
        flats.append(flat * piece.detail)
        owner.append(np.full(len(piece.faces), i))
    points, normals = np.concatenate(faces), np.concatenate(normals)
    charts, flats, owner = np.concatenate(charts), np.concatenate(flats).astype(float), np.concatenate(owner)

    count = len(patch_piece)
    low = np.full((count, 2), np.inf)
    high = np.full((count, 2), -np.inf)
    for corner in range(3):
        np.minimum.at(low, charts, flats[:, corner])
        np.maximum.at(high, charts, flats[:, corner])
    # The finest paint that still fits the square.
    small, large = 1.0, 20_000.0
    for _ in range(40):
        fine = (small * large) ** 0.5
        sizes = np.ceil((high - low) * fine).astype(int) + 2 * GAP + 1
        if sizes[:, 0].max() <= pixels and _pack(sizes, pixels)[1] <= pixels:
            small = fine
        else:
            large = fine
    fine = small
    sizes = np.ceil((high - low) * fine).astype(int) + 2 * GAP + 1
    places, _ = _pack(sizes, pixels)
    uv = (flats - low[charts][:, None]) * fine + places[charts][:, None] + GAP + 0.5

    face, weight, _ = raster.draw(uv, np.zeros(uv.shape[:2]), pixels, pixels)
    known = face >= 0
    f, w = face[known], weight[known].astype(float)

    def across(corner_values):
        return (corner_values[f] * w[..., None]).sum(axis=1)

    at, out = across(points), unit(across(normals))
    colour = np.zeros((len(f), 3))
    tone = np.ones(len(f))
    glow = np.zeros(len(points), bool)
    local = np.concatenate([piece.local[piece.faces] for piece in pieces])
    q = across(local)
    belongs = owner[f]
    sky = _sky(points, at, out)
    for i, piece in enumerate(pieces):
        mine = np.flatnonzero(belongs == i)
        if piece.paint in paint.GLOWS:
            glow[owner == i] = True
        if not len(mine):
            continue
        # The turn that best carries the piece's own frame into the model.
        a, b = piece.local - piece.local.mean(axis=0), piece.points - piece.points.mean(axis=0)
        u, _, v = np.linalg.svd(a.T @ b)
        spin = u @ np.diag([1, 1, np.sign(np.linalg.det(u @ v))]) @ v
        surface = paint.SURFACES[piece.paint]
        inner = out[mine] @ spin.T

        def spots(shift):
            return paint.Spot(q[mine] + shift, at[mine] + shift @ spin, out[mine, 1], np.abs(inner[:, 0]), piece.size,
                              piece.seed, piece.how)

        height, colour[mine] = surface(spots(np.zeros((len(mine), 3))))
        if piece.paint in paint.GLOWS:
            sky[mine] = 1
            continue
        side = unit(np.cross(inner, np.where(np.abs(inner[:, 1:2]) < 0.9, (0.0, 1.0, 0.0), (1.0, 0.0, 0.0))))
        other = np.cross(inner, side)
        reach = 1.2 / fine / piece.detail
        slope = np.zeros((len(mine), 3))
        for way in (side, other):
            slope += ((surface(spots(way * reach))[0] - height) / reach)[:, None] * way
        slope *= bump
        steep = np.linalg.norm(slope, axis=1, keepdims=True)
        slope *= np.minimum(1, 1.4 / np.maximum(steep, 1e-6))
        leaning = unit(out[mine] - slope @ spin)
        lit = _daylight(leaning[:, 1]) / np.maximum(_daylight(out[mine, 1]), 0.08)
        # Sideways leans cannot be lit for one sun, but a face turned off its
        # neighbours still reads a little darker.
        lit *= 1 - 0.30 * (1 - (leaning * out[mine]).sum(axis=1))
        tone[mine] = np.clip(lit, 0.35, 1.7)
    closed = 1 - shade * (1 - sky) ** 1.1
    colour = colour * (tone * closed)[:, None]
    # Shade in the approved picture is brown, never grey.
    colour *= 1 - (1 - closed)[:, None] * np.array([0.0, 0.05, 0.12])

    skin = np.zeros((pixels, pixels, 3))
    skin[known] = colour
    skin = raster.spread(skin, known, 6)
    left = ~known & (skin.sum(axis=2) == 0)
    skin[left] = colour.mean(axis=0)
    skin = np.round(np.clip(paint.screen(skin), 0, 1) * 255).astype(np.uint8)
    return Model(name, points, normals, uv / pixels, skin, glow)
