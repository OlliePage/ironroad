"""Unit tests for ironroad_character.mathutil: quaternion identities,
quantisation and canonical_json's float rejection.
"""

from __future__ import annotations

import math
import re

import numpy as np
import pytest

from ironroad_character import mathutil


# --------------------------------------------------------------------------
# quantize
# --------------------------------------------------------------------------


def test_quantize_half_away_from_zero():
    # quantum = 1.0 so x / quantum is exactly representable in binary at the
    # tie points, isolating the rounding rule from floating-point noise.
    x = np.array([2.5, -2.5, 0.4, 0.6, -0.4, -0.6, 0.0])
    got = mathutil.quantize(x, quantum=1.0)
    expected = np.array([3.0, -3.0, 0.0, 1.0, 0.0, -1.0, 0.0])
    np.testing.assert_allclose(got, expected, atol=1e-12)


def test_quantize_at_the_0_1mm_step():
    # Values a whole number of 0.1 mm steps away from a tie, so the division
    # by the (non-power-of-two) 0.1 mm quantum stays unambiguous.
    x = np.array([0.00035, -0.00035, 0.00005, -0.00005])
    got = mathutil.quantize(x, quantum=1e-4)
    expected = np.array([0.0004, -0.0004, 0.0001, -0.0001])
    np.testing.assert_allclose(got, expected, atol=1e-9)


def test_quantize_at_real_quantum_ties():
    # §1.5's formula is sign(x) * floor(|x| * 10000 + 0.5) / 10000. At the
    # real (non-power-of-two) 0.1 mm quantum, dividing by the quantum instead
    # of multiplying by its reciprocal picks the WRONG multiple at exact tie
    # points due to float rounding (e.g. 0.00245 -> 0.0024 instead of
    # 0.0025) -- a whole-quantum error, not last-bit noise.
    x = np.array([0.00245, -0.00245, 0.00295, 0.00405])
    got = mathutil.quantize(x, quantum=1e-4)
    expected = np.array([0.0025, -0.0025, 0.0030, 0.0041])
    np.testing.assert_allclose(got, expected, atol=1e-12)


def test_quantize_returns_float64():
    got = mathutil.quantize(np.array([1, 2, 3], dtype=np.int64), quantum=1e-4)
    assert got.dtype == np.float64


def test_quantize_default_quantum_is_one_tenth_mm():
    # 0.1 mm = 1e-4 m (§1.5).
    got = mathutil.quantize(np.array([0.00012345]))
    np.testing.assert_allclose(got, [0.0001], atol=1e-12)


# --------------------------------------------------------------------------
# quaternion identities
# --------------------------------------------------------------------------


def test_q_identity_is_identity_rotation():
    q = mathutil.q_identity()
    v = np.array([0.3, -0.5, 0.7])
    np.testing.assert_allclose(mathutil.rotate(q, v), v, atol=1e-12)


def test_q_mul_with_identity_is_noop():
    q = mathutil.q_from_axis_angle(np.array([0.0, 1.0, 0.0]), 37.0)
    i = mathutil.q_identity()
    np.testing.assert_allclose(mathutil.q_mul(q, i), q, atol=1e-12)
    np.testing.assert_allclose(mathutil.q_mul(i, q), q, atol=1e-12)


def test_q_conj_is_inverse_of_unit_quaternion():
    q = mathutil.q_from_axis_angle(np.array([1.0, 2.0, 3.0]), 61.0)
    result = mathutil.q_mul(q, mathutil.q_conj(q))
    np.testing.assert_allclose(result, mathutil.q_identity(), atol=1e-10)


def test_q_normalize_produces_unit_length():
    q = np.array([1.0, 2.0, 3.0, 4.0])
    n = mathutil.q_normalize(q)
    assert math.isclose(float(np.linalg.norm(n)), 1.0, abs_tol=1e-12)


def test_q_normalize_forces_w_non_negative():
    # §1.1/§8.1: quaternions are stored with scalar part w >= 0.
    n = mathutil.q_normalize(np.array([0.0, 0.0, 0.0, -1.0]))
    assert n[3] >= 0.0
    np.testing.assert_allclose(n, [0.0, 0.0, 0.0, 1.0], atol=1e-12)

    n = mathutil.q_normalize(np.array([1.0, 2.0, 3.0, -4.0]))
    assert n[3] >= 0.0

    q = mathutil.q_from_axis_angle(np.array([0.0, 0.0, 1.0]), 200.0)
    n = mathutil.q_normalize(q)
    assert n[3] >= 0.0


def test_q_normalize_sign_flip_preserves_the_rotation():
    # q and -q represent the same rotation, so flipping the sign to canonicalise
    # w >= 0 must not change what the quaternion does to a vector.
    q = mathutil.q_from_axis_angle(np.array([0.0, 0.0, 1.0]), 200.0)
    v = np.array([0.3, -0.5, 0.7])
    np.testing.assert_allclose(mathutil.rotate(q, v), mathutil.rotate(mathutil.q_normalize(q), v), atol=1e-12)
    np.testing.assert_allclose(mathutil.rotate(-q, v), mathutil.rotate(mathutil.q_normalize(-q), v), atol=1e-12)


def test_q_from_axis_angle_rotates_by_the_stated_angle():
    q = mathutil.q_from_axis_angle(np.array([0.0, 1.0, 0.0]), 90.0)
    v = np.array([0.0, 0.0, 1.0])
    got = mathutil.rotate(q, v)
    # +90 deg about +Y: a forward-nod-style right-hand rotation takes +Z toward +X.
    np.testing.assert_allclose(got, [1.0, 0.0, 0.0], atol=1e-10)


def test_positive_rotation_about_x_tilts_y_toward_z():
    # §1.1: "A positive rotation about +X tilts +Y toward +Z."
    q = mathutil.q_from_axis_angle(np.array([1.0, 0.0, 0.0]), 90.0)
    got = mathutil.rotate(q, np.array([0.0, 1.0, 0.0]))
    np.testing.assert_allclose(got, [0.0, 0.0, 1.0], atol=1e-10)


def test_q_to_matrix_round_trips_through_q_from_matrix():
    q = mathutil.q_from_axis_angle(np.array([0.2, 0.9, 0.3]), 73.0)
    m = mathutil.q_to_matrix(q)
    back = mathutil.q_from_matrix(m)
    # q and -q represent the same rotation.
    same = np.allclose(back, q, atol=1e-8) or np.allclose(back, -q, atol=1e-8)
    assert same


def test_q_to_matrix_is_orthonormal():
    q = mathutil.q_from_axis_angle(np.array([1.0, 1.0, 1.0]), 44.0)
    m = mathutil.q_to_matrix(q)
    np.testing.assert_allclose(m @ m.T, np.eye(3), atol=1e-10)
    np.testing.assert_allclose(np.linalg.det(m), 1.0, atol=1e-10)


def test_q_to_matrix_agrees_with_rotate():
    # An independent check that q_to_matrix and rotate implement the same
    # rotation: for an arbitrary quaternion and a batch of vectors, matrix
    # multiplication and the quaternion sandwich product must agree.
    q = mathutil.q_from_axis_angle(np.array([0.4, -0.8, 0.2]), 137.0)
    m = mathutil.q_to_matrix(q)
    v = np.array([[0.3, -0.7, 1.1], [-2.0, 0.5, 0.25], [0.0, 0.0, 1.0]])
    via_rotate = mathutil.rotate(q, v)
    via_matrix = v @ m.T
    np.testing.assert_allclose(via_rotate, via_matrix, atol=1e-10)


def test_q_mul_applies_right_operand_first_non_commuting():
    # §1.1: "q_a . q_b applies q_b first, then q_a." 90 deg about +X and 90
    # deg about +Y do not commute, which pins the order unambiguously.
    a = mathutil.q_from_axis_angle(np.array([1.0, 0.0, 0.0]), 90.0)
    b = mathutil.q_from_axis_angle(np.array([0.0, 1.0, 0.0]), 90.0)
    v = np.array([1.0, 0.0, 0.0])

    # q_mul(a, b) * v must equal a * (b * v): b applied first, then a.
    lhs = mathutil.rotate(mathutil.q_mul(a, b), v)
    rhs = mathutil.rotate(a, mathutil.rotate(b, v))
    np.testing.assert_allclose(lhs, rhs, atol=1e-10)
    np.testing.assert_allclose(lhs, [0.0, 1.0, 0.0], atol=1e-10)

    # The reverse composition (a first, then b) gives a different answer,
    # which is what makes this example non-commuting and the order pinned.
    reversed_result = mathutil.rotate(mathutil.q_mul(b, a), v)
    np.testing.assert_allclose(reversed_result, [0.0, 0.0, -1.0], atol=1e-10)
    assert not np.allclose(lhs, reversed_result, atol=1e-6)


def test_q_angle_deg_between_identical_rotations_is_zero():
    q = mathutil.q_from_axis_angle(np.array([0.0, 0.0, 1.0]), 15.0)
    assert math.isclose(float(mathutil.q_angle_deg(q, q)), 0.0, abs_tol=1e-8)


def test_q_angle_deg_matches_axis_angle_construction():
    a = mathutil.q_identity()
    b = mathutil.q_from_axis_angle(np.array([0.0, 0.0, 1.0]), 50.0)
    assert math.isclose(float(mathutil.q_angle_deg(a, b)), 50.0, abs_tol=1e-8)


def test_q_angle_deg_ignores_double_cover():
    q = mathutil.q_from_axis_angle(np.array([0.0, 1.0, 0.0]), 20.0)
    assert math.isclose(float(mathutil.q_angle_deg(q, -q)), 0.0, abs_tol=1e-8)


def test_q_slerp_endpoints():
    a = mathutil.q_identity()
    b = mathutil.q_from_axis_angle(np.array([0.0, 1.0, 0.0]), 80.0)
    np.testing.assert_allclose(mathutil.q_slerp(a, b, 0.0), a, atol=1e-10)
    np.testing.assert_allclose(mathutil.q_slerp(a, b, 1.0), b, atol=1e-10)


def test_q_slerp_midpoint_bisects_the_rotated_vector_arc():
    # Not q_angle_deg (which shares the same dot-product/arccos machinery as
    # q_slerp itself and so cannot independently catch a broken slerp): instead
    # rotate a fixed vector by the endpoints and by the midpoint and check,
    # via plain 3D vector geometry, that the midpoint's rotated vector lies
    # exactly halfway around the great-circle arc between the two endpoints'
    # rotated vectors, and at the same radius.
    a = mathutil.q_identity()
    b = mathutil.q_from_axis_angle(np.array([0.0, 0.0, 1.0]), 90.0)
    v = np.array([1.0, 0.0, 0.0])

    va = mathutil.rotate(a, v)
    vb = mathutil.rotate(b, v)
    vm = mathutil.rotate(mathutil.q_slerp(a, b, 0.5), v)

    radius = float(np.linalg.norm(va))
    assert math.isclose(float(np.linalg.norm(vm)), radius, abs_tol=1e-10)

    def angle_between(u, w):
        cos_t = np.clip(np.dot(u, w) / (np.linalg.norm(u) * np.linalg.norm(w)), -1.0, 1.0)
        return math.degrees(math.acos(cos_t))

    assert math.isclose(angle_between(va, vm), angle_between(vm, vb), abs_tol=1e-6)
    assert math.isclose(angle_between(va, vm), 45.0, abs_tol=1e-6)
    # An independent numeric check on the rotated vector itself, at 45 deg
    # about +Z from (1, 0, 0): (cos45, sin45, 0).
    np.testing.assert_allclose(vm, [math.cos(math.radians(45.0)), math.sin(math.radians(45.0)), 0.0], atol=1e-8)


def test_q_slerp_takes_the_shortest_arc():
    # §8.3 mandates the shortest arc. Both inputs already have w >= 0 (as
    # q_normalize guarantees for any quaternion reaching q_slerp), so their
    # raw dot product is negative here -- a slerp that forgets to flip `b`
    # toward `a` before interpolating goes the long way around instead.
    a = np.array([0.9, 0.0, 0.0, 0.4358898943540674])
    b = np.array([-0.9, 0.0, 0.0, 0.4358898943540674])
    assert np.dot(a, b) < 0.0

    mid = mathutil.q_slerp(a, b, 0.5)
    np.testing.assert_allclose(mid, [1.0, 0.0, 0.0, 0.0], atol=1e-8)

    full = mathutil.q_angle_deg(a, b)
    assert math.isclose(mathutil.q_angle_deg(a, mid), full / 2.0, abs_tol=1e-6)
    assert math.isclose(mathutil.q_angle_deg(mid, b), full / 2.0, abs_tol=1e-6)


def test_q_slerp_progresses_monotonically_in_angle():
    a = mathutil.q_identity()
    b = mathutil.q_from_axis_angle(np.array([0.0, 1.0, 0.0]), 120.0)
    v = np.array([0.0, 0.0, 1.0])
    va = mathutil.rotate(a, v)

    def angle_from_a(t):
        vt = mathutil.rotate(mathutil.q_slerp(a, b, t), v)
        cos_t = np.clip(np.dot(va, vt) / (np.linalg.norm(va) * np.linalg.norm(vt)), -1.0, 1.0)
        return math.degrees(math.acos(cos_t))

    angles = [angle_from_a(t) for t in (0.0, 0.25, 0.5, 0.75, 1.0)]
    assert angles[0] < 1e-6
    assert math.isclose(angles[-1], 120.0, abs_tol=1e-6)
    assert all(angles[i] < angles[i + 1] for i in range(len(angles) - 1))


def test_q_slerp_is_vectorised_over_leading_dims():
    a = np.stack([mathutil.q_identity(), mathutil.q_identity()])
    b = np.stack([
        mathutil.q_from_axis_angle(np.array([0.0, 0.0, 1.0]), 90.0),
        mathutil.q_from_axis_angle(np.array([1.0, 0.0, 0.0]), 40.0),
    ])
    t = np.array([0.5, 0.25])
    got = mathutil.q_slerp(a, b, t)
    assert got.shape == (2, 4)
    np.testing.assert_allclose(mathutil.rotate(got[0], [0, 0, 0]), [0, 0, 0], atol=1e-10)


def test_rotate_is_vectorised_over_points():
    q = mathutil.q_from_axis_angle(np.array([0.0, 1.0, 0.0]), 90.0)
    v = np.array([[0.0, 0.0, 1.0], [0.0, 0.0, 2.0]])
    got = mathutil.rotate(q, v)
    np.testing.assert_allclose(got, [[1.0, 0.0, 0.0], [2.0, 0.0, 0.0]], atol=1e-10)


# --------------------------------------------------------------------------
# canonical_json
# --------------------------------------------------------------------------


def test_canonical_json_sorts_keys_and_has_no_whitespace():
    got = mathutil.canonical_json({"b": 1, "a": [1, 2, 3]})
    assert got == b'{"a":[1,2,3],"b":1}'


def test_canonical_json_rejects_float():
    with pytest.raises(ValueError, match=re.escape("1.5")):
        mathutil.canonical_json({"a": 1.5})


def test_canonical_json_rejects_nested_float():
    with pytest.raises(ValueError, match=re.escape("2.0")):
        mathutil.canonical_json({"a": [1, {"b": 2.0}]})


def test_canonical_json_rejects_unsupported_type_naming_the_value():
    # Not a substring probe of the message's wording: the offending value's
    # own repr must appear, which is what "naming the offending value" means.
    offending = {1, 2, 3}
    with pytest.raises(ValueError, match=re.escape(repr(offending))):
        mathutil.canonical_json({"a": offending})


def test_canonical_json_accepts_bool_and_int():
    got = mathutil.canonical_json({"a": True, "b": 3})
    assert got == b'{"a":true,"b":3}'


def test_canonical_json_accepts_numpy_integers():
    got = mathutil.canonical_json({"a": np.int64(7), "b": [np.int32(1), np.uint8(2)]})
    assert got == b'{"a":7,"b":[1,2]}'


def test_canonical_json_rejects_numpy_float():
    with pytest.raises(ValueError):
        mathutil.canonical_json({"a": np.float64(1.0)})


def test_canonical_json_returns_bytes():
    got = mathutil.canonical_json({"a": 1})
    assert isinstance(got, bytes)


# --------------------------------------------------------------------------
# sha256
# --------------------------------------------------------------------------


def test_sha256_hex_matches_known_vector():
    # sha256("") is the well-known empty-string digest.
    assert mathutil.sha256_hex(b"") == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
    assert len(mathutil.sha256_hex(b"")) == 64


def test_sha256_file_matches_sha256_hex(tmp_path):
    data = b"ironroad character contract"
    p = tmp_path / "sample.bin"
    p.write_bytes(data)
    assert mathutil.sha256_file(p) == mathutil.sha256_hex(data)


# --------------------------------------------------------------------------
# blender_to_canonical / canonical_to_blender
# --------------------------------------------------------------------------


def test_blender_to_canonical_matches_contract_example():
    # §1.5: Blender (bx, by, bz) is canonical (bx, bz, -by).
    got = mathutil.blender_to_canonical(np.array([1.0, 2.0, 3.0]))
    np.testing.assert_allclose(got, [1.0, 3.0, -2.0])


def test_canonical_to_blender_matches_contract_example():
    # §1.5: canonical (x, y, z) corresponds to Blender (x, -z, y).
    got = mathutil.canonical_to_blender(np.array([1.0, 3.0, -2.0]))
    np.testing.assert_allclose(got, [1.0, 2.0, 3.0])


def test_blender_canonical_round_trip():
    p = np.array([0.3, -1.7, 2.9])
    round_tripped = mathutil.canonical_to_blender(mathutil.blender_to_canonical(p))
    np.testing.assert_allclose(round_tripped, p, atol=1e-12)


def test_blender_to_canonical_is_vectorised():
    p = np.array([[1.0, 2.0, 3.0], [4.0, 5.0, 6.0]])
    got = mathutil.blender_to_canonical(p)
    np.testing.assert_allclose(got, [[1.0, 3.0, -2.0], [4.0, 6.0, -5.0]])
