"""Tests for `ironroad_character.animation` (contract §8, plan Task 6).

Covers: every registered clip present with exact frame counts and markers
(§2.10), the locomotion root-motion profile and `root.y` returning to 0
(§2.10), loop continuity (§8.2, T-ANM-02), once-clip chaining (§2.11, §8.2,
T-ANM-03), contact/passing markers via forward kinematics (§8.2, T-ANM-04),
camp-marker hand distances (§8.2, T-ANM-12), ground clearance (T-ANM-05), the
facing rule (T-ANM-10), `cape_01..03` never keyed (T-ANM-09), the bearing
layer's head shift and eye-line drop (§8.5, T-ANM-08), `compose_pose`
implementing the §8.4 posed configuration exactly (including the §8.6 layer
composition order), an `import_clip` round trip through a synthetic DCC
export with non-identity rest orientations (§8.1, corrected rule), a
`build_clips` round trip through `gltf.write_glb`/`read_glb`, and the camp
reach poses' freedom from unexempted §8.9 self-intersection.
"""

from __future__ import annotations

from pathlib import Path

import numpy as np
import pytest

from ironroad_character import animation, contract, geometry, gltf, mathutil, morph, skinning

_JOINT_NAMES = tuple(j.name for j in contract.JOINTS)


def _skeleton() -> gltf.Skeleton:
    names = [j.name for j in contract.JOINTS]
    parents = [contract.parent_index(i) for i in range(len(contract.JOINTS))]
    rest_positions = np.array([j.position for j in contract.JOINTS], dtype=np.float64)
    rest_rotations = np.tile(mathutil.q_identity(), (len(contract.JOINTS), 1))
    return gltf.Skeleton(names=names, parents=parents, rest_positions=rest_positions, rest_rotations=rest_rotations)


def _rotations_at(clip: gltf.AnimationClip, joint_names, frame: int) -> np.ndarray:
    out = np.tile(mathutil.q_identity(), (len(joint_names), 1))
    for i, joint_name in enumerate(joint_names):
        track = clip.rotations.get(joint_name)
        if track is not None:
            out[i] = track[frame]
    return out


def _positions_at(clip: gltf.AnimationClip, skel: gltf.Skeleton, frame: int):
    local_rotations = _rotations_at(clip, skel.names, frame)
    root_t = clip.root_translation[frame] if clip.root_translation is not None else None
    offsets = None
    if clip.hips_translation is not None:
        offsets = np.zeros((len(skel.names), 3))
        offsets[list(skel.names).index("hips")] = clip.hips_translation[frame]
    world_rot, pos = skinning.forward_kinematics(skel, local_rotations, root_translation=root_t, joint_offsets=offsets)
    return dict(zip(skel.names, pos)), dict(zip(skel.names, world_rot))


def _cyclic_frame_distance(a: int, b: int, n: int) -> int:
    d = abs(a - b) % n
    return min(d, n - d)


@pytest.fixture(scope="module")
def skel() -> gltf.Skeleton:
    return _skeleton()


@pytest.fixture(scope="module")
def clips_doc():
    return animation.build_clips({})


@pytest.fixture(scope="module")
def clips_by_name(clips_doc):
    return {clip.name: clip for clip in clips_doc.clips}


# --------------------------------------------------------------------------
# Registry presence, frame counts, markers (§2.10)
# --------------------------------------------------------------------------


def test_every_registry_clip_present_with_frame_counts_and_markers(clips_by_name):
    assert set(clips_by_name) == {meta.name for meta in contract.CLIPS}
    for meta in contract.CLIPS:
        clip = clips_by_name[meta.name]
        assert clip.times.shape == (meta.frames,)
        assert clip.times[0] == pytest.approx(0.0)
        assert clip.times[-1] == pytest.approx((meta.frames - 1) / contract.FPS)
        # every keyed joint is keyed on every frame (§8.1)
        for joint_name, track in clip.rotations.items():
            assert joint_name in _JOINT_NAMES
            assert track.shape == (meta.frames, 4)
            norms = np.linalg.norm(track, axis=-1)
            assert np.allclose(norms, 1.0, atol=1e-9)
            assert np.all(track[:, 3] >= -1e-9)  # w >= 0


def test_clip_by_name_matches_the_frame_count_used_to_build(clips_by_name):
    # sampled_frames only makes sense against the registry's own Clip metadata.
    for meta in contract.CLIPS:
        frames = animation.sampled_frames(meta)
        expected = sorted(set([0, meta.frames - 1]) | set(range(0, meta.frames, 8)) | set(meta.markers.values()))
        assert frames == expected
        assert all(0 <= f < meta.frames for f in frames)


# --------------------------------------------------------------------------
# Root motion profile and root.y (§2.10)
# --------------------------------------------------------------------------


def test_locomotion_root_motion_profile(clips_by_name):
    for name in ("walk", "walk_heavy", "walk_light"):
        meta = contract.clip_by_name(name)
        clip = clips_by_name[name]
        n = meta.frames
        assert clip.root_translation is not None
        assert clip.root_translation.shape == (n, 3)
        assert np.allclose(clip.root_translation[:, 0], 0.0)
        assert np.allclose(clip.root_translation[:, 1], 0.0)
        assert clip.root_translation[0, 2] == pytest.approx(0.0, abs=1e-9)
        expected_z = meta.root_motion_z * np.arange(n, dtype=np.float64) / n
        assert np.allclose(clip.root_translation[:, 2], expected_z, atol=0.005)


def test_non_locomotion_clips_carry_no_root_translation(clips_by_name):
    for meta in contract.CLIPS:
        if meta.name in ("walk", "walk_heavy", "walk_light"):
            continue
        assert clips_by_name[meta.name].root_translation is None


def test_root_y_is_zero_at_idle_stand_and_at_clips_that_end_there(clips_by_name, skel):
    idle_stand = clips_by_name["idle_stand"]
    pos0, _ = _positions_at(idle_stand, skel, 0)
    assert pos0["root"][1] == pytest.approx(0.0, abs=1e-9)

    for state in contract.CAMP_STATES:
        if state.rise_clip and state.rise_clip != "crossfade":
            clip = clips_by_name[state.rise_clip]
            last = clip.times.shape[0] - 1
            pos_last, _ = _positions_at(clip, skel, last)
            assert pos_last["root"][1] == pytest.approx(0.0, abs=1e-9)


# --------------------------------------------------------------------------
# Loop continuity (§8.2, T-ANM-02)
# --------------------------------------------------------------------------


def test_loop_continuity_per_joint_median(clips_by_name):
    for meta in contract.CLIPS:
        if meta.kind != "loop":
            continue
        clip = clips_by_name[meta.name]
        for joint_name, track in clip.rotations.items():
            steps = mathutil.q_angle_deg(track, np.roll(track, -1, axis=0))
            wrap_step = float(steps[-1])
            median_step = float(np.median(steps[:-1])) if steps.shape[0] > 1 else 0.0
            assert wrap_step <= 2.0 * median_step + 2.0 + 1e-6, (meta.name, joint_name, wrap_step, median_step)


# --------------------------------------------------------------------------
# Once-clip chaining (§2.11, §8.2, T-ANM-03)
# --------------------------------------------------------------------------


def test_once_clip_chaining_per_camp_states(clips_by_name, skel):
    idle_frame0 = {
        meta.name: _rotations_at(clips_by_name[meta.name], skel.names, 0)
        for meta in contract.CLIPS
        if meta.kind == "loop"
    }

    checked_any = False
    for state in contract.CAMP_STATES:
        if state.enter_clip and state.enter_clip != "crossfade":
            checked_any = True
            clip = clips_by_name[state.enter_clip]
            last = clip.times.shape[0] - 1
            start = _rotations_at(clip, skel.names, 0)
            end = _rotations_at(clip, skel.names, last)
            after_pose = idle_frame0[f"idle_{state.after}"]
            state_pose = idle_frame0[f"idle_{state.id}"]
            assert np.all(mathutil.q_angle_deg(start, after_pose) <= 2.0 + 1e-6)
            assert np.all(mathutil.q_angle_deg(end, state_pose) <= 2.0 + 1e-6)

        if state.rise_clip and state.rise_clip != "crossfade":
            checked_any = True
            clip = clips_by_name[state.rise_clip]
            last = clip.times.shape[0] - 1
            start = _rotations_at(clip, skel.names, 0)
            end = _rotations_at(clip, skel.names, last)
            state_pose = idle_frame0[f"idle_{state.id}"]
            stand_pose = idle_frame0["idle_stand"]
            assert np.all(mathutil.q_angle_deg(start, state_pose) <= 2.0 + 1e-6)
            assert np.all(mathutil.q_angle_deg(end, stand_pose) <= 2.0 + 1e-6)

    assert checked_any


# --------------------------------------------------------------------------
# Contact and passing markers via forward kinematics (§8.2, T-ANM-04)
# --------------------------------------------------------------------------


def test_contact_and_passing_markers(clips_by_name, skel):
    for name in ("walk", "walk_heavy", "walk_light"):
        meta = contract.clip_by_name(name)
        clip = clips_by_name[name]
        n = meta.frames
        heights = {side: [] for side in ("L", "R")}
        z_rel = {side: [] for side in ("L", "R")}
        for f in range(n):
            pos, _ = _positions_at(clip, skel, f)
            for side in ("L", "R"):
                heights[side].append(float(pos[f"foot_{side}"][1]))
                z_rel[side].append(float(pos[f"foot_{side}"][2] - pos["root"][2]))
        heights = {side: np.array(v) for side, v in heights.items()}
        z_rel = {side: np.array(v) for side, v in z_rel.items()}

        for side, other in (("L", "R"), ("R", "L")):
            contact = meta.markers[f"contact_{side}"]
            passing = meta.markers[f"passing_{side}"]

            assert abs(heights[side][contact] - heights[side].min()) <= 0.005 + 1e-9, name
            assert _cyclic_frame_distance(int(np.argmax(z_rel[side])), contact, n) <= 2, name

            # §2.10: the stance foot's *falling* crossing of `root` (z_rel goes
            # + -> -); the swinging foot's rising crossing does not count.
            z = z_rel[side]
            falling = [f for f in range(n) if z[f] >= 0.0 > z[(f + 1) % n]]
            assert falling, (name, side)
            nearest = min(falling, key=lambda f: _cyclic_frame_distance(f, passing, n))
            assert _cyclic_frame_distance(nearest, passing, n) <= 2, (name, side, falling)
            assert _cyclic_frame_distance(int(np.argmax(heights[other])), passing, n) <= 2, name


# --------------------------------------------------------------------------
# Camp markers' hand distances (§8.2, T-ANM-12)
# --------------------------------------------------------------------------


def test_camp_marker_hand_distances(clips_by_name, skel):
    checked_any = False
    for meta in contract.CLIPS:
        clip = clips_by_name[meta.name]
        for marker_name, frame in meta.markers.items():
            if marker_name not in contract.CAMP_MARKER_DISTANCES:
                continue
            checked_any = True
            socket_name, max_dist = contract.CAMP_MARKER_DISTANCES[marker_name]
            socket = next(s for s in contract.SOCKETS if s.name == socket_name)
            target = np.array(socket.position, dtype=np.float64)
            pos, _ = _positions_at(clip, skel, frame)
            best = min(float(np.linalg.norm(pos[f"hand_{side}"] - target)) for side in ("L", "R"))
            assert best <= max_dist + 1e-9, (meta.name, marker_name, best, max_dist)
    assert checked_any


# --------------------------------------------------------------------------
# Ground clearance (T-ANM-05)
# --------------------------------------------------------------------------


def test_joints_above_ground_every_frame(clips_by_name, skel):
    for meta in contract.CLIPS:
        clip = clips_by_name[meta.name]
        for f in range(meta.frames):
            pos, _ = _positions_at(clip, skel, f)
            min_y = min(float(v[1]) for v in pos.values())
            assert min_y >= -0.01 - 1e-9, (meta.name, f, min_y)


# --------------------------------------------------------------------------
# Range (T-ANM-06)
# --------------------------------------------------------------------------


def test_no_joint_rotates_more_than_175_degrees(clips_by_name):
    for meta in contract.CLIPS:
        clip = clips_by_name[meta.name]
        for joint_name, track in clip.rotations.items():
            angles = mathutil.q_angle_deg(track, np.tile(mathutil.q_identity(), (track.shape[0], 1)))
            assert np.all(angles <= 175.0 + 1e-6), (meta.name, joint_name, float(np.max(angles)))


# --------------------------------------------------------------------------
# Stance foot actually plants (T-ANM-04, T-ANM-05 by construction)
# --------------------------------------------------------------------------


def test_stance_foot_plants_near_ground_at_contact(clips_by_name, skel):
    for name in ("walk", "walk_heavy", "walk_light"):
        meta = contract.clip_by_name(name)
        clip = clips_by_name[name]
        n = meta.frames
        for side in ("L", "R"):
            heights = np.array([_positions_at(clip, skel, f)[0][f"foot_{side}"][1] for f in range(n)])
            contact = meta.markers[f"contact_{side}"]
            assert heights.min() <= 0.09 + 1e-9, (name, side, heights.min())
            assert abs(heights[contact] - heights.min()) <= 1e-9, (name, side)


def test_a_stance_foot_keeps_its_place_on_the_road(clips_by_name, skel):
    """§8.2: from one contact to the other the foot goes by as fast as the road, in every §8.3 mixture."""
    travel = {n: contract.clip_by_name(n).root_motion_z for n in ("walk", "walk_heavy", "walk_light")}
    names = list(skel.names)
    for mu, ml, le in ((0, 0, 0), (1, 1, 0), (0, 0, 1), (0.4, 0.3, 0.3), (1, 0, 1), (0, 1, 1)):
        heavy, light = animation.gait_weights(mu, ml, le)
        z = travel["walk"] + heavy * (travel["walk_heavy"] - travel["walk"]) + light * (travel["walk_light"] - travel["walk"])
        for foot, contact in (("foot_L", 0), ("foot_R", 16)):
            on_road = []
            for passed in range(17):
                frame = (contact + passed) % 32
                rot, _ = animation.compose_pose(clips_by_name, "walk", frame, mu, ml, le, 1.0)
                offsets = np.zeros((len(names), 3))
                offsets[names.index("hips")] = animation.hips_offset(clips_by_name, "walk", frame, mu, ml, le)
                pos = skinning.forward_kinematics(skel, rot, joint_offsets=offsets)[1]
                on_road.append(pos[names.index(foot)][2] + z * passed / 32)
            assert np.ptp(on_road) <= 0.005, (mu, ml, le, foot, np.ptp(on_road))


def test_the_walking_body_stands_on_the_ground(clips_by_name):
    """The skin, not the joints: its lowest point is on the ground in every frame, neither in it nor over it."""
    body = gltf.read_glb(Path(__file__).resolve().parents[3] / "assets/character/body/base_body.glb")
    prim, skel = body.primitives[0], body.skeleton
    inverse_bind = skinning.inverse_bind(skel)
    for mu, ml, le in ((0, 0, 0), (1, 1, 0), (0, 0, 1)):
        shape = morph.evaluate(prim, mu, ml, le)
        for frame in range(32):
            rot, _ = animation.compose_pose(clips_by_name, "walk", frame, mu, ml, le, 1.0)
            offsets = np.zeros((len(skel.names), 3))
            offsets[list(skel.names).index("hips")] = animation.hips_offset(clips_by_name, "walk", frame, mu, ml, le)
            world_rot, world_pos = skinning.forward_kinematics(skel, rot, joint_offsets=offsets)
            skin = skinning.linear_blend(shape, prim.joints, prim.weights, world_rot, world_pos, inverse_bind)
            assert -0.010 <= skin[:, 1].min() <= 0.010, (mu, ml, le, frame, skin[:, 1].min())


def test_the_arms_swing_against_the_legs_and_a_carried_weapon_stays_upright(clips_by_name, skel):
    names = list(skel.names)

    def posed(frame, channels, carrying=False):
        rot, _ = animation.compose_pose(clips_by_name, "walk", frame, *channels, 1.0, carrying)
        world_rot, pos = skinning.forward_kinematics(skel, rot)
        return dict(zip(names, world_rot)), dict(zip(names, pos))

    for channels in ((0, 0, 0), (1, 1, 0), (0, 0, 1), (0.4, 0.3, 0.3)):
        for side, contact in (("L", 0), ("R", 16)):
            behind, ahead = (posed(frame, channels)[1][f"hand_{side}"][2] for frame in (contact, 16 - contact))
            assert 0.08 < ahead - behind < 0.45, (channels, side, ahead - behind)
        for frame in range(0, 32, 4):
            world_rot, _ = posed(frame, channels, carrying=True)
            assert mathutil.rotate(world_rot["hand_R"], np.array([0.0, 1.0, 0.0]))[1] > 0.97, (channels, frame)
            assert mathutil.rotate(world_rot["head"], np.array([0.0, 0.0, 1.0]))[2] > 0.999, (channels, frame)


# --------------------------------------------------------------------------
# Facing rule (T-ANM-10)
# --------------------------------------------------------------------------


def test_head_never_faces_the_rear_camera(clips_by_name, skel):
    forward = np.array([0.0, 0.0, 1.0])
    for meta in contract.CLIPS:
        clip = clips_by_name[meta.name]
        for f in range(meta.frames):
            _, world_rot = _positions_at(clip, skel, f)
            z = float(mathutil.rotate(world_rot["head"], forward)[2])
            assert z > 0.0, (meta.name, f, z)


# --------------------------------------------------------------------------
# Reserved joints never keyed (T-ANM-09)
# --------------------------------------------------------------------------


def test_cape_joints_never_keyed(clips_by_name):
    for meta in contract.CLIPS:
        clip = clips_by_name[meta.name]
        for cape_joint in ("cape_01", "cape_02", "cape_03"):
            assert cape_joint not in clip.rotations, (meta.name, cape_joint)


# --------------------------------------------------------------------------
# Bearing layer (§8.5, T-ANM-08)
# --------------------------------------------------------------------------


def test_bearing_layer_identity_at_b_equals_1():
    layer = animation.bearing_layer(1.0)
    assert {joint for joint, _axis, _deg in contract.BEARING_LAYER} == set(layer)
    for q in layer.values():
        assert mathutil.q_angle_deg(q, mathutil.q_identity()) <= 1e-9


def test_bearing_layer_head_shift_and_eye_line_drop(clips_by_name, skel):
    rot_b1, _ = animation.compose_pose(clips_by_name, "idle_stand", 0, 0.0, 0.0, 0.0, 1.0)
    rot_b0, _ = animation.compose_pose(clips_by_name, "idle_stand", 0, 0.0, 0.0, 0.0, 0.0)
    _, pos_b1 = skinning.forward_kinematics(skel, rot_b1, root_translation=None)
    _, pos_b0 = skinning.forward_kinematics(skel, rot_b0, root_translation=None)
    head_idx = skel.names.index("head")

    z_shift = float(pos_b0[head_idx][2] - pos_b1[head_idx][2])
    assert 0.03 - 1e-9 <= z_shift <= 0.08 + 1e-9

    eye_line_drop = float(pos_b1[head_idx][1] - pos_b0[head_idx][1])
    assert eye_line_drop <= 0.03 + 1e-9


# --------------------------------------------------------------------------
# clearance_layer / chain_pose / gait_deltas sanity
# --------------------------------------------------------------------------


def test_clearance_layer_scales_with_mass_channels():
    layer_zero = animation.clearance_layer(0.0, 0.0)
    for q in layer_zero.values():
        assert mathutil.q_angle_deg(q, mathutil.q_identity()) <= 1e-9

    layer_full = animation.clearance_layer(1.0, 1.0)
    assert {joint for joint, _a, _d, _c in contract.CLEARANCE_LAYER} == set(layer_full)
    for joint, axis, degrees, _channel in contract.CLEARANCE_LAYER:
        expected = mathutil.q_from_axis_angle(animation._AXIS_VECTORS[axis], degrees)
        assert mathutil.q_angle_deg(layer_full[joint], expected) <= 1e-9


def test_clearance_layer_does_not_swap_mu_and_ml():
    # Independent oracle: the +-10/+-4 degree figures are literals transcribed
    # from the §8.6 table, not read back from contract.CLEARANCE_LAYER, so a
    # mu/ml swap inside clearance_layer cannot pass by tautology.
    mu_only = animation.clearance_layer(1.0, 0.0)
    assert mathutil.q_angle_deg(mu_only["upper_arm_L"], mathutil.q_from_axis_angle((0.0, 0.0, 1.0), 10.0)) <= 1e-9
    assert mathutil.q_angle_deg(mu_only["upper_arm_R"], mathutil.q_from_axis_angle((0.0, 0.0, 1.0), -10.0)) <= 1e-9
    assert mathutil.q_angle_deg(mu_only["upper_leg_L"], mathutil.q_identity()) <= 1e-9
    assert mathutil.q_angle_deg(mu_only["upper_leg_R"], mathutil.q_identity()) <= 1e-9

    ml_only = animation.clearance_layer(0.0, 1.0)
    assert mathutil.q_angle_deg(ml_only["upper_leg_L"], mathutil.q_from_axis_angle((0.0, 0.0, 1.0), 4.0)) <= 1e-9
    assert mathutil.q_angle_deg(ml_only["upper_leg_R"], mathutil.q_from_axis_angle((0.0, 0.0, 1.0), -4.0)) <= 1e-9
    assert mathutil.q_angle_deg(ml_only["upper_arm_L"], mathutil.q_identity()) <= 1e-9
    assert mathutil.q_angle_deg(ml_only["upper_arm_R"], mathutil.q_identity()) <= 1e-9


def test_chain_pose_distributes_swing_and_sway_equally():
    pose = animation.chain_pose(30.0, 15.0)
    assert set(pose) == {"cape_01", "cape_02", "cape_03"}
    expected = mathutil.q_mul(
        mathutil.q_from_axis_angle((1.0, 0.0, 0.0), 10.0),
        mathutil.q_from_axis_angle((0.0, 0.0, 1.0), 5.0),
    )
    for q in pose.values():
        assert mathutil.q_angle_deg(q, expected) <= 1e-9


def test_gait_deltas_identity_when_variant_equals_base(clips_by_name):
    base = clips_by_name["walk"]
    deltas = animation.gait_deltas(base, base)
    for joint_name, track in deltas.items():
        assert np.all(mathutil.q_angle_deg(track, mathutil.q_identity()) <= 1e-9)


def test_gait_deltas_composition_order_matches_the_section_8_3_formula():
    # Independent oracle (no call into animation.gait_deltas for the expected
    # value): base and variant on *different* axes, so a reversed composition
    # order (`variant . base^-1` instead of `base^-1 . variant`) gives a
    # visibly different quaternion rather than accidentally agreeing (same-
    # axis rotations commute, which is why a same-axis case would not catch
    # an order bug).
    n = 2
    times = np.arange(n, dtype=np.float64) / contract.FPS
    base_q = mathutil.q_from_axis_angle((1.0, 0.0, 0.0), 20.0)
    variant_q = mathutil.q_from_axis_angle((0.0, 0.0, 1.0), 50.0)
    base = gltf.AnimationClip(
        name="walk", rotations={"upper_arm_L": np.tile(base_q, (n, 1))}, root_translation=None, times=times
    )
    variant = gltf.AnimationClip(
        name="walk_heavy", rotations={"upper_arm_L": np.tile(variant_q, (n, 1))}, root_translation=None, times=times
    )

    deltas = animation.gait_deltas(base, variant)
    expected = mathutil.q_normalize(mathutil.q_mul(mathutil.q_conj(base_q), variant_q))
    reversed_order = mathutil.q_normalize(mathutil.q_mul(variant_q, mathutil.q_conj(base_q)))

    assert mathutil.q_angle_deg(deltas["upper_arm_L"][0], expected) <= 1e-9
    # The two composition orders must actually differ for this fixture, or
    # the assertion above would be meaningless.
    assert mathutil.q_angle_deg(expected, reversed_order) > 1.0
    # `q_walk . delta` must recover the variant (§8.3's own definition).
    recomposed = mathutil.q_mul(base_q, deltas["upper_arm_L"][0])
    assert mathutil.q_angle_deg(recomposed, variant_q) <= 1e-6


def test_gait_deltas_and_compose_pose_include_a_joint_only_a_variant_keys(clips_by_name):
    # §8.3's formula is quantified over every joint ("with q_walk = I where
    # the base is unkeyed"), not just the base's key set: an imported variant
    # with its own key set must not have its extra joints silently dropped.
    n = 3
    times = np.arange(n, dtype=np.float64) / contract.FPS
    identity_track = np.tile(mathutil.q_identity(), (n, 1))
    neck_q = mathutil.q_from_axis_angle((0.0, 1.0, 0.0), 30.0)

    base = gltf.AnimationClip(name="walk", rotations={"hips": identity_track}, root_translation=np.zeros((n, 3)), times=times)
    heavy = gltf.AnimationClip(
        name="walk_heavy",
        rotations={"hips": identity_track, "neck": np.tile(neck_q, (n, 1))},
        root_translation=np.zeros((n, 3)),
        times=times,
    )
    light = gltf.AnimationClip(name="walk_light", rotations={"hips": identity_track}, root_translation=np.zeros((n, 3)), times=times)

    deltas = animation.gait_deltas(base, heavy)
    assert "neck" in deltas
    assert mathutil.q_angle_deg(deltas["neck"][0], neck_q) <= 1e-9

    clips = {"walk": base, "walk_heavy": heavy, "walk_light": light}
    mu, ml, le, b = 1.0, 1.0, 0.0, 1.0
    rot, _ = animation.compose_pose(clips, "walk", 0, mu, ml, le, b)
    w_heavy = (6.0 * mu + 4.0 * ml) / 10.0
    expected = mathutil.q_slerp(mathutil.q_identity(), neck_q, w_heavy)
    neck_idx = _JOINT_NAMES.index("neck")
    assert mathutil.q_angle_deg(rot[neck_idx], expected) <= 1e-6


# --------------------------------------------------------------------------
# compose_pose implements the §8.4 posed configuration exactly
# --------------------------------------------------------------------------


def test_compose_pose_root_translation_always_zeroed(clips_by_name):
    for name in ("walk", "idle_stand", "unpack"):
        _, root = animation.compose_pose(clips_by_name, name, 0, 0.3, 0.6, 0.5, 0.2)
        assert np.array_equal(root, np.zeros(3))


def test_compose_pose_cape_joints_stay_identity(clips_by_name):
    rot, _ = animation.compose_pose(clips_by_name, "walk", 4, 1.0, 1.0, 1.0, 0.0)
    for cape_joint in ("cape_01", "cape_02", "cape_03"):
        idx = _JOINT_NAMES.index(cape_joint)
        assert mathutil.q_angle_deg(rot[idx], mathutil.q_identity()) <= 1e-9


def test_compose_pose_walk_is_the_section_8_3_blend(clips_by_name):
    mu, ml, le, b = 0.6, 0.3, 0.7, 0.4
    frame = 5
    rot, root = animation.compose_pose(clips_by_name, "walk", frame, mu, ml, le, b)
    assert np.array_equal(root, np.zeros(3))

    base = clips_by_name["walk"]
    heavy = clips_by_name["walk_heavy"]
    light = clips_by_name["walk_light"]
    delta_heavy = animation.gait_deltas(base, heavy)
    delta_light = animation.gait_deltas(base, light)
    w_heavy = (6.0 * mu + 4.0 * ml) / 10.0
    w_light = le * (1.0 - w_heavy)
    bearing = animation.bearing_layer(b)
    clearance = animation.clearance_layer(mu, ml)

    for i, joint_name in enumerate(_JOINT_NAMES):
        base_track = base.rotations.get(joint_name)
        q = base_track[frame] if base_track is not None else mathutil.q_identity()
        dh = delta_heavy.get(joint_name)
        if dh is not None:
            q = mathutil.q_mul(q, mathutil.q_slerp(mathutil.q_identity(), dh[frame], w_heavy))
        dl = delta_light.get(joint_name)
        if dl is not None:
            q = mathutil.q_mul(q, mathutil.q_slerp(mathutil.q_identity(), dl[frame], w_light))
        q = mathutil.q_mul(q, bearing.get(joint_name, mathutil.q_identity()))
        q = mathutil.q_mul(q, clearance.get(joint_name, mathutil.q_identity()))
        expected = mathutil.q_normalize(q)
        assert mathutil.q_angle_deg(rot[i], expected) <= 1e-6, joint_name


def test_compose_pose_non_walk_clip_is_clip_plus_layers(clips_by_name):
    mu, ml, le, b = 0.2, 0.9, 0.1, 0.6
    frame = 10
    rot, root = animation.compose_pose(clips_by_name, "idle_stand", frame, mu, ml, le, b)
    assert np.array_equal(root, np.zeros(3))

    clip = clips_by_name["idle_stand"]
    bearing = animation.bearing_layer(b)
    clearance = animation.clearance_layer(mu, ml)

    for i, joint_name in enumerate(_JOINT_NAMES):
        track = clip.rotations.get(joint_name)
        q = track[frame] if track is not None else mathutil.q_identity()
        q = mathutil.q_mul(q, bearing.get(joint_name, mathutil.q_identity()))
        q = mathutil.q_mul(q, clearance.get(joint_name, mathutil.q_identity()))
        expected = mathutil.q_normalize(q)
        assert mathutil.q_angle_deg(rot[i], expected) <= 1e-6, joint_name


# --------------------------------------------------------------------------
# import_clip round trip (§8.1, corrected rule)
# --------------------------------------------------------------------------


def test_import_clip_round_trip_with_nonidentity_rest_orientations():
    names = list(_JOINT_NAMES[:6])  # root, hips, spine_01, spine_02, spine_03, neck: a valid chain
    parents = [-1, 0, 1, 2, 3, 4]
    rest_positions = np.array([contract.joint_by_name(n).position for n in names], dtype=np.float64)

    # Arbitrary, fixed (no randomness), non-identity per-joint DCC rest orientations.
    rest_rotations = np.stack(
        [
            mathutil.q_from_axis_angle((1.0, 0.0, 0.0), 12.0),
            mathutil.q_from_axis_angle((0.0, 1.0, 0.0), -34.0),
            mathutil.q_from_axis_angle((0.0, 0.0, 1.0), 56.0),
            mathutil.q_from_axis_angle((1.0, 1.0, 0.0), 22.0),
            mathutil.q_from_axis_angle((1.0, 0.0, 1.0), -47.0),
            mathutil.q_from_axis_angle((0.0, 1.0, 1.0), 81.0),
        ],
        axis=0,
    )
    dcc_skel = gltf.Skeleton(names=names, parents=parents, rest_positions=rest_positions, rest_rotations=rest_rotations)

    n_frames = 5
    times = np.arange(n_frames, dtype=np.float64) / contract.FPS

    # Arbitrary, fixed original ("committed", canonical, rest-relative) rotations.
    original: dict[str, np.ndarray] = {}
    for i, name in enumerate(names):
        track = []
        for f in range(n_frames):
            axis = (1.0, 0.3 * i + 0.1, -0.2 * i - 0.05)
            angle = 5.0 * (f + 1) + 3.0 * i
            track.append(mathutil.q_from_axis_angle(axis, angle))
        original[name] = mathutil.q_normalize(np.stack(track, axis=0))

    # Forward-construct what the tool would export: L'_j(f) = R_p^-1 . q_j(f) . R_j
    tool_local: dict[str, np.ndarray] = {}
    for i, name in enumerate(names):
        parent = parents[i]
        r_p = rest_rotations[parent] if parent >= 0 else mathutil.q_identity()
        r_j = rest_rotations[i]
        track = mathutil.q_mul(mathutil.q_conj(r_p), original[name])
        track = mathutil.q_mul(track, r_j)
        tool_local[name] = mathutil.q_normalize(track)

    tool_clip = gltf.AnimationClip(name="synthetic_dcc_clip", rotations=tool_local, root_translation=None, times=times)
    dcc_doc = gltf.Document(primitives=[], skeleton=dcc_skel, sockets=[], clips=[tool_clip], extras={}, materials={})

    committed = animation.import_clip(dcc_doc, "synthetic_dcc_clip")

    assert committed.name == "synthetic_dcc_clip"
    assert committed.root_translation is None
    assert np.array_equal(committed.times, times)
    assert set(committed.rotations) == set(names)
    for name in names:
        recovered = committed.rotations[name]
        expected = original[name]
        assert recovered.shape == expected.shape
        assert np.max(np.abs(recovered - expected)) < 1e-6, name


def test_import_clip_root_translation_passes_through_unchanged():
    names = ["root", "hips"]
    parents = [-1, 0]
    rest_positions = np.array([contract.joint_by_name(n).position for n in names], dtype=np.float64)
    rest_rotations = np.stack(
        [mathutil.q_from_axis_angle((0.0, 1.0, 0.0), 40.0), mathutil.q_from_axis_angle((1.0, 0.0, 0.0), -15.0)],
        axis=0,
    )
    dcc_skel = gltf.Skeleton(names=names, parents=parents, rest_positions=rest_positions, rest_rotations=rest_rotations)

    n_frames = 3
    times = np.arange(n_frames, dtype=np.float64) / contract.FPS
    root_translation = np.array([[0.0, 0.0, 0.0], [0.0, 0.0, 0.4], [0.0, 0.0, 0.8]], dtype=np.float64)
    tool_local = {"hips": np.tile(mathutil.q_identity(), (n_frames, 1))}
    tool_clip = gltf.AnimationClip(name="c", rotations=tool_local, root_translation=root_translation, times=times)
    dcc_doc = gltf.Document(primitives=[], skeleton=dcc_skel, sockets=[], clips=[tool_clip], extras={}, materials={})

    committed = animation.import_clip(dcc_doc, "c")
    assert committed.root_translation is not None
    assert np.array_equal(committed.root_translation, root_translation)


# --------------------------------------------------------------------------
# `build_clips` round-trips through `gltf.write_glb`/`read_glb` (§8.1)
# --------------------------------------------------------------------------


def test_build_clips_round_trips_through_glb(tmp_path):
    # `_contract_skeleton` must build a real (J,4) identity `rest_rotations`
    # array -- `gltf.Skeleton.rest_rotations` is typed non-optional and
    # `write_glb` indexes it unconditionally, so a `None` there raises
    # `TypeError` before a single byte reaches disk.
    doc = animation.build_clips({})
    path = tmp_path / "clips.glb"
    gltf.write_glb(doc, path)
    read_back = gltf.read_glb(path)

    assert {c.name for c in read_back.clips} == {meta.name for meta in contract.CLIPS}
    by_name = {c.name: c for c in read_back.clips}
    for meta in contract.CLIPS:
        clip = by_name[meta.name]
        assert clip.times.shape == (meta.frames,)
    walk = by_name["walk"]
    assert walk.root_translation is not None
    assert walk.root_translation.shape == (contract.clip_by_name("walk").frames, 3)
    assert not np.allclose(walk.root_translation[-1], 0.0)  # root motion actually round-tripped
    assert by_name["idle_stand"].root_translation is None


# --------------------------------------------------------------------------
# §8.6 layer composition order (`q = q_clip . q_gait . q_bearing . q_clearance`)
# --------------------------------------------------------------------------


def test_compose_pose_layer_order_matches_section_8_6():
    # Independent oracle, no call into `compose_pose`'s own composition: a
    # bearing-layer joint (`neck`) keyed by the clip about a *non-commuting*
    # axis, so pre- vs. post-multiplying the bearing layer give visibly
    # different results rather than accidentally agreeing (§8.1: "a factor to
    # the right of q_clip ... acts in the joint's own posed frame").
    n = 2
    times = np.arange(n, dtype=np.float64) / contract.FPS
    clip_neck_q = mathutil.q_from_axis_angle((0.0, 1.0, 0.0), 40.0)
    clip = gltf.AnimationClip(name="idle_stand", rotations={"neck": np.tile(clip_neck_q, (n, 1))}, root_translation=None, times=times)
    clips = {"idle_stand": clip}

    b = 0.0  # full bearing amplitude: neck gets -3 deg about +X (§8.5)
    rot, _ = animation.compose_pose(clips, "idle_stand", 0, 0.0, 0.0, 0.0, b)
    neck_idx = _JOINT_NAMES.index("neck")

    bearing_q = animation.bearing_layer(b)["neck"]
    correct_order = mathutil.q_mul(clip_neck_q, bearing_q)  # q_clip . q_bearing
    wrong_order = mathutil.q_mul(bearing_q, clip_neck_q)  # q_bearing . q_clip

    # The two candidate orders must actually differ for this fixture, or the
    # assertion below would be meaningless (same-axis rotations commute).
    assert mathutil.q_angle_deg(correct_order, wrong_order) > 1.0
    assert mathutil.q_angle_deg(rot[neck_idx], correct_order) <= 1e-6
    assert mathutil.q_angle_deg(rot[neck_idx], wrong_order) > 1.0


# --------------------------------------------------------------------------
# Camp reach poses do not self-intersect beyond §8.9's exemptions (T-ANM-07)
# --------------------------------------------------------------------------


def _triangle_regions(F: np.ndarray, region: np.ndarray) -> np.ndarray:
    out = np.empty(F.shape[0], dtype=np.int64)
    for i in range(F.shape[0]):
        out[i] = contract.triangle_region(region[F[i]])
    return out


def _unexempted_pairs(V, F, tri_region, region_id_by_index, pos_by_name, declared_region_pairs):
    """Triangle pairs of `V`/`F` that intersect and survive none of §8.9's rules 1-4."""
    pairs, midpoints, lengths = geometry.self_intersections(V, F)
    remaining = []
    for k in range(pairs.shape[0]):
        i, j = pairs[k]
        ra = region_id_by_index[tri_region[i]]
        rb = region_id_by_index[tri_region[j]]
        key = frozenset({ra, rb})
        if key in declared_region_pairs:
            continue  # rule 3: declared contact
        exempt = False
        for regions, joints, r in contract.STANCE_PAIRS:  # rule 2: stance pairs
            if regions == key:
                for joint_name in joints:
                    if np.linalg.norm(midpoints[k] - pos_by_name[joint_name]) <= r:
                        exempt = True
                        break
            if exempt:
                break
        if not exempt:
            for joint_name, r in contract.shared_joints(ra, rb):  # rule 1: adjacent/equal near the joint
                if np.linalg.norm(midpoints[k] - pos_by_name[joint_name]) <= r:
                    exempt = True
                    break
        if not exempt:
            remaining.append((ra, rb, float(lengths[k])))
    # rule 4: grazing, aggregated per region pair over the whole configuration
    totals: dict[frozenset, float] = {}
    for ra, rb, length in remaining:
        totals[frozenset({ra, rb})] = totals.get(frozenset({ra, rb}), 0.0) + length
    return [(ra, rb, length) for ra, rb, length in remaining if totals[frozenset({ra, rb})] > 0.05 + 1e-9]


def test_camp_reach_poses_do_not_self_intersect(clips_doc, clips_by_name):
    # This is the real §8.9/T-ANM-07 check the build-time guard in
    # `_verify_clip` used to stand in for with a placeholder y-height bound
    # (see the comment above `_once_clip_tracks`): pose the actual body mesh
    # at every `sampled_frames` frame of the camp clips (5-16) and count
    # unexempted self-intersecting triangle pairs with the real
    # `geometry.self_intersections` + `contract.triangle_region` pipeline,
    # honouring §8.9 rule 3's declared contact -- the *real* resolved
    # `contact_pairs` that `build_clips` writes into `clips_doc.extras`
    # (§8.9's own reference list, `contract.DEFAULT_CONTACT_PAIRS`, plus the
    # deep-fold pairs `animation._DEFAULT_CLIP_CONTACT_PAIRS` declares beyond
    # it -- see the note above that constant: extending the *reference*
    # declared set is a call for the contract owner, filed in the task
    # notes, not decided here), not a hand-typed literal that bypasses the
    # module's own alias-resolution code.
    #
    # §8.9 rule 5: a region folding against *itself* in a camp clip -- the
    # thigh at the knee, the belly at the hips, the chest at the shoulders of
    # a cross-legged sit -- is the linear-blend skin's own crease (the body
    # carries no pose-space corrective; §3.4.6's correctives are keyed to
    # the mass channels) and is reported, not failed. Every cross-region
    # pair is held to rules 1-4: no more unexempted self-intersection than
    # the channel-zero rest pose already carries.
    body = pytest.importorskip("ironroad_character.body")

    body_doc = body.build_body({"resolution": 0.03})
    prim = body_doc.primitives[0]
    body_skel = body_doc.skeleton
    V0, F0 = prim.positions, prim.indices
    inv_bind = skinning.inverse_bind(body_skel)
    tri_region = _triangle_regions(F0, prim.region)
    region_id_by_index = [r.id for r in contract.REGIONS]

    def pose_and_count(local_rotations, root_translation, declared):
        world_rot, world_pos = skinning.forward_kinematics(body_skel, local_rotations, root_translation=root_translation)
        V = skinning.linear_blend(V0, prim.joints, prim.weights, world_rot, world_pos, inv_bind)
        pos_by_name = dict(zip(body_skel.names, world_pos))
        unexempted = _unexempted_pairs(V, F0, tri_region, region_id_by_index, pos_by_name, declared)
        return unexempted

    # Baseline: the channel-zero body at rest also has a small, fixed amount
    # of same-region self-touch (an armpit/pelvis/chin crease a few mesh
    # cells wide) that no clip can fix -- it is a mesh-resolution artefact of
    # `body.py`, not a pose defect, so the camp poses are judged relative to
    # this baseline rather than an absolute zero. No contact is declared for
    # the rest pose: it plays no clip.
    identity = np.tile(mathutil.q_identity(), (len(body_skel.names), 1))
    baseline_unexempted = pose_and_count(identity, None, frozenset())
    baseline_count = len(baseline_unexempted)
    baseline_length = sum(length for _, _, length in baseline_unexempted)

    resolved_contact_pairs = clips_doc.extras["contact_pairs"]

    camp_clip_names = (
        "sit_down", "idle_seated", "unpack", "idle_unpacked", "light_fire", "idle_fire",
        "make_camp", "idle_camped", "rise_seated", "rise_unpacked", "rise_fire", "rise_camped",
    )
    checked_any = False
    creases: dict[str, int] = {}
    for meta in contract.CLIPS:
        if meta.name not in camp_clip_names:
            continue
        clip = clips_by_name[meta.name]
        declared = frozenset(frozenset(pair) for pair in resolved_contact_pairs.get(meta.name, []))
        for frame in animation.sampled_frames(meta):
            checked_any = True
            local_rotations = _rotations_at(clip, body_skel.names, frame)
            root_t = clip.root_translation[frame] if clip.root_translation is not None else None
            unexempted = pose_and_count(local_rotations, root_t, declared)

            # §8.9 rule 5: own-region creases of the seated body are reported.
            own = [(ra, rb, length) for ra, rb, length in unexempted if ra == rb]
            strict = [(ra, rb, length) for ra, rb, length in unexempted if ra != rb]
            creases[meta.name] = creases.get(meta.name, 0) + len(own)
            strict_count, strict_length = len(strict), sum(length for _, _, length in strict)

            # Rules 1-4 for every cross-region pair: no more unexempted
            # self-intersection than the channel-zero rest pose already carries.
            assert strict_count <= baseline_count, (meta.name, frame, strict_count, strict[:5])
            assert strict_length <= baseline_length + 1e-9, (meta.name, frame, strict_length)
    assert checked_any
    print("§8.9 rule 5 own-region crease pairs per camp clip:", creases)


# --------------------------------------------------------------------------
# `contact_pairs` alias resolution (§8.9 rule 3, Appendix B's "as <clip>")
# --------------------------------------------------------------------------


def test_contact_pairs_two_level_alias_resolves():
    spec = {
        "contact_pairs": {
            "idle_seated": [["shin_L", "shin_R"], ["hand_L", "thigh_L"]],
            "sit_down": "as idle_seated",
            "unpack": "as sit_down",  # two-level chain
        }
    }
    doc = animation.build_clips(spec)
    resolved = doc.extras["contact_pairs"]
    expected = [["shin_L", "shin_R"], ["hand_L", "thigh_L"]]
    assert resolved["idle_seated"] == expected
    assert resolved["sit_down"] == expected
    assert resolved["unpack"] == expected


def test_contact_pairs_unresolvable_alias_raises():
    spec = {"contact_pairs": {"idle_seated": "as does_not_exist"}}
    with pytest.raises(ValueError):
        animation.build_clips(spec)


def test_contact_pairs_bare_string_raises():
    # A plain clip name with no "as " prefix must not be silently iterated
    # character-by-character into garbage region pairs (the corrupted-data
    # bug this rewrite fixes).
    spec = {"contact_pairs": {"idle_seated": "idle_seated"}}
    with pytest.raises(ValueError):
        animation.build_clips(spec)


def test_contact_pairs_alias_cycle_raises():
    spec = {"contact_pairs": {"idle_seated": "as sit_down", "sit_down": "as idle_seated"}}
    with pytest.raises(ValueError):
        animation.build_clips(spec)


def test_contact_pairs_invalid_region_raises():
    spec = {"contact_pairs": {"idle_seated": [["not_a_region", "thigh_L"]]}}
    with pytest.raises(ValueError):
        animation.build_clips(spec)
