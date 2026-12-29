"""An animal's body from its bones: soft limbs run together into one coat.

Every part of the body is a thickness along a bone. Added together, with the
joins smoothed as flesh smooths them, they say how far any point is from the
coat; the mesh is laid where that is nought. A corner goes with the bones whose
flesh it is made of, so nobody has to paint a weight by hand. Metres; the front
is +Z, up is +Y and the animal's left is +X.
"""
from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from ironroad_props.shape import unit


@dataclass(frozen=True)
class Flesh:
    """A round limb from one point to another, as thick as `thick` at each end."""
    joint: str
    start: tuple[float, float, float]
    end: tuple[float, float, float]
    thick: tuple[float, float]
    #: How much wider than deep it is across, and front to back.
    wide: float = 1.0
    deep: float = 1.0
    #: How softly it runs into what is there already.
    soft: float = 0.02
    #: Which limb it belongs to; two limbs never run into each other.
    limb: str = "body"
    #: How softly the limb it begins runs into the trunk.
    joins: float = 0.035

    def far(self, p: np.ndarray) -> np.ndarray:
        size = np.array([self.wide, 1, self.deep])
        a, b, q = np.asarray(self.start) / size, np.asarray(self.end) / size, p / size
        along = b - a
        t = np.clip((q - a) @ along / max(along @ along, 1e-12), 0, 1)
        away = np.linalg.norm(q - a - t[..., None] * along, axis=-1)
        return (away - (self.thick[0] + (self.thick[1] - self.thick[0]) * t)) * min(self.wide, self.deep, 1)


def mirrored(flesh: list[Flesh]) -> list[Flesh]:
    """The same on the right: names end in L or R."""
    def other(p):
        return (-p[0], p[1], p[2])
    return [Flesh(f.joint[:-1] + "R", other(f.start), other(f.end), f.thick, f.wide, f.deep, f.soft, f.limb[:-1] + "R", f.joins)
            for f in flesh]


def _runs_into(a: np.ndarray, b: np.ndarray, soft: float) -> np.ndarray:
    h = np.clip(0.5 + 0.5 * (a - b) / soft, 0, 1)
    return a + (b - a) * h - soft * h * (1 - h)


def far(p: np.ndarray, flesh: list[Flesh]) -> np.ndarray:
    """Metres from the coat, below nought inside it. In order, so a leg runs into
    the body and never into the other leg."""
    trunk = None
    limbs: dict[str, np.ndarray] = {}
    joins: dict[str, float] = {}
    for one in flesh:
        d = one.far(p)
        if one.limb in ("body", "head"):
            trunk = d if trunk is None else _runs_into(trunk, d, one.soft)
        else:
            limb = one.limb
            joins.setdefault(limb, one.joins)
            limbs[limb] = d if limb not in limbs else _runs_into(limbs[limb], d, one.soft)
    whole = trunk
    for limb, d in limbs.items():
        whole = np.minimum(whole, _runs_into(trunk, d, joins[limb]))
    return whole


def mesh(flesh: list[Flesh], cell: float) -> tuple[np.ndarray, np.ndarray]:
    """The coat as corners and triangles, by surface nets."""
    ends = np.array([p for f in flesh for p in (f.start, f.end)])
    thick = max(max(f.thick) for f in flesh) * 1.3 + 2 * cell
    low = ends.min(axis=0) - thick
    count = np.ceil((np.ptp(ends, axis=0) + 2 * thick) / cell).astype(int) + 1
    # Even across, so that its left and right are the same.
    low[0] = -(count[0] - 1) * cell / 2
    grid = np.stack(np.meshgrid(*[low[i] + np.arange(count[i]) * cell for i in range(3)], indexing="ij"), axis=-1)
    value = far(grid.reshape(-1, 3), flesh).reshape(count)
    inside = value < 0

    corner = [(i, j, k) for i in (0, 1) for j in (0, 1) for k in (0, 1)]
    held = np.stack([inside[i:count[0] - 1 + i, j:count[1] - 1 + j, k:count[2] - 1 + k] for i, j, k in corner])
    crossed = held.any(axis=0) & ~held.all(axis=0)
    cells = np.argwhere(crossed)
    number = np.full(crossed.shape, -1)
    number[crossed] = np.arange(len(cells))
    points = low + (cells + 0.5) * cell
    # Onto the coat itself, but never out of its own cell by much.
    for _ in range(6):
        d = far(points, flesh)
        slope = np.stack([(far(points + step, flesh) - far(points - step, flesh)) / 2e-3 for step in np.eye(3) * 1e-3], axis=1)
        points -= np.clip((d / np.maximum((slope ** 2).sum(axis=1), 0.2))[:, None] * slope, -cell / 2, cell / 2)

    faces = []
    for axis in range(3):
        u, v = (axis + 1) % 3, (axis + 2) % 3
        near = [slice(None)] * 3
        near[axis] = slice(0, count[axis] - 1)
        ahead = [slice(None)] * 3
        ahead[axis] = slice(1, count[axis])
        one, two = inside[tuple(near)], inside[tuple(ahead)]
        at = np.argwhere(one != two)
        at = at[(at[:, u] > 0) & (at[:, v] > 0) & (at[:, u] < count[u] - 1) & (at[:, v] < count[v] - 1)]
        ring = []
        for du, dv in ((0, 0), (1, 0), (1, 1), (0, 1)):
            c = at.copy()
            c[:, u] -= du
            c[:, v] -= dv
            ring.append(number[c[:, 0], c[:, 1], c[:, 2]])
        ring = np.stack(ring, axis=1)
        outward = one[at[:, 0], at[:, 1], at[:, 2]]
        ring = np.where(outward[:, None], ring, ring[:, ::-1])
        # Split along the shorter way across.
        p = points[ring]
        first = np.linalg.norm(p[:, 0] - p[:, 2], axis=1) <= np.linalg.norm(p[:, 1] - p[:, 3], axis=1)
        faces.append(np.where(first[:, None], ring[:, [0, 1, 2]], ring[:, [0, 1, 3]]))
        faces.append(np.where(first[:, None], ring[:, [0, 2, 3]], ring[:, [1, 2, 3]]))
    return points, np.concatenate(faces)


def weights(p: np.ndarray, flesh: list[Flesh], names: list[str], blend: float = 0.022) -> tuple[np.ndarray, np.ndarray]:
    """The four joints each corner goes with, and how much with each."""
    near = np.full((len(p), len(names)), np.inf)
    for one in flesh:
        at = names.index(one.joint)
        near[:, at] = np.minimum(near[:, at], one.far(p))
    share = np.exp(-np.clip(near - near.min(axis=1, keepdims=True), 0, 1) / blend * 2)
    share[share < 0.03] = 0
    # A corner on one leg has nothing to do with the leg beside it.
    side = np.array([(1 if n.endswith("L") else -1 if n.endswith("R") else 0) for n in names])
    share *= (side[None] * np.sign(np.where(np.abs(p[:, :1]) < 0.004, 0, p[:, :1])) >= 0)
    four = np.argsort(-share, axis=1, kind="stable")[:, :4]
    held = np.take_along_axis(share, four, axis=1)
    return four, held / held.sum(axis=1, keepdims=True)


def parts(p: np.ndarray, faces: np.ndarray, flesh: list[Flesh]) -> np.ndarray:
    """For each face the part of the painting it is on: the joint of the flesh
    nearest to it, so that a foot is never painted over the haunch above it."""
    names = sorted({f.joint for f in flesh})
    middle = p[faces].mean(axis=1)
    near = np.full((len(faces), len(names)), np.inf)
    for one in flesh:
        at = names.index(one.joint)
        near[:, at] = np.minimum(near[:, at], one.far(middle))
    return near.argmin(axis=1)


def lie(at: np.ndarray, flesh: list[Flesh]) -> np.ndarray:
    """Where a point is in its own hair: along the lock, and across it. Hair lies
    back along the body and the tail, and down the legs."""
    near, best = np.full(len(at), np.inf), np.zeros((len(at), 3))
    for one in flesh:
        d = one.far(at)
        way = np.asarray(one.end, float) - np.asarray(one.start, float)
        way /= max(np.linalg.norm(way), 1e-9)
        lies = at - (at @ way)[:, None] * way * 0.80
        best = np.where((d < near)[:, None], lies, best)
        near = np.minimum(near, d)
    return best


def smooth(p: np.ndarray, faces: np.ndarray) -> np.ndarray:
    area = np.cross(p[faces[:, 1]] - p[faces[:, 0]], p[faces[:, 2]] - p[faces[:, 0]])
    out = np.zeros_like(p)
    for i in range(3):
        np.add.at(out, faces[:, i], area)
    return unit(out)
