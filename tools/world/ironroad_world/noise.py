"""Value noise (world contract §8.2): `noise2(streams, x, y)`, the only noise
function the contract defines. Used by terrain (§6.3) on world-space
coordinates and nowhere else needs a second noise function.

`noise2` never calls a trigonometric library function; its only float
operations are `+ - * /` and the quintic fade `q`, exactly as §8.2 writes
them, in the order written.
"""

from __future__ import annotations

import math

from .rng import Streams


def _fade(t: float) -> float:
    """`q(t) = t^3 * (t * (t * 6 - 15) + 10)` (§8.2), evaluated exactly as written."""
    return t * t * t * (t * (t * 6 - 15) + 10)


def _lerp(a: float, b: float, w: float) -> float:
    return a + (b - a) * w


def _lattice(streams: Streams, i: int, j: int) -> float:
    """`v(i, j) = draw("noise", 0, 65535, i, j) / 65535` (§8.2), drawn at most
    once per `(i, j)` per `Streams` instance and cached on it.
    """
    key = (i, j)
    cache = streams.noise_lattice
    value = cache.get(key)
    if value is None:
        value = streams.draw("noise", 0, 65535, i, j) / 65535
        cache[key] = value
    return value


def noise2(streams: Streams, x: float, y: float) -> float:
    """`noise2(x, y)` per §8.2: bilinear interpolation of four memoised lattice
    corners, blended by the quintic fade of the fractional part. Always in
    `[0, 1]`.
    """
    i = math.floor(x)
    j = math.floor(y)
    fx = x - i
    fy = y - j
    v00 = _lattice(streams, i, j)
    v10 = _lattice(streams, i + 1, j)
    v01 = _lattice(streams, i, j + 1)
    v11 = _lattice(streams, i + 1, j + 1)
    qx = _fade(fx)
    qy = _fade(fy)
    return _lerp(_lerp(v00, v10, qx), _lerp(v01, v11, qx), qy)
