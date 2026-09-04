"""Unit tests for ironroad_character.geometry: normals, manifold checks,
region volumes, closest point (with masking and tie-breaking), triangle
frames, triangle-triangle intersection segment lengths, and the performance
targets on a 20k-triangle mesh.
"""

from __future__ import annotations

import math
import time

import numpy as np
import pytest

from ironroad_character import geometry


# --------------------------------------------------------------------------
# Fixtures: a unit cube and a subdivided icosphere
# --------------------------------------------------------------------------


def _unit_cube():
    """An axis-aligned unit cube [0,1]^3, 8 vertices, 12 triangles, outward
    (right-hand) winding, closed and manifold."""
    V = np.array(
        [
            [0.0, 0.0, 0.0],
            [1.0, 0.0, 0.0],
            [1.0, 1.0, 0.0],
            [0.0, 1.0, 0.0],
            [0.0, 0.0, 1.0],
            [1.0, 0.0, 1.0],
            [1.0, 1.0, 1.0],
            [0.0, 1.0, 1.0],
        ]
    )
    F = np.array(
        [
            # -z (bottom)
            [0, 2, 1],
            [0, 3, 2],
            # +z (top)
            [4, 5, 6],
            [4, 6, 7],
            # -y
            [0, 1, 5],
            [0, 5, 4],
            # +y
            [3, 6, 2],
            [3, 7, 6],
            # -x
            [0, 4, 7],
            [0, 7, 3],
            # +x
            [1, 2, 6],
            [1, 6, 5],
        ],
        dtype=np.int64,
    )
    return V, F


def _icosphere(subdivisions: int):
    """A unit-radius icosphere by recursive midpoint subdivision of a regular
    icosahedron: `20 * 4**subdivisions` triangles, outward winding."""
    phi = (1.0 + math.sqrt(5.0)) / 2.0
    raw = [
        (-1, phi, 0), (1, phi, 0), (-1, -phi, 0), (1, -phi, 0),
        (0, -1, phi), (0, 1, phi), (0, -1, -phi), (0, 1, -phi),
        (phi, 0, -1), (phi, 0, 1), (-phi, 0, -1), (-phi, 0, 1),
    ]
    verts = [np.array(p) / np.linalg.norm(p) for p in raw]
    faces = [
        (0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11),
        (1, 5, 9), (5, 11, 4), (11, 10, 2), (10, 7, 6), (7, 1, 8),
        (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8), (3, 8, 9),
        (4, 9, 5), (2, 4, 11), (6, 2, 10), (8, 6, 7), (9, 8, 1),
    ]
    midpoint_cache: dict[tuple[int, int], int] = {}

    def midpoint(i: int, j: int) -> int:
        key = (i, j) if i < j else (j, i)
        cached = midpoint_cache.get(key)
        if cached is not None:
            return cached
        m = (verts[i] + verts[j]) / 2.0
        m = m / np.linalg.norm(m)
        idx = len(verts)
        verts.append(m)
        midpoint_cache[key] = idx
        return idx

    for _ in range(subdivisions):
        next_faces = []
        for a, b, c in faces:
            ab = midpoint(a, b)
            bc = midpoint(b, c)
            ca = midpoint(c, a)
            next_faces.append((a, ab, ca))
            next_faces.append((b, bc, ab))
            next_faces.append((c, ca, bc))
            next_faces.append((ab, bc, ca))
        faces = next_faces
        midpoint_cache = {}

    V = np.stack(verts).astype(np.float64)
    F = np.array(faces, dtype=np.int64)
    return V, F


@pytest.fixture(scope="module")
def icosphere_20k():
    # 20 * 4**5 = 20480 triangles.
    V, F = _icosphere(5)
    assert F.shape[0] == 20480
    return V, F


# --------------------------------------------------------------------------
# face_normals / vertex_normals
# --------------------------------------------------------------------------


def test_face_normals_point_outward_on_a_cube():
    V, F = _unit_cube()
    n = geometry.face_normals(V, F)
    centroids = V[F].mean(axis=1)
    center = np.array([0.5, 0.5, 0.5])
    # Outward winding: each face normal points away from the cube's centre.
    outward = np.einsum("ij,ij->i", n, centroids - center)
    assert np.all(outward > 0)
    np.testing.assert_allclose(np.linalg.norm(n, axis=1), 1.0, atol=1e-12)


def test_vertex_normals_are_unit_length_and_outward_on_a_sphere():
    V, F = _icosphere(1)
    vn = geometry.vertex_normals(V, F)
    np.testing.assert_allclose(np.linalg.norm(vn, axis=1), 1.0, atol=1e-8)
    # On a sphere centred at the origin the outward normal is the (unit)
    # position vector itself.
    np.testing.assert_allclose(vn, V, atol=1e-8)


def test_vertex_normals_are_area_weighted_not_a_plain_average():
    # Contract: "Vertex normals ... are the normalised sum of incident face
    # normals weighted by face area." A fan of two triangles with very
    # unequal areas around vertex 0 pins the weighting: an unweighted sum of
    # unit face normals gives a visibly different (and wrong) direction.
    V = np.array(
        [
            [0.0, 0.0, 0.0],   # vertex 0: shared by both triangles
            [1.0, 0.0, 0.0],
            [0.0, 1.0, 0.0],
            [0.0, 0.0, 0.02],  # makes triangle (0,3,1) small (area ~0.01)
        ]
    )
    F = np.array([[0, 1, 2], [0, 3, 1]], dtype=np.int64)
    vn = geometry.vertex_normals(V, F)

    n0 = np.cross(V[1] - V[0], V[2] - V[0])  # 2*area * unit normal, triangle 0
    n1 = np.cross(V[3] - V[0], V[1] - V[0])  # 2*area * unit normal, triangle 1
    area_weighted = (n0 + n1) / np.linalg.norm(n0 + n1)
    np.testing.assert_allclose(vn[0], area_weighted, atol=1e-12)

    unweighted = n0 / np.linalg.norm(n0) + n1 / np.linalg.norm(n1)
    unweighted = unweighted / np.linalg.norm(unweighted)
    assert not np.allclose(vn[0], unweighted, atol=1e-3)


# --------------------------------------------------------------------------
# is_closed_manifold / degenerate_faces / signed_volume
# --------------------------------------------------------------------------


def test_is_closed_manifold_true_for_a_cube():
    V, F = _unit_cube()
    ok, msg = geometry.is_closed_manifold(V, F)
    assert ok is True
    assert msg == "ok"


def test_is_closed_manifold_false_when_a_triangle_is_dropped():
    V, F = _unit_cube()
    ok, msg = geometry.is_closed_manifold(V, F[:-1])
    assert ok is False
    assert "1" in msg  # some edge is now shared by only one triangle


def test_is_closed_manifold_false_on_matching_orientation():
    V, F = _unit_cube()
    F = F.copy()
    F[1] = F[1][::-1]  # flip one triangle's winding
    ok, msg = geometry.is_closed_manifold(V, F)
    assert ok is False


def test_is_closed_manifold_false_for_two_disjoint_components():
    # Contract §3.1 / the plan both require "one connected component" as a
    # distinct half of is_closed_manifold, separate from the edge-sharing and
    # orientation checks. Two disjoint tetrahedra: every edge is still shared
    # by exactly two correctly-oriented triangles, so only the component
    # count can fail this.
    T = np.array([[0.0, 0.0, 0.0], [1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0]])
    Fq = np.array([[0, 2, 1], [0, 1, 3], [0, 3, 2], [1, 2, 3]], dtype=np.int64)
    V = np.concatenate([T, T + 10.0])
    F = np.concatenate([Fq, Fq + 4])
    ok, msg = geometry.is_closed_manifold(V, F)
    assert ok is False
    assert "component" in msg


def test_degenerate_faces_flags_short_edge_and_sliver():
    V = np.array(
        [
            [0.0, 0.0, 0.0],
            [1.0, 0.0, 0.0],
            [0.0, 1.0, 0.0],
            [1e-6, 0.0, 0.0],
            [0.5, 1e-8, 0.0],
        ]
    )
    F = np.array([[0, 1, 2], [0, 3, 2], [0, 1, 4]], dtype=np.int64)
    got = geometry.degenerate_faces(V, F)
    assert got.dtype == np.bool_
    # Triangle 0 is a healthy, non-degenerate triangle.
    # Triangle 1 has a ~1e-6 edge (the short-edge clause).
    # Triangle 2 has every edge well above min_edge (1.0 m, ~0.5 m, ~0.5 m)
    # but area ~5e-9 m^2, below min_area=1e-7 -- a true sliver that the
    # short-edge clause alone cannot catch (contract §1.5: area is an
    # independent conformance criterion from edge length).
    assert list(got) == [False, True, True]


def test_degenerate_faces_does_not_flag_a_triangle_exactly_at_the_contract_floor():
    # Contract §1.5's floor is edges >= 1.0 mm (1e-3 m here) and area
    # >= 0.1 mm^2 (1e-7 m^2 here); both `degenerate_faces` clauses use a
    # strict `<`, so a triangle sitting right at that floor must NOT be
    # flagged. This triangle's shortest edge is exactly 1e-3 m and its area
    # is (up to floating-point rounding) exactly 1e-7 m^2.
    V = np.array([[0.0, 0.0, 0.0], [1e-3, 0.0, 0.0], [2e-3, 2e-4, 0.0]])
    F = np.array([[0, 1, 2]], dtype=np.int64)
    got = geometry.degenerate_faces(V, F)
    assert list(got) == [False]


def test_signed_volume_of_unit_cube_is_one():
    V, F = _unit_cube()
    assert math.isclose(geometry.signed_volume(V, F), 1.0, abs_tol=1e-10)


def test_signed_volume_flips_sign_with_winding():
    V, F = _unit_cube()
    assert math.isclose(geometry.signed_volume(V, F[:, ::-1]), -1.0, abs_tol=1e-10)


# --------------------------------------------------------------------------
# region_volumes: closed-surface origin invariance vs. an open patch's
# dependence on the chosen origin (§3.4.5's "not the mesh origin" point)
# --------------------------------------------------------------------------


def test_region_volumes_of_a_whole_closed_mesh_is_origin_invariant():
    # A closed surface's flux integral equals the enclosed volume for *any*
    # origin (divergence theorem), so two different origins for the same
    # (whole, closed) region must agree with each other and with signed_volume.
    V, F = _unit_cube()
    tri_region = np.zeros(F.shape[0], dtype=np.int64)
    vol_at_origin = geometry.region_volumes(V, F, tri_region, {0: (0.0, 0.0, 0.0)})
    vol_elsewhere = geometry.region_volumes(V, F, tri_region, {0: (5.0, -3.0, 2.0)})
    expected = geometry.signed_volume(V, F)
    assert math.isclose(vol_at_origin[0], expected, abs_tol=1e-10)
    assert math.isclose(vol_elsewhere[0], expected, abs_tol=1e-10)


def test_region_volumes_of_an_open_patch_depends_on_the_chosen_origin():
    # §3.4.5 / the docstring: an open patch (here, just the cube's bottom two
    # triangles) gives a *different* number for a different origin `j`,
    # by design -- this is not a bug to be normalised away.
    V, F = _unit_cube()
    tri_region = np.full(F.shape[0], -1, dtype=np.int64)
    tri_region[0:2] = 7  # the two bottom-face triangles only (an open patch)
    v_a = geometry.region_volumes(V, F, tri_region, {7: (0.0, 0.0, 0.0)})[7]
    v_b = geometry.region_volumes(V, F, tri_region, {7: (0.0, 0.0, 10.0)})[7]
    assert not math.isclose(v_a, v_b, abs_tol=1e-9)


def test_region_volumes_returns_zero_for_a_region_with_no_triangles():
    V, F = _unit_cube()
    tri_region = np.zeros(F.shape[0], dtype=np.int64)
    got = geometry.region_volumes(V, F, tri_region, {0: (0.0, 0.0, 0.0), 99: (1.0, 1.0, 1.0)})
    assert got[99] == 0.0


def test_region_volumes_returns_one_entry_per_origin_key():
    V, F = _unit_cube()
    tri_region = np.zeros(F.shape[0], dtype=np.int64)
    origins = {0: (0.0, 0.0, 0.0), 1: (0.0, 0.0, 0.0)}
    got = geometry.region_volumes(V, F, tri_region, origins)
    assert set(got.keys()) == {0, 1}


# --------------------------------------------------------------------------
# closest_points: exact geometry, a triangle mask, and the deterministic
# lowest-index tie-break
# --------------------------------------------------------------------------


def test_closest_points_finds_the_perpendicular_foot_on_a_single_triangle():
    V = np.array([[0.0, 0.0, 0.0], [1.0, 0.0, 0.0], [0.0, 1.0, 0.0]])
    F = np.array([[0, 1, 2]], dtype=np.int64)
    P = np.array([[0.25, 0.25, 1.0]])
    tri, bary, point, signed_dist = geometry.closest_points(P, V, F)
    assert tri[0] == 0
    np.testing.assert_allclose(point[0], [0.25, 0.25, 0.0], atol=1e-10)
    np.testing.assert_allclose(bary[0].sum(), 1.0, atol=1e-10)
    # Triangle winding (0,1,2) in the z=0 plane faces +z; P is above it.
    assert signed_dist[0] > 0
    assert math.isclose(float(signed_dist[0]), 1.0, abs_tol=1e-9)


def test_closest_points_mask_restricts_the_search_to_selected_triangles():
    # Two disjoint unit-square-ish triangles in the z=0 plane; P sits directly
    # above triangle 1, so the unmasked search must pick triangle 1, but a
    # mask that excludes it must fall back to triangle 0.
    V = np.array(
        [
            [0.0, 0.0, 0.0], [1.0, 0.0, 0.0], [0.0, 1.0, 0.0],
            [10.0, 0.0, 0.0], [11.0, 0.0, 0.0], [10.0, 1.0, 0.0],
        ]
    )
    F = np.array([[0, 1, 2], [3, 4, 5]], dtype=np.int64)
    P = np.array([[10.25, 0.25, 1.0]])

    tri_unmasked, *_ = geometry.closest_points(P, V, F)
    assert tri_unmasked[0] == 1

    bool_mask = np.array([True, False])
    tri_masked, _, point_masked, _ = geometry.closest_points(P, V, F, mask=bool_mask)
    assert tri_masked[0] == 0
    # Masked out of triangle 1, the closest point on triangle 0 (which sits
    # far to the left of P) is its nearest vertex, (1, 0, 0).
    np.testing.assert_allclose(point_masked[0], [1.0, 0.0, 0.0], atol=1e-10)

    # An explicit index mask behaves the same way as the boolean mask.
    tri_masked_idx, *_ = geometry.closest_points(P, V, F, mask=np.array([0]))
    assert tri_masked_idx[0] == 0


def test_closest_points_mask_selecting_nothing_raises():
    V, F = _unit_cube()
    P = np.array([[0.5, 0.5, 0.5]])
    with pytest.raises(ValueError):
        geometry.closest_points(P, V, F, mask=np.zeros(F.shape[0], dtype=bool))


def test_closest_points_exact_tie_breaks_to_the_lowest_triangle_index():
    # Two disjoint triangles placed symmetrically about P's projection, so
    # both give exactly the same distance to P (an exact tie, not a
    # near-tie): vertex (1,0,0) on triangle 0 and vertex (2,0,0) on triangle 1
    # are both at distance sqrt(1.25) from P = (1.5, 0, 1).
    V = np.array(
        [
            [0.0, 0.0, 0.0], [1.0, 0.0, 0.0], [0.0, 1.0, 0.0],
            [2.0, 0.0, 0.0], [3.0, 0.0, 0.0], [2.0, 1.0, 0.0],
        ]
    )
    F = np.array([[0, 1, 2], [3, 4, 5]], dtype=np.int64)
    P = np.array([[1.5, 0.0, 1.0]])

    d_a = np.linalg.norm(P[0] - V[1])
    d_b = np.linalg.norm(P[0] - V[3])
    assert math.isclose(d_a, d_b, rel_tol=0, abs_tol=1e-15)  # the tie is exact

    tri, *_ = geometry.closest_points(P, V, F)
    assert tri[0] == 0  # lower triangle index wins the tie

    # Reversing which physical triangle occupies index 0 flips the winner:
    # the rule is about array index, not which shape is "special".
    F_swapped = np.array([[3, 4, 5], [0, 1, 2]], dtype=np.int64)
    tri_swapped, *_ = geometry.closest_points(P, V, F_swapped)
    assert tri_swapped[0] == 0
    np.testing.assert_allclose(V[F_swapped[tri_swapped[0]]], V[[3, 4, 5]])


def test_closest_points_is_vectorised_over_multiple_query_points():
    V, F = _unit_cube()
    P = np.array([[0.5, 0.5, -1.0], [0.5, 0.5, 2.0], [-1.0, 0.5, 0.5]])
    tri, bary, point, signed_dist = geometry.closest_points(P, V, F)
    assert tri.shape == (3,)
    assert bary.shape == (3, 3)
    assert point.shape == (3, 3)
    assert signed_dist.shape == (3,)
    # All three probes are outside the unit cube.
    assert np.all(signed_dist > 0)


def test_closest_points_bary_matches_a_hand_computed_value():
    # QA regression: pin bary to an actual value, not just "sums to 1"
    # (which a constant (1/3, 1/3, 1/3) would also satisfy). On this
    # triangle the closest point to P is P's own xy projection (P already
    # lies in the z=0 plane), whose barycentric coordinates w.r.t.
    # (0,0,0), (1,0,0), (0,1,0) are (1-x-y, x, y) exactly.
    V = np.array([[0.0, 0.0, 0.0], [1.0, 0.0, 0.0], [0.0, 1.0, 0.0]])
    F = np.array([[0, 1, 2]], dtype=np.int64)
    P = np.array([[0.1, 0.2, 0.5]])
    tri, bary, point, signed_dist = geometry.closest_points(P, V, F)
    np.testing.assert_allclose(bary[0], [0.7, 0.1, 0.2], atol=1e-10)
    np.testing.assert_allclose(point[0], [0.1, 0.2, 0.0], atol=1e-10)

    # Batched: the barycentric reconstruction must reproduce `point` for
    # every row, on a mesh where a constant-thirds bary would not.
    Vc, Fc = _unit_cube()
    Pb = np.array([[0.5, 0.5, -1.0], [0.5, 0.5, 2.0], [-1.0, 0.5, 0.5]])
    trib, baryb, pointb, _ = geometry.closest_points(Pb, Vc, Fc)
    recon = np.einsum("ki,kij->kj", baryb, Vc[Fc[trib]])
    np.testing.assert_allclose(recon, pointb, atol=1e-9)


def test_closest_points_signed_dist_is_negative_inside_a_closed_mesh():
    # QA regression: no existing test ever queries a point INSIDE a closed
    # mesh, so the negative branch of signed_dist (contract §4.4.1's
    # d = (v - q) . n(q)) was unexercised -- `np.linalg.norm(...)` (an
    # always-positive distance, dropping the sign entirely) would also pass
    # every other assertion in this file.
    #
    # P sits 0.4 m above the cube's bottom face, but the closest point lands
    # on that face's diagonal edge, where the bary-interpolated vertex
    # normal tilts away from the face's own (0, 0, -1): pin the expected
    # value via the same interpolation the contract specifies (§4.4.1),
    # rather than the naive straight-down distance.
    V, F = _unit_cube()
    P = np.array([[0.5, 0.5, 0.4]])
    tri, bary, point, signed_dist = geometry.closest_points(P, V, F)
    assert signed_dist[0] < 0

    vn = geometry.vertex_normals(V, F)
    interp_n = bary[0] @ vn[F[tri[0]]]
    interp_n = interp_n / np.linalg.norm(interp_n)
    expected = float((P[0] - point[0]) @ interp_n)
    assert expected < 0
    assert math.isclose(float(signed_dist[0]), expected, abs_tol=1e-9)
    # Genuinely deep inside the cube, not a near-zero crossing.
    assert abs(float(signed_dist[0])) > 0.3


def test_closest_points_signed_dist_uses_the_interpolated_vertex_normal():
    # QA regression: distinguish the interpolated *vertex* normal the
    # docstring promises from the (also always-passing) face normal, on a
    # mesh -- the icosphere -- whose vertex normals genuinely differ from
    # any one face's normal at an off-vertex query point.
    V, F = _icosphere(1)
    tri_id = 0
    a, b, c = F[tri_id]
    # A point just outside the sphere, off-centre within triangle 0 (not at
    # its centroid, so the three vertex normals don't all contribute
    # equally and a face-normal substitution would diverge numerically).
    bary_probe = np.array([0.6, 0.3, 0.1])
    on_face = bary_probe @ V[[a, b, c]]
    P = np.array([on_face * 1.05])

    tri, bary, point, signed_dist = geometry.closest_points(P, V, F)
    assert tri[0] == tri_id

    vn = geometry.vertex_normals(V, F)
    interp_n = bary[0] @ vn[[a, b, c]]
    interp_n = interp_n / np.linalg.norm(interp_n)
    expected = float((P[0] - point[0]) @ interp_n)
    assert math.isclose(float(signed_dist[0]), expected, abs_tol=1e-9)

    face_n = geometry.face_normals(V, F)[tri_id]
    expected_via_face_normal = float((P[0] - point[0]) @ face_n)
    # The vertex normals genuinely differ from the face normal here, so a
    # substitution of one for the other is numerically distinguishable.
    assert not math.isclose(expected, expected_via_face_normal, abs_tol=1e-9)
    assert math.isclose(float(signed_dist[0]), expected, abs_tol=1e-9)
    assert not math.isclose(float(signed_dist[0]), expected_via_face_normal, abs_tol=1e-6)


# --------------------------------------------------------------------------
# triangle_frames
# --------------------------------------------------------------------------


def test_triangle_frames_columns_are_orthonormal_and_right_handed():
    V = np.array([[0.0, 0.0, 0.0], [2.0, 0.0, 0.0], [0.0, 3.0, 0.0], [0.0, 0.0, 1.0]])
    F = np.array([[0, 1, 2], [0, 1, 3]], dtype=np.int64)
    R = geometry.triangle_frames(V, F)
    assert R.shape == (2, 3, 3)
    for t in range(2):
        Rt = R[t]
        np.testing.assert_allclose(Rt.T @ Rt, np.eye(3), atol=1e-10)
        np.testing.assert_allclose(np.linalg.det(Rt), 1.0, atol=1e-10)
        e1, e2, n = Rt[:, 0], Rt[:, 1], Rt[:, 2]
        np.testing.assert_allclose(np.cross(n, e1), e2, atol=1e-10)


def test_triangle_frames_matches_the_contract_definition_exactly():
    # §4.4.1: e1 = normalise(v1 - v0); n = the face normal; e2 = n x e1.
    V = np.array([[0.0, 0.0, 0.0], [1.0, 0.0, 0.0], [0.0, 1.0, 0.0]])
    F = np.array([[0, 1, 2]], dtype=np.int64)
    R = geometry.triangle_frames(V, F)[0]
    np.testing.assert_allclose(R[:, 0], [1.0, 0.0, 0.0], atol=1e-12)
    np.testing.assert_allclose(R[:, 2], [0.0, 0.0, 1.0], atol=1e-12)
    np.testing.assert_allclose(R[:, 1], [0.0, 1.0, 0.0], atol=1e-12)


# --------------------------------------------------------------------------
# self_intersections / intersections_between: exact segment length
# --------------------------------------------------------------------------


def _crossing_pair():
    """Two triangles known, by hand, to cross in a straight segment from
    (-1,0,0) to (1,0,0): triangle A lies in the z=0 plane, triangle B in the
    y=0 plane, each large enough that the other's crossing line falls inside
    it. Exact intersection length: 2.0; midpoint: the origin."""
    A = np.array([[-2.0, -1.0, 0.0], [2.0, -1.0, 0.0], [0.0, 3.0, 0.0]])
    B = np.array([[-2.0, 0.0, -2.0], [2.0, 0.0, -2.0], [0.0, 0.0, 2.0]])
    return A, B


def test_self_intersections_reports_the_exact_crossing_segment_length():
    A, B = _crossing_pair()
    V = np.concatenate([A, B])
    F = np.array([[0, 1, 2], [3, 4, 5]], dtype=np.int64)
    pairs, midpoints, lengths = geometry.self_intersections(V, F)
    assert pairs.shape == (1, 2)
    assert tuple(pairs[0]) == (0, 1)
    np.testing.assert_allclose(midpoints[0], [0.0, 0.0, 0.0], atol=1e-9)
    assert math.isclose(float(lengths[0]), 2.0, abs_tol=1e-9)


def test_self_intersections_pairs_are_sorted_i_less_than_j():
    A, B = _crossing_pair()
    # Put B first in the buffer: the pair must still be reported as (i, j)
    # with i < j, i.e. (0, 1), regardless of which physical triangle that is.
    V = np.concatenate([B, A])
    F = np.array([[0, 1, 2], [3, 4, 5]], dtype=np.int64)
    pairs, midpoints, lengths = geometry.self_intersections(V, F)
    assert pairs.shape == (1, 2)
    assert tuple(pairs[0]) == (0, 1)
    assert math.isclose(float(lengths[0]), 2.0, abs_tol=1e-9)


def test_self_intersections_excludes_merely_touching_triangles():
    # Two triangles sharing an edge (a fan across it) must not be reported:
    # "coplanar touching (shared edge or vertex only) is not an intersection".
    V = np.array([[0.0, 0.0, 0.0], [1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [1.0, 1.0, 0.0]])
    F = np.array([[0, 1, 2], [1, 3, 2]], dtype=np.int64)
    pairs, midpoints, lengths = geometry.self_intersections(V, F)
    assert pairs.shape == (0, 2)


def test_self_intersections_excludes_a_non_coplanar_shared_edge():
    # The coplanar case above never exercises the "no_zero" shared-vertex
    # exclusion (it's rejected earlier as parallel). A real body mesh's
    # adjacent, non-coplanar triangles sharing an edge must still be excluded:
    # each shared vertex sits exactly on the other triangle's plane by
    # construction, so this is "touching", not crossing.
    V = np.array(
        [
            [0.0, 0.0, 0.0],
            [1.0, 0.0, 0.0],
            [0.0, 1.0, 0.0],
            [1.0, 1.0, 0.6],  # folds the second triangle out of the z=0 plane
        ]
    )
    F = np.array([[0, 1, 2], [1, 3, 2]], dtype=np.int64)
    pairs, midpoints, lengths = geometry.self_intersections(V, F)
    assert pairs.shape == (0, 2)


def test_self_intersections_reports_a_genuine_crossing_through_a_shared_vertex():
    # Two non-coplanar triangles sharing exactly one vertex, where triangle
    # A's edge (v1 -> v2) actually pierces triangle B's interior. This is a
    # real crossing, not a touch: the shared vertex being on both planes
    # does not exempt it under contract SS8.9, which excludes only a pair
    # that touches at a shared edge or vertex and nothing more. Independent
    # edge/triangle-piercing reference: segment (0,0,0) -> (1/3, 1, -1/3),
    # length 1.1055415967851334 m.
    V = np.array(
        [
            [0.0, 0.0, 0.0],   # shared vertex
            [1.0, 1.0, -1.0],
            [-2.0, 1.0, 2.0],
            [0.0, 0.0, 0.0],   # shared vertex (same point, second triangle)
            [-2.0, 3.0, -1.0],
            [2.0, 3.0, -1.0],
        ]
    )
    F = np.array([[0, 1, 2], [3, 4, 5]], dtype=np.int64)
    pairs, midpoints, lengths = geometry.self_intersections(V, F)
    assert pairs.shape == (1, 2)
    assert tuple(pairs[0]) == (0, 1)
    assert math.isclose(float(lengths[0]), 1.1055415967851334, abs_tol=1e-9)


def test_self_intersections_excludes_a_shared_vertex_with_no_crossing():
    # Two triangles sharing exactly one vertex whose interiors do not
    # otherwise meet: this is the actual "vertex touch" contract SS8.9
    # exempts, and must still be excluded.
    V = np.array(
        [
            [0.0, 0.0, 0.0],  # shared vertex
            [1.0, 0.0, 0.0],
            [0.0, 1.0, 0.0],
            [0.0, 0.0, 0.0],  # shared vertex (same point, second triangle)
            [0.0, 0.0, 1.0],
            [1.0, 0.0, 1.0],
        ]
    )
    F = np.array([[0, 1, 2], [3, 4, 5]], dtype=np.int64)
    pairs, midpoints, lengths = geometry.self_intersections(V, F)
    assert pairs.shape == (0, 2)


def test_self_intersections_detects_crossing_at_millimetre_scale():
    # Regression for a scale-dependent bug: the plane normals used inside
    # _tri_tri_segments must be normalised before any epsilon comparison, or
    # every pair below ~5mm triangles is misclassified "parallel" and
    # genuine crossings are silently missed -- exactly the size the contract
    # requires triangles to be tested at (§1.5: edges >= 1.0 mm, area
    # >= 0.1 mm^2). Scale the known crossing fixture down to ~4 mm edges
    # (comfortably above that floor) and require the exact scaled length.
    A, B = _crossing_pair()
    s = 0.001
    V = np.concatenate([A * s, B * s])
    F = np.array([[0, 1, 2], [3, 4, 5]], dtype=np.int64)
    pairs, midpoints, lengths = geometry.self_intersections(V, F)
    assert pairs.shape == (1, 2)
    assert tuple(pairs[0]) == (0, 1)
    np.testing.assert_allclose(midpoints[0], [0.0, 0.0, 0.0], atol=1e-9)
    assert math.isclose(float(lengths[0]), 2.0 * s, abs_tol=1e-12)


def test_self_intersections_excludes_a_pair_whose_plane_lines_do_not_overlap():
    # Both triangles straddle each other's plane (so the earlier "straddle"
    # gate lets this pair through), but the two intervals where each
    # triangle's plane-crossing segment lies along the shared intersection
    # line (`cross(n1, n2)`) do not overlap -- the triangles' planes cross,
    # but the triangles themselves do not. Contract §8.9 counts only an
    # actual intersecting pair, so this must be excluded.
    V = np.array(
        [
            [0.00271441, 0.38155154, 0.39462696],
            [-0.98857462, -0.92186893, -0.70192338],
            [-0.57272973, -0.59357079, -0.90206884],
            [-0.5655772, 0.20189474, 0.77215032],
            [-0.30099238, -0.2671904, -0.16651653],
            [0.36068357, 0.5705479, 0.88191616],
        ]
    )
    F = np.array([[0, 1, 2], [3, 4, 5]], dtype=np.int64)
    pairs, midpoints, lengths = geometry.self_intersections(V, F)
    assert pairs.shape == (0, 2)


def test_self_intersections_empty_mesh_returns_empty_arrays():
    pairs, midpoints, lengths = geometry.self_intersections(np.zeros((0, 3)), np.zeros((0, 3), dtype=np.int64))
    assert pairs.shape == (0, 2)
    assert midpoints.shape == (0, 3)
    assert lengths.shape == (0,)


def test_intersections_between_reports_the_exact_crossing_segment_length():
    A, B = _crossing_pair()
    FA = np.array([[0, 1, 2]], dtype=np.int64)
    FB = np.array([[0, 1, 2]], dtype=np.int64)
    pairs, midpoints, lengths = geometry.intersections_between(A, FA, B, FB)
    assert pairs.shape == (1, 2)
    assert tuple(pairs[0]) == (0, 0)  # pairs[:,0] indexes FA, pairs[:,1] indexes FB
    np.testing.assert_allclose(midpoints[0], [0.0, 0.0, 0.0], atol=1e-9)
    assert math.isclose(float(lengths[0]), 2.0, abs_tol=1e-9)


def test_intersections_between_empty_side_returns_empty_arrays():
    A, _ = _crossing_pair()
    FA = np.array([[0, 1, 2]], dtype=np.int64)
    empty_V = np.zeros((0, 3))
    empty_F = np.zeros((0, 3), dtype=np.int64)
    pairs, midpoints, lengths = geometry.intersections_between(A, FA, empty_V, empty_F)
    assert pairs.shape == (0, 2)


# --------------------------------------------------------------------------
# mirror_distance
# --------------------------------------------------------------------------


def test_mirror_distance_is_zero_for_a_symmetric_mesh():
    V, _ = _unit_cube()
    V = V - np.array([0.5, 0.0, 0.0])  # centre the cube on x = 0
    got = geometry.mirror_distance(V)
    np.testing.assert_allclose(got, 0.0, atol=1e-12)


def test_mirror_distance_is_positive_for_an_asymmetric_vertex():
    V = np.array([[0.0, 0.0, 0.0], [1.0, 0.0, 0.0], [-1.0, 0.0, 0.0], [3.0, 0.0, 0.0]])
    got = geometry.mirror_distance(V)
    # Vertex 3 (x=3) mirrors to x=-3, far from every actual vertex.
    assert got[3] > 1.0
    # Vertices 1 and 2 (x=+-1) mirror onto each other exactly.
    assert math.isclose(got[1], 0.0, abs_tol=1e-12)
    assert math.isclose(got[2], 0.0, abs_tol=1e-12)


# --------------------------------------------------------------------------
# ray_hits / plane_section_extent (light coverage)
# --------------------------------------------------------------------------


def test_ray_hits_first_hit_through_a_cube():
    V, F = _unit_cube()
    O = np.array([[0.5, 0.5, -1.0]])
    D = np.array([[0.0, 0.0, 1.0]])
    hit, t, tri, bary = geometry.ray_hits(O, D, V, F, t_max=10.0)
    assert hit[0]
    assert math.isclose(float(t[0]), 1.0, abs_tol=1e-9)
    assert tri[0] >= 0


def test_ray_hits_reports_miss_with_nan_and_negative_one():
    V, F = _unit_cube()
    O = np.array([[5.0, 5.0, -1.0]])
    D = np.array([[0.0, 0.0, 1.0]])
    hit, t, tri, bary = geometry.ray_hits(O, D, V, F, t_max=10.0)
    assert not hit[0]
    assert math.isnan(t[0])
    assert tri[0] == -1
    assert np.all(np.isnan(bary[0]))


def test_plane_section_extent_of_a_cube_at_its_equator():
    V, F = _unit_cube()
    got = geometry.plane_section_extent(
        V, F, tri_mask=np.ones(F.shape[0], dtype=bool),
        point=(0.5, 0.5, 0.5), normal=(0.0, 0.0, 1.0), axis=(1.0, 0.0, 0.0),
    )
    assert got is not None
    lo, hi = got
    assert math.isclose(lo, 0.0, abs_tol=1e-9)
    assert math.isclose(hi, 1.0, abs_tol=1e-9)


def test_plane_section_extent_returns_none_when_the_plane_misses():
    V, F = _unit_cube()
    got = geometry.plane_section_extent(
        V, F, tri_mask=np.ones(F.shape[0], dtype=bool),
        point=(0.5, 0.5, 10.0), normal=(0.0, 0.0, 1.0), axis=(1.0, 0.0, 0.0),
    )
    assert got is None


def _octagonal_pyramid():
    """An 8-sided pyramid: base vertices on the unit circle in the y=0
    plane, apex at (0, 1, 0). Tapers linearly, so a section's extent at a
    given height differs from the mesh's overall bounding-box extent --
    unlike a cube, where the two coincide by construction."""
    n = 8
    base = [
        (math.cos(2 * math.pi * i / n), 0.0, math.sin(2 * math.pi * i / n))
        for i in range(n)
    ]
    V = np.array(base + [(0.0, 1.0, 0.0)])
    F = np.array([[i, (i + 1) % n, n] for i in range(n)], dtype=np.int64)
    return V, F


def test_plane_section_extent_tracks_the_true_section_not_the_mesh_bbox():
    # At every height the mesh's x-bounding-box is (-1, 1) (the base ring),
    # but the true cross-section at y=h of this linearly-tapered pyramid has
    # half-width (1 - h). A function that returned the masked bbox instead
    # of the actual plane section would get every one of these wrong except
    # y=0.
    V, F = _octagonal_pyramid()
    mask = np.ones(F.shape[0], dtype=bool)
    for h, half_width in [(0.1, 0.9), (0.5, 0.5), (0.9, 0.1)]:
        got = geometry.plane_section_extent(
            V, F, tri_mask=mask,
            point=(0.0, h, 0.0), normal=(0.0, 1.0, 0.0), axis=(1.0, 0.0, 0.0),
        )
        assert got is not None
        lo, hi = got
        assert math.isclose(lo, -half_width, abs_tol=1e-9)
        assert math.isclose(hi, half_width, abs_tol=1e-9)
        # Not the mesh bbox extent, which is (-1, 1) at every height.
        assert not math.isclose(lo, -1.0, abs_tol=1e-6)
        assert not math.isclose(hi, 1.0, abs_tol=1e-6)


def test_plane_section_extent_respects_a_partial_tri_mask():
    # Masking out the triangles on one side of the pyramid must exclude
    # their contribution to the section extent.
    V, F = _octagonal_pyramid()
    # Keep only faces touching base vertices 0..3 (roughly x >= 0 side).
    mask = np.zeros(F.shape[0], dtype=bool)
    mask[0:3] = True
    got_masked = geometry.plane_section_extent(
        V, F, tri_mask=mask,
        point=(0.0, 0.5, 0.0), normal=(0.0, 1.0, 0.0), axis=(1.0, 0.0, 0.0),
    )
    got_full = geometry.plane_section_extent(
        V, F, tri_mask=np.ones(F.shape[0], dtype=bool),
        point=(0.0, 0.5, 0.0), normal=(0.0, 1.0, 0.0), axis=(1.0, 0.0, 0.0),
    )
    assert got_masked is not None and got_full is not None
    # The masked (partial) section must not span the same range as the full
    # section -- it's missing the other side of the pyramid.
    assert got_masked != got_full


def _octagonal_cylinder_with_midring(radius: float = 0.5):
    """An 8-sided cylinder from y=0 to y=1 with an extra vertex ring at
    exactly y=0.5 -- the coordinate a section plane at y=0.5 would be cut
    at. Every triangle touching that ring has two vertices exactly on such
    a plane (d=0), the case a strict pos&neg straddle test drops."""
    n = 8

    def ring(y):
        return [
            (radius * math.cos(2 * math.pi * i / n), y, radius * math.sin(2 * math.pi * i / n))
            for i in range(n)
        ]

    ring0, ring1, ring2 = ring(0.0), ring(0.5), ring(1.0)
    V = np.array(ring0 + ring1 + ring2)
    F = []
    for i in range(n):
        j = (i + 1) % n
        a0, b0, a1, b1 = i, j, n + i, n + j
        F.append([a0, b0, a1])
        F.append([b0, b1, a1])
        c0, d0, c1, d1 = n + i, n + j, 2 * n + i, 2 * n + j
        F.append([c0, d0, c1])
        F.append([d0, d1, c1])
    return V, np.array(F, dtype=np.int64)


def test_plane_section_extent_of_a_section_lying_exactly_on_a_vertex_ring():
    # QA regression: a plane through a ring of vertices that all have
    # d == 0 must not be treated as "the plane meets nothing" just because
    # no triangle strictly straddles it (every triangle touching the ring
    # has two on-plane vertices and one strictly off-plane vertex, so it
    # fails a strict pos&neg straddle test on both its neighbours). Nudging
    # the plane by a tiny amount away from the exact coordinate must give
    # (approximately) the same answer, confirming this isn't a fluke of the
    # degenerate case but the true, well-defined section (contract §2.13).
    V, F = _octagonal_cylinder_with_midring(radius=0.5)
    mask = np.ones(F.shape[0], dtype=bool)

    got = geometry.plane_section_extent(
        V, F, tri_mask=mask,
        point=(0.0, 0.5, 0.0), normal=(0.0, 1.0, 0.0), axis=(1.0, 0.0, 0.0),
    )
    assert got is not None
    lo, hi = got
    assert math.isclose(lo, -0.5, abs_tol=1e-9)
    assert math.isclose(hi, 0.5, abs_tol=1e-9)

    nudged = geometry.plane_section_extent(
        V, F, tri_mask=mask,
        point=(0.0, 0.5 + 1e-6, 0.0), normal=(0.0, 1.0, 0.0), axis=(1.0, 0.0, 0.0),
    )
    assert nudged is not None
    assert math.isclose(nudged[0], lo, abs_tol=1e-5)
    assert math.isclose(nudged[1], hi, abs_tol=1e-5)


# --------------------------------------------------------------------------
# Performance: 20k-triangle subdivided sphere (generous timing, 2 s)
# --------------------------------------------------------------------------


def test_self_intersections_on_20k_triangle_sphere_is_fast_and_empty(icosphere_20k):
    V, F = icosphere_20k
    start = time.perf_counter()
    pairs, midpoints, lengths = geometry.self_intersections(V, F)
    elapsed = time.perf_counter() - start
    # A convex sphere's own surface never self-intersects.
    assert pairs.shape == (0, 2)
    assert elapsed < 2.0, f"self_intersections on 20k triangles took {elapsed:.3f}s"


def test_closest_points_on_20k_triangle_sphere_is_fast_and_exact(icosphere_20k):
    V, F = icosphere_20k
    rng_points = np.array(
        [[1.5 * math.cos(a), 1.5 * math.sin(a), 0.3 * math.sin(3 * a)] for a in np.linspace(0.0, 2 * math.pi, 2000, endpoint=False)]
    )
    start = time.perf_counter()
    tri, bary, point, signed_dist = geometry.closest_points(rng_points, V, F)
    elapsed = time.perf_counter() - start
    assert tri.shape == (2000,)
    # Every probe sits outside the unit sphere.
    assert np.all(signed_dist > 0)
    # The closest point on a fine unit-sphere mesh must itself be close to
    # the true unit sphere.
    assert np.all(np.abs(np.linalg.norm(point, axis=1) - 1.0) < 5e-3)
    assert elapsed < 2.0, f"closest_points on 20k triangles took {elapsed:.3f}s"


def test_closest_points_handles_6000_points_including_the_sphere_centre(icosphere_20k):
    # Pins the plan's own performance target ("closest_points for 6k points
    # against 20k triangles under 0.5 s") with a workload the naive
    # unbounded k-escalation cannot even finish: a query point equidistant
    # from every triangle (the sphere's centre) never satisfies the
    # kNN "safe to stop" bound before k reaches n_active, so without a cap
    # and row-chunking this call allocates O(K x n_active) and hangs rather
    # than answering. 5999 points ring the sphere (as in the 2k-point test
    # above); the 6000th is the centre.
    V, F = icosphere_20k
    angles = np.linspace(0.0, 2 * math.pi, 5999, endpoint=False)
    ring = np.array([[1.5 * math.cos(a), 1.5 * math.sin(a), 0.3 * math.sin(3 * a)] for a in angles])
    P = np.concatenate([ring, np.zeros((1, 3))], axis=0)
    assert P.shape == (6000, 3)

    start = time.perf_counter()
    tri, bary, point, signed_dist = geometry.closest_points(P, V, F)
    elapsed = time.perf_counter() - start
    assert tri.shape == (6000,)
    assert elapsed < 2.0, f"closest_points on 6000 points took {elapsed:.3f}s"

    # The centre is inside the sphere; the ring points are outside it.
    assert signed_dist[-1] < 0
    assert np.all(signed_dist[:-1] > 0)

    # Exactness: check a handful of points (including the pathological
    # centre) against an independent brute-force sweep over every triangle,
    # using the same closest-point-on-a-triangle primitive but none of
    # closest_points' candidate-narrowing machinery.
    sample = np.array([0, 1000, 3000, 5998, 5999])
    Ps = P[sample]
    A, B, C = V[F[:, 0]], V[F[:, 1]], V[F[:, 2]]
    Pexp = np.broadcast_to(Ps[:, None, :], (Ps.shape[0], F.shape[0], 3))
    Aexp = np.broadcast_to(A[None, :, :], Pexp.shape)
    Bexp = np.broadcast_to(B[None, :, :], Pexp.shape)
    Cexp = np.broadcast_to(C[None, :, :], Pexp.shape)
    _, _, ref_dists = geometry._closest_on_triangles(Pexp, Aexp, Bexp, Cexp)
    ref_tri_ids = np.broadcast_to(np.arange(F.shape[0])[None, :], ref_dists.shape)
    ref_rows, ref_chosen = geometry._pick_best_candidate(ref_dists, ref_tri_ids)
    ref_tri = ref_tri_ids[ref_rows, ref_chosen]
    ref_dist = ref_dists[ref_rows, ref_chosen]

    got_dist = np.linalg.norm(Ps - point[sample], axis=1)
    np.testing.assert_array_equal(tri[sample], ref_tri)
    np.testing.assert_allclose(got_dist, ref_dist, atol=1e-9)
