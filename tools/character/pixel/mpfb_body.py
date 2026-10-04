"""The MakeHuman traveller body, morphed per skill and posed in numpy (AD-040).

`mpfb_build.py` (run once in Blender) exports the weedy MakeHuman base, the
bulk delta, the per-region muscle targets, the rig's skin weights and the
posed bone matrices. This module turns ten skill levels into a posed mesh.

Each of the ten lifting skills owns one region of the body. Regions are a
soft partition of unity over the vertices (`membership`), built from the
MPFB rig's skin weights plus front/back splits (biceps/triceps,
quads/hamstrings, chest/back), a deltoid cap on the top of the upper arm, and
MakeHuman's own buttock target for the glutes. The abdomen, which no skill
trains on its own, is shared by chest and back; the head and upper neck are
untrained and never grow. A skill's growth at stage weight w is its region's
share of

- the bulk delta (MakeHuman's strongest muscle macro minus the weedy base),
  for anatomical definition, x BULK_GAIN * w;
- a sculpted mass (LIMB_MASS columns along the bones, BALL_MASS on the
  torso), for the comic size of the top stages, x w ** MASS_POWER;
- MakeHuman's own per-region muscle target, x TARGET_GAIN * w;
- the weedy twin of that target, fading out by WEEDY_FADE,

all multiplied by the region's membership. A vertex outside a region
(membership 0) cannot move with that skill, which is what the isolation gate
measures. The standing pose then opens the arms and squares the shoulders as
the upper body grows, and scales hands with forearms and feet with calves:
pose changes, reported separately by `isolation()`.

    python3 tools/character/pixel/mpfb_body.py --npz SCRATCH/traveller_mpfb.npz --isolation OUT.json
"""

from __future__ import annotations

import argparse
import json
import os
from dataclasses import dataclass
from functools import lru_cache
from pathlib import Path

import numpy as np

import levels as levelmap

SKILLS = (
    "chest",
    "back",
    "shoulders",
    "biceps",
    "triceps",
    "forearms",
    "quads",
    "hamstrings",
    "glutes",
    "calves",
)
STATIC = len(SKILLS)  # membership column for parts no skill trains
DEFAULT_NPZ = Path(
    os.environ.get(
        "TRAVELLER_MPFB_NPZ",
        "/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/"
        "ch-pixel-traveller-proof/v2/traveller_mpfb.npz",
    )
)
# Which exported MakeHuman target each skill's own target growth comes from.
SKILL_TARGET = {
    "chest": "chest",
    "back": "back",
    "shoulders": "shoulders",
    "biceps": "upperarm",
    "triceps": "upperarm",
    "forearms": "forearms",
    "quads": "upperleg",
    "hamstrings": "upperleg",
    "glutes": "glutes",
    "calves": "calves",
}
# Growth curves on the 0..1 stage weight from levels.py.
BULK_GAIN = 1.8  # bulk delta at level 99 (1.0 = MakeHuman's own max macro)
# Mass: a swelling along the surface normal, sculpted per muscle as a pixel
# artist exaggerates it (a belly along a limb, or a ball on the torso), on top
# of MakeHuman's anatomically shaped bulk. Metres at the peak at level 99; it
# arrives late (MASS_POWER) so the top stages are the comic ones. Each skill's
# mass is still masked by its region, so a shape that overlaps a neighbour
# stops at the region edge.
# Limb bellies: (chain start bone head, chain end bone tail, t0, peak, t1, metres).
LIMB_MASS = (
    # skill, chain start, chain end, t0, ta, tb, t1, metres
    (
        "shoulders",
        "upperarm01",
        "upperarm02",
        -0.30,
        0.05,
        0.32,
        0.66,
        0.088,
    ),  # deltoid
    ("biceps", "upperarm01", "upperarm02", 0.15, 0.42, 0.90, 1.10, 0.060),
    ("triceps", "upperarm01", "upperarm02", 0.00, 0.25, 0.78, 1.05, 0.075),
    ("forearms", "lowerarm01", "lowerarm02", -0.15, 0.08, 0.55, 1.10, 0.064),
    ("quads", "upperleg01", "upperleg02", 0.25, 0.52, 0.82, 1.25, 0.060),
    ("hamstrings", "upperleg01", "upperleg02", 0.20, 0.45, 0.78, 1.05, 0.050),
    ("calves", "lowerleg01", "lowerleg02", -0.30, 0.10, 0.42, 0.92, 0.032),
)
# Torso balls, left side (mirrored): (centre x, y, z, radius, metres). -y is forward.
BALL_MASS = {
    "chest": [((0.100, -0.100, 0.550), 0.16, 0.075)],
    "back": [
        ((0.145, 0.020, 0.480), 0.17, 0.105),  # lats
        ((0.070, 0.040, 0.680), 0.09, 0.035),  # traps
        ((0.070, 0.090, 0.570), 0.11, 0.030),  # upper back
        ((0.125, -0.010, 0.320), 0.15, 0.060),  # obliques, flanks
    ],
    "glutes": [((0.070, 0.090, 0.100), 0.10, 0.035)],
}
MASS_POWER = 1.1
MASS_SCALE = 1.3  # one dial for how comic level 99 is
TARGET_GAIN = 0.8  # MakeHuman's per-region muscle target at level 99
WEEDY_FADE = 0.22  # the weedy twin is gone by this weight (about stage 5)
WEEDY_GAIN = 1.0


@dataclass(frozen=True)
class Body:
    base: np.ndarray
    faces: np.ndarray
    bulk: np.ndarray
    mass: dict
    bulk_mask: np.ndarray
    targets: dict
    weights: np.ndarray
    bones: tuple
    bone_head: np.ndarray
    bone_tail: np.ndarray
    poses: dict
    parent: np.ndarray
    groups: dict
    membership: np.ndarray


def smoothstep(lo, hi, x):
    t = np.clip((x - lo) / (hi - lo), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def bone_sum(weights, bones, predicate):
    cols = [i for i, b in enumerate(bones) if predicate(b)]
    return weights[:, cols].sum(1)


def front_of_limb(points, head, tail, forward=(0.0, -1.0, 0.0), soft=0.012):
    """0 behind the limb's axis, 1 in front of it, blended over +-soft metres."""
    axis = tail - head
    axis = axis / np.linalg.norm(axis)
    fwd = np.asarray(forward) - np.dot(forward, axis) * axis
    fwd /= np.linalg.norm(fwd)
    rel = points - head
    radial = rel - (rel @ axis)[:, None] * axis
    return smoothstep(-soft, soft, radial @ fwd)


def smooth_field(field, faces, passes):
    """Umbrella-smooth a per-vertex field over the mesh: keeps volume, drops definition."""
    edges = np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]])
    edges = np.concatenate([edges, edges[:, ::-1]])
    count = np.bincount(edges[:, 0], minlength=len(field)).astype(float)[:, None]
    out = field.copy()
    for _ in range(passes):
        acc = np.zeros_like(out)
        np.add.at(acc, edges[:, 0], out[edges[:, 1]])
        avg = np.where(count > 0, acc / np.maximum(count, 1), out)
        out = 0.5 * out + 0.5 * avg
    return out


def belly_mask(base):
    """MakeHuman's bulk macro raises weight as well as muscle; keep its fat off
    the front of the belly so the trained waist stays a trained waist."""
    x, y, z = base[:, 0], base[:, 1], base[:, 2]
    belly = (1 - smoothstep(0.30, 0.42, z)) * smoothstep(0.08, 0.20, z)
    belly *= smoothstep(-0.02, -0.08, y) * (1 - smoothstep(0.08, 0.14, np.abs(x)))
    return 1.0 - 0.75 * belly


def ease(x):
    x = np.clip(x, 0.0, 1.0)
    return 0.5 - 0.5 * np.cos(np.pi * x)


def mass_fields(base, faces, bones, bone_head, bone_tail):
    """Per skill, the level-99 swelling (metres, as a displacement per vertex).

    Limbs swell as columns: outward from the bone's axis, along a plateau
    profile (rising from t0 to ta, full to tb, falling to t1, in fractions of
    the chain's length), so a trained arm or thigh is thick along its length
    rather than a balloon. Torso masses swell along the surface normal.
    """
    from raster import vertex_normals

    n = vertex_normals(base, faces)
    names = list(bones)
    out = {s: np.zeros_like(base) for s in SKILLS}
    for skill, a, b, t0, ta, tb, t1, metres in LIMB_MASS:
        for side in ("L", "R"):
            h = bone_head[names.index(f"{a}.{side}")]
            e = bone_tail[names.index(f"{b}.{side}")]
            axis = e - h
            t = (base - h) @ axis / (axis @ axis)
            amount = ease((t - t0) / (ta - t0)) * (1.0 - ease((t - tb) / (t1 - tb)))
            rel = base - h
            radial = rel - np.outer(rel @ axis / (axis @ axis), axis)
            radial /= np.maximum(np.linalg.norm(radial, axis=1, keepdims=True), 1e-9)
            direction = 0.7 * radial + 0.3 * n
            direction /= np.maximum(
                np.linalg.norm(direction, axis=1, keepdims=True), 1e-9
            )
            this_side = (base[:, 0] > 0) if side == "L" else (base[:, 0] < 0)
            if skill == "shoulders":
                # The deltoid caps outward; it barely rises (that would bury the neck).
                direction[:, 2] = np.minimum(direction[:, 2], 0.6 * direction[:, 2])
            out[skill] += (metres * amount * this_side)[:, None] * direction
    for skill, balls in BALL_MASS.items():
        for centre, radius, metres in balls:
            for mirror in (1.0, -1.0):
                c = np.array(centre) * [mirror, 1, 1]
                d = np.linalg.norm(base - c, axis=1) / radius
                out[skill] += (metres * np.clip(1 - d * d, 0, 1) ** 2)[:, None] * n
    return {s: MASS_SCALE * v for s, v in out.items()}


def compute_membership(base, weights, bones, bone_head, bone_tail, glute_target):
    """(V, 11) soft partition: one column per skill, then STATIC."""
    names = list(bones)
    head_of = {b: bone_head[i] for i, b in enumerate(names)}
    tail_of = {b: bone_tail[i] for i, b in enumerate(names)}
    V = len(base)
    m = np.zeros((V, len(SKILLS) + 1))
    col = {s: i for i, s in enumerate(SKILLS)}
    x, y, z = base[:, 0], base[:, 1], base[:, 2]

    def side_bones(prefix):
        return lambda b: b.startswith(prefix)

    # Head and face bones, upper neck: untrained.
    face = bone_sum(
        weights,
        names,
        lambda b: (
            not any(
                b.startswith(p)
                for p in (
                    "root",
                    "pelvis",
                    "upperleg",
                    "lowerleg",
                    "foot",
                    "toe",
                    "spine",
                    "breast",
                    "clavicle",
                    "shoulder",
                    "upperarm",
                    "lowerarm",
                    "wrist",
                    "finger",
                    "metacarpal",
                    "neck01",
                )
            )
        ),
    )
    m[:, STATIC] += face
    # Lower neck: trapezius, trained with the back.
    neck = bone_sum(weights, names, side_bones("neck01"))
    m[:, col["back"]] += 0.7 * neck
    m[:, STATIC] += 0.3 * neck

    # Torso: front upper is chest, the abdomen is shared by chest and back
    # (no core skill; both pressing and pulling train it), the back and the
    # flanks (lats) are back.
    torso = bone_sum(
        weights, names, lambda b: b.startswith(("spine", "breast", "clavicle"))
    )
    spine_y = np.interp(z, [0.15, 0.30, 0.50, 0.72], [0.0, 0.02, 0.05, 0.0])
    ang = np.degrees(np.arctan2(np.abs(x), -(y - spine_y)))  # 0 straight ahead
    front = 1.0 - smoothstep(48, 72, ang)
    pec = smoothstep(0.43, 0.49, z)  # below the pecs' lower edge is abdomen
    chest_share = front * (pec + (1 - pec) * 0.5)
    m[:, col["chest"]] += torso * chest_share
    m[:, col["back"]] += torso * (1 - chest_share)

    m[:, col["shoulders"]] += bone_sum(weights, names, side_bones("shoulder01"))

    for side in ("L", "R"):
        upper = bone_sum(
            weights, names, lambda b, s=side: b.startswith("upperarm") and b.endswith(s)
        )
        h, e = head_of[f"upperarm01.{side}"], tail_of[f"upperarm02.{side}"]
        f = front_of_limb(base, h, e)
        # The deltoid caps the top of the upper arm.
        t = (base - h) @ (e - h) / ((e - h) @ (e - h))
        delt = 1.0 - smoothstep(0.18, 0.42, t)
        m[:, col["shoulders"]] += upper * delt
        m[:, col["biceps"]] += upper * (1 - delt) * f
        m[:, col["triceps"]] += upper * (1 - delt) * (1 - f)
    m[:, col["forearms"]] += bone_sum(
        weights,
        names,
        lambda b: b.startswith(("lowerarm", "wrist", "finger", "metacarpal")),
    )

    # Glutes: where MakeHuman's own buttock target acts, on the back of the hips.
    g = np.linalg.norm(glute_target, axis=1)
    glute = smoothstep(0.12, 0.45, g / g.max()) * smoothstep(-0.005, 0.02, y - spine_y)
    hips = bone_sum(weights, names, lambda b: b.startswith(("root", "pelvis")))
    for side in ("L", "R"):
        thigh = bone_sum(
            weights, names, lambda b, s=side: b.startswith("upperleg") and b.endswith(s)
        )
        f = front_of_limb(
            base,
            head_of[f"upperleg02.{side}"],
            tail_of[f"upperleg02.{side}"],
            soft=0.02,
        )
        rest = thigh * (1 - glute)
        m[:, col["glutes"]] += thigh * glute
        m[:, col["quads"]] += rest * f
        m[:, col["hamstrings"]] += rest * (1 - f)
    # The rest of the hips: the lower belly goes with the abdomen; the sides
    # and groin (hip flexors, adductors, gluteus medius) with quads and glutes.
    belly = front * smoothstep(0.10, 0.17, z) * (1 - glute)
    side = (1 - glute) * (1 - belly)
    m[:, col["glutes"]] += hips * (glute + 0.5 * side)
    m[:, col["quads"]] += hips * 0.5 * side
    m[:, col["chest"]] += hips * 0.5 * belly
    m[:, col["back"]] += hips * 0.5 * belly
    m[:, col["calves"]] += bone_sum(
        weights, names, lambda b: b.startswith(("lowerleg", "foot", "toe"))
    )

    total = m.sum(1, keepdims=True)
    m = np.where(total > 1e-9, m / np.maximum(total, 1e-9), 0.0)
    m[total[:, 0] <= 1e-9, STATIC] = 1.0
    m[m < 1e-4] = 0.0  # a vertex is either in a region or not
    return m / m.sum(1, keepdims=True)


@lru_cache(maxsize=2)
def load(npz: Path = DEFAULT_NPZ) -> Body:
    d = np.load(npz)
    targets = {k.split(":", 1)[1]: d[k] for k in d.files if k.startswith("target:")}
    bones = tuple(str(b) for b in d["bones"])
    weights = d["weights"].astype(np.float64)
    weights /= np.maximum(weights.sum(1, keepdims=True), 1e-9)
    membership = compute_membership(
        d["base"], weights, bones, d["bone_head"], d["bone_tail"], targets["glutes"]
    )
    body_faces = d["faces"][d["group:body"][d["faces"]].all(1)]
    return Body(
        base=d["base"],
        faces=d["faces"],
        bulk=d["bulk"],
        bulk_mask=belly_mask(d["base"]),
        mass=mass_fields(d["base"], body_faces, bones, d["bone_head"], d["bone_tail"]),
        targets=targets,
        weights=weights,
        bones=bones,
        bone_head=d["bone_head"],
        bone_tail=d["bone_tail"],
        poses={k.split(":", 1)[1]: d[k] for k in d.files if k.startswith("pose:")},
        parent=d["parent"],
        groups={k.split(":", 1)[1]: d[k] for k in d.files if k.startswith("group:")},
        membership=membership,
    )


ABS = STATIC + 1  # display region for the abdomen, which chest and back share


def display_regions(body: Body) -> np.ndarray:
    """One region id per vertex for drawing the grooves between muscles."""
    m = body.membership
    region = m.argmax(1)
    chest, back = m[:, SKILLS.index("chest")], m[:, SKILLS.index("back")]
    region[(np.abs(chest - back) < 0.25) & (chest > 0.25) & (back > 0.25)] = ABS
    return region


def region_weights(levels: dict) -> np.ndarray:
    """Stage weight per display region (STATIC 0, ABS the mean of chest and back)."""
    w = skill_weights(levels)
    out = [w[s] for s in SKILLS] + [0.0, 0.5 * (w["chest"] + w["back"])]
    return np.array(out)


def skill_weights(levels: dict) -> dict:
    unknown = set(levels) - set(SKILLS)
    if unknown:
        raise ValueError(f"unknown skills {sorted(unknown)}")
    return {s: levelmap.weight(int(levels.get(s, 1))) for s in SKILLS}


def skill_delta(body: Body, skill: str, w: float) -> np.ndarray:
    """One skill's displacement field at stage weight w, before its region mask."""
    t = body.targets[SKILL_TARGET[skill]]
    weedy = body.targets[SKILL_TARGET[skill] + "_decr"]
    fade = max(0.0, 1.0 - w / WEEDY_FADE)
    return (
        BULK_GAIN * w * body.bulk * body.bulk_mask[:, None]
        + w**MASS_POWER * body.mass[skill]
        + TARGET_GAIN * w * t
        + WEEDY_GAIN * fade * weedy
    )


def morph(body: Body, levels: dict) -> np.ndarray:
    weights = skill_weights(levels)
    out = body.base.copy()
    for i, s in enumerate(SKILLS):
        out += body.membership[:, i : i + 1] * skill_delta(body, s, weights[s])
    return out


def descendants(body: Body, bone: str) -> list:
    root = body.bones.index(bone)
    out = [root]
    for i in range(len(body.bones)):
        j = i
        while j >= 0 and j != root:
            j = body.parent[j]
        if j == root and i != root:
            out.append(i)
    return out


def rotate_chain(body: Body, mats: np.ndarray, bone: str, axis, degrees: float):
    """Rotate a bone and everything below it about the bone's posed head, in world axes."""
    i = body.bones.index(bone)
    pivot = (mats[i] @ np.r_[body.bone_head[i], 1.0])[:3]
    a = np.asarray(axis, float) / np.linalg.norm(axis)
    t = np.radians(degrees)
    K = np.array([[0, -a[2], a[1]], [a[2], 0, -a[0]], [-a[1], a[0], 0]])
    R = np.eye(3) + np.sin(t) * K + (1 - np.cos(t)) * K @ K
    M = np.eye(4)
    M[:3, :3] = R
    M[:3, 3] = pivot - R @ pivot
    out = mats.copy()
    for j in descendants(body, bone):
        out[j] = M @ mats[j]
    return out


# Standing: a heavily trained man cannot let his arms hang flat; they open as
# his lats, shoulders and arms grow (degrees at level 99 everywhere).
ARM_CLEARANCE_99 = 14.0
SHOULDER_DROOP_1 = 13.0


def scale_chain(body: Body, mats: np.ndarray, bone: str, factor: float):
    """Scale a bone and everything below it about the bone's posed head."""
    i = body.bones.index(bone)
    pivot = (mats[i] @ np.r_[body.bone_head[i], 1.0])[:3]
    M = np.eye(4)
    M[:3, :3] *= factor
    M[:3, 3] = pivot * (1 - factor)
    out = mats.copy()
    for j in descendants(body, bone):
        out[j] = M @ mats[j]
    return out


# Hands grow with the forearms (grip) and feet with the calves, a little.
HAND_GROWTH_99 = 0.35
FOOT_GROWTH_99 = 0.12


def pose_matrices(body: Body, name: str, levels: dict) -> np.ndarray:
    mats = body.poses[name]
    w = skill_weights(levels)
    for side in ("L", "R"):
        mats = scale_chain(
            body, mats, f"wrist.{side}", 1.0 + HAND_GROWTH_99 * w["forearms"]
        )
        mats = scale_chain(
            body, mats, f"foot.{side}", 1.0 + FOOT_GROWTH_99 * w["calves"]
        )
    if name == "standing":
        size = (w["back"] + w["shoulders"] + 0.5 * (w["biceps"] + w["triceps"])) / 3.0
        angle = ARM_CLEARANCE_99 * size
        # A weak man's shoulders slump; a trained man's sit square.
        droop = SHOULDER_DROOP_1 * (1.0 - size)
        mats = rotate_chain(body, mats, "clavicle.L", (0, 1, 0), droop)
        mats = rotate_chain(body, mats, "clavicle.R", (0, 1, 0), -droop)
        mats = rotate_chain(body, mats, "upperarm01.L", (0, 1, 0), -angle - droop)
        mats = rotate_chain(body, mats, "upperarm01.R", (0, 1, 0), angle + droop)
    return mats


def pose(
    body: Body, rest: np.ndarray, name: str, levels: dict | None = None
) -> np.ndarray:
    mats = pose_matrices(body, name, levels or {})
    h = np.c_[rest, np.ones(len(rest))]
    return np.einsum("vb,bij,vj->vi", body.weights, mats, h)[:, :3]


def isolation(body: Body) -> dict:
    """Movement when one skill alone goes from level 1 to 99.

    outside_mm: largest movement of any vertex outside the skill's region
    (membership 0), in rest space; the gate is 0.5 mm. fringe_mm: largest
    movement where the skill owns under half the vertex (the blend band where
    it meets a neighbour), with the count of such vertices that moved over
    0.5 mm. posed_outside_mm: the same outside measure after posing, which also
    includes the standing pose's level-driven adjustments (arms opening and
    shoulders squaring as the upper body grows, hands and feet scaling with
    forearms and calves).
    """
    rows = {}
    base = morph(body, {})
    posed_base = pose(body, base, "standing", {})
    body_v = body.groups["body"]
    for i, s in enumerate(SKILLS):
        lv = {s: 99}
        grown = morph(body, lv)
        moved = np.linalg.norm(grown - base, axis=1)
        m = body.membership[:, i]
        inside = m > 0
        fringe = inside & (m < 0.5) & body_v
        posed_moved = np.linalg.norm(
            pose(body, grown, "standing", lv) - posed_base, axis=1
        )
        rows[s] = {
            "outside_mm": round(
                float(moved[~inside & body_v].max(initial=0.0)) * 1000, 3
            ),
            "inside_max_mm": round(float(moved[inside].max(initial=0.0)) * 1000, 1),
            "region_vertices": int((inside & body_v).sum()),
            "fringe_mm": round(float(moved[fringe].max(initial=0.0)) * 1000, 1),
            "fringe_vertices_over_gate": int((moved[fringe] > 0.0005).sum()),
            "posed_outside_mm": round(
                float(posed_moved[~inside & body_v].max(initial=0.0)) * 1000, 1
            ),
        }
    return rows


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--npz", type=Path, default=DEFAULT_NPZ)
    p.add_argument("--isolation", type=Path)
    a = p.parse_args(argv)
    body = load(a.npz)
    rows = isolation(body)
    for s, r in rows.items():
        print(
            f"{s:11s} outside {r['outside_mm']:6.3f} mm  inside max {r['inside_max_mm']:6.1f} mm"
            f"  fringe {r['fringe_mm']:5.1f} mm ({r['fringe_vertices_over_gate']} v)"
            f"  posed outside {r['posed_outside_mm']:6.1f} mm  {r['region_vertices']} vertices"
        )
    if a.isolation:
        a.isolation.write_text(json.dumps(rows, indent=1) + "\n")


if __name__ == "__main__":
    main()
