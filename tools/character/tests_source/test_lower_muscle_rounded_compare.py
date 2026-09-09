"""Rounded-source locality and honest fixed-camera before/after evidence."""
from __future__ import annotations

import copy
import importlib.util
import json
from pathlib import Path

import numpy as np
import pytest

REPO = Path(__file__).resolve().parents[3]
SCRIPT = REPO/"tools/character/scripts/lower_muscle_rounded_compare.py"
spec = importlib.util.spec_from_file_location("rounded_compare", SCRIPT)
compare = importlib.util.module_from_spec(spec)
spec.loader.exec_module(compare)


def fixture_blender_proof(document):
    """Synthetic unit-fixture digests, never a Blender provenance artifact."""
    compare.prior.metadata(document).update({"script": compare.SOURCE_AUTHOR,
        "prototype_only": False, "fresh_blender_export": True,
        "source_method": "actual_blender_key_blocks",
        "actual_blender_key_positions_sha256": compare.key_position_digests(document.primitives[0])})


@pytest.fixture(scope="module")
def reference():
    assert compare.prior.sha256(compare.REFERENCE) == compare.REFERENCE_SHA256
    return compare._rig.gltf.read_glb(compare.REFERENCE)


@pytest.fixture
def sources(reference):
    before, rounded = copy.deepcopy(reference), copy.deepcopy(reference)
    compare.prior.metadata(rounded)["script"] = compare.SOURCE_AUTHOR
    a, b = before.primitives[0], rounded.primitives[0]
    domain = compare.lower_domain(a.positions)
    index = np.flatnonzero(domain)[0]
    b.positions[index, 0] += .0005
    for muscle in compare.MUSCLES:
        key = compare.KEYS[muscle]
        index = np.linalg.norm(b.targets[key], axis=1).argmax()
        assert domain[index]
        b.targets[key][index, 2] += .0002
    b.normals = compare._rig.vertex_normals(b.positions, b.indices)
    fixture_blender_proof(rounded)
    return before, rounded


def test_local_basis_and_fields_are_declared_without_requiring_identical_carrier(sources):
    result = compare.validate_sources(*sources)
    assert result["basis_was_changed"] is True
    assert result["basis"]["changed_vertices"] == 1
    assert result["basis"]["maximum_change_m"] == pytest.approx(.0005)
    assert result["local_y_redistribution_allowed_and_measured"] is True
    assert result["crown_and_sole_fixed_for_all_artist_control_corners"] is True
    assert result["legacy_deltas_and_calf_delta_exact"] is True
    for metric in result["muscle_deltas"].values():
        assert metric["changed_vertices"] == 1
        assert .95 <= metric["v4_to_v3_peak_ratio"] <= 1.05
        assert .515 < metric["reference_support_bounds_m"][0][1] < 1.115


def test_domain_is_strict_and_uses_original_positions():
    p = np.array([[0, .515, 0], [0, 1.115, 0], [.23, .8, 0], [-.23, .8, 0],
                  [.229, .516, 0], [-.229, 1.114, 0]])
    np.testing.assert_array_equal(compare.lower_domain(p), [False, False, False, False, True, True])


@pytest.mark.parametrize("target", [None, *[compare.KEYS[name] for name in compare.MUSCLES]])
def test_local_y_redistribution_is_measured_without_changing_stature(sources, target):
    p = sources[1].primitives[0]
    value = p.positions if target is None else p.targets[target]
    value[np.flatnonzero(compare.lower_domain(p.positions))[0], 1] += .001
    p.normals = compare._rig.vertex_normals(p.positions, p.indices)
    fixture_blender_proof(sources[1])
    result = compare.validate_sources(*sources)
    metric = result["basis"] if target is None else result["muscle_deltas"][target]
    assert metric["maximum_y_change_m"] == pytest.approx(.001)
    assert metric["y_coordinates_exact"] is False
    assert result["crown_and_sole_fixed_for_all_artist_control_corners"] is True


def test_extreme_local_y_must_not_change_overall_crown(sources):
    p = sources[1].primitives[0]
    p.positions[np.flatnonzero(compare.lower_domain(p.positions))[0], 1] += 2
    p.normals = compare._rig.vertex_normals(p.positions, p.indices)
    fixture_blender_proof(sources[1])
    with pytest.raises(ValueError, match="crown/sole stature"):
        compare.validate_sources(*sources)


@pytest.mark.parametrize("target", [None, *[compare.KEYS[name] for name in compare.MUSCLES]])
def test_upper_body_or_feet_changes_fail(sources, target):
    p = sources[1].primitives[0]
    value = p.positions if target is None else p.targets[target]
    index = np.argmin(p.positions[:, 1])
    value[index, 2] += .001
    with pytest.raises(ValueError, match="announced lower domain"):
        compare.validate_sources(*sources)


@pytest.mark.parametrize("attribute", ["indices", "joints", "weights", "texcoords", "region"])
def test_preserved_carrier_attributes_cannot_change(sources, attribute):
    getattr(sources[1].primitives[0], attribute).flat[0] += 1
    with pytest.raises(ValueError, match="Preserved carrier"):
        compare.validate_sources(*sources)


@pytest.mark.parametrize("name", ["artist_leg_calves", "ir_mass_upper", "ir_mass_lower", "ir_lean", "src_corner_upper_lean", "src_corner_lower_lean"])
def test_calf_and_legacy_deltas_stay_exact(sources, name):
    sources[1].primitives[0].targets[name].flat[0] += .001
    with pytest.raises(ValueError, match="Preserved calf/legacy"):
        compare.validate_sources(*sources)


def test_rig_material_and_approval_are_not_replaced(sources):
    a, b = sources
    b.skeleton.rest_positions.flat[0] += .001
    with pytest.raises(ValueError, match="Preserved rig"):
        compare.validate_sources(a, b)
    b.skeleton = copy.deepcopy(a.skeleton)
    b.materials = {}
    with pytest.raises(ValueError, match="material or texture"):
        compare.validate_sources(a, b)
    b.materials = copy.deepcopy(a.materials)
    compare.prior.metadata(b)["art_approved"] = True
    with pytest.raises(ValueError, match="false approval"):
        compare.validate_sources(a, b)


def test_normals_must_match_actual_faces_not_arbitrary_smooth_shading(sources):
    b = sources[1].primitives[0]
    b.normals[0] = [0, 0, 1]
    with pytest.raises(ValueError, match="area-weighted Basis faces"):
        compare.validate_sources(*sources)


def test_one_ring_normals_may_change_outside_position_domain(reference):
    a, b = copy.deepcopy(reference), copy.deepcopy(reference)
    compare.prior.metadata(b)["script"] = compare.SOURCE_AUTHOR
    p, q = a.primitives[0], b.primitives[0]
    domain = compare.lower_domain(p.positions)
    boundary_faces = p.indices[domain[p.indices].any(axis=1) & ~domain[p.indices].all(axis=1)]
    inside = np.unique(boundary_faces)[domain[np.unique(boundary_faces)]]
    assert len(inside)
    q.positions[inside[0], 0] += .001
    q.normals = compare._rig.vertex_normals(q.positions, q.indices)
    old_normals = compare._rig.vertex_normals(p.positions, p.indices)
    assert np.any(np.linalg.norm(q.normals[~domain]-old_normals[~domain], axis=1) > 1e-5)
    fixture_blender_proof(b)
    compare.validate_sources(a, b)


def test_fresh_blender_provenance_and_all_actual_key_digests_are_required(sources):
    author = compare.prior.metadata(sources[1])
    author["fresh_blender_export"] = False
    with pytest.raises(ValueError, match="fresh Blender key-block provenance"):
        compare.validate_sources(*sources)
    author["fresh_blender_export"] = True
    author["actual_blender_key_positions_sha256"]["ir_mass_lower"] = "0"*64
    with pytest.raises(ValueError, match="Blender key digests"):
        compare.validate_sources(*sources)


def test_digest_validation_matches_preserved_actual_blender_export():
    path = compare.DIRECTORY/"rejected-early/muscles.source.glb"
    document = compare._rig.gltf.read_glb(path)
    assert compare.prior.sha256(path) == "366936f818ffd7b3d89040ad7cbc0c2c0fbea68bd4c1b458733c7db3bfba2a4a"
    assert compare.key_position_digests(document.primitives[0]) == compare.prior.metadata(document)["actual_blender_key_positions_sha256"]


def test_array_prototype_is_explicit_preview_only_and_cannot_keep_blender_digests(sources, tmp_path):
    author = compare.prior.metadata(sources[1])
    script = tmp_path/"prototype.py"
    script.write_text("# Explicit array fixture, not a Blender export.\n")
    author.update({"prototype_only": True, "fresh_blender_export": False,
                   "source_method": "numpy_array_prototype", "script": str(script),
                   "prototype_script_sha256": compare.prior.sha256(script)})
    with pytest.raises(ValueError, match="final gallery"):
        compare.validate_sources(*sources)
    with pytest.raises(ValueError, match="stale Blender key digests"):
        compare.validate_sources(*sources, preview=True)
    del author["actual_blender_key_positions_sha256"]
    result = compare.validate_sources(*sources, preview=True)
    assert result["source_provenance"]["prototype_only"] is True
    assert result["source_provenance"]["fresh_blender_export"] is False
    assert result["source_provenance"]["author_script_sha256"] == compare.prior.sha256(script)
    author["script_sha256"] = "0"*64
    with pytest.raises(ValueError, match="conflicting"):
        compare.validate_sources(*sources, preview=True)
    del author["script_sha256"]
    script.write_text("# Changed after source was pinned.\n")
    with pytest.raises(ValueError, match="script bytes"):
        compare.validate_sources(*sources, preview=True)


@pytest.mark.parametrize("ratio", [.8, 1.2])
def test_rounding_cannot_hide_shrinkage_or_extra_strength(sources, ratio):
    sources[1].primitives[0].targets[compare.KEYS["quads"]] *= ratio
    with pytest.raises(ValueError, match="strong maximum"):
        compare.validate_sources(*sources)


@pytest.mark.parametrize("state", ["before", "rounded"])
@pytest.mark.parametrize("subject", ["quads", "hamstrings", "glutes", "ensemble"])
def test_shapes_use_exact_selected_source_basis_and_maximum_targets(sources, state, subject):
    p = sources[state == "rounded"].primitives[0]
    expected = p.positions.copy()
    for name, weight in compare.controls(subject).items():
        expected += weight*p.targets[compare.KEYS[name]]
    np.testing.assert_array_equal(compare.shaped(*sources, state, subject), expected)


def test_no_legacy_shape_or_renderer_smoothing(sources):
    expected = compare.shaped(*sources, "rounded", "ensemble")
    for doc in sources:
        for name in doc.primitives[0].targets:
            if not name.startswith("artist_leg_"):
                doc.primitives[0].targets[name][:] = 999
    np.testing.assert_array_equal(compare.shaped(*sources, "rounded", "ensemble"), expected)
    result = compare.shaped(*sources, "rounded", "glutes")
    result[:] = 0
    assert np.any(sources[1].primitives[0].positions)


def test_unknown_subject_and_state_fail(sources):
    with pytest.raises(ValueError, match="subject"):
        compare.controls("calves")
    with pytest.raises(ValueError, match="state"):
        compare.shaped(*sources, "maximum", "glutes")


def test_fixed_profile_camera_rows_and_each_column_are_checked(sources):
    faces = compare.prior.visible_faces(sources[0].primitives[0])
    rows = compare.panels("glutes")
    assert [row["yaw_degrees"] for row in rows] == [90, 90, 135, 135]
    assert compare.ROW_M/compare.ROW_HEIGHT == pytest.approx(compare.WORLD_WIDTH_M/compare.WIDTH, rel=0, abs=1e-15)
    for panel in rows:
        points = compare.prior.orient(compare.shaped(*sources, panel["state"], "glutes"), panel["yaw_degrees"], panel["x_offset_m"], panel["y_offset_m"])
        compare.checked_bounds(points, faces, panel)
        points[np.unique(faces), 0] += 1
        with pytest.raises(ValueError, match="fixed panel"):
            compare.checked_bounds(points, faces, panel)


def test_native_map_uses_one_elevated_camera_without_refitting(sources):
    spec, rows = compare.map_panels(*sources)
    assert spec["chosen_reference_height_pt"] == 100
    assert spec["elevation_degrees"] == 20 and spec["yaw_degrees"] == 160
    assert spec["per_panel_fit"] is False and spec["calibration_source"].startswith("held v3 Basis")
    for row in rows:
        assert set(row["controls"].values()) == {1.}
        assert row["projected_hero_height_css_px"] == pytest.approx(100, abs=1e-8)
        assert row["projected_hero_height_raster_px"] == pytest.approx(300, abs=1e-7)
    sources[1].primitives[0].positions[:, 1] *= 1.1
    with pytest.raises(ValueError, match="never refit"):
        compare.map_panels(*sources)


def test_gallery_is_plain_honest_and_native_content_is_exact_width():
    html = compare.gallery_html()
    assert "<script" not in html and 'type="range"' not in html
    assert "box-sizing:content-box;width:402px;height:210px;max-width:none;border:0" in html
    assert html.index('id="glutes"') < html.index('id="quads"') < html.index('id="hamstrings"')
    assert "both the lower-body base and the muscle shapes" in html
    assert "not the approved live perspective camera" in html
    assert "Readability through kit is not proven" in html
    assert "../2026-09-09-lower-muscles-v3/index.html" in html
    for joined in ("a402", "as100", "weight1", "v3at", "calfweight"):
        assert joined not in html


def test_final_source_records_and_scene_hashes_are_checkout_portable(tmp_path, monkeypatch):
    monkeypatch.setattr(compare.prior, "sha256", lambda _path: "a"*64)
    reference_relative = compare.REFERENCE.relative_to(compare.REPO)
    source_relative = compare.SOURCE.relative_to(compare.REPO)
    first = compare.scene_hashes(compare.SOURCE)
    monkeypatch.setattr(compare, "REPO", tmp_path)
    monkeypatch.setattr(compare, "REFERENCE", tmp_path/reference_relative)
    source = tmp_path/source_relative
    assert compare.scene_hashes(source) == first
    assert compare.source_record(source) == {"path": str(source_relative), "sha256": "a"*64, "transient": False}
    scratch = tmp_path.parent/"early-rounded-candidate.glb"
    record = compare.source_record(scratch)
    assert record == {"transient_path": str(scratch), "sha256": "a"*64, "transient": True}
    inputs = compare.scene_hashes(scratch)
    assert inputs["transient_candidate_source"] == "a"*64
    assert not any(key.startswith("/") for key in inputs)


def test_prototype_author_is_a_real_capture_dependency(reference, tmp_path):
    script = tmp_path/"prototype.py"
    script.write_text("# First pinned prototype.\n")
    before = compare.scene_hashes(compare.REFERENCE, script)
    assert before["transient_prototype_author_script"] == compare.prior.sha256(script)
    script.write_text("# An edit during rendering must withhold the receipt.\n")
    assert compare.scene_hashes(compare.REFERENCE, script) != before


def test_alternate_subject_cannot_change_final_gallery_workflow(tmp_path):
    with pytest.raises(ValueError, match="only in scratch preview"):
        compare.build(tmp_path/"unused.glb", "0"*64, preview=False, preview_subject="quads")
    with pytest.raises(ValueError, match="only in scratch preview"):
        compare.build(tmp_path/"unused.glb", "0"*64, preview=True, preview_subject="unknown")


@pytest.mark.parametrize("name", compare.OWNED_NAMES)
def test_existing_outputs_refused_without_touching_source_receipts(tmp_path, monkeypatch, name):
    monkeypatch.setattr(compare, "DIRECTORY", tmp_path)
    (tmp_path/"muscles.source.glb").write_bytes(b"held anatomy")
    (tmp_path/"study.json").write_text("held receipt")
    assert compare.check_final_outputs() == tmp_path
    (tmp_path/name).write_text("existing output")
    with pytest.raises(ValueError, match="must not be overwritten"):
        compare.check_final_outputs()
    assert (tmp_path/"muscles.source.glb").read_bytes() == b"held anatomy"
    assert (tmp_path/name).read_text() == "existing output"


@pytest.fixture(scope="module")
def rendered():
    path = compare.DIRECTORY/"views.json"
    if not path.exists():
        pytest.skip("Held rounded source not rendered yet")
    return json.loads(path.read_text())


def test_final_receipt_pins_source_helpers_and_declares_basis_changes(rendered):
    assert rendered["sources"]["before"]["sha256"] == compare.REFERENCE_SHA256
    assert rendered["sources"]["rounded"]["sha256"] == compare.prior.sha256(compare.SOURCE)
    assert rendered["renderer_sha256"] == compare.prior.sha256(SCRIPT)
    assert rendered["scene_inputs"] == compare.scene_hashes(compare.SOURCE)
    assert not any(key.startswith("/") for key in rendered["scene_inputs"])
    for source in rendered["sources"].values():
        assert not source["path"].startswith("/") and source["transient"] is False
    assert set(rendered["visual_reference_snapshot_hashes"]) == set(compare.VISUAL_REFERENCES)
    # Historical document snapshots are provenance, not mutable live dependencies.
    assert all(len(value) == 64 for value in rendered["visual_reference_snapshot_hashes"].values())
    a, b = compare._rig.gltf.read_glb(compare.REFERENCE), compare._rig.gltf.read_glb(compare.SOURCE)
    assert rendered["actual_source_changes"] == compare.validate_sources(a, b)
    for flag in ("preview_only", "art_approved", "readability_accepted", "in_game", "production_schema", "production_clothing", "clothing_readability_proven", "legacy_ir_growth_active", "renderer_geometry_smoothing"):
        assert rendered[flag] is False


def test_final_images_hashes_labels_environment_and_native_size(rendered):
    from PIL import Image

    assert [row["subject"] for row in rendered["profiles"]] == list(compare.ORDER)
    for row in [*rendered["profiles"], rendered["map_size_proxy"]]:
        path = compare.DIRECTORY/row["path"]
        assert row["sha256"] == compare.prior.sha256(path)
        env = row["render_environment"]
        with Image.open(path) as image:
            assert image.size == (env["output_width"], env["output_height"])
            image.verify()
        assert env["engine"] == "CYCLES" and env["blender_version"]
        assert env["samples"] == 16 and env["seed"] == 0 and env["denoising"] is True
    assert rendered["map_size_proxy"]["css_dimensions"] == [402, 210]
    assert (compare.DIRECTORY/"index.html").read_text() == compare.gallery_html()


def test_final_receipt_geometry_matches_exact_source_panels_and_camera(rendered):
    a, b = compare._rig.gltf.read_glb(compare.REFERENCE), compare._rig.gltf.read_glb(compare.SOURCE)
    faces = compare.prior.visible_faces(a.primitives[0])
    for row in rendered["profiles"]:
        assert row["panels"] == compare.panels(row["subject"])
        bounds = []
        for panel in row["panels"]:
            positions = compare.prior.orient(compare.shaped(a, b, panel["state"], row["subject"]),
                panel["yaw_degrees"], panel["x_offset_m"], panel["y_offset_m"])
            bounds.append(compare.checked_bounds(positions, faces, panel))
        assert row["visible_bounds_m"] == bounds
        np.testing.assert_allclose(row["render_environment"]["actual_camera_extent_m"],
            [compare.WORLD_WIDTH_M, compare.WORLD_WIDTH_M*compare.HEIGHT/compare.WIDTH], rtol=0, atol=1e-6)
    camera, panels = compare.map_panels(a, b)
    assert rendered["map_size_proxy"]["camera"] == camera
    assert rendered["map_size_proxy"]["panels"] == panels


def test_partial_glute_receipt_never_claims_the_other_images(rendered):
    first = json.loads((compare.DIRECTORY/"glutes.json").read_text())
    assert first["status"] == "glute image complete; remaining set not complete"
    assert first["profiles"] == rendered["profiles"][:1]
    assert "map_size_proxy" not in first
