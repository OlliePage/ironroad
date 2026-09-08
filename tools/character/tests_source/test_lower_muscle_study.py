"""Source-only independent leg controls; not production growth conformance.

Pure/adapter checks run without Blender. Exported checks inspect the real
Blender-generated study when present, and fail malformed/pinned evidence.
They do not replace source, garment, posed or multidimensional acceptance.
"""
from __future__ import annotations

import copy
import hashlib
import importlib.util
import json
from pathlib import Path
from types import SimpleNamespace

import numpy as np
import pytest

REPO = Path(__file__).resolve().parents[3]
SCRIPT = REPO / "tools/character/blender/lower_muscle_study.py"
spec = importlib.util.spec_from_file_location("lower_muscle_study", SCRIPT)
study = importlib.util.module_from_spec(spec)
spec.loader.exec_module(study)
from ironroad_character import appearance, geometry, gltf


@pytest.fixture
def landmarks():
    # Unambiguous muscle interiors, followed by deliberately unassigned areas.
    return np.array([
        [.10, .70, .065],   # anterior thigh: quadriceps
        [.10, .70, -.075],  # posterior thigh: hamstrings
        [.10, .98, -.08],   # posterior pelvis: glutes
        [.10, .35, -.07],   # posterior lower leg: calves
        [.10, 1.02, .06],   # anterior pelvis, never quadriceps
        [.10, 1.10, .06],   # anterior low torso
        [.10, .35, .05],    # tibial front, never calf
        [.10, .08, .06],    # foot/ankle
    ], dtype=float)


@pytest.mark.parametrize("index,skill", list(enumerate(study.SKILLS)))
def test_named_anatomical_interiors_are_independent(landmarks, index, skill):
    weights = study.partition_weights(landmarks)
    assert weights[skill][index] == 1
    for other in (*study.SKILLS, study.RESIDUAL):
        if other != skill:
            assert weights[other][index] == 0


def test_anterior_pelvis_low_torso_tibial_front_and_feet_stay_unassigned(landmarks):
    weights = study.partition_weights(landmarks)
    np.testing.assert_array_equal(weights[study.RESIDUAL][4:], 1)
    for skill in study.SKILLS:
        np.testing.assert_array_equal(weights[skill][4:], 0)


def test_dense_partition_is_nonnegative_and_unity_with_remainder():
    y, z = np.meshgrid(np.linspace(0, 1.8, 361), np.linspace(-.2, .2, 81))
    p = np.column_stack((np.full(y.size, .1), y.ravel(), z.ravel()))
    weights = study.partition_weights(p)
    for values in weights.values():
        assert np.all(np.isfinite(values))
        assert np.all(values >= 0)
        assert np.all(values <= 1)
    np.testing.assert_allclose(sum(weights.values()), 1, rtol=0, atol=5e-16)


def test_masks_are_bilaterally_symmetric_and_smooth():
    y = np.linspace(.1, 1.15, 4001)
    p = np.column_stack((np.full_like(y, .1), y, np.full_like(y, -.015)))
    other_side = p.copy()
    other_side[:, 0] *= -1
    a, b = study.partition_weights(p), study.partition_weights(other_side)
    for skill in a:
        np.testing.assert_array_equal(a[skill], b[skill])
        assert np.abs(np.diff(a[skill])).max() < .02
    # Front/back feather crosses the side of a thigh without a sign step.
    p[:, 1] = .72
    p[:, 2] = np.linspace(-.06, .04, len(p))
    for values in study.partition_weights(p).values():
        assert np.abs(np.diff(values)).max() < .002


def test_fields_plus_unassigned_recover_legacy_without_relabelling_it(landmarks):
    lower = np.tile([.012, 0, .021], (len(landmarks), 1))
    fields, residual = study.partition_lower_delta(landmarks, lower)
    np.testing.assert_allclose(sum(fields.values()) + residual, lower, rtol=0, atol=1e-17)
    np.testing.assert_array_equal(residual[4:], lower[4:])
    assert set(fields) == set(study.ARTIST_KEYS.values())
    assert not any(name.startswith("ir_") for name in fields)
    assert study.RESIDUAL not in fields


@pytest.mark.parametrize("skill", study.SKILLS)
@pytest.mark.parametrize("level", [1, 2, 25, 50, 75, 98, 99])
def test_each_current_level_projects_without_averaging(skill, level):
    levels = {name: 1 for name in study.SKILLS}
    levels[skill] = level
    controls = study.controls_from_levels(levels)
    assert controls[skill] == appearance.display(appearance.u(level)) / 1000
    assert all(controls[name] == 0 for name in study.SKILLS if name != skill)
    levels.update(chest=99, endurance=99, prayer=99)
    assert study.controls_from_levels(levels) == controls


def test_level_decline_reduces_only_its_own_control():
    levels = dict.fromkeys(study.SKILLS, 99)
    before = study.controls_from_levels(levels)
    levels["calves"] = 1
    after = study.controls_from_levels(levels)
    assert before["calves"] == 1 and after["calves"] == 0
    assert all(after[name] == before[name] for name in study.SKILLS if name != "calves")


@pytest.mark.parametrize("bad", [0, 100, -1, 50.0, True, "50", None, np.nan])
def test_invalid_current_levels_fail(bad):
    levels = dict.fromkeys(study.SKILLS, 1)
    levels["calves"] = bad
    with pytest.raises(ValueError, match="calves level"):
        study.controls_from_levels(levels)


def test_canonical_quads_id_is_not_upstream_quadriceps_alias():
    levels = dict.fromkeys(study.SKILLS, 1)
    levels["quadriceps"] = levels.pop("quads")
    with pytest.raises(ValueError, match="Missing current level for quads"):
        study.controls_from_levels(levels)


@pytest.fixture
def primitive(landmarks):
    lower = np.tile([.012, 0, .021], (len(landmarks), 1))
    fields, _ = study.partition_lower_delta(landmarks, lower)
    return SimpleNamespace(positions=landmarks.copy(), targets={
        **fields, "ir_mass_lower": lower,
        # Poison unrelated keys: a study implementation that applies legacy
        # mass/lean or a remainder will fail its isolation/endpoint tests.
        "ir_mass_upper": np.full_like(lower, 10),
        "ir_lean": np.full_like(lower, 20),
        study.RESIDUAL: np.full_like(lower, 30),
    })


def test_zero_controls_are_exact_basis_and_never_mutate_input(primitive):
    before = copy.deepcopy(primitive)
    actual = study.evaluate_study(primitive, dict.fromkeys(study.SKILLS, 0))
    np.testing.assert_array_equal(actual, primitive.positions)
    actual[0] += 1
    np.testing.assert_array_equal(primitive.positions, before.positions)
    for name in primitive.targets:
        np.testing.assert_array_equal(primitive.targets[name], before.targets[name])


@pytest.mark.parametrize("skill", study.SKILLS)
def test_one_control_only_adds_its_actual_artist_delta(primitive, skill):
    controls = dict.fromkeys(study.SKILLS, 0)
    controls[skill] = .75
    np.testing.assert_array_equal(
        study.evaluate_study(primitive, controls),
        primitive.positions + .75 * primitive.targets[study.ARTIST_KEYS[skill]],
    )


def test_all_controls_exclude_legacy_double_growth_and_unassigned_remainder(primitive):
    actual = study.evaluate_study(primitive, dict.fromkeys(study.SKILLS, 1))
    expected = primitive.positions + sum(primitive.targets[name] for name in study.ARTIST_KEYS.values())
    np.testing.assert_allclose(actual, expected, rtol=0, atol=1e-16)
    np.testing.assert_array_equal(actual[4:], primitive.positions[4:])
    assert not np.array_equal(actual, primitive.positions + primitive.targets["ir_mass_lower"])


@pytest.mark.parametrize("bad", [-.01, 1.01, True, np.nan, np.inf, "1", None])
def test_invalid_controls_fail(primitive, bad):
    controls = dict.fromkeys(study.SKILLS, 0)
    controls["quads"] = bad
    with pytest.raises(ValueError, match="quads control"):
        study.evaluate_study(primitive, controls)


def test_missing_or_extra_controls_and_missing_artist_targets_fail(primitive):
    controls = dict.fromkeys(study.SKILLS, 0)
    for invalid in ({}, {**controls, "mass_lower": 1}):
        with pytest.raises(ValueError, match="exactly the four"):
            study.evaluate_study(primitive, invalid)
    del primitive.targets[study.ARTIST_KEYS["calves"]]
    with pytest.raises(ValueError, match="Missing actual artist"):
        study.evaluate_study(primitive, controls)


@pytest.mark.parametrize("bad", [[], [[1, 2]], [[[1, 2, 3]]], [[1, 2, np.nan]], [[1, np.inf, 3]]])
def test_malformed_positions_fail(bad):
    with pytest.raises(ValueError, match="positions"):
        study.partition_weights(bad)


def test_mismatched_delta_vertices_fail(landmarks):
    with pytest.raises(ValueError, match="vertex count"):
        study.partition_lower_delta(landmarks, np.zeros((len(landmarks) + 1, 3)))


class FakeKeyData:
    def __init__(self, canonical):
        self.co = np.asarray([study._rig.to_blender(p) for p in canonical], dtype=np.float32)

    def __len__(self):
        return len(self.co)

    def foreach_get(self, name, output):
        assert name == "co"
        output[:] = self.co.ravel()


def fake_key(name, positions):
    return SimpleNamespace(name=name, data=FakeKeyData(positions))


@pytest.fixture
def blender_adapter_fixture(landmarks):
    basis = landmarks.astype(np.float32).astype(np.float64)
    keys = {"Basis": fake_key("Basis", basis)}
    for index, name in enumerate(study.ARTIST_KEYS.values()):
        # Not the partition formula: this proves extraction reads the actual
        # coordinates, rather than regenerating assumed deltas from names.
        keys[name] = fake_key(name, basis + [0, 0, .003 * (index + 1)])
    mesh = SimpleNamespace(shape_keys=SimpleNamespace(reference_key=keys["Basis"], key_blocks=keys))
    primitive = SimpleNamespace(positions=basis, targets={"ir_mass_lower": np.zeros_like(basis)})
    return SimpleNamespace(primitives=[primitive]), mesh


def test_adapter_extracts_actual_blender_coordinates_not_assumed_fields(blender_adapter_fixture):
    document, mesh = blender_adapter_fixture
    before = document.primitives[0].targets["ir_mass_lower"].copy()
    study.append_artist_targets(document, mesh)
    p = document.primitives[0]
    for name in study.ARTIST_KEYS.values():
        actual_key = study.blender_key_positions(mesh, name)
        np.testing.assert_array_equal(p.targets[name], actual_key - p.positions)
        assert study.array_sha256(p.positions + p.targets[name]) == study.array_sha256(actual_key)
    np.testing.assert_array_equal(p.targets["ir_mass_lower"], before)


def test_adapter_rejects_changed_basis_without_partial_mutation(blender_adapter_fixture):
    document, mesh = blender_adapter_fixture
    document.primitives[0].positions[0, 0] += .01
    with pytest.raises(ValueError, match="basis differs"):
        study.append_artist_targets(document, mesh)
    assert set(document.primitives[0].targets) == {"ir_mass_lower"}


def test_adapter_rejects_missing_block_without_partial_mutation(blender_adapter_fixture):
    document, mesh = blender_adapter_fixture
    del mesh.shape_keys.key_blocks[study.ARTIST_KEYS["calves"]]
    with pytest.raises(ValueError, match="Missing Blender key block"):
        study.append_artist_targets(document, mesh)
    assert set(document.primitives[0].targets) == {"ir_mass_lower"}


def test_adapter_never_overwrites_an_exported_target(blender_adapter_fixture):
    document, mesh = blender_adapter_fixture
    study.append_artist_targets(document, mesh)
    with pytest.raises(ValueError, match="already exported"):
        study.append_artist_targets(document, mesh)


def test_output_is_scoped_and_never_overwrites(tmp_path, monkeypatch):
    destination = tmp_path.resolve() / "muscles.source.glb"
    monkeypatch.setattr(study, "OUT", destination)
    assert study.checked_output(destination) == destination
    with pytest.raises(ValueError, match="declared"):
        study.checked_output(destination.parent / "base_body.source.glb")
    destination.write_bytes(b"existing work")
    with pytest.raises(ValueError, match="overwritten"):
        study.checked_output(destination)
    assert destination.read_bytes() == b"existing work"


@pytest.fixture
def preservation_pair():
    basis = np.array([[0, 0, 0], [1, 0, 0], [0, 1, 0], [0, 0, 1]], dtype=float)
    p = gltf.Primitive(name="body", positions=basis,
        indices=np.array([[0, 1, 2], [0, 3, 1], [1, 3, 2], [0, 2, 3]]),
        normals=np.ones((4, 3)), texcoords=np.zeros((4, 2)),
        joints=np.zeros((4, 4), dtype=int), weights=np.tile([1., 0, 0, 0], (4, 1)),
        region=np.zeros(4, dtype=np.uint8), material="skin",
        targets={name: np.zeros_like(basis) for name in study._rig.SOURCE_TARGETS})
    baseline = gltf.Document(primitives=[p], skeleton=study._rig.registry_skeleton(), sockets=[], clips=[], extras={},
        materials={"skin": {"baseColorTexture": b"unchanged palette"}})
    derived = copy.deepcopy(baseline)
    derived.primitives[0].targets.update({name: np.zeros_like(basis) for name in study.ARTIST_KEYS.values()})
    return derived, baseline


def test_basis_preservation_accepts_only_four_added_artist_targets(preservation_pair):
    study.check_preserved_basis(*preservation_pair)


@pytest.mark.parametrize("name", ["positions", "indices", "normals", "texcoords", "joints", "weights", "region"])
def test_basis_preservation_rejects_geometry_uv_skin_or_region_changes(preservation_pair, name):
    derived, baseline = preservation_pair
    getattr(derived.primitives[0], name).flat[0] += 1
    with pytest.raises(ValueError, match="baseline " + name):
        study.check_preserved_basis(derived, baseline)


@pytest.mark.parametrize("name", study._rig.SOURCE_TARGETS)
def test_basis_preservation_rejects_changes_to_any_legacy_source_key(preservation_pair, name):
    derived, baseline = preservation_pair
    derived.primitives[0].targets[name][0, 0] = 1
    with pytest.raises(ValueError, match="legacy target " + name):
        study.check_preserved_basis(derived, baseline)


def test_basis_preservation_rejects_extra_residual_key_or_changed_surface(preservation_pair):
    derived, baseline = preservation_pair
    derived.primitives[0].targets[study.RESIDUAL] = np.zeros((4, 3))
    with pytest.raises(ValueError, match="only the four"):
        study.check_preserved_basis(derived, baseline)
    del derived.primitives[0].targets[study.RESIDUAL]
    derived.materials["skin"]["baseColorTexture"] = b"a different palette"
    with pytest.raises(ValueError, match="surface material"):
        study.check_preserved_basis(derived, baseline)


@pytest.fixture(scope="module")
def exported():
    if not study.OUT.exists():
        pytest.skip("Blender source study has not been generated yet")
    source = gltf.read_glb(study.OUT)
    # The codec wraps asset.extras.ironroad on read; never write that wrapper
    # back as a second nested authoring payload.
    source.extras = source.extras["ironroad"]
    receipt = json.loads((study.OUT.parent / "study.json").read_text())
    return source, receipt


def test_export_has_exact_artist_and_legacy_keys_and_honest_metadata(exported):
    doc, receipt = exported
    p = doc.primitives[0]
    assert set(p.targets) == set(study._rig.SOURCE_TARGETS) | set(study.ARTIST_KEYS.values())
    authoring = doc.extras["authoring"]
    assert authoring["experimental_lower_muscles"] is True
    assert authoring["stage"] == 2
    for key in ("art_approved", "in_game", "production_schema"):
        assert authoring[key] is False
    assert receipt["sha256"] == hashlib.sha256(study.OUT.read_bytes()).hexdigest()
    assert authoring == receipt["authoring"]
    assert authoring["inputs"] == study.input_hashes()


def test_exported_key_positions_match_actual_blender_key_digests(exported):
    doc, _ = exported
    p = doc.primitives[0]
    recorded = doc.extras["authoring"]["actual_blender_key_positions_sha256"]
    for name in study.ARTIST_KEYS.values():
        assert study.array_sha256(p.positions + p.targets[name]) == recorded[name]


def test_four_actual_mesh_comparisons_are_labelled_and_pinned(exported):
    from PIL import Image

    _, receipt = exported
    assert {preview["skill"] for preview in receipt["previews"]} == set(study.SKILLS)
    for preview in receipt["previews"]:
        path = study.OUT.parent / preview["path"]
        assert hashlib.sha256(path.read_bytes()).hexdigest() == preview["sha256"]
        with Image.open(path) as image:
            assert image.size == (1600, 1100)
        assert preview["views"] == ["FRONT 0", "FRONT 1", "REAR 0", "REAR 1"]
        assert preview["actual_exported_mesh"] is True
        for key in ("legacy_keys_active", "legacy_unassigned_active", "in_game", "art_approved"):
            assert preview[key] is False


def test_exported_partition_residual_is_measured_not_a_control(exported):
    doc, receipt = exported
    metrics = study.study_metrics(doc.primitives[0])
    assert metrics == receipt["roundtrip_checks"]
    assert metrics["legacy_unassigned_maximum_m"] > .001
    assert metrics["legacy_unassigned_vertices"] > 0
    assert metrics["legacy_unassigned_is_exported_or_activated"] is False
    assert metrics["regional_growth_conformance"] is False
    assert metrics["garment_conformance"] is False
    assert metrics["multidimensional_acceptance"] is False


def test_exported_base_is_closed_grounded_and_canonical_without_new_regions(exported):
    doc, _ = exported
    p = doc.primitives[0]
    ok, reason = geometry.is_closed_manifold(p.positions, p.indices)
    assert ok, reason
    assert geometry.signed_volume(p.positions, p.indices) > 0
    assert p.positions[:, 1].max() == pytest.approx(1.8, abs=1e-6)
    assert p.positions[:, 1].min() == pytest.approx(0, abs=1e-8)
    assert len(doc.skeleton.names) == 26
    assert set(np.unique(p.region)) == set(range(17))
    expected = study._rig.registry_skeleton()
    assert doc.skeleton.names == expected.names
    np.testing.assert_allclose(doc.skeleton.rest_positions, expected.rest_positions, rtol=0, atol=1e-7)
    np.testing.assert_array_equal(doc.skeleton.rest_rotations, expected.rest_rotations)
    assert p.texcoords is not None
    assert doc.materials[p.material]["baseColorTexture"]


@pytest.mark.parametrize("skill", study.SKILLS)
def test_exported_isolated_growth_keeps_stature_and_both_feet(exported, skill):
    doc, _ = exported
    p = doc.primitives[0]
    zero = dict.fromkeys(study.SKILLS, 0)
    np.testing.assert_array_equal(study.evaluate_study(p, zero), p.positions)
    controls = {**zero, skill: 1}
    grown = study.evaluate_study(p, controls)
    np.testing.assert_array_equal(grown[:, 1], p.positions[:, 1])
    for foot in ("foot_L", "foot_R"):
        mask = p.region == study._rig.contract.region_index(foot)
        assert np.any(mask)
        np.testing.assert_array_equal(grown[mask], p.positions[mask])
    assert np.linalg.norm(grown - p.positions, axis=1).max() > .001
