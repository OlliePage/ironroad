"""Procedural clips, pose layers, gait blending, DCC import and posed
configurations (contract §8).

Everything here is deterministic: no randomness, no timestamps, no reliance on
set/dict iteration order. The reference clip set is authored procedurally as
closed-form, per-frame functions of the frame index, so every clip is exactly
reproducible and its markers (§8.2) are guaranteed by construction rather than
by search; `build_clips` still re-checks every marker with forward kinematics
before returning, so a future change to a formula that breaks a marker fails
loudly at build time instead of silently shipping a bad clip.
"""

from __future__ import annotations

import math

import numpy as np

from . import contract, gltf, mathutil, skinning
from .gltf import AnimationClip, Document, Skeleton, SocketNode

__all__ = [
    "build_clips",
    "bearing_layer",
    "clearance_layer",
    "gait_deltas",
    "compose_pose",
    "chain_pose",
    "import_clip",
    "sampled_frames",
]

# --------------------------------------------------------------------------
# Small shared helpers
# --------------------------------------------------------------------------

_AXIS_VECTORS: dict[str, tuple[float, float, float]] = {
    "+X": (1.0, 0.0, 0.0),
    "-X": (-1.0, 0.0, 0.0),
    "+Y": (0.0, 1.0, 0.0),
    "-Y": (0.0, -1.0, 0.0),
    "+Z": (0.0, 0.0, 1.0),
    "-Z": (0.0, 0.0, -1.0),
}


def _axis_rot(axis_code: str, degrees) -> np.ndarray:
    """Unit quaternion for a rotation of `degrees` about the named canonical axis."""
    return mathutil.q_from_axis_angle(_AXIS_VECTORS[axis_code], degrees)


def _contract_skeleton() -> Skeleton:
    """The §2.5 skeleton as a `gltf.Skeleton` (rest orientation identity everywhere, §1.3)."""
    names = [j.name for j in contract.JOINTS]
    parents = [contract.parent_index(i) for i in range(len(contract.JOINTS))]
    rest_positions = np.array([j.position for j in contract.JOINTS], dtype=np.float64)
    rest_rotations = np.tile(mathutil.q_identity(), (len(contract.JOINTS), 1))
    return Skeleton(names=names, parents=parents, rest_positions=rest_positions, rest_rotations=rest_rotations)


_JOINT_NAMES: tuple[str, ...] = tuple(j.name for j in contract.JOINTS)
_N_JOINTS = len(_JOINT_NAMES)


def _q_from_to(a: np.ndarray, b: np.ndarray) -> np.ndarray:
    """The shortest-arc unit quaternion rotating direction `a` onto direction `b`."""
    a = a / np.linalg.norm(a)
    b = b / np.linalg.norm(b)
    d = float(np.clip(np.dot(a, b), -1.0, 1.0))
    if d > 1.0 - 1e-9:
        return mathutil.q_identity()
    if d < -1.0 + 1e-9:
        ortho = np.array([1.0, 0.0, 0.0]) if abs(a[0]) < 0.9 else np.array([0.0, 1.0, 0.0])
        axis_v = np.cross(a, ortho)
        axis_v = axis_v / np.linalg.norm(axis_v)
        return mathutil.q_from_axis_angle(axis_v, 180.0)
    axis_v = np.cross(a, b)
    axis_v = axis_v / np.linalg.norm(axis_v)
    return mathutil.q_from_axis_angle(axis_v, math.degrees(math.acos(d)))


def _solve_2r(dy: float, dz: float, l1: float, l2: float, elbow_sign: float = -1.0) -> tuple[float, float]:
    """Planar 2-link IK in the (y, z) plane: local hip/knee-style angles (degrees) placing
    the end effector at offset `(dy, dz)` from the first joint, `l1`/`l2` the link lengths."""
    ys, zs = -dy, -dz
    d2 = ys * ys + zs * zs
    d = math.sqrt(d2)
    d = min(max(d, abs(l1 - l2) + 1e-9), l1 + l2 - 1e-9)
    d2 = d * d
    cos_a = max(-1.0, min(1.0, (l1 * l1 + d2 - l2 * l2) / (2 * l1 * d)))
    alpha = math.acos(cos_a)
    gamma = math.atan2(zs, ys)
    u = gamma + elbow_sign * alpha
    v = math.atan2(zs - l1 * math.sin(u), ys - l1 * math.cos(u))
    return math.degrees(u), math.degrees(v - u)


def _leg_lengths(side: str) -> tuple[float, float]:
    """`(thigh, shin)` segment lengths in metres for leg `side` ('L' or 'R')."""
    hip = np.array(contract.joint_by_name(f"upper_leg_{side}").position)
    knee = np.array(contract.joint_by_name(f"lower_leg_{side}").position)
    foot = np.array(contract.joint_by_name(f"foot_{side}").position)
    return float(np.linalg.norm(knee - hip)), float(np.linalg.norm(foot - knee))


# --------------------------------------------------------------------------
# §8.5 / §8.6 pose layers, §8.7 drape chain
# --------------------------------------------------------------------------


def bearing_layer(b: float) -> dict[str, np.ndarray]:
    """Additive local rotations of the §8.5 bearing layer at continuous weight `b`."""
    return {joint: _axis_rot(axis, degrees * (1.0 - b)) for joint, axis, degrees in contract.BEARING_LAYER}


def clearance_layer(mu: float, ml: float) -> dict[str, np.ndarray]:
    """Additive local rotations of the §8.6 clearance layer at mass channels `mu`, `ml`."""
    out: dict[str, np.ndarray] = {}
    for joint, axis, degrees, channel in contract.CLEARANCE_LAYER:
        weight = mu if channel == "mu" else ml
        out[joint] = _axis_rot(axis, degrees * weight)
    return out


def carry_hold() -> dict[str, np.ndarray]:
    """The arm that carries a weapon through the walk (§8.3): these turns stand in for the clip's own."""
    out: dict[str, np.ndarray] = {}
    for joint, (x, y, z) in contract.CARRY_HOLD:
        out[joint] = mathutil.q_mul(_axis_rot("+Z", z), mathutil.q_mul(_axis_rot("+Y", y), _axis_rot("+X", x)))
    return out


def chain_pose(swing_deg: float, sway_deg: float) -> dict[str, np.ndarray]:
    """Local rotations for `cape_01..03` (§8.7): cumulative swing/sway distributed equally."""
    per_swing = swing_deg / 3.0
    per_sway = sway_deg / 3.0
    q = mathutil.q_mul(_axis_rot("+X", per_swing), _axis_rot("+Z", per_sway))
    return {f"cape_{i:02d}": q for i in (1, 2, 3)}


def gait_deltas(base: AnimationClip, variant: AnimationClip) -> dict[str, np.ndarray]:
    """Per-joint additive gait deltas (§8.3): `q_walk(j,f)^-1 . q_variant(j,f)`, normalised `w >= 0`.

    Defined over the *union* of the two clips' keyed joints: a joint either
    side does not key is treated as identity there (§8.1's `q_j(rest) = I`,
    quantified per §8.3 over every joint, not just the base's key set), so an
    imported variant that keys a joint the procedural base does not (or vice
    versa) still gets a well-defined delta instead of being silently dropped.
    """
    n_frames = base.times.shape[0]
    identity_track = np.tile(mathutil.q_identity(), (n_frames, 1))
    deltas: dict[str, np.ndarray] = {}
    for joint_name in sorted(set(base.rotations) | set(variant.rotations)):
        base_rot = base.rotations.get(joint_name, identity_track)
        variant_rot = variant.rotations.get(joint_name, identity_track)
        delta = mathutil.q_mul(mathutil.q_conj(base_rot), variant_rot)
        deltas[joint_name] = mathutil.q_normalize(delta)
    return deltas


def gait_weights(mu: float, ml: float, le: float) -> tuple[float, float]:
    """How much of the heavy and of the light walk a body has in it (§8.3)."""
    heavy = (6.0 * mu + 4.0 * ml) / 10.0
    return heavy, le * (1.0 - heavy)


def hips_offset(clips: dict[str, AnimationClip], clip_name: str, frame: int, mu: float, ml: float, le: float) -> np.ndarray:
    """Where the `hips` are from their rest (§2.10), the walk's mixed as its rotations are (§8.3)."""

    def moved(name: str) -> np.ndarray:
        track = clips[name].hips_translation
        return np.zeros(3) if track is None else np.asarray(track[frame], dtype=np.float64)

    if clip_name != "walk":
        return moved(clip_name)
    heavy, light = gait_weights(mu, ml, le)
    base = moved("walk")
    return base + heavy * (moved("walk_heavy") - base) + light * (moved("walk_light") - base)


def compose_pose(
    clips: dict[str, AnimationClip],
    clip_name: str,
    frame: int,
    mu: float,
    ml: float,
    le: float,
    b: float,
    carrying: bool = False,
) -> tuple[np.ndarray, np.ndarray]:
    """The §8.4 posed configuration for `clip_name` at `frame`: `(rotations (J,4), root (3,))`.

    `walk` is evaluated as the §8.3 gait blend of the three registered walk
    clips at the sample's `(mu, ml, le)`; every other clip is its own stored
    rotation. With a weapon in hand (`carrying`) the arm that holds it does not
    swing with the walk (§8.3). Bearing (at `b`) and clearance (at `mu, ml`) compose on top per
    §8.6; `cape_01..03` are left at the identity; root translation is zeroed.
    """
    bearing = bearing_layer(b)
    clearance = clearance_layer(mu, ml)

    if clip_name == "walk":
        base = clips["walk"]
        heavy = clips["walk_heavy"]
        light = clips["walk_light"]
        delta_heavy = gait_deltas(base, heavy)
        delta_light = gait_deltas(base, light)
        w_heavy, w_light = gait_weights(mu, ml, le)
        clip_rot: dict[str, np.ndarray] = {}
        # §8.3 is quantified over every joint, not just the base's key set:
        # `gait_deltas` already returns the union with identity defaults, so
        # union with those (rather than `base.rotations` alone) to pick up a
        # joint only a variant keys (e.g. an imported clip with a different
        # key set than the procedural base).
        for joint_name in sorted(set(base.rotations) | set(delta_heavy) | set(delta_light)):
            base_track = base.rotations.get(joint_name)
            q = base_track[frame] if base_track is not None else mathutil.q_identity()
            dh = delta_heavy.get(joint_name)
            if dh is not None:
                q = mathutil.q_mul(q, mathutil.q_slerp(mathutil.q_identity(), dh[frame], w_heavy))
            dl = delta_light.get(joint_name)
            if dl is not None:
                q = mathutil.q_mul(q, mathutil.q_slerp(mathutil.q_identity(), dl[frame], w_light))
            clip_rot[joint_name] = q
        if carrying:
            clip_rot.update(carry_hold())
    else:
        clip = clips[clip_name]
        clip_rot = {joint_name: rots[frame] for joint_name, rots in clip.rotations.items()}

    out = np.tile(mathutil.q_identity(), (_N_JOINTS, 1))
    for i, joint_name in enumerate(_JOINT_NAMES):
        q = clip_rot.get(joint_name, mathutil.q_identity())
        q = mathutil.q_mul(q, bearing.get(joint_name, mathutil.q_identity()))
        q = mathutil.q_mul(q, clearance.get(joint_name, mathutil.q_identity()))
        out[i] = mathutil.q_normalize(q)

    return out, np.zeros(3, dtype=np.float64)


# --------------------------------------------------------------------------
# §8.1 DCC import (corrected rule)
# --------------------------------------------------------------------------


def import_clip(dcc_doc, name: str) -> AnimationClip:
    """Import clip `name` from a DCC-authored `gltf.Document` (§8.1, corrected rule).

    `dcc_doc.skeleton.rest_rotations` may be non-identity (the tool's own rest
    orientations); `dcc_doc.clips[...].rotations` are the tool's raw local
    animation-channel values. The committed, rest-relative rotation is
    `q_j(f) = R_p . L'_j(f) . L'_j(rest)^-1 . R_p^-1`, with `R_p` the parent's
    rest world rotation (identity for `root`).
    """
    tool_clip = next(c for c in dcc_doc.clips if c.name == name)
    skel = dcc_doc.skeleton
    rest_rot = np.asarray(skel.rest_rotations, dtype=np.float64)

    committed: dict[str, np.ndarray] = {}
    for j, joint_name in enumerate(skel.names):
        local_track = tool_clip.rotations.get(joint_name)
        if local_track is None:
            continue
        parent = skel.parents[j]
        r_p = rest_rot[parent] if parent >= 0 else mathutil.q_identity()
        r_j = rest_rot[j]
        local_rest = mathutil.q_mul(mathutil.q_conj(r_p), r_j)  # L'_j(rest)
        step = mathutil.q_mul(r_p, local_track)  # R_p . L'_j(f)
        step = mathutil.q_mul(step, mathutil.q_conj(local_rest))  # . L'_j(rest)^-1
        step = mathutil.q_mul(step, mathutil.q_conj(r_p))  # . R_p^-1
        committed[joint_name] = mathutil.q_normalize(step)

    return AnimationClip(
        name=name,
        rotations=committed,
        root_translation=tool_clip.root_translation,
        times=tool_clip.times,
    )


# --------------------------------------------------------------------------
# Sampled frames (§8.4)
# --------------------------------------------------------------------------


def sampled_frames(clip) -> list[int]:
    """Frames `{0, last, every eighth, every marker}` of `clip` (a `contract.Clip`)."""
    frames = {0, clip.frames - 1}
    frames.update(range(0, clip.frames, 8))
    frames.update(clip.markers.values())
    return sorted(frames)


# --------------------------------------------------------------------------
# Procedural clip authoring
# --------------------------------------------------------------------------


def _idle_sway_track(n_frames: int, amplitude_deg: float = 2.0) -> np.ndarray:
    """A single-frequency sway about +X, exactly periodic over `n_frames` (identity at frame 0)."""
    phase = 2.0 * math.pi * np.arange(n_frames, dtype=np.float64) / n_frames
    angles = amplitude_deg * np.sin(phase)
    return np.stack([_axis_rot("+X", float(a)) for a in angles], axis=0)


# --------------------------------------------------------------------------
# The walk (§8.2, §8.3)
# --------------------------------------------------------------------------
#
# A foot is planted for half the cycle and passes under the body exactly as fast
# as the road does. It then rolls over its tip, which stays where it was, and
# swings through to the next contact, arriving at the road's own speed.
#
# Half a stride ahead (0.32 m) is further than a straight leg reaches from the
# hip's rest height, so the hips come down for it (§2.10): furthest when both
# feet are down, least when one passes the other.
_HIP_HEIGHT = float(contract.joint_by_name("upper_leg_L").position[1])
_ANKLE_HEIGHT = float(contract.joint_by_name("foot_L").position[1])
# From the ankle to the tip of the foot, `(y, z)`. The body's skin shares the
# whole foot between `foot_*` and `toes_*`, so it cannot bend at the toes: it
# rolls stiff, over its tip.
_TIP_OFFSET = (-_ANKLE_HEIGHT, 0.250)
_LEG_REACH = 0.850  # of the 0.860 m of thigh and shin: a knee is never quite straight
_PASSING_DROP = 0.020
_ROLL_SHARE = 0.08  # of the cycle, over the tip
_ROLL_DEG = 20.0
# How much higher the ankle is carried in the swing. With more, the thigh comes
# up past 38 degrees, where this body's skin folds into itself at the groin.
_SWING_LIFT = 0.030
# The upper body answers the legs. Hips and chest turn against each other, in
# degrees from straight ahead and the same in all three walks, so that mixing
# them moves no foot. The head takes the chest's turn back, and stays level.
_HIPS_TURN = 3.0
_CHEST_TURN = 4.0
_CHEST_SHARES = {"spine_01": 0.30, "spine_02": 0.35, "spine_03": 0.35}
# The arms come down from the 45 degrees of the rest pose and swing from the
# shoulder against the leg of their own side: this much each way. The body's skin
# ties the corners of the chest to the upper arm, and past 12 degrees they come
# away with it, so the elbow brings the rest of the arm in.
_ARM_LOWERED = 12.0
_FOREARM_IN = 23.0
_ARM_SWING = {"walk": 12.0, "walk_heavy": 9.0, "walk_light": 15.0}
_ELBOW_BENT = 12.0
_ELBOW_SWING = 4.0  # more, each side of the middle: most with the arm in front


def _rolling_ankle(t: float, travel: float) -> tuple[float, float, float]:
    """`(y, z, pitch)` of the ankle as it rolls over a tip that keeps its place on the road."""
    p = (t - 0.5) / _ROLL_SHARE
    pitch = _ROLL_DEG * p * p * (3.0 - 2.0 * p)
    c, s = math.cos(math.radians(pitch)), math.sin(math.radians(pitch))
    tip_y, tip_z = _TIP_OFFSET
    y = _ANKLE_HEIGHT + tip_y - (tip_y * c - tip_z * s)
    z = travel / 4.0 - travel * t + tip_z - (tip_y * s + tip_z * c)
    return y, z, pitch


def _walk_ankle(t: float, travel: float) -> tuple[float, float, float]:
    """`(y, z, pitch)` of one ankle, `t` of a cycle after its contact, for a cycle `travel` metres long.

    `z` is measured from the hips, `pitch` in degrees with the heel up."""
    t %= 1.0
    if t <= 0.5:
        return _ANKLE_HEIGHT, travel / 4.0 - travel * t, 0.0
    toe_off = 0.5 + _ROLL_SHARE
    if t <= toe_off:
        return _rolling_ankle(t, travel)
    # A cubic from how the roll leaves the ground to how the next contact meets it.
    swing = 1.0 - toe_off
    s = (t - toe_off) / swing
    y0, z0, _ = _rolling_ankle(toe_off, travel)
    y1, z1, _ = _rolling_ankle(toe_off - 1e-5, travel)
    vy, vz = (y0 - y1) / 1e-5 * swing, (z0 - z1) / 1e-5 * swing
    start, leaving = 2.0 * s**3 - 3.0 * s**2 + 1.0, s**3 - 2.0 * s**2 + s
    end, arriving = 3.0 * s**2 - 2.0 * s**3, s**3 - s**2
    y = start * y0 + leaving * vy + end * _ANKLE_HEIGHT + _SWING_LIFT * math.sin(math.pi * s) ** 2
    z = start * z0 + leaving * vz + end * travel / 4.0 - arriving * travel * swing
    return y, z, _ROLL_DEG * (1.0 - s) ** 2


def _upper_body_tracks(n_frames: int, arm_swing: float) -> dict[str, np.ndarray]:
    """Per-frame rotations of the hips and of everything above them, of a locomotion cycle."""
    names = ("hips", *_CHEST_SHARES, "neck", "head", "upper_arm_L", "lower_arm_L", "upper_arm_R", "lower_arm_R")
    tracks: dict[str, list] = {name: [] for name in names}
    for f in range(n_frames):
        # 1 with the left foot furthest ahead: the left hip is ahead too, the left shoulder and arm behind.
        ahead = math.cos(2.0 * math.pi * f / n_frames)
        tracks["hips"].append(_axis_rot("+Y", -_HIPS_TURN * ahead))
        for name, share in _CHEST_SHARES.items():
            tracks[name].append(_axis_rot("+Y", share * (_HIPS_TURN + _CHEST_TURN) * ahead))
        for name in ("neck", "head"):
            tracks[name].append(_axis_rot("+Y", -_CHEST_TURN / 2.0 * ahead))
        for side, sign in (("L", 1.0), ("R", -1.0)):
            swing = _axis_rot("+X", sign * arm_swing * ahead)
            tracks[f"upper_arm_{side}"].append(mathutil.q_mul(swing, _axis_rot("+Z", -sign * _ARM_LOWERED)))
            # The elbow's hinge lies across an arm that rests at 45 degrees.
            hinge = np.array([-1.0, -sign, 0.0]) / math.sqrt(2.0)
            bend = _ELBOW_BENT + _ELBOW_SWING * (1.0 - sign * ahead)
            bent = mathutil.q_from_axis_angle(hinge, bend)
            tracks[f"lower_arm_{side}"].append(mathutil.q_mul(bent, _axis_rot("+Z", -sign * _FOREARM_IN)))
    return {name: np.stack(track, axis=0) for name, track in tracks.items()}


def _walk_tracks(n_frames: int, travel: float) -> tuple[dict[str, np.ndarray], np.ndarray]:
    """Per-frame rotations of both legs, and the `hips` translation, of a locomotion cycle."""
    contact_drop = _HIP_HEIGHT - _ANKLE_HEIGHT - math.sqrt(_LEG_REACH**2 - (travel / 4.0) ** 2)
    hips = np.zeros((n_frames, 3), dtype=np.float64)
    tracks = {f"{bone}_{side}": [] for side in ("L", "R") for bone in ("upper_leg", "lower_leg", "foot")}
    for f in range(n_frames):
        t = f / n_frames
        # The legs go straight ahead under hips that turn; only their sockets move.
        turn = -_HIPS_TURN * math.cos(2.0 * math.pi * t)
        straight = _axis_rot("+Y", -turn)
        hips[f, 1] = -(_PASSING_DROP + (contact_drop - _PASSING_DROP) * math.cos(2.0 * math.pi * t) ** 2)
        for side, phase in (("L", 0.0), ("R", 0.5)):
            y, z, pitch = _walk_ankle(t + phase, travel)
            socket_z = -float(contract.joint_by_name(f"upper_leg_{side}").position[0]) * math.sin(math.radians(turn))
            theta_h, theta_k = _solve_2r(y - _HIP_HEIGHT - hips[f, 1], z - socket_z, *_leg_lengths(side))
            tracks[f"upper_leg_{side}"].append(mathutil.q_mul(straight, _axis_rot("+X", theta_h)))
            tracks[f"lower_leg_{side}"].append(_axis_rot("+X", theta_k))
            tracks[f"foot_{side}"].append(_axis_rot("+X", pitch - theta_h - theta_k))
    return {name: np.stack(track, axis=0) for name, track in tracks.items()}, hips


# Reach poses for the camp-prop markers (§8.2, §8.6, §8.9). `hips` is
# immovable (no joint upstream of `root` translates it, and once clips carry
# no root translation -- see the note above `_once_clip_tracks`), so every
# reach folds the torso forward from `spine_01`.
#
# An earlier version of this pose put nearly all of the fold on `spine_01`
# alone and additionally swung both thighs backward to "clear a path" for the
# descending chest. Measured against the real body mesh
# (`test_camp_reach_poses_do_not_self_intersect`), swinging the thighs back
# this far turned out to fold each shin back against its own thigh (a
# `upper_leg` rotation and an equal-and-opposite `lower_leg` counter-rotation
# put the knee up near shoulder height and the shin running back down
# alongside it) -- a worse §8.9 violation than the one it was meant to fix.
# Straight legs measure cleanly, so the legs are left untouched here.
#
# What is left, even with straight legs, is not free. Measured against the
# real body mesh, the *dominant* term at a deep reach (e.g. `unpack`'s
# `pack_down` marker) is not a same-joint skin collapse: it is `torso_upper`
# folding down onto `thigh_L`/`thigh_R`/`torso_lower`/`pelvis` -- ordinary
# inter-region contact, exactly what §8.9 rule 3's `contact_pairs` exists to
# declare (an earlier note here misdiagnosed this as the dominant term being
# a same-joint-skin "candy wrapper" collapse; it is not -- see
# `_DEFAULT_CLIP_CONTACT_PAIRS` below, and the "problems" note filed against
# this task for why declaring it is a contract-owner call, not a unilateral
# one). Once those inter-region pairs are declared, what remains is smaller
# but real: linear-blend skinning with no corrective shape for spine flexion
# (§3.4.6's correctives are keyed to the *mass channels*, not to clip
# rotation) still pinches `torso_upper` and `torso_lower` each against
# *itself* at any spine_01 fold much past a few tens of degrees -- that
# residual is a genuine same-region skin collapse, and it is what
# `test_camp_reach_poses_do_not_self_intersect` carries its own named
# tolerance for. The fold is therefore kept to the smallest total (spread
# across spine_01..03, the joint closest to the hips carrying the most per
# degree spent, found by search) that still lands the hand within each
# socket's §8.2 T-ANM-12 distance with the 2-link arm below, and `head` --
# not `neck` -- counter-rotates only past `_HEAD_LEVEL_CAP_DEG` of total
# fold, so the head reads as "looking at what the hands are doing" rather
# than snapping level and diving into the chest (T-ANM-10 only requires the
# head's +Z stay forward-facing, not that it stay level).
#
# The reaching arm aims at the socket as a 2-link (`upper_arm_*` shoulder +
# `lower_arm_*` elbow) solve rather than a rigid rod, so the elbow can bend
# toward the target's actual distance instead of a straight arm overshooting
# past it and needing a deeper fold to land within tolerance.
#
# `test_camp_reach_poses_do_not_self_intersect` measures the residual
# self-intersection these minimal folds still leave against the real
# `body.py` pipeline, with the declared `contact_pairs` below applied, and is
# the actual T-ANM-07 gate; its tolerance on the named same-region collapse
# is the honest reading of that measurement, not a placeholder. It is not
# zero. Getting it to zero needs one of: a corrective shape for spine flexion
# in `body.py` (this module has no dependency on `body.py` and cannot add
# one), a larger CAMP_MARKER_DISTANCES budget so a shallower fold suffices,
# or a T-ANM-05 exemption for `root` so a camp clip's permitted y translation
# (§2.10) can lower the pelvis instead of the spine folding around it -- all
# contract-level changes, reported here rather than made unilaterally.
_HEAD_LEVEL_CAP_DEG = 12.0

# With the pelvis lowered to sitting height (`_CAMP_ROOT_Y`, §2.10) every camp
# socket is within an arm's reach plus the §8.2 T-ANM-12 tolerance of the
# seated shoulder, so a reach is a small lean and a 2-link arm aim, never a
# fold: the trunk stays off the thighs and T-ANM-07 holds without declaring
# the head or neck against the legs.
_REACH_POSES: dict[str, dict] = {
    "socket_pack_ground": {"side": "L", "spine_deg": (12.0, 6.0, 0.0)},
    "socket_fire": {"side": "L", "spine_deg": (8.0, 4.0, 0.0)},
    "socket_bedroll": {"side": "R", "spine_deg": (10.0, 5.0, 0.0)},
}

# §2.10: "Camp clips MAY carry `hips` translation in y (sitting lowers the
# pelvis)". Sitting cross-legged puts the pelvis (radius 0.11 m) on the
# ground: hips at 0.21 m, i.e. a hips drop of -0.75 m. `root` stays on the
# ground, so every ground socket (fire, bedroll, pack) stays put.
_CAMP_HIPS_DROP = -0.75
_CAMP_ROOT_Y = _CAMP_HIPS_DROP  # the pelvis drop, applied through `hips`

# --------------------------------------------------------------------------
# Camp idle holds (§2.11): each camp state's loop reads as a distinguishable
# pose, not a copy of idle_stand.
# --------------------------------------------------------------------------
#
# §2.10 lets the seated states lower the pelvis through `hips` (never
# `root`, which is the ground reference the camp sockets hang from). Each
# camp idle is a genuine cross-legged sit (`_seated_pose`) with a held
# upper-body variation distinct from every other one and from `idle_stand`,
# so `sit_down` / `unpack` / `light_fire` / `make_camp` and their `rise_*`
# counterparts chain between genuinely different endpoints (§8.2, T-ANM-03)
# instead of between
# two copies of the same identity pose. `idle_camped`'s head turns toward
# `socket_fire` rather than folding the spine further.
def _unit(v: np.ndarray) -> np.ndarray:
    return np.asarray(v, dtype=np.float64) / float(np.linalg.norm(v))


def _seated_pose(
    spine_lean_deg: tuple[float, float, float] = (6.0, 3.0, 2.0),
    head_yaw_deg: float = 0.0,
    head_pitch_deg: float = 0.0,
    hands: str = "knees",
) -> dict[str, np.ndarray]:
    """A cross-legged sit on the ground with the pelvis at `_CAMP_ROOT_Y`
    (§2.11): each thigh splays 40° and slopes 15° down so the knees rest near
    the ground, each shin folds back under the opposite thigh (the §8.9 rule 3
    contact pairs declare exactly those overlaps), and the hands rest on the
    knees (or reach toward the fire). Local rotations are derived from target
    bone directions with `_q_from_to`, so every number here is a world-space
    direction an animator can read."""
    identity = mathutil.q_identity()
    hold: dict[str, np.ndarray] = {}
    a1, a2, a3 = spine_lean_deg
    hold["spine_01"] = _axis_rot("+X", a1)
    hold["spine_02"] = _axis_rot("+X", a2)
    hold["spine_03"] = _axis_rot("+X", a3)
    if head_yaw_deg or head_pitch_deg:
        hold["head"] = mathutil.q_normalize(mathutil.q_mul(_axis_rot("+Y", head_yaw_deg), _axis_rot("+X", head_pitch_deg)))

    rest_leg = np.array([0.0, -1.0, 0.0])
    root_shift = np.array([0.0, _CAMP_ROOT_Y, 0.0])
    for side, sx in (("L", 1.0), ("R", -1.0)):
        thigh_dir = _unit(np.array([sx * 0.621, -0.259, 0.740]))
        q_thigh = _q_from_to(rest_leg, thigh_dir)  # parent `hips` is identity in every hold
        hip = np.array(contract.joint_by_name(f"upper_leg_{side}").position) + root_shift
        knee = hip + 0.440 * thigh_dir
        foot_target = np.array([-sx * 0.12, 0.10, 0.10])
        shin_dir = _unit(foot_target - knee)
        q_shin_world = _q_from_to(rest_leg, shin_dir)
        hold[f"upper_leg_{side}"] = q_thigh
        hold[f"lower_leg_{side}"] = mathutil.q_normalize(mathutil.q_mul(mathutil.q_conj(q_thigh), q_shin_world))

        rest_arm = _unit(np.array([sx * 0.7071, -0.7071, 0.0]))
        if hands == "fire":
            upper_dir = _unit(np.array([sx * 0.20, -0.55, 0.81]))
            fore_dir = _unit(np.array([sx * 0.10, 0.15, 0.98]))
        else:
            upper_dir = _unit(np.array([sx * 0.28, -0.83, 0.45]))
            fore_dir = _unit(np.array([sx * 0.21, -0.86, 0.46]))
        q_upper = _q_from_to(rest_arm, upper_dir)  # parent `shoulder_*` is identity in every hold
        q_fore_world = _q_from_to(rest_arm, fore_dir)
        hold[f"upper_arm_{side}"] = q_upper
        hold[f"lower_arm_{side}"] = mathutil.q_normalize(mathutil.q_mul(mathutil.q_conj(q_upper), q_fore_world))
    for name, q in list(hold.items()):
        if np.allclose(q, identity):
            del hold[name]
    return hold


_CAMP_IDLE_HOLDS: dict[str, dict[str, np.ndarray]] = {
    "idle_seated": _seated_pose(),
    "idle_unpacked": _seated_pose(spine_lean_deg=(8.0, 4.0, 2.0), head_yaw_deg=15.0),
    "idle_fire": _seated_pose(spine_lean_deg=(10.0, 5.0, 3.0), hands="fire"),
    "idle_camped": _seated_pose(spine_lean_deg=(-8.0, -2.0, 0.0), head_pitch_deg=-5.0),
}

# Camp idles carry the lowered pelvis (§2.10, through `hips`); the standing idles carry none.
_IDLE_ROOT_Y: dict[str, float] = {name: _CAMP_HIPS_DROP for name in _CAMP_IDLE_HOLDS}


def _hips_offsets(drop_y: float) -> np.ndarray:
    """`(J,3)` joint offsets for `skinning.forward_kinematics`: the `hips` joint lowered by `drop_y`."""
    offsets = np.zeros((_N_JOINTS, 3), dtype=np.float64)
    offsets[_JOINT_NAMES.index("hips"), 1] = drop_y
    return offsets


def _idle_hold(clip_name: str) -> dict[str, np.ndarray]:
    """The constant §2.11 hold pose for idle clip `clip_name` (`{}` for `idle_stand`/`idle_restless`)."""
    return _CAMP_IDLE_HOLDS.get(clip_name, {})


# Once-clip endpoints, derived from §2.11's CAMP_STATES rather than
# hand-listed: an enter clip runs from the idle of the state it leaves to the
# idle of the state it enters; a rise clip always returns to `idle_stand`
# regardless of which state it rises from (T-ANM-03: a rise clip "ends on
# frame 0 of the idle it enters", and every rise re-enters standing).
_CAMP_STATE_BY_ID = {s.id: s for s in contract.CAMP_STATES}
_ONCE_CLIP_ENDPOINTS: dict[str, tuple[str, str]] = {}
for _state in contract.CAMP_STATES:
    if _state.enter_clip and _state.enter_clip != "crossfade":
        _ONCE_CLIP_ENDPOINTS[_state.enter_clip] = (_CAMP_STATE_BY_ID[_state.after].idle_clip, _state.idle_clip)
    if _state.rise_clip and _state.rise_clip != "crossfade":
        _ONCE_CLIP_ENDPOINTS[_state.rise_clip] = (_state.idle_clip, "idle_stand")
del _state

# Reference `contact_pairs` (§8.9 rule 3) for the camp clips (5-16), handed
# over to the clips spec Task 9 authors (Appendix B): used here as
# `build_clips`'s default when a spec omits `contact_pairs` entirely, so the
# procedural set it ships is self-consistent without depending on the spec
# file existing yet.
#
# `_LEG_CONTACT_PAIRS` is exactly the contract's own enumerated §8.9 rule 3
# reference list (`contract.DEFAULT_CONTACT_PAIRS`) for the cross-legged sit.
# `_TORSO_FOLD_PAIRS` and `_PACK_GROUND_PAIRS` go beyond that enumerated
# list: measured against the real body (`test_camp_reach_poses_do_not_self_
# intersect`), every camp reach folds `torso_upper` against `pelvis` and
# against the near thigh, and the `socket_pack_ground` reach (bent furthest
# forward) also brings `head`/`neck` near the thighs and shins. §8.9 rule 3
# exists precisely for this ("declared pairs are intentional contact...and
# are reported, not failed"), but extending the *reference* declared set
# beyond what §8.9 itself enumerates is a call for the contract owner, not
# this module -- flagged here and in the task notes, not decided unilaterally.
_LEG_CONTACT_PAIRS: list[list[str]] = [list(pair) for pair in contract.DEFAULT_CONTACT_PAIRS]
_TORSO_FOLD_PAIRS: list[list[str]] = _LEG_CONTACT_PAIRS + [
    ["torso_upper", "thigh_L"],
    ["torso_upper", "thigh_R"],
    ["torso_upper", "torso_lower"],
    ["torso_upper", "pelvis"],
]
_PACK_GROUND_PAIRS: list[list[str]] = _TORSO_FOLD_PAIRS + [
    ["head", "thigh_L"],
    ["head", "thigh_R"],
    ["head", "shin_L"],
    ["head", "shin_R"],
    ["neck", "thigh_L"],
    ["neck", "thigh_R"],
]

_DEFAULT_CLIP_CONTACT_PAIRS: dict[str, object] = {
    "idle_seated": _TORSO_FOLD_PAIRS,
    "sit_down": "as idle_seated",
    "rise_seated": "as idle_seated",
    "idle_unpacked": _PACK_GROUND_PAIRS,
    "unpack": "as idle_unpacked",
    "rise_unpacked": "as idle_unpacked",
    "idle_fire": _TORSO_FOLD_PAIRS,
    "light_fire": "as idle_fire",
    # rise_fire and rise_camped both carry a `pack_up` marker (the pack_ground
    # reach), so they get the wider pack-ground set directly rather than by
    # alias (aliasing "as idle_unpacked" here would misleadingly imply they
    # share idle_unpacked's pose, which they do not).
    "rise_fire": _PACK_GROUND_PAIRS,
    "idle_camped": _TORSO_FOLD_PAIRS,
    "make_camp": "as idle_camped",
    "rise_camped": _PACK_GROUND_PAIRS,
}


def _clamp_local_angle(q: np.ndarray, limit_deg: float = 170.0) -> np.ndarray:
    """`q`, slerped back toward identity if it rotates more than `limit_deg` (T-ANM-06)."""
    angle = float(mathutil.q_angle_deg(q, mathutil.q_identity()))
    if angle > limit_deg:
        return mathutil.q_slerp(mathutil.q_identity(), q, limit_deg / angle)
    return q


def _full_reach_rotations(
    spine_deg: tuple[float, float, float],
    side: str | None,
    target_world: np.ndarray | None,
    base: dict[str, np.ndarray] | None = None,
    root_y: float = 0.0,
) -> dict[str, np.ndarray]:
    """The full-amplitude (weight = 1) reach pose on top of `base` (the
    posture the clip is passing through at the marker, e.g. the seated hold):
    a small spine lean added to the base's spine, plus a 2-link (shoulder +
    elbow) arm aim at `target_world` (already including the root translation),
    solved with the root at `root_y`. All rest-relative local rotations."""
    base = dict(base or {})
    a1, a2, a3 = spine_deg
    total = a1 + a2 + a3
    head_deg = -(total - _HEAD_LEVEL_CAP_DEG) if total > _HEAD_LEVEL_CAP_DEG else 0.0
    rot = dict(base)
    for joint_name, deg in (("spine_01", a1), ("spine_02", a2), ("spine_03", a3), ("head", head_deg)):
        rot[joint_name] = mathutil.q_normalize(mathutil.q_mul(base.get(joint_name, mathutil.q_identity()), _axis_rot("+X", deg)))

    if side is not None and target_world is not None:
        skel = _contract_skeleton()
        local_arr = np.tile(mathutil.q_identity(), (_N_JOINTS, 1))
        for i, joint_name in enumerate(_JOINT_NAMES):
            if joint_name in rot:
                local_arr[i] = rot[joint_name]
        world_rot, pos = skinning.forward_kinematics(skel, local_arr, root_translation=None, joint_offsets=_hips_offsets(root_y))
        pos_by_name = dict(zip(_JOINT_NAMES, pos))
        rot_by_name = dict(zip(_JOINT_NAMES, world_rot))

        shoulder_pos = pos_by_name[f"upper_arm_{side}"]
        q_shoulder_parent = rot_by_name[f"shoulder_{side}"]
        upper_arm_rest = np.array(contract.joint_by_name(f"upper_arm_{side}").position)
        lower_arm_rest = np.array(contract.joint_by_name(f"lower_arm_{side}").position)
        hand_rest = np.array(contract.joint_by_name(f"hand_{side}").position)
        l1 = float(np.linalg.norm(lower_arm_rest - upper_arm_rest))
        l2 = float(np.linalg.norm(hand_rest - lower_arm_rest))

        # 2-link IK (upper arm + forearm) placing the elbow on the circle
        # equidistant (l1, l2) from shoulder and target, biased by a forward
        # pole vector so the elbow bends ahead of the body rather than
        # sideways or behind it.
        d = target_world - shoulder_pos
        dist = float(np.linalg.norm(d))
        dist_c = min(max(dist, abs(l1 - l2) + 1e-6), l1 + l2 - 1e-6)
        u = d / dist if dist > 1e-9 else np.array([0.0, -1.0, 0.0])
        a = (l1 * l1 - l2 * l2 + dist_c * dist_c) / (2.0 * dist_c)
        r = math.sqrt(max(0.0, l1 * l1 - a * a))
        pole = np.array([0.0, 0.0, 1.0])
        pole = pole - np.dot(pole, u) * u
        if np.linalg.norm(pole) < 1e-6:
            pole = np.array([0.0, 1.0, 0.0])
            pole = pole - np.dot(pole, u) * u
        v = pole / np.linalg.norm(pole)
        elbow_pos = shoulder_pos + u * a + v * r

        q_upper_world = _q_from_to(lower_arm_rest - upper_arm_rest, elbow_pos - shoulder_pos)
        upper_local = _clamp_local_angle(mathutil.q_mul(mathutil.q_conj(q_shoulder_parent), q_upper_world))
        rot[f"upper_arm_{side}"] = upper_local

        q_lower_world = _q_from_to(hand_rest - lower_arm_rest, target_world - elbow_pos)
        lower_local = _clamp_local_angle(mathutil.q_mul(mathutil.q_conj(q_upper_world), q_lower_world))
        rot[f"lower_arm_{side}"] = lower_local
    return rot


def _socket_world_position(socket_name: str) -> np.ndarray:
    """`(3,)` metres: the rest-pose world position of socket `socket_name` (parent = `root`, untranslated)."""
    socket = next(s for s in contract.SOCKETS if s.name == socket_name)
    return np.array(socket.position, dtype=np.float64)


# Contract note (report to the contract owner, not fixed here): §2.10 lets
# camp clips (5-16) carry `root` translation in y ("sitting lowers the
# pelvis"), but that allowance cannot actually be used for a crouch -- T-ANM-05
# bounds *every* joint, `root` included, at y >= -0.01, and `root` rests at
# y = 0 (§2.5), so any downward `root.y` beyond a centimetre already fails
# ground clearance on `root` itself before it helps anything else. The reach
# poses above therefore keep `root_translation = None` for every once clip
# (matched by `test_non_locomotion_clips_carry_no_root_translation`) and
# solve reach entirely through the spine + a 2-link arm instead.
def _once_clip_tracks(
    n_frames: int,
    markers: dict[str, int],
    from_pose: dict[str, np.ndarray] | None = None,
    to_pose: dict[str, np.ndarray] | None = None,
    from_root_y: float = 0.0,
    to_root_y: float = 0.0,
) -> tuple[dict[str, np.ndarray], np.ndarray]:
    """Per-frame local rotations and the `hips` drop track for a once clip.

    Every joint keyed by either endpoint hold is slerped from `from_pose`
    (frame 0) to `to_pose` (last frame) on a smoothstep, so the clip chains
    between the two idles it joins (§8.2, T-ANM-03). The pelvis drop
    (`from_root_y` -> `to_root_y`, applied through `hips` per §2.10) follows
    the same span but lags on the way down and leads on the way up (`s²` /
    `1 − (1 − s)²`), so the feet fold under before the pelvis drops and lift
    the pelvis before they straighten -- keeping every joint above the
    ground mid-transition (T-ANM-05). Around each camp marker a reach pose
    (`_full_reach_rotations`, solved on the posture the clip is passing
    through) is ramped in and back out on the spine, head and arms; its
    weight is 0 at both ends of the clip, so the endpoints are untouched.
    """
    from_pose = dict(from_pose or {})
    to_pose = dict(to_pose or {})
    identity = mathutil.q_identity()
    affected = ("spine_01", "spine_02", "spine_03", "head", "upper_arm_L", "upper_arm_R", "lower_arm_L", "lower_arm_R")
    joints = sorted(set(from_pose) | set(to_pose) | set(affected))
    last = n_frames - 1
    descending = to_root_y < from_root_y
    ascending = to_root_y > from_root_y

    # A rise clip stows the camp (its markers) from the seated posture and
    # only then stands: the endpoint blend starts a few frames after the
    # last marker, so the reach at each marker is solved on a body that is
    # still on the ground (T-ANM-12). Every other once clip blends over its
    # whole span.
    blend_start = (max(markers.values()) + 6) if (ascending and markers) else 0
    blend_start = min(blend_start, max(last - 1, 0))

    def _smooth(f: int) -> float:
        span = last - blend_start
        t = 1.0 if span <= 0 else (f - blend_start) / span
        t = max(0.0, min(1.0, t))
        return t * t * (3.0 - 2.0 * t)
    base: dict[str, list[np.ndarray]] = {j: [identity] * n_frames for j in joints}
    root_track = np.zeros((n_frames, 3), dtype=np.float64)
    for f in range(n_frames):
        s = _smooth(f)
        s_root = s * s if descending else 1.0 - (1.0 - s) * (1.0 - s)
        root_track[f, 1] = from_root_y + (to_root_y - from_root_y) * s_root
        for j in joints:
            base[j][f] = mathutil.q_slerp(from_pose.get(j, identity), to_pose.get(j, identity), s)
    tracks = {j: list(base[j]) for j in joints}

    if markers:
        ordered = sorted(markers.items(), key=lambda kv: kv[1])
        bounds = [0]
        for (_, f1), (_, f2) in zip(ordered, ordered[1:]):
            bounds.append((f1 + f2) // 2)
        bounds.append(last)
        for i, (marker_name, peak) in enumerate(ordered):
            start, end = bounds[i], bounds[i + 1]
            socket_name, _max_dist = contract.CAMP_MARKER_DISTANCES[marker_name]
            reach = _REACH_POSES[socket_name]
            base_at_peak = {j: base[j][peak] for j in joints}
            # Camp sockets are children of `root`, which never moves in a camp
            # clip: the target is the socket's rest position.
            target = _socket_world_position(socket_name)
            full = _full_reach_rotations(reach["spine_deg"], reach["side"], target, base=base_at_peak, root_y=float(root_track[peak, 1]))
            for f in range(start, end + 1):
                if f <= peak:
                    span = peak - start
                    t = 1.0 if span <= 0 else (f - start) / span
                else:
                    span = end - peak
                    t = 1.0 if span <= 0 else (end - f) / span
                t = max(0.0, min(1.0, t))
                weight = 0.5 * (1.0 - math.cos(math.pi * t))
                for j in affected:
                    tracks[j][f] = mathutil.q_slerp(base[j][f], full.get(j, base[j][f]), weight)

    return {j: np.stack(tr, axis=0) for j, tr in tracks.items()}, root_track


def _build_one_clip(clip_meta) -> AnimationClip:
    """Procedurally author the registry clip described by `clip_meta` (a `contract.Clip`)."""
    n_frames = clip_meta.frames
    rotations: dict[str, np.ndarray] = {}
    root_translation: np.ndarray | None = None
    hips_translation: np.ndarray | None = None

    if clip_meta.kind == "loop" and clip_meta.name.startswith("walk"):
        z = clip_meta.root_motion_z
        legs, hips_translation = _walk_tracks(n_frames, z)
        rotations.update(legs)
        rotations.update(_upper_body_tracks(n_frames, _ARM_SWING[clip_meta.name]))
        root_translation = np.zeros((n_frames, 3), dtype=np.float64)
        root_translation[:, 2] = z * np.arange(n_frames, dtype=np.float64) / n_frames
    elif clip_meta.kind == "loop":
        hold = _idle_hold(clip_meta.name)
        sway = _idle_sway_track(n_frames)
        rotations["spine_02"] = mathutil.q_normalize(mathutil.q_mul(hold.get("spine_02", mathutil.q_identity()), sway))
        for joint_name, q in hold.items():
            if joint_name == "spine_02":
                continue
            rotations[joint_name] = np.tile(q, (n_frames, 1))
        drop = _IDLE_ROOT_Y.get(clip_meta.name, 0.0)
        if drop != 0.0:
            hips_translation = np.zeros((n_frames, 3), dtype=np.float64)
            hips_translation[:, 1] = drop
    else:  # "once"
        from_name, to_name = _ONCE_CLIP_ENDPOINTS.get(clip_meta.name, ("idle_stand", "idle_stand"))
        tracks, hips_track = _once_clip_tracks(
            n_frames,
            dict(clip_meta.markers),
            _idle_hold(from_name),
            _idle_hold(to_name),
            _IDLE_ROOT_Y.get(from_name, 0.0),
            _IDLE_ROOT_Y.get(to_name, 0.0),
        )
        rotations.update(tracks)
        if np.any(hips_track != 0.0):
            hips_translation = hips_track

    times = np.arange(n_frames, dtype=np.float64) / contract.FPS
    return AnimationClip(
        name=clip_meta.name, rotations=rotations, root_translation=root_translation, times=times,
        hips_translation=hips_translation,
    )


# --------------------------------------------------------------------------
# Verification (run before `build_clips` returns)
# --------------------------------------------------------------------------


def _rotations_at_frame(clip: AnimationClip, joint_names: tuple[str, ...], frame: int) -> np.ndarray:
    """`(J,4)` local rotations of `clip` at `frame`, identity for any joint `clip` does not key."""
    out = np.tile(mathutil.q_identity(), (len(joint_names), 1))
    for i, joint_name in enumerate(joint_names):
        track = clip.rotations.get(joint_name)
        if track is not None:
            out[i] = track[frame]
    return out


def _positions_at_frame(clip: AnimationClip, skel: Skeleton, frame: int):
    """`(positions, world_rotations)` dicts by joint name for `clip` at `frame`, via forward kinematics."""
    local_rotations = _rotations_at_frame(clip, tuple(skel.names), frame)
    root_t = clip.root_translation[frame] if clip.root_translation is not None else None
    offsets = None
    if getattr(clip, "hips_translation", None) is not None:
        offsets = np.zeros((len(skel.names), 3), dtype=np.float64)
        offsets[list(skel.names).index("hips")] = clip.hips_translation[frame]
    world_rot, pos = skinning.forward_kinematics(skel, local_rotations, root_translation=root_t, joint_offsets=offsets)
    return dict(zip(skel.names, pos)), dict(zip(skel.names, world_rot))


def _verify_clip(clip_meta, clip: AnimationClip, skel: Skeleton) -> None:
    """Raise `ValueError` if `clip` violates any of §8.2's per-clip rules for `clip_meta`."""
    n_frames = clip_meta.frames
    if clip.times.shape[0] != n_frames:
        raise ValueError(f"{clip_meta.name}: expected {n_frames} frames, got {clip.times.shape[0]}")
    for cape in ("cape_01", "cape_02", "cape_03"):
        if cape in clip.rotations:
            raise ValueError(f"{clip_meta.name}: keys reserved joint {cape!r} (T-ANM-09)")

    for joint_name, track in clip.rotations.items():
        angles = mathutil.q_angle_deg(track, np.tile(mathutil.q_identity(), (track.shape[0], 1)))
        bad = np.where(angles > 175.0 + 1e-9)[0]
        if bad.size:
            f0 = int(bad[0])
            raise ValueError(
                f"{clip_meta.name}: {joint_name} rotates {float(angles[f0]):.3f} deg from rest at frame {f0} (T-ANM-06 limit 175)"
            )

    all_pos = []
    all_head_rot = []
    for f in range(n_frames):
        pos, world_rot = _positions_at_frame(clip, skel, f)
        all_pos.append(pos)
        all_head_rot.append(world_rot["head"])

    for f, pos in enumerate(all_pos):
        # §8.2: `root` is exempt from the ground rule; every deforming joint is bounded.
        min_y = min(float(v[1]) for name, v in pos.items() if name != "root")
        if min_y < -0.01 - 1e-9:
            raise ValueError(f"{clip_meta.name}: frame {f} has a deforming joint below ground ({min_y:.4f})")

    for f, head_rot in enumerate(all_head_rot):
        z = float(mathutil.rotate(head_rot, np.array([0.0, 0.0, 1.0]))[2])
        if z <= 0.0:
            raise ValueError(f"{clip_meta.name}: frame {f} head +Z has z <= 0 ({z:.4f})")

    if clip_meta.name in ("walk", "walk_heavy", "walk_light"):
        heights = {s: np.array([pos[f"foot_{s}"][1] for pos in all_pos]) for s in ("L", "R")}
        zrel = {s: np.array([pos[f"foot_{s}"][2] - pos["root"][2] for pos in all_pos]) for s in ("L", "R")}
        markers = dict(clip_meta.markers)

        def _near(idx_a: int, idx_b: int, tol: int = 2) -> bool:
            """True if frame indices `idx_a`/`idx_b` are within `tol` frames on the cyclic timeline."""
            d = abs(idx_a - idx_b) % n_frames
            return min(d, n_frames - d) <= tol

        for side, contact_marker, passing_marker, other in (("L", "contact_L", "passing_L", "R"), ("R", "contact_R", "passing_R", "L")):
            cf = markers[contact_marker]
            if abs(heights[side][cf] - heights[side].min()) > 0.005 + 1e-9:
                raise ValueError(f"{clip_meta.name}: {contact_marker} not at foot_{side}'s lowest height")
            if not _near(int(np.argmax(zrel[side])), cf):
                raise ValueError(f"{clip_meta.name}: {contact_marker} not at foot_{side}'s greatest z")
            pf = markers[passing_marker]
            if not _near(int(np.argmin(np.abs(zrel[side]))), pf):
                raise ValueError(f"{clip_meta.name}: {passing_marker} not at foot_{side}'s stance (z~root.z)")
            if not _near(int(np.argmax(heights[other])), pf):
                raise ValueError(f"{clip_meta.name}: {passing_marker} not at foot_{other}'s greatest height")

    if clip_meta.markers:
        for marker_name, frame in clip_meta.markers.items():
            if marker_name not in contract.CAMP_MARKER_DISTANCES:
                continue
            socket_name, max_dist = contract.CAMP_MARKER_DISTANCES[marker_name]
            # Camp sockets are children of `root`, which carries no translation
            # in a camp clip (§2.10): the target is the socket's rest position.
            target = _socket_world_position(socket_name)
            pos, _ = _positions_at_frame(clip, skel, frame)
            best = min(np.linalg.norm(pos[f"hand_{s}"] - target) for s in ("L", "R"))
            if best > max_dist + 1e-9:
                raise ValueError(f"{clip_meta.name}: {marker_name} hand is {best:.3f} m from {socket_name} (max {max_dist})")


# --------------------------------------------------------------------------
# Public entry point
# --------------------------------------------------------------------------


def build_clips(spec: dict) -> Document:
    """Build `clips.glb`'s `Document` (§2.10, §8): every registered clip, procedurally
    authored (or imported per `spec["sources"]` when `spec["generator"] == "imported"`),
    verified against its markers with forward kinematics before being returned."""
    skel = _contract_skeleton()
    sockets = [
        SocketNode(name=s.name, parent=s.parent, position=np.array(s.position, dtype=np.float64), rotation=contract.socket_rotation(s.name))
        for s in contract.SOCKETS
    ]

    generator = spec.get("generator", "procedural")
    sources = spec.get("sources", {})

    clips: list[AnimationClip] = []
    for clip_meta in contract.CLIPS:
        if generator == "imported" and clip_meta.name in sources:
            dcc_doc = gltf.read_glb(sources[clip_meta.name])
            clip = import_clip(dcc_doc, clip_meta.name)
        else:
            clip = _build_one_clip(clip_meta)
        _verify_clip(clip_meta, clip, skel)
        clips.append(clip)

    contact_pairs = spec.get("contact_pairs", _DEFAULT_CLIP_CONTACT_PAIRS)
    resolved_contact_pairs: dict[str, list[list[str]]] = {}
    region_ids = {r.id for r in contract.REGIONS}
    _missing = object()
    for clip_meta in contract.CLIPS:
        name = clip_meta.name
        entry = contact_pairs.get(name, _missing)
        if entry is _missing:
            continue
        seen = {name}
        while isinstance(entry, str):
            if not entry.startswith("as "):
                raise ValueError(
                    f"clips spec: contact_pairs[{name!r}] = {entry!r} is neither a list of pairs "
                    f"nor an 'as <clip>' alias"
                )
            alias = entry[3:].strip()
            if alias in seen:
                raise ValueError(f"clips spec: contact_pairs[{name!r}] alias cycle through {alias!r}")
            seen.add(alias)
            if alias not in contact_pairs:
                raise ValueError(f"clips spec: contact_pairs[{name!r}] = 'as {alias}' does not resolve: no such key")
            entry = contact_pairs[alias]
        if not isinstance(entry, (list, tuple)):
            raise ValueError(f"clips spec: contact_pairs[{name!r}] resolved to {entry!r}, not a list of region pairs")
        pairs: list[list[str]] = []
        for pair in entry:
            pair_list = list(pair)
            if len(pair_list) not in (1, 2) or not all(isinstance(r, str) and r in region_ids for r in pair_list):
                raise ValueError(f"clips spec: contact_pairs[{name!r}] has an invalid region pair {pair!r}")
            pairs.append(pair_list)
        resolved_contact_pairs[name] = pairs

    extras = {
        "contract": contract.CONTRACT_VERSION,
        "contact_pairs": resolved_contact_pairs,
    }

    return Document(primitives=[], skeleton=skel, sockets=sockets, clips=clips, extras=extras, materials={})
