"""Compare actual strongest v3/v4 sources; never sculpt or export a body.

The v4 author may round Basis and Q/H/G fields inside the announced lower
domain. This renderer validates and declares those differences, then uses
the actual exported positions with shared neutral clay, lighting and cameras.
It does not smooth geometry, adjust normals or fit individual panels.

Final held source, glutes first:
    Blender -b --python tools/character/scripts/lower_muscle_rounded_compare.py -- \
        --source-sha256 <held-v4-sha256>

Early candidate, glute-only evidence in a fresh temporary directory:
    Blender -b --python tools/character/scripts/lower_muscle_rounded_compare.py -- \
        --source <candidate.glb> --source-sha256 <candidate-sha256> --preview-glutes

All v2/v3 files are immutable. No source GLB or anatomy receipt is written.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
from pathlib import Path
import sys
import tempfile

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
import lower_muscle_stronger_compare as stronger

prior, REPO, _rig = stronger.prior, stronger.REPO, stronger._rig
DIRECTORY = REPO / "design/authoring/2026-09-09-rounded-muscles-v4"
REFERENCE = stronger.V3_SOURCE
REFERENCE_SHA256 = "a4a8287061b0ee996cee669479824870ee0204cef0e9a54ae6ca30149596e5b9"
SOURCE = DIRECTORY / "muscles.source.glb"
SOURCE_AUTHOR = "tools/character/blender/lower_muscle_sculpt_v4.py"
MUSCLES, KEYS = stronger.MUSCLES, stronger.KEYS
ORDER = ("glutes", "quads", "hamstrings")
STATES = (("before", "BEFORE"), ("rounded", "ROUNDED"))
VIEWS = stronger.VIEWS
WIDTH, ROW_HEIGHT = 1600, 1500
HEIGHT, WORLD_WIDTH_M = ROW_HEIGHT * len(VIEWS), 1.48
ROW_M, BOTTOM_M = WORLD_WIDTH_M * ROW_HEIGHT / WIDTH, -.035
COLUMN_X = (-.365, .365)
DOMAIN = {"reference": "v3 Basis coordinates", "y_open_m": [.515, 1.115],
          "abs_x_open_max_m": .23, "allowed_components": ["X", "Y", "Z"],
          "same_domain_for_basis_and_changed_QHG_deltas": True}
PEAK_RATIO_RANGE = (.95, 1.05)
OWNED_NAMES = (*[name + ".png" for name in ORDER], "map-scale.png", "glutes.json",
               "index.html", "README.md", "views.json")
DEPENDENCIES = ("tools/character/scripts/lower_muscle_rounded_compare.py",
                *[name for name in stronger.DEPENDENCIES if not name.startswith(("docs/", "design/"))])
VISUAL_REFERENCES = ("docs/art/visual-standard.md", "design/style/approved-visuals.json",
                     "design/style/map-framing.png")


def controls(subject):
    if subject not in (*MUSCLES, "ensemble"):
        raise ValueError("Unknown rounded comparison subject")
    return {name: float(subject == "ensemble" or name == subject) for name in prior.SKILLS}


def shaped(reference, candidate, state, subject):
    if state not in {row[0] for row in STATES}:
        raise ValueError("Unknown rounded comparison state")
    p = (reference if state == "before" else candidate).primitives[0]
    points = prior._positions(p.positions, "Basis").copy()
    for name, weight in controls(subject).items():
        if weight:
            points += weight * prior._positions(p.targets[KEYS[name]], KEYS[name])
    return points


def lower_domain(reference_positions):
    p = prior._positions(reference_positions, "Reference Basis")
    return (p[:, 1] > .515) & (p[:, 1] < 1.115) & (np.abs(p[:, 0]) < .23)


def _local_change(before, after, domain, label):
    before, after = prior._positions(before, label), prior._positions(after, label)
    if after.shape != before.shape:
        raise ValueError(f"{label} vertex count changed")
    if not np.array_equal(before[~domain], after[~domain]):
        raise ValueError(f"{label} escaped announced lower domain")
    delta = after - before
    changed = np.any(delta != 0, axis=1)
    return {"changed_vertices": int(changed.sum()),
            "maximum_change_m": float(np.linalg.norm(delta, axis=1).max()),
            "maximum_y_change_m": float(np.abs(delta[:, 1]).max()),
            "y_coordinates_exact": bool(np.array_equal(before[:, 1], after[:, 1])),
            "reference_support_bounds_m": [before[changed].min(axis=0).tolist(), before[changed].max(axis=0).tolist()] if changed.any() else None}


def key_position_digests(primitive):
    positions = {"Basis": primitive.positions,
                 **{name: primitive.positions+delta for name, delta in primitive.targets.items()}}
    return {name: hashlib.sha256(np.asarray(value, dtype="<f4").tobytes()).hexdigest()
            for name, value in positions.items()}


def candidate_provenance(candidate, preview):
    author = prior.metadata(candidate)
    if author.get("prototype_only") is True:
        if not preview:
            raise ValueError("Array prototype must never enter the final gallery")
        if author.get("fresh_blender_export") is not False or author.get("source_method") != "numpy_array_prototype":
            raise ValueError("Array preview must explicitly deny fresh Blender provenance")
        if "actual_blender_key_positions_sha256" in author:
            raise ValueError("Array preview must remove stale Blender key digests")
        hashes = {author[name] for name in ("script_sha256", "prototype_script_sha256") if name in author}
        if len(hashes) != 1:
            raise ValueError("Prototype author script hash is missing or conflicting")
        expected = next(iter(hashes))
        script_name = author.get("script")
        if not isinstance(script_name, str) or not isinstance(expected, str) or len(expected) != 64:
            raise ValueError("Prototype author script path/hash is malformed")
        script = Path(script_name)
        script = (script if script.is_absolute() else REPO/script).resolve()
        if not script.is_file() or prior.sha256(script) != expected:
            raise ValueError("Prototype author script bytes do not match their hash")
        return {"prototype_only": True, "fresh_blender_export": False,
                "source_method": "numpy_array_prototype", "author_script": str(script),
                "author_script_sha256": expected, "author_script_hash_verified": True}
    if author.get("script") != SOURCE_AUTHOR or author.get("fresh_blender_export") is not True or author.get("source_method") != "actual_blender_key_blocks" or author.get("prototype_only") is not False:
        raise ValueError("Final source requires explicit fresh Blender key-block provenance")
    return {"prototype_only": False, "fresh_blender_export": True,
            "source_method": "actual_blender_key_blocks", "actual_key_coordinate_digests_verified": True}


def validate_sources(reference, candidate, preview=False):
    """Local comparison safety, not a production anatomy/geometry gate."""
    for doc in (reference, candidate):
        author = prior.metadata(doc)
        if author.get("stage") != 2 or author.get("experimental_lower_muscles") is not True:
            raise ValueError("Source must identify its experimental author and stage")
        if any(author.get(flag) is not False for flag in ("art_approved", "in_game", "production_schema")):
            raise ValueError("Source must retain explicit false approval flags")
        if len(doc.primitives) != 1:
            raise ValueError("Comparison needs one complete body primitive per source")
    if prior.metadata(reference).get("script") != stronger.V3_AUTHOR:
        raise ValueError("Before source is not the held v3 author")
    provenance = candidate_provenance(candidate, preview)
    a, b = reference.primitives[0], candidate.primitives[0]
    for attribute in ("indices", "joints", "weights", "texcoords", "region"):
        if not np.array_equal(getattr(a, attribute), getattr(b, attribute)):
            raise ValueError(f"Preserved carrier changed: {attribute}")
    for attribute in ("names", "parents", "rest_positions", "rest_rotations"):
        if not np.array_equal(getattr(reference.skeleton, attribute), getattr(candidate.skeleton, attribute)):
            raise ValueError(f"Preserved rig changed: {attribute}")
    if a.material != b.material or reference.materials != candidate.materials:
        raise ValueError("Source material or texture changed")
    if set(a.targets) != set(b.targets):
        raise ValueError("Artist/legacy target schema changed")
    domain = lower_domain(a.positions)
    basis = _local_change(a.positions, b.positions, domain, "Basis")
    normals = prior._positions(b.normals, "Basis normals")
    expected_normals = _rig.vertex_normals(np.asarray(b.positions, dtype=np.float64), b.indices)
    if normals.shape != expected_normals.shape or not np.allclose(normals, expected_normals, rtol=0, atol=2e-6):
        raise ValueError("Normals must derive from actual area-weighted Basis faces")
    metrics = {}
    for name in a.targets:
        value = prior._positions(b.targets[name], name)
        if value.shape != b.positions.shape:
            raise ValueError(f"Target vertex count changed: {name}")
        if name not in {KEYS[muscle] for muscle in MUSCLES}:
            if not np.array_equal(a.targets[name], value):
                raise ValueError(f"Preserved calf/legacy delta changed: {name}")
            continue
        change = _local_change(a.targets[name], value, domain, name)
        # Target support is located on Basis, not in the delta vector values.
        changed = np.any(value != a.targets[name], axis=1)
        change["reference_support_bounds_m"] = [a.positions[changed].min(axis=0).tolist(), a.positions[changed].max(axis=0).tolist()] if changed.any() else None
        old_peak = float(np.linalg.norm(a.targets[name], axis=1).max())
        peak = float(np.linalg.norm(value, axis=1).max())
        ratio = peak / old_peak if old_peak > 0 else 0
        if not PEAK_RATIO_RANGE[0] <= ratio <= PEAK_RATIO_RANGE[1]:
            raise ValueError(f"{name} no longer retains the declared strong maximum")
        metrics[name] = {**change, "v3_peak_m": old_peak, "v4_peak_m": peak, "v4_to_v3_peak_ratio": ratio}
    old_extent = [float(a.positions[:, 1].min()), float(a.positions[:, 1].max())]
    basis_extent = [float(b.positions[:, 1].min()), float(b.positions[:, 1].max())]
    minimum, maximum = b.positions[:, 1].copy(), b.positions[:, 1].copy()
    for name in KEYS.values():
        minimum += np.minimum(0, b.targets[name][:, 1])
        maximum += np.maximum(0, b.targets[name][:, 1])
    all_corner_extent = [float(minimum.min()), float(maximum.max())]
    if basis_extent != old_extent or all_corner_extent != old_extent:
        raise ValueError("Local tissue redistribution changed crown/sole stature")
    if not provenance["prototype_only"] and prior.metadata(candidate).get("actual_blender_key_positions_sha256") != key_position_digests(b):
        raise ValueError("Actual Blender key digests do not match exported coordinates")
    return {"declared_change_domain": DOMAIN, "basis": basis, "muscle_deltas": metrics,
            "source_provenance": provenance,
            "basis_was_changed": basis["changed_vertices"] > 0,
            "peak_ratio_guard": list(PEAK_RATIO_RANGE),
            "local_y_redistribution_allowed_and_measured": True,
            "crown_and_sole_fixed_for_all_artist_control_corners": True,
            "basis_and_all_corner_y_extent_m": old_extent,
            "rig_topology_skin_UV_regions_material_preserved": True,
            "legacy_deltas_and_calf_delta_exact": True,
            "normals_from_actual_area_weighted_basis_faces": True}


def panels(subject):
    return [{"view": view, "yaw_degrees": angle, "state": state,
             "source_version": "v3" if state == "before" else "v4", "controls": controls(subject),
             "x_offset_m": COLUMN_X[column], "y_offset_m": (len(VIEWS)-row-1)*ROW_M,
             "row_pixels": [row*ROW_HEIGHT, (row+1)*ROW_HEIGHT]}
            for row, (view, _label, angle) in enumerate(VIEWS) for column, (state, _title) in enumerate(STATES)]


def checked_bounds(positions, faces, panel):
    points = prior._positions(positions, "Panel")[np.unique(faces)]
    low, high = points.min(axis=0), points.max(axis=0)
    left, right = (-WORLD_WIDTH_M/2, 0) if panel["state"] == "before" else (0, WORLD_WIDTH_M/2)
    bottom = BOTTOM_M + panel["y_offset_m"]
    if low[0] < left or high[0] > right or low[1] < bottom or high[1] > bottom+ROW_M:
        raise ValueError("Actual skin leaves fixed panel; never crop or refit")
    return [low.tolist(), high.tolist()]


def map_panels(reference, candidate):
    camera = stronger.map_camera(reference)  # one calibration from v3 Basis
    camera["calibration_source"] = "held v3 Basis, once for both columns"
    result = []
    for i, (state, _title) in enumerate(STATES):
        x = (i-.5)*camera["horizontal_width_m"]/2
        positions = prior.orient(shaped(reference, candidate, state, "ensemble"), stronger.MAP_YAW_DEGREES, x)
        height = float(np.ptp(stronger.map_projection_y(positions)))*stronger.MAP_CSS_WIDTH/camera["horizontal_width_m"]
        if not math.isclose(height, stronger.MAP_REFERENCE_HEIGHT_PT, abs_tol=1e-5):
            raise ValueError("Source changed map stature; never refit per state")
        result.append({"state": state, "source_version": "v3" if state == "before" else "v4",
            "controls": controls("ensemble"), "x_offset_m": x,
            "projected_hero_height_css_px": height, "projected_hero_height_raster_px": height*stronger.MAP_DENSITY})
    return camera, result


def source_record(source):
    source = Path(source).resolve()
    record = {"sha256": prior.sha256(source)}
    try:
        record.update({"path": str(source.relative_to(REPO.resolve())), "transient": False})
    except ValueError:
        record.update({"transient_path": str(source), "transient": True})
    return record


def scene_hashes(source, prototype_author=None):
    candidate = source_record(source)
    source_key = candidate.get("path", "transient_candidate_source")
    result = {**{name: prior.sha256(REPO/name) for name in DEPENDENCIES},
              str(REFERENCE.relative_to(REPO)): prior.sha256(REFERENCE), source_key: candidate["sha256"]}
    if prototype_author is not None:
        result["transient_prototype_author_script"] = prior.sha256(prototype_author)
    return result


def check_final_outputs():
    if DIRECTORY.is_symlink():
        raise ValueError("Final output directory must not be a symlink")
    for name in OWNED_NAMES:
        path = DIRECTORY/name
        if path.exists() or path.is_symlink():
            raise ValueError(f"Existing rounded output must not be overwritten: {name}")
    if not DIRECTORY.is_dir():
        raise ValueError("Held anatomy source directory does not exist")
    return DIRECTORY.resolve()


def render_profile(reference, candidate, subject, directory, prototype=False):
    import bpy

    centre_y = BOTTOM_M + WORLD_WIDTH_M*HEIGHT/WIDTH/2
    scene, camera, target, clay, ink, environment = stronger._scene(WIDTH, HEIGHT, WORLD_WIDTH_M, centre_y, 0)
    faces, rows = prior.visible_faces(reference.primitives[0]), panels(subject)
    bounds = []
    for panel in rows:
        positions = prior.orient(shaped(reference, candidate, panel["state"], subject), panel["yaw_degrees"], panel["x_offset_m"], panel["y_offset_m"])
        bounds.append(checked_bounds(positions, faces, panel))
        stronger._mesh(panel["state"], positions, faces, clay)
    for row, (_view, label, _angle) in enumerate(VIEWS):
        y = (len(VIEWS)-row-1)*ROW_M
        heading = ("ARRAY PROTOTYPE / " if prototype else "")+subject.upper()+" / "+label
        stronger._label(camera, target, ink, heading, 0, y+1.275-centre_y, .032)
        for x, (_state, title) in zip(COLUMN_X, STATES):
            stronger._label(camera, target, ink, title, x, y+1.173-centre_y, .030)
        footer = "ARRAY PROTOTYPE / NOT BLENDER SOURCE / LOCAL XYZ TISSUE REDISTRIBUTION" if prototype else "ACTUAL SOURCE / SAME MAXIMUM CONTROLS / BASE + MUSCLE SHAPES REVISED"
        stronger._label(camera, target, ink, footer, 0, y-.025-centre_y, .014)
    path = directory/(subject+".png")
    scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)
    return {"path": path.name, "sha256": prior.sha256(path), "subject": subject, "panels": rows,
            "visible_bounds_m": bounds, "render_environment": environment,
            "actual_source_geometry": True, "untextured": True, "per_panel_fit": False,
            "array_prototype": prototype, "fresh_blender_source": not prototype,
            "renderer_geometry_smoothing": False, "depth_multiplier": False}


def render_map(reference, candidate, directory):
    import bpy

    spec, rows = map_panels(reference, candidate)
    width, height = stronger.MAP_CSS_WIDTH*stronger.MAP_DENSITY, stronger.MAP_CSS_HEIGHT*stronger.MAP_DENSITY
    scene, camera, target, clay, ink, environment = stronger._scene(width, height, spec["horizontal_width_m"], spec["target_y_m"], stronger.MAP_ELEVATION_DEGREES)
    unit = spec["horizontal_width_m"]/stronger.MAP_CSS_WIDTH
    for panel, (_state, title) in zip(rows, STATES):
        positions = prior.orient(shaped(reference, candidate, panel["state"], "ensemble"), stronger.MAP_YAW_DEGREES, panel["x_offset_m"])
        stronger._mesh(panel["state"], positions, reference.primitives[0].indices, clay)
        stronger._label(camera, target, ink, title, panel["x_offset_m"], 65*unit, 11*unit)
    for text, y, size in (("100pt / 402pt REFERENCE SIZE", 88, 10), ("ALL FOUR CONTROLS AT MAXIMUM", -76, 9), ("CLAY / NO KIT / NOT A GAME CAMERA", -92, 8)):
        stronger._label(camera, target, ink, text, 0, y*unit, size*unit)
    path = directory/"map-scale.png"
    scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)
    return {"path": path.name, "sha256": prior.sha256(path), "camera": spec, "panels": rows,
            "render_environment": environment, "css_dimensions": [402, 210],
            "untextured": True, "actual_live_camera": False, "readability_accepted": False}


def gallery_html():
    figures = "\n".join(f'<figure id="{name}"><h2>{name.capitalize()}</h2><a href="{name}.png"><img src="{name}.png" width="1600" height="3000" alt="{name.capitalize()}: before and rounded at maximum, true-side and rear-three-quarter views."></a></figure>' for name in ORDER)
    return '''<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><meta name="color-scheme" content="dark"><title>Ironroad — rounded muscle study</title>
<style>:root{color-scheme:dark;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif;background:#11191b;color:#eeeae0}*{box-sizing:border-box}body{margin:0;padding:24px}main{max-width:1100px;margin:auto}h1{font-size:clamp(28px,5vw,44px);line-height:1.1}p{color:#c0c9c6;line-height:1.55;max-width:78ch}a{color:#e7c285;text-underline-offset:3px}.badge{color:#e7c285}nav{display:flex;gap:18px;flex-wrap:wrap;margin:22px 0}figure{margin:30px 0;scroll-margin-top:12px}figure img{display:block;width:100%;height:auto;border:1px solid #465052;border-radius:10px}.native-map-frame{overflow-x:auto}.native-map-frame img{display:block;box-sizing:content-box;width:402px;height:210px;max-width:none;border:0;outline:1px solid #465052}footer{border-top:1px solid #344145;padding-top:16px}a:focus-visible{outline:3px solid #e7c285;outline-offset:4px}@media(max-width:600px){body{padding:18px 12px}}</style></head><body><main>
<header><p class="badge">Source anatomy study · neutral clay · not in-game</p><h1>Rounder shapes. Same strong range.</h1><p><strong>Before</strong> is v3 at maximum. <strong>Rounded</strong> is v4 at maximum. The rounded source revises both the lower-body base and the muscle shapes. These are actual mesh changes, shown with the same camera, lighting and material.</p><p>Each close-up isolates one muscle control. Rows show true side, then rear three-quarter. Stature and the rig are unchanged; this is a comparison to inspect, not an art approval.</p><nav aria-label="Comparisons"><a href="#glutes">Glutes</a><a href="#quads">Quads</a><a href="#hamstrings">Hamstrings</a><a href="#map">Map size</a></nav></header>''' + figures + '''
<section id="map"><h2>At map reference size</h2><p>Both bodies use all four controls at maximum; calves are unchanged. A 100 pt human is shown as 100 CSS pixels on a 402 pt-wide reference. The image stays at that size; scroll horizontally on narrow screens.</p><div class="native-map-frame"><img src="map-scale.png" width="402" height="210" alt="Before and rounded full bodies at 100 point reference height, all four artist controls at maximum."></div><p>This fixed elevated rear view is an orthographic size proxy, not the approved live perspective camera. Neutral clay, no production clothing. Readability through kit is not proven.</p></section>
<footer><p>No production schema, garment fit, live integration or full multidimensional acceptance is claimed. The receipt declares local base changes and measured strength; the renderer adds no smoothing or thickness adjustment.</p><p><a href="README.md">Notes</a> · <a href="views.json">Render receipt</a> · <a href="study.json">Anatomy receipt</a> · <a href="../2026-09-09-lower-muscles-v3/index.html">Unchanged v3 history</a> · <a href="rejected-early/render/glutes.png">Rejected first rounding</a></p></footer></main></body></html>'''


def _write_json(path, value):
    with path.open("x") as stream:
        stream.write(json.dumps(value, indent=2, sort_keys=True)+"\n")


def build(source, expected_hash, preview=False, preview_subject="glutes"):
    source = Path(source).resolve()
    if preview_subject not in MUSCLES or (not preview and preview_subject != "glutes"):
        raise ValueError("Alternate subject is available only in scratch preview mode")
    if not preview and source != SOURCE.resolve():
        raise ValueError("Final gallery requires the declared held v4 source")
    if prior.sha256(REFERENCE) != REFERENCE_SHA256 or prior.sha256(source) != expected_hash:
        raise ValueError("Source does not match its explicit held SHA-256")
    directory = Path(tempfile.mkdtemp(prefix="ironroad-rounded-muscle-preview-")) if preview else check_final_outputs()
    references = {path: prior.sha256(REPO/path) for path in VISUAL_REFERENCES}
    reference, candidate = _rig.gltf.read_glb(REFERENCE), _rig.gltf.read_glb(source)
    metrics = validate_sources(reference, candidate, preview=preview)
    prototype_author = metrics["source_provenance"].get("author_script")
    before = scene_hashes(source, prototype_author)
    receipt = {"schema": "ironroad_rounded_muscle_authoring_comparison_v1", "stage": 2,
        "preview_only": preview, "sources": {"before": source_record(REFERENCE),
            "rounded": source_record(source)},
        "renderer": DEPENDENCIES[0], "renderer_sha256": before[DEPENDENCIES[0]],
        "scene_inputs": before, "visual_reference_snapshot_hashes": references,
        "actual_source_changes": metrics, "shared_pose": "canonical rest/bind, no pose override",
        "material": {"untextured_neutral_clay": True, "base_colour": list(stronger.CLAY), "production_material": False},
        "legacy_ir_growth_active": False, "renderer_geometry_smoothing": False,
        "art_approved": False, "readability_accepted": False, "in_game": False,
        "production_schema": False, "production_clothing": False, "clothing_readability_proven": False}
    first_image = render_profile(reference, candidate, preview_subject, directory,
                                 prototype=metrics["source_provenance"]["prototype_only"])
    if scene_hashes(source, prototype_author) != before:
        raise ValueError("Scene input changed during first render; receipt withheld")
    title = "glute" if preview_subject == "glutes" else preview_subject
    first = {**receipt, "status": title+" image complete; remaining set not complete", "profiles": [first_image]}
    first_path = directory/(preview_subject+".json")
    _write_json(first_path, first)
    print(json.dumps({"preview_image": str(directory/first_image["path"]), "receipt": str(first_path), "preview_only": preview}), flush=True)
    if preview:
        return first
    profiles = [first_image, *[render_profile(reference, candidate, name, directory) for name in ORDER[1:]]]
    map_image = render_map(reference, candidate, directory)
    if scene_hashes(source, prototype_author) != before:
        raise ValueError("Scene input changed during render; final receipt withheld")
    receipt.update({"status": "complete authoring comparison, unapproved", "profiles": profiles, "map_size_proxy": map_image})
    _write_json(directory/"views.json", receipt)
    with (directory/"index.html").open("x") as stream:
        stream.write(gallery_html())
    with (directory/"README.md").open("x") as stream:
        stream.write("# Rounded lower-muscle study\n\n"
            "Open index.html offline. BEFORE is the unchanged strongest v3 source; ROUNDED is v4 at maximum. These are actual exported meshes, not shading or camera adjustments.\n\n"
            "Glutes, quads and hamstrings are isolated in matched true-side/rear-three-quarter rows. The v4 author may redistribute surface tissue in XYZ only inside the announced v3-space domain: 0.515 < Y < 1.115 m, |X| < 0.23 m. Local Y changes are measured, not hidden as whole-body scaling. Exact changes and maximum-displacement ratios are recorded in views.json. The renderer checks unchanged crown/sole stature across all artist-control corners, protected vertices, rig, topology, skin weights, UVs, regions, materials, five legacy deltas and calf delta. Basis normals must match actual area-weighted faces. This is local authoring validation, not production conformance.\n\n"
            "Both ensemble bodies use all four controls at weight 1. Calves are unchanged. The native map-size proxy uses the documented 96–100 pt range's upper bound, displayed as a 100 CSS pixel human on a 402 CSS pixel-wide canvas, at 3x raster density. One camera is calibrated from v3 Basis (rear yaw 160 degrees, elevation 20 degrees) and shared. It is not the approved live perspective camera.\n\n"
            "Everything is neutral untextured clay. Clothing readability, final anatomy, mixed-pose acceptance and game integration remain open. The renderer does not modify source geometry, fit individual panels, multiply thickness or change pose.\n\n"
            "All earlier sources and renderers remain unchanged. Scene/source/helper hashes and Blender environment are in views.json; visual document hashes are capture-time snapshots. glutes.json is an honest first-image receipt, not a completed-set claim. Existing outputs are refused. Reproduce with Blender -b --python tools/character/scripts/lower_muscle_rounded_compare.py -- --source-sha256 <held-v4-sha256>. An early source may be inspected with --source <candidate.glb> --preview-glutes, which writes only to a fresh temporary directory.\n")
    print(json.dumps({"gallery": str(directory/"index.html"), "source_sha256": expected_hash,
                      "renderer_sha256": receipt["renderer_sha256"]}), flush=True)
    return receipt


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=SOURCE)
    parser.add_argument("--source-sha256", required=True)
    parser.add_argument("--preview-glutes", "--preview", action="store_true")
    parser.add_argument("--preview-subject", choices=MUSCLES, default="glutes")
    args = parser.parse_args(sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else [])
    build(args.source, args.source_sha256, args.preview_glutes, args.preview_subject)


if __name__ == "__main__":
    main()
