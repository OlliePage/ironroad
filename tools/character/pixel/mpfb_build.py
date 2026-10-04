"""Export the MakeHuman (MPFB 2) traveller body for the pixel renderer (AD-040).

Runs inside Blender with the MPFB extension, in the isolated profile on the SSD:

    BLENDER_USER_RESOURCES=/Volumes/2TB_SSD_Storage/MacOffload/Development/Cache/blender-ironroad-mpfb \
      /Applications/Blender.app/Contents/MacOS/Blender -b \
      --python tools/character/pixel/mpfb_build.py -- --out SCRATCH/traveller_mpfb.npz

It writes one .npz holding everything `mpfb_body.py` needs to morph and pose
the traveller in numpy, so iterating on levels and the pixel finish never
reopens Blender:

- the weedy level-1 base mesh (MakeHuman macros: male, muscle 0, weight 0),
  its quads split into triangles, and the vertex groups the renderer paints by;
- the bulk delta: the same man with the muscle and weight macros raised,
  minus the base, which `mpfb_body.py` shares out across the ten skills;
- every per-region MakeHuman muscle target (and the weedy "-decr" twins) as a
  delta from the base;
- the default MPFB rig's skin weights and, for each pose in POSES, the
  armature-space deform matrix of every bone, with the head bone scaled up
  (a pixel-art convention so the face reads at widget size);
- a check: Blender's own armature-modifier result for the base body in the
  standing pose, which `mpfb_body.py`'s numpy skinning must reproduce.

Poses are authored as rotations about world axes applied root to leaf
(easier to reason about than bone-local Euler angles); the script converts
them to MPFB's pose JSON (bone-local XYZ Euler) and writes those beside the
npz, so the same poses load in MPFB's own pose library.

Deterministic: no randomness, CPU evaluation only.
"""

from __future__ import annotations

import importlib
import json
import math
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix

svc = importlib.import_module("bl_ext.user_default.mpfb.services")
HumanService, TargetService, LocationService = (
    svc.HumanService,
    svc.TargetService,
    svc.LocationService,
)

# The traveller: an adult man, mid-thirties, Mediterranean features.
IDENTITY = {
    "gender": 1.0,
    "age": 0.60,
    "proportions": 0.75,
    "height": 0.55,
    "cupsize": 0.5,
    "firmness": 0.5,
    "race": {"caucasian": 0.70, "african": 0.15, "asian": 0.15},
}
# The traveller's face and skull, from the character sheet: a broad, round,
# square-jawed head (the beard is painted by the renderer).
IDENTITY_TARGETS = {
    "head/head-round": 0.40,
    "head/head-square": 0.35,
    "head/head-scale-horiz-incr": 0.25,
    "chin/chin-width-incr": 0.5,
    "chin/chin-prominent-incr": 0.3,
    "ears/l-ear-scale-incr": 0.6,
    "ears/l-ear-flap-incr": 0.6,
    "ears/r-ear-scale-incr": 0.6,
    "ears/r-ear-flap-incr": 0.6,
    "forehead/forehead-scale-vert-decr": 0.7,
    "eyebrows/eyebrows-angle-down": 0.5,
    # A narrow frame: sloping shoulders, slim hips, a flat belly.
    "torso/measure-shoulder-dist-decr": 1.0,
    "torso/torso-scale-horiz-decr": 0.3,
    "hip/hip-scale-horiz-decr": 0.9,
    "stomach/stomach-pregnant-decr": 0.15,
    # The approved art's sturdier proportions: a little shorter in the leg.
    "legs/upperlegs-height-decr": 0.4,
    "legs/lowerlegs-height-decr": 0.4,
}
WEEDY = {"muscle": 0.0, "weight": 0.12}
# The bulk delta's end: the strongest MakeHuman macro build, a little heavier
# than average so the mass reads as mass and not only definition.
BULK = {"muscle": 1.0, "weight": 0.5}
BULK_HEAVY = {"muscle": 1.0, "weight": 1.0}

TARGETS = {
    "chest": ["torso/torso-muscle-pectoral-incr"],
    "back": ["torso/torso-muscle-dorsi-incr"],
    "shoulders": [
        "arms/l-upperarm-shoulder-muscle-incr",
        "arms/r-upperarm-shoulder-muscle-incr",
    ],
    "upperarm": ["arms/l-upperarm-muscle-incr", "arms/r-upperarm-muscle-incr"],
    "forearms": ["arms/l-lowerarm-muscle-incr", "arms/r-lowerarm-muscle-incr"],
    "upperleg": ["legs/l-upperleg-muscle-incr", "legs/r-upperleg-muscle-incr"],
    "glutes": ["buttocks/buttocks-volume-incr"],
    "calves": ["legs/l-lowerleg-muscle-incr", "legs/r-lowerleg-muscle-incr"],
    # Weedy twins, faded out over the first stages.
    "chest_decr": ["torso/torso-muscle-pectoral-decr"],
    "back_decr": ["torso/torso-muscle-dorsi-decr"],
    "shoulders_decr": [
        "arms/l-upperarm-shoulder-muscle-decr",
        "arms/r-upperarm-shoulder-muscle-decr",
    ],
    "upperarm_decr": ["arms/l-upperarm-muscle-decr", "arms/r-upperarm-muscle-decr"],
    "forearms_decr": ["arms/l-lowerarm-muscle-decr", "arms/r-lowerarm-muscle-decr"],
    "upperleg_decr": ["legs/l-upperleg-muscle-decr", "legs/r-upperleg-muscle-decr"],
    "glutes_decr": ["buttocks/buttocks-volume-decr"],
    "calves_decr": ["legs/l-lowerleg-muscle-decr", "legs/r-lowerleg-muscle-decr"],
    # MakeHuman's girth targets: anatomical size for the comic top stages.
    "chest_size": ["torso/measure-bust-circ-incr"],
    "back_size": ["torso/torso-vshape-incr", "torso/torso-scale-horiz-incr"],
    "shoulders_size": ["arms/l-upperarm-fat-incr", "arms/r-upperarm-fat-incr"],
    "upperarm_size": ["arms/measure-upperarm-circ-incr"],
    "forearms_size": ["arms/l-lowerarm-fat-incr", "arms/r-lowerarm-fat-incr"],
    "upperleg_size": ["legs/measure-thigh-circ-incr"],
    "glutes_size": ["hip/hip-scale-depth-incr"],
    "calves_size": ["legs/measure-calf-circ-incr"],
}
GROUPS = (
    "body",
    "helper-l-eye",
    "helper-r-eye",
    "lips",
    "ears",
    "scalp",
    "nipple",
    "fingernails",
    "toenails",
    "genitals",
)
HEAD_SCALE = 1.36
HEAD_LIFT = 0.030
HAND_SCALE = 1.22
FOOT_SCALE = 1.12

# Poses: (bone, world axis, degrees), applied in order, root to leaf. Blender
# axes for MakeHuman: +X is the character's left, -Y is forward, +Z is up.
# Positive angles follow the right-hand rule about the axis.
# Finger curls are bone-local ("LX": about the bone's own X axis, its hinge).
FIST_SIGN = 1
FIST_R = [
    (f"finger{f}-{j}.R", "LX", FIST_SIGN * a)
    for f, a in ((2, 75), (3, 80), (4, 85), (5, 85))
    for j in (1, 2, 3)
] + [("finger1-2.R", "LX", FIST_SIGN * 35), ("finger1-3.R", "LX", FIST_SIGN * 45)]
RELAXED_L = [
    (f"finger{f}-{j}.L", "LX", FIST_SIGN * a)
    for f, a in ((2, 10), (3, 14), (4, 18), (5, 22))
    for j in (1, 2, 3)
]
STANDING = (
    [
        ("upperarm01.L", "Y", 26),
        ("upperarm01.R", "Y", -26),
        ("lowerarm01.L", "X", 50),
        ("lowerarm01.R", "X", 50),
        ("wrist.R", "Y", 10),
        ("wrist.R", "X", -75),  # fist turned so the bar runs up and down through it
        ("upperleg01.L", "Y", 2),
        ("upperleg01.R", "Y", -2),
        ("foot.L", "Z", 8),
        ("foot.R", "Z", -8),
    ]
    + FIST_R
    + RELAXED_L
)
SEATED = (
    [
        # Cross-legged on the ground: thighs forward, out and a little down,
        # shins folded across in front, the left over the right.
        ("upperleg01.L", "X", -88),
        ("upperleg01.L", "Z", 40),
        ("upperleg01.L", "Y", 20),
        ("upperleg01.R", "X", -88),
        ("upperleg01.R", "Z", -40),
        ("upperleg01.R", "Y", -20),
        ("lowerleg01.L", "Z", -118),
        ("lowerleg01.L", "Y", 16),
        ("lowerleg01.R", "Z", 124),
        ("lowerleg01.R", "Y", -12),
        ("foot.L", "X", 80),
        ("foot.R", "X", 80),
        ("spine05", "X", -6),
        ("neck01", "X", 7),  # keep the head level as the back settles
        # Forearms forward over the lap, the bar held across it above the crossed shins.
        ("upperarm01.L", "Y", 30),
        ("upperarm01.L", "X", -14),
        ("lowerarm01.L", "X", 0),
        ("upperarm01.R", "Y", -30),
        ("upperarm01.R", "X", -14),
        ("lowerarm01.R", "X", 0),
    ]
    + FIST_R
    + RELAXED_L
)
POSES = {"standing": STANDING, "seated": SEATED}
AXES = {"X": (1, 0, 0), "Y": (0, 1, 0), "Z": (0, 0, 1)}


def args():
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    out = Path(argv[argv.index("--out") + 1])
    return out


def clear_scene():
    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj, do_unlink=True)


def evaluated_coords(obj):
    dg = bpy.context.evaluated_depsgraph_get()
    dg.update()
    ev = obj.evaluated_get(dg)
    mesh = ev.to_mesh()
    co = np.empty(len(mesh.vertices) * 3)
    mesh.vertices.foreach_get("co", co)
    ev.to_mesh_clear()
    return co.reshape(-1, 3)


def human(macros):
    clear_scene()
    detail = dict(IDENTITY, **macros)
    obj = HumanService.create_human(
        mask_helpers=False, feet_on_ground=False, macro_detail_dict=detail
    )
    for name, weight in IDENTITY_TARGETS.items():
        TargetService.load_target(obj, target_path(name), weight=weight, name=f"id_{name.split('/')[-1]}")
    return obj


def target_path(name):
    return str(Path(LocationService.get_mpfb_data("targets")) / f"{name}.target.gz")


def triangles(mesh):
    tris = []
    for poly in mesh.polygons:
        v = list(poly.vertices)
        for k in range(1, len(v) - 1):
            tris.append((v[0], v[k], v[k + 1]))
    return np.asarray(tris, dtype=np.int32)


def group_masks(obj):
    index = {g.name: g.index for g in obj.vertex_groups}
    masks = {name: np.zeros(len(obj.data.vertices), dtype=bool) for name in GROUPS}
    wanted = {index[n]: n for n in GROUPS if n in index}
    for v in obj.data.vertices:
        for g in v.groups:
            if g.group in wanted and g.weight > 0.5:
                masks[wanted[g.group]][v.index] = True
    return masks


def skin_weights(obj, bones):
    col = {name: i for i, name in enumerate(bones)}
    by_group = {g.index: col[g.name] for g in obj.vertex_groups if g.name in col}
    w = np.zeros((len(obj.data.vertices), len(bones)), dtype=np.float32)
    for v in obj.data.vertices:
        for g in v.groups:
            j = by_group.get(g.group)
            if j is not None:
                w[v.index, j] = g.weight
    return w


def pose_rig(rig, steps):
    """Apply world-axis rotations root to leaf; return MPFB-format pose dict."""
    pb = rig.pose.bones
    for b in pb:
        b.rotation_mode = "XYZ"
        b.rotation_euler = (0, 0, 0)
        b.location = (0, 0, 0)
        b.scale = (1, 1, 1)
    order = {b.name: i for i, b in enumerate(rig.data.bones)}
    for name, axis, deg in sorted(steps, key=lambda s: order[s[0]]):
        bpy.context.view_layer.update()
        bone = pb[name]
        if axis.startswith("L"):
            local = Matrix.Rotation(math.radians(deg), 4, axis[1])
            bone.rotation_euler = (bone.matrix_basis @ local).to_euler("XYZ")
            continue
        current = bone.matrix.copy()
        head = current.to_translation()
        rot = Matrix.Rotation(math.radians(deg), 4, AXES[axis])
        desired = Matrix.Translation(head) @ rot @ Matrix.Translation(-head) @ current
        # bone.matrix = inherited @ basis, so basis' = basis @ current^-1 @ desired
        basis = bone.matrix_basis.copy()
        new_basis = basis @ current.inverted() @ desired
        bone.rotation_euler = new_basis.to_euler("XYZ")
    bpy.context.view_layer.update()
    return {
        "bone_rotations": {
            b.name: list(b.rotation_euler)
            for b in pb
            if any(abs(a) > 1e-6 for a in b.rotation_euler)
        },
        "bone_translations": {},
        "skeleton_type": "default",
    }


def deform_matrices(rig, bones):
    mats = np.zeros((len(bones), 4, 4))
    for i, name in enumerate(bones):
        m = rig.pose.bones[name].matrix @ rig.data.bones[name].matrix_local.inverted()
        mats[i] = np.array(m)
    return mats


def main():
    out = args()
    out.parent.mkdir(parents=True, exist_ok=True)
    data = {}

    bulk_co = evaluated_coords(human(BULK))
    heavy_co = evaluated_coords(human(BULK_HEAVY))

    base = human(WEEDY)
    base_co = evaluated_coords(base)
    data["base"] = base_co
    data["bulk"] = bulk_co - base_co
    data["bulk_heavy"] = heavy_co - base_co
    data["faces"] = triangles(base.data)
    for name, mask in group_masks(base).items():
        data[f"group:{name}"] = mask

    for key, names in TARGETS.items():
        delta = np.zeros_like(base_co)
        for name in names:
            sk = TargetService.load_target(
                base, target_path(name), weight=1.0, name=f"x_{key}"
            )
            delta += evaluated_coords(base) - base_co
            base.shape_key_remove(sk)
        data[f"target:{key}"] = delta
    assert np.allclose(evaluated_coords(base), base_co)

    rig = HumanService.add_builtin_rig(base, "default")
    bones = [b.name for b in rig.data.bones if b.use_deform]
    data["bones"] = np.array(bones)
    data["weights"] = skin_weights(base, bones)
    data["bone_head"] = np.array([list(rig.data.bones[b].head_local) for b in bones])
    data["bone_tail"] = np.array([list(rig.data.bones[b].tail_local) for b in bones])
    data["parent"] = np.array(
        [
            bones.index(rig.data.bones[b].parent.name)
            if rig.data.bones[b].parent and rig.data.bones[b].parent.name in bones
            else -1
            for b in bones
        ]
    )
    assert np.allclose(
        np.array(rig.matrix_world), np.array(Matrix.Translation(rig.location))
    )
    data["rig_offset"] = np.array(rig.location)
    for mod in base.modifiers:
        if mod.type == "ARMATURE":
            mod.use_deform_preserve_volume = False
    bpy.context.view_layer.objects.active = rig
    for pose_name, steps in POSES.items():
        pose = pose_rig(rig, steps)
        if pose_name == "standing":
            data["check:standing"] = evaluated_coords(base)
        head = rig.pose.bones["head"]
        head.scale = (HEAD_SCALE,) * 3
        head.location = (0.0, HEAD_LIFT, 0.0)  # along the bone: a little more neck
        # Pixel-art hands and feet, drawn larger than life so they read.
        for side in ("L", "R"):
            rig.pose.bones[f"wrist.{side}"].scale = (HAND_SCALE,) * 3
            rig.pose.bones[f"foot.{side}"].scale = (FOOT_SCALE,) * 3
        bpy.context.view_layer.update()
        data[f"pose:{pose_name}"] = deform_matrices(rig, bones)
        (out.parent / f"pose-{pose_name}.mpfb.json").write_text(
            json.dumps(pose, indent=1, sort_keys=True)
        )
    np.savez_compressed(out, **data)
    print(
        f"wrote {out}: {len(base_co)} vertices, {len(data['faces'])} triangles, {len(bones)} bones"
    )


if __name__ == "__main__":
    main()
