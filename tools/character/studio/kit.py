"""Editable posed-space linen and Ironbound Barbell for the traveller study.

The meshes are an art-direction source, not a skinned game garment. Rebuild
for each standing body; there is no cloth simulation, pose-general collision
solver or LOD. Seated drapery is deliberately unsupported until authored.
"""

from __future__ import annotations

import math

import bpy
import numpy as np
from mathutils.bvhtree import BVHTree


def _unit(v):
    v = np.asarray(v, dtype=float)
    return v / max(float(np.linalg.norm(v)), 1e-12)


def _mesh(name, points, faces, material, *, thickness=0.0, smooth=True):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(np.asarray(points).tolist(), [], [list(face) for face in faces])
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    mesh.materials.append(material)
    for poly in mesh.polygons:
        poly.use_smooth = smooth
    if thickness:
        solid = obj.modifiers.new("Linen thickness", "SOLIDIFY")
        solid.thickness = thickness
        solid.offset = 0.0
        solid.use_even_offset = False
        solid.thickness_clamp = 0.5
        bevel = obj.modifiers.new("Soft fabric edge", "BEVEL")
        bevel.width = min(thickness * 0.3, 0.0007)
        bevel.segments = 2
    obj["authoring_space"] = "posed; regenerate for another body or pose"
    return obj


def _grid(rows, cols, closed=False):
    return [
        (r * cols + c, r * cols + (c + 1) % cols,
         (r + 1) * cols + (c + 1) % cols, (r + 1) * cols + c)
        for r in range(rows - 1)
        for c in range(cols if closed else cols - 1)
    ]


def _frame(axis):
    axis = _unit(axis)
    seed = np.array([0.0, 1.0, 0.0])
    if abs(float(seed @ axis)) > 0.9:
        seed = np.array([1.0, 0.0, 0.0])
    x = _unit(np.cross(seed, axis))
    return x, np.cross(axis, x)


def _tube(name, path, radius, material, sides=12):
    path = np.asarray(path, dtype=float)
    tangent = np.gradient(path, axis=0)
    angle = np.linspace(0, 2 * math.pi, sides, endpoint=False)
    points = []
    for p, t in zip(path, tangent):
        x, y = _frame(t)
        points.extend(p + radius * (np.cos(angle)[:, None] * x + np.sin(angle)[:, None] * y))
    faces = _grid(len(path), sides, closed=True)
    faces += [tuple(range(sides - 1, -1, -1)), tuple(range((len(path) - 1) * sides, len(path) * sides))]
    return _mesh(name, points, faces, material)


def _ribbon(name, path, width, material, *, normal=(0, -1, 0), thickness=0.0025, twist=0.0):
    path = np.asarray(path, dtype=float)
    tangent = np.gradient(path, axis=0)
    widths = np.broadcast_to(width, len(path))
    points = []
    for i, (p, t, w) in enumerate(zip(path, tangent, widths)):
        t = _unit(t)
        across = _unit(np.cross(normal, t))
        a = twist * math.sin(math.pi * i / max(len(path) - 1, 1))
        across = across * math.cos(a) + np.cross(t, across) * math.sin(a)
        points.extend([p - across * w / 2, p + across * w / 2])
    return _mesh(name, points, _grid(len(path), 2), material, thickness=thickness)


def _waist_sampler(body, rest, posed):
    base = body.base
    keep = body.groups["body"] & (base[:, 2] > -0.02) & (base[:, 2] < 0.30)
    keep &= np.abs(base[:, 0]) < 0.28
    arm_bones = [i for i, name in enumerate(body.bones) if name.startswith(("upperarm", "lowerarm", "wrist", "finger", "metacarpal"))]
    keep &= body.weights[:, arm_bones].sum(1) < 0.05
    indices = np.flatnonzero(keep)
    points = posed[indices]
    cache = {}

    def sample(theta, z, fold=0.0):
        if z not in cache:
            w = np.exp(-((base[indices, 2] - z) / 0.027) ** 2)
            centre = np.average(points, axis=0, weights=w)
            # A smooth fitted envelope avoids nearest-vertex stairs in linen.
            rx = np.average(np.abs(points[:, 0] - centre[0]) ** 14, weights=w) ** (1 / 14) + 0.021
            ry = np.average(np.abs(points[:, 1] - centre[1]) ** 14, weights=w) ** (1 / 14) + 0.022
            cache[z] = centre, rx, ry
        centre, rx, ry = cache[z]
        return centre + [(rx + fold) * math.sin(theta), -(ry + fold) * math.cos(theta), 0]

    return sample


def _clear_body(body, posed, points, relief, centre):
    """Fit a smooth fabric envelope outside the actual pelvis/thigh surface.

    Ray tests use all sides, exclude arms, and run before the fabric's own
    broad folds are restored. This prevents fitting the cloth to a front-view
    silhouette while leaving intersecting thigh corners around the side.
    """
    arm_bones = [i for i, name in enumerate(body.bones) if name.startswith(("upperarm", "lowerarm", "wrist", "finger", "metacarpal"))]
    valid = body.groups["body"] & (body.base[:, 2] < 0.33) & (body.base[:, 2] > -0.42)
    valid &= body.weights[:, arm_bones].sum(1) < 0.05
    valid &= np.abs(body.base[:, 0]) < 0.28
    faces = body.faces[valid[body.faces].all(1)]
    tree = BVHTree.FromPolygons(posed.tolist(), faces.tolist(), all_triangles=True)
    radial = points[:, :, :2] - centre[:2]
    lengths = np.linalg.norm(radial, axis=2)
    directions = radial / np.maximum(lengths[:, :, None], 1e-9)
    required = np.zeros_like(lengths)
    for row in range(len(points)):
        for col in range(points.shape[1]):
            d = directions[row, col]
            origin = (centre[0] + d[0], centre[1] + d[1], points[row, col, 2])
            hit, _, _, _ = tree.ray_cast(origin, (-d[0], -d[1], 0), 1.6)
            if hit is not None:
                required[row, col] = np.linalg.norm(np.asarray(hit)[:2] - centre[:2]) + 0.012
    # Dilate before smoothing, so averaging cannot cut inward across a local
    # thigh maximum. The small clearance also accommodates subdivision.
    envelope = required.copy()
    for _ in range(2):
        envelope = np.maximum.reduce([envelope, np.roll(envelope, 1, 1), np.roll(envelope, -1, 1),
                                      np.vstack([envelope[:1], envelope[:-1]]),
                                      np.vstack([envelope[1:], envelope[-1:]])])
    for _ in range(2):
        envelope = (2 * envelope + np.roll(envelope, 1, 1) + np.roll(envelope, -1, 1)) / 4
        envelope = (2 * envelope + np.vstack([envelope[:1], envelope[:-1]]) + np.vstack([envelope[1:], envelope[-1:]])) / 4
    radii = np.maximum(lengths - relief, np.maximum(required, envelope)) + relief
    out = points.copy()
    out[:, :, :2] = centre[:2] + directions * radii[:, :, None]
    return out


def _cloth(body, rest, posed, pose_name, materials):
    objects = []
    sample = _waist_sampler(body, rest, posed)
    angles = np.linspace(-math.pi, math.pi, 128, endpoint=False)
    rows = np.linspace(0, 1, 49)
    base_top_ring = np.array([sample(a, 0.165) for a in angles])
    # The rear waistband covers the upper glute cleft; the front remains low.
    top_ring = np.array([sample(a, 0.165 + 0.063 * max(-math.cos(a), 0) ** 1.3) for a in angles])
    hip_ring = np.array([sample(a, 0.035) for a in angles])
    hip_centre = hip_ring.mean(0)
    thigh = posed[body.groups["body"] & (body.base[:, 2] > -0.18) & (body.base[:, 2] < 0.02)]
    thigh_rx = np.quantile(np.abs(thigh[:, 0]), 0.995) + 0.011
    front_depth = hip_centre[1] - float(np.quantile(thigh[:, 1], 0.005)) + 0.020
    back_depth = float(np.quantile(thigh[:, 1], 0.995)) - hip_centre[1] + 0.020
    hip_rx = np.max(np.abs(hip_ring[:, 0] - hip_centre[0]))
    flare = max(0.006, thigh_rx - hip_rx)
    points, folds = [], []
    for v in rows:
        for j, a in enumerate(angles):
            front = max(math.cos(a), 0) ** 0.7
            back = max(-math.cos(a), 0) ** 0.7
            # The lower cut follows the reference's diagonal fall, with open
            # upper thighs at each side, rather than a rectangular front apron.
            fall = 0.125 + front * (0.123 + 0.078 * math.sin(a)) + 0.100 * back
            fall += top_ring[j, 2] - base_top_ring[j, 2]
            low = hip_ring[j].copy()
            low[0] += flare * math.sin(a)
            # Cloth spans both thighs rather than shrinking into the gap or
            # following a circular section through their front corners.
            cosine = math.cos(a)
            depth = front_depth if cosine >= 0 else back_depth
            low[1] = hip_centre[1] - math.copysign(depth * abs(cosine) ** 0.38, cosine)
            p = (1 - v) * top_ring[j] + v * low
            p[2] = top_ring[j, 2] - fall * v
            # Broad cloth folds bow below the waist and gather towards the
            # character's left knot. These are displaced fabric surfaces.
            gather = 0.14 * front - 0.10 * math.sin(a) * front
            relief = 0.0
            for centre, amplitude, width in ((0.17, 0.004, 0.045), (0.40, 0.0055, 0.050), (0.64, 0.0045, 0.055)):
                distance = v - centre - gather
                relief += amplitude * math.exp(-(distance / width) ** 2)
                relief -= amplitude * 0.3 * math.exp(-((distance + width) / (width * 0.55)) ** 2)
            relief *= 0.45 + 0.55 * front
            relief += 0.0015 * math.sin(7 * a + v) * math.sin(math.pi * v)
            p += np.array([math.sin(a), -math.cos(a), 0]) * relief
            points.append(p)
            folds.append(relief)
    points = _clear_body(body, posed, np.array(points).reshape(len(rows), len(angles), 3),
                         np.array(folds).reshape(len(rows), len(angles)), hip_centre)
    faces = [tuple(reversed(f)) for f in _grid(len(rows), len(angles), True)]
    cloth = _mesh("Kit | draped linen wrap", points.reshape(-1, 3), faces, materials["cloth"], thickness=0.0026)
    sub = cloth.modifiers.new("Continuous fabric surface", "SUBSURF")
    sub.levels = sub.render_levels = 1
    objects.append(cloth)
    # A softly folded top lip; no separate thick belt or repeated belt loops.
    top_path = np.vstack([points[0], points[0, :1]])
    objects.append(_tube("Kit | folded linen upper edge", top_path, 0.0024, materials["cloth"], 8))

    knot_index = int(np.argmin(np.abs(angles - 1.10)))
    knot = points[0, knot_index] + [0.009, -0.006, 0.001]
    for side in (-1, 1):
        t = np.linspace(0, 2 * math.pi, 48)
        path = knot + np.stack([side * 0.017 * np.cos(t), -0.010 * np.sin(t), 0.009 * np.sin(t + side * 0.6)], axis=1)
        objects.append(_ribbon(f"Kit | linen knot crossing {side:+d}", path, 0.022, materials["cloth"], thickness=0.003, twist=0.45))
    for i, (dx, length) in enumerate(((-0.009, 0.145), (0.013, 0.108)), 1):
        t = np.linspace(0, 1, 28)
        path = knot + np.stack([dx + 0.012 * t, -0.012 - 0.006 * np.sin(math.pi * t), -0.01 - length * t], axis=1)
        objects.append(_ribbon(f"Kit | linen knot tail {i}", path, 0.022 - 0.006 * t, materials["cloth"], twist=(-1 if i == 1 else 1) * 0.35))
    return objects


def _plate(name, centre, axis, radius, thickness, material):
    x, y = _frame(axis)
    angle = np.linspace(0, 2 * math.pi, 64, endpoint=False)
    circle = np.cos(angle)[:, None] * x + np.sin(angle)[:, None] * y
    edge = 0.0035
    profile = [(0.0155, 0), (radius - edge, 0), (radius, edge),
               (radius, thickness - edge), (radius - edge, thickness), (0.0155, thickness)]
    points = np.concatenate([centre + axis * z + circle * r for r, z in profile])
    faces = _grid(len(profile), len(angle), True)
    n = len(angle)
    faces.extend([(5 * n + c, 5 * n + (c + 1) % n, (c + 1) % n, c) for c in range(n)])
    obj = _mesh(name, points, faces, material)
    # The plate faces stay planes; only the bevel and circular sides smooth.
    for index, poly in enumerate(obj.data.polygons):
        poly.use_smooth = (index // n) not in (0, 4)
    return obj


def _barbell(body, posed, mats, materials):
    objects = []
    bones = list(body.bones)

    def joint(name):
        i = bones.index(name)
        return (mats[i] @ np.r_[body.bone_head[i], 1.0])[:3]

    index, little = joint("finger2-1.R"), joint("finger5-1.R")
    down = _unit(little - index)
    finger_bones = [i for i, name in enumerate(bones) if name.endswith(".R") and name.startswith(("finger2", "finger3", "finger4", "finger5"))]
    fist = posed[body.weights[:, finger_bones].sum(1) > 0.5].mean(0)
    scale = float(np.clip(np.linalg.norm(little - index) / 0.088, 0.75, 1.4))
    grip_radius = 0.017 * scale
    top = fist - down * 0.055
    grip_end = top + down * 0.235
    plates_top = top + down * 0.57
    shaft_end = plates_top + down * 0.129
    objects.append(_tube("Kit | blue steel barbell shaft", [top - down * 0.015, shaft_end], 0.014, materials["steel"], 32))
    objects.append(_tube("Kit | leather grip foundation", [top, grip_end], grip_radius, materials["leather_dark"], 40))
    x, y = _frame(down)
    turns, steps = 10.8, 324
    t = np.linspace(0, 1, steps)
    angle = turns * 2 * math.pi * t
    path = top + t[:, None] * (grip_end - top) + (grip_radius + 0.001) * (np.cos(angle)[:, None] * x + np.sin(angle)[:, None] * y)
    points = []
    for p in path:
        points.extend([p - down * 0.0092, p + down * 0.0092])
    faces = [tuple(reversed(f)) for f in _grid(steps, 2)]
    objects.append(_mesh("Kit | continuous leather grip winding", points, faces, materials["leather"], thickness=0.0018))
    for label, a, b, radius in (("end cap", top - down * 0.021, top - down * 0.002, grip_radius + 0.002),
                                ("grip collar", grip_end, grip_end + down * 0.018, 0.023),
                                ("plate stop", plates_top - down * 0.017, plates_top, 0.024),
                                ("plate collar", shaft_end - down * 0.008, shaft_end + down * 0.004, 0.022)):
        obj = _tube(f"Kit | steel {label}", [a, b], radius, materials["steel"], 32)
        bevel = obj.modifiers.new("Machined edge", "BEVEL")
        bevel.width, bevel.segments = 0.0015, 3
        objects.append(obj)
    for i in range(4):
        objects.append(_plate(f"Kit | iron plate {i + 1}", plates_top + down * (0.003 + i * 0.028), down, 0.094 if i in (1, 2) else 0.088, 0.024, materials["iron"]))
    anchor = grip_end - down * 0.017 + y * (grip_radius + 0.004)
    t = np.linspace(0, 2 * math.pi, 64)
    path = anchor + np.stack([-0.028 * np.sin(t), -0.008 * np.sin(t), -0.080 * (1 - np.cos(t))], axis=1)
    objects.append(_ribbon("Kit | hanging leather wrist loop", path, 0.012, materials["leather"], thickness=0.0022))
    return objects


def build_kit(body, rest, posed, mats, pose_name, materials):
    """Return newly created mesh objects using the caller's seven kit materials.

    ``mats`` is the existing NumPy (bone, 4, 4) deformation-matrix array.
    Coordinates are metres, +X character-left, -Y forward and +Z up.
    All geometry is physical; no renderer-specific depth offsets are used.
    """
    required = {"cloth", "cloth_edge", "iron", "steel", "leather", "leather_dark"}
    missing = required - materials.keys()
    if missing:
        raise ValueError(f"Missing kit materials: {sorted(missing)}")
    if pose_name != "standing":
        raise ValueError(
            f"Unsupported kit pose {pose_name!r}: only standing linen has passed visual review. "
            "The seated garment needs a separately authored drape; no meshes were created."
        )
    rest, posed, mats = map(np.asarray, (rest, posed, mats))
    if rest.shape != posed.shape or rest.shape != body.base.shape:
        raise ValueError("Kit requires the original MakeHuman vertex topology")
    return _cloth(body, rest, posed, pose_name, materials) + _barbell(body, posed, mats, materials)
