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
share of MakeHuman's own anatomy, scaled past 1 for the comic top:

- the muscular macro build minus the weedy base, x BULK_GAIN * w;
- MakeHuman's per-region muscle target, x TARGET_GAIN * w;
- MakeHuman's girth target for the region, x SIZE_GAIN * w ** SIZE_POWER;
- the weedy twin of the muscle target, fading out by WEEDY_FADE.

Leg growth is smoothed along the limb (SMOOTHED_SKILLS) and leg and forearm
growth weighted along the bone (SIZE_PROFILE), so the scaled shapes stay
columns of muscle rather than balloons. Nothing is hand-sculpted.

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
# Growth curves on the 0..1 stage weight from levels.py. Everything is
# MakeHuman's own anatomy; nothing is hand-built.
# The bulk delta: MakeHuman's muscular build (muscle macro at maximum, weight
# macro three quarters up) minus the weedy base, pushed past 1 for the comic
# top; more for the upper body, as in the approved ladder.
BULK_GAIN = {
    "chest": 2.8, "back": 3.4, "shoulders": 3.0, "biceps": 1.5, "triceps": 4.4,
    "forearms": 3.2, "quads": 3.5, "hamstrings": 3.5, "glutes": 1.0, "calves": 3.0,
}
# The glutes take the lean build (muscle macro only): the heavier build's
# weight puts saddlebags on the hips. (The smoothed leg skills use it too.)
LEAN_BULK = ("glutes",)
# MakeHuman's per-region muscle target for the skill.
TARGET_GAIN = {
    "chest": 1.5, "back": 1.5, "shoulders": 1.5, "biceps": 0.5, "triceps": 2.0,
    "forearms": 1.5, "quads": 1.2, "hamstrings": 1.2, "glutes": 1.2, "calves": 1.2,
}
# MakeHuman's girth target for the region (upper-arm, thigh, calf, bust and
# neck measures, V-shape, buttock depth), arriving late so the top stages are
# the comic ones: SIZE_GAIN[skill] * w ** SIZE_POWER.
SIZE_GAIN = {
    "chest": 2.8, "back": 3.6, "shoulders": 5.5, "biceps": 0.5, "triceps": 4.4,
    "forearms": 3.5, "quads": 3.5, "hamstrings": 3.5, "glutes": 0.8, "calves": 3.0,
}
SIZE_POWER = 1.3
# Where along the limb a leg skill's growth goes, as fractions of the bone chain
# (start, full from, full to, gone by): MakeHuman's thigh measure swells the
# top of the thigh, but a trained quad is fullest above the knee, and a calf
# belly sits high on the shin with a slim ankle and knee below and above it.
SIZE_PROFILE = {
    "quads": ("upperleg01", "upperleg02", 0.15, 0.55, 0.90, 1.08),
    "hamstrings": ("upperleg01", "upperleg02", 0.15, 0.50, 0.85, 1.02),
    "calves": ("lowerleg01", "lowerleg02", -0.25, 0.12, 0.45, 0.85),
    # A biceps peaks in the lower half of the upper arm; a triceps is long.
    "biceps": ("upperarm01", "upperarm02", 0.05, 0.50, 0.88, 1.08),
    "triceps": ("upperarm01", "upperarm02", 0.00, 0.35, 0.85, 1.05),
    # The forearm is fullest just below the elbow and tapers to the wrist.
    "forearms": ("lowerarm01", "lowerarm02", -0.30, 0.05, 0.40, 1.00),
}
WEEDY_FADE = 0.22  # the weedy twin is gone by this weight (about stage 5)
WEEDY_GAIN = 1.0


@dataclass(frozen=True)
class Body:
    base: np.ndarray
    faces: np.ndarray
    bulk: np.ndarray
    bulk_mask: np.ndarray
    bulk_lean: np.ndarray
    size_profile: dict
    smoothed: dict
    arm_forward: np.ndarray
    targets: dict
    weights: np.ndarray
    bones: tuple
    bone_head: np.ndarray
    bone_tail: np.ndarray
    poses: dict
    parent: np.ndarray
    groups: dict
    membership: np.ndarray
    fit_basis: dict


def smoothstep(lo, hi, x):
    t = np.clip((x - lo) / (hi - lo), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def bone_sum(weights, bones, predicate):
    cols = [i for i, b in enumerate(bones) if predicate(b)]
    return weights[:, cols].sum(1)


ARM_SIDEWAYS = {"biceps": 0.65, "triceps": 0.7}


def arm_forward(base, bones, bone_head, bone_tail):
    """Per vertex, the forward direction across its upper arm (rest pose)."""
    names = list(bones)
    out = np.zeros_like(base)
    for side in ("L", "R"):
        h = bone_head[names.index(f"upperarm01.{side}")]
        e = bone_tail[names.index(f"upperarm02.{side}")]
        a = (e - h) / np.linalg.norm(e - h)
        fwd = np.array([0.0, -1.0, 0.0])
        fwd = fwd - (fwd @ a) * a
        out[(base[:, 0] > 0) if side == "L" else (base[:, 0] < 0)] = fwd / np.linalg.norm(fwd)
    return out


def limb_angle(points, head, tail, side):
    """Degrees round a limb: 0 straight ahead, +90 the outer side, 180 behind."""
    a = (tail - head) / np.linalg.norm(tail - head)
    fwd = np.array([0.0, -1.0, 0.0])
    fwd = fwd - (fwd @ a) * a
    fwd /= np.linalg.norm(fwd)
    out = np.array([1.0 if side == "L" else -1.0, 0.0, 0.0])
    out = out - (out @ a) * a - (out @ fwd) * fwd
    out /= np.linalg.norm(out)
    rel = points - head
    return np.degrees(np.arctan2(rel @ out, rel @ fwd))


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


# Leg growth is spread along the limb: MakeHuman's thigh and calf muscle
# shapes are short bellies that, scaled to the comic sizes, become balloons
# with a pinched knee. Smoothing each field's push along the surface normal
# (over SMOOTH_PASSES rings) keeps MakeHuman's distribution but lets it run
# down the limb into a continuous column of muscle.
SMOOTH_PASSES = {
    "quads": 30, "hamstrings": 30, "calves": 30,
    # The arm: enough to join the bulges into one upper arm and a tapering forearm.
    "biceps": 20, "triceps": 12, "forearms": 12, "shoulders": 10,
}
SMOOTHED_SKILLS = tuple(SMOOTH_PASSES)


def smoothed_fields(d, targets):
    from raster import vertex_normals

    body_faces = d["faces"][d["group:body"][d["faces"]].all(1)]
    n = vertex_normals(d["base"], body_faces)
    out = {}
    for skill in SMOOTHED_SKILLS:
        key = SKILL_TARGET[skill]
        fields = {"bulk": d["bulk"], "target": targets[key], "size": targets[key + "_size"]}
        out[skill] = {
            name: smooth_field((f * n).sum(1)[:, None], body_faces, SMOOTH_PASSES[skill]) * n
            for name, f in fields.items()
        }
    return out


def size_profiles(base, bones, bone_head, bone_tail):
    names = list(bones)
    out = {}
    for skill, (a, b, t0, ta, tb, t1) in SIZE_PROFILE.items():
        prof = np.zeros(len(base))
        for side in ("L", "R"):
            h = bone_head[names.index(f"{a}.{side}")]
            e = bone_tail[names.index(f"{b}.{side}")]
            axis = e - h
            t = (base - h) @ axis / (axis @ axis)
            amount = smoothstep(t0, ta, t) * (1.0 - smoothstep(tb, t1, t))
            prof += amount * ((base[:, 0] > 0) if side == "L" else (base[:, 0] < 0))
        out[skill] = prof
    return out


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
    m[:, col["back"]] += 0.25 * neck
    m[:, STATIC] += 0.75 * neck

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

    # The shoulder bones' area, handed to the back (traps) toward the neck over
    # a wide soft edge, so a grown deltoid rounds into the trapezius instead of
    # stepping up to a shelf.
    shoulder = bone_sum(weights, names, side_bones("shoulder01"))
    outer = smoothstep(0.10, 0.22, np.abs(x))
    m[:, col["shoulders"]] += shoulder * outer
    m[:, col["back"]] += shoulder * (1 - outer) * 0.45
    m[:, STATIC] += shoulder * (1 - outer) * 0.55

    for side in ("L", "R"):
        upper = bone_sum(
            weights, names, lambda b, s=side: b.startswith("upperarm") and b.endswith(s)
        )
        h, e = head_of[f"upperarm01.{side}"], tail_of[f"upperarm02.{side}"]
        # The biceps is the front of the arm only (about 110 degrees round it);
        # the outer side is the triceps' lateral head, as anatomy has it.
        f = 1.0 - smoothstep(48.0, 68.0, np.abs(limb_angle(base, h, e, side)))
        # The deltoid caps the top of the upper arm.
        t = (base - h) @ (e - h) / ((e - h) @ (e - h))
        # (down to its insertion half way down the arm, so a grown deltoid
        # blends into the arm rather than ending in a ring)
        delt = 1.0 - smoothstep(0.15, 0.95, t)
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
    m[:, col["glutes"]] += hips * (glute + side)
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


# ---------------------------------------------------------------- level-99 fit
# Each skill's level-99 shape beyond MakeHuman's: a smooth displacement field,
# a few control points along its limb (or up its torso region) blended with
# overlapping cos^2 bumps, pushing outward from the bone (or along the surface
# normal on the torso). The magnitudes (metres at level 99) are solved by
# mpfb_fit99.py so that, with every skill at 99, the front silhouette matches
# the approved level-99 outline band by band; they live in fit99.json. Masked
# by the skill's region like everything else, so isolation is unchanged.
# skill: ("limb", chain start, chain end, knots in t) or ("torso", knots in z)
FIT_KNOTS = {
    "shoulders": ("limb", "upperarm01", "upperarm02", (-0.25, 0.05, 0.35)),
    "biceps": ("limb", "upperarm01", "upperarm02", (0.25, 0.50, 0.75, 1.00)),
    "triceps": ("limb", "upperarm01", "upperarm02", (0.20, 0.45, 0.70, 0.95)),
    "forearms": ("limb", "lowerarm01", "lowerarm02", (0.0, 0.22, 0.44)),
    "quads": ("limb", "upperleg01", "upperleg02", (0.10, 0.33, 0.56, 0.79)),
    "hamstrings": ("limb", "upperleg01", "upperleg02", (0.15, 0.45, 0.75)),
    "calves": ("limb", "lowerleg01", "lowerleg02", (0.05, 0.25, 0.45, 0.65)),
    "back": ("torso", (0.30, 0.42, 0.54, 0.66)),
    "chest": ("torso", (0.45, 0.58)),
    "glutes": ("torso", (0.05, 0.17)),
}
FIT_POWER = 2.5
# Designed, not solved: the biceps barely shows in the front outline, so the
# fit cannot place it. Its shape is drawn to read on its own: fullest low on
# the arm and to the front (the peak), running down into the elbow (the
# brachialis), with the whole upper arm thickened so it is an arm, not a ball.
FIT_DESIGNED = {
    "biceps": [0.040, 0.070, 0.095, 0.060],
    # The legs keep their round-31 shape (approved in review): every leg fit
    # tried (hamstrings, quads, calves, with and without inner growth) made
    # saddlebags or balloon thighs, so the legs take no fit field.
    "hamstrings": [0.0, 0.0, 0.0],
    "quads": [0.0, 0.0, 0.0, 0.0],
    "calves": [0.0, 0.0, 0.0, 0.0],
}
# How much the inner side of a limb grows (outer side 1): arms stay clear of
# the torso; legs grow all round, so the thighs meet as columns, as drawn.
FIT_INNER = {"quads": 0.35, "hamstrings": 0.35, "calves": 0.35}  # the fit arrives late: most of it in the last few stages
FIT_FILE = Path(__file__).resolve().parent / "fit99.json"
FIT = json.loads(FIT_FILE.read_text()) if FIT_FILE.exists() else {}


def _bumps(t, knots):
    knots = np.asarray(knots, float)
    h = np.diff(knots).mean() if len(knots) > 1 else 0.3
    u = np.clip((t[None, :] - knots[:, None]) / h, -1, 1)
    return np.cos(0.5 * np.pi * u) ** 2


def fit_basis(base, faces, bones, bone_head, bone_tail):
    """Per skill, (K, V, 3): the unit displacement of each control point."""
    from raster import vertex_normals

    n = vertex_normals(base, faces)
    names = list(bones)
    out = {}
    for skill, spec in FIT_KNOTS.items():
        if spec[0] == "limb":
            _, a, b, knots = spec
            basis = np.zeros((len(knots), len(base), 3))
            for side in ("L", "R"):
                h = bone_head[names.index(f"{a}.{side}")]
                e = bone_tail[names.index(f"{b}.{side}")]
                axis = e - h
                t = (base - h) @ axis / (axis @ axis)
                rel = base - h
                radial = rel - np.outer(rel @ axis / (axis @ axis), axis)
                radial /= np.maximum(np.linalg.norm(radial, axis=1, keepdims=True), 1e-9)
                direction = 0.75 * radial + 0.25 * n
                direction /= np.maximum(np.linalg.norm(direction, axis=1, keepdims=True), 1e-9)
                this = ((base[:, 0] > 0) if side == "L" else (base[:, 0] < 0)).astype(float)
                # Mostly outward: the outer side grows fully, front and back
                # about half, the inner side hardly (legs keep their gap, arms
                # stay clear of the torso).
                ang = np.radians(limb_angle(base, h, e, side))
                inner = FIT_INNER.get(skill, 0.1)
                this = this * (inner + (1 - inner) * (0.5 + 0.5 * np.sin(ang)))
                bump = _bumps(t, knots) * this[None, :]
                basis += bump[:, :, None] * direction[None]
        else:
            _, knots = spec
            direction = n * [1.0, 1.0, 0.3]
            direction /= np.maximum(np.linalg.norm(direction, axis=1, keepdims=True), 1e-9)
            basis = _bumps(base[:, 2], knots)[:, :, None] * direction[None]
        out[skill] = basis
    return out


def fit_field(body: "Body", skill: str) -> np.ndarray:
    m = FIT_DESIGNED[skill] if skill in FIT_DESIGNED else FIT.get(skill)
    if not m:
        return 0.0
    return np.tensordot(np.asarray(m, float), body.fit_basis[skill], axes=1)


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
    return Body(
        base=d["base"],
        faces=d["faces"],
        bulk=0.5 * (d["bulk"] + d["bulk_heavy"]),
        bulk_lean=d["bulk"],
        size_profile=size_profiles(d["base"], bones, d["bone_head"], d["bone_tail"]),
        smoothed=smoothed_fields(d, targets),
        arm_forward=arm_forward(d["base"], bones, d["bone_head"], d["bone_tail"]),
        bulk_mask=belly_mask(d["base"]),
        targets=targets,
        weights=weights,
        bones=bones,
        bone_head=d["bone_head"],
        bone_tail=d["bone_tail"],
        poses={k.split(":", 1)[1]: d[k] for k in d.files if k.startswith("pose:")},
        parent=d["parent"],
        groups={k.split(":", 1)[1]: d[k] for k in d.files if k.startswith("group:")},
        membership=membership,
        fit_basis=fit_basis(d["base"], d["faces"][d["group:body"][d["faces"]].all(1)], bones, d["bone_head"], d["bone_tail"]),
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


# Above level 60 MakeHuman's shapes, scaled past their range, turn into puffy
# masses, shelves and flaps; the procedural muscle heads (anatomy.py) carry
# the growth from there and MakeHuman's growth slows to MH_SLOPE of its rate.
# Level 60's stage weight is 11/19, so levels 1-60 are exactly as before.
MH_KNEE = 11 / 19
MH_SLOPE = 0.0


# Per skill, how much of MakeHuman's growth (bulk, muscle target, girth, the
# old fit field) it keeps; the rest of its shape comes from anatomy.py.
MH_SCALE = {s: (0.0, 0.0, 0.0, 0.0) for s in ("shoulders", "back", "triceps", "forearms", "calves")}


def mh_weight(w: float) -> float:
    return w if w <= MH_KNEE else MH_KNEE + MH_SLOPE * (w - MH_KNEE)


def skill_delta(body: Body, skill: str, w: float) -> np.ndarray:
    """One skill's displacement field at stage weight w, before its region mask."""
    key = SKILL_TARGET[skill]
    fade = max(0.0, 1.0 - w / WEEDY_FADE)
    # The girth targets and the old level-99 fit fields are what turn a lone
    # top-stage muscle into a balloon or a fin; they stop at level 60.
    w_size = min(w, MH_KNEE)
    w = mh_weight(w)
    bulk = body.bulk_lean if skill in LEAN_BULK else body.bulk
    fields = body.smoothed.get(skill) or {
        "bulk": bulk, "target": body.targets[key], "size": body.targets[key + "_size"]
    }
    sb, st, ss, sf = MH_SCALE.get(skill, (1.0, 1.0, 1.0, 1.0))
    grow = (
        sb * BULK_GAIN[skill] * w * fields["bulk"] * body.bulk_mask[:, None]
        + st * TARGET_GAIN[skill] * w * fields["target"]
        + ss * SIZE_GAIN[skill] * w_size**SIZE_POWER * fields["size"]
    )
    if skill in body.size_profile:
        grow = grow * body.size_profile[skill][:, None]
    if skill in ARM_SIDEWAYS:
        # Biceps grow forward off the arm and triceps backward, less to the sides.
        fwd = body.arm_forward
        along = (grow * fwd).sum(1, keepdims=True) * fwd
        grow = along + ARM_SIDEWAYS[skill] * (grow - along)
    if skill == "shoulders":
        # The deltoid caps outward; rising it would bury the neck in the traps.
        grow = grow * [1.0, 1.0, 0.2]
    grow = grow + sf * w_size**FIT_POWER * fit_field(body, skill)
    return grow + WEEDY_GAIN * fade * body.targets[key + "_decr"]


def morph(body: Body, levels: dict, heads: bool = True) -> np.ndarray:
    weights = skill_weights(levels)
    out = body.base.copy()
    for i, s in enumerate(SKILLS):
        out += body.membership[:, i : i + 1] * skill_delta(body, s, weights[s])
    if heads:
        # The procedural muscle heads, along the rest surface normal; the
        # renderer adds their finer detail on the subdivided body.
        import anatomy
        from raster import vertex_normals

        h = anatomy.base_heights(levels)
        if h.any():
            out += h[:, None] * vertex_normals(out, body_faces(body))
    return out


def body_faces(body: Body) -> np.ndarray:
    return body.faces[body.groups["body"][body.faces].all(1)]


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
ARM_CLEARANCE_99 = 24.0
SHOULDER_DROOP_1 = 13.0
LEG_STANCE_99 = 3.0
# Extra degrees at level 99 that arrive only above level 60 (levels 1-60 unchanged).
ARM_CLEARANCE_TOP = 1.0
FOREARM_BACK_TOP = 16.0
# The top stages' shoulders: the whole arm moves out (metres at level 99), so
# it hangs nearly straight down beside the lats instead of splaying.
SHOULDER_SPREAD_TOP = 0.06
LEG_STANCE_TOP = 2.0


def above_knee(w: float) -> float:
    return max(0.0, w - MH_KNEE) / (1.0 - MH_KNEE)


def translate_chain(body: Body, mats: np.ndarray, bone: str, offset):
    """Move a bone and everything below it, in world axes."""
    M = np.eye(4)
    M[:3, 3] = offset
    out = mats.copy()
    for j in descendants(body, bone):
        out[j] = M @ mats[j]
    return out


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
        # Above level 60 the arms carry whole muscle heads (anatomy.py): the
        # upper arm opens further so it hangs clear of the lats, and the
        # forearm comes back toward the vertical, the hand by the thigh.
        top = above_knee(size)
        angle = ARM_CLEARANCE_99 * size + ARM_CLEARANCE_TOP * top
        # A weak man's shoulders slump; a trained man's sit square.
        droop = SHOULDER_DROOP_1 * (1.0 - size)
        mats = rotate_chain(body, mats, "clavicle.L", (0, 1, 0), droop)
        mats = rotate_chain(body, mats, "clavicle.R", (0, 1, 0), -droop)
        mats = rotate_chain(body, mats, "upperarm01.L", (0, 1, 0), -angle - droop)
        mats = rotate_chain(body, mats, "upperarm01.R", (0, 1, 0), angle + droop)
        spread = SHOULDER_SPREAD_TOP * top
        if spread:
            mats = translate_chain(body, mats, "upperarm01.L", (spread, 0.0, 0.0))
            mats = translate_chain(body, mats, "upperarm01.R", (-spread, 0.0, 0.0))
        # Elbows out, forearms back toward the vertical, as a big man stands.
        back = 0.7 * ARM_CLEARANCE_99 * size + FOREARM_BACK_TOP * top
        mats = rotate_chain(body, mats, "lowerarm01.L", (0, 1, 0), back)
        mats = rotate_chain(body, mats, "lowerarm01.R", (0, 1, 0), -back)
        # Big thighs stand wider; the shins stay upright.
        legs = (w["quads"] + w["hamstrings"] + w["glutes"]) / 3.0
        stance = LEG_STANCE_99 * legs + LEG_STANCE_TOP * above_knee(legs)
        mats = rotate_chain(body, mats, "upperleg01.L", (0, 1, 0), -stance)
        mats = rotate_chain(body, mats, "upperleg01.R", (0, 1, 0), stance)
        mats = rotate_chain(body, mats, "lowerleg01.L", (0, 1, 0), stance)
        mats = rotate_chain(body, mats, "lowerleg01.R", (0, 1, 0), -stance)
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
    import anatomy

    _, fine_member, _ = anatomy.fine_setup()
    fine_h = {s: np.maximum(anatomy.fine_heights({s: 99}), anatomy.fine_heights({s: 60})) for s in SKILLS}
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
            # The muscle heads' detail on the subdivided body, outside the
            # skill's (subdivided) region.
            "heads_fine_outside_mm": round(
                float(np.abs(fine_h[s][fine_member[:, i] <= 0]).max(initial=0.0)) * 1000, 3
            ),
            "heads_max_mm": round(float(fine_h[s].max(initial=0.0)) * 1000, 1),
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
            f"  posed outside {r['posed_outside_mm']:6.1f} mm  heads outside {r['heads_fine_outside_mm']:.3f} mm"
            f" (max {r['heads_max_mm']:5.1f})  {r['region_vertices']} vertices"
        )
    if a.isolation:
        a.isolation.write_text(json.dumps(rows, indent=1) + "\n")


if __name__ == "__main__":
    main()
