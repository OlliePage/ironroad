"""Unit tests for ironroad_character.skinning (§3.2, §8.1) and
ironroad_character.morph (§3.4, §3.4.7): forward kinematics of a joint chain,
rigid-case linear blend skinning, shape-key evaluation with in-between
weighting, and CORNERS17 membership.
"""

from __future__ import annotations

import math
from types import SimpleNamespace

import numpy as np
import pytest

from ironroad_character import contract, mathutil, morph, skinning


def _skeleton(names, parents, rest_positions, rest_rotations=None):
    return SimpleNamespace(
        names=list(names),
        parents=list(parents),
        rest_positions=np.asarray(rest_positions, dtype=np.float64),
        rest_rotations=rest_rotations,
    )


# --------------------------------------------------------------------------
# forward_kinematics: a two-joint chain (root -> child)
# --------------------------------------------------------------------------


def test_forward_kinematics_two_joint_chain_at_rest_reproduces_rest_pose():
    skel = _skeleton(["root", "child"], [-1, 0], [[0.0, 0.0, 0.0], [0.0, 1.0, 0.0]])
    local_rotations = np.tile(mathutil.q_identity(), (2, 1))
    world_rot, world_pos = skinning.forward_kinematics(skel, local_rotations)
    np.testing.assert_allclose(world_pos, skel.rest_positions, atol=1e-12)
    np.testing.assert_allclose(world_rot, local_rotations, atol=1e-12)


def test_forward_kinematics_two_joint_chain_root_translation_moves_both_joints_rigidly():
    # §2.10: root_translation is an additional world-space offset applied at
    # the root; with identity rotations throughout, every joint in the chain
    # (root and its child) must shift by exactly that vector.
    skel = _skeleton(["root", "child"], [-1, 0], [[0.0, 0.0, 0.0], [0.0, 1.0, 0.0]])
    local_rotations = np.tile(mathutil.q_identity(), (2, 1))
    root_translation = np.array([0.3, 0.0, -0.5])
    _, world_pos = skinning.forward_kinematics(skel, local_rotations, root_translation)
    np.testing.assert_allclose(world_pos[0], [0.3, 0.0, -0.5], atol=1e-12)
    np.testing.assert_allclose(world_pos[1], [0.3, 1.0, -0.5], atol=1e-12)


def test_forward_kinematics_two_joint_chain_child_rotation_does_not_move_the_child_itself():
    # A joint's own local rotation carries its *parent* frame to its posed
    # frame (§8.1); it never moves the joint's own world position, only its
    # descendants'. With only two joints there are no descendants of the
    # child, so rotating the child leaves both world positions at rest.
    skel = _skeleton(["root", "child"], [-1, 0], [[0.0, 0.0, 0.0], [0.0, 1.0, 0.0]])
    local_rotations = np.stack([
        mathutil.q_identity(),
        mathutil.q_from_axis_angle(np.array([0.0, 0.0, 1.0]), 90.0),
    ])
    _, world_pos = skinning.forward_kinematics(skel, local_rotations)
    np.testing.assert_allclose(world_pos, skel.rest_positions, atol=1e-10)


def test_forward_kinematics_chain_composes_rotation_and_translation_across_three_joints():
    # root -> joint_a -> joint_b, a genuine two-bone chain. Rotating joint_a
    # by 90 deg about +Z must swing joint_b (its child) around joint_a's rest
    # position, and joint_b's world rotation must be the composition of its
    # ancestors' local rotations (identity * q_a * identity = q_a).
    skel = _skeleton(
        ["root", "joint_a", "joint_b"], [-1, 0, 1],
        [[0.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 2.0, 0.0]],
    )
    q_a = mathutil.q_from_axis_angle(np.array([0.0, 0.0, 1.0]), 90.0)
    local_rotations = np.stack([mathutil.q_identity(), q_a, mathutil.q_identity()])
    world_rot, world_pos = skinning.forward_kinematics(skel, local_rotations)

    # joint_a's local translation from root is (0, 1, 0); root is unrotated,
    # so joint_a sits at its rest position.
    np.testing.assert_allclose(world_pos[1], [0.0, 1.0, 0.0], atol=1e-10)
    # joint_b's local translation from joint_a is (0, 1, 0); a +90 deg
    # rotation about +Z sends (0, 1, 0) -> (-1, 0, 0) (right-hand rule: +X
    # tilts toward +Y, so +Y tilts toward -X), landing joint_b at (-1, 1, 0).
    np.testing.assert_allclose(world_pos[2], [-1.0, 1.0, 0.0], atol=1e-10)

    np.testing.assert_allclose(world_rot[0], mathutil.q_identity(), atol=1e-12)
    np.testing.assert_allclose(world_rot[1], q_a, atol=1e-12)
    # joint_b's own local rotation is identity, so its world rotation equals
    # its parent's: the composition stops accumulating past joint_a.
    np.testing.assert_allclose(world_rot[2], q_a, atol=1e-12)
    assert math.isclose(float(mathutil.q_angle_deg(world_rot[2], mathutil.q_identity())), 90.0, abs_tol=1e-8)


def test_forward_kinematics_four_joint_chain_matches_independent_trs_composition():
    # §8.1's core rule is the *order* of composition: world_rot[j] =
    # world_rot[parent] * local_rot (parent applied first, in the outer
    # position of the Hamilton product). A chain with only one non-identity
    # rotation (as above) can't distinguish that order from its reverse,
    # because a single-rotation product commutes with itself trivially. This
    # test uses three non-identity rotations at successive ancestors and
    # checks forward_kinematics against a from-scratch 4x4 TRS chain built
    # with an unambiguous, independently-expressed composition rule:
    # M[j] = M[parent] @ (translate(local_rest[j]) @ rotate(local_rot[j])),
    # i.e. each joint's transform is its parent's world transform times its
    # own local (translation, then rotation) transform. Swapping q_mul's
    # argument order in forward_kinematics changes world_rot here by up to
    # ~1.2 in quaternion components, so this genuinely pins the order.
    rest_positions = np.array([
        [0.0, 0.0, 0.0],
        [0.1, 1.0, 0.2],
        [0.4, 1.5, -0.3],
        [0.9, 1.1, 0.5],
    ])
    parents = [-1, 0, 1, 2]
    skel = _skeleton(["root", "a", "b", "c"], parents, rest_positions)

    q0 = mathutil.q_from_axis_angle(np.array([1.0, 2.0, -0.5]), 37.0)
    q1 = mathutil.q_from_axis_angle(np.array([0.0, 0.0, 1.0]), -80.0)
    q2 = mathutil.q_from_axis_angle(np.array([0.3, -1.0, 0.2]), 115.0)
    q3 = mathutil.q_from_axis_angle(np.array([1.0, 0.0, 0.0]), 25.0)
    local_rotations = np.stack([q0, q1, q2, q3])

    world_rot, world_pos = skinning.forward_kinematics(skel, local_rotations)

    local_rest = skinning.local_rest(skel)
    n = len(parents)
    M = np.empty((n, 4, 4), dtype=np.float64)
    for j, parent in enumerate(parents):
        local_m = np.eye(4, dtype=np.float64)
        local_m[:3, :3] = mathutil.q_to_matrix(local_rotations[j])
        local_m[:3, 3] = local_rest[j]
        M[j] = local_m if parent < 0 else M[parent] @ local_m

    np.testing.assert_allclose(world_pos, M[:, :3, 3], atol=1e-12)
    np.testing.assert_allclose(mathutil.q_to_matrix(world_rot), M[:, :3, :3], atol=1e-12)


def test_forward_kinematics_rejects_non_identity_rest_rotations():
    # §1.3: every joint's rest orientation MUST be the identity.
    bad_rest_rotation = mathutil.q_from_axis_angle(np.array([0.0, 1.0, 0.0]), 10.0)
    skel = _skeleton(
        ["root", "child"], [-1, 0], [[0.0, 0.0, 0.0], [0.0, 1.0, 0.0]],
        rest_rotations=np.stack([mathutil.q_identity(), bad_rest_rotation]),
    )
    local_rotations = np.tile(mathutil.q_identity(), (2, 1))
    with pytest.raises(ValueError):
        skinning.forward_kinematics(skel, local_rotations)


def test_local_rest_is_parent_relative_translation():
    skel = _skeleton(
        ["root", "a", "b"], [-1, 0, 1],
        [[0.0, 0.0, 0.0], [1.0, 2.0, 0.0], [1.0, 5.0, 0.0]],
    )
    got = skinning.local_rest(skel)
    np.testing.assert_allclose(got[0], [0.0, 0.0, 0.0], atol=1e-12)  # root: its own rest position
    np.testing.assert_allclose(got[1], [1.0, 2.0, 0.0], atol=1e-12)  # a - root
    np.testing.assert_allclose(got[2], [0.0, 3.0, 0.0], atol=1e-12)  # b - a


def test_posed_joint_positions_wraps_forward_kinematics():
    skel = _skeleton(["root", "child"], [-1, 0], [[0.0, 0.0, 0.0], [0.0, 1.0, 0.0]])
    local_rotations = np.tile(mathutil.q_identity(), (2, 1))
    root_translation = np.array([1.0, 0.0, 0.0])
    positions = skinning.posed_joint_positions(skel, local_rotations, root_translation)
    _, expected = skinning.forward_kinematics(skel, local_rotations, root_translation)
    np.testing.assert_allclose(positions, expected, atol=1e-12)


def test_inverse_bind_is_translation_only_by_negative_rest_position():
    skel = _skeleton(["root", "child"], [-1, 0], [[0.0, 0.0, 0.0], [0.3, 1.1, -0.2]])
    inv = skinning.inverse_bind(skel)
    assert inv.shape == (2, 4, 4)
    np.testing.assert_allclose(inv[0, :3, :3], np.eye(3), atol=1e-12)
    np.testing.assert_allclose(inv[1, :3, :3], np.eye(3), atol=1e-12)
    np.testing.assert_allclose(inv[0, :3, 3], [0.0, 0.0, 0.0], atol=1e-12)
    np.testing.assert_allclose(inv[1, :3, 3], [-0.3, -1.1, 0.2], atol=1e-12)


# --------------------------------------------------------------------------
# linear_blend: the rigid case (every vertex weighted 100% to one joint)
# --------------------------------------------------------------------------


def test_linear_blend_rigid_case_matches_rotate_then_translate_about_the_joint():
    # Two joints; every point is weighted entirely to joint 1. Skin a small
    # patch of points and pose joint 1 with an arbitrary rotation and
    # translation (built directly, bypassing forward_kinematics, so this is
    # an independent check of linear_blend's own matrix algebra): the result
    # must be exactly R @ (P - rest_pos[1]) + world_pos[1] for every point --
    # a rigid transform about the joint, since rest orientation is identity.
    skel = _skeleton(["root", "j1"], [-1, 0], [[0.0, 0.0, 0.0], [0.5, 1.2, -0.3]])
    inv_bind = skinning.inverse_bind(skel)

    rest_pos_j1 = skel.rest_positions[1]
    q = mathutil.q_from_axis_angle(np.array([0.2, 1.0, -0.4]), 63.0)
    world_pos_j1 = np.array([2.0, -1.0, 0.7])
    world_rotations = np.stack([mathutil.q_identity(), q])
    world_positions = np.stack([[0.0, 0.0, 0.0], world_pos_j1])

    rng_points = np.array([
        [0.5, 1.2, -0.3],   # exactly at the joint
        [0.6, 1.3, -0.1],
        [0.2, 0.9, -0.5],
        [1.5, 0.0, 2.0],    # far from the joint
    ])
    n = rng_points.shape[0]
    joints = np.tile([1, 0, 0, 0], (n, 1))
    weights = np.tile([1.0, 0.0, 0.0, 0.0], (n, 1))

    got = skinning.linear_blend(rng_points, joints, weights, world_rotations, world_positions, inv_bind)

    R = mathutil.q_to_matrix(q)
    expected = (rng_points - rest_pos_j1) @ R.T + world_pos_j1
    np.testing.assert_allclose(got, expected, atol=1e-10)


def test_linear_blend_rigid_case_at_the_joint_itself_lands_on_world_position():
    skel = _skeleton(["root", "j1"], [-1, 0], [[0.0, 0.0, 0.0], [0.5, 1.2, -0.3]])
    inv_bind = skinning.inverse_bind(skel)
    q = mathutil.q_from_axis_angle(np.array([0.0, 1.0, 0.0]), 40.0)
    world_pos_j1 = np.array([2.0, -1.0, 0.7])
    world_rotations = np.stack([mathutil.q_identity(), q])
    world_positions = np.stack([[0.0, 0.0, 0.0], world_pos_j1])

    p = skel.rest_positions[1:2]  # exactly at the joint's rest position
    joints = np.array([[1, 0, 0, 0]])
    weights = np.array([[1.0, 0.0, 0.0, 0.0]])
    got = skinning.linear_blend(p, joints, weights, world_rotations, world_positions, inv_bind)
    np.testing.assert_allclose(got[0], world_pos_j1, atol=1e-10)


def test_linear_blend_rigid_case_with_identity_pose_reproduces_rest_positions():
    skel = _skeleton(["root", "j1"], [-1, 0], [[0.0, 0.0, 0.0], [0.5, 1.2, -0.3]])
    inv_bind = skinning.inverse_bind(skel)
    world_rotations = np.tile(mathutil.q_identity(), (2, 1))
    world_positions = skel.rest_positions.copy()

    p = np.array([[0.5, 1.2, -0.3], [0.6, 1.4, -0.1]])
    joints = np.tile([1, 0, 0, 0], (2, 1))
    weights = np.tile([1.0, 0.0, 0.0, 0.0], (2, 1))
    got = skinning.linear_blend(p, joints, weights, world_rotations, world_positions, inv_bind)
    np.testing.assert_allclose(got, p, atol=1e-12)


def test_linear_blend_two_influences_is_the_weighted_average_of_the_two_rigid_transforms():
    # A blend vertex (weights split between two joints) should equal the
    # weighted sum of each joint's individually-transformed rigid position --
    # the defining property of *linear* blend skinning.
    skel = _skeleton(
        ["root", "j1", "j2"], [-1, 0, 0],
        [[0.0, 0.0, 0.0], [0.5, 1.0, 0.0], [-0.5, 1.0, 0.0]],
    )
    inv_bind = skinning.inverse_bind(skel)
    q1 = mathutil.q_from_axis_angle(np.array([0.0, 0.0, 1.0]), 30.0)
    q2 = mathutil.q_from_axis_angle(np.array([0.0, 1.0, 0.0]), -20.0)
    world_rotations = np.stack([mathutil.q_identity(), q1, q2])
    world_positions = np.stack([[0.0, 0.0, 0.0], [0.55, 1.05, 0.0], [-0.45, 1.02, 0.03]])

    p = np.array([[0.0, 1.0, 0.0]])
    joints = np.array([[1, 2, 0, 0]])
    weights = np.array([[0.5, 0.5, 0.0, 0.0]])
    got = skinning.linear_blend(p, joints, weights, world_rotations, world_positions, inv_bind)

    r1 = mathutil.q_to_matrix(q1)
    r2 = mathutil.q_to_matrix(q2)
    t1 = (p[0] - skel.rest_positions[1]) @ r1.T + world_positions[1]
    t2 = (p[0] - skel.rest_positions[2]) @ r2.T + world_positions[2]
    np.testing.assert_allclose(got[0], 0.5 * t1 + 0.5 * t2, atol=1e-10)


# --------------------------------------------------------------------------
# morph.evaluate: in-between (h) key weighting, §3.4.3
# --------------------------------------------------------------------------


def _mass_upper_prim():
    positions = np.zeros((2, 3), dtype=np.float64)
    delta_full = np.array([[1.0, 0.0, 0.0], [1.0, 0.0, 0.0]])
    delta_h = np.array([[0.0, 1.0, 0.0], [0.0, 1.0, 0.0]])  # distinct from delta_full on purpose
    targets = {"ir_mass_upper": delta_full, "ir_mass_upper_h": delta_h}
    return SimpleNamespace(positions=positions, targets=targets), delta_full, delta_h


def test_morph_evaluate_in_between_pair_at_zero_is_rest_positions():
    prim, _, _ = _mass_upper_prim()
    got = morph.evaluate(prim, mu=0.0, ml=0.0, le=0.0)
    np.testing.assert_allclose(got, prim.positions, atol=1e-12)


def test_morph_evaluate_in_between_pair_at_midpoint_is_the_absolute_h_delta():
    # §3.4.3: "Δ_h is the absolute delta at mu = 0.5, not a delta from the
    # full key" -- with w_h = 1 and w_full = 0, the result must be exactly
    # P0 + Δ_h, never touching Δ_full.
    prim, delta_full, delta_h = _mass_upper_prim()
    got = morph.evaluate(prim, mu=0.5, ml=0.0, le=0.0)
    np.testing.assert_allclose(got, prim.positions + delta_h, atol=1e-12)


def test_morph_evaluate_in_between_pair_below_midpoint_is_a_fraction_of_h_only():
    prim, delta_full, delta_h = _mass_upper_prim()
    got = morph.evaluate(prim, mu=0.25, ml=0.0, le=0.0)
    # w_h = 1 - |2*0.25 - 1| = 0.5, w_full = max(0, 2*0.25 - 1) = 0
    np.testing.assert_allclose(got, prim.positions + 0.5 * delta_h, atol=1e-12)


def test_morph_evaluate_in_between_pair_above_midpoint_blends_both_keys():
    prim, delta_full, delta_h = _mass_upper_prim()
    got = morph.evaluate(prim, mu=0.75, ml=0.0, le=0.0)
    # w_h = 1 - |1.5 - 1| = 0.5, w_full = max(0, 0.5) = 0.5
    np.testing.assert_allclose(got, prim.positions + 0.5 * delta_full + 0.5 * delta_h, atol=1e-12)


def test_morph_evaluate_in_between_pair_at_one_is_the_full_key_only():
    prim, delta_full, delta_h = _mass_upper_prim()
    got = morph.evaluate(prim, mu=1.0, ml=0.0, le=0.0)
    np.testing.assert_allclose(got, prim.positions + delta_full, atol=1e-12)


def test_morph_evaluate_without_h_key_present_weight_is_mu_directly():
    positions = np.zeros((1, 3))
    delta_full = np.array([[2.0, 0.0, 0.0]])
    prim = SimpleNamespace(positions=positions, targets={"ir_mass_upper": delta_full})
    got = morph.evaluate(prim, mu=0.3, ml=0.0, le=0.0)
    np.testing.assert_allclose(got, positions + 0.3 * delta_full, atol=1e-12)


def test_morph_evaluate_ignores_non_contract_target_names():
    positions = np.zeros((1, 3))
    prim = SimpleNamespace(
        positions=positions,
        targets={"ir_mass_upper": np.array([[1.0, 0.0, 0.0]]), "sculptor_custom_wart": np.array([[9.0, 9.0, 9.0]])},
    )
    got = morph.evaluate(prim, mu=1.0, ml=0.0, le=0.0)
    np.testing.assert_allclose(got, [[1.0, 0.0, 0.0]], atol=1e-12)


def test_morph_evaluate_is_linear_and_unclamped_for_out_of_range_weights():
    # §3.4.2: "no normalisation, no clamping" -- a weight outside [0, 1] still
    # scales the delta linearly (callers are responsible for valid ranges;
    # the function itself imposes no clamp).
    positions = np.zeros((1, 3))
    prim = SimpleNamespace(positions=positions, targets={"ir_lean": np.array([[1.0, 0.0, 0.0]])})
    got = morph.evaluate(prim, mu=0.0, ml=0.0, le=2.0)
    np.testing.assert_allclose(got, [[2.0, 0.0, 0.0]], atol=1e-12)


# --------------------------------------------------------------------------
# CORNERS17 (§3.4.7): the 16 corners of (mu, ml, le, b) plus the centre
# --------------------------------------------------------------------------


def test_corners17_has_seventeen_points():
    assert len(morph.CORNERS17) == 17


def test_corners17_contains_every_binary_combination_of_four_channels():
    expected_corners = {
        (a, b, c, d)
        for a in (0.0, 1.0) for b in (0.0, 1.0) for c in (0.0, 1.0) for d in (0.0, 1.0)
    }
    got_corners = set(morph.CORNERS17) - {(0.5, 0.5, 0.5, 0.5)}
    assert got_corners == expected_corners
    assert len(expected_corners) == 16


def test_corners17_contains_the_centre():
    assert (0.5, 0.5, 0.5, 0.5) in morph.CORNERS17


def test_corners17_every_point_is_a_4_tuple_of_0_0_5_or_1():
    allowed = {0.0, 0.5, 1.0}
    for point in morph.CORNERS17:
        assert len(point) == 4
        assert set(point) <= allowed


def test_corners17_specific_membership_spot_checks():
    for corner in [(0.0, 0.0, 0.0, 0.0), (1.0, 1.0, 1.0, 1.0), (1.0, 0.0, 1.0, 0.0), (0.0, 1.0, 0.0, 1.0)]:
        assert corner in morph.CORNERS17


def test_corners17_has_no_duplicate_points():
    assert len(set(morph.CORNERS17)) == len(morph.CORNERS17)


# --------------------------------------------------------------------------
# GRID27 and CORNERS9, for context alongside CORNERS17 (§3.4.7)
# --------------------------------------------------------------------------


def test_grid27_has_27_points_over_ternary_values():
    assert len(morph.GRID27) == 27
    allowed = {0.0, 0.5, 1.0}
    for point in morph.GRID27:
        assert len(point) == 3
        assert set(point) <= allowed
    assert len(set(morph.GRID27)) == 27


def test_corners9_has_the_8_geometry_corners_plus_centre():
    assert len(morph.CORNERS9) == 9
    expected_corners = {
        (a, b, c) for a in (0.0, 1.0) for b in (0.0, 1.0) for c in (0.0, 1.0)
    }
    assert set(morph.CORNERS9) - {(0.5, 0.5, 0.5)} == expected_corners
    assert (0.5, 0.5, 0.5) in morph.CORNERS9
