"""The land and the road through it, as `vista_land` in `VistaShaders.metal`
paints them: the same sums in the same order, so that a picture made here shows
the ground a phone shows. Change one and change the other.
"""
from __future__ import annotations

import numpy as np

F = np.float32


def _fract(x):
    return x - np.floor(x)


def _step(low, high, x):
    t = np.clip((x - low) / (high - low), 0, 1)
    return t * t * (3 - 2 * t)


def _mix(a, b, t):
    return a + (b - a) * t


def name(cell: np.ndarray) -> np.ndarray:
    """`vista_hash`: a number from 0 to 1 for a cell."""
    p = _fract(np.stack([cell[:, 0], cell[:, 1], cell[:, 0]], axis=1).astype(F) * F(0.1031))
    p = p + (p * (p[:, [1, 2, 0]] + F(33.33))).sum(axis=1, keepdims=True)
    return _fract((p[:, 0] + p[:, 1]) * p[:, 2])


def noise(at: np.ndarray) -> np.ndarray:
    """`vista_noise`: smooth, 0 to 1, over a grid one unit across."""
    at = at.astype(F)
    cell = np.floor(at)
    part = at - cell
    part = part * part * (3 - 2 * part)
    corner = lambda x, y: name(cell + np.array([x, y], F))
    return _mix(_mix(corner(0, 0), corner(1, 0), part[:, 0]), _mix(corner(0, 1), corner(1, 1), part[:, 0]), part[:, 1])


def stones(at: np.ndarray, chance) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """`vista_stones`: at most one small stone to a cell. How much of it covers
    a point, how much of the bed it is pressed into, and how light it is."""
    cell = np.floor(at.astype(F))
    part = at - cell
    lies = (name(cell + 41) < chance).astype(F)
    size = _mix(F(0.13), F(0.30), name(cell + 83))
    middle = np.stack([_mix(F(0.32), F(0.68), name(cell + 11)), _mix(F(0.32), F(0.68), name(cell + 59))], axis=1)
    off = part - middle
    off[:, 0] *= _mix(F(0.75), F(1.3), name(cell + 29))
    # Not quite round: broken to a few flat sides.
    way = np.arctan2(off[:, 1], off[:, 0])
    far = np.linalg.norm(off, axis=1) / size * (1 + 0.10 * np.cos(way * 3 + name(cell + 5) * 6) + 0.06 * np.cos(way * 5))
    return lies * (1 - _step(0.82, 1.0, far)), lies * (1 - _step(0.9, 1.75, far)), _mix(F(0.42), F(1.30), name(cell + 97)) * (1.16 - 0.42 * far * far)


def land(at: np.ndarray, ground: np.ndarray, earth: np.ndarray, road: np.ndarray, across: np.ndarray) -> np.ndarray:
    """`at` is in metres; `ground` and `earth` are linear light; `road` is 1 on
    the road and 0 off it, slowly between; `across` is metres from its middle."""
    broad, middle, fine, grit = noise(at * 0.8 + 17), noise(at * 2.7), noise(at * 9.0), noise(at * 31.0)
    # The edge: broken by what grows in from the side, most where it is least decided.
    loose = 4 * road * (1 - road)
    on = _step(0.42, 0.58, road + loose * ((middle - 0.5) * 0.80 + (fine - 0.5) * 0.55))

    # Two ruts where carts have gone, coming and going, and the earth they threw up.
    side = np.abs(across + (broad - 0.5) * 0.22 + (middle - 0.5) * 0.10)
    worn = _step(0.08, 0.42, broad) * _mix(0.60, 1.0, fine)
    rut = np.exp(-((side - 0.34) / 0.08) ** 2) * worn
    lip = np.exp(-((side - 0.50) / 0.07) ** 2) * worn
    soil = earth * (_mix(0.66, 1.28, 0.40 * middle + 0.35 * fine + 0.25 * grit) * (1 - 0.44 * rut + 0.20 * lip)
                    * _mix(0.70, 1.0, _step(0.45, 0.95, road)))[:, None]
    grey = earth.mean(axis=1, keepdims=True)
    for scale, chance in ((5.5, 0.26), (13.0, 0.42)):
        cover, bed, light = stones(at * scale + 3, chance * _mix(1.25, 0.55, _step(0.5, 1.0, road)) * (1 - 0.6 * rut))
        soil = soil * (1 - 0.55 * bed)[:, None]
        soil = _mix(soil, _mix(earth, grey, 0.62) * light[:, None], cover[:, None])

    # What grows: dark between the tufts and lit on them, never one flat green.
    tuft = noise(at * 4.6 + 7)
    blade = noise(np.stack([at[:, 0] * 41 + 9 * tuft, at[:, 1] * 15], axis=1))
    value = 0.50 * tuft + 0.32 * blade + 0.18 * fine
    growth = ground * _mix(0.26, 1.30, _step(0.22, 0.92, value))[:, None]
    growth = growth + earth * (0.20 * _step(0.62, 0.92, value) * (0.4 + 0.6 * broad))[:, None]
    bare = _step(0.50, 0.70, noise(at * 1.9 + 31)) * 0.70
    growth = _mix(growth, soil * 0.60, bare[:, None])
    # It hangs over the road's edge, and shades it.
    return _mix(growth, soil * (1 - 0.42 * (1 - _step(0.50, 0.80, road + loose * (middle - 0.5) * 0.8)))[:, None], on[:, None])
