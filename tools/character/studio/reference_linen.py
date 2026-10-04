"""First standing linen candidate guided by working references R01/02/03/06.

``build_linen(body_points, body_triangles)`` returns editable Blender meshes.
Input coordinates are metres: feet Z=0, head about Z=1.8, front=-Y, left=+X.
This is authored drapery for the level-one reference study, not simulation,
animation-ready clothing, or a claim that all reference-image details are final.
No scene, camera, lighting or material override settings are changed.
"""

from __future__ import annotations

import math

import bpy
import numpy as np
from mathutils.bvhtree import BVHTree


_TAU = 2.0 * math.pi
_WAIST = 1.080
_KNOT_X = 0.040
_KNOT_Z = 1.053


def _smooth(values, passes=3, wrap=False):
    out = np.asarray(values, dtype=float).copy()
    for _ in range(passes):
        before = np.roll(out, 1, axis=0) if wrap else np.concatenate([out[:1], out[:-1]])
        after = np.roll(out, -1, axis=0) if wrap else np.concatenate([out[1:], out[-1:]])
        out = (before + 2.0 * out + after) / 4.0
    return out


def _smooth_grid(values, passes=3, wrap_columns=False):
    out = np.asarray(values, dtype=float).copy()
    for _ in range(passes):
        out = _smooth(out, 1)
        out = _smooth(out.T, 1, wrap_columns).T
    return out


def _linen_material():
    """Woven structure in physical UV metres; all fibre detail is shading."""
    name = "Reference linen | undyed fine weave"
    existing = bpy.data.materials.get(name)
    material = existing if existing is not None else bpy.data.materials.new(name)
    material.use_nodes = True
    material.diffuse_color = (0.40, 0.36, 0.30, 1.0)
    material["reference_status"] = "Gathered standing candidate from working references R01 and R06"
    material["weave_pitch_metres"] = 0.0011
    nodes, links = material.node_tree.nodes, material.node_tree.links
    nodes.clear()
    output = nodes.new("ShaderNodeOutputMaterial")
    output.location = (720, 80)
    bsdf = nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.location = (440, 80)
    bsdf.inputs["Base Color"].default_value = material.diffuse_color
    bsdf.inputs["Roughness"].default_value = 0.87
    bsdf.inputs["IOR"].default_value = 1.43
    if "Sheen Weight" in bsdf.inputs:
        bsdf.inputs["Sheen Weight"].default_value = 0.19
        bsdf.inputs["Sheen Roughness"].default_value = 0.82
    links.new(bsdf.outputs["BSDF"], output.inputs["Surface"])
    uv = nodes.new("ShaderNodeTexCoord")
    uv.location = (-1000, 60)
    separate = nodes.new("ShaderNodeSeparateXYZ")
    separate.location = (-820, -120)
    links.new(uv.outputs["UV"], separate.inputs["Vector"])

    def math_node(operation, x=-620, y=0):
        node = nodes.new("ShaderNodeMath")
        node.operation = operation
        node.location = (x, y)
        return node

    threads = []
    for row, axis in enumerate(("X", "Y")):
        frequency = math_node("MULTIPLY", -650, -100 - row * 160)
        frequency.inputs[1].default_value = _TAU / 0.0011
        links.new(separate.outputs[axis], frequency.inputs[0])
        sine = math_node("SINE", -490, -100 - row * 160)
        links.new(frequency.outputs[0], sine.inputs[0])
        positive = math_node("MULTIPLY_ADD", -330, -100 - row * 160)
        positive.inputs[1].default_value = 0.5
        positive.inputs[2].default_value = 0.5
        links.new(sine.outputs[0], positive.inputs[0])
        threads.append(positive)
    crossing = math_node("MULTIPLY", -130, -170)
    links.new(threads[0].outputs[0], crossing.inputs[0])
    links.new(threads[1].outputs[0], crossing.inputs[1])
    bump = nodes.new("ShaderNodeBump")
    bump.location = (200, -100)
    bump.inputs["Strength"].default_value = 0.22
    bump.inputs["Distance"].default_value = 0.00022
    links.new(crossing.outputs[0], bump.inputs["Height"])
    links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])

    grain = nodes.new("ShaderNodeTexNoise")
    grain.location = (-610, 260)
    grain.inputs["Scale"].default_value = 95.0
    grain.inputs["Detail"].default_value = 2.0
    grain.inputs["Roughness"].default_value = 0.7
    links.new(uv.outputs["UV"], grain.inputs["Vector"])
    colour = nodes.new("ShaderNodeValToRGB")
    colour.location = (-340, 260)
    colour.color_ramp.elements[0].position = 0.12
    colour.color_ramp.elements[0].color = (0.370, 0.326, 0.265, 1)
    colour.color_ramp.elements[1].position = 0.88
    colour.color_ramp.elements[1].color = (0.560, 0.512, 0.433, 1)
    links.new(grain.outputs["Fac"], colour.inputs["Fac"])
    links.new(colour.outputs["Color"], bsdf.inputs["Base Color"])
    roughness = math_node("MULTIPLY_ADD", 180, 340)
    roughness.inputs[1].default_value = 0.16
    roughness.inputs[2].default_value = 0.76
    links.new(grain.outputs["Fac"], roughness.inputs[0])
    links.new(roughness.outputs[0], bsdf.inputs["Roughness"])
    # A second, larger scale describes worn linen's shallow crumpling. It is
    # below the authored tension folds and above the fine woven structure.
    crumple = nodes.new("ShaderNodeTexNoise")
    crumple.location = (-620, -520)
    crumple.inputs["Scale"].default_value = 52.0
    crumple.inputs["Detail"].default_value = 2.5
    crumple.inputs["Roughness"].default_value = 0.65
    stretch = nodes.new("ShaderNodeVectorMath")
    stretch.operation = "MULTIPLY"
    stretch.location = (-820, -520)
    stretch.inputs[1].default_value = (0.7, 2.1, 1.0)
    links.new(uv.outputs["UV"], stretch.inputs[0])
    links.new(stretch.outputs["Vector"], crumple.inputs["Vector"])
    crumple_bump = nodes.new("ShaderNodeBump")
    crumple_bump.location = (-40, -430)
    crumple_bump.inputs["Strength"].default_value = 0.24
    crumple_bump.inputs["Distance"].default_value = 0.00065
    links.new(crumple.outputs["Fac"], crumple_bump.inputs["Height"])
    links.new(crumple_bump.outputs["Normal"], bump.inputs["Normal"])
    return material


def _surface(name, points, faces, uv, material, *, period=None, thickness=0.0014, subdivide=True):
    points = np.asarray(points, dtype=float)
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(points.tolist(), [], [list(face) for face in faces])
    mesh.update()
    layer = mesh.uv_layers.new(name="Cloth coordinates in metres")
    uv = np.asarray(uv, dtype=float)
    for face in mesh.polygons:
        values = uv[list(face.vertices)].copy()
        if period is not None and np.ptp(values[:, 0]) > period * 0.5:
            values[values[:, 0] < period * 0.5, 0] += period
        for loop_index, coord in zip(face.loop_indices, values):
            layer.data[loop_index].uv = coord
        face.use_smooth = True
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    mesh.materials.append(material)
    if subdivide:
        sub = obj.modifiers.new("Smooth authored drapery", "SUBSURF")
        sub.levels = sub.render_levels = 1
    solid = obj.modifiers.new("Woven cloth thickness", "SOLIDIFY")
    solid.thickness = thickness
    solid.offset = 0.0
    solid.use_even_offset = False
    solid.thickness_clamp = 0.5
    obj["source_status"] = "Standing reference candidate; unrigged"
    obj["construction"] = "Authored folds and measured body clearance; no cloth simulation"
    return obj


def _grid(rows, columns, closed=False):
    # For clockwise-looking-down garment coordinates, this winding is outward.
    return [
        (row * columns + col, (row + 1) * columns + col,
         (row + 1) * columns + (col + 1) % columns, row * columns + (col + 1) % columns)
        for row in range(rows - 1)
        for col in range(columns if closed else columns - 1)
    ]


class _Pelvis:
    """Bounded standing-body collider, excluding hands beside the thighs."""

    def __init__(self, points, triangles):
        band = (points[:, 2] > 0.88) & (points[:, 2] < 1.12) & (np.abs(points[:, 0]) < 0.23)
        if np.count_nonzero(band) < 12:
            raise ValueError("Linen expects a standing, metre-scale body with its pelvis near Z=1")
        self.centre = np.array([0.0, float(np.median(points[band, 1])), 0.0])
        # The reference study is lean. Keeping the collider near the pelvis
        # prevents a lowered hand from pulling the cloth out toward its fingers.
        valid = (np.abs(points[:, 0]) < 0.245) & (points[:, 2] > 0.63) & (points[:, 2] < 1.17)
        valid &= np.abs(points[:, 1] - self.centre[1]) < 0.28
        faces = triangles[valid[triangles].all(axis=1)]
        if len(faces) < 12:
            raise ValueError("The supplied body has no usable pelvis/thigh triangles")
        # With arms down, a forearm can enter the same spatial box. The height
        # crop disconnects it from the trunk, so retain the mesh component
        # containing the centre of the pelvis, rather than fitting to that arm.
        parents = np.arange(len(points))

        def root(vertex):
            while parents[vertex] != vertex:
                parents[vertex] = parents[parents[vertex]]
                vertex = parents[vertex]
            return int(vertex)

        for a, b, c in faces:
            for other in (b, c):
                ra, rb = root(a), root(other)
                if ra != rb:
                    parents[rb] = ra
        used = np.unique(faces)
        seed = used[np.argmin((points[used, 0] / 0.05) ** 2 + ((points[used, 2] - 1.02) / 0.10) ** 2)]
        centre_root = root(seed)
        faces = faces[np.array([root(face[0]) == centre_root for face in faces])]
        used = np.unique(faces)
        band = used[(points[used, 2] > 0.88) & (points[used, 2] < 1.12)]
        self.centre[1] = float(np.median(points[band, 1]))
        self.tree = BVHTree.FromPolygons(points.tolist(), faces.tolist(), all_triangles=True)
        self.rx = float(np.quantile(np.abs(points[band, 0]), 0.99)) + 0.006
        self.ry = float(np.quantile(np.abs(points[band, 1] - self.centre[1]), 0.99)) + 0.006

    def radius(self, angle, z):
        d = np.array([math.sin(angle), -math.cos(angle)])
        origin = (*list(self.centre[:2] + 0.65 * d), float(z))
        hit, _, _, _ = self.tree.ray_cast(origin, (-d[0], -d[1], 0), 1.3)
        if hit is None:
            return 0.0
        displacement = np.asarray(hit)[:2] - self.centre[:2]
        # A hit on the far side of a gap is not support for the near cloth.
        return max(0.0, float(displacement @ d))

    def front(self, x, z):
        hit, _, _, _ = self.tree.ray_cast((float(x), -0.65, float(z)), (0, 1, 0), 1.3)
        if hit is not None:
            return float(hit.y)
        # Across a gap between the legs the cloth hangs from the hip above,
        # rather than jumping forward to an oversized bounding ellipse.
        for support_z in (0.98, 1.025):
            hit, _, _, _ = self.tree.ray_cast((float(x), -0.65, support_z), (0, 1, 0), 1.3)
            if hit is not None:
                return float(hit.y)
        return self.centre[1] - self.ry * math.sqrt(max(0.05, 1 - (x / self.rx) ** 2))

    def ellipse(self, angle):
        return 1.0 / math.sqrt((math.sin(angle) / self.rx) ** 2 + (math.cos(angle) / self.ry) ** 2)


def _tension_fold(x, z):
    """Unequal fans from the cloth tie, not stacked circumferential ribs."""
    dx, down = x - _KNOT_X, _KNOT_Z - z
    radius = math.hypot(dx, down)
    if down < -0.025 or radius < 0.013:
        return 0.0
    angle = math.atan2(dx, down)
    envelope = min(1.0, radius / 0.035) * math.exp(-(radius / 0.38) ** 6)
    value = 0.0
    for degrees, height in ((-76, 0.0055), (-61, 0.0070), (-43, 0.0090),
                            (-25, 0.0065), (-9, 0.0080), (14, 0.0055), (39, 0.0040)):
        target = math.radians(degrees) + 0.085 * math.sin(radius * 15 + degrees * 0.12) * min(radius / 0.12, 1)
        along = radius * math.cos(angle - target)
        across = radius * math.sin(angle - target)
        width = 0.004 + 0.012 * max(along, 0.0)
        if along > 0.0:
            crown = math.exp(-(across / width) ** 2)
            trough = math.exp(-((across + width * 1.3) / (width * 0.58)) ** 2)
            value += height * (crown - 0.23 * trough)
    return envelope * value


def _worn_wrinkles(x, z, phase=0.0):
    """Short, unequal creases instead of a repeated crossed or pillowy grid."""
    value = 0.0
    creases = ((-.100, .982, -18, .046), (-.037, .946, 31, .057),
               (.073, .981, -49, .029), (-.115, .878, 17, .030),
               (.081, .873, -23, .041), (-.055, .823, 8, .036),
               (.012, .754, 34, .040), (.015, 1.018, -12, .023))
    for i, (cx, cz, degrees, length) in enumerate(creases):
        angle = math.radians(degrees)
        dx, dz = x - cx, z - cz
        along = dx * math.cos(angle) + dz * math.sin(angle)
        across = -dx * math.sin(angle) + dz * math.cos(angle)
        across += 0.0016 * math.sin(along * 88 + i + 0.4 * phase)
        width = 0.0025 + 0.0006 * math.sin(i * 1.7)
        crown = math.exp(-(across / width) ** 2)
        valley = math.exp(-((across + 1.4 * width) / (0.6 * width)) ** 2)
        value += 0.0025 * (crown - 0.22 * valley) * math.exp(-(along / length) ** 6)
    return value


def _wrap(pelvis, material):
    columns, rows = 112, 43
    angles = np.linspace(-math.pi, math.pi, columns, endpoint=False)
    fractions = np.linspace(0, 1, rows)
    supports = np.array([max(pelvis.radius(a, z) for z in (0.955, 0.980, 1.005)) for a in angles])
    supports = np.where(supports > 0.02, supports, [pelvis.ellipse(a) * 0.94 for a in angles])
    supports = np.maximum(supports, _smooth(supports, 5, True))
    zs, base_radii, relief = [], [], []
    for v in fractions:
        for j, angle in enumerate(angles):
            front = max(math.cos(angle), 0)
            rear = max(-math.cos(angle), 0)
            top = _WAIST + 0.012 * rear - 0.012 * front
            hem = 0.91 - 0.100 * front ** 0.85 - 0.120 * rear ** 1.15
            hem += 0.0035 * math.sin(5 * angle + 0.8) + 0.0013 * math.sin(19 * angle) + 0.0006 * math.sin(43 * angle)
            z = top + (hem - top) * v
            actual = pelvis.radius(angle, z)
            # A fitted waist follows its own body section. Only below the hip
            # does the cloth continue vertically from its supporting volume.
            hanging = float(np.clip((0.995 - z) / 0.075, 0, 1))
            support = max(actual, supports[j] * hanging)
            if support <= 0.001:
                support = supports[j]
            radius = support + 0.0040
            x = pelvis.centre[0] + radius * math.sin(angle)
            fold = _tension_fold(x, z) * front ** 1.7
            # The back hangs quietly, with only two broad off-centre wrinkles.
            fold += 0.0015 * rear * math.sin(3 * angle + 7 * v) * math.sin(math.pi * v)
            fold += _worn_wrinkles(x, z, angle) * (0.35 + 0.65 * math.sin(math.pi * v))
            zs.append(z)
            base_radii.append(radius)
            relief.append(fold)
    base_radii = np.array(base_radii).reshape(rows, columns)
    radius = np.maximum(base_radii, _smooth_grid(base_radii, 2, True))
    radius += np.array(relief).reshape(rows, columns)
    points, uv = [], []
    perimeter = _TAU * (pelvis.rx + pelvis.ry) / 2.0
    for row, v in enumerate(fractions):
        for col, angle in enumerate(angles):
            z = zs[row * columns + col]
            r = radius[row, col]
            points.append([pelvis.centre[0] + r * math.sin(angle), pelvis.centre[1] - r * math.cos(angle), z])
            uv.append([perimeter * col / columns, (_WAIST - z)])
    faces = _grid(rows, columns, True)
    obj = _surface("Linen | continuous wrap and pointed rear hem", points, faces, uv, material, period=perimeter)
    tree = BVHTree.FromPolygons(points, faces, all_triangles=False)
    return obj, tree


def _front_clearance(pelvis, wrap_tree, x, z, gap=0.006):
    front = pelvis.front(x, z)
    hit, _, _, _ = wrap_tree.ray_cast((float(x), -0.65, float(z)), (0, 1, 0), 1.3)
    if hit is not None:
        front = min(front, float(hit.y))
    return front - gap


def _front_flap(pelvis, tree, material):
    rows, columns = 43, 42
    points, uv, base_y, relief = [], [], [], []
    left = -(pelvis.radius(-math.pi / 2, 1.055) + 0.004) * 0.98
    for v in np.linspace(0, 1, rows):
        for u in np.linspace(0, 1, columns):
            # A broad cloth edge gathers into the tie, then opens below it.
            # The low edge has a short, uneven turn rather than a sharp tip.
            top_x = left * (1 - u) + _KNOT_X * u
            bottom_x = (left - 0.006) * (1 - u) + (_KNOT_X + 0.034) * u
            x = (1 - v) * top_x + v * bottom_x
            x += 0.0035 * math.sin(math.pi * v) * math.sin(5 * v + 1.8 * u)
            x += 0.0080 * math.sin(math.pi * v) * (0.25 + 0.75 * u ** 3)
            top_z = 1.069 * (1 - u) + (_KNOT_Z - 0.004) * u
            hem_z = float(np.interp(u, [0.0, 0.48, 0.78, 1.0], [0.878, 0.823, 0.770, 0.783]))
            hem_z += 0.005 * math.sin(2 * math.pi * u + 0.6)
            hem_z += 0.0015 * math.sin(37 * u) + 0.0006 * math.sin(91 * u)
            z = top_z + v * (hem_z - top_z)
            y = _front_clearance(pelvis, tree, x, z, 0.0075)
            fold = _tension_fold(x, z)
            fold += (0.0035 + 0.002 * v) * math.sin(5 * math.pi * u + 0.45 * v) * math.sin(math.pi * v)
            fold += 0.006 * math.exp(-((u - 0.80) / 0.11) ** 2) * (1 - math.exp(-v / 0.08)) * math.exp(-v / 0.85)
            fold += _worn_wrinkles(x, z, 0.5) * (0.3 + 0.7 * math.sin(math.pi * v))
            fold += 0.006 * v * v * (0.5 + 0.5 * math.sin(2 * math.pi * u + v))
            points.append([x, y, z])
            base_y.append(y)
            relief.append(fold)
            uv.append([(x - left), (_KNOT_Z - z)])
    y = np.array(base_y).reshape(rows, columns)
    # A free-hanging column may ease back only gently; its top remains fitted
    # to the rounded pelvis instead of flattening the whole panel to one plane.
    for row in range(1, rows):
        y[row] = np.minimum(y[row], y[row - 1] + 0.003)
    y = np.minimum(y, _smooth_grid(y, 3))
    p = np.asarray(points)
    p[:, 1] = y.ravel() - np.array(relief)
    # The plain rectangular topology carries a diagonally cut lower edge.
    faces = _grid(rows, columns)
    return _surface("Linen | broad asymmetric front overlap", p, faces, uv, material)


def _waistband(pelvis, tree, material):
    columns, rows = 112, 11
    points, uv = [], []
    perimeter = _TAU * (pelvis.rx + pelvis.ry) / 2.0
    knot_angle = math.asin(min(0.9, _KNOT_X / max(pelvis.rx, 0.08)))
    for v in np.linspace(0, 1, rows):
        for col, angle in enumerate(np.linspace(-math.pi, math.pi, columns, endpoint=False)):
            separation = abs(float(np.angle(np.exp(1j * (angle - knot_angle)))))
            tension = math.exp(-(separation / 0.86) ** 2)
            z_top = _WAIST + 0.012 * max(-math.cos(angle), 0) - 0.012 * max(math.cos(angle), 0)
            z_top += 0.019 - 0.017 * tension + 0.0014 * math.sin(9 * angle)
            width = 0.044 - 0.017 * tension + 0.0025 * math.sin(3 * angle + 0.4)
            z = z_top - width * v
            radius = pelvis.radius(angle, z) + 0.0030
            if radius < 0.01:
                radius = pelvis.ellipse(angle) * 0.9
            d = np.array([math.sin(angle), -math.cos(angle)])
            hit, _, _, _ = tree.ray_cast((*list(pelvis.centre[:2] + 0.65 * d), z), (-d[0], -d[1], 0), 1.3)
            if hit is not None:
                radius = max(radius, float((np.asarray(hit)[:2] - pelvis.centre[:2]) @ d) + 0.0025)
            # Two flattened courses, squeezed together as they enter the tie.
            # The existing eleven rows retain both crests after subdivision.
            radius += 0.0038 * math.exp(-((v - 0.23) / 0.15) ** 2)
            radius += 0.0032 * math.exp(-((v - 0.75) / 0.16) ** 2)
            radius += 0.0010 * (1 + math.sin(5 * angle + 3 * v))
            radius += 0.0010 * tension * (1 + math.sin(21 * angle + 2 * v))
            points.append([pelvis.centre[0] + radius * d[0], pelvis.centre[1] + radius * d[1], z])
            uv.append([perimeter * col / columns, width * v])
    return _surface("Linen | folded upper edge", points, _grid(rows, columns, True), uv, material, period=perimeter)


def _strip(name, path, widths, material, *, normal=(0, -1, 0), thickness=0.0017, crown=0.0014):
    path = np.asarray(path)
    tangents = np.gradient(path, axis=0)
    distances = np.r_[0, np.cumsum(np.linalg.norm(np.diff(path, axis=0), axis=1))]
    widths = np.broadcast_to(widths, len(path))
    normals = np.broadcast_to(np.asarray(normal, dtype=float), path.shape)
    points, uv = [], []
    for p, t, width, distance, n in zip(path, tangents, widths, distances, normals):
        t = t / max(float(np.linalg.norm(t)), 1e-9)
        n = n / max(float(np.linalg.norm(n)), 1e-9)
        across = np.cross(n, t)
        across /= max(float(np.linalg.norm(across)), 1e-9)
        # Five samples across the folded cloth retain its soft flat section.
        for q in np.linspace(-0.5, 0.5, 5):
            points.append(p + across * width * q + n * (crown * math.cos(math.pi * q)))
            uv.append([distance, (q + 0.5) * width])
    return _surface(name, points, _grid(len(path), 5), uv, material, thickness=thickness)


def _tie(pelvis, tree, material):
    front = _front_clearance(pelvis, tree, _KNOT_X, _KNOT_Z, 0.029)
    centre = np.array([_KNOT_X, front, _KNOT_Z])
    objects = []
    # Three cloth turns compress a small horizontal bundle. Radial strip
    # normals keep the ribbon wrapped around that bundle instead of inflating
    # a front-facing loop; the original 81-by-five topology remains intact.
    t = np.linspace(-1, 1, 81)
    turn = 3.0 * math.pi * (t + 1) + 0.3
    loop = centre + np.stack([0.024 * t, 0.010 * np.cos(turn), 0.011 * np.sin(turn)], axis=1)
    normals = np.stack([np.zeros_like(t), np.cos(turn), np.sin(turn)], axis=1)
    objects.append(_strip("Linen | compact cloth knot", loop, 0.0175 + 0.0010 * np.sin(2 * turn), material,
                          normal=normals, thickness=0.0017, crown=0.0008))
    t = np.linspace(-1, 1, 49)
    crossing = centre + np.stack([0.021 * np.sin(t * math.pi / 2), 0.006 + 0.003 * np.cos(t * math.pi / 2), 0.014 * t], axis=1)
    objects.append(_strip("Linen | knot crossing", crossing, 0.024 * (1 - 0.12 * np.cos(3.2 * t)), material, thickness=0.0017))

    # One broad folded cloth end hangs over the overlap. It is not a narrow
    # pair of belt ribbons and does not introduce additional worn equipment.
    rows, columns = 35, 15
    points, uv = [], []
    for v in np.linspace(0, 1, rows):
        half_width = 0.011 + 0.029 * math.sin(v * math.pi / 2)
        for u in np.linspace(-1, 1, columns):
            x = _KNOT_X + 0.014 + half_width * u + 0.005 * v
            x += 0.0025 * math.sin(2 * math.pi * v) * (1 - u * u)
            z = _KNOT_Z - 0.017 - 0.238 * v + 0.012 * u * v
            z += 0.0015 * math.sin(13 * u + 1.0) * v ** 4
            y = min(front + 0.003, _front_clearance(pelvis, tree, x, z, 0.014))
            y -= 0.0045 * (1 + math.cos(3 * u * math.pi + 0.5 * v)) * math.sin(v * math.pi)
            y -= _worn_wrinkles(x, z, 2.0) * math.sin(math.pi * v)
            points.append([x, y, z])
            uv.append([half_width * (u + 1), 0.238 * v])
    faces = _grid(rows, columns)
    objects.append(_surface("Linen | broad folded cloth end", points, faces, uv, material))
    return objects


def build_linen(body_points, body_triangles):
    """Build and return six editable mesh objects for the standing study.

    The caller owns collection placement and the supplied body. Ordinary
    ``ViewLayer.material_override`` works for a clay review of all geometry.
    Nothing is rendered, saved, installed, or bound to a rig by this helper.
    """
    points = np.asarray(body_points, dtype=float)
    triangles = np.asarray(body_triangles, dtype=np.int64)
    if points.ndim != 2 or points.shape[1] != 3 or not np.isfinite(points).all():
        raise ValueError("body_points must be a finite (N, 3) array")
    if triangles.ndim != 2 or triangles.shape[1] != 3:
        raise ValueError("body_triangles must be a triangulated (M, 3) array")
    if len(triangles) == 0 or triangles.min() < 0 or triangles.max() >= len(points):
        raise ValueError("body_triangles contains invalid vertex indices")
    if points[:, 2].min() < -0.08 or not 1.65 < points[:, 2].max() < 1.95:
        raise ValueError("Reference linen requires feet near Z=0 and head near Z=1.8 metres")
    pelvis = _Pelvis(points, triangles)
    material = _linen_material()
    wrap, tree = _wrap(pelvis, material)
    objects = [wrap, _front_flap(pelvis, tree, material), _waistband(pelvis, tree, material)]
    objects.extend(_tie(pelvis, tree, material))
    count = sum(len(obj.data.vertices) for obj in objects)
    if count > 20000:
        raise RuntimeError(f"Unexpected linen source-mesh budget: {count} vertices")
    for obj in objects:
        obj["source_vertex_count_total"] = count
        obj["reference_pack"] = "traveller-reference-pack-01a10792: R01, R02, R03, R06"
    return objects
