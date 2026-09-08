"""Independent source checks for the four-clip animation study.

IRONROAD_LOCOMOTION_SOURCE=/tmp/pelvis.source.glb .venv-body-source/bin/python -m \
    pytest tools/character/tests_source/test_locomotion_source.py -q

The fixed-pelvis limitation and the existing importer's lost hips channel are
recorded explicitly. Passing these study tests does not complete VS-02, adapt
camp endpoints, validate fitted clothing or approve the art.
"""
from __future__ import annotations

import hashlib
import importlib.util
import math
import os
from pathlib import Path
import subprocess
import sys

import numpy as np
import pytest

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tools/character"))
sys.path.insert(0, str(REPO / "tools/character/scripts"))
from ironroad_character import animation, body, contract, gltf, mathutil, morph, skinning, validate
from source_intersections import self_intersections as _chunked_self_intersections
from tests import test_animation_build as gates

SPEC = importlib.util.spec_from_file_location("locomotion_author", REPO / "tools/character/blender/locomotion.py")
author = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(author)
BLENDER = Path(os.environ.get("IRONROAD_BLENDER", "/Applications/Blender.app/Contents/MacOS/Blender"))


def _generate(path, pelvis_study=False):
    command = [str(BLENDER), "--factory-startup", "-b", "--python-exit-code", "1", "--python",
               str(REPO / "tools/character/blender/locomotion.py"), "--", "--out", str(path)]
    if pelvis_study:
        command.append("--pelvis-study")
    result = subprocess.run(command, cwd=REPO, capture_output=True, text=True, timeout=90)
    assert result.returncode == 0, result.stdout[-4000:] + result.stderr[-4000:]
    assert path.is_file(), result.stdout[-4000:]


@pytest.fixture(scope="module")
def source_path(tmp_path_factory):
    configured = os.environ.get("IRONROAD_LOCOMOTION_SOURCE")
    committed = REPO / "assets/character/sources/locomotion.source.glb"
    if configured or committed.is_file():
        path = Path(configured) if configured else committed
        assert path.is_file(), path
        return path
    if not BLENDER.is_file():
        pytest.skip("Set IRONROAD_LOCOMOTION_SOURCE or install Blender to generate the study")
    path = tmp_path_factory.mktemp("locomotion-source") / "fixed.source.glb"
    _generate(path)
    return path


@pytest.fixture(scope="module")
def source(source_path):
    return gltf.read_glb(source_path)


@pytest.fixture(scope="module")
def real_body():
    path = Path(os.environ.get("IRONROAD_BODY_SOURCE", str(REPO / "assets/character/sources/base_body.source.glb")))
    return body.sculpted_body({"source": gltf.read_glb(path)})


def _record(doc):
    return doc.extras.get("ironroad", doc.extras)


def _pose(doc, name, frame, *, growth=None, in_place=False):
    clips = {clip.name: clip for clip in doc.clips}
    clip = clips[name]
    frame %= len(clip.times)
    hips = clip.hips_translation[frame] if clip.hips_translation is not None else np.zeros(3)
    if growth is None:
        rotations = animation._rotations_at_frame(clip, tuple(doc.skeleton.names), frame)
        root = clip.root_translation[frame] if clip.root_translation is not None else np.zeros(3)
    else:
        mu, ml, le, bearing = growth
        rotations, root = animation.compose_pose(clips, name, frame, mu, ml, le, bearing)
        if name == "walk":
            wh = (6 * mu + 4 * ml) / 10
            wl = le * (1 - wh)
            for variant, weight in (("walk_heavy", wh), ("walk_light", wl)):
                track = clips[variant].hips_translation
                other = track[frame] if track is not None else np.zeros(3)
                hips = hips + weight * (other - (clip.hips_translation[frame]
                                                if clip.hips_translation is not None else np.zeros(3)))
            distance = 1.28 + wh * (1.18 - 1.28) + wl * (1.36 - 1.28)
            root = np.array([0., 0., distance * frame / 32])
    offsets = np.zeros((26, 3))
    offsets[doc.skeleton.names.index("hips")] = hips
    return skinning.forward_kinematics(doc.skeleton, rotations,
                                      root_translation=np.zeros(3) if in_place else root,
                                      joint_offsets=offsets)


def _left_stance(doc, name="walk", growth=None):
    index = doc.skeleton.names.index("foot_L")
    return np.array([_pose(doc, name, frame, growth=growth)[1][index] for frame in range(17)])


def _assert_planted(points, tolerance=.003):
    drift = np.linalg.norm(points - points[0], axis=1).max()
    assert drift <= tolerance, f"world-space stance drift {drift:.6f} m > {tolerance:.3f} m"


def test_source_scope_provenance_and_canonical_rest(source):
    record = _record(source)
    assert record["authoring"]["scope"] == list(author.CLIP_NAMES)
    assert [clip.name for clip in source.clips] == list(author.CLIP_NAMES)
    assert record["authoring"]["stage"] == 2
    assert record["authoring"]["sampled_from_blender"] is True
    assert record["authoring"]["complete_registered_set"] is False
    assert record["authoring"]["art_approved"] is False
    assert record["authoring"]["in_game"] is False
    assert record["authoring"]["camp_endpoint_adaptation_required"] is True
    assert record["authoring"]["rest_frames"] == "canonical_identity"
    assert not source.primitives and not source.materials
    expected = author._rig.registry_skeleton()
    assert source.skeleton.names == expected.names
    assert source.skeleton.parents == expected.parents
    assert np.allclose(source.skeleton.rest_positions, expected.rest_positions, atol=1e-6)
    assert np.allclose(source.skeleton.rest_rotations, expected.rest_rotations, atol=1e-7)
    for path, digest in record["authoring"]["inputs"].items():
        assert hashlib.sha256((REPO / path).read_bytes()).hexdigest() == digest, path


def test_exact_sampling_root_profiles_markers_and_no_reserved_channels(source):
    pelvis_study = _record(source)["authoring"]["pelvis_study"]
    assert _record(source)["authoring"]["requires_contract_amendment"] is pelvis_study
    for clip in source.clips:
        meta = contract.clip_by_name(clip.name)
        assert np.allclose(clip.times, np.arange(meta.frames) / 30, atol=1e-6)
        assert _record(source)["registry"][clip.name]["markers"] == dict(meta.markers)
        for name, track in clip.rotations.items():
            assert name not in author._rig.NON_DEFORMING
            assert track.shape == (meta.frames, 4)
            assert np.isfinite(track).all()
            assert np.allclose(np.linalg.norm(track, axis=1), 1, atol=1e-6)
            assert np.all(track[:, 3] >= 0)
            steps = mathutil.q_angle_deg(track[:-1], track[1:])
            wrap = mathutil.q_angle_deg(track[-1], track[0])
            assert wrap <= 2 * np.median(steps) + 2 + 1e-5, (clip.name, name, wrap)
        animation._verify_clip(meta, clip, source.skeleton)
        if clip.name.startswith("walk"):
            assert np.allclose(clip.root_translation[:, :2], 0, atol=1e-8)
            expected = meta.root_motion_z * np.arange(meta.frames) / meta.frames
            assert np.allclose(clip.root_translation[:, 2], expected, atol=1e-7)
            assert (clip.hips_translation is not None) is pelvis_study
            if pelvis_study:
                assert np.allclose(clip.hips_translation[:, (0, 2)], 0, atol=1e-7)
                assert np.all(clip.hips_translation[:, 1] >= -author.PELVIS_DROP_LIMIT)
                assert np.all(clip.hips_translation[:, 1] < 0)
        else:
            assert clip.root_translation is None and clip.hips_translation is None
    gates.test_contact_and_passing_markers({c.name: c for c in source.clips}, source.skeleton)


def test_import_preserves_canonical_quaternions_and_root(source):
    for clip in source.clips:
        imported = animation.import_clip(source, clip.name)
        for joint, track in clip.rotations.items():
            assert np.all(mathutil.q_angle_deg(track, imported.rotations[joint]) < 1e-5)
        if clip.root_translation is not None:
            assert np.array_equal(imported.root_translation, clip.root_translation)


def test_unchanged_camp_rises_do_not_chain_to_the_new_arm_posture(source):
    # This is a four-clip source, not a drop-in replacement for clips.glb.
    # The existing once clips must be adapted by their own author before
    # the production set can claim T-ANM-03 against the new idle frame zero.
    shipped = gltf.read_glb(REPO / "assets/character/body/clips.glb")
    idle = next(clip for clip in source.clips if clip.name == "idle_stand")
    target = animation._rotations_at_frame(idle, tuple(source.skeleton.names), 0)
    rises = [clip for clip in shipped.clips if clip.name.startswith("rise_")]
    assert len(rises) == 4
    for clip in rises:
        endpoint = animation._rotations_at_frame(clip, tuple(shipped.skeleton.names), len(clip.times) - 1)
        assert np.max(mathutil.q_angle_deg(endpoint, target)) > 30, clip.name


@pytest.mark.xfail(strict=True, reason="Existing animation.import_clip drops authored hips_translation; integration seam remains open")
def test_existing_importer_must_preserve_pelvis_track():
    clip = author.authored_clip("walk", pelvis_study=True)
    doc = gltf.Document([], author._rig.registry_skeleton(), [], [clip], {}, {})
    imported = animation.import_clip(doc, "walk")
    assert imported.hips_translation is not None
    assert np.array_equal(imported.hips_translation, clip.hips_translation)


def test_fixed_pelvis_cannot_reach_registered_grounded_stride():
    # At contact the no-skate half stance needs .32 m in front of the hip.
    # Flat soles require the ankle at .08 m; the hip is fixed at .94 m.
    required = math.hypot(.94 - .08, 1.28 / 4)
    assert required > .44 + .42 + .05  # 57.606 mm beyond the entire straight leg
    clip = author.authored_clip("walk", pelvis_study=False)
    doc = gltf.Document([], author._rig.registry_skeleton(), [], [clip], {}, {})
    points = _left_stance(doc)
    with pytest.raises(AssertionError, match="world-space stance drift"):
        _assert_planted(points)
    assert np.linalg.norm(points[-1] - points[0]) == pytest.approx(.44, abs=1e-6)


def test_pelvis_study_locks_the_whole_stance_without_root_double_travel():
    clips = [author.authored_clip(name, pelvis_study=True) for name in author.CLIP_NAMES]
    doc = gltf.Document([], author._rig.registry_skeleton(), [], clips, {}, {})
    for name in author.CLIP_NAMES[1:]:
        _assert_planted(_left_stance(doc, name), tolerance=1e-8)
        clip = next(c for c in clips if c.name == name)
        assert np.all(clip.hips_translation[:, 1] >= -author.PELVIS_DROP_LIMIT)
        assert np.all(clip.hips_translation[:, 1] < 0)
        assert np.all(clip.hips_translation[:, (0, 2)] == 0)
        # Deliberately add the root twice: marker-relative motion still looks
        # plausible, but this independent world-contact check must reject it.
        double_travel = _left_stance(doc, name) + clip.root_translation[:17]
        with pytest.raises(AssertionError, match="world-space stance drift"):
            _assert_planted(double_travel)


def test_hands_below_waist_and_gentle_elbows(source):
    for clip in source.clips:
        for frame in range(len(clip.times)):
            _, points = _pose(source, clip.name, frame)
            hips_y = points[source.skeleton.names.index("hips"), 1]
            for side in ("L", "R"):
                hand = points[source.skeleton.names.index(f"hand_{side}")]
                assert hand[1] < hips_y + .003, (clip.name, frame, side, hand[1], hips_y)
                assert abs(hand[0]) < .34, (clip.name, frame, side, hand)
                elbow = clip.rotations[f"lower_arm_{side}"][frame]
                assert 7. <= mathutil.q_angle_deg(elbow, mathutil.q_identity()) <= 15.


def test_idle_breath_and_weight_shift_move_rig_above_planted_feet(source):
    clip = next(c for c in source.clips if c.name == "idle_stand")
    points = np.array([_pose(source, clip.name, f)[1] for f in range(len(clip.times))])
    for side in ("L", "R"):
        index = source.skeleton.names.index(f"foot_{side}")
        assert np.max(np.linalg.norm(points[:, index] - points[0, index], axis=1)) < 2e-6
    head = points[:, source.skeleton.names.index("head")]
    assert .001 < np.ptp(head[:, 0]) < .015
    assert .001 < np.ptp(head[:, 2]) < .02


def test_linear_sampler_keeps_subframe_stance_contact(source):
    if not _record(source)["authoring"]["pelvis_study"]:
        pytest.skip("Fixed-pelvis study explicitly fails ground-relative stance locking")
    for clip in source.clips[1:]:
        feet = []
        for sample in np.arange(0, 16.001, .25):
            frame, blend = int(sample), sample % 1
            next_frame = (frame + 1) % 32
            first = animation._rotations_at_frame(clip, tuple(source.skeleton.names), frame)
            second = animation._rotations_at_frame(clip, tuple(source.skeleton.names), next_frame)
            rotations = mathutil.q_slerp(first, second, blend)
            offsets = np.zeros((26, 3))
            offsets[source.skeleton.names.index("hips")] = (
                clip.hips_translation[frame] * (1 - blend) + clip.hips_translation[next_frame] * blend)
            root = np.array([0., 0., contract.clip_by_name(clip.name).root_motion_z * sample / 32])
            _, points = skinning.forward_kinematics(source.skeleton, rotations,
                                                   root_translation=root, joint_offsets=offsets)
            feet.append(points[source.skeleton.names.index("foot_L")])
        _assert_planted(np.array(feet))


def test_six_frame_idle_to_walk_blend_keeps_joints_above_ground(source):
    clips = {clip.name: clip for clip in source.clips}
    idle, walk = clips["idle_stand"], clips["walk"]
    first = animation._rotations_at_frame(idle, tuple(source.skeleton.names), 0)
    second = animation._rotations_at_frame(walk, tuple(source.skeleton.names), 0)
    for frame in range(7):  # 0.2 seconds at the contract's 30 fps
        blend = frame / 6
        rotations = mathutil.q_slerp(first, second, blend)
        offsets = np.zeros((26, 3))
        if walk.hips_translation is not None:
            offsets[source.skeleton.names.index("hips")] = walk.hips_translation[0] * blend
        wr, wp = skinning.forward_kinematics(source.skeleton, rotations,
                                            root_translation=np.zeros(3), joint_offsets=offsets)
        assert np.min(wp[:, 1]) >= -.01
        assert mathutil.rotate(wr[source.skeleton.names.index("head")], np.array([0., 0., 1.]))[2] > 0


@pytest.mark.parametrize("growth", morph.CORNERS17)
def test_gait_layers_are_finite_and_surface_grounding_is_measured(source, real_body, growth):
    p, skel = real_body.primitives[0], real_body.skeleton
    shaped = morph.evaluate(p, *growth[:3])
    inverse = skinning.inverse_bind(skel)
    foot_index = next(i for i, region in enumerate(contract.REGIONS) if region.id == "foot_L")
    sole = (p.region == foot_index) & (p.positions[:, 1] <= .003)
    assert sole.sum() > 8
    points = []
    for frame in range(17):
        wr, wp = _pose(source, "walk", frame, growth=growth)
        posed = skinning.linear_blend(shaped, p.joints, p.weights, wr, wp, inverse)
        assert np.isfinite(posed).all()
        points.append(posed[sole])
    points = np.array(points)
    # The actual skinned sole, not just foot_L, is sampled. The two authoring
    # modes have different honest expectations; neither claims garment QA.
    ground = points[:, :, 1].min(axis=1)
    assert ground.min() >= -.01, (growth, ground.min())
    assert ground.max() < .02, (growth, ground.max())
    if _record(source)["authoring"]["pelvis_study"]:
        # Existing mass clearance can lift the outer foot slightly. Track a
        # particular sole vertex so movement cannot hide in a moving minimum.
        drifts = np.linalg.norm(points - points[0], axis=2).max(axis=0)
        assert drifts.max() < .012, (growth, drifts.max())
    else:
        assert np.linalg.norm(points[-1].mean(axis=0) - points[0].mean(axis=0)) > .35


def test_right_stance_accounts_for_one_root_wrap(source):
    for clip in source.clips[1:]:
        meta = contract.clip_by_name(clip.name)
        foot_index = source.skeleton.names.index("foot_R")
        points = []
        for absolute_frame in range(16, 33):
            _, joints = _pose(source, clip.name, absolute_frame)
            accumulated = np.array([0., 0., (absolute_frame // 32) * meta.root_motion_z])
            points.append(joints[foot_index] + accumulated)
        points = np.array(points)
        if _record(source)["authoring"]["pelvis_study"]:
            _assert_planted(points)
        else:
            expected = meta.root_motion_z * .5 - .2 * meta.root_motion_z / 1.28
            assert np.linalg.norm(points[-1] - points[0]) == pytest.approx(expected, abs=1e-6)


@pytest.mark.parametrize("growth", [(0., 0., 0., 1.), (1., 1., 1., 1.)])
@pytest.mark.parametrize("clip_name,frame", [("idle_stand", 0), ("idle_stand", 60),
                                            ("walk", 0), ("walk", 8), ("walk", 16), ("walk", 24)])
def test_scoped_collision_diagnostic_uses_existing_exemptions(source, real_body, growth, clip_name, frame):
    # A deliberately scoped diagnostic, not the full T-ANM-07 matrix. Standing
    # clips have no declared contact pairs and do not receive seated creases.
    p, skel = real_body.primitives[0], real_body.skeleton
    wr, wp = _pose(source, clip_name, frame, growth=growth, in_place=True)
    shaped = morph.evaluate(p, *growth[:3])
    posed = skinning.linear_blend(shaped, p.joints, p.weights, wr, wp, skinning.inverse_bind(skel))
    pairs, midpoints, lengths = _chunked_self_intersections(posed, p.indices)
    triangle_regions = validate._triangle_regions(p.indices, p.region)
    region_names = [region.id for region in contract.REGIONS]
    joint_positions = dict(zip(skel.names, wp))
    totals = {}
    for pair, midpoint, length in zip(pairs, midpoints, lengths):
        first, second = (region_names[triangle_regions[index]] for index in pair)
        if validate._region_pair_exempt_body(first, second, midpoint, joint_positions):
            continue
        key = tuple(sorted(set((first, second))))
        totals[key] = totals.get(key, 0.) + float(length)
    violations = {key: value for key, value in totals.items() if value > contract.GRAZE_MAX + 1e-9}
    assert not violations, {"clip": clip_name, "frame": frame, "growth": growth,
                            "intersecting_triangle_pairs": len(pairs), "unexempted_metres": violations,
                            "per_region_grazing_limit_m": contract.GRAZE_MAX}


@pytest.mark.skipif(not BLENDER.is_file(), reason="Blender authoring tool is not installed")
def test_fresh_blender_export_is_byte_identical(source_path, source, tmp_path):
    path = tmp_path / "repeat.source.glb"
    _generate(path, _record(source)["authoring"]["pelvis_study"])
    assert path.read_bytes() == source_path.read_bytes()
