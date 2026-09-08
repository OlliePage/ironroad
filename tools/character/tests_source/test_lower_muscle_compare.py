"""Honest fixed-scale views of the separate v2 source, not art approval."""
from __future__ import annotations

import copy
import importlib.util
import json
from pathlib import Path
import re
from types import SimpleNamespace

import numpy as np
import pytest

REPO = Path(__file__).resolve().parents[3]
SCRIPT = REPO / "tools/character/scripts/lower_muscle_compare.py"
spec = importlib.util.spec_from_file_location("lower_muscle_compare", SCRIPT)
compare = importlib.util.module_from_spec(spec)
spec.loader.exec_module(compare)


@pytest.fixture
def candidate():
    basis = np.array([[-.12, 0, .08], [.12, 0, .08], [0, .72, .06], [0, 1.04, -.08]], dtype=float)
    faces = np.array([[0, 1, 2], [0, 3, 1], [1, 3, 2], [0, 2, 3]])
    targets = {name: np.tile([.001 * (index + 1), 0, .002 * (index + 1)], (4, 1))
               for index, name in enumerate(compare.ARTIST_KEYS.values())}
    # Canonical and unassigned poison must never become active in a preview.
    targets.update(ir_mass_lower=np.full_like(basis, 100), ir_lean=np.full_like(basis, 200),
                   legacy_unassigned=np.full_like(basis, 300))
    p = SimpleNamespace(positions=basis, indices=faces, targets=targets,
        region=np.full(4, compare._rig.contract.region_index("thigh_L"), dtype=np.uint8),
        texcoords=np.zeros((4, 2)), material="actual skin")
    authoring = {"script": compare.SOURCE_AUTHOR, "stage": 2, "experimental_lower_muscles": True,
                 "art_approved": False, "in_game": False, "production_schema": False}
    return SimpleNamespace(primitives=[p], extras={"ironroad": {"authoring": authoring}},
        materials={"actual skin": {"baseColorTexture": b"\x89PNG\r\n\x1a\nsource test data",
            "baseColorFactor": [1, 1, 1, 1], "roughnessFactor": .72, "metallicFactor": 0}})


def test_source_is_the_new_unapproved_sculpt(candidate):
    assert compare.validate_candidate(candidate) is candidate.primitives[0]
    compare.metadata(candidate)["script"] = "tools/character/blender/lower_muscle_study.py"
    with pytest.raises(ValueError, match="new v2 sculpt"):
        compare.validate_candidate(candidate)


@pytest.mark.parametrize("flag", ["art_approved", "in_game", "production_schema"])
@pytest.mark.parametrize("value", [True, None, 0, "false"])
def test_approval_and_production_flags_cannot_be_missing_or_mislabelled(candidate, flag, value):
    compare.metadata(candidate)[flag] = value
    with pytest.raises(ValueError, match="false approval"):
        compare.validate_candidate(candidate)


@pytest.mark.parametrize("flag,value", [("stage", 3), ("experimental_lower_muscles", False)])
def test_stage_and_experimental_identity_are_required(candidate, flag, value):
    compare.metadata(candidate)[flag] = value
    with pytest.raises(ValueError, match="stage-two"):
        compare.validate_candidate(candidate)


@pytest.mark.parametrize("skill", compare.SKILLS)
@pytest.mark.parametrize("weight", [0, .5, 1])
def test_only_the_actual_named_artist_delta_is_applied(candidate, skill, weight):
    p = candidate.primitives[0]
    before = copy.deepcopy(p)
    actual = compare.isolated_positions(p, skill, weight)
    np.testing.assert_array_equal(actual, p.positions + weight * p.targets[compare.ARTIST_KEYS[skill]])
    np.testing.assert_array_equal(p.positions, before.positions)
    for name in p.targets:
        np.testing.assert_array_equal(p.targets[name], before.targets[name])


@pytest.mark.parametrize("value", [-.1, 1.1, True, np.nan, np.inf, "1", None])
def test_invalid_artist_weights_are_not_clamped(candidate, value):
    with pytest.raises(ValueError, match="finite"):
        compare.isolated_positions(candidate.primitives[0], "quads", value)


def test_missing_or_wrong_muscle_fails(candidate):
    p = candidate.primitives[0]
    with pytest.raises(ValueError, match="Unknown canonical"):
        compare.isolated_positions(p, "quadriceps", 1)
    del p.targets[compare.ARTIST_KEYS["quads"]]
    with pytest.raises(ValueError, match="Missing actual"):
        compare.isolated_positions(p, "quads", 1)


@pytest.mark.parametrize("name", compare.ARTIST_KEYS.values())
def test_missing_mismatched_or_nonfinite_exported_target_fails(candidate, name):
    p = candidate.primitives[0]
    p.targets[name] = np.zeros((3, 3))
    with pytest.raises(ValueError, match="mismatched"):
        compare.validate_candidate(candidate)
    p.targets[name] = np.full((4, 3), np.nan)
    with pytest.raises(ValueError, match="finite"):
        compare.validate_candidate(candidate)


def test_malformed_mesh_or_surface_is_rejected(candidate):
    p = candidate.primitives[0]
    p.indices[0, 0] = len(p.positions)
    with pytest.raises(ValueError, match="outside Basis"):
        compare.validate_candidate(candidate)
    p.indices[0, 0] = 0
    p.texcoords[0, 0] = np.nan
    with pytest.raises(ValueError, match="UVs"):
        compare.validate_candidate(candidate)
    p.texcoords[0, 0] = 0
    candidate.materials[p.material]["baseColorTexture"] = None
    with pytest.raises(ValueError, match="actual PNG"):
        compare.validate_candidate(candidate)


def test_unsupported_material_features_are_not_silently_dropped(candidate):
    candidate.materials["actual skin"]["normalTexture"] = b"an actual normal map"
    with pytest.raises(ValueError, match="additional PBR"):
        compare.validate_candidate(candidate)


@pytest.mark.parametrize("yaw", [45, 90, 135])
def test_view_changes_are_rigid_with_no_scale_or_depth_exaggeration(candidate, yaw):
    positions = candidate.primitives[0].positions
    actual = compare.orient(positions, yaw, .4, 1.38)
    before_distances = np.linalg.norm(positions[:, None] - positions[None, :], axis=2)
    after_distances = np.linalg.norm(actual[:, None] - actual[None, :], axis=2)
    np.testing.assert_allclose(after_distances, before_distances, rtol=0, atol=5e-16)
    np.testing.assert_array_equal(actual[:, 1], positions[:, 1] + 1.38)


def test_true_side_horizontal_extent_is_actual_depth(candidate):
    p = candidate.primitives[0].positions
    side = compare.orient(p, 90)
    np.testing.assert_allclose(side[:, 0], p[:, 2], rtol=0, atol=1e-16)
    np.testing.assert_allclose(side[:, 2], -p[:, 0], rtol=0, atol=1e-16)


@pytest.mark.parametrize("skill", compare.SKILLS)
def test_six_panels_are_three_matched_pairs_at_one_scale(skill):
    panels = compare.panel_specs(skill)
    assert len(panels) == 6
    for row, (view, _label, angle) in enumerate(compare.VIEW_ANGLES):
        minimum, maximum = panels[row * 2:row * 2 + 2]
        assert minimum["view"] == maximum["view"] == view
        assert minimum["yaw_degrees"] == maximum["yaw_degrees"] == angle
        assert minimum["y_offset_m"] == maximum["y_offset_m"]
        assert minimum["row_pixels"] == maximum["row_pixels"] == [row * 1150, (row + 1) * 1150]
        assert minimum["weight"] == 0 and maximum["weight"] == 1
        assert not minimum["legacy_keys_active"] and not maximum["legacy_keys_active"]
        assert all(weight == 0 for weight in minimum["artist_weights"].values())
        assert maximum["artist_weights"][compare.ARTIST_KEYS[skill]] == 1
        assert sum(maximum["artist_weights"].values()) == 1


def test_fixed_projection_maps_each_angle_to_exactly_one_image_row():
    metres_per_pixel = compare.ORTHO_WIDTH_M / compare.WIDTH
    assert compare.ROW_SPACING_M == pytest.approx(metres_per_pixel * compare.ROW_HEIGHT)
    image_height_m = metres_per_pixel * compare.HEIGHT
    assert compare.CAMERA_CENTRE_Y_M - image_height_m / 2 == pytest.approx(compare.BOTTOM_M)
    assert compare.HEIGHT == 3450 and compare.WIDTH == 1600
    for row in range(3):
        row_base = (2 - row) * compare.ROW_SPACING_M
        row_bottom, row_top = compare.BOTTOM_M + row_base, compare.BOTTOM_M + row_base + compare.ROW_SPACING_M
        assert row_bottom < row_base  # soles fit, not clipped by the bottom
        assert row_base + compare.CROP_MAX_Y_M < row_top
        assert row_base + 1.275 + .038 < row_top  # complete title fits too


def test_panel_bounds_reject_top_bottom_and_horizontal_clipping(candidate):
    p = candidate.primitives[0]
    faces = compare.visible_faces(p)
    panel = compare.panel_specs("quads")[0]
    vertices = compare.orient(p.positions, panel["yaw_degrees"], panel["x_offset_m"], panel["y_offset_m"])
    compare.checked_panel_bounds(vertices, faces, panel)
    for delta in ([0, 1, 0], [0, -1, 0], [-1, 0, 0], [1, 0, 0]):
        with pytest.raises(ValueError, match="fixed-scale panel"):
            compare.checked_panel_bounds(vertices + delta, faces, panel)


def test_crop_is_selected_once_from_rest_not_fitted_to_growth(candidate):
    p = candidate.primitives[0]
    before = compare.visible_faces(p)
    p.targets[compare.ARTIST_KEYS["glutes"]] *= 1000
    np.testing.assert_array_equal(compare.visible_faces(p), before)
    p.region[:] = compare._rig.contract.region_index("head")
    with pytest.raises(ValueError, match="no lower-body"):
        compare.visible_faces(p)


def test_offline_gallery_starts_new_side_pictures_and_keeps_history_explicit():
    html = compare.gallery_html()
    assert "<script" not in html
    assert "type=\"range\"" not in html
    assert "http://" not in html and "https://" not in html
    sources = re.findall(r'<img src="([^"]+)"', html)
    assert sources == [skill + ".png" for skill in compare.SKILLS]
    assert "translateY(-33.3333333333%)" in html
    assert "Left: minimum. Right: isolated maximum." in html
    assert "../2026-09-08-lower-muscles/index.html" in html
    assert "rejected for similar-looking muscle shapes" in html
    for skill in compare.SKILLS:
        assert f'id="{skill}"' in html and f'href="{skill}.png"' in html


@pytest.fixture
def scoped_paths(tmp_path, monkeypatch):
    directory = tmp_path.resolve() / "v2"
    directory.mkdir()
    source = directory / "muscles.source.glb"
    source.write_bytes(b"anatomy author's held source")
    (directory / "study.json").write_text('{"owned":"by anatomy author"}')
    monkeypatch.setattr(compare, "SOURCE", source)
    monkeypatch.setattr(compare, "DIRECTORY", directory)
    return source, directory


def test_source_and_anatomy_receipt_are_allowed_existing_inputs(scoped_paths):
    source, directory = scoped_paths
    assert compare.checked_paths(source, directory) == (source, directory)
    assert source.read_bytes() == b"anatomy author's held source"
    assert (directory / "study.json").read_text() == '{"owned":"by anatomy author"}'


@pytest.mark.parametrize("name", compare.OWNED_NAMES)
def test_every_existing_owned_output_is_preserved(scoped_paths, name):
    source, directory = scoped_paths
    (directory / name).write_bytes(b"existing result")
    with pytest.raises(ValueError, match="must not be overwritten"):
        compare.checked_paths(source, directory)
    assert (directory / name).read_bytes() == b"existing result"


def test_different_source_output_or_symlink_is_rejected(scoped_paths):
    source, directory = scoped_paths
    with pytest.raises(ValueError, match="declared v2 sculpt"):
        compare.checked_paths(source.with_name("old.source.glb"), directory)
    with pytest.raises(ValueError, match="declared v2 comparison"):
        compare.checked_paths(source, directory.parent)
    (directory / "quads.png").symlink_to(source)
    with pytest.raises(ValueError, match="must not be overwritten"):
        compare.checked_paths(source, directory)


def test_renderer_contains_no_body_generation_or_source_export_call():
    source = SCRIPT.read_text()
    for forbidden in ("rig_and_export(", "union_skin(", "anatomy(", "write_glb(", "write_source(", "bpy.ops.wm.save_as_mainfile"):
        assert forbidden not in source


@pytest.fixture(scope="module")
def rendered():
    path = compare.DIRECTORY / "views.json"
    if not path.exists():
        pytest.skip("Held v2 source has not yet been rendered")
    return json.loads(path.read_text())


def test_actual_render_receipt_pins_source_renderer_and_dependencies(rendered):
    assert rendered["source_sha256"] == compare.sha256(compare.SOURCE)
    assert rendered["renderer_sha256"] == compare.sha256(SCRIPT)
    assert rendered["inputs"] == compare.input_hashes(compare.SOURCE)
    assert rendered["camera"]["per_panel_fit"] is False
    assert rendered["camera"]["nonuniform_scale"] is False
    assert rendered["camera"]["view_angles_degrees"] == [45, 90, 135]
    assert rendered["legacy_growth_active"] is False
    for flag in ("art_approved", "in_game", "production_schema", "garment_conformance", "multidimensional_acceptance"):
        assert rendered[flag] is False
    environment = rendered["render_environment"]
    assert environment["blender_version"]
    assert environment["engine"] == "CYCLES"
    assert environment["samples"] == 16 and environment["seed"] == 0
    assert environment["denoising"] is True
    assert [environment["output_width"], environment["output_height"]] == [1600, 3450]
    assert environment["resolution_percentage"] == 100
    assert environment["pixel_aspect"] == [1, 1]
    assert environment["actual_camera_width_m"] == pytest.approx(compare.ORTHO_WIDTH_M, abs=1e-6)
    assert environment["actual_camera_height_m"] == pytest.approx(compare.ORTHO_WIDTH_M * compare.HEIGHT / compare.WIDTH, abs=1e-6)


def test_actual_images_are_complete_and_hash_pinned(rendered):
    from PIL import Image

    assert [row["skill"] for row in rendered["previews"]] == list(compare.SKILLS)
    for row in rendered["previews"]:
        path = compare.DIRECTORY / row["path"]
        assert row["sha256"] == compare.sha256(path)
        with Image.open(path) as image:
            assert image.size == (1600, 3450)
            image.verify()
        assert row["panels"] == compare.panel_specs(row["skill"])
        assert row["gallery_preview_row"] == "true-side"
        assert row["actual_exported_mesh"] is True
        assert row["in_game"] is False


def test_rendered_panel_bounds_match_actual_source_without_auto_fitting(rendered):
    document = compare._rig.gltf.read_glb(compare.SOURCE)
    p = compare.validate_candidate(document)
    faces = compare.visible_faces(p)
    for row in rendered["previews"]:
        expected = []
        for panel in compare.panel_specs(row["skill"]):
            actual = compare.orient(compare.isolated_positions(p, row["skill"], panel["weight"]),
                                    panel["yaw_degrees"], panel["x_offset_m"], panel["y_offset_m"])
            expected.append(compare.checked_panel_bounds(actual, faces, panel))
        assert row["visible_bounds_m"] == expected


def test_actual_gallery_is_the_checked_static_gallery(rendered):
    assert (compare.DIRECTORY / "index.html").read_text() == compare.gallery_html()
