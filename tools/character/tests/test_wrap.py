"""Unit tests for `wrap.py` (the surface binding, rigid fit and hang blend
that a garment build uses to derive its morph targets, §4.4) and an
integration test of `garment.build_garment` against the reference body
(§4.4.1, T-GAR-13, T-GAR-15).

Small synthetic `soft_`/`rigid_` pieces are built from offset body-like
triangles rather than from real garment assets, so these tests do not depend
on Task 9's demo garments or Task 10's fixtures.
"""

from __future__ import annotations

import math
from types import SimpleNamespace

import numpy as np
import pytest

from ironroad_character import body, contract, garment, geometry, gltf, mathutil, morph, render, validate, wrap

# --------------------------------------------------------------------------
# Fixtures: small synthetic meshes standing in for "body triangles"
# --------------------------------------------------------------------------


def _flat_patch():
    """A 3x3 grid of points in the xz plane (y=0), two triangles per cell,
    outward winding (+Y): a minimal stand-in for a patch of body surface."""
    xs = np.array([0.0, 1.0, 2.0])
    zs = np.array([0.0, 1.0, 2.0])
    V = np.array([[x, 0.0, z] for z in zs for x in xs], dtype=np.float64)
    F = []
    for row in range(2):
        for col in range(2):
            i0 = row * 3 + col
            i1 = i0 + 1
            i2 = i0 + 3
            i3 = i2 + 1
            F.append([i0, i2, i1])
            F.append([i1, i2, i3])
    return V, np.array(F, dtype=np.int64)


def _curved_patch(amplitude: float):
    """A small bulging patch (a stand-in for a chunk of body triangles),
    `amplitude` metres tall at its centre, used to build synthetic
    `rigid_`-piece contact sets with a chosen y-extent."""
    xs = np.array([-0.06, -0.02, 0.02, 0.06])
    zs = np.array([-0.05, 0.0, 0.05])
    rows, cols = len(zs), len(xs)
    V = []
    for z in zs:
        for x in xs:
            y = amplitude * (1.0 - (x / 0.08) ** 2)
            V.append([x, y, z])
    V = np.array(V, dtype=np.float64)
    F = []
    for r in range(rows - 1):
        for c in range(cols - 1):
            i0 = r * cols + c
            i1 = i0 + 1
            i2 = i0 + cols
            i3 = i2 + 1
            F.append([i0, i2, i1])
            F.append([i1, i2, i3])
    return V, np.array(F, dtype=np.int64)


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
            ab, bc, ca = midpoint(a, b), midpoint(b, c), midpoint(c, a)
            next_faces += [(a, ab, ca), (b, bc, ab), (c, ca, bc), (ab, bc, ca)]
        faces = next_faces
        midpoint_cache = {}

    return np.stack(verts).astype(np.float64), np.array(faces, dtype=np.int64)


# --------------------------------------------------------------------------
# bind / evaluate: exact reproduction at channel zero
# --------------------------------------------------------------------------


def test_bind_reproduces_the_source_exactly_at_channel_zero():
    V0, F = _flat_patch()
    N0 = geometry.vertex_normals(V0, F)

    # A synthetic "soft_" piece: a handful of points near the patch, offset
    # by fixed (non-radial, non-axis-aligned) vectors -- some on a triangle
    # interior, some near a vertex, none exactly on the surface.
    P = np.array([
        [0.30, 0.02, 0.40],
        [1.20, -0.01, 0.70],
        [0.90, 0.05, 1.10],
        [1.60, 0.03, 1.60],
        [0.10, -0.02, 1.90],
        [2.00, 0.04, 2.00],
    ])

    b = wrap.bind(P, V0, F, N0)
    assert b.tri.shape == (P.shape[0],)
    assert b.bary.shape == (P.shape[0], 3)

    reproduced = wrap.evaluate(b, V0, F)
    np.testing.assert_allclose(reproduced, P, atol=1e-9)


def test_bind_restricted_to_a_tri_mask_only_considers_those_triangles():
    V0, F = _flat_patch()
    N0 = geometry.vertex_normals(V0, F)
    P = np.array([[0.5, 0.02, 0.5]])

    # Mask out every triangle except the last one: the binding must land on it.
    mask = np.zeros(F.shape[0], dtype=bool)
    mask[-1] = True
    b = wrap.bind(P, V0, F, N0, tri_mask=mask)
    assert int(b.tri[0]) == F.shape[0] - 1
    # Reproduction still holds exactly, restricted or not.
    np.testing.assert_allclose(wrap.evaluate(b, V0, F), P, atol=1e-9)


# --------------------------------------------------------------------------
# A synthetic offset shell over a sphere: the offset survives a radial key
# --------------------------------------------------------------------------


def test_offset_shell_over_a_sphere_keeps_its_offset_under_a_radial_key():
    V0, F = _icosphere(3)
    N0 = V0.copy()  # exact outward radial unit normals on a unit sphere

    offset = 0.05
    P = V0 * (1.0 + offset)  # a shell held a fixed distance off the surface

    b = wrap.bind(P, V0, F, N0)
    np.testing.assert_allclose(wrap.evaluate(b, V0, F), P, atol=1e-9)

    # A "radial key": the body/sphere grows uniformly about the origin.
    scale = 1.35
    grown = wrap.evaluate(b, scale * V0, F)

    # Exact identity: scaling a mesh uniformly about the origin leaves every
    # triangle's local frame direction unchanged, so
    # evaluate(b, s.V0, F) == P + (s - 1).q0, q0 the binding's own point on V0.
    corners = F[b.tri]
    q0 = (
        b.bary[:, 0:1] * V0[corners[:, 0]]
        + b.bary[:, 1:2] * V0[corners[:, 1]]
        + b.bary[:, 2:3] * V0[corners[:, 2]]
    )
    expected = P + (scale - 1.0) * q0
    np.testing.assert_allclose(grown, expected, atol=1e-9)

    # And in the language of "keeps its offset": the shell's radial distance
    # above the *new* sphere surface is the same fixed offset as before.
    radial_before_minus_surface = np.linalg.norm(P, axis=1) - 1.0
    radial_after_minus_surface = np.linalg.norm(grown, axis=1) - scale
    np.testing.assert_allclose(radial_after_minus_surface, radial_before_minus_surface, atol=1e-6)
    np.testing.assert_allclose(radial_before_minus_surface, offset, atol=1e-9)


# --------------------------------------------------------------------------
# rigid_fit
# --------------------------------------------------------------------------


def _rigid_contact_set(amplitude: float = 0.10):
    """A synthetic `rigid_` piece's contact set: a small shell offset from a
    curved body-like patch, wide along x and z and (by default) tall enough
    along y to be fitted rather than held (see `RIGID_HELD_AXIS_EXTENT`)."""
    V0, F = _curved_patch(amplitude)
    N0 = geometry.vertex_normals(V0, F)
    P = V0 + 0.02 * N0  # a shell offset ~2 cm off the patch (within CONTACT_RADIUS)
    b = wrap.bind(P, V0, F, N0)
    np.testing.assert_allclose(wrap.evaluate(b, V0, F), P, atol=1e-9)
    return P


def test_apply_fit_applies_the_anchor_term_not_just_scale_and_translation():
    # A non-zero anchor: §4.4.2's `diag(scale).(P - anchor) + anchor +
    # translation` only differs from `scale*(P-anchor)+translation` when the
    # anchor itself is non-zero, so every other apply_fit test in this file
    # (all pinned to the origin) cannot catch a dropped anchor re-add.
    P = np.array([[1.0, 2.0, 3.0], [-1.0, 0.5, 2.0], [0.2, -0.3, 0.4]])
    anchor = np.array([0.3, -0.2, 0.1])
    scale = np.array([1.5, 0.8, 1.1])
    translation = np.array([0.02, -0.01, 0.05])

    result = wrap.apply_fit(P, anchor, scale, translation)
    expected = anchor + scale * (P - anchor) + translation
    np.testing.assert_allclose(result, expected, atol=1e-12)

    # Guard against the exact defect: forgetting to re-add the anchor.
    without_anchor_readd = scale * (P - anchor) + translation
    assert not np.allclose(result, without_anchor_readd)


def test_rigid_fit_recovers_a_known_per_axis_scale_and_translation_exactly():
    rest = _rigid_contact_set()
    anchor = np.array([0.0, 0.0, 0.0])
    true_scale = np.array([1.4, 1.0, 0.85])
    true_translation = np.array([0.01, -0.02, 0.03])
    target = anchor + true_scale * (rest - anchor) + true_translation

    scale, translation, held = wrap.rigid_fit(rest, target, anchor, "scale_xyz")

    np.testing.assert_allclose(scale, true_scale, atol=1e-9)
    np.testing.assert_allclose(translation, true_translation, atol=1e-9)
    assert not np.any(held)

    # apply_fit reproduces the target it was fitted from.
    np.testing.assert_allclose(wrap.apply_fit(rest, anchor, scale, translation), target, atol=1e-9)


def test_rigid_fit_scale_xz_holds_y_and_fits_only_x_and_z():
    rest = _rigid_contact_set()
    anchor = np.array([0.0, 0.0, 0.0])
    true_scale = np.array([1.2, 1.0, 1.3])  # y ignored by the policy regardless of its value here
    target = anchor + np.array([1.2, 5.0, 1.3]) * (rest - anchor)  # a deliberately wrong y factor

    scale, translation, held = wrap.rigid_fit(rest, target, anchor, "scale_xz")

    np.testing.assert_allclose(scale[[0, 2]], true_scale[[0, 2]], atol=1e-9)
    assert scale[1] == 1.0
    assert held.tolist() == [False, True, False]


def test_rigid_fit_holds_a_thin_axis_even_when_the_policy_names_it():
    # A contact set whose y-extent is under RIGID_HELD_AXIS_EXTENT (0.040 m):
    # the curved patch's bulge only varies y by about 1 cm at this amplitude.
    rest = _rigid_contact_set(amplitude=0.01)
    extent_y = rest[:, 1].max() - rest[:, 1].min()
    assert extent_y < contract.RIGID_HELD_AXIS_EXTENT  # the fixture is thin on y by construction

    anchor = np.array([0.0, 0.0, 0.0])
    # Even though the target implies a real y scale, the thin axis is held.
    target = anchor + np.array([1.3, 2.0, 1.1]) * (rest - anchor) + np.array([0.0, 0.05, 0.0])

    scale, translation, held = wrap.rigid_fit(rest, target, anchor, "scale_xyz")

    assert held[1] == True  # noqa: E712
    assert scale[1] == 1.0
    # Translation on the held axis is still fitted (the s=1 closed form).
    expected_t_y = (target[:, 1] - rest[:, 1]).mean()
    assert abs(translation[1] - expected_t_y) < 1e-9
    # x and z were not thin and are fitted normally.
    assert held[0] == False and held[2] == False  # noqa: E712
    np.testing.assert_allclose(scale[[0, 2]], [1.3, 1.1], atol=1e-9)


def test_rigid_fit_never_clamps_even_far_outside_the_scale_range():
    rest = _rigid_contact_set()
    anchor = np.array([0.0, 0.0, 0.0])
    # 3.5 is well outside RIGID_SCALE_RANGE (0.8, 1.9); rigid_fit itself must
    # not clamp it -- T-GAR-07 rejecting it is validate.py's job, not the fit's.
    true_scale = np.array([3.5, 1.0, 1.0])
    target = anchor + true_scale * (rest - anchor)

    scale, _translation, _held = wrap.rigid_fit(rest, target, anchor, "scale_x")

    assert scale[0] > contract.RIGID_SCALE_RANGE[1]
    np.testing.assert_allclose(scale[0], 3.5, atol=1e-9)


def test_rigid_fit_translate_only_holds_every_axis():
    rest = _rigid_contact_set()
    anchor = np.array([0.0, 0.0, 0.0])
    translation_true = np.array([0.02, -0.01, 0.005])
    target = rest + translation_true

    scale, translation, held = wrap.rigid_fit(rest, target, anchor, "translate")

    assert held.tolist() == [True, True, True]
    np.testing.assert_allclose(scale, [1.0, 1.0, 1.0])
    np.testing.assert_allclose(translation, translation_true, atol=1e-9)


def test_rigid_fit_scale_uniform_solves_the_pooled_single_parameter():
    rest = _rigid_contact_set()
    anchor = np.array([0.0, 0.0, 0.0])
    true_scale = 1.25
    target = anchor + true_scale * (rest - anchor)

    scale, translation, held = wrap.rigid_fit(rest, target, anchor, "scale_uniform")

    np.testing.assert_allclose(scale, [true_scale, true_scale, true_scale], atol=1e-9)
    assert not np.any(held)
    np.testing.assert_allclose(translation, 0.0, atol=1e-9)


# --------------------------------------------------------------------------
# _triangle_regions (§2.7): the vectorised majority rule against
# `contract.triangle_region`'s scalar reference, over every 2-of-3 and
# all-different combination reachable with region ordinals 0..3.
# --------------------------------------------------------------------------


def test_triangle_regions_matches_the_contract_reference_over_every_combination():
    import itertools

    combos = list(itertools.product(range(4), repeat=3))
    # Sanity: this deterministic set covers all-same, 2-of-3 in every corner
    # position, and all-different (the "lowest ordinal" fallback) triangles.
    assert any(a == b == c for a, b, c in combos)
    assert any(a == b and b != c for a, b, c in combos)
    assert any(a == c and a != b for a, b, c in combos)
    assert any(b == c and a != b for a, b, c in combos)
    assert any(len({a, b, c}) == 3 for a, b, c in combos)

    vertex_region = np.arange(4, dtype=np.int64)  # region id == vertex index here
    F = np.array(combos, dtype=np.int64)

    got = garment._triangle_regions(F, vertex_region)
    expected = np.array([contract.triangle_region(row) for row in combos], dtype=np.int64)
    np.testing.assert_array_equal(got, expected)

    # Explicit all-different case: the mutant this guards against ("always
    # lowest ordinal") would coincidentally pass every all-different triangle
    # but fail every 2-of-3 majority one -- assert both kinds directly.
    two_of_three = np.array([[2, 2, 0]], dtype=np.int64)  # majority (2), not the lowest (0)
    all_different = np.array([[2, 0, 1]], dtype=np.int64)  # no majority -> lowest (0)
    assert garment._triangle_regions(two_of_three, vertex_region)[0] == 2
    assert garment._triangle_regions(all_different, vertex_region)[0] == 0


# --------------------------------------------------------------------------
# _build_piece (garment.py): a rigid piece's skin weights are weight 1.0 to
# the anchor joint (§4.4.4), not a soft/transferred blend.
# --------------------------------------------------------------------------


def test_rigid_piece_skin_weights_are_all_to_the_anchor_joint(reference_body):
    body_doc = reference_body
    body_prim = body_doc.primitives[0]
    V0 = np.asarray(body_prim.positions, dtype=np.float64)
    F = np.asarray(body_prim.indices, dtype=np.int64)
    N0 = geometry.vertex_normals(V0, F)
    region = np.asarray(body_prim.region, dtype=np.int64)
    tri_region = garment._triangle_regions(F, region)

    positions, indices = _piece_from_body_region(body_prim, F, "torso_lower", offset_m=0.02)
    prim = gltf.Primitive(name="rigid_test", positions=positions, indices=indices, targets={}, material=None)
    body_joints = np.asarray(body_prim.joints, dtype=np.int64)
    body_weights = np.asarray(body_prim.weights, dtype=np.float64)

    out_prim, record, _p0 = garment._build_piece(
        "rigid_test", prim, {"anchor": "spine_01"}, V0, F, N0, tri_region,
        body_joints, body_weights, body_prim, body_doc.skeleton, [],
    )

    anchor_idx = contract.joint_index("spine_01")
    assert record["anchor"] == "spine_01"
    # Every one of the piece's 4 joint slots names the anchor -- not a joint
    # inferred from the underlying soft skin transfer (§4.4.4: "Rigid
    # vertices: weight 1.0 to the anchor joint").
    assert np.all(out_prim.joints == anchor_idx)
    np.testing.assert_array_equal(out_prim.weights[:, 0], np.ones(positions.shape[0]))
    np.testing.assert_array_equal(out_prim.weights[:, 1:], np.zeros((positions.shape[0], 3)))


# --------------------------------------------------------------------------
# _infer_anchor (§4.4.2 rule 2): the joint with the greatest total
# transferred skin weight over the contact set, unless the spec overrides it.
# --------------------------------------------------------------------------


def test_infer_anchor_picks_the_dominant_joint_over_an_unambiguous_region(reference_body):
    # `thigh_L` is derived from exactly one joint, `upper_leg_L` (§2.7), so a
    # rigid piece built over it with no explicit anchor must resolve to that
    # joint via the real transferred-weight vote in `_build_piece`, not to
    # whatever joint happens to be ordinal 0 (the exact defect a
    # `return 0`-style mutant of `_infer_anchor` produces without any test
    # noticing).
    body_doc = reference_body
    body_prim = body_doc.primitives[0]
    V0 = np.asarray(body_prim.positions, dtype=np.float64)
    F = np.asarray(body_prim.indices, dtype=np.int64)
    N0 = geometry.vertex_normals(V0, F)
    region = np.asarray(body_prim.region, dtype=np.int64)
    tri_region = garment._triangle_regions(F, region)

    positions, indices = _piece_from_body_region(body_prim, F, "thigh_L", offset_m=0.02)
    prim = gltf.Primitive(name="rigid_test", positions=positions, indices=indices, targets={}, material=None)
    body_joints = np.asarray(body_prim.joints, dtype=np.int64)
    body_weights = np.asarray(body_prim.weights, dtype=np.float64)

    # No "anchor" in the piece config: `_build_piece` must infer it.
    out_prim, record, _p0 = garment._build_piece(
        "rigid_test", prim, {}, V0, F, N0, tri_region,
        body_joints, body_weights, body_prim, body_doc.skeleton, [],
    )

    assert record["anchor"] == "upper_leg_L"
    anchor_idx = contract.joint_index("upper_leg_L")
    assert np.all(out_prim.joints == anchor_idx)


def test_infer_anchor_breaks_a_tie_with_the_lower_joint_ordinal():
    # Two joints with exactly equal transferred weight over the contact set:
    # the lower §2.5 ordinal must win. A single contact vertex whose top two
    # candidate joints (ordinals 3 and 9) are tied at 0.4 each, with every
    # other candidate strictly smaller, isolates the tie-break rule from any
    # geometry.
    joints4 = np.array([[3, 9, 0, 1]], dtype=np.int64)
    weights4 = np.array([[0.4, 0.4, 0.1, 0.1]], dtype=np.float64)
    contact_mask = np.array([True])

    anchor_idx = garment._infer_anchor(joints4, weights4, contact_mask)
    assert anchor_idx == 3

    # Guard against the exact defect: swapping which of the tied joints is
    # listed first must not change the (still-lower-ordinal) winner.
    joints4_swapped = np.array([[9, 3, 0, 1]], dtype=np.int64)
    assert garment._infer_anchor(joints4_swapped, weights4, contact_mask) == 3


def test_infer_anchor_ignores_vertices_outside_the_contact_mask():
    # A vertex outside the contact set votes for joint 9 with overwhelming
    # weight; if `_infer_anchor` (or its caller) ever looked past the mask,
    # joint 9 would win. Restricted to the masked-in vertex, joint 2 wins.
    joints4 = np.array(
        [
            [2, 0, 1, 3],
            [9, 0, 1, 3],
        ],
        dtype=np.int64,
    )
    weights4 = np.array(
        [
            [0.7, 0.1, 0.1, 0.1],
            [0.9, 0.05, 0.03, 0.02],
        ],
        dtype=np.float64,
    )
    contact_mask = np.array([True, False])

    assert garment._infer_anchor(joints4, weights4, contact_mask) == 2


# --------------------------------------------------------------------------
# _build_piece rigid mode (§4.4.2 rule 1): the contact set is restricted to
# |d| <= CONTACT_RADIUS, with a whole-piece fallback under MIN_CONTACT.
# --------------------------------------------------------------------------


def test_rigid_fit_uses_only_the_contact_subset_not_the_whole_piece(reference_body):
    # A piece with two same-size clusters over the same body region: one
    # draped close to the surface (|d| ~= 0.02, within CONTACT_RADIUS =
    # 0.060) and one held far off it (|d| ~= 0.20, mostly outside it). §4.4.2
    # rule 1 says the fit is over the |d| <= 0.060 subset only. The mutant
    # this guards against (`contact_mask = np.ones(...)`) folds the far
    # cluster into the fit too, changing the recovered scale -- so this test
    # computes both and asserts the build matches only the restricted one.
    body_doc = reference_body
    body_prim = body_doc.primitives[0]
    V0 = np.asarray(body_prim.positions, dtype=np.float64)
    F = np.asarray(body_prim.indices, dtype=np.int64)
    N0 = geometry.vertex_normals(V0, F)
    region = np.asarray(body_prim.region, dtype=np.int64)
    tri_region = garment._triangle_regions(F, region)

    near_positions, near_indices = _piece_from_body_region(body_prim, F, "thigh_L", offset_m=0.02)
    far_positions, far_indices = _piece_from_body_region(body_prim, F, "thigh_L", offset_m=0.20)
    positions = np.concatenate([near_positions, far_positions], axis=0)
    indices = np.concatenate([near_indices, far_indices + near_positions.shape[0]], axis=0)
    assert near_positions.shape[0] >= contract.MIN_CONTACT

    prim = gltf.Primitive(name="rigid_test", positions=positions, indices=indices, targets={}, material=None)
    body_joints = np.asarray(body_prim.joints, dtype=np.int64)
    body_weights = np.asarray(body_prim.weights, dtype=np.float64)

    out_prim, record, _p0 = garment._build_piece(
        "rigid_test", prim, {"anchor": "upper_leg_L"}, V0, F, N0, tri_region,
        body_joints, body_weights, body_prim, body_doc.skeleton, ["ir_mass_lower"],
    )
    assert "contact_fallback_whole_piece" not in record

    # Recompute independently: the real binding, the real contact mask, and
    # the fit both ways.
    binding = wrap.bind(positions, V0, F, N0)
    contact_mask = np.abs(binding.d) <= contract.CONTACT_RADIUS
    assert contact_mask.sum() >= contract.MIN_CONTACT
    anchor_pos = np.asarray(
        body_doc.skeleton.rest_positions[list(body_doc.skeleton.names).index("upper_leg_L")], dtype=np.float64
    )
    v_k = V0 + np.asarray(body_prim.targets["ir_mass_lower"], dtype=np.float64)
    target = wrap.evaluate(binding, v_k, F)

    scale_contact_only, _t, _h = wrap.rigid_fit(positions[contact_mask], target[contact_mask], anchor_pos, "scale_xz")
    scale_whole_piece, _t2, _h2 = wrap.rigid_fit(positions, target, anchor_pos, "scale_xz")

    # The mutant's answer and the correct one really do differ for this
    # fixture -- otherwise this test would pass either way.
    assert not np.allclose(scale_contact_only, scale_whole_piece)

    # record["fits"][0] is the p0 = wrap_at(V0) call (trivially scale 1);
    # record["fits"][1] is the "ir_mass_lower" key corner, the one checked here.
    assert len(record["fits"]) == 2
    np.testing.assert_allclose(record["fits"][1]["scale"], scale_contact_only, atol=1e-9)


def test_rigid_contact_set_falls_back_to_the_whole_piece_under_min_contact():
    # Fewer than MIN_CONTACT (8) vertices within CONTACT_RADIUS: §4.4.2 rule 1
    # says the whole piece becomes the contact set and T-GAR-06 warns via
    # `contact_fallback_whole_piece`.
    body_doc = None
    # A small, self-contained body-like patch stands in here so the test
    # does not depend on `reference_body`'s specific geometry to keep the
    # far-offset piece just barely below MIN_CONTACT vertices.
    V0, F = _flat_patch()
    N0 = geometry.vertex_normals(V0, F)
    region = np.zeros(V0.shape[0], dtype=np.int64)
    tri_region = garment._triangle_regions(F, region)

    # 4 vertices, offset 0.5 m along the surface normal -- comfortably both
    # outside CONTACT_RADIUS (0.060) and below MIN_CONTACT (8).
    positions = np.array(
        [[0.4, 0.5, 0.4], [0.6, 0.5, 0.4], [0.4, 0.5, 0.6], [0.6, 0.5, 0.6]], dtype=np.float64
    )
    indices = np.array([[0, 1, 2], [1, 3, 2]], dtype=np.int64)
    prim = gltf.Primitive(name="rigid_test", positions=positions, indices=indices, targets={}, material=None)

    skeleton = gltf.Skeleton(
        names=["root"], parents=[-1],
        rest_positions=np.zeros((1, 3)), rest_rotations=np.tile(mathutil.q_identity(), (1, 1)),
    )
    body_prim_stub = SimpleNamespace(targets={})

    out_prim, record, _p0 = garment._build_piece(
        "rigid_test", prim, {"anchor": "root"}, V0, F, N0, tri_region,
        None, None, body_prim_stub, skeleton, [],
    )

    assert record["contact_fallback_whole_piece"] is True
    assert out_prim.joints is not None


# --------------------------------------------------------------------------
# transfer_weights: truncate to 4, then renormalise
# --------------------------------------------------------------------------


def test_transfer_weights_truncates_to_four_then_renormalises():
    # One bound vertex, barycentric (0.5, 0.3, 0.2) on a triangle whose three
    # corners each carry 4 body joint influences -- 12 candidates in total,
    # several of which must be dropped. Joint 2 (corners 0 and 1) and joint 3
    # (corners 0 and 2) each appear at more than one corner: §4.4.4 requires
    # their contributions SUMMED into one influence before truncation, not
    # kept as separate candidates.
    binding = wrap.Binding(
        tri=np.array([0]),
        bary=np.array([[0.5, 0.3, 0.2]]),
        offset_local=np.zeros((1, 3)),
        d=np.zeros(1),
    )
    joints = np.array([[[1, 2, 3, 4], [2, 5, 6, 7], [3, 8, 9, 10]]], dtype=np.int64)
    weights = np.array([[[0.4, 0.3, 0.2, 0.1], [0.5, 0.2, 0.2, 0.1], [0.6, 0.2, 0.1, 0.1]]])

    out_joints, out_weights = wrap.transfer_weights(binding, joints, weights)

    # By hand, scaling each corner's weights by its barycentric coordinate and
    # merging duplicate joints before ranking:
    #   joint 1: 0.20            joint 2: 0.15 + 0.15 = 0.30
    #   joint 3: 0.10 + 0.12 = 0.22   joint 4: 0.05
    #   joint 5: 0.06             joint 6: 0.06   (tie with 5 -> lower ordinal wins)
    #   joints 7-10: <= 0.04
    # so the four largest merged influences are 2, 3, 1, 5.
    expected_joints = np.array([[2, 3, 1, 5]])
    expected_weights = np.array([[0.30, 0.22, 0.20, 0.06]]) / 0.78

    assert out_joints.shape == (1, 4)
    assert out_weights.shape == (1, 4)
    np.testing.assert_array_equal(out_joints, expected_joints)
    np.testing.assert_allclose(out_weights, expected_weights, atol=1e-12)
    np.testing.assert_allclose(out_weights.sum(axis=1), 1.0)
    # The rule aggregates per joint before truncating: with more than four
    # distinct candidate joints available, the four survivors must be
    # distinct -- a repeated joint here would mean a duplicate slipped
    # through unmerged (the exact defect this test guards against).
    assert len(set(out_joints[0].tolist())) == 4


def test_transfer_weights_batches_independently_and_always_sums_to_one():
    rng_like_but_fixed = np.array(
        [
            [[0, 1, 2, 3], [1, 4, 5, 6], [2, 7, 8, 9]],
            [[0, 0, 0, 0], [0, 0, 0, 0], [0, 0, 0, 0]],
        ],
        dtype=np.int64,
    )
    weights = np.array(
        [
            [[0.7, 0.1, 0.1, 0.1], [0.4, 0.3, 0.2, 0.1], [0.9, 0.05, 0.03, 0.02]],
            [[0.25, 0.25, 0.25, 0.25], [0.25, 0.25, 0.25, 0.25], [0.25, 0.25, 0.25, 0.25]],
        ],
    )
    binding = wrap.Binding(
        tri=np.array([0, 1]),
        bary=np.array([[0.5, 0.3, 0.2], [1.0 / 3, 1.0 / 3, 1.0 / 3]]),
        offset_local=np.zeros((2, 3)),
        d=np.zeros(2),
    )
    out_joints, out_weights = wrap.transfer_weights(binding, rng_like_but_fixed, weights)
    np.testing.assert_allclose(out_weights.sum(axis=1), [1.0, 1.0])
    # Row 0 has 10 distinct candidate joints: the four survivors must be
    # genuinely distinct joints (merged-then-truncated, not raw candidates).
    assert len(set(out_joints[0].tolist())) == 4
    # Row 1 binds entirely to joint 0 (every one of the 12 candidate slots
    # names joint 0): merging sums them to a single weight-1 influence on
    # joint 0, padded out to four slots by repeating that same joint at
    # weight 0 -- not four independent quarter-weight candidates.
    assert np.all(out_joints[1] == 0)
    np.testing.assert_allclose(out_weights[1], [1.0, 0.0, 0.0, 0.0])


# --------------------------------------------------------------------------
# hang_lambda
# --------------------------------------------------------------------------


def test_hang_lambda_matches_the_contract_ramp():
    lo, hi = contract.HANG_BLEND
    mid = (lo + hi) / 2.0
    d = np.array([0.0, lo, mid, hi, hi + 0.5, -mid, -0.001])

    lam = wrap.hang_lambda(d)

    expected = np.clip((np.abs(d) - lo) / (hi - lo), 0.0, 1.0)
    np.testing.assert_allclose(lam, expected, atol=1e-12)
    assert lam[0] == 0.0
    assert lam[1] == 0.0
    assert abs(lam[2] - 0.5) < 1e-12
    assert lam[3] == 1.0
    assert lam[4] == 1.0  # clamped past hi
    assert abs(lam[5] - 0.5) < 1e-12  # uses |d|


# --------------------------------------------------------------------------
# Integration: a garment built against the reference body (§4.4.1, T-GAR-13, T-GAR-15)
# --------------------------------------------------------------------------


@pytest.fixture(scope="module")
def reference_body():
    return body.build_body({"resolution": 0.03})


def _soft_piece_from_body_triangles(body_prim, F, offset_m: float, n_triangles: int = 6):
    """A tiny `soft_` piece: a handful of points offset outward along the
    normal from a few of the body's own `torso_upper` triangles.

    Picked from the middle of the region's triangle list, not the start: the
    first few triangles a region-mask scan turns up tend to sit right at the
    region's boundary/seam, where the surface parametrisation is most
    distorted and the wrap's local-frame nonlinearity (§4.4.1) is highest --
    an unrepresentative, needlessly adversarial spot for a generic "some cloth
    sits here" fixture. A handful of triangles from the interior of the region
    keeps this test about the wrap/composition rule (T-GAR-15), not about
    worst-casing the body mesh's parametrisation at its seam.
    """
    region = np.asarray(body_prim.region, dtype=np.int64)
    tri_region = garment._triangle_regions(F, region)
    torso_idx = contract.region_index("torso_upper")
    candidate_tris = np.nonzero(tri_region == torso_idx)[0]
    assert candidate_tris.size >= n_triangles
    start = candidate_tris.size // 2
    tri_ids = candidate_tris[start:start + n_triangles]

    V0 = np.asarray(body_prim.positions, dtype=np.float64)
    centroids = V0[F[tri_ids]].mean(axis=1)
    face_normals = geometry.face_normals(V0, F)[tri_ids]
    positions = centroids + offset_m * face_normals

    indices = []
    for i in range(n_triangles - 2):
        indices.append([i, i + 1, i + 2])
    indices = np.array(indices, dtype=np.int64)
    return positions, indices


def test_garment_against_reference_body_names_targets_and_matches_wrap(reference_body):
    body_doc = reference_body
    body_prim = body_doc.primitives[0]
    V0 = np.asarray(body_prim.positions, dtype=np.float64)
    F = np.asarray(body_prim.indices, dtype=np.int64)
    N0 = geometry.vertex_normals(V0, F)

    piece_positions, piece_indices = _soft_piece_from_body_triangles(body_prim, F, offset_m=0.01)

    source_doc = SimpleNamespace(
        primitives=[
            gltf.Primitive(name="soft_test", positions=piece_positions, indices=piece_indices, targets={}, material=None),
        ]
    )
    spec = {
        "contract": contract.CONTRACT_VERSION,
        "kind": "garment",
        "id": "test_soft",
        "slot": "body",
        "source": source_doc,
        "body": body_doc,
        "coverage": {},
        "hides_body": [],
        "occludes": [],
    }

    garment_doc = garment.build_garment(spec)
    garment_prim = garment_doc.primitives[0]

    # T-GAR-13: morph target names equal the body's, exactly.
    assert set(garment_prim.targets.keys()) == set(body_prim.targets.keys())
    assert set(garment_prim.targets.keys())  # the reference body has at least one key

    # An independent binding (built the same way build_garment's soft path
    # does) to compute "the wrap" for comparison.
    independent_binding = wrap.bind(piece_positions, V0, F, N0)

    # §4.4.1's key corners: the three single-key corners plus the two
    # corrective corners (mirroring body.py's own shape-key construction).
    key_corners = [(0.0, 0.0, 0.0), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), (0.0, 0.0, 1.0), (1.0, 0.0, 1.0), (0.0, 1.0, 1.0)]
    for mu, ml, le in key_corners:
        composed = morph.evaluate(garment_prim, mu, ml, le)
        v_body = morph.evaluate(body_prim, mu, ml, le)
        wrapped = wrap.evaluate(independent_binding, v_body, F)
        np.testing.assert_allclose(composed, wrapped, atol=1e-4)

    # T-GAR-15: the composition deviates from the wrap by at most 5 mm at
    # every one of the 27 channel-grid samples.
    max_dev = 0.0
    for mu, ml, le in morph.GRID27:
        composed = morph.evaluate(garment_prim, mu, ml, le)
        v_body = morph.evaluate(body_prim, mu, ml, le)
        wrapped = wrap.evaluate(independent_binding, v_body, F)
        dev = float(np.linalg.norm(composed - wrapped, axis=1).max())
        max_dev = max(max_dev, dev)
    assert max_dev < contract.COMPOSED_VS_WRAP_MAX


def test_build_garment_preserves_source_texcoords(reference_body):
    """§1.5/T-GAR-14: a source piece's UVs are the built primitive's UVs,
    row for row -- `_build_piece` never touches `P = prim.positions`'s
    vertex order, so `prim.texcoords` (same order) must come through
    untouched. A source with no texcoords at all must build to `None`, not
    an accidental zero array."""
    body_doc = reference_body
    body_prim = body_doc.primitives[0]
    F = np.asarray(body_prim.indices, dtype=np.int64)

    piece_positions, piece_indices = _soft_piece_from_body_triangles(body_prim, F, offset_m=0.01)
    k = piece_positions.shape[0]
    texcoords = np.stack([np.linspace(0.0, 1.0, k), np.linspace(1.0, 0.0, k)], axis=1)

    source_doc = SimpleNamespace(
        primitives=[
            gltf.Primitive(
                name="soft_test", positions=piece_positions, indices=piece_indices,
                targets={}, material=None, texcoords=texcoords,
            ),
        ]
    )
    spec = {
        "contract": contract.CONTRACT_VERSION,
        "kind": "garment",
        "id": "test_soft_uv",
        "slot": "body",
        "source": source_doc,
        "body": body_doc,
        "coverage": {},
        "hides_body": [],
        "occludes": [],
    }
    garment_doc = garment.build_garment(spec)
    np.testing.assert_array_equal(garment_doc.primitives[0].texcoords, texcoords)

    source_doc_no_uv = SimpleNamespace(
        primitives=[
            gltf.Primitive(name="soft_test", positions=piece_positions, indices=piece_indices, targets={}, material=None),
        ]
    )
    spec_no_uv = dict(spec, source=source_doc_no_uv)
    garment_doc_no_uv = garment.build_garment(spec_no_uv)
    assert garment_doc_no_uv.primitives[0].texcoords is None


def test_validate_garment_gar14_requires_texcoords_under_a_texture(reference_body):
    """Confirms `validate_garment`'s own T-GAR-14 goes through the same
    `_gar14` helper as `validate_prop`'s (task 3): a textured piece without
    UVs fails, the same piece with UVs passes."""
    body_doc = reference_body
    body_prim = body_doc.primitives[0]
    F = np.asarray(body_prim.indices, dtype=np.int64)
    piece_positions, piece_indices = _soft_piece_from_body_triangles(body_prim, F, offset_m=0.01)
    k = piece_positions.shape[0]
    texcoords = np.stack([np.linspace(0.0, 1.0, k), np.linspace(1.0, 0.0, k)], axis=1)

    textured_material = {
        "baseColorFactor": (1.0, 1.0, 1.0, 1.0),
        "metallicFactor": 0.0,
        "roughnessFactor": 0.8,
        "baseColorTexture": render.encode_png(np.full((4, 4, 4), 200, dtype=np.uint8)),
        "metallicRoughnessTexture": None,
        "normalTexture": None,
    }

    def _gar14_finding(texcoords_value):
        source_doc = SimpleNamespace(
            primitives=[
                gltf.Primitive(
                    name="soft_test", positions=piece_positions, indices=piece_indices,
                    targets={}, material="cloth", texcoords=texcoords_value,
                ),
            ],
            materials={"cloth": textured_material},
            extras={},
        )
        spec = {
            "contract": contract.CONTRACT_VERSION,
            "kind": "garment",
            "id": "test_soft_uv_gar14",
            "slot": "body",
            "source": source_doc,
            "body": body_doc,
            "coverage": {},
            "hides_body": [],
            "occludes": [],
        }
        garment_doc = garment.build_garment(spec)
        findings = validate.validate_garment(garment_doc, body_doc=body_doc, spec=spec, source_doc=source_doc, run_anm07=False)
        return next(f for f in findings if f.id == "T-GAR-14")

    assert _gar14_finding(None).ok is False
    assert _gar14_finding(texcoords).ok is True


# --------------------------------------------------------------------------
# _piece_key_targets (§3.4.6): the corrective residual is taken at the key's
# own corner, not at (1, 1, 1) -- a piece confined to torso_upper can't tell
# the difference (ml never moves it there), so this uses a torso_lower piece
# where ir_mass_lower_x_lean's `ml` term genuinely changes the body.
# --------------------------------------------------------------------------


def test_upper_x_lean_corrective_residual_uses_ml_zero_at_its_own_corner(reference_body):
    body_doc = reference_body
    body_prim = body_doc.primitives[0]
    V0 = np.asarray(body_prim.positions, dtype=np.float64)
    F = np.asarray(body_prim.indices, dtype=np.int64)
    N0 = geometry.vertex_normals(V0, F)

    positions, indices = _piece_from_body_region(body_prim, F, "torso_lower", offset_m=0.01)
    binding = wrap.bind(positions, V0, F, N0)
    wrap_at = lambda v: wrap.evaluate(binding, v, F)  # noqa: E731

    p0, targets = garment._piece_key_targets(wrap_at, V0, body_prim, ["ir_mass_upper_x_lean"])
    actual = targets["ir_mass_upper_x_lean"]

    def residual_at(mu, ml, le):
        v_corner = morph.evaluate(body_prim, mu, ml, le)
        g_corner = wrap_at(v_corner)
        g_linear = morph.evaluate(SimpleNamespace(positions=p0, targets={}), mu, ml, le)
        return g_corner - g_linear

    correct = residual_at(1.0, 0.0, 1.0)  # garment.py's own (mu, ml, le) = (1, 0, 1)
    wrong = residual_at(1.0, 1.0, 1.0)  # the mutant's (1, 1, 1)

    # ml genuinely moves a torso_lower piece: the two corners must differ by
    # a real amount, or this test could pass by coincidence.
    assert float(np.abs(correct - wrong).max()) > 1e-4

    np.testing.assert_allclose(actual, correct, atol=1e-9)
    assert not np.allclose(actual, wrong, atol=1e-6)


# --------------------------------------------------------------------------
# transmission (§4.7): the legs slot's mirrored thigh_R loop, and the two
# concealment extremes -- a soft piece that fully hides a region still
# transmits its growth, a translate-only rigid plate that hides a region does
# not.
# --------------------------------------------------------------------------


def _piece_from_body_region(body_prim, F, region_id: str, offset_m: float):
    """A synthetic piece covering all of the body's own `region_id` triangles,
    offset outward along the vertex normal -- a stand-in for a full-coverage
    garment piece over that region, built from the body's own topology so it
    is guaranteed to cross the region's measurement loop."""
    region = np.asarray(body_prim.region, dtype=np.int64)
    tri_region = garment._triangle_regions(F, region)
    tri_ids = np.nonzero(tri_region == contract.region_index(region_id))[0]
    assert tri_ids.size > 0

    V0 = np.asarray(body_prim.positions, dtype=np.float64)
    N0 = geometry.vertex_normals(V0, F)
    verts_used = np.unique(F[tri_ids])
    remap = -np.ones(V0.shape[0], dtype=np.int64)
    remap[verts_used] = np.arange(verts_used.shape[0])
    positions = V0[verts_used] + offset_m * N0[verts_used]
    indices = remap[F[tri_ids]]
    return positions, indices


def test_transmission_legs_slot_resolves_the_mirrored_thigh_r_loop(reference_body):
    # T-GAR-12 (garment.py:40-43's `thigh_R` entry): before the fix this
    # raised StopIteration for every `legs`-slot garment because `thigh_R` is
    # absent from `contract.LOOPS` (only the left-side loops are tabled,
    # §2.13: "Right-side loops mirror the left").
    spec = {
        "contract": contract.CONTRACT_VERSION,
        "kind": "garment",
        "id": "test_legs_empty",
        "slot": "legs",
        "source": SimpleNamespace(primitives=[]),
        "body": reference_body,
        "coverage": {},
        "hides_body": [],
        "occludes": [],
    }
    garment_doc = garment.build_garment(spec)
    # A garment with no triangle in either loop's region: §4.7's W_worn ==
    # W_body identically, so T == 1.0 exactly.
    assert garment_doc.extras["ironroad"]["transmission"] == pytest.approx(1.0)


def test_loop_by_id_mirrors_the_right_side_loop_fields():
    left = garment._loop_by_id("thigh_L")
    right = garment._loop_by_id("thigh_R")
    assert right.id == "thigh_R"
    assert right.region == "thigh_R"
    assert right.joint == "upper_leg_R"
    assert right.kind == left.kind
    assert right.offset == left.offset
    assert right.axes == left.axes

    with pytest.raises(KeyError):
        garment._loop_by_id("not_a_real_loop")


def test_transmission_soft_piece_hiding_a_region_still_transmits_its_growth(reference_body):
    body_doc = reference_body
    body_prim = body_doc.primitives[0]
    F = np.asarray(body_prim.indices, dtype=np.int64)
    positions, indices = _piece_from_body_region(body_prim, F, "torso_upper", offset_m=0.01)

    spec = {
        "contract": contract.CONTRACT_VERSION,
        "kind": "garment",
        "id": "test_soft_full_hide",
        "slot": "body",
        "source": SimpleNamespace(
            primitives=[gltf.Primitive(name="soft_shell", positions=positions, indices=indices, targets={}, material=None)]
        ),
        "body": body_doc,
        "coverage": {"torso_upper": "full"},
        "hides_body": ["torso_upper"],
        "occludes": [],
    }
    garment_doc = garment.build_garment(spec)
    # The whole region is hidden, but a soft piece tracks the body's growth
    # 1:1 (§4.4.1), so it still transmits the chest loop's growth almost
    # exactly -- "cloth on a soft piece transmits close to 1.0 by construction".
    assert garment_doc.extras["ironroad"]["transmission"] > 0.9


def test_transmission_legs_uses_ml_not_mu_for_the_thigh_loops_c_max(reference_body):
    # An actual soft thigh_L piece (unlike the empty-source test above, whose
    # loops both hit §4.7's "no triangle in the region" clause and so never
    # exercise any channel at all): with a real garment triangle in the
    # region, the ratio's denominator is driven by the loop's declared
    # channel. Swapping ml for mu (garment.py:42's mass channel entry) makes
    # `mu` -- which barely moves the thigh -- drive a near-zero denominator,
    # which the code's own divide-by-zero guard maps to a *coincidentally
    # perfect* T = 1.0, silently hiding the defect unless a piece that
    # actually occupies the region is present.
    body_doc = reference_body
    body_prim = body_doc.primitives[0]
    F = np.asarray(body_prim.indices, dtype=np.int64)
    positions, indices = _piece_from_body_region(body_prim, F, "thigh_L", offset_m=0.01)

    spec = {
        "contract": contract.CONTRACT_VERSION,
        "kind": "garment",
        "id": "test_legs_thigh",
        "slot": "legs",
        "source": SimpleNamespace(
            primitives=[gltf.Primitive(name="soft_thigh", positions=positions, indices=indices, targets={}, material=None)]
        ),
        "body": body_doc,
        "coverage": {},
        "hides_body": [],
        "occludes": [],
    }
    correct = garment.build_garment(spec).extras["ironroad"]["transmission"]

    orig = garment._TRANSMISSION_LOOPS["legs"]
    try:
        loop_ids, _c_max = orig
        garment._TRANSMISSION_LOOPS["legs"] = (loop_ids, (1.0, 0.0, 0.0))  # mu instead of ml
        mutant = garment.build_garment(spec).extras["ironroad"]["transmission"]
    finally:
        garment._TRANSMISSION_LOOPS["legs"] = orig

    assert correct < 0.999  # a real, non-trivial ratio (soft cloth, close to but not exactly 1)
    assert mutant == pytest.approx(1.0)  # mu's near-zero denominator falls into the ratio-undefined guard
    assert not np.isclose(correct, mutant)


def test_transmission_translate_only_plate_hiding_a_region_scores_near_zero(reference_body):
    body_doc = reference_body
    body_prim = body_doc.primitives[0]
    F = np.asarray(body_prim.indices, dtype=np.int64)
    positions, indices = _piece_from_body_region(body_prim, F, "torso_upper", offset_m=0.02)

    spec = {
        "contract": contract.CONTRACT_VERSION,
        "kind": "garment",
        "id": "test_rigid_full_hide",
        "slot": "body",
        "source": SimpleNamespace(
            primitives=[gltf.Primitive(name="rigid_plate", positions=positions, indices=indices, targets={}, material=None)]
        ),
        "body": body_doc,
        "coverage": {"torso_upper": "full"},
        "hides_body": ["torso_upper"],
        "occludes": [],
        "pieces": {"rigid_plate": {"fit": "translate", "anchor": "spine_03"}},
    }
    garment_doc = garment.build_garment(spec)
    # A translate-only rigid plate does not grow at all with the body: it
    # hides the entire chest-loop region and transmits essentially none of
    # its growth -- "a translate-only plate over a hidden torso scores 0 and
    # is rejected" (T-GAR-12).
    assert garment_doc.extras["ironroad"]["transmission"] < 0.15


# --------------------------------------------------------------------------
# build_prop (§4.8): attaches its socket; rejects a skinned or morphed source
# --------------------------------------------------------------------------


def _prop_source(positions, indices, targets=None, joints=None, weights=None, texcoords=None):
    return SimpleNamespace(
        primitives=[
            gltf.Primitive(
                name="prop_piece",
                positions=np.asarray(positions, dtype=np.float64),
                indices=np.asarray(indices, dtype=np.int64),
                targets=targets or {},
                joints=joints,
                weights=weights,
                material=None,
                texcoords=None if texcoords is None else np.asarray(texcoords, dtype=np.float64),
            )
        ],
        materials={},
    )


def test_build_prop_attaches_its_slot_socket_in_world_space():
    # §4.8/§2.6: the source is authored in the socket's local frame (socket
    # at the origin); the build attaches it, so the written primitive's
    # positions must land in world space per `gltf.Primitive` (T-ENV-02 reads
    # `positions` directly, as does render.py) -- not pass the local-frame
    # coordinates through untouched, which would leave the mesh sitting at
    # the canonical origin instead of at the socket.
    positions = np.array([[0.0, 0.0, 0.0], [0.05, 0.0, 0.0], [0.0, 0.20, 0.0]])
    indices = np.array([[0, 1, 2]], dtype=np.int64)
    source = _prop_source(positions, indices)

    spec = {"contract": contract.CONTRACT_VERSION, "kind": "prop", "id": "test_spear", "slot": "weapon", "source": source}
    doc = garment.build_prop(spec)

    assert len(doc.sockets) == 1
    assert doc.sockets[0].name == "socket_weapon"
    assert doc.extras["ironroad"]["socket"] == "socket_weapon"

    # socket_weapon's axes are the canonical axes (§2.6: "its axes are the
    # canonical axes"), so the world transform is a pure translation by the
    # socket's position -- easy to check by hand, and still a real assertion
    # that the transform ran (a passthrough would fail this).
    socket = next(s for s in contract.SOCKETS if s.name == "socket_weapon")
    expected = np.asarray(socket.position, dtype=np.float64) + positions
    np.testing.assert_allclose(doc.primitives[0].positions, expected, atol=1e-12)

    # A conforming spear tip at local y=0.95 must clear the render volume's
    # y >= -0.05 floor (§1.6, T-ENV-02) once attached -- this is exactly the
    # scenario the un-attached build broke (§2.8's weapon envelope reaches
    # y=-0.30 in socket-local space, which is below the floor only if never
    # translated up to the hand).
    assert doc.primitives[0].positions[:, 1].min() >= -0.05

    # The socket-local bounds survive under extras for a socket-space
    # envelope check (T-PRP-01) that can no longer read them off `positions`.
    local_bounds = doc.extras["ironroad"]["socket_local_bounds"]
    np.testing.assert_allclose(local_bounds, [[0.0, 0.05], [0.0, 0.20], [0.0, 0.0]])


def test_build_prop_attaches_its_slot_socket_applies_the_socket_rotation():
    # socket_shield's axes are not the canonical axes (§2.6), so a prop
    # attached there must be rotated, not just translated -- this is the
    # case a fix that only adds the socket's position (without rotating)
    # would get wrong.
    positions = np.array([[0.0, 0.0, 0.0], [0.1, 0.0, 0.0], [0.0, 0.1, 0.0]])
    indices = np.array([[0, 1, 2]], dtype=np.int64)
    normals = np.array([[0.0, 0.0, 1.0], [0.0, 0.0, 1.0], [0.0, 0.0, 1.0]])
    source = SimpleNamespace(
        primitives=[
            gltf.Primitive(
                name="prop_piece", positions=positions, indices=indices,
                normals=normals, targets={}, material=None,
            )
        ],
        materials={},
    )

    spec = {"contract": contract.CONTRACT_VERSION, "kind": "prop", "id": "test_shield", "slot": "shield", "source": source}
    doc = garment.build_prop(spec)

    socket = next(s for s in contract.SOCKETS if s.name == "socket_shield")
    rotation = contract.socket_rotation("socket_shield")
    expected_positions = np.asarray(socket.position, dtype=np.float64) + mathutil.rotate(rotation, positions)
    expected_normals = mathutil.rotate(rotation, normals)

    np.testing.assert_allclose(doc.primitives[0].positions, expected_positions, atol=1e-12)
    np.testing.assert_allclose(doc.primitives[0].normals, expected_normals, atol=1e-12)
    # Guard against the exact defect of a translate-only fix: the rotation is
    # not the identity here, so a rotation-less transform would disagree.
    assert not np.allclose(doc.primitives[0].positions, np.asarray(socket.position) + positions)


def test_build_prop_attaches_its_camp_prop_socket():
    positions = np.array([[0.0, 0.0, 0.0], [0.05, 0.0, 0.0], [0.0, 0.10, 0.0]])
    indices = np.array([[0, 1, 2]], dtype=np.int64)
    source = _prop_source(positions, indices)

    spec = {"contract": contract.CONTRACT_VERSION, "kind": "prop", "id": "test_bedroll", "camp_prop": "bedroll", "source": source}
    doc = garment.build_prop(spec)

    assert doc.sockets[0].name == "socket_bedroll"
    assert doc.extras["ironroad"]["socket"] == "socket_bedroll"


def test_build_prop_preserves_source_texcoords():
    # §4.8: positions are rotated/translated into the socket frame; texcoords
    # are not -- they must equal the source's exactly while positions move.
    positions = np.array([[0.0, 0.0, 0.0], [0.05, 0.0, 0.0], [0.0, 0.20, 0.0]])
    indices = np.array([[0, 1, 2]], dtype=np.int64)
    texcoords = np.array([[0.0, 0.0], [1.0, 0.0], [0.0, 1.0]], dtype=np.float64)
    source = _prop_source(positions, indices, texcoords=texcoords)

    spec = {"contract": contract.CONTRACT_VERSION, "kind": "prop", "id": "test_spear", "slot": "weapon", "source": source}
    doc = garment.build_prop(spec)

    socket = next(s for s in contract.SOCKETS if s.name == "socket_weapon")
    expected_positions = np.asarray(socket.position, dtype=np.float64) + positions
    np.testing.assert_allclose(doc.primitives[0].positions, expected_positions, atol=1e-12)
    np.testing.assert_array_equal(doc.primitives[0].texcoords, texcoords)


def test_build_prop_rejects_morph_targets():
    positions = np.array([[0.0, 0.0, 0.0], [0.05, 0.0, 0.0], [0.0, 0.10, 0.0]])
    indices = np.array([[0, 1, 2]], dtype=np.int64)
    source = _prop_source(positions, indices, targets={"ir_lean": np.zeros_like(positions)})

    spec = {"contract": contract.CONTRACT_VERSION, "kind": "prop", "id": "test_bad", "slot": "shield", "source": source}
    with pytest.raises(ValueError, match="morph targets"):
        garment.build_prop(spec)


def test_build_prop_rejects_a_skin():
    positions = np.array([[0.0, 0.0, 0.0], [0.05, 0.0, 0.0], [0.0, 0.10, 0.0]])
    indices = np.array([[0, 1, 2]], dtype=np.int64)
    source = _prop_source(
        positions, indices,
        joints=np.zeros((3, 4), dtype=np.int64),
        weights=np.tile([1.0, 0.0, 0.0, 0.0], (3, 1)),
    )

    spec = {"contract": contract.CONTRACT_VERSION, "kind": "prop", "id": "test_bad", "slot": "shield", "source": source}
    with pytest.raises(ValueError, match="skin"):
        garment.build_prop(spec)


# --------------------------------------------------------------------------
# bind: the signed offset `d`'s sign and magnitude (§4.4.1)
# --------------------------------------------------------------------------


def test_bind_offset_d_matches_the_analytic_shell_offset_with_correct_sign():
    V0, F = _flat_patch()  # flat in the xz plane, outward winding +Y
    N0 = geometry.vertex_normals(V0, F)

    above = np.array([[0.5, 0.03, 0.5], [1.2, 0.07, 0.9]])
    below = np.array([[0.5, -0.02, 0.5], [1.2, -0.05, 0.9]])

    b_above = wrap.bind(above, V0, F, N0)
    b_below = wrap.bind(below, V0, F, N0)

    # d = (v - q).n(q); on this flat patch n is exactly +Y everywhere, so d
    # equals the point's own y coordinate exactly.
    np.testing.assert_allclose(b_above.d, above[:, 1], atol=1e-9)
    np.testing.assert_allclose(b_below.d, below[:, 1], atol=1e-9)
    assert np.all(b_above.d > 0.0)
    assert np.all(b_below.d < 0.0)


# --------------------------------------------------------------------------
# measure_coverage / hidden_vertex_set (§4.5, §4.6): a hemispherical cap
# --------------------------------------------------------------------------


def _hemisphere_body():
    """A unit icosphere split into two synthetic §2.7 regions separated by a
    clear gap band (`|y| < 0.3` belongs to neither): `head` (`y >= 0.3`) and
    `neck` (`y <= -0.3`). The gap keeps ray-hit boundary noise at the
    triangulated equator out of both regions' measurement."""
    V0, F0 = _icosphere(3)
    region = np.full(V0.shape[0], contract.region_index("torso_upper"), dtype=np.int64)
    region[V0[:, 1] >= 0.3] = contract.region_index("head")
    region[V0[:, 1] <= -0.3] = contract.region_index("neck")
    body_prim = SimpleNamespace(positions=V0, indices=F0, region=region, targets={})
    return SimpleNamespace(primitives=[body_prim]), V0, F0, region


def test_measure_coverage_covers_one_hemisphere_and_misses_the_other():
    body_doc, V0, F0, region = _hemisphere_body()
    # A shell over the upper cap only, with margin past the `head` boundary
    # (0.15 < 0.3) so its edge doesn't graze the region boundary.
    upper_mask = np.all(V0[F0][:, :, 1] >= 0.15, axis=1)
    gV = V0 * 1.05
    gF = F0[upper_mask]

    coverage = garment.measure_coverage(body_doc, gV, gF)

    assert coverage["head"] == pytest.approx(1.0)
    assert coverage["neck"] == 0.0


def test_hidden_vertex_set_is_exactly_the_declared_regions_hit_set():
    body_doc, V0, F0, region = _hemisphere_body()
    gV = V0 * 1.05
    gF = F0  # full-sphere shell: covers both hemispheres

    hidden = garment.hidden_vertex_set(body_doc, gV, gF, ["head"])
    head_idx = set(np.nonzero(region == contract.region_index("head"))[0].tolist())
    neck_idx = set(np.nonzero(region == contract.region_index("neck"))[0].tolist())

    assert hidden.size > 0
    assert set(hidden.tolist()) <= head_idx
    assert not (set(hidden.tolist()) & neck_idx)

    assert garment.hidden_vertex_set(body_doc, gV, gF, []).shape == (0,)


def test_measure_coverage_drops_once_the_shell_stands_off_past_the_ray_max():
    # §4.5's ray only counts a hit within COVERAGE_RAY_MAX (0.15 m). A shell
    # well inside that reads full coverage; the same shell moved out past it
    # reads none -- this is the exact bound the "unbounded ray length" mutant
    # (COVERAGE_RAY_MAX -> a huge value) erases.
    body_doc, V0, F0, region = _hemisphere_body()
    upper_mask = np.all(V0[F0][:, :, 1] >= 0.15, axis=1)
    gF = F0[upper_mask]

    assert contract.COVERAGE_RAY_MAX == pytest.approx(0.15)

    close = garment.measure_coverage(body_doc, V0 * 1.05, gF)  # 0.05 m standoff
    far = garment.measure_coverage(body_doc, V0 * 1.20, gF)  # 0.20 m standoff

    assert close["head"] == pytest.approx(1.0)
    assert far["head"] == pytest.approx(0.0)


# --------------------------------------------------------------------------
# clearance_at (§4.6): a region that grows past a fixed-size garment reports
# negative clearance
# --------------------------------------------------------------------------


def test_clearance_at_reports_negative_once_the_body_grows_past_the_garment():
    V0, F0 = _icosphere(2)
    region = np.zeros(V0.shape[0], dtype=np.int64)  # every vertex "head" (region 0)
    # A key that grows the body radially by up to 30% at mu=1; §2.4's
    # `ir_mass_upper` weight is exactly `mu` (no `_h` companion present).
    body_prim = SimpleNamespace(positions=V0, indices=F0, region=region, targets={"ir_mass_upper": 0.3 * V0})
    body_doc = SimpleNamespace(primitives=[body_prim])

    garment_prim = SimpleNamespace(positions=V0 * 1.05, indices=F0, targets={}, region=None)
    garment_doc = SimpleNamespace(primitives=[garment_prim])

    gV0, gF0 = garment._concat_primitives(garment_doc.primitives, lambda p: p.positions)
    hits = garment.clearance_hits(body_doc, gV0, gF0, ["head"])
    assert hits["body_vertex"].shape[0] > 0

    # At channel zero the garment (radius 1.05) clears the body (radius 1).
    result_0 = garment.clearance_at(body_doc, garment_doc, hits, 0.0, 0.0, 0.0)
    assert result_0["head"] > 0.0

    # At mu=1 the body has grown to radius 1.3, well past the fixed 1.05
    # garment: the tracked hits now report negative (penetrating) clearance.
    result_1 = garment.clearance_at(body_doc, garment_doc, hits, 1.0, 0.0, 0.0)
    assert result_1["head"] < -0.1


# --------------------------------------------------------------------------
# _build_piece's hang blend (§4.4.3/§4.4.4, garment.py): the chain joint must
# be MERGED into an already-present soft influence, not appended as a 5th
# independent candidate (the same defect, and the same fix, as
# wrap.transfer_weights above).
# --------------------------------------------------------------------------


def test_hang_piece_merges_the_chain_joint_into_a_matching_soft_influence(reference_body):
    skeleton = reference_body.skeleton

    V0 = np.array([[0.0, 0.0, 0.0], [1.0, 0.0, 0.0], [0.0, 0.0, 1.0], [1.0, 0.0, 1.0]])
    F0 = np.array([[0, 1, 2], [1, 3, 2]], dtype=np.int64)
    N0 = geometry.vertex_normals(V0, F0)
    # d = 0.11 along the patch's own +Y normal -> HANG_BLEND (0.060, 0.160)
    # puts lambda at exactly 0.5: both the soft and the chain-affine terms
    # contribute, so a merge failure would actually change the numbers (a
    # saturated lambda of 0 or 1 would hide it).
    P = np.array([[0.4, 0.11, 0.4]])
    Fp = np.zeros((0, 3), dtype=np.int64)

    cape_03 = contract.joint_index("cape_03")
    body_joints = np.array([[cape_03, 1, 2, 3], [4, 5, 6, 7], [8, 9, 10, 11], [12, 13, 14, 15]], dtype=np.int64)
    body_weights = np.array(
        [[0.90, 0.05, 0.03, 0.02], [0.4, 0.3, 0.2, 0.1], [0.4, 0.3, 0.2, 0.1], [0.4, 0.3, 0.2, 0.1]]
    )
    body_tri_region = np.zeros(F0.shape[0], dtype=np.int64)
    body_prim = SimpleNamespace(positions=V0, targets={})

    # The piece sits over triangle 0 (vertices 0,1,2), whose corner 0 carries
    # a strong `cape_03` influence -- and `cape_03` is also the nearest drape
    # segment to `P` (verified below), so the chain joint names a body joint
    # that is already one of the soft candidates.
    chain_idx = garment._chain_joint_indices(P, skeleton)
    assert skeleton.names[int(chain_idx[0])] == "cape_03"

    prim = gltf.Primitive(name="hang_test", positions=P, indices=Fp, targets={}, material=None)
    out_prim, _record, _p0 = garment._build_piece(
        "hang_test", prim, {"anchor": "spine_03"}, V0, F0, N0, body_tri_region,
        body_joints, body_weights, body_prim, skeleton, [],
    )

    joints_row = out_prim.joints[0].tolist()
    weights_row = out_prim.weights[0]

    # The defect: appending the chain joint unconditionally produces a FIVE-
    # candidate list with `cape_03` twice (its soft weight, and lambda), so
    # truncating to four keeps both `cape_03` slots and drops a real 4th
    # soft influence. The fix merges them into one slot before truncating.
    assert len(set(joints_row)) == 4, f"duplicate joint slipped through unmerged: {joints_row}"
    np.testing.assert_allclose(weights_row.sum(), 1.0, atol=1e-9)

    cape_03_weight = float(weights_row[joints_row.index(cape_03)])
    # Merged weight = lambda (0.5) + cape_03's own soft contribution scaled by
    # (1 - lambda), renormalised over the four surviving influences -- not
    # lambda alone (which is what an unmerged append would have left in the
    # appended slot while stranding the soft contribution in a separate,
    # truncated-away one).
    assert cape_03_weight > 0.5


# --------------------------------------------------------------------------
# _build_piece's hang blend, POSITION (§4.4.3, garment.py): `v(c) = (1 -
# lambda)*v_soft(c) + lambda*v_affine(c)` -- pinned independently of
# `garment.py`'s own implementation, so swapping lambda and (1 - lambda)
# there is caught even though it leaves every other test in this suite
# (including the skin-weight-only merge test above) green.
#
# Uses a flat synthetic patch (not the reference body) so every binding
# distance is exact by construction: a point offset (x, d, z) along the
# patch's own +Y normal, with x/z inside the patch's interior, binds with
# `binding.d == d` exactly -- no risk of the closest-point search picking an
# unintended triangle the way a large offset from a curved real body surface
# could. The skeleton is likewise built directly from `contract.JOINTS`
# (world-space rest positions are contract-fixed) rather than through
# `body.build_body`, so this test exercises only wrap.py/garment.py and does
# not depend on Task 6's body-building pipeline.
# --------------------------------------------------------------------------


def _contract_skeleton():
    names = [j.name for j in contract.JOINTS]
    parents = [names.index(j.parent) if j.parent is not None else -1 for j in contract.JOINTS]
    rest_positions = np.array([j.position for j in contract.JOINTS], dtype=np.float64)
    rest_rotations = np.zeros((len(names), 4), dtype=np.float64)
    rest_rotations[:, 3] = 1.0  # identity quaternion, xyzw
    return gltf.Skeleton(names=names, parents=parents, rest_positions=rest_positions, rest_rotations=rest_rotations)


def test_hang_piece_pins_the_position_blend_direction():
    skeleton = _contract_skeleton()
    V0, F0 = _flat_patch()
    N0 = geometry.vertex_normals(V0, F0)

    # 4 collar points at z=0 (d = 0.01 <= HANG_BLEND lo=0.060 -> lambda == 0)
    # and 4 hem points at z=2 (d = 0.25 > HANG_BLEND hi=0.160 -> lambda ==
    # 1). Each x sits exactly on a boundary edge of `_flat_patch`'s
    # triangulation (0-1, 1-2 at z=0; 6-7, 7-8 at z=2), so each point's
    # barycentric weight on the interior (z=1) vertex is exactly zero and
    # every collar/hem point binds ONLY to its own row's two vertices.
    collar_xs = np.array([0.3, 0.7, 1.3, 1.7])
    hem_xs = np.array([0.3, 0.7, 1.3, 1.7])
    collar = np.column_stack([collar_xs, np.full(4, 0.01), np.full(4, 0.0)])
    hem = np.column_stack([hem_xs, np.full(4, 0.25), np.full(4, 2.0)])
    P = np.concatenate([collar, hem], axis=0)
    Fp = np.zeros((0, 3), dtype=np.int64)

    # A synthetic body shape key that moves ONLY the z=0 row (vertices 0, 1,
    # 2), leaving z=1 and z=2 untouched: the collar (bound to z=0) sees a
    # real x-scale under the soft wrap, while the hem (bound to z=2, whose
    # underlying vertices never move) does not. A single global affine
    # delta would make the collar's rigid fit an exact predictor everywhere
    # -- indistinguishable from the correct blend even under a lambda swap
    # -- so this shape confines the "real" deformation to the collar's own
    # row, leaving the hem's `v_soft` and `v_affine` to disagree exactly as
    # the contract intends (the collar fit rigidly carries the hem, which
    # never itself moved).
    delta = np.zeros_like(V0)
    delta[:, 0] = 0.3 * (V0[:, 0] - 1.0)
    delta[3:, 0] = 0.0  # only the z=0 row (indices 0, 1, 2) keeps the shift
    body_prim = SimpleNamespace(targets={"ir_mass_upper": delta})
    body_tri_region = np.zeros(F0.shape[0], dtype=np.int64)

    prim = gltf.Primitive(name="hang_cape", positions=P, indices=Fp, targets={}, material=None)
    out_prim, _record, p0 = garment._build_piece(
        "hang_cape", prim, {"anchor": "spine_03"}, V0, F0, N0, body_tri_region,
        None, None, body_prim, skeleton, ["ir_mass_upper"],
    )

    # Independent re-derivation of §4.4.3, from the same primitives, entirely
    # apart from garment.py's own `wrap_at` closure.
    binding = wrap.bind(P, V0, F0, N0)
    lam = wrap.hang_lambda(binding.d)
    lambda0 = lam <= 0.0
    assert np.all(lambda0[:4]) and not np.any(lambda0[4:]), "fixture must give exact lambda=0/1 groups"
    np.testing.assert_allclose(lam[:4], 0.0)
    np.testing.assert_allclose(lam[4:], 1.0)

    anchor_pos = garment._joint_position(skeleton, "spine_03")
    contact_rest = P[lambda0]

    def expected_wrap_at(v):
        v_soft = wrap.evaluate(binding, v, F0)
        contact_target = v_soft[lambda0]
        scale, translation, _held = wrap.rigid_fit(contact_rest, contact_target, anchor_pos, "scale_x")
        v_affine = wrap.apply_fit(P, anchor_pos, scale, translation)
        expected = (1.0 - lam)[:, None] * v_soft + lam[:, None] * v_affine
        return expected, v_soft, v_affine

    expected_p0, v_soft_0, _v_affine_0 = expected_wrap_at(V0)
    v_k = V0 + delta
    expected_pk, v_soft_k, v_affine_k = expected_wrap_at(v_k)

    np.testing.assert_allclose(p0, expected_p0, atol=1e-9)

    composed = morph.evaluate(out_prim, 1.0, 0.0, 0.0)
    np.testing.assert_allclose(composed, expected_pk, atol=1e-9)
    np.testing.assert_allclose(
        out_prim.targets["ir_mass_upper"], expected_pk - expected_p0, atol=1e-9
    )

    # Collar (lambda=0) rows are pure soft wrap; hem (lambda=1) rows are the
    # affine fit and must NOT collapse onto the soft wrap -- otherwise a
    # lambda/1-lambda swap (or a "just return v_soft" stub) would pass
    # unnoticed. The reference distances above are >100mm apart in
    # `expected_pk`, well past this 20mm floor.
    np.testing.assert_allclose(expected_pk[:4], v_soft_k[:4], atol=1e-9)
    hem_vs_soft = np.linalg.norm(expected_pk[4:] - v_soft_k[4:], axis=1)
    assert np.all(hem_vs_soft > 0.02), f"hem points barely differ from v_soft: {hem_vs_soft}"
    hem_vs_affine = np.linalg.norm(expected_pk[4:] - v_affine_k[4:], axis=1)
    np.testing.assert_allclose(hem_vs_affine, 0.0, atol=1e-9)
