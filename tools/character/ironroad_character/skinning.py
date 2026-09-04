"""Forward kinematics and linear blend skinning (§3.2, §8.1).

A skeleton is any object exposing `names: list[str]`, `parents: list[int]`
(`-1` for the root), `rest_positions: (J,3) float64` and `rest_rotations:
(J,4) float64 | None`. Every joint's rest orientation MUST be the identity
(§1.3); `rest_rotations` may be `None` (treated as all-identity) or an
all-identity array, and every function here that touches it raises
`ValueError` if it is anything else -- this is `gltf.Skeleton`'s shape,
matched by duck typing so this module has no dependency on `gltf.py`.

Joints MUST be listed with every parent occurring before its children (true
of the §2.5 table and of any skeleton derived from it); forward_kinematics
processes them in that order in one pass.
"""

from __future__ import annotations

import numpy as np

from . import mathutil

__all__ = [
    "local_rest",
    "forward_kinematics",
    "inverse_bind",
    "linear_blend",
    "posed_joint_positions",
]

# §1.3: "Every joint's world-space orientation at rest is the identity." This
# is a hard contract invariant, not a per-skeleton option -- §10.3's reserved
# extension points cover joint *translations* (`joint_offsets`) and never a
# non-identity rest *orientation*. A `skel.rest_rotations` that disagrees
# means the caller (e.g. a raw DCC-derived `gltf.Skeleton`, §8.1) has not
# been through the rest-relative import conversion yet, so we reject it here
# rather than silently building a rest pose that only some of this module's
# functions actually account for.
_REST_ROTATION_TOLERANCE_DEG = 1e-6


def _check_rest_rotations_identity(skel) -> None:
    rest_rotations = getattr(skel, "rest_rotations", None)
    if rest_rotations is None:
        return
    rest_rotations = np.asarray(rest_rotations, dtype=np.float64)
    identity = np.tile(mathutil.q_identity(), (rest_rotations.shape[0], 1))
    angles = np.atleast_1d(mathutil.q_angle_deg(rest_rotations, identity))
    if np.any(angles > _REST_ROTATION_TOLERANCE_DEG):
        bad = int(np.argmax(angles))
        raise ValueError(
            f"skel.rest_rotations[{bad}] is {angles[bad]:.4f} deg from the "
            "identity; §1.3 requires every joint's rest orientation to be "
            "the identity (a non-identity DCC rest must be converted by the "
            "§8.1 import pipeline before reaching skinning.py)"
        )


def local_rest(skel) -> np.ndarray:
    """Parent-relative rest translation for every joint, shape (J,3) metres.

    Every joint's rest orientation is the identity (§1.3), so the local rest
    transform is translation-only: the rest position minus the parent's rest
    position (the root's own rest position for a parentless joint).
    Raises `ValueError` if `skel.rest_rotations` is present and not the
    identity for every joint (see `_check_rest_rotations_identity`).
    """
    _check_rest_rotations_identity(skel)
    positions = np.asarray(skel.rest_positions, dtype=np.float64)
    local = np.empty_like(positions)
    for j, parent in enumerate(skel.parents):
        local[j] = positions[j] if parent < 0 else positions[j] - positions[parent]
    return local


def forward_kinematics(skel, local_rotations: np.ndarray, root_translation=None, joint_offsets=None):
    """World joint rotations (J,4) and positions (J,3) from rest-relative local rotations.

    `local_rotations[j]` is the rest-relative rotation carrying joint j's
    parent frame to j's posed frame (§8.1); identity reproduces the rest
    pose. `root_translation` is an additional world-space translation
    (metres) applied to the root joint (§2.10); `None` means zero.
    `joint_offsets` is an optional (J,3) array of additional local
    translations (metres, in each joint's parent frame) added to the rest
    offsets -- the contract's `hips` y translation in camp clips (§2.10) and
    the reserved `joint_offsets` of §10.3; `None` means zero.
    """
    local_trans = local_rest(skel)
    local_rotations = np.asarray(local_rotations, dtype=np.float64)
    n_joints = len(skel.parents)
    world_rot = np.empty((n_joints, 4), dtype=np.float64)
    world_pos = np.empty((n_joints, 3), dtype=np.float64)
    root_t = np.zeros(3, dtype=np.float64) if root_translation is None else np.asarray(
        root_translation, dtype=np.float64
    )
    if joint_offsets is not None:
        local_trans = local_trans + np.asarray(joint_offsets, dtype=np.float64).reshape(n_joints, 3)

    for j, parent in enumerate(skel.parents):
        local_rot = mathutil.q_normalize(local_rotations[j])
        if parent < 0:
            world_rot[j] = local_rot
            world_pos[j] = local_trans[j] + root_t
        else:
            world_rot[j] = mathutil.q_mul(world_rot[parent], local_rot)
            world_pos[j] = world_pos[parent] + mathutil.rotate(world_rot[parent], local_trans[j])

    return world_rot, world_pos


def inverse_bind(skel) -> np.ndarray:
    """Inverse bind matrices (J,4,4): world-rest-space to joint-local-space transforms.

    Every joint's rest orientation is the identity (§1.3), so this is
    translation-only. Raises `ValueError` under the same condition as
    `local_rest` if `skel.rest_rotations` disagrees.
    """
    _check_rest_rotations_identity(skel)
    rest_positions = np.asarray(skel.rest_positions, dtype=np.float64)
    n_joints = rest_positions.shape[0]
    mats = np.tile(np.eye(4, dtype=np.float64), (n_joints, 1, 1))
    mats[:, :3, 3] = -rest_positions
    return mats


def linear_blend(
    P: np.ndarray,
    joints: np.ndarray,
    weights: np.ndarray,
    world_rotations: np.ndarray,
    world_positions: np.ndarray,
    inv_bind: np.ndarray,
) -> np.ndarray:
    """Linear blend skinning (§3.2): posed vertex positions (N,3) metres.

    `P` is (N,3) rest-space (post-morph) positions; `joints`/`weights` are
    (N,4) per-vertex joint indices and weights (at most 4 influences,
    weights summing to 1, §1.5); `world_rotations`/`world_positions` are the
    posed (J,4)/(J,3) joint transforms from `forward_kinematics`; `inv_bind`
    is `inverse_bind(skel)`'s (J,4,4). Vertices with zero weight on an
    influence slot are unaffected by that slot's joint index.
    """
    P = np.asarray(P, dtype=np.float64)
    joints = np.asarray(joints, dtype=np.int64)
    weights = np.asarray(weights, dtype=np.float64)
    world_rotations = np.asarray(world_rotations, dtype=np.float64)
    world_positions = np.asarray(world_positions, dtype=np.float64)
    inv_bind = np.asarray(inv_bind, dtype=np.float64)

    n_joints = world_positions.shape[0]
    skin = np.tile(np.eye(4, dtype=np.float64), (n_joints, 1, 1))
    skin[:, :3, :3] = mathutil.q_to_matrix(world_rotations)
    skin[:, :3, 3] = world_positions
    skin = skin @ inv_bind

    n_vertices = P.shape[0]
    P_h = np.concatenate([P, np.ones((n_vertices, 1), dtype=np.float64)], axis=1)
    out = np.zeros((n_vertices, 3), dtype=np.float64)
    for influence in range(joints.shape[1]):
        joint_idx = joints[:, influence]
        w = weights[:, influence]
        transformed = np.einsum("nij,nj->ni", skin[joint_idx], P_h)[:, :3]
        out += w[:, None] * transformed
    return out


def posed_joint_positions(skel, local_rotations: np.ndarray, root_translation=None) -> np.ndarray:
    """World-space joint positions (J,3) under a posed local-rotation set (wraps `forward_kinematics`)."""
    _, positions = forward_kinematics(skel, local_rotations, root_translation)
    return positions
