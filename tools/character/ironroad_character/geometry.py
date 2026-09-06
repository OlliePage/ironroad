"""Mesh geometry: normals, manifold checks, volumes, closest point, rays,
plane sections and triangle-triangle intersections.

Every function takes `V: (N,3) float64` vertex positions and `F: (M,3) int64`
triangle indices (right-hand winding: `normal = (v1-v0) x (v2-v0)`), and
returns numpy arrays or Python scalars/tuples as noted. Only numpy and
`scipy.spatial.cKDTree` are used (§ ground rules): no randomness, no
reliance on set/dict iteration order for output.
"""

from __future__ import annotations

import numpy as np
from scipy.spatial import cKDTree

__all__ = [
    "face_normals",
    "vertex_normals",
    "is_closed_manifold",
    "degenerate_faces",
    "signed_volume",
    "region_volumes",
    "closest_points",
    "ray_hits",
    "plane_section_extent",
    "self_intersections",
    "intersections_between",
    "mirror_distance",
    "triangle_frames",
]

_EPS = 1e-9


# --------------------------------------------------------------------------
# Normals
# --------------------------------------------------------------------------


def face_normals(V: np.ndarray, F: np.ndarray) -> np.ndarray:
    """Unit face normals `(v1-v0) x (v2-v0)`, shape (M,3) float64."""
    V = np.asarray(V, dtype=np.float64)
    F = np.asarray(F, dtype=np.int64)
    v0, v1, v2 = V[F[:, 0]], V[F[:, 1]], V[F[:, 2]]
    n = np.cross(v1 - v0, v2 - v0)
    norm = np.linalg.norm(n, axis=1, keepdims=True)
    norm = np.where(norm < _EPS, 1.0, norm)
    return n / norm


def vertex_normals(V: np.ndarray, F: np.ndarray) -> np.ndarray:
    """Area-weighted, normalised vertex normals, shape (N,3) float64."""
    V = np.asarray(V, dtype=np.float64)
    F = np.asarray(F, dtype=np.int64)
    v0, v1, v2 = V[F[:, 0]], V[F[:, 1]], V[F[:, 2]]
    face_n = np.cross(v1 - v0, v2 - v0)  # magnitude 2*area, direction outward
    vn = np.zeros_like(V)
    np.add.at(vn, F[:, 0], face_n)
    np.add.at(vn, F[:, 1], face_n)
    np.add.at(vn, F[:, 2], face_n)
    norm = np.linalg.norm(vn, axis=1, keepdims=True)
    norm = np.where(norm < _EPS, 1.0, norm)
    return vn / norm


# --------------------------------------------------------------------------
# Manifold / degeneracy / volume
# --------------------------------------------------------------------------


def is_closed_manifold(V: np.ndarray, F: np.ndarray) -> tuple[bool, str]:
    """True (and "ok") iff every edge is shared by exactly two triangles with
    opposite orientation and the mesh is one connected component."""
    F = np.asarray(F, dtype=np.int64)
    n = F.shape[0]
    if n == 0:
        return False, "no triangles"
    undirected: dict[tuple[int, int], list[tuple[int, int, int]]] = {}
    for ti in range(n):
        a, b, c = int(F[ti, 0]), int(F[ti, 1]), int(F[ti, 2])
        for u, v in ((a, b), (b, c), (c, a)):
            key = (u, v) if u < v else (v, u)
            undirected.setdefault(key, []).append((ti, u, v))
    for key, entries in undirected.items():
        if len(entries) != 2:
            return False, f"edge {key} shared by {len(entries)} triangle(s), expected 2"
        (_, u0, v0), (_, u1, v1) = entries
        if (u0, v0) == (u1, v1):
            return False, f"edge {key} has matching orientation on both triangles"
    parent = list(range(n))

    def find(x: int) -> int:
        while parent[x] != x:
            parent[x] = parent[parent[x]]
            x = parent[x]
        return x

    def union(x: int, y: int) -> None:
        rx, ry = find(x), find(y)
        if rx != ry:
            parent[rx] = ry

    for entries in undirected.values():
        (t0, _, _), (t1, _, _) = entries
        union(t0, t1)
    roots = {find(i) for i in range(n)}
    if len(roots) != 1:
        return False, f"{len(roots)} connected components"
    return True, "ok"


def degenerate_faces(
    V: np.ndarray, F: np.ndarray, min_edge: float = 1e-3, min_area: float = 1e-7
) -> np.ndarray:
    """True where a triangle has an edge shorter than `min_edge` or an area
    smaller than `min_area`, shape (M,) bool."""
    V = np.asarray(V, dtype=np.float64)
    F = np.asarray(F, dtype=np.int64)
    v0, v1, v2 = V[F[:, 0]], V[F[:, 1]], V[F[:, 2]]
    len0 = np.linalg.norm(v1 - v0, axis=1)
    len1 = np.linalg.norm(v2 - v1, axis=1)
    len2 = np.linalg.norm(v0 - v2, axis=1)
    area = 0.5 * np.linalg.norm(np.cross(v1 - v0, v2 - v0), axis=1)
    return (len0 < min_edge) | (len1 < min_edge) | (len2 < min_edge) | (area < min_area)


def signed_volume(V: np.ndarray, F: np.ndarray) -> float:
    """Signed volume (m^3) of a closed triangle mesh by the divergence theorem;
    positive for outward (right-hand) winding."""
    V = np.asarray(V, dtype=np.float64)
    F = np.asarray(F, dtype=np.int64)
    v0, v1, v2 = V[F[:, 0]], V[F[:, 1]], V[F[:, 2]]
    return float(np.sum(np.einsum("ij,ij->i", v0, np.cross(v1, v2))) / 6.0)


def region_volumes(
    V: np.ndarray, F: np.ndarray, tri_region: np.ndarray, origins: dict
) -> dict:
    """§3.4.5 per-region volume: `Σ (1/6)(v0-j)·((v1-j)×(v2-j))` over a
    region's triangles, `j` the given origin for that region (not the mesh
    origin -- the flux term is only origin-invariant for a closed surface, so
    a region's open patch gives a different number for a different `j` by
    design). Returns `{region: volume_m3}` for every key in `origins`."""
    V = np.asarray(V, dtype=np.float64)
    F = np.asarray(F, dtype=np.int64)
    tri_region = np.asarray(tri_region)
    result: dict = {}
    for r, j in origins.items():
        j = np.asarray(j, dtype=np.float64)
        mask = tri_region == r
        if not np.any(mask):
            result[r] = 0.0
            continue
        v0 = V[F[mask, 0]] - j
        v1 = V[F[mask, 1]] - j
        v2 = V[F[mask, 2]] - j
        result[r] = float(np.sum(np.einsum("ij,ij->i", v0, np.cross(v1, v2))) / 6.0)
    return result


# --------------------------------------------------------------------------
# Closest point on a triangle soup (exact, tie-broken by lowest index)
# --------------------------------------------------------------------------


def _closest_on_triangles(P: np.ndarray, A: np.ndarray, B: np.ndarray, C: np.ndarray):
    """Closest point on triangle (A,B,C) to P, broadcast over any leading
    shape. Returns (point, bary, dist) each shaped like the inputs."""
    ab = B - A
    ac = C - A
    ap = P - A
    d1 = np.einsum("...i,...i->...", ab, ap)
    d2 = np.einsum("...i,...i->...", ac, ap)

    shape = P.shape[:-1]
    bary = np.zeros(shape + (3,))
    point = np.zeros_like(P)
    resolved = np.zeros(shape, dtype=bool)

    m = (d1 <= 0) & (d2 <= 0) & ~resolved
    bary[m] = np.array([1.0, 0.0, 0.0])
    point[m] = A[m]
    resolved |= m

    bp = P - B
    d3 = np.einsum("...i,...i->...", ab, bp)
    d4 = np.einsum("...i,...i->...", ac, bp)
    m = (d3 >= 0) & (d4 <= d3) & ~resolved
    bary[m] = np.array([0.0, 1.0, 0.0])
    point[m] = B[m]
    resolved |= m

    vc = d1 * d4 - d3 * d2
    m = (vc <= 0) & (d1 >= 0) & (d3 <= 0) & ~resolved
    denom = np.where(m, d1 - d3, 1.0)
    v = np.where(m, d1 / denom, 0.0)
    pt = A + v[..., None] * ab
    bary_m = np.stack([1 - v, v, np.zeros_like(v)], axis=-1)
    point[m] = pt[m]
    bary[m] = bary_m[m]
    resolved |= m

    cp = P - C
    d5 = np.einsum("...i,...i->...", ab, cp)
    d6 = np.einsum("...i,...i->...", ac, cp)
    m = (d6 >= 0) & (d5 <= d6) & ~resolved
    bary[m] = np.array([0.0, 0.0, 1.0])
    point[m] = C[m]
    resolved |= m

    vb = d5 * d2 - d1 * d6
    m = (vb <= 0) & (d2 >= 0) & (d6 <= 0) & ~resolved
    denom = np.where(m, d2 - d6, 1.0)
    w = np.where(m, d2 / denom, 0.0)
    pt = A + w[..., None] * ac
    bary_m = np.stack([1 - w, np.zeros_like(w), w], axis=-1)
    point[m] = pt[m]
    bary[m] = bary_m[m]
    resolved |= m

    va = d3 * d6 - d5 * d4
    dd43 = d4 - d3
    dd56 = d5 - d6
    m = (va <= 0) & (dd43 >= 0) & (dd56 >= 0) & ~resolved
    denom = np.where(m, dd43 + dd56, 1.0)
    w2 = np.where(m, dd43 / denom, 0.0)
    pt = B + w2[..., None] * (C - B)
    bary_m = np.stack([np.zeros_like(w2), 1 - w2, w2], axis=-1)
    point[m] = pt[m]
    bary[m] = bary_m[m]
    resolved |= m

    m = ~resolved
    denom = np.where(m, va + vb + vc, 1.0)
    v2 = np.where(m, vb / denom, 0.0)
    w3 = np.where(m, vc / denom, 0.0)
    pt = A + ab * v2[..., None] + ac * w3[..., None]
    bary_m = np.stack([1 - v2 - w3, v2, w3], axis=-1)
    point[m] = pt[m]
    bary[m] = bary_m[m]

    dist = np.linalg.norm(P - point, axis=-1)
    return point, bary, dist


def _pick_best_candidate(dists: np.ndarray, tri_ids: np.ndarray):
    """Within a (rows, cands) batch of candidate distances/triangle ids, pick
    per row the candidate with the smallest distance, ties (within `_EPS`)
    broken by the lowest triangle id. Returns `(rows, chosen_local)` index
    arrays suitable for fancy-indexing `dists`/`tri_ids`/other same-shape
    arrays."""
    min_d = dists.min(axis=1)
    is_min = dists <= (min_d[:, None] + _EPS)
    candidate_for_min = np.where(is_min, tri_ids, np.iinfo(np.int64).max)
    chosen_local = np.argmin(candidate_for_min, axis=1)
    rows = np.arange(dists.shape[0])
    return rows, chosen_local


def _merge_best(best_dist, best_tri, best_point, best_bary, idx, cand_dist, cand_tri, cand_pt, cand_bary):
    """Fold a batch of newly-computed candidates (indexed into the `best_*`
    arrays by `idx`) into the running best, using the same
    "strictly closer, else tie broken by lowest triangle id" rule
    throughout `closest_points`."""
    cur = best_dist[idx]
    improve = cand_dist < cur - _EPS
    tie = np.abs(cand_dist - cur) <= _EPS
    take_tie = tie & (cand_tri < best_tri[idx])
    take = improve | take_tie
    g = idx[take]
    best_dist[g] = cand_dist[take]
    best_tri[g] = cand_tri[take]
    best_point[g] = cand_pt[take]
    best_bary[g] = cand_bary[take]


# Bounds that keep `closest_points`' peak allocation fixed regardless of how
# many query points or triangles are involved. The kNN candidate tensor for a
# block of query rows is shaped (rows, k, 3); capping `rows * k` bounds its
# size, and capping `k` itself (rather than letting it escalate all the way
# to `n_active`) guarantees termination in bounded memory even for a query
# point equidistant from every triangle (e.g. a sphere's centre), where the
# "safe to stop" condition is never satisfied before `k == n_active`. Rows
# that are still unsafe once `k` hits the cap fall back to an exact sweep
# over every active triangle, itself chunked to the same element budget.
_CANDIDATE_ELEMENT_BUDGET = 2_000_000
_K_CAP = 4096


def _closest_points_exact_sweep(P_block: np.ndarray, A: np.ndarray, B: np.ndarray, C: np.ndarray, active: np.ndarray, tri_chunk: int):
    """Exact closest point over the *entire* active triangle set for
    `P_block`, processing triangles in chunks of `tri_chunk` so peak memory
    stays bounded regardless of how many active triangles there are. Ties are
    broken to the lowest triangle id, matching the kNN path exactly."""
    n_active = A.shape[0]
    R = P_block.shape[0]
    best_dist = np.full(R, np.inf)
    best_tri = np.full(R, np.iinfo(np.int64).max, dtype=np.int64)
    best_point = np.zeros((R, 3))
    best_bary = np.zeros((R, 3))
    idx_all = np.arange(R)

    for t0 in range(0, n_active, tri_chunk):
        t1 = min(t0 + tri_chunk, n_active)
        Ac = np.broadcast_to(A[t0:t1][None, :, :], (R, t1 - t0, 3))
        Bc = np.broadcast_to(B[t0:t1][None, :, :], (R, t1 - t0, 3))
        Cc = np.broadcast_to(C[t0:t1][None, :, :], (R, t1 - t0, 3))
        Pexp = np.broadcast_to(P_block[:, None, :], (R, t1 - t0, 3))
        pts, barys, dists = _closest_on_triangles(Pexp, Ac, Bc, Cc)

        tri_ids = np.broadcast_to(active[t0:t1][None, :], (R, t1 - t0))
        rows, chosen_local = _pick_best_candidate(dists, tri_ids)
        cand_dist = dists[rows, chosen_local]
        cand_tri = tri_ids[rows, chosen_local]
        cand_pt = pts[rows, chosen_local]
        cand_bary = barys[rows, chosen_local]
        _merge_best(best_dist, best_tri, best_point, best_bary, idx_all, cand_dist, cand_tri, cand_pt, cand_bary)

    return best_tri, best_bary, best_point


def closest_points(
    P: np.ndarray,
    V: np.ndarray,
    F: np.ndarray,
    k_candidates: int = 12,
    mask=None,
):
    """Exact closest point on the (optionally masked) triangle soup for every
    row of `P` (K,3): ties within 1e-9 m of the minimum go to the lowest
    triangle index. Returns `(tri (K,) int64, bary (K,3), point (K,3),
    signed_dist (K,))`; `signed_dist` is `(P - point) . n(point)` with `n`
    the barycentric-interpolated vertex normal (positive outside)."""
    P = np.atleast_2d(np.asarray(P, dtype=np.float64))
    V = np.asarray(V, dtype=np.float64)
    F = np.asarray(F, dtype=np.int64)
    M = F.shape[0]

    if mask is None:
        active = np.arange(M, dtype=np.int64)
    else:
        mask_arr = np.asarray(mask)
        active = np.nonzero(mask_arr)[0] if mask_arr.dtype == bool else np.asarray(mask_arr, dtype=np.int64)
    if active.size == 0:
        raise ValueError("closest_points: mask selects no triangles")

    Fa = F[active]
    A, B, C = V[Fa[:, 0]], V[Fa[:, 1]], V[Fa[:, 2]]
    centroids = (A + B + C) / 3.0
    radii = np.maximum.reduce(
        [
            np.linalg.norm(A - centroids, axis=1),
            np.linalg.norm(B - centroids, axis=1),
            np.linalg.norm(C - centroids, axis=1),
        ]
    )
    max_r = float(radii.max())
    tree = cKDTree(centroids)
    n_active = active.size

    K = P.shape[0]
    best_dist = np.full(K, np.inf)
    best_tri = np.full(K, -1, dtype=np.int64)
    best_point = np.zeros((K, 3))
    best_bary = np.zeros((K, 3))

    # Cap on how far the per-row candidate count `k` may escalate: unbounded
    # escalation (up to n_active) is what turns a query point equidistant
    # from many triangles into an O(K x n_active) allocation. Rows that
    # cannot be resolved safely by k == k_cap fall through to the exact
    # triangle-chunked sweep below instead of growing `k` further.
    k_cap = min(n_active, _K_CAP)
    row_block = max(1, _CANDIDATE_ELEMENT_BUDGET // max(k_cap, 1))

    for row0 in range(0, K, row_block):
        row1 = min(row0 + row_block, K)
        block_idx = np.arange(row0, row1)
        remaining = block_idx
        P_remaining = P[row0:row1]
        k = min(max(k_candidates, 1), k_cap)
        while remaining.size > 0:
            dists_c, idxs = tree.query(P_remaining, k=k)
            if k == 1:
                dists_c = dists_c[:, None]
                idxs = idxs[:, None]

            Ac, Bc, Cc = A[idxs], B[idxs], C[idxs]
            Pexp = np.broadcast_to(P_remaining[:, None, :], Ac.shape)
            pts, barys, dists = _closest_on_triangles(Pexp, Ac, Bc, Cc)

            tri_ids = active[idxs]
            rows, chosen_local = _pick_best_candidate(dists, tri_ids)
            chosen_dist = dists[rows, chosen_local]
            chosen_tri = tri_ids[rows, chosen_local]
            chosen_pt = pts[rows, chosen_local]
            chosen_bary = barys[rows, chosen_local]

            _merge_best(best_dist, best_tri, best_point, best_bary, remaining, chosen_dist, chosen_tri, chosen_pt, chosen_bary)

            farthest_c = dists_c[:, -1]
            threshold = best_dist[remaining] + max_r
            safe = (k >= k_cap) | (farthest_c >= threshold)
            unsafe = ~safe
            remaining = remaining[unsafe]
            P_remaining = P_remaining[unsafe]
            if remaining.size == 0 or k >= k_cap:
                break
            k = min(k * 2, k_cap)

        # `remaining` now holds rows still unsafe at k == k_cap (empty unless
        # k_cap < n_active): resolve them exactly, sweeping every active
        # triangle in fixed-size chunks rather than growing `k` past the cap.
        if remaining.size > 0 and k_cap < n_active:
            tri_chunk = max(1, _CANDIDATE_ELEMENT_BUDGET // max(remaining.size, 1))
            sweep_tri, sweep_bary, sweep_point = _closest_points_exact_sweep(P[remaining], A, B, C, active, tri_chunk)
            _merge_best(best_dist, best_tri, best_point, best_bary, remaining, np.linalg.norm(P[remaining] - sweep_point, axis=1), sweep_tri, sweep_point, sweep_bary)

    VN = vertex_normals(V, F)
    n0 = VN[F[best_tri, 0]]
    n1 = VN[F[best_tri, 1]]
    n2 = VN[F[best_tri, 2]]
    interp_n = best_bary[:, 0:1] * n0 + best_bary[:, 1:2] * n1 + best_bary[:, 2:3] * n2
    inorm = np.linalg.norm(interp_n, axis=1, keepdims=True)
    inorm = np.where(inorm < _EPS, 1.0, inorm)
    interp_n = interp_n / inorm
    signed_dist = np.einsum("ij,ij->i", P - best_point, interp_n)

    return best_tri, best_bary, best_point, signed_dist


# --------------------------------------------------------------------------
# Rays
# --------------------------------------------------------------------------


def ray_hits(O: np.ndarray, D: np.ndarray, V: np.ndarray, F: np.ndarray, t_max: float, tri_chunk: int = 2000, row_chunk: int = 1000):
    """First hit (smallest `t > 0`, `t <= t_max`) of each ray `O + t*D`
    against the triangle soup, either facing (backfaces are not culled).
    `O`, `D`: (K,3). Returns `(hit (K,) bool, t (K,) float64, tri (K,) int64,
    bary (K,3) float64)`; `t`/`bary` are NaN and `tri` is -1 where `hit` is
    False."""
    O = np.atleast_2d(np.asarray(O, dtype=np.float64))
    D = np.atleast_2d(np.asarray(D, dtype=np.float64))
    V = np.asarray(V, dtype=np.float64)
    F = np.asarray(F, dtype=np.int64)
    K = O.shape[0]
    M = F.shape[0]
    eps = 1e-12

    best_t = np.full(K, np.inf)
    best_tri = np.full(K, -1, dtype=np.int64)
    best_bary = np.full((K, 3), np.nan)

    for r0 in range(0, K, row_chunk):
        r1 = min(r0 + row_chunk, K)
        Oc = O[r0:r1]
        Dc = D[r0:r1]
        for t0 in range(0, M, tri_chunk):
            t1 = min(t0 + tri_chunk, M)
            Fa = F[t0:t1]
            A = V[Fa[:, 0]]
            Bv = V[Fa[:, 1]]
            Cv = V[Fa[:, 2]]
            edge1 = (Bv - A)[None, :, :]
            edge2 = (Cv - A)[None, :, :]
            Ae = A[None, :, :]
            Oe = Oc[:, None, :]
            De = Dc[:, None, :]

            pvec = np.cross(De, np.broadcast_to(edge2, (Oe.shape[0],) + edge2.shape[1:]))
            det = np.sum(edge1 * pvec, axis=-1)
            det_safe = np.where(np.abs(det) < eps, 1.0, det)
            tvec = Oe - Ae
            u = np.sum(tvec * pvec, axis=-1) / det_safe
            qvec = np.cross(tvec, np.broadcast_to(edge1, tvec.shape))
            v = np.sum(De * qvec, axis=-1) / det_safe
            t = np.sum(np.broadcast_to(edge2, tvec.shape) * qvec, axis=-1) / det_safe

            valid = (
                (np.abs(det) >= eps)
                & (u >= -1e-9)
                & (u <= 1 + 1e-9)
                & (v >= -1e-9)
                & (v <= 1 + 1e-9)
                & (u + v <= 1 + 1e-9)
                & (t > 1e-9)
                & (t <= t_max)
            )
            t_masked = np.where(valid, t, np.inf)
            chunk_best_t = t_masked.min(axis=1)
            chunk_best_local = np.argmin(t_masked, axis=1)

            rows = np.arange(r0, r1)
            improve = chunk_best_t < best_t[rows]
            better_rows = rows[improve]
            local = chunk_best_local[improve]
            best_t[better_rows] = chunk_best_t[improve]
            best_tri[better_rows] = t0 + local
            sel_u = u[improve, local]
            sel_v = v[improve, local]
            best_bary[better_rows] = np.stack([1 - sel_u - sel_v, sel_u, sel_v], axis=1)

    hit = best_tri >= 0
    t_out = np.where(hit, best_t, np.nan)
    return hit, t_out, best_tri, best_bary


# --------------------------------------------------------------------------
# Plane sections and triangle-triangle intersection
# --------------------------------------------------------------------------


def _plane_crossings(P0, P1, P2, d0, d1, d2):
    """The two 3D points where a triangle's edges cross a plane, given the
    (nonzero) signed distances of its vertices to that plane. Exactly one
    vertex has a sign differing from the other two (guaranteed by the caller:
    the triangle straddles the plane and no vertex lies exactly on it)."""
    s0 = d0 > 0
    s1 = d1 > 0
    s2 = d2 > 0
    lone0 = (s0 != s1) & (s0 != s2)
    lone1 = (s1 != s0) & (s1 != s2)

    lone_pt = np.where(lone0[:, None], P0, np.where(lone1[:, None], P1, P2))
    lone_d = np.where(lone0, d0, np.where(lone1, d1, d2))
    other1_pt = np.where(lone0[:, None], P1, np.where(lone1[:, None], P0, P0))
    other1_d = np.where(lone0, d1, np.where(lone1, d0, d0))
    other2_pt = np.where(lone0[:, None], P2, np.where(lone1[:, None], P2, P1))
    other2_d = np.where(lone0, d2, np.where(lone1, d2, d1))

    t1 = lone_d / (lone_d - other1_d)
    t2 = lone_d / (lone_d - other2_d)
    seg0 = lone_pt + t1[:, None] * (other1_pt - lone_pt)
    seg1 = lone_pt + t2[:, None] * (other2_pt - lone_pt)
    return seg0, seg1


def plane_section_extent(V: np.ndarray, F: np.ndarray, tri_mask, point: np.ndarray, normal: np.ndarray, axis: np.ndarray):
    """Extent, along `axis`, of the intersection of the plane through `point`
    with normal `normal` and the masked triangles. `None` if the plane meets
    none of them; else `(lo, hi)` (metres, projected onto `axis`)."""
    V = np.asarray(V, dtype=np.float64)
    F = np.asarray(F, dtype=np.int64)
    point = np.asarray(point, dtype=np.float64)
    normal = np.asarray(normal, dtype=np.float64)
    normal = normal / np.linalg.norm(normal)
    axis = np.asarray(axis, dtype=np.float64)
    axis = axis / np.linalg.norm(axis)

    mask_arr = np.asarray(tri_mask)
    sel = np.nonzero(mask_arr)[0] if mask_arr.dtype == bool else np.asarray(mask_arr, dtype=np.int64)
    if sel.size == 0:
        return None

    Fs = F[sel]
    P0, P1, P2 = V[Fs[:, 0]], V[Fs[:, 1]], V[Fs[:, 2]]
    d0 = (P0 - point) @ normal
    d1 = (P1 - point) @ normal
    d2 = (P2 - point) @ normal

    # The section point set of a triangle is: every vertex that lies exactly
    # on the plane, plus every edge-interior point where the edge's two
    # endpoints have strictly opposite sign. A triangle that merely touches
    # the plane along a whole edge (both endpoints with |d| <= _EPS) is
    # covered by the on-plane-vertex case on both its incident triangles, so
    # that edge is never silently dropped the way a strict pos&neg straddle
    # test would drop it (§2.13: the width is well-defined for any mesh,
    # including a section whose vertices land exactly on the plane -- as
    # marching-cubes output systematically does on a plane parallel to a grid
    # axis).
    on0 = np.abs(d0) <= _EPS
    on1 = np.abs(d1) <= _EPS
    on2 = np.abs(d2) <= _EPS

    pts_list = []
    if np.any(on0):
        pts_list.append(P0[on0])
    if np.any(on1):
        pts_list.append(P1[on1])
    if np.any(on2):
        pts_list.append(P2[on2])

    def _edge_crossings(Pa, Pb, da, db):
        cross = ((da > _EPS) & (db < -_EPS)) | ((da < -_EPS) & (db > _EPS))
        if not np.any(cross):
            return None
        da_c, db_c = da[cross], db[cross]
        t = da_c / (da_c - db_c)
        return Pa[cross] + t[:, None] * (Pb[cross] - Pa[cross])

    for Pa, Pb, da, db in ((P0, P1, d0, d1), (P1, P2, d1, d2), (P2, P0, d2, d0)):
        seg = _edge_crossings(Pa, Pb, da, db)
        if seg is not None:
            pts_list.append(seg)

    if not pts_list:
        return None
    pts = np.concatenate(pts_list, axis=0)
    proj = pts @ axis
    return float(proj.min()), float(proj.max())


def plane_section_samples(V: np.ndarray, F: np.ndarray, tri_mask, point: np.ndarray, normal: np.ndarray):
    """The skin points where the plane cuts the masked triangles, as
    `(tri_ids (K,), bary (K,3))` -- barycentric coordinates on the cut
    triangles, so the same points can be re-evaluated on a morphed copy of
    the mesh (§2.13: a loop is the set of skin points its plane cuts at
    channel zero, and it moves with the skin). `None` if the plane meets no
    masked triangle. Vertices exactly on the plane and edge crossings are
    sampled exactly as `plane_section_extent` samples them."""
    V = np.asarray(V, dtype=np.float64)
    F = np.asarray(F, dtype=np.int64)
    point = np.asarray(point, dtype=np.float64)
    normal = np.asarray(normal, dtype=np.float64)
    normal = normal / np.linalg.norm(normal)

    mask_arr = np.asarray(tri_mask)
    sel = np.nonzero(mask_arr)[0] if mask_arr.dtype == bool else np.asarray(mask_arr, dtype=np.int64)
    if sel.size == 0:
        return None
    Fs = F[sel]
    d = np.stack([(V[Fs[:, k]] - point) @ normal for k in range(3)], axis=1)  # (T,3)

    tri_list = []
    bary_list = []
    for k in range(3):
        on = np.abs(d[:, k]) <= _EPS
        if np.any(on):
            b = np.zeros((int(on.sum()), 3), dtype=np.float64)
            b[:, k] = 1.0
            tri_list.append(sel[on])
            bary_list.append(b)
    for a, b_ in ((0, 1), (1, 2), (2, 0)):
        da, db = d[:, a], d[:, b_]
        cross = ((da > _EPS) & (db < -_EPS)) | ((da < -_EPS) & (db > _EPS))
        if not np.any(cross):
            continue
        t = da[cross] / (da[cross] - db[cross])
        b = np.zeros((int(cross.sum()), 3), dtype=np.float64)
        b[:, a] = 1.0 - t
        b[:, b_] = t
        tri_list.append(sel[cross])
        bary_list.append(b)
    if not tri_list:
        return None
    return np.concatenate(tri_list), np.concatenate(bary_list, axis=0)


def section_samples_extent(V: np.ndarray, F: np.ndarray, samples, axis: np.ndarray):
    """Extent along `axis` of `plane_section_samples` points evaluated on `V`
    (a morphed copy of the mesh the samples were taken from)."""
    tri_ids, bary = samples
    V = np.asarray(V, dtype=np.float64)
    F = np.asarray(F, dtype=np.int64)
    axis = np.asarray(axis, dtype=np.float64)
    axis = axis / np.linalg.norm(axis)
    corners = V[F[tri_ids]]  # (K,3,3)
    pts = np.einsum("kj,kjd->kd", bary, corners)
    proj = pts @ axis
    return float(proj.min()), float(proj.max())


def _tri_tri_segments(A0, A1, A2, B0, B1, B2):
    """Vectorised exact triangle-triangle intersection over a batch of pairs.
    Returns `(valid (P,) bool, p_lo (P,3), p_hi (P,3), length (P,))`; a pair
    that merely touches -- coplanar, or sharing an edge/vertex with no actual
    crossing -- is reported invalid, matching the contract's "coplanar
    touching is not an intersection". A pair where a vertex of one triangle
    happens to sit exactly on the other's plane, but the triangles genuinely
    cross, IS reported valid: only the touching cases are exempt."""
    # Normalise both plane normals before any thresholding: raw cross products
    # scale with 2*triangle-area, so an absolute epsilon applied to them (or
    # to distances/angles built from them) would be scale-dependent -- below
    # roughly a 5 mm triangle every pair would misclassify as "parallel" even
    # though the contract's own minimum triangle (§1.5: edges >= 1.0 mm, area
    # >= 0.1 mm^2) must still be tested exactly. With unit normals, dA*/dB*
    # below are true signed distances in metres and `D = cross(n1, n2)` has
    # magnitude sin(theta), so both thresholds become scale-invariant.
    raw_n1 = np.cross(A1 - A0, A2 - A0)
    raw_n2 = np.cross(B1 - B0, B2 - B0)
    norm_n1 = np.linalg.norm(raw_n1, axis=1, keepdims=True)
    norm_n2 = np.linalg.norm(raw_n2, axis=1, keepdims=True)
    # Zero-area triangles (norm ~ 0) can't be normalised; leave them as a
    # zero vector so every downstream test on them comes out invalid rather
    # than dividing by zero.
    n1 = raw_n1 / np.where(norm_n1 < _EPS, 1.0, norm_n1)
    n2 = raw_n2 / np.where(norm_n2 < _EPS, 1.0, norm_n2)
    d1 = -np.einsum("ij,ij->i", n1, A0)
    d2 = -np.einsum("ij,ij->i", n2, B0)

    dA0 = np.einsum("ij,ij->i", n2, A0) + d2
    dA1 = np.einsum("ij,ij->i", n2, A1) + d2
    dA2 = np.einsum("ij,ij->i", n2, A2) + d2
    dB0 = np.einsum("ij,ij->i", n1, B0) + d1
    dB1 = np.einsum("ij,ij->i", n1, B1) + d1
    dB2 = np.einsum("ij,ij->i", n1, B2) + d1

    def straddle(x0, x1, x2):
        # A pair that merely touches -- shared edge (two vertices at d=0,
        # so only one signed distance can be non-zero) or shared vertex
        # plus non-crossing (same reasoning once the coplanar/parallel
        # case above is excluded) -- already fails pos & neg on its own:
        # with at most one strictly-positive and one strictly-negative
        # vertex distance required, two zero vertices leave only one
        # non-zero sign, which can't satisfy both. No separate "no_zero"
        # exclusion is needed, and one would incorrectly reject a genuine
        # crossing whenever a single vertex happens to sit on the other
        # triangle's plane (contract SS8.9 exempts only a shared edge or
        # vertex, not a true interior crossing).
        pos = (x0 > _EPS) | (x1 > _EPS) | (x2 > _EPS)
        neg = (x0 < -_EPS) | (x1 < -_EPS) | (x2 < -_EPS)
        return pos & neg

    str_a = straddle(dA0, dA1, dA2)
    str_b = straddle(dB0, dB1, dB2)

    D = np.cross(n1, n2)
    not_parallel = np.linalg.norm(D, axis=1) > _EPS

    valid_mask = str_a & str_b & not_parallel

    P = A0.shape[0]
    p_lo = np.zeros((P, 3))
    p_hi = np.zeros((P, 3))
    length = np.zeros(P)
    valid = np.zeros(P, dtype=bool)

    idx = np.nonzero(valid_mask)[0]
    if idx.size:
        seg_a0, seg_a1 = _plane_crossings(A0[idx], A1[idx], A2[idx], dA0[idx], dA1[idx], dA2[idx])
        seg_b0, seg_b1 = _plane_crossings(B0[idx], B1[idx], B2[idx], dB0[idx], dB1[idx], dB2[idx])
        Di = D[idx]

        t_a0 = np.einsum("ij,ij->i", seg_a0, Di)
        t_a1 = np.einsum("ij,ij->i", seg_a1, Di)
        t_b0 = np.einsum("ij,ij->i", seg_b0, Di)
        t_b1 = np.einsum("ij,ij->i", seg_b1, Di)

        swap_a = t_a0 > t_a1
        lo_a_t = np.where(swap_a, t_a1, t_a0)
        hi_a_t = np.where(swap_a, t_a0, t_a1)
        lo_a_p = np.where(swap_a[:, None], seg_a1, seg_a0)
        hi_a_p = np.where(swap_a[:, None], seg_a0, seg_a1)

        swap_b = t_b0 > t_b1
        lo_b_t = np.where(swap_b, t_b1, t_b0)
        hi_b_t = np.where(swap_b, t_b0, t_b1)
        lo_b_p = np.where(swap_b[:, None], seg_b1, seg_b0)
        hi_b_p = np.where(swap_b[:, None], seg_b0, seg_b1)

        lo_from_a = lo_a_t >= lo_b_t
        lo_t = np.where(lo_from_a, lo_a_t, lo_b_t)
        lo_p = np.where(lo_from_a[:, None], lo_a_p, lo_b_p)
        hi_from_a = hi_a_t <= hi_b_t
        hi_t = np.where(hi_from_a, hi_a_t, hi_b_t)
        hi_p = np.where(hi_from_a[:, None], hi_a_p, hi_b_p)

        overlap_ok = lo_t <= hi_t + _EPS
        seg_len = np.linalg.norm(hi_p - lo_p, axis=1)

        sel = idx[overlap_ok]
        p_lo[sel] = lo_p[overlap_ok]
        p_hi[sel] = hi_p[overlap_ok]
        length[sel] = seg_len[overlap_ok]
        valid[sel] = True

    return valid, p_lo, p_hi, length


def self_intersections(V: np.ndarray, F: np.ndarray):
    """Every intersecting triangle pair within one mesh (broadphase by
    bounding-sphere overlap via a cKDTree on centroids, exact test on the
    candidates). Returns `(pairs (P,2) int64 with i<j, midpoints (P,3),
    lengths (P,))`, sorted by `(i, j)` ascending; a pair that only touches
    (shared vertex/edge, or a zero-length crossing) is excluded."""
    V = np.asarray(V, dtype=np.float64)
    F = np.asarray(F, dtype=np.int64)
    M = F.shape[0]
    if M == 0:
        return np.zeros((0, 2), dtype=np.int64), np.zeros((0, 3)), np.zeros((0,))

    A, B, C = V[F[:, 0]], V[F[:, 1]], V[F[:, 2]]
    centroids = (A + B + C) / 3.0
    radii = np.maximum.reduce(
        [
            np.linalg.norm(A - centroids, axis=1),
            np.linalg.norm(B - centroids, axis=1),
            np.linalg.norm(C - centroids, axis=1),
        ]
    )
    max_r = float(radii.max())
    tree = cKDTree(centroids)
    pairs = tree.query_pairs(r=2.0 * max_r, output_type="ndarray")
    if pairs.shape[0] == 0:
        return np.zeros((0, 2), dtype=np.int64), np.zeros((0, 3)), np.zeros((0,))

    I, J = pairs[:, 0], pairs[:, 1]
    valid, p_lo, p_hi, length = _tri_tri_segments(A[I], B[I], C[I], A[J], B[J], C[J])
    keep = valid & (length > 1e-9)
    I, J = I[keep], J[keep]
    p_lo, p_hi, length = p_lo[keep], p_hi[keep], length[keep]

    order = np.lexsort((J, I))
    I, J, p_lo, p_hi, length = I[order], J[order], p_lo[order], p_hi[order], length[order]
    return np.stack([I, J], axis=1), (p_lo + p_hi) / 2.0, length


def intersections_between(VA: np.ndarray, FA: np.ndarray, VB: np.ndarray, FB: np.ndarray):
    """Every intersecting triangle pair between two meshes. Returns
    `(pairs (P,2) int64, midpoints (P,3), lengths (P,))` with `pairs[:,0]`
    indexing `FA` and `pairs[:,1]` indexing `FB`, sorted by `(i, j)`."""
    VA = np.asarray(VA, dtype=np.float64)
    FA = np.asarray(FA, dtype=np.int64)
    VB = np.asarray(VB, dtype=np.float64)
    FB = np.asarray(FB, dtype=np.int64)
    if FA.shape[0] == 0 or FB.shape[0] == 0:
        return np.zeros((0, 2), dtype=np.int64), np.zeros((0, 3)), np.zeros((0,))

    Aa, Ba, Ca = VA[FA[:, 0]], VA[FA[:, 1]], VA[FA[:, 2]]
    Ab, Bb, Cb = VB[FB[:, 0]], VB[FB[:, 1]], VB[FB[:, 2]]
    cent_a = (Aa + Ba + Ca) / 3.0
    cent_b = (Ab + Bb + Cb) / 3.0
    r_a = np.maximum.reduce([np.linalg.norm(Aa - cent_a, axis=1), np.linalg.norm(Ba - cent_a, axis=1), np.linalg.norm(Ca - cent_a, axis=1)])
    r_b = np.maximum.reduce([np.linalg.norm(Ab - cent_b, axis=1), np.linalg.norm(Bb - cent_b, axis=1), np.linalg.norm(Cb - cent_b, axis=1)])
    r = float(r_a.max()) + float(r_b.max())

    tree_a = cKDTree(cent_a)
    tree_b = cKDTree(cent_b)
    hits = tree_a.query_ball_tree(tree_b, r=r)

    i_list: list[int] = []
    j_list: list[int] = []
    for i, js in enumerate(hits):
        for j in js:
            i_list.append(i)
            j_list.append(j)
    if not i_list:
        return np.zeros((0, 2), dtype=np.int64), np.zeros((0, 3)), np.zeros((0,))

    I = np.array(i_list, dtype=np.int64)
    J = np.array(j_list, dtype=np.int64)
    valid, p_lo, p_hi, length = _tri_tri_segments(Aa[I], Ba[I], Ca[I], Ab[J], Bb[J], Cb[J])
    keep = valid & (length > 1e-9)
    I, J = I[keep], J[keep]
    p_lo, p_hi, length = p_lo[keep], p_hi[keep], length[keep]

    order = np.lexsort((J, I))
    I, J, p_lo, p_hi, length = I[order], J[order], p_lo[order], p_hi[order], length[order]
    return np.stack([I, J], axis=1), (p_lo + p_hi) / 2.0, length


# --------------------------------------------------------------------------
# Symmetry and triangle frames
# --------------------------------------------------------------------------


def mirror_distance(V: np.ndarray) -> np.ndarray:
    """Distance from each vertex to the nearest vertex of the x-mirrored
    mesh, shape (N,) float64 (§ T-BDY-04)."""
    V = np.asarray(V, dtype=np.float64)
    mirrored = V.copy()
    mirrored[:, 0] *= -1.0
    tree = cKDTree(V)
    d, _ = tree.query(mirrored, k=1)
    return d


def triangle_frames(V: np.ndarray, F: np.ndarray) -> np.ndarray:
    """Per-triangle local frame `R_t = [e1, e2, n]` (§4.4.1): `e1` the unit
    `v1-v0` direction, `n` the unit face normal, `e2 = n x e1`. Shape
    (M,3,3); columns (last axis) are `e1`, `e2`, `n`."""
    V = np.asarray(V, dtype=np.float64)
    F = np.asarray(F, dtype=np.int64)
    v0, v1, v2 = V[F[:, 0]], V[F[:, 1]], V[F[:, 2]]
    e1 = v1 - v0
    e1 = e1 / np.linalg.norm(e1, axis=1, keepdims=True)
    n = np.cross(v1 - v0, v2 - v0)
    n = n / np.linalg.norm(n, axis=1, keepdims=True)
    e2 = np.cross(n, e1)
    return np.stack([e1, e2, n], axis=-1)
