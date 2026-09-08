"""Render the actual v2 artist-muscle GLB; never author or export a body.

Four 1600x3450 comparisons contain matched minimum/maximum rows at front
three-quarter, true side and rear three-quarter. Geometry, camera scale,
material and directional lighting are shared. Only the named artist key is
active. The offline gallery starts with the informative true-side row and
links the complete three-view image and the earlier rejected study.

    Blender -b --python tools/character/scripts/lower_muscle_compare.py -- \
        --source-sha256 <held-v2-GLB-sha256>

No source GLB, study.json, old result, package, app or contract is written.
All pictures are cropped Blender authoring evidence, not runtime captures.
"""
from __future__ import annotations

import argparse
import hashlib
import html
import json
import math
from numbers import Real
from pathlib import Path
import sys
import tempfile

import numpy as np

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tools/character/blender"))
import _rig

DIRECTORY = REPO / "design/authoring/2026-09-08-lower-muscles-v2"
SOURCE = DIRECTORY / "muscles.source.glb"
SOURCE_AUTHOR = "tools/character/blender/lower_muscle_sculpt.py"
SKILLS = ("quads", "hamstrings", "glutes", "calves")
ARTIST_KEYS = {skill: "artist_leg_" + skill for skill in SKILLS}
VIEW_ANGLES = (("front-three-quarter", "FRONT THREE-QUARTER", 45),
               ("true-side", "TRUE SIDE", 90),
               ("rear-three-quarter", "REAR THREE-QUARTER", 135))
WIDTH, ROW_HEIGHT = 1600, 1150
HEIGHT = ROW_HEIGHT * len(VIEW_ANGLES)
ORTHO_WIDTH_M = 1.92
ROW_SPACING_M = ORTHO_WIDTH_M * ROW_HEIGHT / WIDTH
BOTTOM_M = -.035
CROP_MAX_Y_M = 1.115
CAMERA_CENTRE_Y_M = BOTTOM_M + ORTHO_WIDTH_M * HEIGHT / WIDTH / 2
COLUMNS = (("minimum", 0.0, -.40), ("maximum", 1.0, .40))
OWNED_NAMES = tuple(skill + ".png" for skill in SKILLS) + ("views.json", "README.md", "index.html")
DEPENDENCIES = (
    "tools/character/scripts/lower_muscle_compare.py",
    "tools/character/blender/_rig.py",
    "tools/character/ironroad_character/contract.py",
    "tools/character/ironroad_character/gltf.py",
    "tools/character/ironroad_character/mathutil.py",
)
DESCRIPTIONS = {
    "quads": "Front-thigh volume. Compare its lower teardrop and anterior profile with the posterior fields.",
    "hamstrings": "Rear-thigh volume, below the gluteal region. The side row makes its vertical extent visible.",
    "glutes": "High posterior-pelvis volume. The side and rear-three-quarter rows expose rearward depth and paired domes.",
    "calves": "Posterior lower-leg volume below the knee. Thigh and glute controls remain at minimum.",
}


def sha256(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def _positions(value, label):
    points = np.asarray(value, dtype=np.float64)
    if points.ndim != 2 or points.shape[1] != 3 or len(points) == 0 or not np.all(np.isfinite(points)):
        raise ValueError(f"{label} must be finite nonempty (N,3) coordinates")
    return points


def metadata(document):
    payload = document.extras.get("ironroad", document.extras)
    return payload.get("authoring", {})


def validate_candidate(document):
    """Fail wrong-study or unusable render inputs; not production acceptance."""
    authoring = metadata(document)
    if authoring.get("script") != SOURCE_AUTHOR:
        raise ValueError("Comparison requires the new v2 sculpt, not the earlier partition study")
    if authoring.get("stage") != 2 or not authoring.get("experimental_lower_muscles"):
        raise ValueError("Source must explicitly identify experimental stage-two lower muscles")
    if any(authoring.get(flag) is not False for flag in ("art_approved", "in_game", "production_schema")):
        raise ValueError("Source must explicitly retain false approval/in-game/production flags")
    if len(document.primitives) != 1:
        raise ValueError("Comparison expects the single complete body primitive")
    p = document.primitives[0]
    basis = _positions(p.positions, "Basis")
    faces = np.asarray(p.indices)
    if faces.ndim != 2 or faces.shape[1] != 3 or not len(faces) or not np.issubdtype(faces.dtype, np.integer):
        raise ValueError("Source faces must be a nonempty integer (M,3) array")
    if faces.min() < 0 or faces.max() >= len(basis):
        raise ValueError("Source face index is outside Basis")
    if p.region is None or np.asarray(p.region).shape != (len(basis),):
        raise ValueError("Source must carry its existing per-vertex regions")
    uv = np.asarray(p.texcoords)
    if uv.shape != (len(basis), 2) or not np.all(np.isfinite(uv)):
        raise ValueError("Source must carry finite matching per-vertex UVs")
    for name in ARTIST_KEYS.values():
        if name not in p.targets or _positions(p.targets[name], name).shape != basis.shape:
            raise ValueError(f"Missing or mismatched actual artist target {name}")
    if p.material not in document.materials:
        raise ValueError("Source material is missing")
    material = document.materials[p.material]
    texture = material.get("baseColorTexture")
    if not isinstance(texture, bytes) or not texture.startswith(b"\x89PNG\r\n\x1a\n"):
        raise ValueError("Source must carry its actual PNG base-colour texture")
    if material.get("normalTexture") is not None or material.get("metallicRoughnessTexture") is not None:
        raise ValueError("This bounded renderer does not support additional PBR texture slots")
    return p


def isolated_positions(primitive, skill, weight):
    """Basis + weight*one actual artist target; never legacy lower or residual."""
    if skill not in ARTIST_KEYS:
        raise ValueError("Unknown canonical muscle ID")
    if isinstance(weight, (bool, np.bool_)) or not isinstance(weight, Real) or not np.isfinite(weight) or not 0 <= weight <= 1:
        raise ValueError("Artist weight must be finite in [0,1]")
    basis = _positions(primitive.positions, "Basis")
    name = ARTIST_KEYS[skill]
    if name not in primitive.targets:
        raise ValueError(f"Missing actual artist target {name}")
    delta = _positions(primitive.targets[name], name)
    if delta.shape != basis.shape:
        raise ValueError("Artist target vertex count differs from Basis")
    return basis + float(weight) * delta


def orient(points, yaw_degrees, x_offset=0.0, y_offset=0.0):
    """Rigid proper rotation about canonical +Y, then layout translation.

    In particular 90 degrees is a true side view. No per-panel fitting,
    nonuniform scaling, depth multiplication or silhouette adjustment exists.
    """
    points = _positions(points, "Panel positions")
    theta = math.radians(yaw_degrees)
    c, s = math.cos(theta), math.sin(theta)
    rotation = np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])
    return points @ rotation.T + [x_offset, y_offset, 0]


def panel_specs(skill):
    if skill not in SKILLS:
        raise ValueError("Unknown canonical muscle ID")
    return [{
        "view": view, "label": label, "yaw_degrees": angle,
        "state": state, "weight": weight,
        "x_offset_m": x, "y_offset_m": (len(VIEW_ANGLES) - row - 1) * ROW_SPACING_M,
        "artist_weights": {ARTIST_KEYS[name]: weight if name == skill else 0.0 for name in SKILLS},
        "legacy_keys_active": False,
        "row_pixels": [row * ROW_HEIGHT, (row + 1) * ROW_HEIGHT],
    } for row, (view, label, angle) in enumerate(VIEW_ANGLES) for state, weight, x in COLUMNS]


def visible_faces(primitive):
    """Fixed rest-space crop shared by every control and state."""
    region_ids = [_rig.contract.region_index(name) for name in (
        "torso_lower", "pelvis", "thigh_L", "thigh_R", "shin_L", "shin_R", "foot_L", "foot_R")]
    faces = np.asarray(primitive.indices)
    mask = np.all(np.isin(primitive.region[faces], region_ids), axis=1)
    mask &= np.all(primitive.positions[faces, 1] <= CROP_MAX_Y_M, axis=1)
    if not np.any(mask):
        raise ValueError("Source contains no lower-body skin for the fixed crop")
    return faces[mask].copy()


def checked_panel_bounds(vertices, faces, panel):
    """Reject silently clipped skin; never fit the camera around a target."""
    visible = vertices[np.unique(faces)]
    low, high = visible.min(axis=0), visible.max(axis=0)
    left, right = (-ORTHO_WIDTH_M / 2, 0) if panel["state"] == "minimum" else (0, ORTHO_WIDTH_M / 2)
    bottom = BOTTOM_M + panel["y_offset_m"]
    top = bottom + ROW_SPACING_M
    if low[0] < left or high[0] > right or low[1] < bottom or high[1] > top:
        raise ValueError("Actual visible skin leaves its fixed-scale panel; do not crop or refit it silently")
    return [low.tolist(), high.tolist()]


def input_hashes(source):
    return {**{path: sha256(REPO / path) for path in DEPENDENCIES},
            str(Path(source).relative_to(REPO)): sha256(source)}


def checked_paths(source, directory):
    source, directory = Path(source), Path(directory)
    if source.resolve() != SOURCE.resolve() or source.is_symlink():
        raise ValueError("Only the declared v2 sculpt source may be rendered")
    if directory.resolve() != DIRECTORY.resolve() or directory.is_symlink():
        raise ValueError("Only the declared v2 comparison directory may be written")
    if not source.is_file():
        raise ValueError("The held v2 source must exist before rendering")
    for path in (source, directory):
        for parent in path.absolute().parents:
            if parent == REPO:
                break
            if parent.is_symlink():
                raise ValueError("Comparison paths must not traverse symlinks")
    for name in OWNED_NAMES:
        destination = directory / name
        if destination.exists() or destination.is_symlink():
            raise ValueError(f"Existing comparison output must not be overwritten: {name}")
    return source.resolve(), directory.resolve()


def gallery_html():
    figures = []
    for skill in SKILLS:
        figures.append(f'''<figure id="{skill}">
  <h2>{skill.capitalize()}</h2>
  <p>{html.escape(DESCRIPTIONS[skill])}</p>
  <a class="side-crop" href="{skill}.png" aria-label="Open all three full-size {skill} comparisons">
    <img src="{skill}.png" width="{WIDTH}" height="{HEIGHT}" alt="Actual v2 {skill} shape: true-side minimum on the left, isolated maximum on the right. Full image also includes front and rear three-quarter views.">
  </a>
  <figcaption>True-side preview. <a href="{skill}.png">Open all three matched views at full size</a>: front three-quarter, true side, rear three-quarter.</figcaption>
</figure>''')
    nav = "".join(f'<a href="#{skill}">{skill.capitalize()}</a>' for skill in SKILLS)
    return '''<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="dark"><title>Ironroad — separate muscle shapes, v2</title>
<style>
:root{color-scheme:dark;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif;background:#11191b;color:#eeeae0}
*{box-sizing:border-box}body{margin:0;padding:24px}main{max-width:1240px;margin:auto}header{max-width:920px}
h1{font-size:clamp(28px,5vw,44px);line-height:1.1;margin:12px 0}h2{font-size:27px;margin:0}
p,figcaption{line-height:1.55;color:#bfc9c6}.badge{display:inline-block;color:#e7c285;border:1px solid #756345;padding:7px 10px;border-radius:6px;font-size:13px}
nav{display:flex;gap:10px;flex-wrap:wrap;margin:18px 0 26px}a{color:#e7c285;text-underline-offset:3px}
nav a{padding:12px 18px;border:1px solid #506165;border-radius:8px;text-decoration:none;min-height:46px}
a:focus-visible{outline:3px solid #e7c285;outline-offset:4px}figure{margin:0 0 36px;scroll-margin-top:15px}
.side-crop{display:block;width:100%;aspect-ratio:1600/1150;overflow:hidden;border:1px solid #465052;border-radius:10px;background:#3d4549}
.side-crop img{display:block;width:100%;height:auto;transform:translateY(-33.3333333333%)}
figcaption{margin-top:10px;font-size:14px}footer{border-top:1px solid #344145;margin-top:26px;padding-top:15px;font-size:14px}
@media(max-width:600px){body{padding:18px 12px}}
</style></head><body><main>
<header><span class="badge">V2 sculpt / actual Blender mesh / not in-game or approved</span>
<h1>Compare the shape in profile.</h1>
<p><strong>Left: minimum. Right: isolated maximum.</strong> Every other muscle and the old whole-leg growth stay off. The camera scale, material and lighting are unchanged between states.</p>
<p>The new pictures start with true-side views, where anterior thigh, posterior thigh and higher glute depth can be compared. Each full image has three paired rows at the same scale. Minimum/maximum are shape weights 0/1, not skill levels 0/1.</p>
<nav aria-label="Choose a muscle">''' + nav + "</nav></header>\n" + "\n".join(figures) + '''
<footer><p>This is an unapproved source-sculpt comparison, not a production schema, garment-fit test, animated acceptance result or game capture. No synthetic slider or runtime demonstration is shown.</p>
<p><a href="views.json">Rendered source and image hashes</a> · <a href="README.md">Comparison notes</a> · <a href="study.json">Sculpt source receipt</a></p>
<p>History: <a href="../2026-09-08-lower-muscles/index.html">earlier partition study — rejected for similar-looking muscle shapes</a>. It has not been overwritten.</p>
</footer></main></body></html>
'''


def render_images(document, directory):
    import bpy
    from mathutils import Vector

    p = validate_candidate(document)
    faces = visible_faces(p)
    bounds = {}
    for skill in SKILLS:
        bounds[skill] = []
        for panel in panel_specs(skill):
            vertices = orient(isolated_positions(p, skill, panel["weight"]), panel["yaw_degrees"],
                              panel["x_offset_m"], panel["y_offset_m"])
            bounds[skill].append(checked_panel_bounds(vertices, faces, panel))
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples, scene.cycles.seed = 16, 0
    scene.cycles.use_denoising = True
    scene.render.resolution_x, scene.render.resolution_y = WIDTH, HEIGHT
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.view_settings.view_transform = "AgX"
    scene.world = bpy.data.worlds.new("fixed_comparison_environment")
    scene.world.use_nodes = True
    scene.world.node_tree.nodes["Background"].inputs[0].default_value = (.14, .16, .18, 1)
    scene.world.node_tree.nodes["Background"].inputs[1].default_value = .5
    camera_data = bpy.data.cameras.new("fixed_scale_camera")
    camera = bpy.data.objects.new("fixed_scale_camera", camera_data)
    scene.collection.objects.link(camera)
    camera.location = (0, -5, CAMERA_CENTRE_Y_M)
    camera.rotation_euler = (Vector((0, 0, CAMERA_CENTRE_Y_M)) - camera.location).to_track_quat("-Z", "Y").to_euler()
    camera_data.type, camera_data.sensor_fit, camera_data.ortho_scale = "ORTHO", "HORIZONTAL", ORTHO_WIDTH_M
    scene.camera = camera
    actual_frame = np.asarray([corner[:] for corner in camera_data.view_frame(scene=scene)])
    actual_frame_width, actual_frame_height = np.ptp(actual_frame[:, 0]), np.ptp(actual_frame[:, 1])
    if not np.allclose([actual_frame_width, actual_frame_height],
                       [ORTHO_WIDTH_M, ORTHO_WIDTH_M * HEIGHT / WIDTH], rtol=0, atol=1e-6):
        raise ValueError("Actual Blender camera extent does not match the fixed three-row projection")
    # Directional lights are invariant to panel translation. All six panels
    # therefore receive the same incoming light, unlike nearby area lights.
    for name, direction, energy, colour in (
        ("directional_key", (-3, -4, 5), 2.0, (1, .92, .84)),
        ("directional_fill", (3, -2, 1), .45, (.78, .86, 1))):
        data = bpy.data.lights.new(name, "SUN")
        data.energy, data.angle, data.color = energy, .12, colour
        light = bpy.data.objects.new(name, data)
        scene.collection.objects.link(light)
        light.rotation_euler = (-Vector(direction)).to_track_quat("-Z", "Y").to_euler()

    label_material = bpy.data.materials.new("comparison_labels")
    label_material.use_nodes = True
    nodes = label_material.node_tree.nodes
    nodes.clear()
    emission, output = nodes.new("ShaderNodeEmission"), nodes.new("ShaderNodeOutputMaterial")
    emission.inputs["Color"].default_value = (.82, .79, .69, 1)
    label_material.node_tree.links.new(emission.outputs[0], output.inputs["Surface"])

    def label(name, text, x, y, size):
        data = bpy.data.curves.new(name, "FONT")
        data.body, data.align_x, data.size = text, "CENTER", size
        obj = bpy.data.objects.new(name, data)
        scene.collection.objects.link(obj)
        obj.location, obj.rotation_euler = (x, -.27, y), (math.pi / 2, 0, 0)
        data.materials.append(label_material)
        return data

    row_titles = []
    for row, (_view, title, _yaw) in enumerate(VIEW_ANGLES):
        height = (len(VIEW_ANGLES) - row - 1) * ROW_SPACING_M
        row_titles.append(label("row_title", title, 0, height + 1.275, .038))
        for state, _weight, x in COLUMNS:
            label(state, state.upper() + (" / 0" if state == "minimum" else " / 1"), x, height + 1.175, .031)
        label("authoring_limit", "V2 SOURCE SCULPT / NOT IN-GAME / NOT APPROVED / OLD GROWTH OFF", 0, height - .020, .021)

    preview_rows = []
    with tempfile.TemporaryDirectory(prefix="ironroad-muscle-comparison-texture-") as scratch:
        entry = document.materials[p.material]
        palette = Path(scratch) / "actual_source_palette.png"
        palette.write_bytes(entry["baseColorTexture"])
        material = bpy.data.materials.new("actual_source_material")
        material.use_nodes = True
        bsdf = material.node_tree.nodes.get("Principled BSDF")
        bsdf.inputs["Roughness"].default_value = entry["roughnessFactor"]
        bsdf.inputs["Metallic"].default_value = entry["metallicFactor"]
        texture = material.node_tree.nodes.new("ShaderNodeTexImage")
        texture.image = bpy.data.images.load(str(palette))
        multiply = material.node_tree.nodes.new("ShaderNodeMixRGB")
        multiply.blend_type = "MULTIPLY"
        multiply.inputs[0].default_value = 1
        multiply.inputs[2].default_value = entry["baseColorFactor"]
        material.node_tree.links.new(texture.outputs["Color"], multiply.inputs[1])
        material.node_tree.links.new(multiply.outputs[0], bsdf.inputs["Base Color"])
        meshes = []
        for panel in panel_specs(SKILLS[0]):
            mesh = bpy.data.meshes.new(panel["view"] + panel["state"])
            mesh.from_pydata([_rig.to_blender(v) for v in p.positions], [], faces.tolist())
            mesh.update()
            obj = bpy.data.objects.new(mesh.name, mesh)
            scene.collection.objects.link(obj)
            mesh.materials.append(material)
            uv = mesh.uv_layers.new(name="unchanged_source_uv")
            for loop in mesh.loops:
                u, v = p.texcoords[loop.vertex_index]
                uv.data[loop.index].uv = (float(u), float(1 - v))
            for polygon in mesh.polygons:
                polygon.use_smooth = True
            meshes.append(mesh)
        for skill in SKILLS:
            for row, (_view, title, _yaw) in enumerate(VIEW_ANGLES):
                row_titles[row].body = skill.upper() + " / " + title
            panels = panel_specs(skill)
            for mesh, panel in zip(meshes, panels):
                vertices = orient(isolated_positions(p, skill, panel["weight"]), panel["yaw_degrees"],
                                  panel["x_offset_m"], panel["y_offset_m"])
                mesh.vertices.foreach_set("co", np.asarray([_rig.to_blender(v) for v in vertices]).ravel())
                mesh.update()
            destination = directory / (skill + ".png")
            scene.render.filepath = str(destination)
            bpy.ops.render.render(write_still=True)
            preview_rows.append({"path": destination.name, "sha256": sha256(destination), "skill": skill,
                "width": WIDTH, "height": HEIGHT, "panels": panels,
                "visible_bounds_m": bounds[skill],
                "actual_exported_mesh": True, "cropped_lower_body": True,
                "gallery_preview_row": "true-side", "in_game": False, "art_approved": False})
    environment = {
        "blender_version": bpy.app.version_string, "blender_version_tuple": list(bpy.app.version),
        "engine": scene.render.engine, "samples": scene.cycles.samples, "seed": scene.cycles.seed,
        "denoising": scene.cycles.use_denoising, "cycles_device": scene.cycles.device,
        "output_width": scene.render.resolution_x, "output_height": scene.render.resolution_y,
        "resolution_percentage": scene.render.resolution_percentage,
        "pixel_aspect": [scene.render.pixel_aspect_x, scene.render.pixel_aspect_y],
        "colour_view_transform": scene.view_settings.view_transform,
        "actual_camera_width_m": float(actual_frame_width), "actual_camera_height_m": float(actual_frame_height),
    }
    return preview_rows, environment


def build(source, expected_sha256, directory):
    source, directory = checked_paths(source, directory)
    before = input_hashes(source)
    if sha256(source) != expected_sha256:
        raise ValueError("v2 source does not match the explicitly held SHA-256")
    document = _rig.gltf.read_glb(source)
    validate_candidate(document)
    previews, environment = render_images(document, directory)
    if input_hashes(source) != before:
        raise ValueError("Source or renderer dependencies changed; incomplete comparisons, no gallery written")
    receipt = {
        "schema": "ironroad_authoring_comparison_v1", "stage": 2,
        "source": str(source.relative_to(REPO)), "source_sha256": expected_sha256,
        "renderer": DEPENDENCIES[0], "renderer_sha256": before[DEPENDENCIES[0]], "inputs": before,
        "art_approved": False, "in_game": False, "production_schema": False,
        "garment_conformance": False, "multidimensional_acceptance": False,
        "source_authoring": metadata(document),
        "camera": {"projection": "orthographic", "sensor_fit": "HORIZONTAL",
            "horizontal_width_m": ORTHO_WIDTH_M, "pixels_per_metre": WIDTH / ORTHO_WIDTH_M,
            "per_panel_fit": False, "nonuniform_scale": False, "view_angles_degrees": [angle for _view, _label, angle in VIEW_ANGLES]},
        "lighting": "Identical translation-invariant directional key/fill and world background for every panel; actual source material and UVs.",
        "legacy_growth_active": False, "previews": previews,
        "render_environment": environment,
        "history": "../2026-09-08-lower-muscles/index.html",
    }
    for name, content in (
        ("views.json", json.dumps(receipt, indent=2, sort_keys=True) + "\n"),
        ("index.html", gallery_html()),
        ("README.md", "# Lower-muscle sculpt v2: comparison views\n\n"
            "Unapproved Blender source-sculpt views, not a production schema, game capture, garment check or multidimensional/posed acceptance.\n\n"
            "Open `index.html` offline. It immediately shows each muscle's true-side row from the new images; click to inspect all three rows at full size. Rows are front three-quarter (45 degrees), true side (90 degrees), rear three-quarter (135 degrees). Minimum (left) is weight 0; maximum (right) is weight 1 on only the named artist key. These are not skill levels 0/1.\n\n"
            "The renderer loads `muscles.source.glb`, never exports a new body, and applies Basis plus one actual artist delta. No legacy ir_mass_lower key or residual is added. Each state uses a rigid rotation/translation, the same fixed orthographic pixels per metre, source material/UVs and directional lighting; there is no fitted camera or exaggerated depth. The lower-body crop is selected once from rest faces and is identical for every state.\n\n"
            "`views.json` pins the source, renderer, dependencies and every PNG. `study.json` belongs to the separate anatomy author. The earlier partition study remains linked as rejected history; its source, images and receipts are unchanged.\n\n"
            "Regenerate with `Blender -b --python tools/character/scripts/lower_muscle_compare.py -- --source-sha256 <held-v2-GLB-hash>`. The renderer refuses existing comparison outputs; it never writes or overwrites the sculpt source or its receipt.\n"),
    ):
        with (directory / name).open("x") as stream:
            stream.write(content)
    print(json.dumps({"source": receipt["source"], "source_sha256": expected_sha256,
                      "renderer_sha256": receipt["renderer_sha256"], "images": [row["path"] for row in previews]}, indent=2), flush=True)
    return receipt


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=SOURCE)
    parser.add_argument("--source-sha256", required=True)
    parser.add_argument("--out-dir", type=Path, default=DIRECTORY)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    build(args.source, args.source_sha256, args.out_dir)


if __name__ == "__main__":
    main()
