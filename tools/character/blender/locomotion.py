# out: assets/character/sources/locomotion.source.glb
"""Author four locomotion study clips on the real Blender armature.

    Blender --factory-startup -b --python tools/character/blender/locomotion.py -- \
        --out /tmp/locomotion.source.glb

The default keeps the current contract's fixed pelvis. Its short grounded
stance cannot match the registered root distance; the report measures that
skating instead of treating marker conformance as a foot-contact pass.
``--pelvis-study`` is a separate, unapproved alternative requiring an explicit
contract amendment. It retains root travel and authors only a bounded hips-Y
offset. Neither mode changes the registered clip set or the remaining 13 clips.

Curves are authored as Blender quaternion/location keys on _rig's 26 bones,
then sampled back from Blender's evaluated pose. The exported source uses
canonical identity rest frames, so consumers may read its clips directly.
The current animation.import_clip discards hips translations; an integration
must fix that seam before importing the pelvis study through that function.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
from pathlib import Path
import sys

import numpy as np

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tools/character"))
sys.path.insert(0, str(Path(__file__).resolve().parent))

import _rig
from ironroad_character import animation, contract, gltf, mathutil, skinning

CLIP_NAMES = ("idle_stand", "walk", "walk_heavy", "walk_light")
DEFORMING = tuple(j.name for j in contract.JOINTS if j.name not in _rig.NON_DEFORMING)
PELVIS_DROP_LIMIT = .085
_IDENTITY = mathutil.q_identity()
_DOWN = np.array([0., -1., 0.])
_C2B = np.array([[1., 0., 0.], [0., 0., -1.], [0., 1., 0.]])


def _rot(axis, degrees):
    return mathutil.q_from_axis_angle(axis, degrees)


def _product(*values):
    result = _IDENTITY.copy()
    for value in values:
        result = mathutil.q_mul(result, value)
    return mathutil.q_normalize(result)


def _from_to(start, end):
    start = np.asarray(start, dtype=float)
    end = np.asarray(end, dtype=float)
    start /= np.linalg.norm(start)
    end /= np.linalg.norm(end)
    dot = float(np.clip(np.dot(start, end), -1., 1.))
    if dot > 1. - 1e-12:
        return _IDENTITY.copy()
    if dot < -1. + 1e-12:
        raise ValueError("The locomotion study never needs an antiparallel bone")
    cross = np.cross(start, end)
    return mathutil.q_normalize(np.r_[cross, 1. + dot])


def _leg(hip, ankle, hips_rotation):
    """Unclamped two-bone solve; an unreachable target is an authoring error."""
    first, second = .44, .42
    offset = np.asarray(ankle) - hip
    distance = float(np.linalg.norm(offset))
    if not abs(first - second) < distance < first + second:
        raise ValueError(f"Unreachable ankle target: {distance:.6f} m for .860 m leg")
    direction = offset / distance
    pole = np.array([0., 0., 1.])
    pole -= direction * np.dot(pole, direction)
    pole /= np.linalg.norm(pole)
    along = (first * first - second * second + distance * distance) / (2 * distance)
    knee = hip + direction * along + pole * math.sqrt(first * first - along * along)
    upper_world = _from_to(_DOWN.copy(), knee - hip)
    lower_world = _from_to(_DOWN.copy(), np.asarray(ankle) - knee)
    return (
        _product(mathutil.q_conj(hips_rotation), upper_world),
        _product(mathutil.q_conj(upper_world), lower_world),
        mathutil.q_conj(lower_world),  # horizontal sole in world space
    )


def foot_target(phase, distance, pelvis_study=False, lift=.06):
    """Canonical ankle path, relative to root; stance occupies phase [0, .5].

    Its stance is linear in z. The cubic return shares the endpoint velocity,
    avoiding the sudden stop of a cosine foot at contact. Its small overshoot
    puts the forward extremum one frame before the registered contact marker.
    """
    phase %= 1.
    reach = distance / 4 if pelvis_study else .10 * distance / 1.28
    height = .08 if pelvis_study else .0875
    if phase <= .5:
        return height, reach * (1. - 4. * phase)
    t = (phase - .5) * 2.
    z = reach * (-1. + 2. * (-4. * t**3 + 6. * t**2 - t))
    # A slight forward bias clears the toe during its return and makes the
    # stance/swing crossings unambiguous to the existing source verifier.
    z += .002 * math.sin(math.pi * t)**2
    # A soft toe clearance near lift-off/landing avoids locking the knee
    # while the returning ankle briefly extends beyond the stance reach.
    y = height + lift * math.sin(math.pi * t)**(1.25 if pelvis_study else 2.)
    return y, z


def pelvis_offset(phase, distance, pelvis_study=False):
    if not pelvis_study:
        return 0.
    # .855 m and 9 mm of extra vertical reserve accommodate the return
    # curve's overshoot near toe-off. The passing position retains 18 mm
    # of flexion reserve, without changing the rest skeleton.
    contact_drop = .869 - math.sqrt(.855**2 - (distance / 4.)**2)
    drop = .018 + (contact_drop - .018) * math.cos(2. * math.pi * phase)**2
    if not 0. <= drop <= PELVIS_DROP_LIMIT:
        raise ValueError(f"Pelvis study exceeds its {PELVIS_DROP_LIMIT} m bound")
    return -drop


def _arms(rotations, wave=0., breath=0., heavy=False):
    for side, sign in (("L", 1.), ("R", -1.)):
        # Rest arms are already abducted 45 degrees. Subtract 39 to leave
        # six degrees of relaxed carriage before the existing clearance layer.
        swing = sign * (8. if heavy else 10.) * wave
        rotations[f"upper_arm_{side}"] = _product(
            _rot((1., 0., 0.), swing),
            _rot((0., 0., 1.), -sign * (39. + .18 * breath)),
        )
        # This axis is perpendicular to the diagonal A-pose forearm. After
        # the shoulder rotates down it becomes the natural elbow hinge.
        elbow_axis = (-math.sqrt(.5), -sign * math.sqrt(.5), 0.)
        bend = 11. - 2. * sign * wave
        rotations[f"lower_arm_{side}"] = _rot(elbow_axis, bend)
        rotations[f"hand_{side}"] = _rot(elbow_axis, -3.)


def authored_clip(name, pelvis_study=False):
    """Deterministic target curves; Blender is still the source of the export."""
    if name not in CLIP_NAMES:
        raise ValueError(f"Study owns only {CLIP_NAMES}, got {name!r}")
    meta = contract.clip_by_name(name)
    tracks = {joint: [] for joint in DEFORMING}
    roots = np.zeros((meta.frames, 3)) if name.startswith("walk") else None
    hips = np.zeros((meta.frames, 3)) if roots is not None and pelvis_study else None
    for frame in range(meta.frames):
        phase = frame / meta.frames
        angle = 2. * math.pi * phase
        pose = {joint: _IDENTITY.copy() for joint in DEFORMING}
        if roots is None:
            breath = math.sin(angle)
            shift = math.sin(angle) * (.8 + .2 * math.cos(angle))
            # Weight shifts through the torso above planted legs. There is no
            # whole-body transform, mesh scaling or camera-motion substitute.
            pose["spine_01"] = _rot((0., 0., 1.), .45 * shift)
            pose["spine_02"] = _product(_rot((1., 0., 0.), -.65 * breath),
                                         _rot((0., 0., 1.), -.20 * shift))
            pose["spine_03"] = _rot((1., 0., 0.), .22 * breath)
            pose["neck"] = _rot((1., 0., 0.), .25 * breath)
            pose["head"] = _rot((0., 0., 1.), -.18 * shift)
            _arms(pose, wave=.045 * breath, breath=breath)
        else:
            distance = meta.root_motion_z
            roots[frame, 2] = distance * phase
            drop = pelvis_offset(phase, distance, pelvis_study)
            if hips is not None:
                hips[frame, 1] = drop
            # Pelvis yaw and upper-spine counter-yaw make a quiet counter-swing;
            # no yaw is applied to the root or to the ground sockets.
            hip_q = _rot((0., 1., 0.), 1.2 * math.cos(angle))
            pose["hips"] = hip_q
            pose["spine_01"] = _rot((0., 1., 0.), -1.2 * math.cos(angle))
            pose["spine_02"] = _rot((0., 1., 0.), -1.0 * math.cos(angle))
            pose["head"] = _rot((0., 1., 0.), .65 * math.cos(angle))
            lift = {"walk": .062, "walk_heavy": .050, "walk_light": .075}[name]
            for side, sign, offset in (("L", 1., 0.), ("R", -1., .5)):
                y, z = foot_target(phase + offset, distance, pelvis_study, lift)
                hip = np.array([0., .96 + drop, 0.]) + mathutil.rotate(
                    hip_q, np.array([sign * .10, -.02, 0.]))
                thigh, knee, foot = _leg(hip, np.array([sign * .10, y, z]), hip_q)
                pose[f"upper_leg_{side}"] = thigh
                pose[f"lower_leg_{side}"] = knee
                pose[f"foot_{side}"] = foot
            _arms(pose, wave=math.cos(angle), heavy=name == "walk_heavy")
        for joint in DEFORMING:
            tracks[joint].append(pose[joint])
    return gltf.AnimationClip(
        name, {joint: np.array(values) for joint, values in tracks.items()},
        roots, np.arange(meta.frames, dtype=float) / contract.FPS,
        hips_translation=hips,
    )


def _linear_keys(action):
    # Blender 5's layered action storage; no legacy fcurves fallback silently
    # leaves the keys at their default Bezier interpolation.
    count = 0
    for layer in action.layers:
        for strip in layer.strips:
            for bag in strip.channelbags:
                for curve in bag.fcurves:
                    for key in curve.keyframe_points:
                        key.interpolation = "LINEAR"
                        count += 1
    if count == 0:
        raise ValueError("Blender action contains no keyed channels")


def _blender_clip(armature, clip):
    """Key, evaluate and remove Blender's bone rest frames per contract §8.1."""
    import bpy
    from mathutils import Matrix, Vector

    action = bpy.data.actions.new(clip.name)
    action.use_fake_user = True
    armature.animation_data_create()
    armature.animation_data.action = action
    for bone in armature.pose.bones:
        bone.rotation_mode = "QUATERNION"
        bone.matrix_basis = Matrix.Identity(4)
    rest = {bone.name: np.array(bone.matrix_local.to_3x3()) for bone in armature.data.bones}
    for frame in range(len(clip.times)):
        bpy.context.scene.frame_set(frame + 1)
        for name, track in clip.rotations.items():
            matrix = rest[name].T @ _C2B @ mathutil.q_to_matrix(track[frame]) @ _C2B.T @ rest[name]
            bone = armature.pose.bones[name]
            bone.rotation_quaternion = Matrix(matrix.tolist()).to_quaternion()
            bone.keyframe_insert("rotation_quaternion", frame=frame + 1, group=name)
        for name, track in (("root", clip.root_translation), ("hips", clip.hips_translation)):
            if track is not None:
                bone = armature.pose.bones[name]
                bone.location = Vector((rest[name].T @ _C2B @ track[frame]).tolist())
                bone.keyframe_insert("location", frame=frame + 1, group=name)
    _linear_keys(action)
    skel = _rig.registry_skeleton()
    tracks = {name: [] for name in clip.rotations}
    roots = [] if clip.root_translation is not None else None
    hips = [] if clip.hips_translation is not None else None
    for frame in range(len(clip.times)):
        bpy.context.scene.frame_set(frame + 1)
        bpy.context.view_layer.update()
        deltas, positions = {}, {}
        for name in skel.names:
            matrix = armature.pose.bones[name].matrix
            delta = _C2B.T @ np.array(matrix.to_3x3()) @ rest[name].T @ _C2B
            quat = Matrix(delta.tolist()).to_quaternion()
            deltas[name] = mathutil.q_normalize(np.array([quat.x, quat.y, quat.z, quat.w]))
            positions[name] = _C2B.T @ np.array(matrix.translation)
        for joint in contract.JOINTS:
            if joint.name not in tracks:
                continue
            parent_q = deltas[joint.parent] if joint.parent is not None else _IDENTITY
            tracks[joint.name].append(_product(mathutil.q_conj(parent_q), deltas[joint.name]))
        if roots is not None:
            roots.append(positions["root"])
        if hips is not None:
            hips.append(positions["hips"] - positions["root"] - np.array([0., .96, 0.]))
        expected, _ = animation._positions_at_frame(clip, skel, frame)
        error = max(float(np.linalg.norm(positions[name] - expected[name])) for name in skel.names)
        if error > 2e-6:
            raise ValueError(f"Blender/FK disagreement in {clip.name} frame {frame}: {error} m")
    return gltf.AnimationClip(
        clip.name, {name: np.array(values) for name, values in tracks.items()},
        None if roots is None else np.array(roots), clip.times.copy(),
        hips_translation=None if hips is None else np.array(hips),
    )


def contact_report(doc):
    """World-space stance drift measures contact, independently of marker labels."""
    report = {}
    for clip in doc.clips:
        if not clip.name.startswith("walk"):
            continue
        rows = [animation._positions_at_frame(clip, doc.skeleton, frame)[0]
                for frame in range(len(clip.times))]
        feet = np.array([row["foot_L"] for row in rows[:17]])
        report[clip.name] = {
            "left_stance_world_drift_m": float(np.linalg.norm(feet[-1] - feet[0])),
            "left_stance_ankle_y_min_m": float(feet[:, 1].min()),
            "left_stance_ankle_y_max_m": float(feet[:, 1].max()),
            "root_cycle_distance_m": contract.clip_by_name(clip.name).root_motion_z,
            "hips_y_range_m": None if clip.hips_translation is None else [
                float(clip.hips_translation[:, 1].min()), float(clip.hips_translation[:, 1].max())],
        }
    return report


def build_source(pelvis_study=False):
    import bpy

    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    bpy.context.scene.render.fps = contract.FPS
    bpy.context.scene.render.fps_base = 1.
    armature = _rig.build_armature()
    clips = [_blender_clip(armature, authored_clip(name, pelvis_study)) for name in CLIP_NAMES]
    inputs = (
        "tools/character/blender/locomotion.py", "tools/character/blender/_rig.py",
        "tools/character/ironroad_character/animation.py",
        "tools/character/ironroad_character/contract.py", "tools/character/ironroad_character/gltf.py",
        "tools/character/ironroad_character/mathutil.py", "tools/character/ironroad_character/skinning.py",
        "design/style/character.png",
    )
    doc = gltf.Document([], _rig.registry_skeleton(), [], clips, {
        "contract": contract.CONTRACT_VERSION, "kind": "locomotion_source",
        "authoring": {
            "stage": 2, "art_approved": False, "in_game": False,
            "scope": list(CLIP_NAMES), "complete_registered_set": False,
            "anchor": "design/style/character.png", "blender": bpy.app.version_string,
            "rest_frames": "canonical_identity", "sampled_from_blender": True,
            "pelvis_study": pelvis_study,
            "requires_contract_amendment": pelvis_study,
            "requires_import_hips_preservation": pelvis_study,
            "camp_endpoint_adaptation_required": True,
            "inputs": {path: hashlib.sha256((REPO / path).read_bytes()).hexdigest() for path in inputs},
        },
        "registry": {name: {"frames": contract.clip_by_name(name).frames,
                             "markers": dict(contract.clip_by_name(name).markers),
                             "root_motion_z": contract.clip_by_name(name).root_motion_z}
                     for name in CLIP_NAMES},
    }, {})
    for clip in clips:
        animation._verify_clip(contract.clip_by_name(clip.name), clip, doc.skeleton)
    return doc


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--pelvis-study", action="store_true")
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    args = parser.parse_args(argv)
    doc = build_source(args.pelvis_study)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    gltf.write_glb(doc, args.out)
    decoded = gltf.read_glb(args.out)
    print(json.dumps({"output": str(args.out), "sha256": hashlib.sha256(args.out.read_bytes()).hexdigest(),
                      "pelvis_study": args.pelvis_study, "contact": contact_report(decoded)}, indent=2))


if __name__ == "__main__":
    main()
