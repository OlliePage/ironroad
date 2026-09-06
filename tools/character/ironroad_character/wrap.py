"""The wrap deformer, rigid fit and hang blend that a garment build uses to
derive its morph targets from the body's (§4.4).

`bind` and `evaluate` implement §4.4.1: for every source vertex, the closest
point on the body at channel zero is recorded as a triangle, barycentric
coordinates and a local-frame offset; `evaluate` reconstructs the bound
position under any morphed body. `rigid_fit`/`apply_fit` implement §4.4.2's
closed-form per-axis affine fit; `hang_lambda` is §4.4.3's blend weight;
`transfer_weights` is the soft-piece skin-weight rule of §4.4.4.
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from . import contract, geometry

__all__ = [
    "Binding",
    "bind",
    "evaluate",
    "transfer_weights",
    "rigid_fit",
    "apply_fit",
    "hang_lambda",
]

_EPS = 1e-12

# §4.4.2: fit policy -> the axes (0=x, 1=y, 2=z) it fits; the rest are held
# at scale 1. `scale_uniform` fits all three with one shared scalar.
_POLICY_AXES: dict[str, tuple[int, ...]] = {
    "scale_xz": (0, 2),
    "scale_xyz": (0, 1, 2),
    "scale_x": (0,),
    "scale_uniform": (0, 1, 2),
    "translate": (),
}


@dataclass
class Binding:
    """A piece's binding to the body at channel zero (§4.4.1), one row per vertex."""

    tri: np.ndarray  # (K,) int64: body triangle index
    bary: np.ndarray  # (K,3) float64: barycentric coordinates on that triangle
    offset_local: np.ndarray  # (K,3) float64: R_t^T . (v - q), the triangle-local offset "o"
    d: np.ndarray  # (K,) float64: (v - q) . n(q), the signed distance along the interpolated body normal


def _bary_interp(values: np.ndarray, F: np.ndarray, tri: np.ndarray, bary: np.ndarray) -> np.ndarray:
    """Barycentric combination of `values` (N, ...) at the vertices of triangle `tri`."""
    corners = np.asarray(values)[F[tri]]  # (K, 3, ...)
    # Weighted sum over the 3 corners, broadcasting bary over trailing dims.
    b0 = bary[:, 0].reshape((-1,) + (1,) * (corners.ndim - 2))
    b1 = bary[:, 1].reshape((-1,) + (1,) * (corners.ndim - 2))
    b2 = bary[:, 2].reshape((-1,) + (1,) * (corners.ndim - 2))
    return b0 * corners[:, 0] + b1 * corners[:, 1] + b2 * corners[:, 2]


def bind(P: np.ndarray, V0: np.ndarray, F: np.ndarray, N0: np.ndarray, tri_mask=None) -> Binding:
    """Bind vertices `P` (K,3) to the body `(V0, F)` at channel zero (§4.4.1).

    `N0` is the body's (N,3) vertex normals at `V0` (§3.4.1). The closest
    point search is exact (`geometry.closest_points`), restricted to
    `tri_mask` if given (a piece's `bind_regions`). `evaluate(bind(P, V0, F,
    N0), V0, F)` reproduces `P` exactly (the local frame is orthonormal).
    """
    P = np.atleast_2d(np.asarray(P, dtype=np.float64))
    V0 = np.asarray(V0, dtype=np.float64)
    F = np.asarray(F, dtype=np.int64)
    N0 = np.asarray(N0, dtype=np.float64)

    tri, bary, point, _signed_dist = geometry.closest_points(P, V0, F, mask=tri_mask)

    n_at_q = _bary_interp(N0, F, tri, bary)
    n_norm = np.linalg.norm(n_at_q, axis=1, keepdims=True)
    n_at_q = n_at_q / np.where(n_norm < _EPS, 1.0, n_norm)

    diff = P - point
    d = np.einsum("ki,ki->k", diff, n_at_q)

    frames = geometry.triangle_frames(V0, F)[tri]  # (K,3,3), columns e1, e2, n
    offset_local = np.einsum("kji,kj->ki", frames, diff)  # R_t^T . diff

    return Binding(tri=tri, bary=bary, offset_local=offset_local, d=d)


def evaluate(b: Binding, V: np.ndarray, F: np.ndarray) -> np.ndarray:
    """The wrap deformer's position under the body `(V, F)`: `q(c) + R_t(c) . o` (§4.4.1)."""
    V = np.asarray(V, dtype=np.float64)
    F = np.asarray(F, dtype=np.int64)
    q = _bary_interp(V, F, b.tri, b.bary)
    frames = geometry.triangle_frames(V, F)[b.tri]  # (K,3,3), columns e1, e2, n
    offset_world = np.einsum("kij,kj->ki", frames, b.offset_local)  # R_t . o
    return q + offset_world


def transfer_weights(b: Binding, joints: np.ndarray, weights: np.ndarray):
    """Soft-piece skin weights transferred through the binding (§4.4.4).

    `joints`/`weights` are the body's per-corner joint indices and weights at
    the binding triangle's three vertices, shape (K,3,4) int/float64 (i.e.
    `body_joints[F[b.tri]]`, `body_weights[F[b.tri]]`): up to 4 influences per
    corner, barycentric-interpolated to up to 12 candidates per bound vertex.
    `w(q)[j]` is the SUM of every candidate slot naming joint `j` (a joint
    appearing at more than one corner is one influence, not several); the
    result is the four joints with the largest such sum, renormalised to sum
    to 1. Ties keep the lower joint ordinal. A vertex with fewer than four
    distinct candidate joints is padded with repeats of its top joint at
    weight 0, so the four returned joint ordinals may coincide only in that
    all-candidates-agree case -- never through an unmerged duplicate. Returns
    `(joints (K,4) int64, weights (K,4) float64)`.
    """
    joints = np.asarray(joints, dtype=np.int64)
    weights = np.asarray(weights, dtype=np.float64)
    bary = b.bary
    k = joints.shape[0]
    n_influence = joints.shape[1] * joints.shape[2]

    flat_joints = joints.reshape(k, n_influence)
    flat_weights = (weights * bary[:, :, None]).reshape(k, n_influence)

    # §4.4.4: w(q)[j] is the SUM of the barycentric-scaled contributions from
    # every corner/slot that names joint j -- a joint appearing at more than
    # one corner (or twice at one corner) must have its weight merged before
    # truncation, not treated as independent candidates. Accumulate into a
    # dense (k, n_joints) table first, and separately track which joints were
    # actually named by at least one candidate slot (a joint can be a real,
    # zero-weight candidate; that still counts as present).
    n_joints = int(flat_joints.max()) + 1 if flat_joints.size else 1
    rows_flat = np.repeat(np.arange(k), n_influence)
    cols_flat = flat_joints.reshape(-1)

    dense = np.zeros((k, n_joints), dtype=np.float64)
    np.add.at(dense, (rows_flat, cols_flat), flat_weights.reshape(-1))

    present = np.zeros((k, n_joints), dtype=bool)
    present[rows_flat, cols_flat] = True
    n_present = present.sum(axis=1)

    # Rank present joints by weight (largest first, ties -> lowest joint
    # ordinal); absent joints sort after every present one regardless of
    # weight, via a sentinel key that never affects the actual weight read
    # back from `dense` below.
    rank_key = np.where(present, dense, -1.0)
    order = np.argsort(-rank_key, axis=1, kind="stable")
    top = order[:, :4]
    rows = np.arange(k)[:, None]
    top_joints = top.astype(np.int64)
    top_weights = dense[rows, top]  # 0 for any padded (absent) slot

    # Fewer than four distinct candidate joints: pad the remaining slots with
    # the row's own top joint (weight already 0 there) rather than an
    # unrelated low-ordinal joint that was never actually a candidate.
    col_idx = np.arange(4)[None, :]
    needs_pad = col_idx >= n_present[:, None]
    top_joints = np.where(needs_pad, top_joints[:, :1], top_joints)

    sums = top_weights.sum(axis=1, keepdims=True)
    sums = np.where(sums < _EPS, 1.0, sums)
    top_weights = top_weights / sums
    return top_joints, top_weights


def rigid_fit(rest: np.ndarray, target: np.ndarray, anchor: np.ndarray, policy: str):
    """The closed-form per-axis affine fit of §4.4.2.

    `rest`/`target` are the contact set's (K,3) rest and key-corner wrapped
    positions; `anchor` is the (3,) anchor joint's rest position; `policy` is
    one of `scale_xz`, `scale_xyz`, `scale_x`, `scale_uniform`, `translate`.
    Returns `(scale (3,) float64, translation (3,) float64, held_axes (3,)
    bool)`: axes not in the policy, and any policy axis whose contact-set
    rest extent is below `RIGID_HELD_AXIS_EXTENT`, are held at scale 1 (and
    reported in `held_axes`); translation is always fitted on all three axes.
    Never clamps the fitted scale.
    """
    rest = np.asarray(rest, dtype=np.float64)
    target = np.asarray(target, dtype=np.float64)
    anchor = np.asarray(anchor, dtype=np.float64)

    x = rest - anchor
    y = target - anchor

    policy_axes = _POLICY_AXES[policy]
    held = np.array([axis not in policy_axes for axis in range(3)], dtype=bool)

    extents = x.max(axis=0) - x.min(axis=0)
    thin = [axis for axis in policy_axes if extents[axis] < contract.RIGID_HELD_AXIS_EXTENT]
    for axis in thin:
        held[axis] = True
    active_axes = [axis for axis in policy_axes if axis not in thin]

    scale = np.ones(3, dtype=np.float64)
    translation = np.zeros(3, dtype=np.float64)

    # Held axes (out of policy, or too thin to trust): scale 1, translation
    # by the least-squares constant offset (the closed form with s fixed at 1).
    for axis in range(3):
        if held[axis]:
            translation[axis] = y[:, axis].mean() - x[:, axis].mean()

    if policy == "scale_uniform":
        if active_axes:
            xc_parts = []
            yc_parts = []
            for axis in active_axes:
                xc_parts.append(x[:, axis] - x[:, axis].mean())
                yc_parts.append(y[:, axis] - y[:, axis].mean())
            xc = np.concatenate(xc_parts)
            yc = np.concatenate(yc_parts)
            denom = float(np.sum(xc * xc))
            s = 1.0 if denom < _EPS else float(np.sum(xc * yc) / denom)
            for axis in active_axes:
                scale[axis] = s
                translation[axis] = y[:, axis].mean() - s * x[:, axis].mean()
    else:
        for axis in active_axes:
            xa, ya = x[:, axis], y[:, axis]
            xbar, ybar = xa.mean(), ya.mean()
            xc, yc = xa - xbar, ya - ybar
            denom = float(np.sum(xc * xc))
            s = 1.0 if denom < _EPS else float(np.sum(xc * yc) / denom)
            scale[axis] = s
            translation[axis] = ybar - s * xbar

    return scale, translation, held


def apply_fit(P: np.ndarray, anchor: np.ndarray, scale: np.ndarray, translation: np.ndarray) -> np.ndarray:
    """Apply a rigid fit's affine transform: `diag(scale) . (P - anchor) + anchor + translation` (§4.4.2)."""
    P = np.asarray(P, dtype=np.float64)
    anchor = np.asarray(anchor, dtype=np.float64)
    scale = np.asarray(scale, dtype=np.float64)
    translation = np.asarray(translation, dtype=np.float64)
    return anchor + scale * (P - anchor) + translation


def hang_lambda(d: np.ndarray) -> np.ndarray:
    """The hang blend weight `clamp((|d| - lo) / (hi - lo), 0, 1)` of §4.4.3, from `HANG_BLEND`."""
    d = np.asarray(d, dtype=np.float64)
    lo, hi = contract.HANG_BLEND
    lam = (np.abs(d) - lo) / (hi - lo)
    return np.clip(lam, 0.0, 1.0)
