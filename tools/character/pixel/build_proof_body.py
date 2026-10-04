# out: design/authoring/2026-10-04-pixel-traveller-proof/isolation.json
# in: design/authoring/2026-09-09-rounded-muscles-v4/muscles.source.glb
"""The pixel traveller proof body (AD-040, roadmap ch-pixel-traveller-proof).

Starts from the accepted rounded v4 body (AD-027, PR #52), keeps its four
independent leg controls exactly, and adds:

- `proof_biceps`: one rounded growth control on both upper arms;
- weedy controls that make the zero-weight body the level-1 anchor
  (`50-base-level1-loincloth.png`). Each fades only with the muscles of its
  own region, so growing one muscle never thins or fattens another region:
  `proof_weedy_upper_arms` with biceps, `proof_weedy_legs` with the four leg
  muscles, `proof_weedy_static` (torso, shoulders, forearms) with skills that
  have no control yet and therefore stay at level 1 throughout the proof;
- simple hands over the source's tapered hand stubs (the source has no
  fingers), a linen loincloth and the Ironbound Barbell as extra primitives.

Pure numpy and the repository glTF codec; runs under plain Python or inside
Blender. The asset stays in the rest pose: poses come from the rig at render
time (`STANDING_POSE`, used by render_pixel.py).

    python3 tools/character/pixel/build_proof_body.py [--glb SCRATCH/proof_body.glb]

Prints, and writes to `isolation.json`, how far each control moves body
vertices outside its own region. The body itself is rebuilt in memory by
render_pixel.py in under a second, so the 2.6 MB glb (which would duplicate
the committed source) is written only on request, for inspection.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import sys
from pathlib import Path

import numpy as np

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tools" / "character"))
sys.path.insert(0, str(Path(__file__).resolve().parent))

from ironroad_character import contract, gltf, mathutil, skinning  # noqa: E402
from levels import weight as level_weight  # noqa: E402

SOURCE = REPO / "design/authoring/2026-09-09-rounded-muscles-v4/muscles.source.glb"
# approval.md beside the source pins this hash for the accepted v4 sculpt.
SOURCE_SHA256 = "8b7c7c081cb6b5da27d0b1b64c6f9f365fcfd02327ea06117a1df6bf8618808a"
REPORT = REPO / "design/authoring/2026-10-04-pixel-traveller-proof/isolation.json"

LEG_KEYS = {
    "quads": "artist_leg_quads",
    "hamstrings": "artist_leg_hamstrings",
    "glutes": "artist_leg_glutes",
    "calves": "artist_leg_calves",
}
BICEPS_KEY = "proof_biceps"
WEEDY_ARMS, WEEDY_LEGS, WEEDY_STATIC = (
    "proof_weedy_upper_arms",
    "proof_weedy_legs",
    "proof_weedy_static",
)
# Weedy fades out as its region's mean muscle weight reaches this (spec: 0.25).
WEEDY_FADE = 0.25

REGION = {r.id: i for i, r in enumerate(contract.REGIONS)}
UPPER_ARMS = ("upper_arm_L", "upper_arm_R")
LEGS = ("pelvis", "thigh_L", "shin_L", "foot_L", "thigh_R", "shin_R", "foot_R")

# Biceps at weight 1 adds this much radius at the belly's front. The approved
# ladder's upper arm is ~22 px wide at level 1 and ~70 px at level 99 on a
# 571 px figure (1.8 m): about 0.15 m of diameter, so ~0.07 m of radius.
BICEPS_PEAK_M = 0.070

# Proof standing pose: rest-relative local rotations, degrees about a
# canonical axis. The rig's idle_stand clip keeps the 45 degree A-pose arms,
# so the arms are lowered here; the right hand carries the barbell.
STANDING_POSE = {
    "shoulder_L": ((0, 0, 1), -6.0),
    "shoulder_R": ((0, 0, 1), 6.0),
    "upper_arm_L": ((0, 0, 1), -31.0),
    "upper_arm_R": ((0, 0, 1), 27.0),
    "lower_arm_L": ((1, 0, 0), -8.0),
    "lower_arm_R": ((1, 0, 0), -14.0),
}


def smooth5(lo, hi, x):
    t = np.clip((np.asarray(x, dtype=float) - lo) / (hi - lo), 0.0, 1.0)
    return t * t * t * (t * (6 * t - 15) + 10)


def joint_position(name: str) -> np.ndarray:
    return np.array(contract.JOINTS[contract.joint_index(name)].position, dtype=float)


def in_regions(region: np.ndarray, names) -> np.ndarray:
    return np.isin(region, [REGION[n] for n in names])


def limb_frame(points: np.ndarray, start: str, end: str):
    """Parameter t along a bone (0 at start joint, 1 at end) and the radial offset from its axis."""
    a, b = joint_position(start), joint_position(end)
    length = np.linalg.norm(b - a)
    axis = (b - a) / length
    v = points - a
    t = v @ axis / length
    radial = v - np.outer(t * length, axis)
    return t, radial


def biceps_delta(points: np.ndarray, region: np.ndarray) -> np.ndarray:
    """A rounded belly on the front and sides of each upper arm, nothing behind (triceps) or beyond."""
    delta = np.zeros_like(points)
    for side in ("L", "R"):
        mask = region == REGION[f"upper_arm_{side}"]
        t, radial = limb_frame(points[mask], f"upper_arm_{side}", f"lower_arm_{side}")
        r = np.linalg.norm(radial, axis=1)
        unit = radial / np.maximum(r, 1e-9)[:, None]
        # Belly peaks a little distal of mid-arm and closes before the shoulder and elbow.
        along = smooth5(0.08, 0.48, t) * (1 - smooth5(0.72, 0.98, t))
        facing = smooth5(-0.75, 0.65, unit[:, 2])
        delta[mask] = unit * (BICEPS_PEAK_M * along * facing)[:, None]
    return delta


def weedy_arms_delta(points: np.ndarray, region: np.ndarray) -> np.ndarray:
    """Thin, untrained upper arms: shrink towards the bone, most at the deltoid end."""
    delta = np.zeros_like(points)
    for side in ("L", "R"):
        mask = region == REGION[f"upper_arm_{side}"]
        t, radial = limb_frame(points[mask], f"upper_arm_{side}", f"lower_arm_{side}")
        shrink = 0.30 * smooth5(0.02, 0.18, t) * (1 - smooth5(0.80, 1.0, t)) + 0.12 * (
            t < 0.18
        ) * smooth5(-0.1, 0.18, t)
        delta[mask] = -radial * shrink[:, None]
    return delta


def weedy_legs_delta(points: np.ndarray, region: np.ndarray) -> np.ndarray:
    """Thin thighs and calves, faded to nothing at the hip crease, knee centre and ankle."""
    delta = np.zeros_like(points)
    for side in ("L", "R"):
        for reg, start, end, amount, lo, hi in (
            (
                f"thigh_{side}",
                f"upper_leg_{side}",
                f"lower_leg_{side}",
                0.26,
                (0.05, 0.25),
                (0.85, 1.05),
            ),
            (
                f"shin_{side}",
                f"lower_leg_{side}",
                f"foot_{side}",
                0.16,
                (-0.02, 0.12),
                (0.70, 0.95),
            ),
        ):
            mask = region == REGION[reg]
            t, radial = limb_frame(points[mask], start, end)
            shrink = amount * smooth5(*lo, t) * (1 - smooth5(*hi, t))
            delta[mask] = -radial * shrink[:, None]
    return delta


def weedy_static_delta(points: np.ndarray, region: np.ndarray) -> np.ndarray:
    """Torso, shoulders and forearms of an untrained man: narrow waist, flat chest, thin forearms."""
    delta = np.zeros_like(points)
    x, y, z = points.T
    torso = in_regions(region, ("torso_upper", "torso_lower", "neck"))
    # Narrow towards the waist and pull the boxy chest corners in.
    taper = 0.08 * smooth5(0.98, 1.08, y) * (
        1 - smooth5(1.12, 1.36, y)
    ) + 0.08 * smooth5(1.08, 1.16, y) * (1 - smooth5(1.30, 1.46, y))
    delta[torso, 0] = -x[torso] * taper[torso]
    flatten = 0.12 * smooth5(1.0, 1.08, y) * (1 - smooth5(1.36, 1.48, y))
    delta[torso, 2] = -np.maximum(z[torso], 0) * flatten[torso]
    # Slope the shoulder line down from the neck instead of the source's flat shelf.
    shelf = torso & (y > 1.40)
    slope = 0.10 * smooth5(0.05, 0.20, np.abs(x)) * smooth5(1.40, 1.48, y)
    delta[shelf, 1] -= (slope * (y - 1.40))[shelf]
    for side in ("L", "R"):
        mask = region == REGION[f"forearm_{side}"]
        t, radial = limb_frame(points[mask], f"lower_arm_{side}", f"hand_{side}")
        shrink = 0.18 * smooth5(0.0, 0.2, t) * (1 - smooth5(0.85, 1.05, t))
        delta[mask] = -radial * shrink[:, None]
    return delta


def basis_corrections(points: np.ndarray, region: np.ndarray) -> np.ndarray:
    """Two fixes where no control reaches: the source hands taper to a blade,
    so pull them inside the proof hands; the source feet are narrow stubs, so
    splay the forefoot towards the anchor's broad bare feet."""
    out = points.copy()
    for side, s in (("L", 1.0), ("R", -1.0)):
        mask = region == REGION[f"foot_{side}"]
        centre = 0.10 * s
        spread = 1.0 + 0.30 * smooth5(0.0, 0.11, points[mask, 2])
        out[mask, 0] = centre + (points[mask, 0] - centre) * spread
    for side in ("L", "R"):
        mask = region == REGION[f"hand_{side}"]
        wrist = joint_position(f"hand_{side}")
        out[mask] = wrist + (points[mask] - wrist) * 0.55
    return out


# ---------------------------------------------------------------- kit meshes


def ellipsoid(centre, radii, axes=np.eye(3), sides=16, rings=10):
    """Closed ellipsoid (UV sphere); `axes` rows are its local x, y, z directions."""
    centre, radii, axes = (np.asarray(a, dtype=float) for a in (centre, radii, axes))
    points = [np.array([0.0, -1.0, 0.0])]
    for i in range(1, rings):
        phi = -np.pi / 2 + np.pi * i / rings
        for j in range(sides):
            th = 2 * np.pi * j / sides
            points.append(
                np.array(
                    [np.cos(phi) * np.cos(th), np.sin(phi), np.cos(phi) * np.sin(th)]
                )
            )
    points.append(np.array([0.0, 1.0, 0.0]))
    pts = centre + (np.array(points) * radii) @ axes
    faces = []
    top = len(points) - 1
    for j in range(sides):
        faces.append((0, 1 + (j + 1) % sides, 1 + j))
    for i in range(rings - 2):
        for j in range(sides):
            a, b = 1 + i * sides + j, 1 + i * sides + (j + 1) % sides
            faces += [(a, b, b + sides), (a, b + sides, a + sides)]
    base = 1 + (rings - 2) * sides
    for j in range(sides):
        faces.append((base + j, base + (j + 1) % sides, top))
    return pts, np.array(faces, dtype=np.int64)[:, ::-1].copy()


def cylinder(a, b, radius, sides=12, caps=True):
    a, b = np.asarray(a, dtype=float), np.asarray(b, dtype=float)
    axis = (b - a) / np.linalg.norm(b - a)
    helper = (
        np.array([0.0, 0.0, 1.0]) if abs(axis[2]) < 0.9 else np.array([1.0, 0.0, 0.0])
    )
    u = np.cross(axis, helper)
    u /= np.linalg.norm(u)
    v = np.cross(axis, u)
    ring = [
        np.cos(2 * np.pi * j / sides) * u + np.sin(2 * np.pi * j / sides) * v
        for j in range(sides)
    ]
    pts = [a + radius * r for r in ring] + [b + radius * r for r in ring]
    faces = []
    for j in range(sides):
        k = (j + 1) % sides
        faces += [(j, k, sides + k), (j, sides + k, sides + j)]
    if caps:
        pts += [a, b]
        ca, cb = 2 * sides, 2 * sides + 1
        for j in range(sides):
            k = (j + 1) % sides
            faces += [(ca, k, j), (cb, sides + j, sides + k)]
    return np.array(pts), np.array(faces, dtype=np.int64)


def merge(parts):
    pts, faces, labels = [], [], []
    offset = 0
    for p, f, label in parts:
        pts.append(p)
        faces.append(f + offset)
        labels += [label] * len(p)
        offset += len(p)
    return np.vstack(pts), np.vstack(faces), np.array(labels, dtype=np.uint8)


def pose_rotations(skel, pose=STANDING_POSE) -> np.ndarray:
    rots = np.tile(mathutil.q_identity(), (len(skel.names), 1))
    for name, (axis, degrees) in pose.items():
        rots[skel.names.index(name)] = mathutil.q_from_axis_angle(
            np.array(axis, dtype=float), degrees
        )
    return rots


def joint_world(skel, pose=STANDING_POSE):
    return skinning.forward_kinematics(skel, pose_rotations(skel, pose))


def to_rest_of_joint(points_posed, skel, joint, pose=STANDING_POSE):
    """Rest-space points that a rigid binding to `joint` carries onto `points_posed`."""
    world_rot, world_pos = joint_world(skel, pose)
    j = skel.names.index(joint)
    inv = mathutil.q_to_matrix(mathutil.q_conj(world_rot[j]))
    return (np.asarray(points_posed) - world_pos[j]) @ inv.T + skel.rest_positions[j]


# Kit part labels; render_pixel.py colours by these.
PART = {
    "skin": 0,
    "cloth": 1,
    "cloth_knot": 2,
    "grip": 3,
    "bar": 4,
    "plate": 5,
    "loop": 6,
}


def hands(skel):
    """Simple hands (the source has no fingers): an open hand on the left, a fist on the right."""
    prims = []
    for side, fist in (("L", False), ("R", True)):
        s = 1.0 if side == "L" else -1.0
        wrist = joint_position(f"hand_{side}")
        elbow = joint_position(f"lower_arm_{side}")
        along = (wrist - elbow) / np.linalg.norm(wrist - elbow)
        side_axis = np.cross(np.array([0, 0, 1.0]), along) * s
        side_axis /= np.linalg.norm(side_axis)
        axes = np.vstack([side_axis, along, np.cross(side_axis, along)])
        if fist:
            palm, _ = ellipsoid(wrist + along * 0.050, (0.034, 0.050, 0.040), axes)
            f = ellipsoid((0, 0, 0), (1, 1, 1))[1]
            thumb, tf = ellipsoid(
                wrist + along * 0.035 + np.array([0, 0, 0.03]),
                (0.014, 0.026, 0.014),
                axes,
            )
        else:
            palm, _ = ellipsoid(wrist + along * 0.068, (0.032, 0.075, 0.017), axes)
            f = ellipsoid((0, 0, 0), (1, 1, 1))[1]
            thumb, tf = ellipsoid(
                wrist + along * 0.040 + np.array([0, 0, 0.022]) - side_axis * 0.012 * s,
                (0.011, 0.032, 0.011),
                axes,
            )
        pts, faces, labels = merge([(palm, f, PART["skin"]), (thumb, tf, PART["skin"])])
        prims.append((f"hand_{side}", pts, faces, labels, f"hand_{side}"))
    return prims


def loincloth(body_points, body_faces, body_normals, region):
    """A wrap from the waist to the upper thigh plus a front flap and a knot on his left hip.

    The wrap is an 8 mm offset of the body's own surface, so it carries every
    body control (growth and weedy) unchanged; the flap carries the forward
    growth of the body under it.
    """
    y = body_points[:, 1]
    x = body_points[:, 0]
    keep_v = (
        (y > 0.80)
        & (y < 1.035)
        & in_regions(region, ("pelvis", "torso_lower", "thigh_L", "thigh_R"))
    )
    # Lower in front than at the sides: the cloth drops over the groin.
    hem = 0.86 - 0.04 * smooth5(0.0, 0.10, -np.abs(x) + 0.10)
    keep_v &= y > hem
    faces = body_faces[keep_v[body_faces].all(axis=1)]
    used = np.unique(faces)
    remap = -np.ones(len(body_points), dtype=np.int64)
    remap[used] = np.arange(len(used))
    wrap = body_points[used] + body_normals[used] * 0.008
    return used, wrap, remap[faces]


def flap_mesh(front_profile):
    """The hanging front panel: hip width at the waist, hem slanting down to his right."""
    cols, rows = 24, 14
    pts = []
    for i in range(rows + 1):
        v = i / rows
        for j in range(cols + 1):
            u = j / cols  # 0 at his right hip (the viewer's left)
            half = 0.155 - 0.035 * v
            bottom = 0.715 + 0.125 * u**1.5
            pts.append([-half + 2 * half * u, 1.025 + (bottom - 1.025) * v, 0.0])
    pts = np.array(pts)
    pts[:, 2] = flap_depth(pts, front_profile)
    # Vertical folds that deepen towards the hem, as in the anchor.
    u = (pts[:, 0] + 0.155) / 0.31
    v = (1.025 - pts[:, 1]) / 0.31
    pts[:, 2] += 0.006 * np.sin(2 * np.pi * (3.2 * u + 0.15)) * np.clip(v + 0.2, 0, 1)
    faces = []
    for i in range(rows):
        for j in range(cols):
            a = i * (cols + 1) + j
            faces += [(a, a + cols + 2, a + 1), (a, a + cols + 1, a + cols + 2)]
    return pts, np.array(faces, dtype=np.int64)


def flap_depth(pts, front_profile):
    """Cloth hangs from the most forward point above it, 22 mm proud, curving back at the sides."""
    grid = np.linspace(0.70, 1.03, 67)
    hang = np.maximum.accumulate(front_profile(grid)[::-1])[::-1]
    return np.interp(pts[:, 1], grid, hang) + 0.022 - 0.45 * pts[:, 0] ** 2


def barbell(skel):
    """The Ironbound Barbell in the right fist: grip up, bar down and outward, plate stack at the bottom.

    Built in the standing pose's world space, then carried back to the
    right hand's rest frame so the rig moves it with the hand.
    """
    world_rot, world_pos = joint_world(skel)
    hand = world_pos[skel.names.index("hand_R")]
    elbow = world_pos[skel.names.index("lower_arm_R")]
    along = (hand - elbow) / np.linalg.norm(hand - elbow)
    grip_centre = hand + along * 0.050 + np.array([0.0, 0.0, 0.004])
    down = np.array([-0.30, -0.95, 0.06])
    down /= np.linalg.norm(down)
    top = grip_centre - down * 0.085
    bar_end = grip_centre + down * 0.56
    plates_centre = grip_centre + down * 0.45
    parts = [
        cylinder(top, grip_centre + down * 0.07, 0.019, 12) + (PART["grip"],),
        cylinder(grip_centre + down * 0.07, bar_end, 0.014, 12) + (PART["bar"],),
    ]
    for k, (radius, offset) in enumerate(
        (
            (0.085, -0.075),
            (0.115, -0.040),
            (0.120, -0.005),
            (0.120, 0.030),
            (0.105, 0.064),
        )
    ):
        c = plates_centre + down * offset
        parts.append(
            cylinder(c - down * 0.015, c + down * 0.015, radius, 24) + (PART["plate"],)
        )
    # Wrist loop: a thin ring hanging from the grip top beside the fist.
    loop_pts, loop_faces = [], []
    centre = top + np.array([-0.025, -0.075, 0.03])
    n = 16
    for j in range(n):
        th = 2 * np.pi * j / n
        p = centre + np.array([0.022 * np.cos(th), 0.075 * np.sin(th), 0.0])
        q = centre + np.array([0.028 * np.cos(th), 0.081 * np.sin(th), 0.004])
        loop_pts += [p, q]
    loop_pts = np.array(loop_pts)
    for j in range(n):
        a, b = 2 * j, 2 * ((j + 1) % n)
        loop_faces += [(a, b, b + 1), (a, b + 1, a + 1)]
    parts.append((loop_pts, np.array(loop_faces, dtype=np.int64), PART["loop"]))
    pts, faces, labels = merge(parts)
    return to_rest_of_joint(pts, skel, "hand_R"), faces, labels


# ---------------------------------------------------------------- assembly


def vertex_normals(points, faces):
    tri = points[faces]
    fn = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])
    n = np.zeros_like(points)
    for k in range(3):
        np.add.at(n, faces[:, k], fn)
    return n / np.maximum(np.linalg.norm(n, axis=1), 1e-12)[:, None]


def rigid(joint_index, count):
    joints = np.zeros((count, 4), dtype=np.int64)
    joints[:, 0] = joint_index
    weights = np.zeros((count, 4))
    weights[:, 0] = 1.0
    return joints, weights


def build(source=SOURCE) -> gltf.Document:
    payload = Path(source).read_bytes()
    if hashlib.sha256(payload).hexdigest() != SOURCE_SHA256:
        raise ValueError(
            f"{source} is not the accepted v4 sculpt pinned in approval.md"
        )
    doc = gltf.read_glb(source)
    src = doc.primitives[0]
    skel = doc.skeleton
    region = np.asarray(src.region)
    basis = basis_corrections(src.positions, region)
    targets = {name: src.targets[name].copy() for name in LEG_KEYS.values()}
    targets[BICEPS_KEY] = biceps_delta(basis, region)
    targets[WEEDY_ARMS] = weedy_arms_delta(basis, region)
    targets[WEEDY_LEGS] = weedy_legs_delta(basis, region)
    targets[WEEDY_STATIC] = weedy_static_delta(basis, region)
    body = gltf.Primitive(
        name="body",
        positions=basis,
        indices=src.indices.copy(),
        joints=src.joints.copy(),
        weights=src.weights.copy(),
        targets=targets,
        region=region.astype(np.uint8),
        extras={"parts": "skin"},
    )
    prims = [body]

    for name, pts, faces, labels, joint in hands(skel):
        joints, weights = rigid(skel.names.index(joint), len(pts))
        prims.append(
            gltf.Primitive(
                name=name,
                positions=pts,
                indices=faces,
                joints=joints,
                weights=weights,
                targets={k: np.zeros_like(pts) for k in targets},
                region=labels,
                extras={"parts": "label"},
            )
        )

    normals = vertex_normals(basis, src.indices)
    used, wrap, wrap_faces = loincloth(basis, src.indices, normals, region)
    wrap_targets = {k: d[used].copy() for k, d in targets.items()}
    labels = np.full(len(wrap), PART["cloth"], dtype=np.uint8)
    prims.append(
        gltf.Primitive(
            name="loincloth_wrap",
            positions=wrap,
            indices=wrap_faces,
            joints=src.joints[used].copy(),
            weights=src.weights[used].copy(),
            targets=wrap_targets,
            region=labels,
            extras={"parts": "label"},
        )
    )

    front = in_regions(region, ("pelvis", "thigh_L", "thigh_R", "torso_lower")) & (
        basis[:, 2] > 0
    )

    under_flap = front & (np.abs(basis[:, 0]) < 0.15)

    def front_profile(delta):
        cand = (basis + delta)[under_flap]

        def at(ys):
            out = np.zeros(len(ys))
            for i, qy in enumerate(ys):
                near = np.abs(cand[:, 1] - qy) < 0.012
                out[i] = cand[near, 2].max() if near.any() else 0.0
            return out

        return at

    flap, flap_faces = flap_mesh(front_profile(np.zeros_like(basis)))
    flap_targets = {}
    for k, d in targets.items():
        delta = np.zeros_like(flap)
        delta[:, 2] = flap_depth(flap, front_profile(d)) - flap[:, 2]
        flap_targets[k] = delta
    joints, weights = rigid(skel.names.index("hips"), len(flap))
    prims.append(
        gltf.Primitive(
            name="loincloth_flap",
            positions=flap,
            indices=flap_faces,
            joints=joints,
            weights=weights,
            targets=flap_targets,
            region=np.full(len(flap), PART["cloth"], dtype=np.uint8),
            extras={"parts": "label"},
        )
    )

    knot_parts = [
        ellipsoid((0.150, 0.990, 0.118), (0.030, 0.026, 0.018)) + (PART["cloth_knot"],),
        ellipsoid((0.163, 0.925, 0.122), (0.016, 0.055, 0.008)) + (PART["cloth_knot"],),
        ellipsoid((0.138, 0.935, 0.124), (0.013, 0.045, 0.008)) + (PART["cloth_knot"],),
    ]
    kp, kf, kl = merge(knot_parts)
    knot_targets = {}
    for k, d in targets.items():
        near = np.argmin(
            np.linalg.norm(basis[None, :, :] - kp[:, None, :], axis=2), axis=1
        )
        knot_targets[k] = d[near].copy()
    joints, weights = rigid(skel.names.index("hips"), len(kp))
    prims.append(
        gltf.Primitive(
            name="loincloth_knot",
            positions=kp,
            indices=kf,
            joints=joints,
            weights=weights,
            targets=knot_targets,
            region=kl,
            extras={"parts": "label"},
        )
    )

    bp, bf, bl = barbell(skel)
    joints, weights = rigid(skel.names.index("hand_R"), len(bp))
    prims.append(
        gltf.Primitive(
            name="barbell",
            positions=bp,
            indices=bf,
            joints=joints,
            weights=weights,
            targets={k: np.zeros_like(bp) for k in targets},
            region=bl,
            extras={"parts": "label"},
        )
    )

    out = gltf.Document(
        primitives=prims,
        skeleton=skel,
        sockets=[],
        clips=[],
        materials={},
        extras={
            "ironroad": {
                "asset": "pixel_traveller_proof_body",
                "proof_only": True,
                "source": str(SOURCE.relative_to(REPO)),
                "source_sha256": SOURCE_SHA256,
                "standing_pose_degrees": {
                    k: [list(a), d] for k, (a, d) in STANDING_POSE.items()
                },
                "part_labels": PART,
            }
        },
    )
    return out


# ---------------------------------------------------------------- controls


def controls(levels: dict[str, int]) -> dict[str, float]:
    """Skill levels -> key weights. Each key reads only its own muscle(s)."""
    w = {skill: level_weight(levels.get(skill, 1)) for skill in ("biceps", *LEG_KEYS)}
    out = {LEG_KEYS[s]: w[s] for s in LEG_KEYS}
    out[BICEPS_KEY] = w["biceps"]
    out[WEEDY_ARMS] = max(0.0, 1.0 - w["biceps"] / WEEDY_FADE)
    out[WEEDY_LEGS] = max(
        0.0, 1.0 - float(np.mean([w[s] for s in LEG_KEYS])) / WEEDY_FADE
    )
    # Chest, back, shoulders, core and forearms have no control in the proof.
    out[WEEDY_STATIC] = 1.0
    return out


def evaluate(prim: gltf.Primitive, weights: dict[str, float]) -> np.ndarray:
    pts = prim.positions.copy()
    for name, value in weights.items():
        if value and name in prim.targets:
            pts += value * prim.targets[name]
    return pts


def relax_shoulders(points, faces, skel, world_pos, radius=0.10, passes=12):
    """Pose corrective: lowering the rest A-pose arms with linear blend skinning
    folds the shoulder top into a boxy pad; relax the surface around each shoulder."""
    out = points.copy()
    edges = np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]])
    src, dst = np.r_[edges[:, 0], edges[:, 1]], np.r_[edges[:, 1], edges[:, 0]]
    count = np.bincount(src, minlength=len(points)).astype(float)
    weight = np.zeros(len(points))
    for side in ("L", "R"):
        joint = world_pos[skel.names.index(f"upper_arm_{side}")]
        dist = np.linalg.norm(points - joint, axis=1)
        weight = np.maximum(weight, smooth5(radius, radius * 0.4, dist))
    for _ in range(passes):
        mean = np.stack([np.bincount(src, weights=out[dst, c], minlength=len(out)) for c in range(3)], 1)
        out += 0.5 * weight[:, None] * (mean / np.maximum(count, 1)[:, None] - out)
    return out



def shoulder_corrective(prim, skel):
    """A fixed pose corrective: the relax of the unmorphed basis in the standing
    pose, added unchanged whatever the controls, so no control leaks through it."""
    world_rot, world_pos = joint_world(skel)
    posed = skinning.linear_blend(prim.positions, prim.joints, prim.weights, world_rot, world_pos, skinning.inverse_bind(skel))
    return relax_shoulders(posed, prim.indices, skel, world_pos) - posed


def posed_body(prim, weights, skel, corrective=None):
    """The body as rendered: morphed, skinned into the standing pose, shoulder corrective added."""
    world_rot, world_pos = joint_world(skel)
    posed = skinning.linear_blend(evaluate(prim, weights), prim.joints, prim.weights, world_rot, world_pos, skinning.inverse_bind(skel))
    return posed + (shoulder_corrective(prim, skel) if corrective is None else corrective)


# ---------------------------------------------------------------- isolation


def isolation(doc: gltf.Document) -> dict:
    """How far each control moves body vertices outside its own region, in millimetres."""
    body = doc.primitives[0]
    region = body.region
    names = [r.id for r in contract.REGIONS]
    rest = body.positions

    def per_region(delta):
        length = np.linalg.norm(delta, axis=1) * 1000
        return {
            n: round(float(length[region == i].max()), 3)
            for i, n in enumerate(names)
            if (region == i).any()
        }

    def outside(delta, allowed):
        length = np.linalg.norm(delta, axis=1) * 1000
        mask = ~in_regions(region, allowed)
        return round(float(length[mask].max()), 4)

    def stature(pts):
        return {
            "crown_m": round(float(pts[:, 1].max()), 6),
            "sole_m": round(float(pts[:, 1].min()), 6),
        }

    keys = {}
    for name, allowed in (
        (BICEPS_KEY, UPPER_ARMS),
        (WEEDY_ARMS, UPPER_ARMS),
        *((k, LEGS) for k in LEG_KEYS.values()),
        (WEEDY_LEGS, LEGS),
    ):
        d = body.targets[name]
        keys[name] = {
            "allowed": list(allowed),
            "max_outside_mm": outside(d, allowed),
            "max_inside_mm": round(float(np.linalg.norm(d, axis=1).max() * 1000), 3),
            "per_region_max_mm": per_region(d),
            **stature(rest + d),
        }

    base_levels = {s: 1 for s in ("biceps", *LEG_KEYS)}
    base = evaluate(body, controls(base_levels))
    cases = {}
    for label, change, allowed in (
        ("biceps 99 only", {"biceps": 99}, UPPER_ARMS),
        ("legs 99 only", {s: 99 for s in LEG_KEYS}, LEGS),
        ("biceps 40 only", {"biceps": 40}, UPPER_ARMS),
        ("legs 20 only", {s: 20 for s in LEG_KEYS}, LEGS),
    ):
        grown = evaluate(body, controls({**base_levels, **change}))
        d = grown - base
        cases[label] = {
            "allowed": list(allowed),
            "max_outside_mm": outside(d, allowed),
            "max_inside_mm": round(float(np.linalg.norm(d, axis=1).max() * 1000), 3),
            "crown_change_mm": round(
                float((grown[:, 1].max() - base[:, 1].max()) * 1000), 4
            ),
            "sole_change_mm": round(
                float((grown[:, 1].min() - base[:, 1].min()) * 1000), 4
            ),
        }
    posed_cases = {}
    posed_base = posed_body(body, controls(base_levels), doc.skeleton)
    for label, change, allowed in (
        ("biceps 99 only", {"biceps": 99}, UPPER_ARMS),
        ("legs 99 only", {s: 99 for s in LEG_KEYS}, LEGS),
    ):
        grown = posed_body(body, controls({**base_levels, **change}), doc.skeleton)
        d = grown - posed_base
        length = np.linalg.norm(d, axis=1) * 1000
        outside_mask = ~in_regions(region, allowed)
        worst = int(np.argmax(np.where(outside_mask, length, -1)))
        posed_cases[label] = {
            "allowed": list(allowed),
            "max_outside_mm": round(float(length[outside_mask].max()), 4),
            "max_inside_mm": round(float(length.max()), 3),
            "worst_outside_region": names[int(region[worst])],
            "outside_vertices_over_0_5_mm": int((length[outside_mask] > 0.5).sum()),
        }
    return {
        "posed_and_relaxed_versus_all_level_1": posed_cases,
        "units": "millimetres unless named _m",
        "gate_mm": 0.5,
        "keys_alone": keys,
        "evaluated_body_versus_all_level_1": cases,
    }


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--glb",
        type=Path,
        help="also write the built body here (scratch, not committed)",
    )
    parser.add_argument("--report", type=Path, default=REPORT)
    args = parser.parse_args(argv)
    doc = build()
    if args.glb:
        args.glb.parent.mkdir(parents=True, exist_ok=True)
        gltf.write_glb(doc, args.glb)
        doc = gltf.read_glb(args.glb)
        print(f"wrote {args.glb} ({args.glb.stat().st_size} bytes)")
    report = isolation(doc)
    args.report.parent.mkdir(parents=True, exist_ok=True)
    args.report.write_text(
        json.dumps(report, indent=2, sort_keys=True) + "\n", encoding="utf-8"
    )
    for section in ("keys_alone", "evaluated_body_versus_all_level_1", "posed_and_relaxed_versus_all_level_1"):
        print(section)
        for name, row in report[section].items():
            print(
                f"  {name:24s} outside {row['max_outside_mm']:9.4f} mm   inside max {row['max_inside_mm']:8.3f} mm"
            )
    print(f"wrote {args.report}")


if __name__ == "__main__":
    main(sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else None)
