# out: design/authoring/2026-09-08-lower-muscles/muscles.source.glb
"""Experimental lower-muscle source study, never canonical growth support.

Build the existing Blender anatomy from nothing, retain its five source keys,
and add four actual Blender artist key blocks. The unchanged _rig exporter
filters artist keys, so a narrow adapter reads those blocks back and appends
their deltas to its Document. The production loader/evaluator does not adopt
these artist keys. No body/rig, package, contract, garment or app is modified.

The fields partition the existing lower delta, not a newly approved muscle
sculpt. Anterior pelvis/low torso, the tibial front and feather-zone remainder
stay UNASSIGNED: none of the four controls activates that legacy remainder.
Four artist fields PLUS the measured remainder recover the legacy delta.

    Blender -b --python tools/character/blender/lower_muscle_study.py -- \
        --body-sha256 <held-body.py-sha256>

Only the declared authoring directory is writable. Existing results are not
overwritten. This script uses no downloaded mesh, image generation or network.
"""
from __future__ import annotations

import argparse
import copy
import hashlib
import importlib.util
import json
import math
from numbers import Integral, Real
from pathlib import Path
import sys
import tempfile

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _rig
from ironroad_character import appearance

REPO = _rig.REPO
BODY_AUTHOR = REPO / "tools/character/blender/body.py"
OUT = REPO / "design/authoring/2026-09-08-lower-muscles/muscles.source.glb"
SKILLS = ("quads", "hamstrings", "glutes", "calves")
ARTIST_KEYS = {skill: "artist_leg_" + skill for skill in SKILLS}
RESIDUAL = "legacy_unassigned"
INPUTS = (
    "tools/character/blender/lower_muscle_study.py",
    "tools/character/blender/body.py",
    "tools/character/blender/_rig.py",
    "tools/character/ironroad_character/contract.py",
    "tools/character/ironroad_character/gltf.py",
    "tools/character/ironroad_character/mathutil.py",
    "tools/character/ironroad_character/appearance.py",
    "design/style/character.png",
)
# Blender key-block coordinates and glTF accessors use float32. This is an
# extraction/roundtrip tolerance, not a geometry/growth acceptance tolerance.
EXTRACTION_ATOL_M = 2e-7


def _points(value, name):
    value = np.asarray(value, dtype=np.float64)
    if value.ndim != 2 or value.shape[1] != 3 or len(value) == 0:
        raise ValueError(f"{name} must be a nonempty (N,3) array")
    if not np.all(np.isfinite(value)):
        raise ValueError(f"{name} must be finite")
    return value


def _smooth(lo, hi, value):
    t = np.clip((value - lo) / (hi - lo), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def partition_weights(positions):
    """Smooth canonical-space anatomical selectors plus an explicit remainder.

    +Z is anterior. The small centreline offset follows the authored leg,
    not world-space x/left-right. All selectors are symmetric in x. Knee,
    ankle and proximal transitions intentionally leave a remainder rather
    than assigning anterior pelvis or tibial growth to the nearest label.
    Selectors only partition a supplied delta; they do not move the body.
    """
    p = _points(positions, "positions")
    y, z = p[:, 1], p[:, 2]
    centre_z = np.interp(y, [.15, .35, .50, .75, .95], [0, -.01, .005, -.007, -.01])
    anterior = _smooth(-.030, .020, z - centre_z)
    above_knee = _smooth(.45, .55, y)
    above_ankle = _smooth(.15, .23, y)
    proximal = _smooth(.80, .93, y)
    below_anterior_pelvis = 1 - _smooth(.86, .96, y)
    below_glute_top = 1 - _smooth(1.015, 1.075, y)
    weights = {
        "quads": above_knee * anterior * below_anterior_pelvis,
        "hamstrings": above_knee * (1 - anterior) * (1 - proximal),
        "glutes": above_knee * (1 - anterior) * proximal * below_glute_top,
        "calves": (1 - above_knee) * above_ankle * (1 - anterior),
    }
    weights[RESIDUAL] = 1 - sum(weights.values())
    # Arithmetic round-off may put a mathematically zero remainder ~1e-16
    # below zero. Do not normalize the named fields to consume the remainder.
    if float(weights[RESIDUAL].min()) < -1e-14:
        raise ValueError("Anatomical selectors overlap beyond partition unity")
    weights[RESIDUAL] = np.maximum(weights[RESIDUAL], 0.0)
    return weights


def partition_lower_delta(positions, legacy_lower):
    p = _points(positions, "positions")
    lower = _points(legacy_lower, "legacy lower delta")
    if p.shape != lower.shape:
        raise ValueError("Legacy lower delta must match the basis vertex count")
    masks = partition_weights(p)
    fields = {ARTIST_KEYS[skill]: lower * masks[skill][:, None] for skill in SKILLS}
    # Keep the numerical residual as well as the anatomical remainder. The
    # artist controls do not carry this field, and it is not an exported key.
    residual = lower - sum(fields.values())
    return fields, residual


def controls_from_levels(levels):
    """Independent current-level controls using existing u/display arithmetic.

    Only the four canonical leg IDs are read; a full live skill dictionary is
    accepted. No mean, XP change, cache key, historical maximum or implicit
    legacy mass_lower value is introduced.
    """
    controls = {}
    for skill in SKILLS:
        if skill not in levels:
            raise ValueError(f"Missing current level for {skill}")
        level = levels[skill]
        if isinstance(level, (bool, np.bool_)) or not isinstance(level, Integral) or not 1 <= level <= 99:
            raise ValueError(f"{skill} level must be an integer in [1,99]")
        controls[skill] = appearance.display(appearance.u(int(level))) / 1000.0
    return controls


def evaluate_study(primitive, controls):
    """Basis plus four artist fields ONLY; legacy ir_* keys always stay zero."""
    if set(controls) != set(SKILLS):
        raise ValueError("Study controls must contain exactly the four canonical leg IDs")
    result = _points(primitive.positions, "positions").copy()
    for skill in SKILLS:
        value = controls[skill]
        if isinstance(value, (bool, np.bool_)) or not isinstance(value, Real) or not np.isfinite(value) or not 0 <= value <= 1:
            raise ValueError(f"{skill} control must be finite in [0,1]")
        key = ARTIST_KEYS[skill]
        if key not in primitive.targets:
            raise ValueError(f"Missing actual artist target {key}")
        delta = _points(primitive.targets[key], key)
        if delta.shape != result.shape:
            raise ValueError(f"{key} must match the basis vertex count")
        result += float(value) * delta
    return result


def blender_key_positions(mesh, key_name):
    """Read a real key block in canonical space, never infer it from a label."""
    if mesh.shape_keys is None or key_name not in mesh.shape_keys.key_blocks:
        raise ValueError(f"Missing Blender key block {key_name}")
    block = mesh.shape_keys.key_blocks[key_name]
    coordinates = np.empty(len(block.data) * 3, dtype=np.float64)
    block.data.foreach_get("co", coordinates)
    return _points(_rig.canonical_array(coordinates.reshape(-1, 3)), key_name)


def append_artist_targets(document, mesh):
    """Source-only adapter for _rig.source_document's deliberate key filter."""
    if len(document.primitives) != 1:
        raise ValueError("Study adapter requires the one unchanged body primitive")
    primitive = document.primitives[0]
    basis = _points(primitive.positions, "positions")
    blender_basis = blender_key_positions(mesh, mesh.shape_keys.reference_key.name)
    if not np.array_equal(basis, blender_basis):
        raise ValueError("Exporter basis differs from the actual Blender basis")
    targets = {}
    for name in ARTIST_KEYS.values():
        if name in primitive.targets:
            raise ValueError(f"Artist target already exported: {name}")
        points = blender_key_positions(mesh, name)
        if points.shape != basis.shape:
            raise ValueError(f"Blender key {name} has a different vertex count")
        targets[name] = points - basis
    primitive.targets.update(targets)


def array_sha256(value):
    """Digest exactly the float32 canonical key-block coordinates."""
    return hashlib.sha256(np.ascontiguousarray(value, dtype="<f4").tobytes()).hexdigest()


def check_preserved_basis(study, baseline):
    """Exact preservation guard; this is not full character conformance."""
    p, original = study.primitives[0], baseline.primitives[0]
    for name in ("positions", "indices", "normals", "texcoords", "joints", "weights", "region"):
        if not np.array_equal(getattr(p, name), getattr(original, name)):
            raise ValueError(f"Study changed baseline {name}")
    for name, delta in original.targets.items():
        if name not in p.targets or not np.array_equal(p.targets[name], delta):
            raise ValueError(f"Study changed legacy target {name}")
    if set(p.targets) != set(original.targets) | set(ARTIST_KEYS.values()):
        raise ValueError("Study must add only the four artist targets, never the remainder")
    for name in ("names", "parents", "rest_positions", "rest_rotations"):
        if not np.array_equal(getattr(study.skeleton, name), getattr(baseline.skeleton, name)):
            raise ValueError(f"Study changed skeleton {name}")
    if study.materials != baseline.materials or p.material != original.material:
        raise ValueError("Study changed the baseline surface material")
    if study.sockets != baseline.sockets or study.clips != baseline.clips:
        raise ValueError("Study changed baseline sockets or clips")


def study_metrics(primitive):
    p = primitive
    fields, theoretical_residual = partition_lower_delta(p.positions, p.targets["ir_mass_lower"])
    extracted = {name: p.targets[name] for name in ARTIST_KEYS.values()}
    errors = {name: float(np.abs(extracted[name] - fields[name]).max()) for name in fields}
    if max(errors.values()) > EXTRACTION_ATOL_M:
        raise ValueError("Extracted Blender targets differ from authored partition fields")
    residual = p.targets["ir_mass_lower"] - sum(extracted.values())
    length = np.linalg.norm(residual, axis=1)
    support = length > EXTRACTION_ATOL_M
    regions = {region.id: int(np.count_nonzero(support & (p.region == i)))
               for i, region in enumerate(_rig.contract.REGIONS)}
    feet = np.isin(p.region, [_rig.contract.region_index("foot_L"), _rig.contract.region_index("foot_R")])
    if not np.any(feet):
        raise ValueError("Baseline must retain both foot regions")
    for name, delta in extracted.items():
        if np.any(delta[:, 1] != 0):
            raise ValueError(f"{name} changes vertical coordinates")
        if np.any(delta[feet] != 0):
            raise ValueError(f"{name} changes protected feet")
    return {
        "vertices": len(p.positions), "triangles": len(p.indices),
        "rest_crown_m": float(p.positions[:, 1].max()),
        "rest_sole_m": float(p.positions[:, 1].min()),
        "maximum_extraction_error_m": max(errors.values()),
        "partition_recovery_error_m": float(np.abs(sum(fields.values()) + theoretical_residual - p.targets["ir_mass_lower"]).max()),
        "legacy_unassigned_maximum_m": float(length.max()),
        "legacy_unassigned_vertices": int(support.sum()),
        "legacy_unassigned_regions": {name: count for name, count in regions.items() if count},
        "legacy_unassigned_bounds_m": [p.positions[support].min(axis=0).tolist(), p.positions[support].max(axis=0).tolist()] if np.any(support) else None,
        "artist_maximum_m": {skill: float(np.linalg.norm(extracted[name], axis=1).max()) for skill, name in ARTIST_KEYS.items()},
        "four_controls_plus_legacy_unassigned_recover_legacy": True,
        "legacy_unassigned_is_exported_or_activated": False,
        "regional_growth_conformance": False, "garment_conformance": False,
        "multidimensional_acceptance": False, "in_game": False,
    }


def input_hashes():
    return {name: hashlib.sha256((REPO / name).read_bytes()).hexdigest() for name in INPUTS}


def checked_output(path):
    path = Path(path)
    if path.resolve() != OUT.resolve() or path.is_symlink():
        raise ValueError("Only the declared lower-muscles authoring output is allowed")
    # Do not follow an authoring-directory symlink into another work area.
    if any(parent.is_symlink() for parent in path.absolute().parents if parent != REPO.parent):
        raise ValueError("Authoring output must not pass through a symlink")
    names = (path.name, "study.json", "README.md", *(skill + ".png" for skill in SKILLS))
    if any((path.parent / name).exists() or (path.parent / name).is_symlink() for name in names):
        raise ValueError("Existing authoring outputs must not be overwritten")
    return path.resolve()


def render_previews(document, directory):
    """Four actual exported-mesh comparisons, cropped to the lower body.

    Columns are front zero/full and rear zero/full. Cropping is for these
    authoring pictures only: the exported source remains the complete body.
    There is no legacy growth, unassigned remainder, posing, garment or
    runtime renderer in these views.
    """
    import bpy
    from mathutils import Vector

    bpy.ops.wm.read_factory_settings(use_empty=True)
    p = document.primitives[0]
    lower_regions = [_rig.contract.region_index(name) for name in (
        "torso_lower", "pelvis", "thigh_L", "thigh_R", "shin_L", "shin_R", "foot_L", "foot_R")]
    visible = np.all(np.isin(p.region[p.indices], lower_regions), axis=1)
    visible &= np.all(p.positions[p.indices, 1] <= 1.115, axis=1)
    faces = p.indices[visible]
    if len(faces) == 0:
        raise ValueError("No actual lower-body faces available for authoring previews")
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 16
    scene.cycles.use_denoising = True
    scene.cycles.seed = 0
    scene.render.resolution_x, scene.render.resolution_y = 1600, 1100
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.view_settings.view_transform = "AgX"
    scene.world = bpy.data.worlds.new("authoring_study_world")
    scene.world.use_nodes = True
    scene.world.node_tree.nodes["Background"].inputs[0].default_value = (.14, .16, .18, 1)
    scene.world.node_tree.nodes["Background"].inputs[1].default_value = .5

    def flat_material(name, colour):
        mat = bpy.data.materials.new(name)
        mat.use_nodes = True
        nodes = mat.node_tree.nodes
        nodes.clear()
        output = nodes.new("ShaderNodeOutputMaterial")
        emission = nodes.new("ShaderNodeEmission")
        emission.inputs["Color"].default_value = (*colour, 1)
        mat.node_tree.links.new(emission.outputs[0], output.inputs["Surface"])
        return mat

    label_material = flat_material("authoring_labels", (.82, .79, .69))

    def text_object(name, text, x, height, size):
        data = bpy.data.curves.new(name, "FONT")
        data.body, data.align_x, data.size = text, "CENTER", size
        obj = bpy.data.objects.new(name, data)
        scene.collection.objects.link(obj)
        obj.location = (x, -.24, height)
        obj.rotation_euler = (math.pi / 2, 0, 0)
        obj.data.materials.append(label_material)
        return obj

    title = text_object("study_title", "", 0, 1.25, .039)
    text_object("study_limit", "AUTHORING ONLY / NOT IN-GAME / NOT APPROVED / REMAINDER OFF", 0, -.014, .025)
    columns = ((-.675, "FRONT 0", False, 0), (-.225, "FRONT 1", False, 1),
               (.225, "REAR 0", True, 0), (.675, "REAR 1", True, 1))
    for x, label, _rear, _control in columns:
        text_object(label, label, x, 1.17, .032)
    camera_data = bpy.data.cameras.new("lower_study_camera")
    camera = bpy.data.objects.new("lower_study_camera", camera_data)
    scene.collection.objects.link(camera)
    camera.location = (0, -4, .635)
    camera.rotation_euler = (Vector((0, 0, .635)) - camera.location).to_track_quat("-Z", "Y").to_euler()
    camera_data.type, camera_data.ortho_scale = "ORTHO", 1.96
    scene.camera = camera
    for name, location, power, size in (
        ("key", (-2, -3, 4), 350, 2), ("fill", (3, -1, 2), 160, 3), ("rim", (0, 3, 3), 280, 2)):
        data = bpy.data.lights.new(name, "AREA")
        data.energy, data.shape, data.size = power, "DISK", size
        obj = bpy.data.objects.new(name, data)
        scene.collection.objects.link(obj)
        obj.location = location
        obj.rotation_euler = (Vector((0, 0, .6)) - obj.location).to_track_quat("-Z", "Y").to_euler()
    bpy.ops.mesh.primitive_plane_add(size=200, location=(0, 0, -.002))
    floor_material = bpy.data.materials.new("study_floor")
    floor_material.diffuse_color = (.055, .064, .072, 1)
    bpy.context.object.data.materials.append(floor_material)
    meshes = []
    previews = []
    with tempfile.TemporaryDirectory(prefix="ironroad-lower-study-palette-") as scratch:
        material_entry = document.materials[p.material]
        palette = Path(scratch) / "skin.png"
        palette.write_bytes(material_entry["baseColorTexture"])
        material = bpy.data.materials.new("exact_exported_skin_palette")
        material.use_nodes = True
        bsdf = material.node_tree.nodes.get("Principled BSDF")
        bsdf.inputs["Roughness"].default_value = material_entry["roughnessFactor"]
        bsdf.inputs["Metallic"].default_value = material_entry["metallicFactor"]
        image_node = material.node_tree.nodes.new("ShaderNodeTexImage")
        image_node.image = bpy.data.images.load(str(palette))
        material.node_tree.links.new(image_node.outputs["Color"], bsdf.inputs["Base Color"])
        for x, label, rear, control in columns:
            mesh = bpy.data.meshes.new(label)
            mesh.from_pydata([_rig.to_blender(v) for v in p.positions], [], faces.tolist())
            mesh.update()
            obj = bpy.data.objects.new(label + "_exported_skin", mesh)
            scene.collection.objects.link(obj)
            mesh.materials.append(material)
            uv = mesh.uv_layers.new(name="exported_uv")
            for loop in mesh.loops:
                u, v = p.texcoords[loop.vertex_index]
                uv.data[loop.index].uv = (float(u), float(1 - v))
            for polygon in mesh.polygons:
                polygon.use_smooth = True
            meshes.append((mesh, x, rear, control))
        for skill in SKILLS:
            title.data.body = skill.upper() + " / ISOLATED ARTIST CONTROL / LOWER-BODY CROP"
            for mesh, x, rear, control in meshes:
                controls = dict.fromkeys(SKILLS, 0)
                controls[skill] = control
                positions = evaluate_study(p, controls)
                if rear:
                    positions[:, (0, 2)] *= -1
                positions[:, 0] += x
                mesh.vertices.foreach_set("co", np.asarray([_rig.to_blender(v) for v in positions]).ravel())
                mesh.update()
            scene.render.filepath = str(directory / (skill + ".png"))
            bpy.ops.render.render(write_still=True)
            image_path = Path(scene.render.filepath)
            previews.append({"path": image_path.name,
                "sha256": hashlib.sha256(image_path.read_bytes()).hexdigest(),
                "skill": skill, "views": [label for _x, label, _rear, _control in columns],
                "actual_exported_mesh": True, "cropped_lower_body": True,
                "legacy_keys_active": False, "legacy_unassigned_active": False,
                "in_game": False, "art_approved": False})
    return previews


def build(body_sha256, output):
    import bpy

    output = checked_output(output)
    before = input_hashes()
    if before["tools/character/blender/body.py"] != body_sha256:
        raise ValueError("body.py is not the explicitly pinned held author")
    spec = importlib.util.spec_from_file_location("lower_study_body_author", BODY_AUTHOR)
    author = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(author)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    obj = author.union_skin(author.anatomy())
    with tempfile.TemporaryDirectory(prefix="ironroad-lower-muscle-basis-") as scratch:
        baseline = author.rig_and_export(obj, Path(scratch) / "baseline.source.glb")
    p = baseline.primitives[0]
    fields, _residual = partition_lower_delta(p.positions, p.targets["ir_mass_lower"])
    for name, delta in fields.items():
        key = obj.shape_key_add(name=name, from_mix=False)
        key.data.foreach_set("co", np.asarray([_rig.to_blender(v) for v in p.positions + delta]).ravel())
        key.value = 0
    for key in obj.data.shape_keys.key_blocks:
        key.value = 0
    study = _rig.source_document(obj, asset_id="experimental_lower_muscles", kind="body_source")
    # body.rig_and_export paints the exported Document rather than Blender's
    # material/UV slots. Carry that exact surface across this second export.
    study.primitives[0].texcoords = p.texcoords.copy()
    study.primitives[0].material = p.material
    study.materials = copy.deepcopy(baseline.materials)
    append_artist_targets(study, obj.data)
    check_preserved_basis(study, baseline)
    metrics = study_metrics(study.primitives[0])
    key_digests = {name: array_sha256(blender_key_positions(obj.data, name)) for name in ARTIST_KEYS.values()}
    for name, expected in key_digests.items():
        if array_sha256(study.primitives[0].positions + study.primitives[0].targets[name]) != expected:
            raise ValueError(f"Export did not preserve actual Blender key coordinates: {name}")
    if input_hashes() != before:
        raise ValueError("Authoring dependencies changed during generation; no study written")
    study.extras["authoring"] = {
        "experimental_lower_muscles": True, "stage": 2, "art_approved": False,
        "in_game": False, "production_schema": False,
        "script": INPUTS[0], "blender": bpy.app.version_string, "inputs": before,
        "base_authoring": baseline.extras.get("authoring"),
        "artist_keys": ARTIST_KEYS, "actual_blender_key_positions_sha256": key_digests,
        "legacy_keys_preserved": list(p.targets),
        "legacy_unassigned": "Measured only; not a shape key or control. Includes anterior pelvis/low torso, tibial front and feather zones.",
        "export_adapter": "Unchanged _rig.source_document plus actual artist key-block readback; _rig filters these keys and production ignores them.",
        "control_projection": "Per canonical muscle ID: display(u(current_level))/1000; legacy ir_* keys remain zero in this study.",
        "checks": metrics,
    }
    # Roundtrip in scratch first, including a real key-block coordinate digest
    # check on the final float32 accessors. No Blender viewport is the oracle.
    with tempfile.TemporaryDirectory(prefix="ironroad-lower-muscle-roundtrip-") as scratch:
        candidate = Path(scratch) / "muscles.source.glb"
        _rig.write_source(study, candidate)
        reread = _rig.gltf.read_glb(candidate)
        roundtrip_metrics = study_metrics(reread.primitives[0])
        for name, expected in key_digests.items():
            rp = reread.primitives[0]
            if array_sha256(rp.positions + rp.targets[name]) != expected:
                raise ValueError(f"GLB roundtrip lost Blender key coordinates: {name}")
        if input_hashes() != before:
            raise ValueError("Authoring dependencies changed during roundtrip; no study written")
        payload = candidate.read_bytes()
    output.parent.mkdir(parents=True, exist_ok=True)
    with output.open("xb") as stream:
        stream.write(payload)
    previews = render_previews(reread, output.parent)
    receipt = {
        "source": str(output.relative_to(REPO)), "sha256": hashlib.sha256(payload).hexdigest(),
        "authoring": study.extras["authoring"], "roundtrip_checks": roundtrip_metrics,
        "level_examples": {str(level): controls_from_levels({skill: level for skill in SKILLS}) for level in (1, 25, 50, 75, 99)},
        "previews": previews,
    }
    with (output.parent / "study.json").open("x") as stream:
        stream.write(json.dumps(receipt, indent=2, sort_keys=True) + "\n")
    with (output.parent / "README.md").open("x") as stream:
        stream.write("# Experimental lower-muscle source study\n\n"
            "Stage-two authoring only. Not art approved, in-game, a production schema, or garment/posed-growth conformance.\n\n"
            "`muscles.source.glb` was built from nothing in Blender by `tools/character/blender/lower_muscle_study.py`, using the held body author pinned in `study.json`. "
            "Its unchanged body surface, UV palette, rig, regions and five legacy source keys are preserved. Four actual Blender artist keys were added: `artist_leg_quads`, `artist_leg_hamstrings`, `artist_leg_glutes`, `artist_leg_calves`.\n\n"
            "The four canonical skill levels project independently as `display(u(level))/1000`. Study evaluation starts from Basis and adds only the artist keys: no old lower-growth key or unassigned remainder is automatically applied. "
            "Anterior pelvis/low torso, the tibial front and anatomical feather zones retain a measured LEGACY UNASSIGNED remainder. Four fields plus that remainder recover the old lower delta; all four controls at one deliberately differ from old full-lower growth there. The receipt reports its magnitude and support.\n\n"
            "The unchanged `_rig.source_document` filters noncanonical keys. The study adapter reads the actual Blender key-block coordinates and appends their deltas after that export; roundtrip coordinate hashes are checked. "
            "The existing production loader/evaluator ignores these artist keys. This does not establish canonical independent-growth support, regional growth bands, garments, normal treatment across a full growth space, multidimensional acceptance or live rendering.\n\n"
            "The four named PNGs show the actual exported lower-body skin, cropped for inspection. Columns are FRONT 0, FRONT 1, REAR 0, REAR 1; only that image's named artist control changes. The camera/material/lighting stay fixed. They are Blender authoring comparisons, not in-game renders or art approval.\n\n"
            "Regenerate from the pinned script/dependency revisions with the documented `--body-sha256` argument and an empty declared output location. Results are never overwritten. No `.blend` file or generated mesh service is a source.\n")
    print(json.dumps(receipt, indent=2, sort_keys=True), flush=True)
    return study


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--body-sha256", required=True)
    parser.add_argument("--out", type=Path, default=OUT)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    build(args.body_sha256, args.out)


if __name__ == "__main__":
    main()
