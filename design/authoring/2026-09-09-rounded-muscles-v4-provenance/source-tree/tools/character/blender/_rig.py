"""The character contract's skeleton and source export, for Blender scripts.

Art pipeline contract §2.2: a body or garment is a Blender Python script that
builds the asset from nothing and exports the character contract's §11.3
source. This module is the part every such script shares and nothing about
any particular look:

- `build_armature()` makes the §2.5 skeleton, 26 bones named after the
  registry's joints at the registry's rest positions, from
  `ironroad_character.contract` so the two cannot drift.
- `attach(mesh_obj, armature)` binds a mesh to it and creates one vertex group
  per deforming joint.
- `source_document(mesh_obj)` reads a mesh (vertex groups, shape keys, the
  optional `_IR_REGION` point attribute, the active UV map, the first
  material) into the repository's own `gltf.Document`, and `write_source()`
  writes it with the repository codec rather than Blender's exporter. The
  loader requires every joint's rest rotation to be the identity within
  0.5° (body.py `_load_sculpted_source`); Blender's glTF exporter writes each
  bone's own orientation, which no bone roll can make identity for all 26,
  so the codec is used instead and the skeleton is written straight from the
  registry.

Coordinates: the contract's canonical space is x right, y up, z forward
(§1). Blender is z up with the front view looking along +y, so a canonical
point (x, y, z) sits in Blender at (x, -z, y): `to_blender` / `to_canonical`.
That map is a proper rotation, so face winding is preserved.

Headless self-test (writes a skinned cube as a source and checks it against
the registry; the loader-side check runs in `tools/art/tests`):

    /Applications/Blender.app/Contents/MacOS/Blender -b --python tools/character/blender/_rig.py -- --self-test --out /tmp/rig_selftest.source.glb

Runs inside Blender's Python (3.13, numpy bundled); imports only
`ironroad_character.contract`, `.gltf` and `.mathutil`, which are pure numpy.
"""
from __future__ import annotations

import sys
from pathlib import Path

import numpy as np

REPO = Path(__file__).resolve().parents[3]
_TOOLS = REPO / "tools" / "character"
if str(_TOOLS) not in sys.path:
    sys.path.insert(0, str(_TOOLS))

from ironroad_character import contract, gltf, mathutil  # noqa: E402

try:  # bpy exists only inside Blender; the pure functions below are importable anywhere.
    import bmesh
    import bpy
except ImportError:  # pragma: no cover
    bmesh = None
    bpy = None

ARMATURE_NAME = "ir_rig"
REGION_ATTRIBUTE = "_IR_REGION"
SOURCE_TARGETS = (
    "ir_mass_upper",
    "ir_mass_lower",
    "ir_lean",
    "src_corner_upper_lean",
    "src_corner_lower_lean",
)
OPTIONAL_TARGETS = ("ir_mass_upper_h", "ir_mass_lower_h")
NON_DEFORMING = ("root", "cape_01", "cape_02", "cape_03")

# Row-vector form, p_b = p_c @ _C2B: each row is the image of a canonical
# basis vector (x -> x, y up -> Blender z, z forward -> Blender -y).
_C2B = np.array([[1.0, 0.0, 0.0], [0.0, 0.0, 1.0], [0.0, -1.0, 0.0]])
_B2C = _C2B.T


def to_blender(p) -> tuple[float, float, float]:
    x, y, z = (float(v) for v in p)
    return (x, -z, y)


def to_canonical(p) -> tuple[float, float, float]:
    x, y, z = (float(v) for v in p)
    return (x, z, -y)


def canonical_array(points_blender: np.ndarray) -> np.ndarray:
    return np.asarray(points_blender, dtype=np.float64) @ _B2C


def registry_skeleton() -> gltf.Skeleton:
    """The §2.5 skeleton exactly as the registry states it: identity rest rotations."""
    names = [j.name for j in contract.JOINTS]
    parents = [-1 if j.parent is None else contract.joint_index(j.parent) for j in contract.JOINTS]
    positions = np.array([j.position for j in contract.JOINTS], dtype=np.float64)
    rotations = np.tile(mathutil.q_identity(), (len(names), 1)).astype(np.float64)
    return gltf.Skeleton(names=names, parents=parents, rest_positions=positions, rest_rotations=rotations)


def _children_of(name: str) -> list[contract.Joint]:
    return [j for j in contract.JOINTS if j.parent == name]


def build_armature(name: str = ARMATURE_NAME):
    """Create the 26-bone armature at the registry's rest positions and return its object."""
    if bpy is None:
        raise RuntimeError("build_armature needs Blender")
    existing = bpy.data.objects.get(name)
    if existing is not None:
        bpy.data.objects.remove(existing, do_unlink=True)
    arm_data = bpy.data.armatures.new(name)
    arm_obj = bpy.data.objects.new(name, arm_data)
    bpy.context.scene.collection.objects.link(arm_obj)
    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.mode_set(mode="EDIT")
    bones = {}
    for joint in contract.JOINTS:
        b = arm_data.edit_bones.new(joint.name)
        head = np.array(to_blender(joint.position))
        children = _children_of(joint.name)
        if children:
            child_heads = np.array([to_blender(c.position) for c in children])
            tail = child_heads.mean(axis=0)
            if np.linalg.norm(tail - head) < 0.01:
                tail = head + np.array([0.0, 0.0, 0.05])
        else:
            tail = head + np.array([0.0, 0.0, 0.05]) if joint.name != "root" else head + np.array([0.0, -0.1, 0.0])
        b.head = tuple(head)
        b.tail = tuple(tail)
        b.use_connect = False
        b.use_deform = joint.name not in NON_DEFORMING
        bones[joint.name] = b
    for joint in contract.JOINTS:
        if joint.parent is not None:
            bones[joint.name].parent = bones[joint.parent]
    bpy.ops.object.mode_set(mode="OBJECT")
    return arm_obj


def attach(mesh_obj, arm_obj) -> None:
    """Parent a mesh to the armature with an Armature modifier and one vertex group per deforming joint."""
    mesh_obj.parent = arm_obj
    mod = mesh_obj.modifiers.get("ir_armature") or mesh_obj.modifiers.new("ir_armature", "ARMATURE")
    mod.object = arm_obj
    for joint in contract.JOINTS:
        if joint.name in NON_DEFORMING:
            continue
        if mesh_obj.vertex_groups.get(joint.name) is None:
            mesh_obj.vertex_groups.new(name=joint.name)


def set_region_attribute(mesh_obj, region_ids: np.ndarray) -> None:
    """Store per-vertex §2.7 region ordinals as the `_IR_REGION` point attribute."""
    mesh = mesh_obj.data
    attr = mesh.attributes.get(REGION_ATTRIBUTE)
    if attr is None:
        attr = mesh.attributes.new(REGION_ATTRIBUTE, "INT", "POINT")
    attr.data.foreach_set("value", [int(v) for v in region_ids])


def _triangles(mesh) -> np.ndarray:
    bm = bmesh.new()
    try:
        bm.from_mesh(mesh)
        bm.verts.ensure_lookup_table()
        bm.verts.index_update()
        bmesh.ops.triangulate(bm, faces=bm.faces[:], quad_method="BEAUTY", ngon_method="BEAUTY")
        faces = np.array([[v.index for v in f.verts] for f in bm.faces], dtype=np.int64)
    finally:
        bm.free()
    if faces.size == 0:
        raise ValueError("_rig: mesh has no faces")
    return faces.reshape(-1, 3)


def _skin(mesh_obj) -> tuple[np.ndarray, np.ndarray]:
    """(N, 4) joint indices and weights from the joint-named vertex groups: top four, normalised."""
    joint_names = {j.name for j in contract.JOINTS}
    group_to_joint = {
        vg.index: contract.joint_index(vg.name) for vg in mesh_obj.vertex_groups if vg.name in joint_names
    }
    n = len(mesh_obj.data.vertices)
    joints = np.zeros((n, 4), dtype=np.int64)
    weights = np.zeros((n, 4), dtype=np.float64)
    forbidden = {contract.joint_index(name) for name in NON_DEFORMING}
    for v in mesh_obj.data.vertices:
        pairs = []
        for g in v.groups:
            j = group_to_joint.get(g.group)
            if j is None or g.weight <= 0.0:
                continue
            if j in forbidden:
                raise ValueError(f"_rig: vertex {v.index} is weighted to non-deforming joint {contract.JOINTS[j].name}")
            pairs.append((float(g.weight), j))
        if not pairs:
            raise ValueError(f"_rig: vertex {v.index} has no weight on any joint")
        pairs.sort(reverse=True)
        pairs = pairs[:4]
        total = sum(w for w, _ in pairs)
        for k, (w, j) in enumerate(pairs):
            joints[v.index, k] = j
            weights[v.index, k] = w / total
    return joints, weights


def _targets(mesh, basis_positions_c: np.ndarray) -> dict[str, np.ndarray]:
    out: dict[str, np.ndarray] = {}
    keys = mesh.shape_keys
    if keys is None:
        raise ValueError(f"_rig: mesh has no shape keys; a source needs {SOURCE_TARGETS}")
    blocks = {kb.name: kb for kb in keys.key_blocks}
    for name in SOURCE_TARGETS + OPTIONAL_TARGETS:
        kb = blocks.get(name)
        if kb is None:
            if name in SOURCE_TARGETS:
                raise ValueError(f"_rig: shape key {name!r} is missing (§11.3)")
            continue
        co = np.empty(len(kb.data) * 3, dtype=np.float64)
        kb.data.foreach_get("co", co)
        out[name] = canonical_array(co.reshape(-1, 3)) - basis_positions_c
    return out


def _regions(mesh) -> np.ndarray | None:
    attr = mesh.attributes.get(REGION_ATTRIBUTE)
    if attr is None:
        return None
    if attr.domain != "POINT":
        raise ValueError(f"_rig: {REGION_ATTRIBUTE} must be a point attribute")
    values = np.empty(len(attr.data), dtype=np.int64)
    attr.data.foreach_get("value", values)
    if values.min() < 0 or values.max() >= len(contract.REGIONS):
        raise ValueError(f"_rig: {REGION_ATTRIBUTE} holds an ordinal outside the {len(contract.REGIONS)} §2.7 regions")
    return values.astype(np.uint8)


def _texcoords(mesh) -> np.ndarray | None:
    """Per-vertex UVs from the active map, glTF convention (v down). Loops that
    disagree on a vertex are averaged and reported; a seamed body must split
    its vertices along the seam before export (a later helper's job)."""
    uv_layer = mesh.uv_layers.active
    if uv_layer is None:
        return None
    n = len(mesh.vertices)
    acc = np.zeros((n, 2), dtype=np.float64)
    count = np.zeros(n, dtype=np.int64)
    first = np.full((n, 2), np.nan)
    disagree = 0
    for loop in mesh.loops:
        uv = uv_layer.data[loop.index].uv
        v = loop.vertex_index
        pair = np.array([uv[0], 1.0 - uv[1]])
        if count[v] == 0:
            first[v] = pair
        elif np.abs(first[v] - pair).max() > 1e-4:
            disagree += 1
        acc[v] += pair
        count[v] += 1
    if disagree:
        print(f"_rig: {disagree} loops disagree with their vertex's UV; averaged (split the seam before export)")
    count[count == 0] = 1
    return acc / count[:, None]


def _material(mesh_obj) -> tuple[str | None, dict[str, dict]]:
    if not mesh_obj.data.materials or mesh_obj.data.materials[0] is None:
        return None, {}
    mat = mesh_obj.data.materials[0]
    entry = {
        "baseColorFactor": (1.0, 1.0, 1.0, 1.0),
        "metallicFactor": 0.0,
        "roughnessFactor": 0.9,
        "baseColorTexture": None,
        "metallicRoughnessTexture": None,
        "normalTexture": None,
    }
    if mat.use_nodes:
        bsdf = next((n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
        if bsdf is not None:
            base = bsdf.inputs["Base Color"]
            if base.is_linked and base.links[0].from_node.type == "TEX_IMAGE":
                image = base.links[0].from_node.image
                if image is not None:
                    path = Path(bpy.path.abspath(image.filepath)) if image.filepath else None
                    if path is not None and path.suffix.lower() == ".png" and path.exists():
                        entry["baseColorTexture"] = path.read_bytes()
            else:
                c = base.default_value
                entry["baseColorFactor"] = (float(c[0]), float(c[1]), float(c[2]), float(c[3]))
            entry["metallicFactor"] = float(bsdf.inputs["Metallic"].default_value)
            entry["roughnessFactor"] = float(bsdf.inputs["Roughness"].default_value)
    else:
        c = mat.diffuse_color
        entry["baseColorFactor"] = (float(c[0]), float(c[1]), float(c[2]), float(c[3]))
        entry["metallicFactor"] = float(mat.metallic)
        entry["roughnessFactor"] = float(mat.roughness)
    return mat.name, {mat.name: entry}


def vertex_normals(positions: np.ndarray, faces: np.ndarray) -> np.ndarray:
    fn = np.cross(positions[faces[:, 1]] - positions[faces[:, 0]], positions[faces[:, 2]] - positions[faces[:, 0]])
    vn = np.zeros_like(positions)
    for k in range(3):
        np.add.at(vn, faces[:, k], fn)
    length = np.linalg.norm(vn, axis=1, keepdims=True)
    length[length == 0.0] = 1.0
    return vn / length


def source_document(mesh_obj, asset_id: str = "base_body", kind: str = "body_source") -> gltf.Document:
    """Read a rigged, keyed mesh into a §11.3 source document in canonical space."""
    if bpy is None:
        raise RuntimeError("source_document needs Blender")
    mesh = mesh_obj.data
    bpy.context.view_layer.update()  # matrix_world is stale until the depsgraph runs (headless especially)
    if not np.allclose(np.array(mesh_obj.matrix_world), np.eye(4), atol=1e-9):
        raise ValueError("_rig: apply the object's transform before export (matrix_world must be identity)")
    n = len(mesh.vertices)
    basis = mesh.shape_keys.reference_key if mesh.shape_keys else None
    co = np.empty(n * 3, dtype=np.float64)
    (basis.data if basis is not None else mesh.vertices).foreach_get("co", co)
    positions = canonical_array(co.reshape(-1, 3))
    faces = _triangles(mesh)
    joints, weights = _skin(mesh_obj)
    targets = _targets(mesh, positions)
    material_name, materials = _material(mesh_obj)
    prim = gltf.Primitive(
        name="body",
        positions=positions,
        indices=faces,
        normals=vertex_normals(positions, faces),
        texcoords=_texcoords(mesh),
        joints=joints,
        weights=weights,
        targets=targets,
        region=_regions(mesh),
        material=material_name,
        extras={},
    )
    return gltf.Document(
        primitives=[prim],
        skeleton=registry_skeleton(),
        sockets=[],
        clips=[],
        extras={"contract": contract.CONTRACT_VERSION, "kind": kind, "id": asset_id},
        materials=materials,
    )


def write_source(doc: gltf.Document, out_path) -> Path:
    out_path = Path(out_path)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    gltf.write_glb(doc, out_path)
    return out_path


def check_armature(arm_obj) -> list[str]:
    """Every bone's head at the registry's rest position, parents as the registry."""
    problems: list[str] = []
    for joint in contract.JOINTS:
        bone = arm_obj.data.bones.get(joint.name)
        if bone is None:
            problems.append(f"bone {joint.name} missing")
            continue
        head = np.array(to_canonical(bone.head_local))
        err = np.linalg.norm(head - np.array(joint.position))
        if err > 1e-6:
            problems.append(f"bone {joint.name} head {err * 1000:.3f} mm off the registry")
        parent = bone.parent.name if bone.parent else None
        if parent != joint.parent:
            problems.append(f"bone {joint.name} parent {parent!r}, registry says {joint.parent!r}")
    return problems


# --------------------------------------------------------------------------
# Self-test fixture: a skinned cube on `hips` with the five source keys
# --------------------------------------------------------------------------


def _self_test(out_path: Path) -> int:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    arm = build_armature()
    problems = check_armature(arm)
    if problems:
        for p in problems:
            print("SELFTEST FAIL:", p)
        return 1
    from mathutils import Matrix

    bpy.ops.mesh.primitive_cube_add(size=0.2)
    cube = bpy.context.active_object
    cube.name = "selftest_cube"
    # Move the vertices, not the object: the object transform stays identity
    # (source_document requires it) and nothing depends on a stale depsgraph.
    cube.data.transform(Matrix.Translation(to_blender((0.0, 0.96, 0.0))))
    attach(cube, arm)
    hips = cube.vertex_groups["hips"]
    hips.add(list(range(len(cube.data.vertices))), 1.0, "REPLACE")
    pelvis_ordinal = [r.id for r in contract.REGIONS].index("pelvis")
    set_region_attribute(cube, np.full(len(cube.data.vertices), pelvis_ordinal))
    cube.shape_key_add(name="Basis", from_mix=False)
    for name in SOURCE_TARGETS:
        kb = cube.shape_key_add(name=name, from_mix=False)
        if name in ("ir_mass_lower", "src_corner_lower_lean"):
            for i, pt in enumerate(kb.data):
                pt.co.x += 0.002 * (1 if cube.data.vertices[i].co.x > 0 else -1)
    doc = source_document(cube, asset_id="selftest")
    write_source(doc, out_path)
    back = gltf.read_glb(out_path)
    prim = back.primitives[0]
    skel = back.skeleton
    checks = {
        "joint names in registry order": list(skel.names) == [j.name for j in contract.JOINTS],
        "rest positions at the registry": bool(
            np.allclose(skel.rest_positions, [j.position for j in contract.JOINTS], atol=1e-5)
        ),
        "rest rotations identity": bool(
            np.allclose(skel.rest_rotations, np.tile(mathutil.q_identity(), (len(contract.JOINTS), 1)), atol=1e-6)
        ),
        "8 vertices": prim.positions.shape == (8, 3),
        "12 triangles": prim.indices.shape == (12, 3),
        "five source targets": set(prim.targets) == set(SOURCE_TARGETS),
        "region attribute pelvis": prim.region is not None and int(prim.region.max()) == pelvis_ordinal,
        "weights sum to 1": bool(np.allclose(prim.weights.sum(axis=1), 1.0)),
        "cube centred on hips (canonical y 0.96)": abs(float(prim.positions[:, 1].mean()) - 0.96) < 1e-5,
        "ir_mass_lower delta 2 mm in x": abs(float(np.abs(prim.targets["ir_mass_lower"][:, 0]).max()) - 0.002) < 1e-5,
        "ir_mass_upper delta zero": float(np.abs(prim.targets["ir_mass_upper"]).max()) < 1e-9,
    }
    for name, passed in checks.items():
        if not passed:
            print("SELFTEST FAIL:", name)
    ok = all(checks.values())
    print("SELFTEST", "PASS" if ok else "FAIL", out_path)
    return 0 if ok else 1


if __name__ == "__main__" and bpy is not None:
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if "--self-test" in argv:
        out = Path(argv[argv.index("--out") + 1]) if "--out" in argv else Path("/tmp/rig_selftest.source.glb")
        sys.exit(_self_test(out))
