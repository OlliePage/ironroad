"""Solid pieces: stones, timbers and leaves, as triangles with a painting frame.

A model is a list of `Piece`s. Every length is in metres, +Y is up, the front
of a model is its +Z, and its foot stands on the ground at the origin (world
contract §11.3). Each piece also carries its own frame, with the first axis
along the grain, so that wood is painted along the plank and stone in the
round, whichever way the piece ends up lying.
"""
from __future__ import annotations

from dataclasses import dataclass, field

import numpy as np


def unit(v: np.ndarray) -> np.ndarray:
    v = np.asarray(v, float)
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)


def turn(axis: str, degrees: float) -> np.ndarray:
    """A rotation, for row vectors: `points @ turn(...)`."""
    a = np.radians(degrees)
    c, s = np.cos(a), np.sin(a)
    return {
        "x": np.array([[1, 0, 0], [0, c, s], [0, -s, c]]),
        "y": np.array([[c, 0, -s], [0, 1, 0], [s, 0, c]]),
        "z": np.array([[c, s, 0], [-s, c, 0], [0, 0, 1]]),
    }[axis]


@dataclass
class Piece:
    points: np.ndarray                      # (V, 3), in the model
    faces: np.ndarray                       # (F, 3), anticlockwise from outside
    paint: str                              # the name of a surface in `paint.py`
    local: np.ndarray                       # (V, 3), the same points in the piece's own frame
    size: np.ndarray                        # (3,), how big it is in that frame
    seed: int = 0
    how: dict = field(default_factory=dict)  # anything else the painter wants to know
    normals: np.ndarray | None = None       # (V, 3), if not worked out from the faces
    charts: np.ndarray | None = None        # (F,), which flat patch a face is painted on
    flat: np.ndarray | None = None          # (F, 3, 2), where on that patch, in metres
    detail: float = 1.0                     # how finely it is painted beside the rest

    def moved(self, spin: np.ndarray | None = None, by=(0, 0, 0)) -> "Piece":
        spin = np.eye(3) if spin is None else spin
        normals = None if self.normals is None else self.normals @ spin
        return Piece(self.points @ spin + np.asarray(by, float), self.faces, self.paint, self.local, self.size,
                     self.seed, dict(self.how), normals, self.charts, self.flat, self.detail)

    def bent(self, shape) -> "Piece":
        """The same piece with every point put through `shape`, its paint following."""
        return Piece(shape(self.points.copy()), self.faces, self.paint, self.local, self.size, self.seed,
                     dict(self.how), None, self.charts, self.flat, self.detail)

    def without_buried(self, below: float = 0.0) -> "Piece":
        """Drops faces wholly under `below`: nobody ever sees them."""
        keep = (self.points[self.faces][:, :, 1] > below + 1e-6).any(axis=1)
        return self._only(keep)

    def without_facing(self, way, cosine: float = 0.8) -> "Piece":
        """Drops faces that look `way`: the hidden side of a stone in a wall."""
        out = unit(self.area_normals())
        return self._only(out @ unit(np.asarray(way, float)) < cosine)

    def _only(self, keep: np.ndarray) -> "Piece":
        normals = self.normals if self.normals is not None else self.smooth()
        return Piece(self.points, self.faces[keep], self.paint, self.local, self.size, self.seed, dict(self.how),
                     normals, None if self.charts is None else self.charts[keep],
                     None if self.flat is None else self.flat[keep], self.detail)

    def area_normals(self) -> np.ndarray:
        a, b, c = (self.points[self.faces[:, i]] for i in range(3))
        return np.cross(b - a, c - a)

    def smooth(self) -> np.ndarray:
        """Normals by area, so a bevelled face stays flat and its edge rounds."""
        area = self.area_normals()
        out = np.zeros_like(self.points)
        for i in range(3):
            np.add.at(out, self.faces[:, i], area * np.linalg.norm(area, axis=1, keepdims=True))
        return unit(out)


# MARK: Stones and boards

def slab(length: float, height: float, depth: float, paint: str, seed: int = 0, chamfer: float = 0.012,
         rough: float = 0.0, taper: float = 0.0, **how) -> Piece:
    """A box with worn edges, 44 triangles, its length along x, its middle at the
    origin. `rough` knocks the corners about; `taper` narrows its top."""
    size = np.array([length, height, depth], float)
    half = size / 2
    chamfer = min(chamfer, *(half * 0.8))
    rng = np.random.default_rng(seed)
    points, index = [], {}
    for sx in (-1, 1):
        for sy in (-1, 1):
            for sz in (-1, 1):
                knock = rng.uniform(-1, 1, 3) * rough * size.min()
                for axis in range(3):
                    p = half - chamfer
                    p[axis] = half[axis]
                    p = p * (sx, sy, sz)
                    index[sx, sy, sz, axis] = len(points)
                    points.append(p + knock)
    points = np.array(points)
    if taper:
        points[:, [0, 2]] *= (1 - taper * (points[:, 1] / size[1] + 0.5))[:, None]
    faces = []

    def quad(a, b, c, d, out):
        ring = [index[k] for k in (a, b, c, d)]
        p = points[ring]
        if np.dot(np.cross(p[1] - p[0], p[2] - p[0]), out) < 0:
            ring = ring[::-1]
        faces.extend([[ring[0], ring[1], ring[2]], [ring[0], ring[2], ring[3]]])

    for axis in range(3):
        u, v = [a for a in range(3) if a != axis]
        for s in (-1, 1):
            corner = []
            for su, sv in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                sign = [0, 0, 0]
                sign[axis], sign[u], sign[v] = s, su, sv
                corner.append((*sign, axis))
            out = np.zeros(3)
            out[axis] = s
            quad(*corner, out)
        # The bevels along this axis.
        for su in (-1, 1):
            for sv in (-1, 1):
                ends = []
                for s in (-1, 1):
                    sign = [0, 0, 0]
                    sign[axis], sign[u], sign[v] = s, su, sv
                    ends.append(tuple(sign))
                out = np.zeros(3)
                out[u], out[v] = su, sv
                quad((*ends[0], u), (*ends[1], u), (*ends[1], v), (*ends[0], v), out)
    for sx in (-1, 1):
        for sy in (-1, 1):
            for sz in (-1, 1):
                ring = [index[sx, sy, sz, axis] for axis in range(3)]
                p = points[ring]
                if np.dot(np.cross(p[1] - p[0], p[2] - p[0]), (sx, sy, sz)) < 0:
                    ring = ring[::-1]
                faces.append(ring)
    return Piece(points.copy(), np.array(faces), paint, points.copy(), size, seed, how)


def _ball(steps: int) -> tuple[np.ndarray, np.ndarray]:
    """A ball of `8 * steps * steps` triangles, from an octahedron."""
    corners = [np.array(v, float) for v in ((1, 0, 0), (0, 1, 0), (0, 0, 1), (-1, 0, 0), (0, -1, 0), (0, 0, -1))]
    index: dict[tuple, int] = {}
    points, faces = [], []

    def at(p) -> int:
        key = tuple(np.round(p, 6))
        if key not in index:
            index[key] = len(points)
            points.append(p)
        return index[key]

    for sx in (0, 3):
        for sy in (1, 4):
            for sz in (2, 5):
                a, b, c = corners[sx], corners[sy], corners[sz]
                grid = {}
                for i in range(steps + 1):
                    for j in range(steps + 1 - i):
                        grid[i, j] = at((a * (steps - i - j) + b * i + c * j) / steps)
                for i in range(steps):
                    for j in range(steps - i):
                        tri = [grid[i, j], grid[i + 1, j], grid[i, j + 1]]
                        faces.append(tri)
                        if i + j < steps - 1:
                            faces.append([grid[i + 1, j], grid[i + 1, j + 1], grid[i, j + 1]])
    points = unit(np.array(points))
    faces = np.array(faces)
    a, b, c = (points[faces[:, i]] for i in range(3))
    inward = (np.cross(b - a, c - a) * (a + b + c)).sum(axis=1) < 0
    faces[inward] = faces[inward][:, ::-1]
    return points, faces


def rock(length: float, height: float, depth: float, paint: str, seed: int = 0, steps: int = 4, cuts: int = 9,
         square: float = 0.35, clefts: int = 0, lumps: float = 1.0, spread: bool = False, **how) -> Piece:
    """A boulder or a cobble: a ball pressed towards a block, then broken flat
    along a few planes, as real stone breaks. Its middle is at the origin."""
    rng = np.random.default_rng(seed)
    size = np.array([length, height, depth], float)
    points, faces = _ball(steps)
    # Towards a block.
    blocky = points / np.abs(points).max(axis=1, keepdims=True)
    points = points * (1 - square) + blocky * square * 0.86
    for _ in range(cuts):
        out = unit(rng.normal(size=3) * (1, 0.8, 1))
        reach = (points @ out).max() * rng.uniform(0.72, 0.93)
        over = points @ out - reach
        points = points - np.where(over > 0, over, 0)[:, None] * out * 0.94
    points += _lumps(points, seed) * 0.05 * lumps
    # Clefts running down the sides, as in the approved picture's boulders.
    for _ in range(clefts):
        way = unit(rng.normal(size=3) * (1, 0.25, 1))
        off = np.abs(points @ way - rng.uniform(-0.45, 0.45))
        points -= unit(points) * (0.085 * np.exp(-(off / 0.11) ** 2))[:, None]
    if spread:
        # It goes on down into the ground as wide as it is, and never overhangs.
        under = np.clip(-points[:, 1] / np.abs(points[:, 1]).max(), 0, 1)
        points[:, [0, 2]] *= np.minimum(1 / np.sqrt(np.maximum(1 - under ** 2, 0.05)), 1.5)[:, None] * (under > 0)[:, None] + (under <= 0)[:, None]
    low, high = points.min(axis=0), points.max(axis=0)
    points = (points - (low + high) / 2) / (high - low) * size
    return Piece(points.copy(), faces, paint, points.copy(), size, seed, how)


def _lumps(points: np.ndarray, seed: int) -> np.ndarray:
    rng = np.random.default_rng(seed + 9001)
    out = np.zeros(len(points))
    for scale in (1.6, 2.9, 4.7):
        for _ in range(3):
            out += np.sin(points @ (unit(rng.normal(size=3)) * scale) + rng.uniform(0, 6.3)) / scale
    return out[:, None] * unit(points)


# MARK: Timbers

def pole(path, radii, paint: str, seed: int = 0, sides: int = 6, caps: tuple[bool, bool] = (True, True),
         squash: float = 1.0, **how) -> Piece:
    """A round timber, rope or trunk along `path`, as thick as `radii` at each point."""
    path, radii = np.asarray(path, float), np.asarray(radii, float)
    along = unit(np.gradient(path, axis=0))
    side = unit(np.cross(along[0], (0, 1, 0) if abs(along[0][1]) < 0.9 else (1, 0, 0)))
    walked = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(path, axis=0), axis=1))])
    points, local = [], []
    for i, middle in enumerate(path):
        side = unit(side - along[i] * (side @ along[i]))
        up = np.cross(along[i], side)
        for k in range(sides):
            a = 2 * np.pi * k / sides
            points.append(middle + radii[i] * (np.cos(a) * side + squash * np.sin(a) * up))
            local.append((walked[i], radii[i] * np.cos(a), radii[i] * np.sin(a)))
    faces, charts, flat = [], [], []
    around = 2 * np.pi * radii.max() / sides
    for i in range(len(path) - 1):
        for k in range(sides):
            a, b = i * sides + k, i * sides + (k + 1) % sides
            c, d = a + sides, b + sides
            u0, u1, v0, v1 = walked[i], walked[i + 1], k * around, (k + 1) * around
            faces += [[a, c, b], [b, c, d]]
            flat += [[(u0, v0), (u1, v0), (u0, v1)], [(u0, v1), (u1, v0), (u1, v1)]]
            charts += [0, 0]
    for end, (i, cap) in enumerate(zip((0, len(path) - 1), caps)):
        if not cap:
            continue
        ring = [i * sides + k for k in range(sides)]
        first = len(points)
        points += [points[r] for r in ring]
        local += [local[r] for r in ring]
        for k in range(1, sides - 1):
            tri = [first, first + k, first + k + 1]
            tri = tri if end == 0 else tri[::-1]
            faces.append(tri)
            flat.append([(local[t][1], local[t][2]) for t in tri])
            charts.append(1 + end)
    size = np.array([walked[-1], 2 * radii.max(), 2 * radii.max()])
    piece = Piece(np.array(points), np.array(faces), paint, np.array(local), size, seed, how,
                  charts=np.array(charts), flat=np.array(flat, float))
    # The first side was only a guess at which way is out.
    out = piece.area_normals()
    middle = piece.points[piece.faces].mean(axis=1)
    nearest = path[np.linalg.norm(middle[:, None] - path[None], axis=2).argmin(axis=1)]
    barrel = piece.charts == 0
    if (out[barrel] * (middle - nearest)[barrel]).sum() < 0:
        piece.faces, piece.flat = piece.faces[:, ::-1], piece.flat[:, ::-1]
    return piece


def sheet(points, faces, paint: str, seed: int = 0, local=None, normals=None, **how) -> Piece:
    """A piece given corner by corner, painted flat from the side it faces."""
    points = np.asarray(points, float)
    local = points.copy() if local is None else np.asarray(local, float)
    return Piece(points, np.asarray(faces), paint, local, np.maximum(np.ptp(local, axis=0), 1e-3), seed, how,
                 None if normals is None else np.asarray(normals, float))
