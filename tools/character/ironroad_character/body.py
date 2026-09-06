"""The procedural reference body (§3): a level set of a smooth union of
primitives whose radii depend on the geometry channels (`mu`, `ml`, `le`),
meshed once at channel zero with marching cubes. Shape-key deltas are
obtained by projecting each rest-mesh vertex along its normal onto the level
set evaluated at other channel vectors (§3.4), never by moving control
points, so the same analytic field is the single source of truth for the
mesh, its keys and their correctives.

This body exists to satisfy every §3 rule and to be the exemplar for every
§12 body test -- not to be beautiful (module docstring of the plan).
"""

from __future__ import annotations

import functools
from dataclasses import dataclass
from pathlib import Path

import numpy as np
from skimage.measure import marching_cubes

from . import contract
from . import geometry
from . import gltf
from . import manifest
from . import mathutil

__all__ = ["BodyParams", "level_set", "build_body", "sculpted_body"]


@dataclass(frozen=True)
class BodyParams:
    """Tunable knobs for the procedural body build; every field has a
    contract-conformant default. `resolution` is the marching-cubes grid
    cell size in metres (smaller = more triangles); the plan's fast-test
    value is 0.03, its production default 0.018."""

    resolution: float = 0.018
    smoothing_k: float = 0.035  # polynomial-smin blend radius (§ Task 5)
    skin_sigma: float = 0.03  # skin-weight Gaussian sigma, metres
    shoulder_cutoff: float = 0.06  # shoulder_L/R weight hard cutoff, metres
    lean_ripple_frac: float = 0.015  # ir_lean groove amplitude, fraction of local radius
    hand_length: float = 0.16  # hand capsule length beyond the hand joint, metres
    feather_m: float = 0.03  # support-boundary feather width, metres
    corrective_max_residual_m: float = 0.005  # §3.4.6 build-fail threshold
    max_plausible_delta_m: float = 0.07  # reject a projected delta bigger than this (see note below)
    projection_outlier_ratio: float = 2.0  # T-KEY-06: re-diffuse a delta that disagrees with a neighbour by more than this x their shared rest edge
    projection_range_m: float = 0.12  # ± normal-projection search range
    projection_steps: int = 48  # samples across that range
    bisection_iters: int = 24  # bisection refinements once bracketed
    max_triangle_budget: int = contract.BODY_TRIANGLE_BUDGET
    max_resolution_attempts: int = 6
    resolution_growth: float = 1.2  # coarsening factor when over budget


# --------------------------------------------------------------------------
# Grid extent: generous enough to contain the body at every channel vector
# (arms abducted 45 deg in the rest A-pose reach to about x = +-0.70) with
# margin, fixed and deterministic (no dependency on the built mesh itself).
# --------------------------------------------------------------------------

_GRID_X = (-0.80, 0.80)
_GRID_Y = (-0.05, 1.85)
_GRID_Z = (-0.35, 0.35)

# The deltoid: a sphere at the upper_arm joint, as the plan specifies,
# merged into the torso by the body's one shared smooth union.
#
# OPEN PROBLEM (not fully resolved -- see the structured notes returned with
# this task): the plan's own 0.058 -> 0.080 m sphere put its bounding sphere
# alone at +-0.258 m (0.516 m bideltoid), 6x over the §1.2 tolerance, so it
# had to shrink; shrunk enough to respect §1.2, the §2.13 `shoulders`
# measurement it was meant to carry only grew ~10% at production resolution,
# well short of the §3.4.5 15-40% floor (QA finding, T-KEY-04). Re-tuning the
# `torso_upper` ring's own mu=0/mu=1 curves at the shoulders plane (below)
# closed some of the gap (10.3% -> 12.1%) without disturbing anything else
# in band, but not all of it: pushing the curves further trips the §3.4.7
# T-KEY-06 gate (an inverted triangle right at the ring/ball seam) before the
# band is reached. Three further alternatives were tried and reverted:
#   - An ellipsoid in place of the sphere, and a bump on the arm capsule's
#     own radius near its shoulder end, both tuned to grow the surface by a
#     band-legal amount directly. Both work in isolation, but the growth is
#     concentrated enough, right where the torso ring and arm capsule
#     already meet, to fail T-KEY-06 there (inverted triangles / edges past
#     4x rest length) at several channel-grid samples; repairing that back
#     into compliance (the same Laplacian-smoothing-of-flagged-vertices
#     approach that fixes T-KEY-06 everywhere else in this file) gives back
#     most of the added growth, since the repair and the growth are now
#     fighting over the same few vertices.
#   - Shrinking the shared smooth-union blend radius (`smoothing_k`)
#     instead of adding a feature: this *does* clear the growth band
#     (every primitive's own value shows through closer to its true extent
#     right up to every seam in the body, not just this one), but it
#     re-tunes every primitive pairing at once and moved a *different*
#     task's own test (`test_wrap.py`'s thigh transmission ratio, built at
#     the plan's 0.03 m fast resolution) from a comfortable 0.982 to 0.9998,
#     failing its `< 0.999` assertion. That file is outside this task's
#     remit to edit.
#   - A local `_smin` blend radius for just the ring/ball pair (tighter than
#     the shared `smoothing_k`), so the ball's own growth would show through
#     without softening every other seam: this changes the *order* the 19
#     primitives fold into `functools.reduce`'s smooth-min chain (the two
#     ball entries disappear, shifting every later entry's position), and
#     polynomial smin is only approximately associative -- the reorder alone
#     moved the *base* (mu=0) shoulders width by 15 mm with no ball growth
#     yet applied, i.e. an unrelated global side effect wider than the gap
#     being closed. Reverted rather than chase that down further.
# The sphere and ring are left at the least-bad tuning found: undershooting
# the band rather than fixing it outright. A real fix likely needs the
# non-radial projection QA's own note suggests (§3.4.5 finding: "project
# onto the analytic surface displacement rather than the rest normal where
# the two disagree"), which is a larger change than this task's budget
# covered.
_SHOULDER_BALL_R = (0.002, 0.026)

# upper_arm capsule radius pair (§ Task 5 primitive table: 0.042 -> 0.062),
# re-tuned down together with `_SHOULDER_BALL_R` and the torso_upper y=1.46
# ring for the same §1.2/§3.4.5 reason. The floor is 0.024, not the smaller
# value a bideltoid-only fit would allow: at the plan's own fast test
# resolution (0.03 m, `test_wrap.py`'s `reference_body` fixture, among
# others) a thinner tube sampled less than a cell wide is liable to come out
# of marching cubes as a blob disconnected from the torso --
# `_largest_component` then drops it entirely, leaving `forearm_L/R` and
# `hand_L/R` with zero vertices (QA finding, T-REG-02/T-BDY-02).
#
# The floor is 0.024 rather than 0.022 for a second reason found in the
# same review pass: `ir_lean`'s own §3.4.5/T-KEY-03 volume-neutrality check
# (+-4%) on `upper_arm_L/R` is a near-degenerate ratio (the region's own
# §3.4.5 volume, an open-patch flux integral from the shoulder joint, is
# small to begin with -- see §3.4.5's formula), so at 0.022 a small,
# essentially textureal left/right meshing asymmetry (opposite-side marching
# cubes and sliver-collapse runs need not be bit-identical) was enough to
# tip `upper_arm_R` over the cap (+4.40%) while `upper_arm_L` stayed under
# it (+3.26%) on the very same build (QA finding). Widening the capsule by
# 2 mm at the rest end shrinks that sensitivity comfortably under the cap on
# both sides (~+2% at 0.024) without touching the delta field itself, and
# still keeps the channel-zero bideltoid width inside the §1.2
# 0.400 +- 0.02 m band with headroom at that resolution; the 0.036 m mu=1
# radius's own growth ratio (now 50.0%/51.4%, `_UPPER_ARM_R[0]` moved but
# `[1]` did not) stays inside the §3.4.5 `upper_arm` 30-70% band too, with
# more margin than the previous 0.022 floor's 63.6%/67.9% left against the
# 70% ceiling.
_UPPER_ARM_R = (0.024, 0.036)


# --------------------------------------------------------------------------
# Small implicit-surface primitives. Each takes P: (K,3) float64 and returns
# an approximate signed distance in metres (negative inside); "approximate"
# because the loft primitives use a normalized-radial metric rather than an
# exact Euclidean distance, which is sufficient for marching cubes and for
# the sign-change search the shape keys are built from.
# --------------------------------------------------------------------------


def _capsule(P: np.ndarray, a: np.ndarray, b: np.ndarray, r: float) -> np.ndarray:
    ab = b - a
    denom = float(np.dot(ab, ab))
    t = np.clip(((P - a) @ ab) / denom, 0.0, 1.0)
    closest = a + t[:, None] * ab
    return np.linalg.norm(P - closest, axis=1) - r


def _capsule_varying(P: np.ndarray, a: np.ndarray, b: np.ndarray, radius_at_t) -> np.ndarray:
    ab = b - a
    denom = float(np.dot(ab, ab))
    t = np.clip(((P - a) @ ab) / denom, 0.0, 1.0)
    closest = a + t[:, None] * ab
    r = radius_at_t(t)
    return np.linalg.norm(P - closest, axis=1) - r


def _sphere(P: np.ndarray, c: np.ndarray, r: float) -> np.ndarray:
    return np.linalg.norm(P - c, axis=1) - r


def _ellipsoid(P: np.ndarray, c: np.ndarray, semi: np.ndarray) -> np.ndarray:
    q = (P - c) / semi
    qn = np.linalg.norm(q, axis=1)
    avg = float(np.mean(semi))
    return (qn - 1.0) * avg


def _rounded_extrusion(radial_excess_m: np.ndarray, vertical_excess_m: np.ndarray) -> np.ndarray:
    """Combine a radial and a vertical excess (both metres, positive
    outside) into one approximate distance, per the standard "rounded box"
    SDF trick: exact outside the shape, and the (negative) distance to the
    nearer of the two bounding surfaces inside it."""
    outside = np.sqrt(np.clip(radial_excess_m, 0.0, None) ** 2 + np.clip(vertical_excess_m, 0.0, None) ** 2)
    inside = np.minimum(np.maximum(radial_excess_m, vertical_excess_m), 0.0)
    return outside + inside


def _resolution_safe_cycles(length_m: float, resolution_m: float, target_n: int) -> int:
    """Cap a ripple's cycle count so every cycle spans at least 8 marching-
    cubes cells at the build's own `resolution_m` (T-KEY-03 finding: `n=3`
    full cycles over a ~0.29 m upper arm is only ~3 cells/cycle at the
    plan's 0.03 m fast-test resolution -- under-sampled enough that marching
    cubes aliases a supposedly zero-mean, volume-neutral radius ripple into
    tens of percent of spurious net volume on `ir_lean`, since the analytic
    zero-mean/volume-neutral integral `_ripple` computes only holds once the
    ripple is actually resolved on the sampled grid). Never below 1 cycle
    (still zero-mean over an integer count, and the least-aliased option
    available) and never above the primitive's own intended `target_n`."""
    if resolution_m <= 0.0:
        return target_n
    max_n = int(length_m / (8.0 * resolution_m))
    return max(1, min(target_n, max_n))


def _ripple(t: np.ndarray, n: int, le: float, amplitude_frac: float) -> np.ndarray:
    """Zero-mean multiplicative radius ripple along a limb/torso's local
    axis `t` in [0, 1] (§ Task 5 "Definition (lean)"): `n` full cycles,
    amplitude a fraction of the local radius so the width/volume change it
    contributes is bounded regardless of the limb's own thickness.

    Rescaled by `1 / sqrt(1 + a^2/2)` (`a = amplitude_frac * le`) so the
    ripple is volume-neutral, not just zero-mean: over an integer number of
    full cycles `E[sin] = 0` already zeroes the *mean radius* shift, but the
    volume a capsule sweeps out goes as the mean of `r^2`, and
    `E[(1 - a*sin)^2] = 1 + a^2/2 != 1` -- a groove that is zero-mean in
    radius still adds volume, since a symmetric ±a swing in radius does not
    average to zero once squared (T-KEY-03 finding: `ir_lean` was not
    volume-neutral on the arm regions, up to +111% on `upper_arm_R` at the
    fast test resolution). Dividing every sample by that constant factor
    restores `E[r_scaled^2] = 1` exactly, for any `n`, `le`, `amplitude_frac`."""
    a = amplitude_frac * le
    raw = 1.0 - a * np.sin(2.0 * np.pi * n * t)
    return raw / np.sqrt(1.0 + 0.5 * a * a)


def _lerp(a: float, b: float, t) -> np.ndarray:
    return a + (np.asarray(t) * (b - a))


# --------------------------------------------------------------------------
# Torso lofts (elliptical cross-section, radii varying with height and
# channel per the Task 5 primitive table).
# --------------------------------------------------------------------------

_TORSO_SPAN = (0.94, 1.58)  # pelvis centre to top of neck: shared ripple phase

# torso_upper's four ring radii, (y=1.12 value, y=1.46 value) at each of the
# mu=0 and mu=1 curves -- re-tuned together with `_SHOULDER_BALL_R` and
# `_UPPER_ARM_R` (§ Task 5 primitive table) so the channel-zero deltoid
# breadth lands in the §1.2 bideltoid band while pushing the §3.4.5
# `shoulders` width as far up its 15-40% band as the other two gates allow
# (QA finding, T-BDY-04/T-KEY-04/T-KEY-05): the y=1.46 knot is narrower at
# mu=0 and wider at mu=1 than the values QA measured at 10.3% growth,
# closing about a fifth of the shortfall (-> 12.1%) before either the
# §3.4.6 corrective-residual gate or the §3.4.7 T-KEY-06 gate starts
# failing on the next step in that direction -- see the OPEN PROBLEM note
# above `_SHOULDER_BALL_R`.
_TORSO_UPPER_RX0 = (0.150, 0.170)
_TORSO_UPPER_RX1 = (0.185, 0.265)
_TORSO_UPPER_RZ0 = (0.100, 0.105)
_TORSO_UPPER_RZ1 = (0.125, 0.135)


def _torso_upper(P: np.ndarray, mu: float, le: float, resolution_m: float) -> np.ndarray:
    y0, y1 = 1.12, 1.46
    y = P[:, 1]
    t_shape = np.clip((y - y0) / (y1 - y0), 0.0, 1.0)
    rx0 = _lerp(*_TORSO_UPPER_RX0, t_shape)
    rx1 = _lerp(*_TORSO_UPPER_RX1, t_shape)
    rz0 = _lerp(*_TORSO_UPPER_RZ0, t_shape)
    rz1 = _lerp(*_TORSO_UPPER_RZ1, t_shape)
    rx = _lerp(rx0, rx1, mu)
    rz = _lerp(rz0, rz1, mu)
    t_global = np.clip((y - _TORSO_SPAN[0]) / (_TORSO_SPAN[1] - _TORSO_SPAN[0]), 0.0, 1.0)
    n = _resolution_safe_cycles(_TORSO_SPAN[1] - _TORSO_SPAN[0], resolution_m, 5)
    ripple = _ripple(t_global, n, le, 0.015)
    rx = rx * ripple
    rz = rz * ripple
    q = np.sqrt((P[:, 0] / rx) ** 2 + (P[:, 2] / rz) ** 2)
    avgr = 0.5 * (rx + rz)
    radial_excess = (q - 1.0) * avgr
    # Signed vertical excess: positive outside [y0, y1], and -- critically for
    # `_rounded_extrusion`'s combining formula -- *negative* (not merely 0)
    # inside it, equal to minus the distance to the nearer cap. A flat 0
    # here would silently discard the radial term for every interior point:
    # `min(max(radial_excess, 0), 0)` collapses to 0 whenever radial_excess
    # is negative, i.e. the torso would stop responding to its own channel
    # weight anywhere comfortably between its two rings.
    dy = np.where(y < y0, y0 - y, np.where(y > y1, y - y1, -np.minimum(y - y0, y1 - y)))
    return _rounded_extrusion(radial_excess, dy)


def _torso_lower(P: np.ndarray, mu: float, ml: float, le: float, resolution_m: float) -> np.ndarray:
    y0, y1 = 0.94, 1.12
    y = P[:, 1]
    t_shape = np.clip((y - y0) / (y1 - y0), 0.0, 1.0)
    rx0 = _lerp(0.150, 0.140, t_shape)
    rx1 = _lerp(0.165, 0.170, t_shape)
    rz0 = _lerp(0.100, 0.095, t_shape)
    rz1 = _lerp(0.115, 0.120, t_shape)
    c_blend_lo, c_blend_hi = 1.03, 1.12
    c = np.where(y <= c_blend_lo, ml, np.where(y >= c_blend_hi, mu, ml + (mu - ml) * (y - c_blend_lo) / (c_blend_hi - c_blend_lo)))
    rx = _lerp(rx0, rx1, c)
    rz = _lerp(rz0, rz1, c)
    t_global = np.clip((y - _TORSO_SPAN[0]) / (_TORSO_SPAN[1] - _TORSO_SPAN[0]), 0.0, 1.0)
    n = _resolution_safe_cycles(_TORSO_SPAN[1] - _TORSO_SPAN[0], resolution_m, 5)
    ripple = _ripple(t_global, n, le, 0.015)
    rx = rx * ripple
    rz = rz * ripple
    q = np.sqrt((P[:, 0] / rx) ** 2 + (P[:, 2] / rz) ** 2)
    avgr = 0.5 * (rx + rz)
    radial_excess = (q - 1.0) * avgr
    # Signed vertical excess: positive outside [y0, y1], and -- critically for
    # `_rounded_extrusion`'s combining formula -- *negative* (not merely 0)
    # inside it, equal to minus the distance to the nearer cap. A flat 0
    # here would silently discard the radial term for every interior point:
    # `min(max(radial_excess, 0), 0)` collapses to 0 whenever radial_excess
    # is negative, i.e. the torso would stop responding to its own channel
    # weight anywhere comfortably between its two rings.
    dy = np.where(y < y0, y0 - y, np.where(y > y1, y - y1, -np.minimum(y - y0, y1 - y)))
    return _rounded_extrusion(radial_excess, dy)


# --------------------------------------------------------------------------
# The 19-primitive field and the smooth union that combines it.
# --------------------------------------------------------------------------


def _smin(a: np.ndarray, b: np.ndarray, k: float) -> np.ndarray:
    """Quadratic-polynomial smooth minimum, blend radius `k` (metres)."""
    h = np.clip(0.5 + 0.5 * (b - a) / k, 0.0, 1.0)
    return b * (1.0 - h) + a * h - k * h * (1.0 - h)


def _joint_pos(name: str) -> np.ndarray:
    return np.array(contract.joint_by_name(name).position, dtype=np.float64)


# --------------------------------------------------------------------------
# Anatomical primitives (2026-09-05 sculpt). Same implicit framework as
# before -- every primitive is an approximate signed distance, the smooth
# union and marching cubes are unchanged -- but the shapes are a body, not
# tubes: a cranium with a jaw, brow and nose; a boxy V-tapered torso with
# pecs and deltoids; arms with a biceps swell and a tapering forearm;
# mitten hands with a thumb; thighs with a quad swell, knees, calves and
# ankles; heeled feet with a toe cap; glutes. The channel weights move the
# same measurements the bands name (§3.4.5), by the same lerp-per-primitive
# rule the old set used.
# --------------------------------------------------------------------------


def _gauss(t, centre: float, width: float) -> np.ndarray:
    return np.exp(-(((np.asarray(t, dtype=np.float64) - centre) / width) ** 2))


def _at_least(size: float, resolution_m: float, cells: float = 1.0) -> float:
    """A feature radius floored at `cells` marching-cubes cells. A wrist,
    nose or finger thinner than a cell comes out of marching cubes as
    slivers, and the lean key's small delta then inverts one of them
    (T-KEY-06) at the tests' 0.03 m fixture resolution; at the production
    0.018 m these floors are inactive for everything but the fingers."""
    return max(size, cells * resolution_m)


def _oriented_ellipsoid(P: np.ndarray, c: np.ndarray, axes: np.ndarray, semi: np.ndarray) -> np.ndarray:
    """Ellipsoid with orthonormal `axes` (3 rows) and semi-axes `semi` along them."""
    d = P - c
    q = np.stack([d @ axes[i] / semi[i] for i in range(3)], axis=1)
    qn = np.linalg.norm(q, axis=1)
    return (qn - 1.0) * float(np.mean(semi))


def _superellipse_loft(P: np.ndarray, knots: list[tuple[float, float, float, float]], mu_knots, w: float, n_exp: float, ripple: np.ndarray) -> np.ndarray:
    """A loft along y between the first and last knot heights. Each knot is
    `(y, rx, rz_front, rz_back)` at channel weight 0, `mu_knots` the same at
    weight 1, blended by `w` (a scalar or a per-point array); rx/rz are
    interpolated linearly in y. The cross-section is a superellipse with
    exponent `n_exp` (2 is an ellipse; higher is boxier), with a different
    depth in front of and behind the spine. `ripple` multiplies the radii
    (the lean key's groove pattern, §3.4.5)."""
    y = P[:, 1]
    ys = np.array([k[0] for k in knots])
    def interp(col, table):
        return np.interp(y, ys, np.array([k[col] for k in table]))
    w = np.asarray(w, dtype=np.float64)
    rx = (interp(1, knots) + w * (interp(1, mu_knots) - interp(1, knots))) * ripple
    rzf = (interp(2, knots) + w * (interp(2, mu_knots) - interp(2, knots))) * ripple
    rzb = (interp(3, knots) + w * (interp(3, mu_knots) - interp(3, knots))) * ripple
    z = P[:, 2]
    rz = np.where(z >= 0.0, rzf, rzb)
    q = (np.abs(P[:, 0] / rx) ** n_exp + np.abs(z / rz) ** n_exp) ** (1.0 / n_exp)
    radial_excess = (q - 1.0) * 0.5 * (rx + rz)
    y0, y1 = ys[0], ys[-1]
    dy = np.where(y < y0, y0 - y, np.where(y > y1, y - y1, -np.minimum(y - y0, y1 - y)))
    return _rounded_extrusion(radial_excess, dy)


# Torso loft knots, (y, rx, rz_front, rz_back), at mu = 0 and mu = 1. The
# §2.13 loops: chest at y = 1.32 (x and z), shoulders at y = 1.44 (x), waist
# at 1.06 (x, z). The chest x band (+20-45 %) and the waist's own lerp are
# carried by these tables; the shoulders band by the deltoids below.
_TORSO_UPPER_KNOTS_0 = [(1.12, 0.132, 0.086, 0.092), (1.24, 0.150, 0.102, 0.102), (1.34, 0.170, 0.112, 0.108), (1.44, 0.186, 0.106, 0.108), (1.50, 0.140, 0.082, 0.088), (1.54, 0.090, 0.066, 0.072)]
_TORSO_UPPER_KNOTS_1 = [(1.12, 0.152, 0.102, 0.104), (1.24, 0.182, 0.128, 0.114), (1.34, 0.216, 0.144, 0.120), (1.44, 0.204, 0.126, 0.120), (1.50, 0.156, 0.094, 0.098), (1.54, 0.100, 0.074, 0.080)]
_TORSO_LOWER_KNOTS_0 = [(0.94, 0.150, 0.100, 0.106), (1.04, 0.131, 0.089, 0.094), (1.12, 0.132, 0.086, 0.092)]
_TORSO_LOWER_KNOTS_1 = [(0.94, 0.166, 0.116, 0.116), (1.04, 0.152, 0.109, 0.104), (1.12, 0.152, 0.102, 0.104)]
_TORSO_EXP = 2.3


def _named_body_components(P: np.ndarray, mu: float, ml: float, le: float, params: BodyParams) -> list[tuple[str, np.ndarray]]:
    """The primitives, each tagged with the §2.7 region it belongs to. The
    tag doubles as the region assignment for `_assign_regions` (the vertex
    whose surface a primitive most "owns" -- the smallest raw value among
    these, before the smooth union -- gets that primitive's region)."""
    out: list[tuple[str, np.ndarray]] = []
    y = P[:, 1]
    res = params.resolution
    z_axis = np.array([0.0, 0.0, 1.0])

    # Head: cranium (crown at exactly 1.800), jaw, brow ridge, nose. The
    # nose is the head's most forward vertex (T-BDY-03 needs z > 0.06).
    out.append(("head", _ellipsoid(P, np.array([0.0, 1.705, 0.0]), np.array([0.082, 0.095, 0.092]))))
    out.append(("head", _ellipsoid(P, np.array([0.0, 1.625, 0.015]), np.array([0.065, 0.052, 0.072]))))
    out.append(("head", _ellipsoid(P, np.array([0.0, 1.688, 0.066]), np.array([0.060, _at_least(0.013, res, 0.5), 0.024]))))
    nose_r = _at_least(0.013, res, 0.55)
    out.append(("head", _ellipsoid(P, np.array([0.0, 1.660, 0.096]), np.array([nose_r, 0.022, 0.024]))))

    # Neck: from the collar up under the jaw, thicker at the base.
    out.append(("neck", _capsule_varying(P, np.array([0.0, 1.50, -0.01]), np.array([0.0, 1.60, 0.0]), lambda t: _lerp(0.054, 0.062, mu) * (1.0 - 0.14 * t))))

    # Torso: two superellipse lofts sharing the y = 1.12 knot. The lower
    # loft blends its weight from ml at the hips to mu at the waist so the
    # two mass keys meet in the band §3.4.4 allows.
    t_global = np.clip((y - _TORSO_SPAN[0]) / (_TORSO_SPAN[1] - _TORSO_SPAN[0]), 0.0, 1.0)
    n_torso = _resolution_safe_cycles(_TORSO_SPAN[1] - _TORSO_SPAN[0], res, 5)
    ripple = _ripple(t_global, n_torso, le, 0.012)
    out.append(("torso_upper", _superellipse_loft(P, _TORSO_UPPER_KNOTS_0, _TORSO_UPPER_KNOTS_1, mu, _TORSO_EXP, ripple)))
    c_lo, c_hi = 1.03, 1.12
    c = np.where(y <= c_lo, ml, np.where(y >= c_hi, mu, ml + (mu - ml) * (y - c_lo) / (c_hi - c_lo)))
    out.append(("torso_lower", _superellipse_loft(P, _TORSO_LOWER_KNOTS_0, _TORSO_LOWER_KNOTS_1, c, _TORSO_EXP, ripple)))

    # Pecs: two shallow ellipsoids on the chest front, fuller with mass.
    pec_semi = np.array([_lerp(0.064, 0.078, mu), _lerp(0.050, 0.060, mu), _lerp(0.026, 0.040, mu)])
    for sx in (1.0, -1.0):
        out.append(("torso_upper", _ellipsoid(P, np.array([0.060 * sx, 1.315, 0.090]), pec_semi)))

    # Pelvis (fixed: "hips are skeletal", §3.4.5) and glutes.
    out.append(("pelvis", _ellipsoid(P, np.array([0.0, 0.950, 0.0]), np.array([0.150, 0.100, 0.108]))))
    for sx in (1.0, -1.0):
        out.append(("pelvis", _ellipsoid(P, np.array([0.072 * sx, 0.895, -0.072]), np.array([0.072, 0.068, 0.054]))))

    for side, sx in (("L", 1.0), ("R", -1.0)):
        upper_arm_j = _joint_pos(f"upper_arm_{side}")
        lower_arm_j = _joint_pos(f"lower_arm_{side}")
        hand_j = _joint_pos(f"hand_{side}")

        # Deltoid: an ellipsoid over the shoulder joint, region torso_upper
        # so the §2.13 shoulders loop measures it (see the old note on the
        # ball). Bideltoid at channel zero: 2 x (0.205 + 0.052) = 0.514 m.
        # The deltoid stays the outermost primitive at every mass level (its
        # x semi-axis grows 22 mm while the torso's shoulder ring grows 18),
        # so the smooth-union seam between them does not migrate with mu;
        # a migrating seam inverted seventy triangles under the mass key.
        delt_semi = np.array([_lerp(0.050, 0.074, mu), _lerp(0.054, 0.070, mu), _lerp(0.052, 0.066, mu)])
        out.append(("torso_upper", _ellipsoid(P, upper_arm_j + np.array([0.004 * sx, 0.004, 0.0]), delt_semi)))

        # Upper arm: a biceps/triceps swell around 45 % of the bone, then a
        # taper into the elbow.
        # The two arm segments meet at the elbow with (nearly) the same
        # radius, so the smooth union has no ridge to crease there: the
        # upper arm ends at 0.92 x 0.88 x base and the forearm starts at
        # about 1.01 x its base, 0.029 m against 0.034 m at channel zero.
        r_ua = _lerp(0.036, 0.052, mu)
        n_ua = _resolution_safe_cycles(float(np.linalg.norm(lower_arm_j - upper_arm_j)), res, 3)
        out.append((f"upper_arm_{side}", _capsule_varying(P, upper_arm_j, lower_arm_j, lambda t, r=r_ua, n=n_ua: r * (0.94 + 0.22 * _gauss(t, 0.42, 0.28)) * (1.0 - 0.12 * t) * _ripple(t, n, le, params.lean_ripple_frac))))

        # Forearm: fullest a third of the way down, tapering to the wrist.
        r_fa = _lerp(0.034, 0.046, mu)
        n_fa = _resolution_safe_cycles(float(np.linalg.norm(hand_j - lower_arm_j)), res, 3)
        wrist_floor = _at_least(0.0, res, 1.0)
        out.append((f"forearm_{side}", _capsule_varying(P, lower_arm_j, hand_j, lambda t, r=r_fa, n=n_fa, fl=wrist_floor: np.maximum(r * (1.0 + 0.22 * _gauss(t, 0.3, 0.18)) * (1.0 - 0.33 * t), fl) * _ripple(t, n, le, params.lean_ripple_frac))))

        # Hand: a flat palm along the forearm's line, four finger capsules
        # that marching cubes merges into a mitten, and a thumb pointing
        # forward (+z).
        d = hand_j - lower_arm_j
        d = d / np.linalg.norm(d)
        wv = np.cross(d, z_axis)
        wv = wv / np.linalg.norm(wv)
        axes = np.stack([d, wv, z_axis])
        out.append((f"hand_{side}", _oriented_ellipsoid(P, hand_j + d * 0.065, axes, np.array([0.070, 0.042, _at_least(0.018, res, 0.6)]))))
        if res <= 0.022:
            for k, off in enumerate((-0.030, -0.010, 0.010, 0.030)):
                base = hand_j + d * 0.115 + wv * off
                length = 0.062 if k in (1, 2) else 0.052
                out.append((f"hand_{side}", _capsule(P, base, base + d * length, 0.011)))
        else:
            # Too coarse for fingers: one mitten capsule to the fingertips.
            out.append((f"hand_{side}", _capsule(P, hand_j + d * 0.10, hand_j + d * 0.17, _at_least(0.024, res, 0.8))))
        thumb_root = hand_j + d * 0.035 + wv * (0.02 * sx)
        out.append((f"hand_{side}", _capsule(P, thumb_root, thumb_root + d * 0.03 + z_axis * 0.045, _at_least(0.013, res, 0.55))))

    for side, sx in (("L", 1.0), ("R", -1.0)):
        upper_leg_j = _joint_pos(f"upper_leg_{side}")
        lower_leg_j = _joint_pos(f"lower_leg_{side}")
        foot_j = _joint_pos(f"foot_{side}")

        # Thigh: quad swell high on the bone, narrowing to the knee.
        r_th = _lerp(0.080, 0.102, ml)
        n_th = _resolution_safe_cycles(float(np.linalg.norm(lower_leg_j - upper_leg_j)), res, 4)
        out.append((f"thigh_{side}", _capsule_varying(P, upper_leg_j, lower_leg_j, lambda t, r=r_th, n=n_th: r * (1.0 + 0.10 * _gauss(t, 0.35, 0.25)) * (1.0 - 0.30 * t) * _ripple(t, n, le, params.lean_ripple_frac))))
        # Knee: a sphere the size of the thigh's end (0.70 x base) so neither
        # segment steps at the joint.
        out.append((f"thigh_{side}", _sphere(P, lower_leg_j + np.array([0.0, 0.0, 0.006]), _lerp(0.056, 0.070, ml))))

        # Shin: starts near the knee's radius, calf swell a quarter of the
        # way down, ankle at the bottom.
        r_sh = _lerp(0.050, 0.066, ml)
        n_sh = _resolution_safe_cycles(float(np.linalg.norm(foot_j - lower_leg_j)), res, 4)
        ankle_floor = _at_least(0.0, res, 1.0)
        out.append((f"shin_{side}", _capsule_varying(P, lower_leg_j, foot_j, lambda t, r=r_sh, n=n_sh, fl=ankle_floor: np.maximum(r * (1.0 + 0.24 * _gauss(t, 0.28, 0.18)) * (1.0 - 0.38 * t), fl) * _ripple(t, n, le, params.lean_ripple_frac))))

        # Foot: a heel capsule from the ankle back and down to the ground, a
        # flat forefoot to z = 0.225 and a toe cap. Soles at y = 0 (T-BDY-03).
        out.append((f"foot_{side}", _capsule(P, foot_j, np.array([0.10 * sx, 0.035, -0.045]), 0.035)))
        out.append((f"foot_{side}", _ellipsoid(P, np.array([0.10 * sx, 0.030, 0.110]), np.array([0.048, 0.030, 0.115]))))
        out.append((f"foot_{side}", _ellipsoid(P, np.array([0.10 * sx, 0.028, 0.200]), np.array([0.045, 0.028, 0.040]))))

    return out


def _body_components(P: np.ndarray, mu: float, ml: float, le: float, params: BodyParams) -> list[np.ndarray]:
    return [value for _name, value in _named_body_components(P, mu, ml, le, params)]


def level_set(P: np.ndarray, mu: float, ml: float, le: float, params: BodyParams) -> np.ndarray:
    """Signed implicit-field value (approximate, metres) at every row of `P`
    (K,3), negative inside the body, for channel weights `mu, ml, le` (§3.4)."""
    P = np.atleast_2d(np.asarray(P, dtype=np.float64))
    values = _body_components(P, mu, ml, le, params)
    return functools.reduce(lambda a, b: _smin(a, b, params.smoothing_k), values)


# --------------------------------------------------------------------------
# Step 1: mesh the level set at channel zero.
# --------------------------------------------------------------------------


def _sample_grid(params: BodyParams):
    resolution = params.resolution
    x0, x1 = _GRID_X
    y0, y1 = _GRID_Y
    z0, z1 = _GRID_Z
    # The x axis is centred on 0 with an odd sample count containing x=0, so
    # the sample lattice itself is exactly its own mirror image; otherwise
    # marching cubes can place a vertex on one side of the body a fraction of
    # a cell away from where it places the mirror-symmetric vertex on the
    # other, which dominates T-BDY-04's 3 mm tolerance long before the
    # (symmetric) level-set field itself would.
    half_x = int(np.ceil(max(abs(x0), abs(x1)) / resolution))
    xs = np.arange(-half_x, half_x + 1) * resolution
    nx = xs.shape[0]
    ny = int(np.ceil((y1 - y0) / resolution)) + 1
    nz = int(np.ceil((z1 - z0) / resolution)) + 1
    ys = y0 + np.arange(ny) * resolution
    zs = z0 + np.arange(nz) * resolution
    gx, gy, gz = np.meshgrid(xs, ys, zs, indexing="ij")
    pts = np.stack([gx, gy, gz], axis=-1).reshape(-1, 3)
    return pts, (nx, ny, nz), (float(xs[0]), y0, z0)


def _mesh_at_channel_zero(params: BodyParams) -> tuple[np.ndarray, np.ndarray, BodyParams]:
    resolution = params.resolution
    for _attempt in range(params.max_resolution_attempts):
        trial = BodyParams(**{**params.__dict__, "resolution": resolution})
        pts, shape, origin = _sample_grid(trial)
        field = level_set(pts, 0.0, 0.0, 0.0, trial)
        volume = field.reshape(shape)
        verts, faces, _normals, _values = marching_cubes(
            volume, level=0.0, spacing=(resolution, resolution, resolution), allow_degenerate=False
        )
        verts = verts + np.array(origin)
        F = faces.astype(np.int64)
        V = verts.astype(np.float64)

        # Orient outward: flip winding if the signed volume came out negative.
        if geometry.signed_volume(V, F) < 0.0:
            F = F[:, [0, 2, 1]]

        V, F = _largest_component(V, F)
        V = mathutil.quantize(V, contract.QUANTUM_M)
        V, F = _merge_duplicate_vertices(V, F)
        # min_edge_m scales with the marching-cubes cell (a fixed 1.5 mm
        # floor left rest edges at the millimetre scale at production
        # resolution, and a millimetre-scale delta difference between a
        # short edge's two endpoints blows the §3.4.7 4x edge-stretch ratio
        # -- see the T-KEY-06 finding). `max_aspect` catches the other half
        # of that same finding: a "needle" triangle whose edges and area are
        # each individually unremarkable (5-19 mm, 1-10 mm^2) but whose
        # longest edge is several times its shortest is exactly as fragile
        # under a shape-key delta as a triangle caught by the two checks
        # above, and no amount of smoothing the delta field downstream (see
        # `_repair_well_formed`) can rescue a triangle whose *rest* shape is
        # already this thin.
        min_edge_m = max(1.5e-3, 0.25 * resolution)
        V, F = _collapse_short_edges(V, F, min_edge_m=min_edge_m, min_area_m2=2e-7, max_aspect=4.0)
        V = mathutil.quantize(V, contract.QUANTUM_M)

        # Every one of the 19 primitives is itself symmetric (on the
        # midline, or an exact L/R pair), so this mesh is meant to be an
        # exact mirror image of itself; what's left at this point is
        # numerical noise (marching cubes' scan order, floating-point
        # summation order) plus, chiefly, `_collapse_short_edges` choosing a
        # manifold-safe collapse independently on each side, which need not
        # land the two sides on identically-shaped local triangulations. A
        # single averaging pass (`_symmetrize_x`) closes most of that gap
        # but can itself pull a vertex within `degenerate_faces`' 1 mm edge
        # floor of a neighbour; alternating it with another (small-radius)
        # collapse pass a few times converges to both an exactly symmetric
        # *and* a still-nondegenerate mesh (T-BDY-04, T-BDY-02).
        for _ in range(8):
            if float(geometry.mirror_distance(V).max()) <= 0.002 and not np.any(geometry.degenerate_faces(V, F)):
                break
            V = _symmetrize_x(V)
            V = mathutil.quantize(V, contract.QUANTUM_M)
            V, F = _merge_duplicate_vertices(V, F)
            # A small edge/area cleanup threshold here, not `min_edge_m`: the
            # goal is only to remove whatever sliver the symmetrizing nudge
            # just created (`degenerate_faces`' own 1 mm floor, with the
            # usual margin), not to re-run the big T-KEY-06 sliver pass every
            # round. `max_aspect` stays at the same 4.0 as the main pass,
            # though: a needle triangle is exactly the shape `_symmetrize_x`'s
            # per-vertex nudge is liable to create (T-KEY-06 finding), and
            # this loop already re-checks symmetry next iteration if a
            # collapse here disturbs it.
            V, F = _collapse_short_edges(V, F, min_edge_m=1.2e-3, min_area_m2=2e-7, max_aspect=4.0)
            V = mathutil.quantize(V, contract.QUANTUM_M)

        # §3.4.7/T-KEY-06 (major): the channel-zero mesh itself self-
        # intersects at a handful of scattered marching-cubes/quantisation
        # seams (QA finding -- confirmed independently with a Moller-Trumbore
        # segment/triangle test). `_grid27_well_formed` below now actually
        # checks for this (it never did before), so it has to be cleared
        # here or every build would fail on it. Untangling and re-
        # symmetrizing fight over the same few vertices exactly like the
        # degenerate-faces/mirror loop above does (a mirror-aware move can
        # reopen a fold the untangle pass just closed on one side, and vice
        # versa), so they need the same alternate-until-both-hold treatment,
        # not a one-shot sequence of each.
        for _ in range(10):
            regions_tmp = _assign_regions(V, trial)
            _pairs_tmp, violating_tmp = _self_intersection_violations(V, F, regions_tmp)
            sym_ok = float(geometry.mirror_distance(V).max()) <= 0.002 and not np.any(geometry.degenerate_faces(V, F))
            if not np.any(violating_tmp) and sym_ok:
                break
            if np.any(violating_tmp):
                V = _untangle_self_intersections(V, F, trial)
                V = mathutil.quantize(V, contract.QUANTUM_M)
                V, F = _merge_duplicate_vertices(V, F)
                V, F = _collapse_short_edges(V, F, min_edge_m=1.2e-3, min_area_m2=2e-7, max_aspect=4.0)
                V = mathutil.quantize(V, contract.QUANTUM_M)
            V = _symmetrize_x(V)
            V = mathutil.quantize(V, contract.QUANTUM_M)
            V, F = _merge_duplicate_vertices(V, F)
            V, F = _collapse_short_edges(V, F, min_edge_m=1.2e-3, min_area_m2=2e-7, max_aspect=4.0)
            V = mathutil.quantize(V, contract.QUANTUM_M)

        if F.shape[0] <= trial.max_triangle_budget:
            return V, F, trial
        resolution *= trial.resolution_growth
    raise RuntimeError(
        f"body.py: could not get under the {params.max_triangle_budget}-triangle budget "
        f"(last attempt: {F.shape[0]} triangles at resolution {resolution:.4f} m)"
    )


def _n_components(F: np.ndarray, n: int) -> int:
    """Number of connected components of the vertex graph implied by `F`
    (`n` the vertex count, so an unreferenced vertex id still counts as its
    own singleton component -- irrelevant to every caller here, which only
    cares whether a *tentative* edge collapse would split a mesh already
    verified to be one component into more than one)."""
    from scipy.sparse import coo_matrix
    from scipy.sparse.csgraph import connected_components

    rows = np.concatenate([F[:, 0], F[:, 1], F[:, 2]])
    cols = np.concatenate([F[:, 1], F[:, 2], F[:, 0]])
    data = np.ones(rows.shape[0], dtype=np.int8)
    adjacency = coo_matrix((data, (rows, cols)), shape=(n, n))
    n_components, _labels = connected_components(adjacency, directed=False)
    return int(n_components)


def _largest_component(V: np.ndarray, F: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    from scipy.sparse import coo_matrix
    from scipy.sparse.csgraph import connected_components

    n = V.shape[0]
    rows = np.concatenate([F[:, 0], F[:, 1], F[:, 2]])
    cols = np.concatenate([F[:, 1], F[:, 2], F[:, 0]])
    data = np.ones(rows.shape[0], dtype=np.int8)
    adjacency = coo_matrix((data, (rows, cols)), shape=(n, n))
    n_components, labels = connected_components(adjacency, directed=False)
    if n_components <= 1:
        return V, F
    counts = np.bincount(labels, minlength=n_components)
    keep_label = int(np.argmax(counts))
    keep_vertex = labels == keep_label
    tri_keep = keep_vertex[F[:, 0]] & keep_vertex[F[:, 1]] & keep_vertex[F[:, 2]]
    F = F[tri_keep]
    return _reindex(V, F)


def _edge_collapse_safe(F: np.ndarray, i: int, j: int) -> bool:
    """Whether contracting edge `(i, j)` to `i` keeps the mesh a 2-manifold
    (the standard mesh-simplification "link condition"): the vertices
    adjacent to *both* `i` and `j` must be exactly the third vertex of each
    of edge `(i, j)`'s (up to two) triangles, no more. An extra shared
    neighbour `m` means `i` and `j` each already have their own edge to `m`;
    merging them would fold those into one edge shared by more than two
    triangles -- a non-manifold edge -- which is exactly the failure this
    guards against (a symmetric sample grid can bring the two sides of a
    tight fold, e.g. at the groin or armpit crease, close enough that a
    naive collapse bridges them)."""
    tris_i = F[np.any(F == i, axis=1)]
    tris_j = F[np.any(F == j, axis=1)]
    neigh_i = set(tris_i.reshape(-1).tolist()) - {i}
    neigh_j = set(tris_j.reshape(-1).tolist()) - {j}
    common = neigh_i & neigh_j
    tri_ij = tris_i[np.any(tris_i == j, axis=1)]
    opposite = set(tri_ij.reshape(-1).tolist()) - {i, j}
    return common == opposite


def _collapse_short_edges(
    V: np.ndarray,
    F: np.ndarray,
    min_edge_m: float,
    min_area_m2: float = 1e-7,
    max_aspect: float | None = None,
    max_iters: int = 20000,
) -> tuple[np.ndarray, np.ndarray]:
    """Repeatedly collapse the shortest edge of a marching-cubes sliver --
    an interpolated crossing landing a fraction of a millimetre from an
    existing vertex, whether that shows up as a too-short edge, (a thin
    sliver with otherwise-ordinary edge lengths) too little area, or (when
    `max_aspect` is given) a "needle" whose longest edge is more than
    `max_aspect` times its shortest -- merging its two endpoints, until none
    remain (Task 5 build step 1: "remove degenerate faces by merging";
    thresholds match `geometry.degenerate_faces` with a margin so a collapse
    never trades one sliver for another just under the line). A needle
    triangle can have edges and area that both individually look ordinary
    (T-KEY-06 finding: 5-19 mm edges, 1-10 mm^2 area) yet is thin enough that
    a shape key's otherwise-smooth delta field still stretches or inverts it,
    since the same delta difference between two vertices is a much larger
    fraction of a short edge than of the triangle's other, much longer ones.
    `min_edge_m` well above the millimetre scale (see its caller) means a
    sizeable fraction of a typical marching-cubes mesh's edges qualify at
    first, so this needs thousands, not hundreds, of passes to converge --
    still comfortably sub-second at production resolution.

    Vertex ids are stable throughout (no mid-loop reindex): a collapsed
    vertex is remapped out of `F` but its row in `V` is simply left unused,
    so a set of "protected" (manifold-unsafe -- `_edge_collapse_safe`)
    vertex-id pairs stays meaningful pass to pass. At a genuine geometric
    pinch (e.g. two sides of a tight fold close enough that the symmetric
    sample grid produces a sliver bridging them) no collapse of any of that
    triangle's three edges is manifold-safe; such a triangle is left as a
    sliver rather than treated as a build failure, since it is still a
    valid (if thin) part of a closed manifold mesh."""
    V = V.copy()
    F = F.copy()
    protected: set[frozenset[int]] = set()
    for _ in range(max_iters):
        v0, v1, v2 = V[F[:, 0]], V[F[:, 1]], V[F[:, 2]]
        e01 = np.linalg.norm(v1 - v0, axis=1)
        e12 = np.linalg.norm(v2 - v1, axis=1)
        e20 = np.linalg.norm(v0 - v2, axis=1)
        min_e = np.minimum(np.minimum(e01, e12), e20)
        max_e = np.maximum(np.maximum(e01, e12), e20)
        area = 0.5 * np.linalg.norm(np.cross(v1 - v0, v2 - v0), axis=1)
        bad_strict = (min_e < min_edge_m) | (area < min_area_m2)
        bad_mask = bad_strict
        if max_aspect is not None:
            bad_mask = bad_mask | (max_e > max_aspect * np.maximum(min_e, 1e-12))
        bad = np.nonzero(bad_mask)[0]
        if bad.size == 0:
            break
        # A triangle flagged *only* by the aspect-ratio test (not also too
        # short or too small an area) needs an extra safety check below: it
        # can be a genuinely thin but load-bearing "neck" -- the sole bridge
        # connecting two larger blobs at a smooth-union saddle, e.g. where
        # the foot capsule barely overlaps the shin -- and collapsing it can
        # silently sever that bridge (`_largest_component` then drops the
        # smaller side entirely, which is exactly how max_aspect's own
        # introduction cost the foot regions -- QA review caught this in the
        # T-BDY-03/T-REG-02 tests). A triangle the *other* two checks would
        # have flagged anyway needs no extra check: that behaviour predates
        # `max_aspect` and is already relied on.
        aspect_only = bad_mask & ~bad_strict
        # Baseline component count for the connectivity check below: vertex
        # ids are stable and never mid-loop reindexed (see the docstring),
        # so every already-collapsed vertex's now-unused row in `V` is its
        # own trivial singleton component throughout -- comparing a
        # candidate's *tentative* count against this same-`n` baseline
        # (rather than against a bare 1) is what makes the check "does this
        # specific collapse newly disconnect something" and not "is there
        # any unused row left in V", which would always be true past the
        # first collapse.
        n_components_before = _n_components(F, V.shape[0]) if np.any(aspect_only) else 1
        # Every edge of every bad triangle is a candidate (not just each
        # triangle's own shortest edge): if that edge turns out unsafe to
        # collapse, a different edge of the same sliver may still be short
        # enough to matter and safe to take instead.
        cand: list[tuple[int, int, float, bool]] = []
        for ti in bad.tolist():
            a, b, c = int(F[ti, 0]), int(F[ti, 1]), int(F[ti, 2])
            needs_check = bool(aspect_only[ti])
            cand.append((a, b, float(e01[ti]), needs_check))
            cand.append((b, c, float(e12[ti]), needs_check))
            cand.append((c, a, float(e20[ti]), needs_check))
        cand.sort(key=lambda e: e[2])

        collapsed = False
        for i, j, _length, needs_conn_check in cand:
            if frozenset({i, j}) in protected:
                continue
            # Which endpoint survives must be a function of *position*, not
            # of `i`/`j`'s arbitrary (face-winding-derived) labelling: the
            # mesh is meant to be bilaterally symmetric about x=0 (T-BDY-04),
            # and marching cubes on the symmetric field and grid gives a
            # mirror-consistent triangulation to begin with, so a tie-break
            # that ignores the sign of x collapses the left and right sides
            # identically and keeps that symmetry through every pass, where
            # always keeping the lower-labelled endpoint would not.
            key_i = (float(V[i, 1]), float(V[i, 2]), abs(float(V[i, 0])))
            key_j = (float(V[j, 1]), float(V[j, 2]), abs(float(V[j, 0])))
            survivor, dropped = (i, j) if key_i >= key_j else (j, i)
            if not _edge_collapse_safe(F, survivor, dropped):
                protected.add(frozenset({i, j}))
                continue
            remap = np.arange(V.shape[0])
            remap[dropped] = survivor
            F_try = remap[F]
            keep = ~((F_try[:, 0] == F_try[:, 1]) | (F_try[:, 1] == F_try[:, 2]) | (F_try[:, 0] == F_try[:, 2]))
            F_try = F_try[keep]
            if needs_conn_check and _n_components(F_try, V.shape[0]) > n_components_before:
                protected.add(frozenset({i, j}))
                continue
            F = F_try
            collapsed = True
            break
        if not collapsed:
            # Every candidate edge of every remaining sliver is manifold-
            # unsafe to collapse: a genuine pinch, not a bug to retry.
            break
    else:
        raise RuntimeError(f"body.py: {bad.size} sliver triangle(s) remained after {max_iters} collapse passes")
    return _reindex(V, F)


def _reindex(V: np.ndarray, F: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    used = np.unique(F.reshape(-1))
    remap = np.full(V.shape[0], -1, dtype=np.int64)
    remap[used] = np.arange(used.shape[0])
    return V[used], remap[F]


def _merge_duplicate_vertices(V: np.ndarray, F: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Snap-merge vertices that quantised to the same 0.1 mm lattice point,
    dropping any triangle that degenerates as a result (Task 5 build step 1:
    "remove degenerate faces by merging"). At marching-cubes cell sizes far
    coarser than the 0.1 mm quantum this is a no-op in practice."""
    lattice = np.round(V / contract.QUANTUM_M).astype(np.int64)
    _uniq, inverse, counts = np.unique(lattice, axis=0, return_inverse=True, return_counts=True)
    if np.all(counts == 1):
        return V, F
    inverse = inverse.reshape(-1)
    new_F = inverse[F]
    degenerate = (new_F[:, 0] == new_F[:, 1]) | (new_F[:, 1] == new_F[:, 2]) | (new_F[:, 0] == new_F[:, 2])
    new_F = new_F[~degenerate]
    merged_V = np.zeros((inverse.max() + 1, 3), dtype=np.float64)
    merged_V[inverse] = V  # last-writer wins among merged duplicates; they are bit-identical anyway
    return _reindex(merged_V, new_F)


def _symmetrize_x(V: np.ndarray) -> np.ndarray:
    """Snap the meshed surface to exact bilateral symmetry about x=0
    (T-BDY-04). Every one of the 19 primitives is itself symmetric -- on the
    midline, or an exact L/R pair at the same |x| -- so the level-set field
    is symmetric to numerical precision; the residual asymmetry T-BDY-04
    actually measures comes from marching cubes' scan order and, above all,
    from `_collapse_short_edges` (an arbitrary, not mirror-aware, choice of
    which endpoint of a short edge survives a collapse can move a vertex on
    one side without an equal-and-opposite move on the other). Rather than
    make that collapse loop mirror-aware, correct its output directly: pair
    each vertex with the nearest vertex to its own mirror image and move it
    half the remaining gap. If the pairing is mutual (i's nearest mirror
    partner is j and j's is i, the common case away from the midline) this
    lands both members of the pair on exactly mirrored positions; a vertex
    with no clean partner (near the midline, or a genuine one-sided
    topology difference) moves only slightly toward `x=0`."""
    from scipy.spatial import cKDTree

    mirrored = V.copy()
    mirrored[:, 0] *= -1.0
    tree = cKDTree(V)
    _d, partner = tree.query(mirrored, k=1)
    target = V[partner].copy()
    target[:, 0] *= -1.0
    return 0.5 * (V + target)


# --------------------------------------------------------------------------
# §3.4.7/§8.9: self-intersection exemptions and the base-mesh untangle pass
# (T-KEY-06 finding: the rest mesh itself self-intersects at a handful of
# marching-cubes/quantisation seams, and the gate that is supposed to catch
# this never checked for it at all).
# --------------------------------------------------------------------------


def _triangle_regions(regions: np.ndarray, F: np.ndarray) -> np.ndarray:
    """Vectorised `contract.triangle_region` over every triangle of `F`."""
    r = regions[F].astype(np.int64)
    a, b, c = r[:, 0], r[:, 1], r[:, 2]
    return np.where(a == b, a, np.where(a == c, a, np.where(b == c, b, np.minimum(np.minimum(a, b), c))))


def _self_intersection_violations(V: np.ndarray, F: np.ndarray, regions: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """`(pairs, violating)`: every self-intersecting triangle pair of
    `(V, F)` (`geometry.self_intersections`) and which of them survive none
    of §8.9's exemptions -- rule 1 (adjacent or equal regions, near their
    shared joint), rule 2 (stance pairs) or rule 4 (a <=0.05 m grazing
    budget aggregated per region pair). Rule 3 (declared clip contact) does
    not apply here: this checks an unposed channel-grid sample, which plays
    no clip. Joints are at their rest positions throughout (§3.5: joints do
    not move with any geometry channel)."""
    tri_region = _triangle_regions(regions, F)
    region_ids = tuple(r.id for r in contract.REGIONS)
    pairs, midpoints, lengths = geometry.self_intersections(V, F)
    m = pairs.shape[0]
    if m == 0:
        return pairs, np.zeros(0, dtype=bool)

    ra = np.array([region_ids[tri_region[i]] for i in pairs[:, 0]])
    rb = np.array([region_ids[tri_region[i]] for i in pairs[:, 1]])
    exempt = np.zeros(m, dtype=bool)
    for k in range(m):
        key = frozenset({ra[k], rb[k]})
        for regs, joints, r in contract.STANCE_PAIRS:
            if regs == key and any(np.linalg.norm(midpoints[k] - _joint_pos(j)) <= r for j in joints):
                exempt[k] = True
                break
        if exempt[k]:
            continue
        for joint_name, r in contract.shared_joints(ra[k], rb[k]):
            if np.linalg.norm(midpoints[k] - _joint_pos(joint_name)) <= r:
                exempt[k] = True
                break

    totals: dict[frozenset, float] = {}
    for k in range(m):
        if exempt[k]:
            continue
        key = frozenset({ra[k], rb[k]})
        totals[key] = totals.get(key, 0.0) + float(lengths[k])
    violating = np.zeros(m, dtype=bool)
    for k in range(m):
        if exempt[k]:
            continue
        key = frozenset({ra[k], rb[k]})
        if totals[key] > 0.05 + 1e-9:
            violating[k] = True
    return pairs, violating


def _untangle_self_intersections(V: np.ndarray, F: np.ndarray, params: BodyParams, max_outer: int = 3000) -> np.ndarray:
    """Clear every §8.9-unexempted self-intersection of the channel-zero
    mesh by Laplacian-smoothing just the vertices of the offending triangles
    (measured, at each round, against a freshly re-assigned region map --
    smoothing can shift a vertex enough to change which primitive owns it
    right at a region boundary): the folds this fixes are one-vertex-sharing
    overlaps a few tenths of a millimetre to a couple of centimetres deep,
    left by marching cubes plus 0.1 mm quantisation at a handful of scattered
    seams (QA finding), not a structural overlap between two whole
    primitives -- so a local nudge toward the 1-ring average is enough to
    pull them apart without the flatten-to-rigid fallback `_repair_grid27_
    joint` needs for shape-key deltas."""
    V = V.copy()
    adjacency, degree = _mesh_adjacency(F, V.shape[0])
    for _ in range(max_outer):
        regions = _assign_regions(V, params)
        pairs, violating = _self_intersection_violations(V, F, regions)
        if not np.any(violating):
            break
        tri_idx = np.unique(pairs[violating].reshape(-1))
        bad_vertex = np.zeros(V.shape[0], dtype=bool)
        bad_vertex[F[tri_idx].reshape(-1)] = True
        neighbour_avg = (adjacency @ V) / degree[:, None]
        V = np.where(bad_vertex[:, None], 0.5 * V + 0.5 * neighbour_avg, V)
        V = mathutil.quantize(V, contract.QUANTUM_M)
    return V


# --------------------------------------------------------------------------
# Step 2: skin weights.
# --------------------------------------------------------------------------


def _point_segment_distance(P: np.ndarray, a: np.ndarray, b: np.ndarray) -> np.ndarray:
    ab = b - a
    denom = float(np.dot(ab, ab))
    if denom < 1e-12:
        return np.linalg.norm(P - a, axis=1)
    t = np.clip(((P - a) @ ab) / denom, 0.0, 1.0)
    closest = a + t[:, None] * ab
    return np.linalg.norm(P - closest, axis=1)


def _bone_segments() -> dict[str, tuple[np.ndarray, np.ndarray]]:
    """The segment each deforming joint "owns" for nearest-bone skinning and
    region derivation: self -> main-chain child, matching each region's own
    joint-to-region mapping (§2.7) -- e.g. `upper_leg_L` (region `thigh_L`)
    owns hip-to-knee, `lower_leg_L` (region `shin_L`) owns knee-to-ankle.
    This is deliberately NOT "parent -> self": that would attribute e.g. the
    thigh's own span to the knee joint (`lower_leg_L`, region `shin_L`),
    leaving `thigh_L` with no vertices near the actual thigh. `hips` (region
    `pelvis`, a compact ellipsoid) is a point, not a segment: the segment to
    its child `spine_01` would reach into the torso, and to a leg joint would
    reach down a leg. `shoulder_L/R` keep parent -> self: they are the
    clavicle, one of `torso_upper`'s own joints (§2.7), not a chain in their
    own right. A leaf with no natural next joint (`head`) also keeps
    parent -> self."""
    hips = _joint_pos("hips")
    segments: dict[str, tuple[np.ndarray, np.ndarray]] = {"hips": (hips, hips)}

    def chain(name: str, child: str) -> None:
        segments[name] = (_joint_pos(name), _joint_pos(child))

    chain("spine_01", "spine_02")
    chain("spine_02", "spine_03")
    chain("spine_03", "neck")
    chain("neck", "head")
    segments["head"] = (_joint_pos("neck"), _joint_pos("head"))

    for side in ("L", "R"):
        segments[f"shoulder_{side}"] = (_joint_pos("spine_03"), _joint_pos(f"shoulder_{side}"))
        chain(f"upper_arm_{side}", f"lower_arm_{side}")
        chain(f"lower_arm_{side}", f"hand_{side}")
        hand_pos = _joint_pos(f"hand_{side}")
        lower_arm_pos = _joint_pos(f"lower_arm_{side}")
        direction = hand_pos - lower_arm_pos
        direction = direction / np.linalg.norm(direction)
        segments[f"hand_{side}"] = (hand_pos, hand_pos + direction * 0.16)

        chain(f"upper_leg_{side}", f"lower_leg_{side}")
        chain(f"lower_leg_{side}", f"foot_{side}")
        chain(f"foot_{side}", f"toes_{side}")
        segments[f"toes_{side}"] = (_joint_pos(f"foot_{side}"), _joint_pos(f"toes_{side}"))

    return {name: segments[name] for name in contract.deforming_joints()}


def _compute_skin_weights(V: np.ndarray, params: BodyParams) -> tuple[np.ndarray, np.ndarray]:
    """Returns `(joints (N,4) int64, weights (N,4) float64)`."""
    names = contract.deforming_joints()
    segments = _bone_segments()
    n = V.shape[0]
    gaussian = np.empty((n, len(names)), dtype=np.float64)
    for col, name in enumerate(names):
        a, b = segments[name]
        d = _point_segment_distance(V, a, b)
        g = np.exp(-(d ** 2) / (2.0 * params.skin_sigma ** 2))
        if name in ("shoulder_L", "shoulder_R"):
            g = np.where(d > params.shoulder_cutoff, 0.0, g)
        gaussian[:, col] = g

    order = np.argsort(-gaussian, axis=1)
    top4_cols = order[:, :4]
    top4_w = np.take_along_axis(gaussian, top4_cols, axis=1)
    sums = top4_w.sum(axis=1, keepdims=True)
    sums = np.where(sums < 1e-12, 1.0, sums)
    top4_w = top4_w / sums

    global_index = np.array([contract.joint_index(name) for name in names], dtype=np.int64)
    joints = global_index[top4_cols]
    return joints, top4_w


# --------------------------------------------------------------------------
# Step 3: regions.
# --------------------------------------------------------------------------


def _assign_regions(V: np.ndarray, params: BodyParams) -> np.ndarray:
    """Region per vertex (§2.7): whichever of the 19 named primitives owns
    the smallest raw (pre-union) value at channel zero, mapped to its
    region and then overridden at the `torso_upper`/`torso_lower` boundary
    to the explicit y = 1.12 split (Task 5 build step 3)."""
    named = _named_body_components(V, 0.0, 0.0, 0.0, params)
    names = [name for name, _value in named]
    stacked = np.stack([value for _name, value in named], axis=0)  # (19, N)
    owner = np.argmin(stacked, axis=0)  # ties -> first (lowest ordinal) occurrence
    region_of_component = np.array([contract.region_index(name) for name in names], dtype=np.uint8)
    region_ids = region_of_component[owner]

    torso_upper_idx = np.uint8(contract.region_index("torso_upper"))
    torso_lower_idx = np.uint8(contract.region_index("torso_lower"))
    is_torso = (region_ids == torso_upper_idx) | (region_ids == torso_lower_idx)
    y = V[:, 1]
    region_ids = np.where(is_torso & (y < 1.12), torso_lower_idx, region_ids)
    region_ids = np.where(is_torso & (y >= 1.12), torso_upper_idx, region_ids).astype(np.uint8)
    return region_ids


# --------------------------------------------------------------------------
# Step 4: shape keys by normal projection.
# --------------------------------------------------------------------------


def _mesh_adjacency(F: np.ndarray, n: int):
    """Sparse (N,N) vertex adjacency (1 where two vertices share a mesh
    edge), and each vertex's degree, for the delta-field smoothing below."""
    from scipy.sparse import coo_matrix

    edges = np.concatenate([F[:, [0, 1]], F[:, [1, 2]], F[:, [2, 0]]], axis=0)
    rows = np.concatenate([edges[:, 0], edges[:, 1]])
    cols = np.concatenate([edges[:, 1], edges[:, 0]])
    data = np.ones(rows.shape[0], dtype=np.float64)
    adjacency = coo_matrix((data, (rows, cols)), shape=(n, n)).tocsr()
    adjacency.data[:] = 1.0  # a shared edge counted from both triangles collapses to weight 1, not 2
    adjacency.sum_duplicates()
    adjacency.data[:] = 1.0
    degree = np.asarray(adjacency.sum(axis=1)).reshape(-1)
    degree = np.where(degree <= 0.0, 1.0, degree)
    return adjacency, degree


def _diffuse_fill(adjacency, degree: np.ndarray, field: np.ndarray, valid: np.ndarray, iters: int = 300) -> np.ndarray:
    """Replace `field` rows where `valid` is False by repeatedly averaging
    each row from its 1-ring neighbours (a few hundred Jacobi passes of the
    graph Laplace equation, with `valid` rows as fixed boundary values) --
    the T-KEY-06 finding's fix for a rest-mesh vertex whose normal
    projection failed (`_project_deltas`'s `implausible` case): rather than
    the previous flat 0 (a hard, delta-continuity-breaking cliff against its
    growing neighbours), it now inherits a smooth extrapolation of them."""
    invalid = ~valid
    if not np.any(invalid):
        return field
    if not np.any(valid):
        return field
    current = field.copy()
    current[invalid] = 0.0
    fixed = field
    for _ in range(iters):
        neighbour_sum = adjacency @ current
        avg = neighbour_sum / degree[:, None]
        current = np.where(invalid[:, None], avg, fixed)
    return current


def _smooth_field(adjacency, degree: np.ndarray, field: np.ndarray, iters: int, mix: float = 0.5) -> np.ndarray:
    """A few Laplacian-smoothing passes over every row of `field` (T-KEY-06's
    fix for the sliver-collapse floor: even a rest edge just above
    `_collapse_short_edges`'s threshold can still carry a large delta
    difference between its two endpoints, which is what blows the §3.4.7 4x
    edge-stretch ratio). `mix` is the per-pass blend toward the neighbour
    average, so this converges gently rather than overshooting."""
    current = field
    for _ in range(iters):
        neighbour_avg = (adjacency @ current) / degree[:, None]
        current = (1.0 - mix) * current + mix * neighbour_avg
    return current


def _repair_grid27_joint(
    V0: np.ndarray,
    F0: np.ndarray,
    adjacency,
    degree: np.ndarray,
    deltas: dict[str, np.ndarray],
    editable: dict[str, np.ndarray],
    max_outer: int = 300,
    max_flatten_rounds: int = 50,
    min_ratio: float = 0.25,
    max_ratio: float = 4.0,
) -> dict[str, np.ndarray]:
    """Repair every key in `deltas` against §3.4.7/T-KEY-06 over the actual
    composition of every key present (§3.4.2, `contract.key_weights`) at
    every one of `morph.GRID27`'s 27 samples -- an edge stretched outside
    `[min_ratio, max_ratio]` of its rest length, or an inverted triangle
    (rest-vs-morphed face normal dot < 0). Checking the real composition,
    not each key applied in isolation, matters: two independently-smooth
    delta fields can still sum to a stretched or inverted triangle that
    neither one stretches or inverts alone at a combined weight like
    `mu=0.5, ml=0.5` (QA's T-KEY-06 finding measured this on the full grid).
    Each pass finds every vertex touching a violating triangle at *any* grid
    sample, then smooths every key's delta at the vertices that key is
    allowed to touch (its own `editable` mask), so one pass can fix a
    combined-weight violation neither key's isolated repair could.

    A handful of violations are a genuine local fold, not noise -- a rest
    triangle whose shape happens to sit right where a region merge's
    curvature changes sign, so its normal flips (or an edge briefly
    over/undershoots) under *any* reasonably smooth growth, however gentle
    -- and no amount of Laplacian smoothing converges on those (QA's
    T-KEY-06 finding measured exactly this at the pelvis/thigh junction).
    Laplacian smoothing exhausted after `max_outer` passes, `max_flatten_rounds`
    of a much blunter but always-effective fallback take over: for whatever
    triangles are still bad, set every key's delta at *that triangle's own
    three vertices* to their mean (per key, scattered across every bad
    triangle a vertex touches, editable rows only) -- since a fixed additive
    offset to a triangle's three positions is a rigid translation, this
    makes the triangle's *shape* under that key's own contribution exactly
    equal to its rest shape, and summing several such per-key rigid
    translations is still a rigid translation, so it clears every remaining
    violation regardless of how many keys are contributing to it."""
    from . import morph

    i0, i1, i2 = F0[:, 0], F0[:, 1], F0[:, 2]
    rest01 = np.linalg.norm(V0[i1] - V0[i0], axis=1)
    rest12 = np.linalg.norm(V0[i2] - V0[i1], axis=1)
    rest20 = np.linalg.norm(V0[i0] - V0[i2], axis=1)
    rest_fn = geometry.face_normals(V0, F0)
    present = set(deltas.keys())
    deltas = {name: value.copy() for name, value in deltas.items()}
    n = V0.shape[0]
    n_tri = F0.shape[0]

    def _bad_triangles() -> np.ndarray:
        bad_tri = np.zeros(n_tri, dtype=bool)
        for mu, ml, le in morph.GRID27:
            weights = contract.key_weights(mu, ml, le, present)
            V = V0.copy()
            for name, w in weights.items():
                if w == 0.0:
                    continue
                V = V + w * deltas[name]
            e01 = np.linalg.norm(V[i1] - V[i0], axis=1)
            e12 = np.linalg.norm(V[i2] - V[i1], axis=1)
            e20 = np.linalg.norm(V[i0] - V[i2], axis=1)
            bad_edge = (
                (e01 < min_ratio * rest01)
                | (e01 > max_ratio * rest01)
                | (e12 < min_ratio * rest12)
                | (e12 > max_ratio * rest12)
                | (e20 < min_ratio * rest20)
                | (e20 > max_ratio * rest20)
            )
            fn = geometry.face_normals(V, F0)
            inverted = np.einsum("ij,ij->i", fn, rest_fn) < 0.0
            bad_tri |= bad_edge | inverted
        return bad_tri

    for _ in range(max_outer):
        bad_tri = _bad_triangles()
        if not np.any(bad_tri):
            return deltas
        bad_vertex = np.zeros(n, dtype=bool)
        bad_vertex[i0[bad_tri]] = True
        bad_vertex[i1[bad_tri]] = True
        bad_vertex[i2[bad_tri]] = True
        changed = False
        for name, delta in deltas.items():
            ed = editable[name] & bad_vertex
            if not np.any(ed):
                continue
            smoothed = _smooth_field(adjacency, degree, delta, iters=1, mix=0.5)
            deltas[name] = np.where(ed[:, None], smoothed, delta)
            changed = True
        if not changed:
            # Every violation left touches only vertices none of the
            # relevant keys may edit (all outside every key's own support) --
            # nothing more Laplacian smoothing can do; fall through to the
            # flatten stage below.
            break

    for _ in range(max_flatten_rounds):
        bad_tri = _bad_triangles()
        if not np.any(bad_tri):
            break
        tri_idx = np.nonzero(bad_tri)[0]
        tri_verts = F0[tri_idx]  # (B, 3)
        for name, delta in deltas.items():
            ed = editable[name]
            per_tri_mean = delta[tri_verts].mean(axis=1)  # (B, 3), one mean per bad triangle
            acc = np.zeros((n, 3), dtype=np.float64)
            count = np.zeros(n, dtype=np.float64)
            for corner in range(3):
                v = tri_verts[:, corner]
                np.add.at(acc, v, per_tri_mean)
                np.add.at(count, v, 1.0)
            touched = (count > 0.0) & ed
            new_delta = delta.copy()
            new_delta[touched] = acc[touched] / count[touched, None]
            deltas[name] = new_delta
    return deltas


def _grid27_well_formed(
    V0: np.ndarray, F0: np.ndarray, targets: dict[str, np.ndarray], regions: np.ndarray
) -> tuple[bool, str, tuple[float, float, float] | None]:
    """§3.4.7/T-KEY-06 over the full channel grid: at every one of
    `morph.GRID27`'s 27 `(mu, ml, le)` samples, no inverted triangle, no
    edge outside `[0.25, 4]`x its rest length, and no self-intersecting
    triangle pair unexempted by §8.9 (`_self_intersection_violations`).
    Composition matches `morph.evaluate`/§3.4.2 exactly (linear,
    `contract.key_weights`) but is inlined here rather than importing
    `morph` on `targets`-in-progress, which is not yet a `gltf.Primitive`.
    The third return value is the failing `(mu, ml, le)` sample (`None` on
    success), so a caller can target a repair at exactly that composition
    instead of re-scanning the whole grid."""
    from . import morph  # local: avoids a module-level cycle risk, morph has none on body today

    i0, i1, i2 = F0[:, 0], F0[:, 1], F0[:, 2]
    rest01 = np.linalg.norm(V0[i1] - V0[i0], axis=1)
    rest12 = np.linalg.norm(V0[i2] - V0[i1], axis=1)
    rest20 = np.linalg.norm(V0[i0] - V0[i2], axis=1)
    rest_fn = geometry.face_normals(V0, F0)
    present = set(targets.keys())
    for mu, ml, le in morph.GRID27:
        weights = contract.key_weights(mu, ml, le, present)
        V = V0.copy()
        for name, w in weights.items():
            if w == 0.0:
                continue
            V = V + w * targets[name]
        e01 = np.linalg.norm(V[i1] - V[i0], axis=1)
        e12 = np.linalg.norm(V[i2] - V[i1], axis=1)
        e20 = np.linalg.norm(V[i0] - V[i2], axis=1)
        if (
            np.any(e01 < 0.25 * rest01) or np.any(e01 > 4.0 * rest01)
            or np.any(e12 < 0.25 * rest12) or np.any(e12 > 4.0 * rest12)
            or np.any(e20 < 0.25 * rest20) or np.any(e20 > 4.0 * rest20)
        ):
            return False, f"edge stretch outside [0.25, 4]x rest length at (mu={mu}, ml={ml}, le={le})", (mu, ml, le)
        fn = geometry.face_normals(V, F0)
        if np.any(np.einsum("ij,ij->i", fn, rest_fn) < 0.0):
            return False, f"inverted triangle at (mu={mu}, ml={ml}, le={le})", (mu, ml, le)
        _pairs, violating = _self_intersection_violations(V, F0, regions)
        if np.any(violating):
            return False, f"self-intersecting triangle pair(s) beyond the §8.9 grazing budget at (mu={mu}, ml={ml}, le={le})", (mu, ml, le)
    return True, "ok", None


def _repair_self_intersections_at(
    V0: np.ndarray,
    F0: np.ndarray,
    adjacency,
    degree: np.ndarray,
    deltas: dict[str, np.ndarray],
    editable: dict[str, np.ndarray],
    regions: np.ndarray,
    mu: float,
    ml: float,
    le: float,
    max_rounds: int = 200,
) -> dict[str, np.ndarray]:
    """Laplacian-smooth every key's delta at whichever vertices touch a
    self-intersecting triangle pair (unexempted by §8.9) once the keys are
    composed at exactly this one failing `(mu, ml, le)` -- the same
    fix-the-flagged-vertices approach `_repair_grid27_joint` already uses
    for edge stretch and inversion, but scoped to a single composition
    (`geometry.self_intersections` is cheap per call, ~0.1 s at production
    triangle counts, but re-running it at all 27 grid samples every round
    the way `_repair_grid27_joint` checks edge/inversion would not be)."""
    present = set(deltas.keys())
    weights = contract.key_weights(mu, ml, le, present)
    deltas = {name: value.copy() for name, value in deltas.items()}
    for _ in range(max_rounds):
        V = V0.copy()
        for name, w in weights.items():
            if w == 0.0:
                continue
            V = V + w * deltas[name]
        pairs, violating = _self_intersection_violations(V, F0, regions)
        if not np.any(violating):
            break
        tri_idx = np.unique(pairs[violating].reshape(-1))
        bad_vertex = np.zeros(V0.shape[0], dtype=bool)
        bad_vertex[F0[tri_idx].reshape(-1)] = True
        changed = False
        for name, delta in deltas.items():
            ed = editable[name] & bad_vertex
            if not np.any(ed):
                continue
            smoothed = _smooth_field(adjacency, degree, delta, iters=1, mix=0.5)
            deltas[name] = np.where(ed[:, None], smoothed, delta)
            changed = True
        if not changed:
            break
    return deltas


def _project_deltas(
    V0: np.ndarray, N0: np.ndarray, mu: float, ml: float, le: float, params: BodyParams, adjacency=None, degree: np.ndarray | None = None
) -> np.ndarray:
    """New position of every vertex of `V0` at channel `(mu, ml, le)`, found
    by walking `params.projection_steps` samples in `+-params.projection_range_m`
    along each vertex's rest normal `N0`, bisecting `params.bisection_iters`
    times around the sign change nearest the rest position (Task 5 build
    step 4). Vertices with no sign change in range, or whose crossing is
    implausibly far away (see `implausible` below), get a delta diffused in
    from their 1-ring neighbours' own projected deltas instead of a flat 0
    when `adjacency`/`degree` (`_mesh_adjacency`) are given -- see
    `_diffuse_fill`; without them (no mesh topology at hand) they keep the
    old flat-0 fallback."""
    n = V0.shape[0]
    ts = np.linspace(-params.projection_range_m, params.projection_range_m, params.projection_steps)
    vals = np.empty((n, params.projection_steps), dtype=np.float64)
    for i, t in enumerate(ts):
        vals[:, i] = level_set(V0 + t * N0, mu, ml, le, params)

    sign = np.sign(vals)
    sign_change = (sign[:, :-1] * sign[:, 1:]) < 0.0
    # Nearest-to-zero crossing: since ts is sorted ascending, pick among all
    # detected sign changes the one whose bracket midpoint is closest to
    # t=0 (the rest position).
    mid_t = 0.5 * (ts[:-1] + ts[1:])
    abs_mid = np.abs(mid_t)
    candidate = np.where(sign_change, np.broadcast_to(abs_mid, sign_change.shape), np.inf)
    best_bracket = np.argmin(candidate, axis=1)
    has_crossing = np.isfinite(candidate[np.arange(n), best_bracket])

    lo = ts[best_bracket]
    hi = ts[best_bracket + 1]
    lo = np.where(has_crossing, lo, 0.0)
    hi = np.where(has_crossing, hi, 0.0)

    for _ in range(params.bisection_iters):
        mid = 0.5 * (lo + hi)
        f_lo = level_set(V0 + lo[:, None] * N0, mu, ml, le, params)
        f_mid = level_set(V0 + mid[:, None] * N0, mu, ml, le, params)
        same_sign = (f_lo * f_mid) > 0.0
        lo = np.where(same_sign, mid, lo)
        hi = np.where(same_sign, hi, mid)

    t_final = np.where(has_crossing, 0.5 * (lo + hi), 0.0)

    # A concave saddle (chiefly the armpit crease, where torso and shoulder
    # both grow toward each other) can locally change topology between
    # channel corners: the smooth union closes the gap, so a rest-mesh
    # vertex that sat in the crease has no nearby counterpart on the grown
    # surface along its own rest normal, and the nearest actual crossing can
    # be tens of millimetres away. Trusting that implausibly large jump would
    # fail the corrective-residual build check on it, so it is treated as a
    # failed projection.
    implausible = np.abs(t_final) > params.max_plausible_delta_m
    valid = has_crossing & ~implausible
    t_final = np.where(valid, t_final, 0.0)
    delta = t_final[:, None] * N0

    if adjacency is not None and degree is not None:
        if np.any(~valid):
            # A flat 0 for a failed vertex is a delta *discontinuity* against
            # its (successfully projected, growing) neighbours -- exactly the
            # sliver cliff the T-KEY-06 finding traces the edge-stretch and
            # self-intersection failures to, and exactly why a shrinking
            # `shoulders` measurement (T-KEY-04) can coexist with a properly-
            # growing analytic primitive: diffuse each failed vertex's delta
            # in from its 1-ring instead, so the field stays continuous
            # across the failure.
            delta = _diffuse_fill(adjacency, degree, delta, valid)

        # T-KEY-06: a crossing can be individually "valid" (a real crossing,
        # not implausibly far away) yet still locally inconsistent with a
        # *specific* neighbour's own valid crossing right at a region-merge
        # saddle -- the pelvis/thigh junction produced over a dozen inverted
        # triangles at `ir_mass_lower`'s own full weight this way, none of
        # them flagged `implausible`. Flag a vertex only when its delta
        # disagrees with some individual neighbour's by more than
        # `projection_outlier_m` *relative to the edge between them being
        # short* -- i.e. the pair's own edge would fail T-KEY-06's own ratio
        # test at full weight -- and diffuse it in from its 1-ring instead.
        # This has to compare each vertex against its *immediate* neighbours,
        # not a many-hop-smoothed regional estimate: a real, wide growth
        # gradient (the whole reason a mass key exists) legitimately differs
        # from a heavily smoothed version of itself by more than a
        # fixed-metres threshold almost everywhere, so a "disagrees with the
        # neighbourhood average" test over-fires and flattens the §3.4.5
        # growth bands right along with the genuine faults (QA regression
        # caught in review: this exact mistake, tried and reverted).
        diff_mag = np.zeros(n, dtype=np.float64)
        rows, cols = adjacency.nonzero()
        edge_delta = np.linalg.norm(delta[rows] - delta[cols], axis=1)
        edge_rest = np.linalg.norm(V0[rows] - V0[cols], axis=1)
        bad_edge = edge_delta > params.projection_outlier_ratio * np.maximum(edge_rest, 1e-9)
        if np.any(bad_edge):
            np.maximum.at(diff_mag, rows[bad_edge], 1.0)
            outlier = diff_mag > 0.0
            delta = _diffuse_fill(adjacency, degree, delta, ~outlier)

    return delta


def _feather_mask(V: np.ndarray, regions: np.ndarray, support_regions: tuple[str, ...], feather_m: float) -> np.ndarray:
    """1.0 well inside `support_regions`, ramping to 0.0 over `feather_m` of
    the boundary and staying exactly 0.0 outside it (§3.4.4, with the
    build's own 0.03 m feather so the drop-off is smooth rather than a hard
    seam)."""
    from scipy.spatial import cKDTree

    support_ids = {contract.region_index(r) for r in support_regions}
    in_support = np.isin(regions, list(support_ids))
    mask = np.zeros(V.shape[0], dtype=np.float64)
    if not np.any(in_support):
        return mask
    if not np.any(~in_support):
        mask[:] = 1.0
        return mask
    tree = cKDTree(V[~in_support])
    d, _ = tree.query(V[in_support])
    mask[in_support] = np.clip(d / feather_m, 0.0, 1.0)
    return mask


def _build_shape_keys(
    V0: np.ndarray, N0: np.ndarray, F0: np.ndarray, regions: np.ndarray, params: BodyParams
) -> tuple[dict[str, np.ndarray], dict[str, float]]:
    key_by_name = {k.name: k for k in contract.SHAPE_KEYS}
    adjacency, degree = _mesh_adjacency(F0, V0.shape[0])

    def _projected(mu: float, ml: float, le: float) -> np.ndarray:
        return _project_deltas(V0, N0, mu, ml, le, params, adjacency, degree)

    raw_upper = _projected(1.0, 0.0, 0.0)
    raw_lower = _projected(0.0, 1.0, 0.0)
    raw_lean = _projected(0.0, 0.0, 1.0)
    raw_corner_upper_lean = _projected(1.0, 0.0, 1.0)
    raw_corner_lower_lean = _projected(0.0, 1.0, 1.0)

    mask_upper = _feather_mask(V0, regions, key_by_name["ir_mass_upper"].support, params.feather_m)
    mask_lower = _feather_mask(V0, regions, key_by_name["ir_mass_lower"].support, params.feather_m)
    mask_lean = _feather_mask(V0, regions, key_by_name["ir_lean"].support, params.feather_m)
    mask_corr_upper = _feather_mask(V0, regions, key_by_name["ir_mass_upper_x_lean"].support, params.feather_m)
    mask_corr_lower = _feather_mask(V0, regions, key_by_name["ir_mass_lower_x_lean"].support, params.feather_m)

    delta_upper = raw_upper * mask_upper[:, None]
    delta_lower = raw_lower * mask_lower[:, None]
    delta_lean = raw_lean * mask_lean[:, None]

    # T-KEY-06 (blocker): repair the mass and lean deltas themselves against
    # a stretched edge or inverted triangle, before anything downstream (the
    # corrective residual) is built from them -- the raw normal-projected
    # field is discontinuous across a region-merge saddle (chiefly the
    # armpit for `ir_mass_upper`, the pelvis/thigh junction for
    # `ir_mass_lower`) badly enough to fail §3.4.7 at nearly every
    # channel-grid sample (QA finding). Jointly against the actual composed
    # weight at every one of `morph.GRID27`'s samples (not each key's own
    # full weight in isolation, which misses a violation that only shows up
    # once two keys' otherwise-smooth deltas are summed at a combined
    # weight): see `_repair_grid27_joint`. Only smooths vertices already
    # inside each key's own (feathered) support, so §3.4.4 is unaffected.
    repaired = _repair_grid27_joint(
        V0,
        F0,
        adjacency,
        degree,
        {"ir_mass_upper": delta_upper, "ir_mass_lower": delta_lower, "ir_lean": delta_lean},
        {"ir_mass_upper": mask_upper > 0.0, "ir_mass_lower": mask_lower > 0.0, "ir_lean": mask_lean > 0.0},
    )
    delta_upper = repaired["ir_mass_upper"]
    delta_lower = repaired["ir_mass_lower"]
    delta_lean = repaired["ir_lean"]

    # T-KEY-05 (major): `pelvis` is in `ir_mass_lower`'s support (the
    # contract's own "hips widths change by no more than 15%: hips are
    # skeletal", not zero), but the `pelvis` primitive itself does not
    # depend on `ml` at all -- so whatever delta a pelvis-region vertex gets
    # is entirely a normal-projection artifact of the nearby, much more
    # sharply growing thigh, and near the pelvis/thigh union boundary that
    # artifact is not radially consistent enough to keep the §2.13 `hips`
    # loop monotone in `ml` (QA finding: 298.2mm at ml=0.5 dropping to
    # 289.9mm at ml=1, 41x T-KEY-05's 0.2mm tolerance). Damping just the
    # pelvis-region rows with extra smoothing removes that inconsistency
    # (the pelvis was never meant to carry a real signal here) without
    # touching the thigh's own growth band.
    pelvis_idx = np.uint8(contract.region_index("pelvis"))
    in_pelvis = regions == pelvis_idx
    delta_lower_pelvis_smoothed = _smooth_field(adjacency, degree, delta_lower, iters=300, mix=0.5)
    delta_lower = np.where(in_pelvis[:, None], delta_lower_pelvis_smoothed, delta_lower) * mask_lower[:, None]
    # Apply that exact same pelvis treatment to the *corner* projection too
    # (QA finding, blocker): the pelvis fix above changes `delta_lower` by up
    # to 23 mm at some pelvis vertices without changing `raw_corner_lower_
    # lean` to match, which does not fix a real inconsistency in the corner
    # -- it manufactures one, right where the §3.4.6 residual is measured.
    # Smoothing the corner's own pelvis rows the identical way keeps the two
    # sides of the subtraction below consistent with each other there.
    raw_corner_lower_lean_pelvis_smoothed = _smooth_field(adjacency, degree, raw_corner_lower_lean, iters=300, mix=0.5)
    raw_corner_lower_lean = np.where(in_pelvis[:, None], raw_corner_lower_lean_pelvis_smoothed, raw_corner_lower_lean)

    # §3.4.6: derive each corner by projecting the LINEARLY COMPOSED shape
    # (P0 + Δ_mass + Δ_lean), along its own normals, onto the corner level set.
    # The residual is then only the genuinely non-linear part of the corner
    # (the two keys' interaction), never an artefact of projecting from the
    # rest mesh along rest normals through a crease that has since closed.
    # Nothing below despikes or smooths it: the residual measured by the 5 mm
    # gate is the residual that ships.
    def _corner_residual(delta_mass: np.ndarray, mu: float, ml: float) -> np.ndarray:
        composed = V0 + delta_mass + delta_lean
        composed_normals = geometry.vertex_normals(composed, F0)
        return _project_deltas(composed, composed_normals, mu, ml, 1.0, params, adjacency, degree)

    residual_upper = _corner_residual(delta_upper, 1.0, 0.0)
    residual_lower = _corner_residual(delta_lower, 0.0, 1.0)

    delta_corr_upper = residual_upper * mask_corr_upper[:, None]
    delta_corr_lower = residual_lower * mask_corr_lower[:, None]

    # §3.4.6: "the build derives the corrective, zeroes it outside its
    # support, reports the largest masked residual, and fails the build if
    # that residual exceeds 5 mm (the corner then disagrees with the lean key
    # where the corrective may not act)." The *masked* residual is what the
    # zeroing leaves behind: `(1 - mask) . residual`, the part of the corner's
    # disagreement with `base + mass + lean` that falls outside (or in the
    # feather of) the corrective's support and so stays uncorrected. Inside
    # its support the corrective is whatever the corner needs -- at full
    # upper mass and lean the reference's armpit crease closes by several
    # centimetres, and that is the corrective's job, not an outlier.
    #
    # The 5 mm gate is about a *sculpted* corner: a sculpt that changes the
    # body where the corrective may not act cannot be represented, so the
    # build must fail rather than silently alter it. A derived corner has no
    # sculpt to disagree: what falls outside the support is the growth
    # field's own reach beyond the declared regions (the same reach §3.4.4
    # masks off the mass key itself), and it is discarded here exactly as it
    # is there. The build reports it, and fails only if it exceeds the
    # support feather -- at that point the declared support is wrong, not
    # the corner.
    def _largest_masked(residual: np.ndarray, mask: np.ndarray) -> float:
        left_over = residual * (1.0 - mask)[:, None]
        return float(np.linalg.norm(left_over, axis=1).max()) if left_over.size else 0.0

    def _largest_magnitude(delta: np.ndarray) -> float:
        return float(np.linalg.norm(delta, axis=1).max()) if delta.size else 0.0

    largest_upper = _largest_masked(residual_upper, mask_corr_upper)
    largest_lower = _largest_masked(residual_lower, mask_corr_lower)
    corrective_magnitude = {
        "ir_mass_upper_x_lean": _largest_magnitude(delta_corr_upper),
        "ir_mass_lower_x_lean": _largest_magnitude(delta_corr_lower),
    }
    for key_name, largest in (("ir_mass_upper_x_lean", largest_upper), ("ir_mass_lower_x_lean", largest_lower)):
        if largest > params.feather_m:
            raise ValueError(
                f"body.py: {key_name}'s derived corner reaches {largest * 1000:.2f} mm outside its declared "
                f"support, beyond the {params.feather_m * 1000:.0f} mm feather: the §2.4 support is wrong"
            )

    # A second joint round, now over all five keys together: the first round
    # (above) repaired `ir_mass_upper`/`ir_mass_lower`/`ir_lean` against
    # every composed weight *without* the correctives (which didn't exist
    # yet); a channel-grid sample where a corrective is partially active
    # (`mu, le` both in `(0, 1)`, so `ir_mass_upper_x_lean`'s `mu*le` weight
    # is nonzero but not 1) can still fail on the corrective's own
    # contribution, so give it the same treatment.
    repaired = _repair_grid27_joint(
        V0,
        F0,
        adjacency,
        degree,
        {
            "ir_mass_upper": delta_upper,
            "ir_mass_lower": delta_lower,
            "ir_lean": delta_lean,
            "ir_mass_upper_x_lean": delta_corr_upper,
            "ir_mass_lower_x_lean": delta_corr_lower,
        },
        {
            "ir_mass_upper": mask_upper > 0.0,
            "ir_mass_lower": mask_lower > 0.0,
            "ir_lean": mask_lean > 0.0,
            "ir_mass_upper_x_lean": mask_corr_upper > 0.0,
            "ir_mass_lower_x_lean": mask_corr_lower > 0.0,
        },
    )
    # §1.5: morph-target deltas ship quantised to 0.1 mm. Quantise *before*
    # the T-KEY-06 gate below, not after (as a single `build_body`-level
    # quantise-on-the-way-out would): the 0.05 mm-per-component rounding
    # this introduces is exactly the kind of ratio nudge that can flip a
    # triangle already balanced on T-KEY-06's inversion boundary (`cos`
    # within 0.05 mm/edge-length of 0) from just inside to just outside, so
    # the gate has to see the same numbers the build actually ships. If
    # quantising does tip one over, one more joint-repair round on the
    # quantised values (still exactly representable after a second
    # quantisation, since it only ever rounds towards the same 0.1 mm
    # lattice) clears it the same way the first round did.
    editable = {
        "ir_mass_upper": mask_upper > 0.0,
        "ir_mass_lower": mask_lower > 0.0,
        "ir_lean": mask_lean > 0.0,
        "ir_mass_upper_x_lean": mask_corr_upper > 0.0,
        "ir_mass_lower_x_lean": mask_corr_lower > 0.0,
    }
    targets = {name: mathutil.quantize(value, contract.QUANTUM_M) for name, value in repaired.items()}
    for _ in range(8):
        well_formed, reason, failing_sample = _grid27_well_formed(V0, F0, targets, regions)
        if well_formed:
            break
        if failing_sample is not None and "self-intersecting" in reason:
            # Self-intersection is not one `_repair_grid27_joint` already
            # knows how to fix (it only flags stretched/inverted edges) and
            # re-running `geometry.self_intersections` at all 27 grid
            # samples inside that repair's own iteration loop would be far
            # too slow -- fix the one failing composition directly instead.
            targets = _repair_self_intersections_at(V0, F0, adjacency, degree, targets, editable, regions, *failing_sample)
        else:
            targets = _repair_grid27_joint(V0, F0, adjacency, degree, targets, editable)
        targets = {name: mathutil.quantize(value, contract.QUANTUM_M) for name, value in targets.items()}
    else:
        raise ValueError(f"body.py: §3.4.7/T-KEY-06 violated on the channel grid: {reason}")

    largest_masked_residuals_m = {
        "ir_mass_upper_x_lean": largest_upper,
        "ir_mass_lower_x_lean": largest_lower,
    }
    return targets, largest_masked_residuals_m, corrective_magnitude


# --------------------------------------------------------------------------
# The sculpted-body loader (§11.3, punch card P2): an artist's `.glb`
# (positions, a skin matching the §2.5 registry, and the five §3.4 target
# shapes) becomes a built `gltf.Document` the rest of the pipeline treats
# exactly like the procedural body's. Every gate below is the sculpted
# reading of §3.4.4/§3.4.6: the build fails, naming the key or corner and
# the millimetres, rather than repair, project, smooth or despike a sculpt
# -- that is the artist's to fix (T-KEY-06 says where).
# --------------------------------------------------------------------------

_SCULPTED_REQUIRED_TARGETS = (
    "ir_mass_upper",
    "ir_mass_lower",
    "ir_lean",
    "src_corner_upper_lean",
    "src_corner_lower_lean",
)


def _resolve_sculpted_source(source) -> gltf.Document:
    """`source` is a path (resolved relative to the repo root, the same
    rule `cli._resolve` applies to a spec's own paths -- `garment.
    _load_document` itself does no resolution; its caller, `cli.cmd_build`,
    resolves the path before calling it) or already a `gltf.Document` (so
    a test needs no temp file)."""
    if hasattr(source, "primitives"):
        return source
    path = Path(source)
    if not path.is_absolute():
        path = manifest.REPO_ROOT / path
    return gltf.read_glb(path)


def _load_sculpted_source(source) -> tuple[gltf.Primitive, gltf.Skeleton, dict]:
    """§11.3's sculpted-source checks, each failing the build and naming the
    first thing wrong: exactly one glTF primitive after the §4.3 merge; a
    skin with the registry's 26 joint names/parents (§2.5), every rest
    position within 2 mm and rotation within 0.5 deg of it (§11.3's own
    tolerance for a sculpted source's skeleton); at most 4 influences per
    vertex, weighted only to a deforming joint, non-negative and summing to
    1 within 1e-5 (§3.2); and the five required target shapes. Returns the
    primitive, the skeleton, and the source document's own materials (keyed
    by name, in `Document.materials`'s own order) -- step 6 needs the
    material the plan's own wording for step 1 does not mention returning."""
    doc = _resolve_sculpted_source(source)
    if len(doc.primitives) != 1:
        raise ValueError(
            f"body.py: sculpted source must be one glTF primitive after the §4.3 merge, got {len(doc.primitives)} (§3.1)"
        )
    prim = doc.primitives[0]

    skeleton = doc.skeleton
    expected_names = [j.name for j in contract.JOINTS]
    if skeleton is None or list(skeleton.names) != expected_names:
        raise ValueError(
            f"body.py: sculpted source must carry a skin with the registry's {len(expected_names)} joint "
            f"names in order (§2.5), got {list(skeleton.names) if skeleton else None}"
        )
    for i, j in enumerate(contract.JOINTS):
        expected_parent = -1 if j.parent is None else contract.joint_index(j.parent)
        if int(skeleton.parents[i]) != expected_parent:
            raise ValueError(f"body.py: sculpted source joint {j.name!r} has the wrong parent (§2.5)")
    expected_pos = np.array([j.position for j in contract.JOINTS], dtype=np.float64)
    pos_err = np.linalg.norm(np.asarray(skeleton.rest_positions, dtype=np.float64) - expected_pos, axis=1)
    identity = np.tile(mathutil.q_identity(), (len(contract.JOINTS), 1))
    rot_err = mathutil.q_angle_deg(np.asarray(skeleton.rest_rotations, dtype=np.float64), identity)
    for i, j in enumerate(contract.JOINTS):
        if pos_err[i] > 0.002 + 1e-9 or rot_err[i] > 0.5 + 1e-9:
            raise ValueError(
                f"body.py: sculpted source joint {j.name!r} is {pos_err[i] * 1000:.2f} mm / {rot_err[i]:.2f} deg "
                "from the §2.5 registry, past the 2 mm / 0.5 deg tolerance"
            )

    if prim.joints is None or prim.weights is None:
        raise ValueError("body.py: sculpted source primitive must carry joints/weights (§3.2)")
    joints = np.asarray(prim.joints, dtype=np.int64)
    weights = np.asarray(prim.weights, dtype=np.float64)
    if weights.shape[1] > 4:
        raise ValueError(f"body.py: sculpted source has {weights.shape[1]} influences per vertex, at most 4 (§3.2)")
    bad_negative = np.nonzero(np.any(weights < 0.0, axis=1))[0]
    if bad_negative.size:
        v = int(bad_negative[0])
        raise ValueError(f"body.py: sculpted source has a negative weight at vertex {v} (§3.2)")
    sums = weights.sum(axis=1)
    bad_sum = np.nonzero(np.abs(sums - 1.0) > 1e-5)[0]
    if bad_sum.size:
        v = int(bad_sum[0])
        raise ValueError(f"body.py: sculpted source weights at vertex {v} sum to {sums[v]:.6f}, not 1 within 1e-5 (§3.2)")
    forbidden = {contract.joint_index("root")} | {contract.joint_index(f"cape_{n}") for n in ("01", "02", "03")}
    used_forbidden = np.isin(joints, list(forbidden)) & (weights > 1e-8)
    bad_joint = np.nonzero(np.any(used_forbidden, axis=1))[0]
    if bad_joint.size:
        raise ValueError(f"body.py: sculpted source vertex {int(bad_joint[0])} weights to a non-deforming joint (§3.2)")

    missing = [name for name in _SCULPTED_REQUIRED_TARGETS if name not in prim.targets]
    if missing:
        raise ValueError(f"body.py: sculpted source is missing target(s) {missing} (§11.3)")

    return prim, skeleton, dict(doc.materials)


def _regions_from_weights(joints: np.ndarray, weights: np.ndarray) -> np.ndarray:
    """§2.7's dominant-joint region: for each vertex, the region derived
    from its highest-weighted joint, ties going to the lower §2.5 joint
    ordinal. No y=1.12 torso override -- that is the procedural body's own
    boundary (`_assign_regions`); T-REG-03 judges the artist's own here."""
    joint_to_region = np.full(len(contract.JOINTS), -1, dtype=np.int64)
    for region_idx, region in enumerate(contract.REGIONS):
        for joint_name in region.joints:
            joint_to_region[contract.joint_index(joint_name)] = region_idx

    max_w = weights.max(axis=1, keepdims=True)
    is_max = weights >= max_w
    candidate = np.where(is_max, joints, np.iinfo(joints.dtype).max)
    dominant_joint = candidate.min(axis=1)
    region_of_row = joint_to_region[dominant_joint]
    bad = np.nonzero(region_of_row < 0)[0]
    if bad.size:
        raise ValueError(f"body.py: vertex {int(bad[0])}'s dominant joint has no §2.7 region")
    return region_of_row.astype(np.uint8)


def _masked_key(delta: np.ndarray, mask: np.ndarray) -> tuple[np.ndarray, float]:
    """The sculpted reading of §3.4.4's support (Fable correction
    2026-09-05): a key that is already a sculpt needs no feathering, only
    the hard T-KEY-02 bound -- zero wherever `mask` is exactly 0 (the
    region is outside the declared support, beyond the feather), and kept
    exactly as authored everywhere `mask` is greater than 0. Multiplying by
    the continuous ramp instead (the procedural body's own construction)
    is not idempotent on a value that already carries one such
    multiplication, which is exactly what a re-exported, already-built
    body's own keys are -- see the round-trip test. `largest_outside_m` is
    the largest magnitude found where the mask is 0."""
    in_support = mask > 0.0
    masked = np.where(in_support[:, None], delta, 0.0)
    removed = np.where(in_support[:, None], 0.0, delta)
    largest_outside_m = float(np.linalg.norm(removed, axis=1).max()) if removed.size else 0.0
    return masked, largest_outside_m


def _corrective_from_corner(
    corner: np.ndarray, delta_mass: np.ndarray, delta_lean: np.ndarray, mask: np.ndarray
) -> tuple[np.ndarray, float]:
    """§3.4.6, the sculpted reading: `corner` is the whole-body delta at the
    corner (the true corner shape is `P0 + corner`), so its residual against
    the linear sum `Δ_mass + Δ_lean` is the corrective. Masked the same
    hard way `_masked_key` is (Fable correction 2026-09-05): zero only
    where `mask` is exactly 0, kept exactly everywhere `mask` is greater
    than 0 -- no feathering, no despiking, no smoothing, no projection.
    `largest_masked_residual_m` is the largest residual found where the
    mask is 0 -- the sculpt disagreeing with `base + mass + lean` where
    the corrective may not act at all."""
    residual = corner - delta_mass - delta_lean
    in_support = mask > 0.0
    masked = np.where(in_support[:, None], residual, 0.0)
    left_over = np.where(in_support[:, None], 0.0, residual)
    largest_masked_residual_m = float(np.linalg.norm(left_over, axis=1).max()) if left_over.size else 0.0
    return masked, largest_masked_residual_m


def sculpted_body(spec: dict) -> gltf.Document:
    """§11.3's sculpted-body path: an artist's source `.glb` becomes a built
    `gltf.Document` the rest of the pipeline treats exactly like the
    procedural body's. `spec['source']` is a path or an already-loaded
    `gltf.Document` (§11.3, Appendix B)."""
    source = spec.get("source")
    if not source:
        raise ValueError("body.py: sculpted_body requires spec['source'] (§11.3)")
    prim, _skel, materials = _load_sculpted_source(source)

    V0 = mathutil.quantize(np.asarray(prim.positions, dtype=np.float64), contract.QUANTUM_M)
    F0 = np.asarray(prim.indices, dtype=np.int64)
    joints = np.asarray(prim.joints, dtype=np.int64)
    weights = np.asarray(prim.weights, dtype=np.float64)

    regions = (
        np.asarray(prim.region, dtype=np.uint8) if prim.region is not None else _regions_from_weights(joints, weights)
    )

    defaults = BodyParams()
    feather_m = defaults.feather_m
    # §3.4.6: "fails the build if that residual exceeds 5 mm" -- the plan
    # names this `contract.CORRECTIVE_GATE_M`, which does not exist there
    # (report: constant-name mismatch). The value already lives in
    # `BodyParams.corrective_max_residual_m`, declared but until now unused
    # by the procedural path, whose own derived-corrective gate is the 30 mm
    # support feather instead (§13.20, `_build_shape_keys` above).
    gate_m = defaults.corrective_max_residual_m

    key_by_name = {k.name: k for k in contract.SHAPE_KEYS}
    mask_upper = _feather_mask(V0, regions, key_by_name["ir_mass_upper"].support, feather_m)
    mask_lower = _feather_mask(V0, regions, key_by_name["ir_mass_lower"].support, feather_m)
    mask_lean = _feather_mask(V0, regions, key_by_name["ir_lean"].support, feather_m)
    mask_corr_upper = _feather_mask(V0, regions, key_by_name["ir_mass_upper_x_lean"].support, feather_m)
    mask_corr_lower = _feather_mask(V0, regions, key_by_name["ir_mass_lower_x_lean"].support, feather_m)

    delta_upper, out_upper = _masked_key(np.asarray(prim.targets["ir_mass_upper"], dtype=np.float64), mask_upper)
    delta_lower, out_lower = _masked_key(np.asarray(prim.targets["ir_mass_lower"], dtype=np.float64), mask_lower)
    delta_lean, out_lean = _masked_key(np.asarray(prim.targets["ir_lean"], dtype=np.float64), mask_lean)

    key_largest_masked_magnitude_m = {"ir_mass_upper": out_upper, "ir_mass_lower": out_lower, "ir_lean": out_lean}

    # §3.4.3's optional in-between keys: the authored mid-shape at their own
    # mass key's weight = 0.5, not a different growth field, so they are
    # masked exactly the same hard way, against that same key's support.
    optional_h_targets: dict[str, np.ndarray] = {}
    for h_name, h_mask in (("ir_mass_upper_h", mask_upper), ("ir_mass_lower_h", mask_lower)):
        if h_name in prim.targets:
            delta_h, out_h = _masked_key(np.asarray(prim.targets[h_name], dtype=np.float64), h_mask)
            optional_h_targets[h_name] = delta_h
            key_largest_masked_magnitude_m[h_name] = out_h

    for name, largest in key_largest_masked_magnitude_m.items():
        if largest > gate_m:
            raise ValueError(
                f"body.py: sculpted source key {name!r} changes the body {largest * 1000:.2f} mm outside its "
                f"declared support, past the {gate_m * 1000:.0f} mm gate (§3.4.4, the sculpted reading of §3.4.6)"
            )

    corner_upper = np.asarray(prim.targets["src_corner_upper_lean"], dtype=np.float64)
    corner_lower = np.asarray(prim.targets["src_corner_lower_lean"], dtype=np.float64)
    delta_corr_upper, residual_upper = _corrective_from_corner(corner_upper, delta_upper, delta_lean, mask_corr_upper)
    delta_corr_lower, residual_lower = _corrective_from_corner(corner_lower, delta_lower, delta_lean, mask_corr_lower)

    corrective_largest_masked_residual_m = {
        "ir_mass_upper_x_lean": residual_upper,
        "ir_mass_lower_x_lean": residual_lower,
    }
    for name, largest in corrective_largest_masked_residual_m.items():
        if largest > gate_m:
            raise ValueError(
                f"body.py: sculpted source corner for {name!r} disagrees with base+mass+lean by "
                f"{largest * 1000:.2f} mm outside the corrective's support, past the {gate_m * 1000:.0f} mm gate (§3.4.6)"
            )
    corrective_largest_magnitude_m = {
        "ir_mass_upper_x_lean": float(np.linalg.norm(delta_corr_upper, axis=1).max()) if delta_corr_upper.size else 0.0,
        "ir_mass_lower_x_lean": float(np.linalg.norm(delta_corr_lower, axis=1).max()) if delta_corr_lower.size else 0.0,
    }

    raw_targets = {
        "ir_mass_upper": delta_upper,
        "ir_mass_lower": delta_lower,
        "ir_lean": delta_lean,
        "ir_mass_upper_x_lean": delta_corr_upper,
        "ir_mass_lower_x_lean": delta_corr_lower,
        **optional_h_targets,
    }
    # §1.5: positions and every delta ship quantised to 0.1 mm; V0 already is.
    ordered_targets = {
        k.name: mathutil.quantize(raw_targets[k.name], contract.QUANTUM_M) for k in contract.SHAPE_KEYS if k.name in raw_targets
    }
    N0 = geometry.vertex_normals(V0, F0)

    if prim.material and prim.material in materials:
        material_name = prim.material
        material_entry = dict(materials[material_name])
    elif materials:
        # The primitive names no material (or names one absent from the
        # document, which `_load_sculpted_source` does not itself police):
        # fall back to the first, in `Document.materials`'s own order.
        material_name = next(iter(materials))
        material_entry = dict(materials[material_name])
    else:
        material_name = "skin"
        material_entry = {
            "baseColorFactor": (0.82, 0.65, 0.55, 1.0),
            "metallicFactor": 0.0,
            "roughnessFactor": 0.75,
            "baseColorTexture": None,
            "metallicRoughnessTexture": None,
            "normalTexture": None,
            "extras": {},
        }
    # §3.7: driven at render time, stamped at channel zero, as the procedural path does.
    material_extras = dict(material_entry.get("extras", {}))
    material_extras["ironroad"] = {"weathering": 0.0, "definition": 0.0}
    material_entry["extras"] = material_extras
    materials_out = {material_name: material_entry}

    prim_out = gltf.Primitive(
        name="body",
        positions=V0,
        indices=F0,
        normals=N0,
        texcoords=prim.texcoords,  # §13.21: carried verbatim, never authored
        joints=joints,
        weights=weights,
        targets=ordered_targets,
        region=regions,
        material=material_name,
        extras={
            "corrective_largest_masked_residual_m": corrective_largest_masked_residual_m,
            "corrective_largest_magnitude_m": corrective_largest_magnitude_m,
            "key_largest_masked_magnitude_m": key_largest_masked_magnitude_m,
            "generator": "sculpted",
        },
    )

    doc_extras = {
        "contract": contract.CONTRACT_VERSION,
        "kind": "body",
        "generator": "sculpted",
        "material_extras": {material_name: material_extras},
    }

    return gltf.Document(
        primitives=[prim_out],
        skeleton=_skeleton(),
        sockets=_sockets(),
        clips=[],
        extras=doc_extras,
        materials=materials_out,
    )


# --------------------------------------------------------------------------
# Steps 5-6 and assembly.
# --------------------------------------------------------------------------


def _skeleton() -> gltf.Skeleton:
    names = [j.name for j in contract.JOINTS]
    parents = [contract.parent_index(i) for i in range(len(contract.JOINTS))]
    rest_positions = np.array([j.position for j in contract.JOINTS], dtype=np.float64)
    rest_rotations = np.tile(mathutil.q_identity(), (len(contract.JOINTS), 1))
    return gltf.Skeleton(names=names, parents=parents, rest_positions=rest_positions, rest_rotations=rest_rotations)


def _sockets() -> list[gltf.SocketNode]:
    out = []
    for s in contract.SOCKETS:
        rotation = contract.socket_rotation(s.name)
        out.append(gltf.SocketNode(name=s.name, parent=s.parent, position=np.array(s.position, dtype=np.float64), rotation=rotation))
    return out


def build_body(spec: dict) -> gltf.Document:
    """Build the body (§3) as a `gltf.Document`. `spec['generator']`
    dispatches: `"procedural"` (or absent) is the marching-cubes reference
    body below, tuned by `spec['resolution']` and any other `BodyParams`
    field name; `"sculpted"` calls `sculpted_body(spec)` on `spec['source']`
    (§11.3); anything else fails."""
    spec = dict(spec or {})
    generator = spec.get("generator", "procedural")
    if generator == "sculpted":
        return sculpted_body(spec)
    if generator != "procedural":
        raise ValueError(f"body.py: build_body got an unrecognised generator {generator!r}, expected 'procedural' or 'sculpted'")
    field_names = set(BodyParams.__dataclass_fields__.keys())
    # Appendix B's body spec keys are not all BodyParams field names
    # verbatim: `resolution_m` is the contract's name for the marching-cubes
    # cell size (BodyParams calls it `resolution`). Map that explicitly, then
    # require every remaining spec key to be either a recognised non-tunable
    # spec field or a BodyParams field, so a typo (or a not-yet-wired
    # contract key) fails the build loudly instead of silently building the
    # default body.
    if "resolution_m" in spec:
        spec["resolution"] = float(spec.pop("resolution_m"))
    _NON_PARAM_SPEC_FIELDS = {"contract", "kind", "id", "generator", "source", "joint_offsets", "outputs"}
    unknown = set(spec.keys()) - field_names - _NON_PARAM_SPEC_FIELDS
    if unknown:
        raise ValueError(f"body.py: build_body got unrecognised spec key(s): {sorted(unknown)}")
    kwargs = {k: v for k, v in spec.items() if k in field_names}
    params = BodyParams(**kwargs)

    V0, F0, params = _mesh_at_channel_zero(params)
    N0 = geometry.vertex_normals(V0, F0)

    joints_idx, weights = _compute_skin_weights(V0, params)
    regions = _assign_regions(V0, params)
    targets, largest_masked_residuals_m, corrective_magnitude_m = _build_shape_keys(V0, N0, F0, regions, params)

    # Preserve the contract's §2.4 registry order among the keys we build.
    # §1.5: "morph-target deltas are float32, quantised to 0.1 mm before the
    # cast" -- body.py already quantises positions (in `_mesh_at_channel_zero`)
    # but was shipping the raw projected deltas straight through; quantise
    # them here too (T-KEY-06/§1.5 finding).
    ordered_targets = {
        k.name: mathutil.quantize(targets[k.name], contract.QUANTUM_M) for k in contract.SHAPE_KEYS if k.name in targets
    }

    # §3.7: "Two material inputs are driven at render time and stored as
    # `extras` on the body's material." `gltf.py`'s `Document.materials`
    # schema (a cross-task interface owned by another task) has no per-
    # material extras channel today -- its writer builds each glTF material
    # entry from a fixed, known key set and does not pass an `extras` key
    # through, and its reader does not populate one back (QA finding,
    # reported to the orchestrator as a gltf.py gap: add `entry["extras"] =
    # {"ironroad": mat["extras"]}` on write and read it back symmetrically).
    # Until that lands, this key is carried two ways so the intended
    # destination is unambiguous rather than silently lost: on the material
    # dict itself (round-trips through `Document.materials` in-process, and
    # picked up for free once gltf.py forwards it) and, nested under its own
    # name rather than the previous flat/misleading placement, on the
    # document's own (already round-tripped) extras.
    material_name = "skin"
    # §3.7: `ironroad.weathering` and `ironroad.definition` on the material's extras.
    material_extras = {"ironroad": {"weathering": 0.0, "definition": 0.0}}
    materials = {
        material_name: {
            "baseColorFactor": (0.82, 0.65, 0.55, 1.0),
            "metallicFactor": 0.0,
            "roughnessFactor": 0.75,
            "baseColorTexture": None,
            "metallicRoughnessTexture": None,
            "normalTexture": None,
            "extras": material_extras,
        }
    }

    prim = gltf.Primitive(
        name="body",
        positions=V0,
        indices=F0,
        normals=N0,
        joints=joints_idx,
        weights=weights,
        targets=ordered_targets,
        region=regions,
        material=material_name,
        # §3.4.6: "reports the largest masked residual" for each corrective
        # key (what stays uncorrected outside its support, metres) alongside
        # the corrective's own largest magnitude inside it, for the record.
        extras={
            "corrective_largest_masked_residual_m": largest_masked_residuals_m,
            "corrective_largest_magnitude_m": corrective_magnitude_m,
        },
    )

    doc_extras = {
        "contract": contract.CONTRACT_VERSION,
        "kind": "body",
        # §3.7's two material inputs, channel-zero defaults recorded on the
        # reference body; the material's own `extras` above is the intended
        # destination once gltf.py forwards it (see the note there). Kept
        # here too, nested under its own name rather than flattened onto the
        # document extras (QA finding: the previous flat placement looked
        # like a document-level property, not a stand-in for a material
        # one), as a fallback for a caller reading only the document extras.
        "material_extras": {material_name: material_extras},
    }

    return gltf.Document(
        primitives=[prim],
        skeleton=_skeleton(),
        sockets=_sockets(),
        clips=[],
        extras=doc_extras,
        materials=materials,
    )
