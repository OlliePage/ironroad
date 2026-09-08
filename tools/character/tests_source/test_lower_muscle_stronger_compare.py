"""Exact stronger-source weights and an honest fixed 100pt size proxy."""
from __future__ import annotations

import copy
import importlib.util
import json
from pathlib import Path

import numpy as np
import pytest

REPO = Path(__file__).resolve().parents[3]
SCRIPT = REPO / "tools/character/scripts/lower_muscle_stronger_compare.py"
spec = importlib.util.spec_from_file_location("stronger_compare", SCRIPT)
compare = importlib.util.module_from_spec(spec)
spec.loader.exec_module(compare)


@pytest.fixture(scope="module")
def pinned_reference():
    assert compare.prior.sha256(compare.V2_SOURCE) == compare.V2_SHA256
    return compare._rig.gltf.read_glb(compare.V2_SOURCE)


@pytest.fixture
def sources(pinned_reference):
    reference, candidate = copy.deepcopy(pinned_reference), copy.deepcopy(pinned_reference)
    compare.prior.metadata(candidate)["script"] = compare.V3_AUTHOR
    for muscle in compare.MUSCLES:
        candidate.primitives[0].targets[compare.KEYS[muscle]] *= 2
    # A local glute-contour revision, not a uniform renderer multiplier.
    glute = candidate.primitives[0].targets[compare.KEYS["glutes"]]
    glute[np.linalg.norm(glute, axis=1).argmax(), 0] += .001
    return reference, candidate


@pytest.mark.parametrize("state,weight", [("v2-max", 1.), ("v3-075", .75), ("v3-max", 1.)])
@pytest.mark.parametrize("subject", ["quads", "hamstrings", "glutes", "ensemble"])
def test_exact_source_selection_and_control_weights(sources, state, weight, subject):
    reference, candidate = sources
    p = (reference if state == "v2-max" else candidate).primitives[0]
    actual = compare.shaped(reference, candidate, state, subject)
    expected = p.positions.copy()
    selected = compare.MUSCLES if subject == "ensemble" else [subject]
    for muscle in selected:
        expected += weight * p.targets[compare.KEYS[muscle]]
    if subject == "ensemble":
        expected += p.targets[compare.KEYS["calves"]]
    np.testing.assert_array_equal(actual, expected)


def test_middle_ensemble_keeps_calf_one_not_three_quarters():
    assert compare.controls("v3-075", "ensemble") == {"quads": .75, "hamstrings": .75, "glutes": .75, "calves": 1.}


def test_no_legacy_growth_or_historical_source_mutation(sources):
    reference, candidate = sources
    before = compare.shaped(reference, candidate, "v3-075", "ensemble")
    for source in sources:
        source.primitives[0].targets["ir_mass_lower"][:] = 100
        source.primitives[0].targets["ir_lean"][:] = 100
    np.testing.assert_array_equal(compare.shaped(reference, candidate, "v3-075", "ensemble"), before)
    result = compare.shaped(reference, candidate, "v3-max", "quads")
    result[:] = 999
    assert not np.any(candidate.primitives[0].positions == 999)


@pytest.mark.parametrize("state,subject", [("invalid", "quads"), ("v3-max", "quadriceps"), ("v3-max", "calves")])
def test_unknown_profiles_fail(state, subject):
    with pytest.raises(ValueError, match="Unknown comparison"):
        compare.controls(state, subject)


def test_v3_validation_accepts_only_shared_carrier_and_explicit_artist_status(sources):
    compare.validate_sources(*sources)
    compare.prior.metadata(sources[1])["art_approved"] = True
    with pytest.raises(ValueError, match="false approval"):
        compare.validate_sources(*sources)


@pytest.mark.parametrize("attribute", ["positions", "indices", "normals", "texcoords", "joints", "weights", "region"])
def test_changed_carrier_cannot_be_hidden_by_comparison(sources, attribute):
    getattr(sources[1].primitives[0], attribute).flat[0] += 1
    with pytest.raises(ValueError, match="carrier changed"):
        compare.validate_sources(*sources)


@pytest.mark.parametrize("name", ["artist_leg_calves", "ir_mass_upper", "ir_mass_lower", "ir_lean", "src_corner_upper_lean", "src_corner_lower_lean"])
def test_calf_and_legacy_deltas_must_remain_exact(sources, name):
    sources[1].primitives[0].targets[name].flat[0] += .001
    with pytest.raises(ValueError, match="calf/legacy field changed"):
        compare.validate_sources(*sources)


def test_nominal_peak_ratios_do_not_claim_uniform_glute_scaling(sources):
    metrics = compare.field_metrics(*sources)
    for muscle in ("quads", "hamstrings"):
        assert metrics["muscles"][muscle]["v3_weight075_peak_ratio"] == pytest.approx(1.5)
        assert metrics["muscles"][muscle]["v3_weight1_peak_ratio"] == pytest.approx(2)
        assert metrics["muscles"][muscle]["pointwise_uniform_scaling"] is True
    assert metrics["glute_contour_changed"] is True
    assert metrics["ratio_labels_are_nominal_peak_targets_not_pointwise_promises"] is True


def test_representative_angles_and_fixed_shared_profile_layout():
    panels = compare.profile_panels("glutes")
    assert len(panels) == 6
    for row, angle in enumerate([90, 135]):
        states = panels[row * 3:row * 3 + 3]
        assert [state["state"] for state in states] == ["v2-max", "v3-075", "v3-max"]
        assert all(state["yaw_degrees"] == angle for state in states)
        assert len({state["y_offset_m"] for state in states}) == 1
        assert all(state["row_pixels"] == [row * 1100, (row + 1) * 1100] for state in states)
    assert compare.PROFILE_ROW_M / compare.PROFILE_ROW_HEIGHT == pytest.approx(
        compare.PROFILE_WORLD_WIDTH_M / compare.PROFILE_WIDTH, rel=0, abs=1e-15)
    assert compare.RENDER_ORDER[0] == "glutes"


def test_map_scale_comes_from_documented_range_and_one_elevated_reference(sources):
    camera, panels = compare.map_panels(*sources)
    assert camera["document_reference_canvas_pt"] == [402, 874]
    assert camera["document_hero_height_range_pt"] == [96, 100]
    assert camera["chosen_reference_height_pt"] == 100
    assert camera["yaw_degrees"] == 160 and camera["elevation_degrees"] == 20
    assert camera["per_panel_fit"] is False
    assert "not_live_perspective" in camera["projection"]
    for panel in panels:
        assert panel["controls"]["calves"] == 1
        assert panel["projected_hero_height_css_px"] == pytest.approx(100, abs=1e-7)
        assert panel["projected_hero_height_raster_px"] == pytest.approx(300, abs=1e-6)


def test_map_stature_change_fails_instead_of_zooming_each_panel(sources):
    candidate = sources[1].primitives[0]
    crown = candidate.positions[:, 1].argmax()
    candidate.targets[compare.KEYS["quads"]][crown, 1] = .10
    with pytest.raises(ValueError, match="do not refit"):
        compare.map_panels(*sources)


def test_true_map_elevation_projects_depth_without_a_thickness_multiplier():
    p = np.array([[0, 1, 0], [0, 1, .1]], dtype=float)
    difference = np.diff(compare.map_projection_y(p))[0]
    assert difference == pytest.approx(-.1 * np.sin(np.deg2rad(20)))


def test_native_gallery_size_labels_and_limits_are_honest():
    html = compare.gallery_html()
    assert "<script" not in html and "type=\"range\"" not in html
    assert "http://" not in html and "https://" not in html
    assert "width:402px;height:210px;max-width:none;border:0" in html
    assert html.index('src="map-scale.png"') < html.index('id="glutes"')
    assert "current maximum / 1×" in html and "stronger / 1.5×" in html and "stronger / 2×" in html
    assert "calves stay at 1 in every column" in html
    assert "not the approved live perspective camera" in html
    assert "Readability through kit is not proven" in html
    assert "../2026-09-08-lower-muscles-v2/index.html" in html
    assert "glute contour is reshaped" in html
    for joined in ("a402", "as100", "nominal1.5", "weight0.75", "calfweight1"):
        assert joined not in html


def test_visible_column_titles_do_not_make_the_middle_look_smaller():
    assert [state[1] for state in compare.STATES] == ["CURRENT / 1x", "STRONGER / 1.5x", "STRONGER / 2x"]


@pytest.mark.parametrize("name", compare.OWNED_NAMES)
def test_outputs_never_overwrite_existing_artifacts(tmp_path, monkeypatch, name):
    root = tmp_path.resolve()
    monkeypatch.setattr(compare, "DIRECTORY", root)
    (root / "muscles.source.glb").write_bytes(b"anatomy source")
    (root / "study.json").write_text("anatomy receipt")
    assert compare.check_outputs(root) == root
    (root / name).write_bytes(b"existing renderer result")
    with pytest.raises(ValueError, match="must not be overwritten"):
        compare.check_outputs(root)
    assert (root / name).read_bytes() == b"existing renderer result"
    assert (root / "muscles.source.glb").read_bytes() == b"anatomy source"


@pytest.fixture(scope="module")
def rendered():
    path = compare.DIRECTORY / "views.json"
    if not path.exists():
        pytest.skip("Held stronger source has not been rendered yet")
    return json.loads(path.read_text())


def test_completed_receipt_pins_both_sources_renderer_and_reference(rendered):
    assert rendered["sources"]["v2"]["sha256"] == compare.prior.sha256(compare.V2_SOURCE)
    assert rendered["sources"]["v3"]["sha256"] == compare.prior.sha256(compare.V3_SOURCE)
    assert rendered["renderer_sha256"] == compare.prior.sha256(SCRIPT)
    assert rendered["inputs"] == compare.input_hashes()
    for flag in ("art_approved", "readability_accepted", "in_game", "production_schema", "production_clothing", "clothing_readability_proven", "legacy_ir_growth_active"):
        assert rendered[flag] is False
    assert rendered["actual_field_metrics"]["glute_contour_changed"] is True


def test_completed_images_match_camera_environment_and_hashes(rendered):
    from PIL import Image

    rows = [rendered["map_size_proxy"], *rendered["profiles"]]
    assert len(rows) == 4
    for row in rows:
        path = compare.DIRECTORY / row["path"]
        assert row["sha256"] == compare.prior.sha256(path)
        environment = row["render_environment"]
        with Image.open(path) as image:
            assert image.size == (environment["output_width"], environment["output_height"])
            image.verify()
        assert environment["blender_version"]
        assert environment["samples"] == 16 and environment["seed"] == 0 and environment["denoising"] is True
        assert row["untextured"] is True
    assert rendered["map_size_proxy"]["css_dimensions"] == [402, 210]
    assert rendered["map_size_proxy"]["render_environment"]["output_width"] == 1206
    assert rendered["map_size_proxy"]["render_environment"]["output_height"] == 630


def test_actual_map_height_and_profile_weights_match_source_geometry(rendered):
    reference, candidate = compare._rig.gltf.read_glb(compare.V2_SOURCE), compare._rig.gltf.read_glb(compare.V3_SOURCE)
    compare.validate_sources(reference, candidate)
    camera, panels = compare.map_panels(reference, candidate)
    assert rendered["map_size_proxy"]["camera"] == camera
    assert rendered["map_size_proxy"]["panels"] == panels
    assert rendered["actual_field_metrics"] == compare.field_metrics(reference, candidate)
    for row in rendered["profiles"]:
        assert row["panels"] == compare.profile_panels(row["subject"])
    assert (compare.DIRECTORY / "index.html").read_text() == compare.gallery_html()


def test_first_image_receipt_does_not_claim_complete_profile_set(rendered):
    receipt = json.loads((compare.DIRECTORY / "map-scale.json").read_text())
    assert receipt["status"] == "map-size image complete; profile set not yet complete"
    assert receipt["map_size_proxy"] == rendered["map_size_proxy"]
    assert "profiles" not in receipt
