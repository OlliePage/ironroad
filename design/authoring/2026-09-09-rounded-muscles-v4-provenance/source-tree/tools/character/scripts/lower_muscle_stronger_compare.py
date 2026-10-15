"""Actual v2-max versus stronger v3 source weights; never export a body.

Q/H/G images compare v2 weight 1, v3 weight .75 and v3 weight 1 at fixed side
and rear-three-quarter scale. The map-size ensemble uses all three stronger
controls together, with calves fixed at 1 throughout. It is a neutral-clay,
elevated-rear 100pt size proxy, NOT the approved live camera or clothing fit.

    Blender -b --python tools/character/scripts/lower_muscle_stronger_compare.py -- \
        --v3-sha256 <held-v3-source-sha256>

Every earlier source, renderer, receipt and test is preserved. Only new v3
comparison PNGs/index/README/views.json are written, never source/study.json.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
from pathlib import Path
import sys

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
import lower_muscle_compare as prior

REPO, _rig = prior.REPO, prior._rig
DIRECTORY = REPO / "design/authoring/2026-09-09-lower-muscles-v3"
V2_SOURCE = REPO / "design/authoring/2026-09-08-lower-muscles-v2/muscles.source.glb"
V3_SOURCE = DIRECTORY / "muscles.source.glb"
V2_SHA256 = "604af3c27971faddae96e0f7abecacfa3c0de250a33acf60aa9b8706a10c02a5"
V3_AUTHOR = "tools/character/blender/lower_muscle_sculpt_v3.py"
MUSCLES = ("quads", "hamstrings", "glutes")
RENDER_ORDER = ("glutes", "quads", "hamstrings")
KEYS = prior.ARTIST_KEYS
STATES = (("v2-max", "CURRENT / 1x", 1.), ("v3-075", "STRONGER / 1.5x", .75), ("v3-max", "STRONGER / 2x", 1.))
VIEWS = (("true-side", "TRUE SIDE", 90), ("rear-three-quarter", "REAR THREE-QUARTER", 135))
PROFILE_WIDTH, PROFILE_ROW_HEIGHT = 1600, 1100
PROFILE_HEIGHT = len(VIEWS) * PROFILE_ROW_HEIGHT
PROFILE_WORLD_WIDTH_M = 2.05
PROFILE_ROW_M = PROFILE_WORLD_WIDTH_M * PROFILE_ROW_HEIGHT / PROFILE_WIDTH
PROFILE_BOTTOM_M = -.04
PROFILE_X = (-.65, 0., .65)
MAP_REFERENCE_HEIGHT_PT = 100
MAP_CSS_WIDTH, MAP_CSS_HEIGHT, MAP_DENSITY = 402, 210, 3
MAP_YAW_DEGREES, MAP_ELEVATION_DEGREES = 160, 20
CLAY = (.43, .38, .30, 1.)
OWNED_NAMES = tuple(name + ".png" for name in MUSCLES) + ("map-scale.png", "map-scale.json", "index.html", "README.md", "views.json")
DEPENDENCIES = (
    "tools/character/scripts/lower_muscle_stronger_compare.py",
    "tools/character/scripts/lower_muscle_compare.py",
    "tools/character/blender/_rig.py",
    "tools/character/ironroad_character/contract.py",
    "tools/character/ironroad_character/gltf.py",
    "tools/character/ironroad_character/mathutil.py",
    "docs/art/visual-standard.md", "design/style/approved-visuals.json", "design/style/map-framing.png",
)


def controls(state, subject):
    if state not in {row[0] for row in STATES} or subject not in (*MUSCLES, "ensemble"):
        raise ValueError("Unknown comparison state or subject")
    weight = next(row[2] for row in STATES if row[0] == state)
    result = dict.fromkeys(prior.SKILLS, 0.)
    if subject == "ensemble":
        result.update({name: weight for name in MUSCLES})
        result["calves"] = 1.  # unchanged calf, never .75 in the middle column
    else:
        result[subject] = weight
    return result


def shaped(reference, candidate, state, subject):
    """Use the selected GLB's real deltas and exact control weights only."""
    doc = reference if state == "v2-max" else candidate
    p = doc.primitives[0]
    result = prior._positions(p.positions, "Basis").copy()
    for muscle, weight in controls(state, subject).items():
        if weight:
            result += weight * prior._positions(p.targets[KEYS[muscle]], KEYS[muscle])
    return result


def validate_sources(reference, candidate):
    """Require the same carrier, legacy shapes and unchanged calf field."""
    prior.validate_candidate(reference)
    author = prior.metadata(candidate)
    if author.get("script") != V3_AUTHOR or author.get("stage") != 2 or author.get("experimental_lower_muscles") is not True:
        raise ValueError("Candidate must identify the new experimental v3 sculpt")
    if any(author.get(key) is not False for key in ("art_approved", "in_game", "production_schema")):
        raise ValueError("Candidate must keep explicit false approval/production flags")
    if len(candidate.primitives) != 1:
        raise ValueError("Candidate must retain one complete body primitive")
    a, b = reference.primitives[0], candidate.primitives[0]
    for name in ("positions", "indices", "normals", "texcoords", "joints", "weights", "region"):
        if not np.array_equal(getattr(a, name), getattr(b, name)):
            raise ValueError(f"Comparison carrier changed: {name}")
    for name in ("names", "parents", "rest_positions", "rest_rotations"):
        if not np.array_equal(getattr(reference.skeleton, name), getattr(candidate.skeleton, name)):
            raise ValueError(f"Comparison rig changed: {name}")
    if set(a.targets) != set(b.targets):
        raise ValueError("Candidate target schema differs from reference")
    for name in a.targets:
        target = prior._positions(b.targets[name], name)
        if target.shape != a.positions.shape:
            raise ValueError(f"Target does not match the carrier: {name}")
        if name not in {KEYS[muscle] for muscle in MUSCLES}:
            if np.asarray(a.targets[name], dtype="<f4").tobytes() != np.asarray(target, dtype="<f4").tobytes():
                raise ValueError(f"Unchanged calf/legacy field changed: {name}")
    return a, b


def field_metrics(reference, candidate):
    a, b = reference.primitives[0], candidate.primitives[0]
    rows = {}
    for muscle in MUSCLES:
        old, new = np.asarray(a.targets[KEYS[muscle]]), np.asarray(b.targets[KEYS[muscle]])
        before, after = float(np.linalg.norm(old, axis=1).max()), float(np.linalg.norm(new, axis=1).max())
        if before <= 0:
            raise ValueError("Reference must contain nonzero actual muscle fields")
        ratio = after / before
        rows[muscle] = {"v2_peak_m": before, "v3_peak_m": after,
            "v3_weight075_peak_ratio": .75 * ratio, "v3_weight1_peak_ratio": ratio,
            "pointwise_uniform_scaling": bool(np.allclose(new, old * ratio, rtol=0, atol=2e-7))}
    return {"muscles": rows, "glute_contour_changed": not rows["glutes"]["pointwise_uniform_scaling"],
            "ratio_labels_are_nominal_peak_targets_not_pointwise_promises": True, "calf_weight_fixed_at_one_in_ensemble": True}


def profile_panels(subject):
    return [{"view": view, "yaw_degrees": angle, "state": state,
             "source_version": "v2" if state == "v2-max" else "v3", "controls": controls(state, subject),
             "x_offset_m": PROFILE_X[column], "y_offset_m": (len(VIEWS) - row - 1) * PROFILE_ROW_M,
             "row_pixels": [row * PROFILE_ROW_HEIGHT, (row + 1) * PROFILE_ROW_HEIGHT]}
            for row, (view, _label, angle) in enumerate(VIEWS) for column, (state, _title, _weight) in enumerate(STATES)]


def map_projection_y(points):
    points = prior._positions(points, "Map points")
    elevation = math.radians(MAP_ELEVATION_DEGREES)
    return points[:, 1] * math.cos(elevation) - points[:, 2] * math.sin(elevation)


def map_camera(reference):
    """Calibrate ONCE from unchanged v2 Basis at the fixed elevated rear view.

    The standard specifies 96--100pt, not one frozen live-camera constant.
    We deliberately choose its upper bound: 100 CSS pixels represent 100pt,
    with 300 raster pixels at 3x. This is not a perspective-game-camera match.
    """
    vertices = prior.orient(reference.primitives[0].positions, MAP_YAW_DEGREES)
    projected = map_projection_y(vertices)
    low, high = float(projected.min()), float(projected.max())
    span = high - low
    width_m = span * MAP_CSS_WIDTH / MAP_REFERENCE_HEIGHT_PT
    centre = (low + high) / 2
    return {"projection": "orthographic_size_proxy_not_live_perspective_camera",
        "yaw_degrees": MAP_YAW_DEGREES, "elevation_degrees": MAP_ELEVATION_DEGREES,
        "horizontal_width_m": width_m, "reference_projected_height_m": span,
        "projected_centre_m": centre, "target_y_m": centre / math.cos(math.radians(MAP_ELEVATION_DEGREES)),
        "chosen_reference_height_pt": MAP_REFERENCE_HEIGHT_PT,
        "css_canvas": [MAP_CSS_WIDTH, MAP_CSS_HEIGHT], "raster_density": MAP_DENSITY,
        "document_reference_canvas_pt": [402, 874], "document_hero_height_range_pt": [96, 100],
        "css_px_per_reference_pt": 1, "per_panel_fit": False,
        "reference": "docs/art/visual-standard.md#what-is-approved",
        "pose": "unchanged canonical rest/bind pose; no animation or pose override"}


def map_panels(reference, candidate):
    camera = map_camera(reference)
    panels = []
    for index, (state, _label, _weight) in enumerate(STATES):
        x = (index - 1) * camera["horizontal_width_m"] / 3
        vertices = prior.orient(shaped(reference, candidate, state, "ensemble"), MAP_YAW_DEGREES, x)
        height = float(np.ptp(map_projection_y(vertices))) * MAP_CSS_WIDTH / camera["horizontal_width_m"]
        if not math.isclose(height, MAP_REFERENCE_HEIGHT_PT, abs_tol=1e-5):
            raise ValueError("Source changed projected stature; do not refit map comparison per state")
        panels.append({"state": state, "source_version": "v2" if state == "v2-max" else "v3",
            "controls": controls(state, "ensemble"), "x_offset_m": x,
            "projected_hero_height_css_px": height, "projected_hero_height_raster_px": height * MAP_DENSITY})
    return camera, panels


def input_hashes():
    paths = [*DEPENDENCIES, str(V2_SOURCE.relative_to(REPO)), str(V3_SOURCE.relative_to(REPO))]
    return {path: prior.sha256(REPO / path) for path in paths}


def check_outputs(directory):
    directory = Path(directory)
    if directory.resolve() != DIRECTORY.resolve() or directory.is_symlink():
        raise ValueError("Only the new declared v3 comparison directory may be written")
    for name in OWNED_NAMES:
        path = directory / name
        if path.exists() or path.is_symlink():
            raise ValueError(f"Existing comparison output must not be overwritten: {name}")
    return directory.resolve()


def _scene(width, height, world_width, target_y, elevation):
    import bpy
    from mathutils import Vector

    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples, scene.cycles.seed, scene.cycles.use_denoising = 16, 0, True
    scene.render.resolution_x, scene.render.resolution_y, scene.render.resolution_percentage = width, height, 100
    scene.render.image_settings.file_format = "PNG"
    scene.view_settings.view_transform = "AgX"
    scene.world = bpy.data.worlds.new("fixed_neutral_study_world")
    scene.world.use_nodes = True
    scene.world.node_tree.nodes["Background"].inputs[0].default_value = (.14, .16, .18, 1)
    scene.world.node_tree.nodes["Background"].inputs[1].default_value = .5
    data = bpy.data.cameras.new("fixed_camera")
    camera = bpy.data.objects.new("fixed_camera", data)
    scene.collection.objects.link(camera)
    angle = math.radians(elevation)
    camera.location = _rig.to_blender((0, target_y + 5 * math.sin(angle), 5 * math.cos(angle)))
    target = Vector(_rig.to_blender((0, target_y, 0)))
    camera.rotation_euler = (target - camera.location).to_track_quat("-Z", "Y").to_euler()
    data.type, data.sensor_fit, data.ortho_scale = "ORTHO", "HORIZONTAL", world_width
    scene.camera = camera
    frame = np.asarray([corner[:] for corner in data.view_frame(scene=scene)])
    measured = [float(np.ptp(frame[:, 0])), float(np.ptp(frame[:, 1]))]
    if not np.allclose(measured, [world_width, world_width * height / width], rtol=0, atol=1e-6):
        raise ValueError("Blender projection extent differs from explicit fixed camera")
    for name, direction, energy, colour in (("key", (-3, -4, 5), 2., (1, .92, .84)), ("fill", (3, -2, 1), .45, (.78, .86, 1))):
        light_data = bpy.data.lights.new(name, "SUN")
        light_data.energy, light_data.angle, light_data.color = energy, .12, colour
        light = bpy.data.objects.new(name, light_data)
        scene.collection.objects.link(light)
        light.rotation_euler = (-Vector(direction)).to_track_quat("-Z", "Y").to_euler()
    clay = bpy.data.materials.new("untextured_neutral_clay_not_production_material")
    clay.use_nodes = True
    bsdf = clay.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = CLAY
    bsdf.inputs["Roughness"].default_value = .8
    bsdf.inputs["Metallic"].default_value = 0
    ink = bpy.data.materials.new("comparison_labels")
    ink.use_nodes = True
    nodes = ink.node_tree.nodes
    nodes.clear()
    emission, output = nodes.new("ShaderNodeEmission"), nodes.new("ShaderNodeOutputMaterial")
    emission.inputs["Color"].default_value = (.82, .79, .69, 1)
    ink.node_tree.links.new(emission.outputs[0], output.inputs["Surface"])
    environment = {"blender_version": bpy.app.version_string, "engine": scene.render.engine,
        "samples": scene.cycles.samples, "seed": scene.cycles.seed, "denoising": scene.cycles.use_denoising,
        "cycles_device": scene.cycles.device, "output_width": width, "output_height": height,
        "resolution_percentage": scene.render.resolution_percentage,
        "pixel_aspect": [scene.render.pixel_aspect_x, scene.render.pixel_aspect_y],
        "colour_view_transform": scene.view_settings.view_transform, "actual_camera_extent_m": measured}
    return scene, camera, target, clay, ink, environment


def _mesh(name, positions, faces, material):
    import bpy

    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([_rig.to_blender(v) for v in positions], [], np.asarray(faces).tolist())
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    mesh.materials.append(material)
    for polygon in mesh.polygons:
        polygon.use_smooth = True
    return mesh


def _label(camera, target, material, text, x, projected_y, size):
    import bpy
    from mathutils import Vector

    data = bpy.data.curves.new("comparison_label", "FONT")
    data.body, data.align_x, data.size = text, "CENTER", size
    obj = bpy.data.objects.new("comparison_label", data)
    bpy.context.scene.collection.objects.link(obj)
    obj.location = target + camera.rotation_euler.to_quaternion() @ Vector((x, projected_y, .6))
    obj.rotation_euler = camera.rotation_euler
    data.materials.append(material)
    return data


def render_map(reference, candidate, directory):
    import bpy

    camera_spec, panels = map_panels(reference, candidate)
    width, height = MAP_CSS_WIDTH * MAP_DENSITY, MAP_CSS_HEIGHT * MAP_DENSITY
    scene, camera, target, clay, ink, environment = _scene(width, height, camera_spec["horizontal_width_m"],
        camera_spec["target_y_m"], MAP_ELEVATION_DEGREES)
    metre_per_css_px = camera_spec["horizontal_width_m"] / MAP_CSS_WIDTH
    for panel, (_state, title, _weight) in zip(panels, STATES):
        vertices = prior.orient(shaped(reference, candidate, panel["state"], "ensemble"), MAP_YAW_DEGREES, panel["x_offset_m"])
        _mesh(panel["state"], vertices, reference.primitives[0].indices, clay)
        _label(camera, target, ink, title, panel["x_offset_m"], 65 * metre_per_css_px, 10 * metre_per_css_px)
    _label(camera, target, ink, "100pt / 402pt REFERENCE SIZE", 0, 88 * metre_per_css_px, 10 * metre_per_css_px)
    _label(camera, target, ink, "CLAY / NO KIT / SOURCE STUDY", 0, -76 * metre_per_css_px, 9 * metre_per_css_px)
    _label(camera, target, ink, "CALVES FIXED 1 / NOT A GAME CAMERA", 0, -92 * metre_per_css_px, 8 * metre_per_css_px)
    path = directory / "map-scale.png"
    scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)
    return {"path": path.name, "sha256": prior.sha256(path), "camera": camera_spec, "panels": panels,
        "render_environment": environment, "css_dimensions": [MAP_CSS_WIDTH, MAP_CSS_HEIGHT],
        "untextured": True, "production_clothing": False, "in_game": False,
        "readability_accepted": False, "actual_live_camera": False}


def render_profiles(reference, candidate, directory):
    import bpy

    centre_y = PROFILE_BOTTOM_M + PROFILE_WORLD_WIDTH_M * PROFILE_HEIGHT / PROFILE_WIDTH / 2
    scene, camera, target, clay, ink, environment = _scene(PROFILE_WIDTH, PROFILE_HEIGHT, PROFILE_WORLD_WIDTH_M, centre_y, 0)
    faces = prior.visible_faces(reference.primitives[0])
    titles = []
    for row, (_view, label, _angle) in enumerate(VIEWS):
        row_y = (len(VIEWS) - row - 1) * PROFILE_ROW_M
        titles.append(_label(camera, target, ink, label, 0, row_y + 1.285 - centre_y, .038))
        for x, (_state, title, _weight) in zip(PROFILE_X, STATES):
            _label(camera, target, ink, title, x, row_y + 1.175 - centre_y, .031)
        _label(camera, target, ink, "SOURCE SCULPT / UNAPPROVED / NOMINAL PEAK TARGETS, NOT UNIFORM SHAPE MULTIPLIERS", 0, row_y - .023 - centre_y, .018)
    meshes = [_mesh("comparison_panel", reference.primitives[0].positions, faces, clay) for _ in range(6)]
    rows = []
    for subject in RENDER_ORDER:
        for title, (_view, label, _angle) in zip(titles, VIEWS):
            title.body = subject.upper() + " / " + label
        panels = profile_panels(subject)
        bounds = []
        for mesh, panel in zip(meshes, panels):
            positions = prior.orient(shaped(reference, candidate, panel["state"], subject), panel["yaw_degrees"],
                                     panel["x_offset_m"], panel["y_offset_m"])
            visible = positions[np.unique(faces)]
            low, high = visible.min(axis=0), visible.max(axis=0)
            if low[0] < -PROFILE_WORLD_WIDTH_M / 2 or high[0] > PROFILE_WORLD_WIDTH_M / 2:
                raise ValueError("Source leaves fixed profile frame; never silently refit")
            if low[1] < PROFILE_BOTTOM_M + panel["y_offset_m"] or high[1] > PROFILE_BOTTOM_M + panel["y_offset_m"] + PROFILE_ROW_M:
                raise ValueError("Source leaves fixed profile row; never silently crop")
            bounds.append([low.tolist(), high.tolist()])
            mesh.vertices.foreach_set("co", np.asarray([_rig.to_blender(v) for v in positions]).ravel())
            mesh.update()
        path = directory / (subject + ".png")
        scene.render.filepath = str(path)
        bpy.ops.render.render(write_still=True)
        rows.append({"path": path.name, "sha256": prior.sha256(path), "subject": subject,
            "panels": panels, "visible_bounds_m": bounds, "render_environment": environment,
            "actual_source_geometry": True, "untextured": True, "in_game": False,
            "per_panel_fit": False, "depth_multiplier": False})
    return rows


def gallery_html():
    figures = "\n".join(f'''<figure id="{name}"><h2>{name.capitalize()}</h2><a href="{name}.png"><img src="{name}.png" width="1600" height="2200" alt="{name.capitalize()} actual-source comparison: current maximum, stronger 1.5x target, stronger 2x target; true-side and rear-three-quarter rows."></a></figure>''' for name in RENDER_ORDER)
    return '''<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><meta name="color-scheme" content="dark"><title>Ironroad — stronger leg growth v3</title>
<style>:root{color-scheme:dark;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif;background:#11191b;color:#eeeae0}*{box-sizing:border-box}body{margin:0;padding:24px}main{max-width:1240px;margin:auto}h1{font-size:clamp(28px,5vw,44px);line-height:1.1}p,figcaption{color:#c0c9c6;line-height:1.55}a{color:#e7c285;text-underline-offset:3px}.badge{color:#e7c285;border:1px solid #7c6846;padding:7px 10px;display:inline-block;border-radius:6px}nav{display:flex;gap:16px;flex-wrap:wrap;margin:22px 0}figure{margin:28px 0;scroll-margin-top:12px}figure img{display:block;width:100%;height:auto;border:1px solid #465052;border-radius:10px}.native-map-frame{overflow-x:auto}.native-map-frame img{display:block;width:402px;height:210px;max-width:none;border:0;outline:1px solid #465052}a:focus-visible{outline:3px solid #e7c285;outline-offset:4px}footer{border-top:1px solid #344145;padding-top:16px}@media(max-width:600px){body{padding:18px 12px}}</style></head><body><main>
<header><span class="badge">Stronger source study / neutral clay / not in-game</span><h1>Current maximum, then stronger.</h1>
<p>Left: <strong>current maximum / 1×</strong>. Middle: <strong>stronger / 1.5×</strong>. Right: <strong>stronger / 2×</strong>. These are actual source shapes at nominal peak-growth targets, not camera or thickness tricks. The glute contour is reshaped, so the labels do not promise uniform pointwise scaling.</p>
<details><summary>Exact source weights and contour note</summary><p>Current uses the v2 source at weight 1. The stronger columns use the v3 source at weights 0.75 and 1. The source controls are not multiplied again by the renderer. The render receipt records achieved peak ratios; the revised glute contour can differ locally from uniform 1.5× or 2× scaling.</p></details>
<h2>At the documented map reference size</h2><p>A 100 pt human on a 402 pt-wide reference canvas, shown here as 100 CSS pixels. The standard gives 96–100 pt; this chooses its upper bound. Fixed elevated rear view (yaw 160°, elevation 20°), unchanged rest pose. This orthographic size proxy is <strong>not the approved live perspective camera</strong>.</p>
<div class="native-map-frame"><img src="map-scale.png" width="402" height="210" alt="Three full-body untextured source figures at 100 point reference height: current maximum, stronger 1.5x target, stronger 2x target. Calves remain at weight 1 throughout."></div>
<p>The image above stays at native reference size; scroll horizontally on a narrow viewport. All Q/H/G controls change together; <strong>calves stay at 1 in every column</strong>. No production clothing is shown. Readability through kit is not proven.</p>
<nav aria-label="Open muscle comparisons"><a href="#quads">Quads</a><a href="#hamstrings">Hamstrings</a><a href="#glutes">Glutes</a><a href="views.json">Exact source weights and peaks</a></nav>
<p>Below: isolated controls at fixed large scale. Rows are true side, then rear three-quarter. Material and lighting are identical across each comparison.</p></header>''' + figures + '''
<footer><p>Unapproved source anatomy, untextured clay, no fitted production garments, live integration or full multidimensional acceptance. The stronger range must still be inspected and validated; this gallery is not a readability pass.</p><p><a href="README.md">Comparison notes</a> · <a href="views.json">Render receipt</a> · <a href="study.json">Anatomy receipt</a> · <a href="../2026-09-08-lower-muscles-v2/index.html">Unchanged v2 history</a></p></footer></main></body></html>'''


def build(v3_hash):
    directory = check_outputs(DIRECTORY)
    before = input_hashes()
    if prior.sha256(V2_SOURCE) != V2_SHA256 or prior.sha256(V3_SOURCE) != v3_hash:
        raise ValueError("Source files do not match the held v2/v3 SHA-256 pins")
    reference, candidate = _rig.gltf.read_glb(V2_SOURCE), _rig.gltf.read_glb(V3_SOURCE)
    validate_sources(reference, candidate)
    metrics = field_metrics(reference, candidate)
    map_image = render_map(reference, candidate, directory)
    if input_hashes() != before:
        raise ValueError("Input changed during first render; no map receipt written")
    with (directory / "map-scale.json").open("x") as stream:
        stream.write(json.dumps({"status": "map-size image complete; profile set not yet complete",
            "v2_source_sha256": V2_SHA256, "v3_source_sha256": v3_hash,
            "renderer_sha256": before[DEPENDENCIES[0]], "inputs": before,
            "actual_field_metrics": metrics, "map_size_proxy": map_image}, indent=2, sort_keys=True) + "\n")
    profile_images = render_profiles(reference, candidate, directory)
    if input_hashes() != before:
        raise ValueError("Input changed during render; no final gallery or receipt written")
    receipt = {"schema": "ironroad_stronger_muscle_authoring_comparison_v1", "stage": 2,
        "sources": {"v2": {"path": str(V2_SOURCE.relative_to(REPO)), "sha256": V2_SHA256},
                    "v3": {"path": str(V3_SOURCE.relative_to(REPO)), "sha256": v3_hash}},
        "renderer": DEPENDENCIES[0], "renderer_sha256": before[DEPENDENCIES[0]], "inputs": before,
        "actual_field_metrics": metrics, "map_size_proxy": map_image, "profiles": profile_images,
        "material": {"neutral_clay": True, "base_colour": list(CLAY), "untextured": True, "production_material": False},
        "shared_pose": "unchanged canonical rest/bind pose", "legacy_ir_growth_active": False,
        "art_approved": False, "readability_accepted": False, "in_game": False,
        "production_schema": False, "production_clothing": False, "clothing_readability_proven": False}
    outputs = {"index.html": gallery_html(), "views.json": json.dumps(receipt, indent=2, sort_keys=True) + "\n",
        "README.md": "# Stronger lower-muscle v3 comparison\n\n"
            "An unapproved source-shape study, not the game camera or a clothing/readability pass. Open index.html offline. All previous v2 files remain unchanged.\n\n"
            "The visible columns are CURRENT / 1x, STRONGER / 1.5x, and STRONGER / 2x. Profiles use exact v2 weight 1, v3 weight 0.75, and v3 weight 1, with the other controls off. Rows are true side and rear three-quarter at fixed scale. The nominal 1.5x/2x labels describe peak targets, not geometry multipliers; the new glute contour differs. views.json records achieved source peaks and exact weights.\n\n"
            "The full-body ensemble changes Q/H/G together but holds calf weight 1 in all columns. The approved visual standard describes 96–100 pt map humans on a 402 x 874 pt reference. We choose 100 pt, represented as 100 CSS pixels: a 300-raster-pixel hero at 3x in the 402 CSS pixel-wide image. Camera calibration uses v2 Basis once, with yaw 160 degrees / elevation 20 degrees and unchanged rest pose, then remains shared. It is an orthographic size proxy, not an approved perspective-camera capture.\n\n"
            "Every surface uses the same explicitly untextured neutral clay. There is no kit, fake clothing bulge, per-panel fitting, extra depth multiplier, new pose or runtime demonstration. The map-size image is intentionally not enlarged in the gallery.\n\n"
            "Reproduce with Blender -b --python tools/character/scripts/lower_muscle_stronger_compare.py -- --v3-sha256 <held-v3-hash>. Source, renderer, dependency and image hashes plus the actual Blender rendering environment are in views.json. map-scale.json is the separate first-image receipt and deliberately does not claim the full profile set. Existing outputs are refused; the renderer never writes source GLBs or the anatomy-owned study.json.\n"}
    for name, value in outputs.items():
        with (directory / name).open("x") as stream:
            stream.write(value)
    print(json.dumps({"v3_sha256": v3_hash, "renderer_sha256": receipt["renderer_sha256"],
                      "images": [map_image["path"], *(row["path"] for row in profile_images)]}, indent=2), flush=True)
    return receipt


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--v3-sha256", required=True)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    build(args.v3_sha256)


if __name__ == "__main__":
    main()
