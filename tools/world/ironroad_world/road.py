"""The road (world contract §1.3, §4.4 steps 16-17): the Barry-Goldman road
sampler, the arc table, `frame(leg, s)`, and the two small geometric helpers
§4.4 names by number (`left_perp` for step 17's wiggle/branch/shortcut
offsets, `heading_step` for step 16's integer heading walk).

Every float operation here is `+ - * /` or `sqrt`, in the order the contract
writes it; no trigonometric library function is ever called (`heading_step`
uses the pasted `SIN_E9`/`COS_E9` tables of `contract.py`).
"""

from __future__ import annotations

import math

import numpy as np

from .contract import COS_E9, SIN_E9
from .rng import mm

__all__ = ["samples", "arc_table", "frame", "left_perp", "heading_step"]

Point = tuple[int, int, int]


def _lerp_point(a: Point, b: Point, w: float) -> tuple[float, float, float]:
    """`p = a + (b - a) * w` per coordinate, `float64` (§1.3 step 1, §4.4
    step 17's control-point lerp uses the same form with `w = i / 3`).
    """
    return (
        a[0] + (b[0] - a[0]) * w,
        a[1] + (b[1] - a[1]) * w,
        a[2] + (b[2] - a[2]) * w,
    )


def _knot_distance(a: Point, b: Point) -> float:
    """`d(A, B) = sqrt(sqrt(dx*dx + dy*dy + dz*dz))` (§1.3 step 2), `float64`,
    `pow` never used -- two `sqrt` calls.
    """
    dx = float(b[0] - a[0])
    dy = float(b[1] - a[1])
    dz = float(b[2] - a[2])
    return math.sqrt(math.sqrt(dx * dx + dy * dy + dz * dz))


def _barry_goldman_scalar(
    p0: float, p1: float, p2: float, p3: float,
    t0: float, t1: float, t2: float, t3: float,
    t: float,
) -> float:
    """One coordinate of the §1.3 step 3 recursion, each line evaluated left
    to right in `float64`, exactly as the contract writes it.
    """
    a1 = ((t1 - t) / (t1 - t0)) * p0 + ((t - t0) / (t1 - t0)) * p1
    a2 = ((t2 - t) / (t2 - t1)) * p1 + ((t - t1) / (t2 - t1)) * p2
    a3 = ((t3 - t) / (t3 - t2)) * p2 + ((t - t2) / (t3 - t2)) * p3
    b1 = ((t2 - t) / (t2 - t0)) * a1 + ((t - t0) / (t2 - t0)) * a2
    b2 = ((t3 - t) / (t3 - t1)) * a2 + ((t - t1) / (t3 - t1)) * a3
    c = ((t2 - t) / (t2 - t1)) * b1 + ((t - t1) / (t2 - t1)) * b2
    return c


def samples(control_mm) -> np.ndarray:
    """The road samples of §1.3: an `(K, 3)` `int64` array, the polyline
    through the leg's integer control points `control_mm` (`n >= 2`).

    For `n == 2` this is the 65-point straight lerp of step 1. For `n > 2`
    each of the `n - 1` segments contributes its own Barry-Goldman
    evaluation at `i = 0 .. 64` (step 3); the contract notes "the last sample
    of one segment is the first of the next", so -- to avoid emitting the
    same integer point twice, which would otherwise make every internal
    joint a zero-length consecutive-sample pair and fail W-ROAD-03 on every
    multi-segment leg -- segment `k > 0` starts at `i = 1`, dropping the
    duplicate of the previous segment's `i = 64`. This is the literal reading
    of that parenthetical, not a separate rule the contract states; flagged
    as a resolved ambiguity.
    """
    points = [tuple(int(c) for c in p) for p in control_mm]
    n = len(points)
    if n < 2:
        raise ValueError(f"samples: control_mm needs at least 2 points, got {n}")

    if n == 2:
        p0, p1 = points
        out = []
        for i in range(65):
            w = i / 64
            out.append(tuple(mm(c) for c in _lerp_point(p0, p1, w)))
        return np.array(out, dtype=np.int64)

    phantom_pre = (2 * points[0][0] - points[1][0], 2 * points[0][1] - points[1][1], 2 * points[0][2] - points[1][2])
    phantom_post = (
        2 * points[-1][0] - points[-2][0],
        2 * points[-1][1] - points[-2][1],
        2 * points[-1][2] - points[-2][2],
    )

    def get_p(idx: int) -> Point:
        if idx == -1:
            return phantom_pre
        if idx == n:
            return phantom_post
        return points[idx]

    t: dict[int, float] = {0: 0.0}
    for i in range(0, n - 1):
        t[i + 1] = t[i] + _knot_distance(get_p(i), get_p(i + 1))
    t[-1] = 0.0 - _knot_distance(get_p(-1), get_p(0))
    t[n] = t[n - 1] + _knot_distance(get_p(n - 1), get_p(n))

    out = []
    for k in range(0, n - 1):
        p0, p1, p2, p3 = get_p(k - 1), get_p(k), get_p(k + 1), get_p(k + 2)
        t0, t1, t2, t3 = t[k - 1], t[k], t[k + 1], t[k + 2]
        start_i = 0 if k == 0 else 1
        for i in range(start_i, 65):
            tt = t[k] + (t[k + 1] - t[k]) * (i / 64)
            pt = tuple(
                _barry_goldman_scalar(p0[c], p1[c], p2[c], p3[c], t0, t1, t2, t3, tt)
                for c in range(3)
            )
            out.append(tuple(mm(c) for c in pt))
    return np.array(out, dtype=np.int64)


def arc_table(samples_arr) -> np.ndarray:
    """The arc table of §1.3 step 5: cumulative chord length in millimetres,
    each chord `mm(sqrt(dx*dx + dy*dy + dz*dz))` with the sum of squares in
    integers. `arc_table[0] == 0`; `arc_table[-1]` is the leg's `arc_mm`.
    """
    pts = [tuple(int(c) for c in p) for p in samples_arr]
    table = [0]
    for i in range(1, len(pts)):
        dx = pts[i][0] - pts[i - 1][0]
        dy = pts[i][1] - pts[i - 1][1]
        dz = pts[i][2] - pts[i - 1][2]
        chord = mm(math.sqrt(float(dx * dx + dy * dy + dz * dz)))
        table.append(table[-1] + chord)
    return np.array(table, dtype=np.int64)


def frame(leg_samples, arc, s_mm: int):
    """`frame(leg, s)` (§1.3): the road frame at `0 <= s <= L`. Returns
    `(origin, X, Y, Z)`: `origin` an `(x_mm, y_mm, z_mm)` int tuple (`mm()` of
    the interpolated position), `X`/`Y`/`Z` unit `(float, float, float)`
    tuples forming the orthonormal road frame of §1.2 (`+Z = T_h`,
    `+Y = (0, 1, 0)`, `+X = Y x Z`).
    """
    pts = [tuple(int(c) for c in p) for p in leg_samples]
    arc_list = [int(v) for v in arc]
    length = arc_list[-1]
    if s_mm < 0 or s_mm > length:
        raise ValueError(f"frame: s_mm={s_mm} outside [0, {length}]")

    idx = None
    for i in range(len(arc_list) - 1):
        if arc_list[i + 1] >= s_mm:
            idx = i
            break
    if idx is None:
        idx = len(arc_list) - 2

    a = pts[idx]
    b = pts[idx + 1]
    s_a, s_b = arc_list[idx], arc_list[idx + 1]
    if s_b == s_a:
        p = (float(a[0]), float(a[1]), float(a[2]))
    else:
        frac = (s_mm - s_a) / (s_b - s_a)
        p = _lerp_point(a, b, frac)
    origin = tuple(mm(c) for c in p)

    tx, ty, tz = (b[0] - a[0], b[1] - a[1], b[2] - a[2])
    horiz_len = math.sqrt(float(tx * tx + tz * tz))
    th = (tx / horiz_len, 0.0, tz / horiz_len)
    z_axis = th
    y_axis = (0.0, 1.0, 0.0)
    x_axis = (th[2], 0.0, -th[0])
    return origin, x_axis, y_axis, z_axis


def left_perp(a, b) -> tuple[float, float, float]:
    """The unit left-perpendicular of the integer XZ chord `a -> b` (§4.4
    step 17): `dx, dz` the chord's integer components,
    `len = sqrt(dx*dx + dz*dz)` in `float64`, `X_leg = (dz/len, 0, -dx/len)`.
    Used for wiggle (step 17), branch offsets (step 18) and shortcut offsets
    (step 19).
    """
    dx = float(b[0] - a[0])
    dz = float(b[2] - a[2])
    length = math.sqrt(dx * dx + dz * dz)
    return (dz / length, 0.0, -dx / length)


def heading_step(x: int, z: int, l_mm: int, theta: int) -> tuple[int, int]:
    """§4.4 step 16's integer heading walk, in integer arithmetic throughout
    (no trigonometric library function; `SIN_E9`/`COS_E9` are the pasted
    tables). `//` floors exactly as written -- this is not "round to
    nearest" for a negative numerator (that would need a different formula);
    the contract's formula is implemented literally.
    """
    sin_e9 = SIN_E9[theta]
    cos_e9 = COS_E9[theta]
    sgn = -1 if sin_e9 < 0 else (1 if sin_e9 > 0 else 0)
    x_new = x + (l_mm * sin_e9 + sgn * 500_000_000) // 1_000_000_000
    z_new = z + (l_mm * cos_e9 + 500_000_000) // 1_000_000_000
    return x_new, z_new
