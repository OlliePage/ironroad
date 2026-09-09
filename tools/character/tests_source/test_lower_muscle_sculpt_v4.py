"""Actual rounded source geometry, not shader-only or production approval."""
from __future__ import annotations

import hashlib
import importlib.util
import json
from pathlib import Path

import numpy as np
import pytest

REPO = Path(__file__).resolve().parents[3]
SCRIPT = REPO/'tools/character/blender/lower_muscle_sculpt_v4.py'
spec = importlib.util.spec_from_file_location('lower_muscle_sculpt_v4', SCRIPT)
sculpt = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sculpt)


@pytest.fixture(scope='module')
def rounded():
    doc = sculpt._rig.gltf.read_glb(sculpt.V3_SOURCE)
    p = doc.primitives[0]
    basis, fields = sculpt.sculpt_mesh(p.positions, p.indices)
    return p, basis, fields


def test_old_v3_author_and_source_remain_pinned():
    assert hashlib.sha256(sculpt.V3_SOURCE.read_bytes()).hexdigest() == sculpt.V3_SOURCE_SHA256
    assert hashlib.sha256((REPO/sculpt.v3.INPUTS[0]).read_bytes()).hexdigest() == sculpt.V3_AUTHOR_SHA256


def test_rounding_is_a_real_local_xyz_basis_edit_with_fixed_stature(rounded):
    p, basis, _ = rounded
    assert np.linalg.norm(basis-p.positions, axis=1).max() > .02
    protected = ~sculpt.edit_domain(p.positions)
    np.testing.assert_array_equal(basis[protected], p.positions[protected])
    assert np.abs(basis[:, 1]-p.positions[:, 1]).max() > .005
    assert basis[:, 1].min() == p.positions[:, 1].min()
    assert basis[:, 1].max() == p.positions[:, 1].max()


def test_basis_rounding_does_not_obtain_smoothness_by_body_volume_loss(rounded):
    p, basis, _ = rounded
    ratio = sculpt.geometry.signed_volume(basis, p.indices)/sculpt.geometry.signed_volume(p.positions, p.indices)
    assert ratio > .999


@pytest.mark.parametrize('skill', ('quads', 'hamstrings', 'glutes'))
def test_strong_peak_and_growth_volume_are_retained(rounded, skill):
    p, basis, fields = rounded
    key = sculpt.ARTIST_KEYS[skill]
    old = p.targets[key]
    ratio = np.linalg.norm(fields[key], axis=1).max()/np.linalg.norm(old, axis=1).max()
    expected = .9595995261872847 if skill == 'glutes' else 1
    assert ratio == pytest.approx(expected, abs=1e-6)
    old_gain = sculpt.geometry.signed_volume(p.positions+old, p.indices)-sculpt.geometry.signed_volume(p.positions, p.indices)
    gain = sculpt.geometry.signed_volume(basis+fields[key], p.indices)-sculpt.geometry.signed_volume(basis, p.indices)
    assert gain > .98*old_gain
    assert not np.array_equal(fields[key], old)


def test_calf_geometry_and_growth_stay_exactly_v3(rounded):
    p, basis, fields = rounded
    mask = p.positions[:, 1] <= .515
    np.testing.assert_array_equal(basis[mask], p.positions[mask])
    np.testing.assert_array_equal(fields['artist_leg_calves'], p.targets['artist_leg_calves'])


def test_target_edits_keep_protected_vertices_fixed(rounded):
    p, _, fields = rounded
    for key, delta in fields.items():
        np.testing.assert_array_equal(delta[~sculpt.edit_domain(p.positions)], p.targets[key][~sculpt.edit_domain(p.positions)])


def test_exact_selected_collar8_geometry_without_prototype_file_dependencies(rounded):
    _, basis, fields = rounded
    arrays = {'Basis': basis, **fields}
    for name, expected in sculpt.SELECTED_PROTOTYPE['float32_array_sha256'].items():
        assert sculpt.adapter.array_sha256(arrays[name]) == expected
    assert all('/tmp/' not in path for path in sculpt.INPUTS)


def test_geometric_collars_can_blend_across_old_zero_delta_neighbours(rounded):
    p, _, fields = rounded
    for skill in ('quads', 'hamstrings', 'glutes'):
        name = sculpt.ARTIST_KEYS[skill]
        old_zero = np.linalg.norm(p.targets[name], axis=1) == 0
        new_active = np.linalg.norm(fields[name], axis=1) > sculpt.adapter.EXTRACTION_ATOL_M
        assert np.any(old_zero & new_active & sculpt.edit_domain(p.positions))


def test_new_basis_absolute_surface_health_not_old_asset_edge_ratio(rounded):
    p, basis, _ = rounded
    edges, _, _ = sculpt._mesh_adjacency(p.positions, p.indices)
    lengths = np.linalg.norm(basis[edges[:, 0]]-basis[edges[:, 1]], axis=1)
    triangles = basis[p.indices]
    areas = np.linalg.norm(np.cross(triangles[:, 1]-triangles[:, 0], triangles[:, 2]-triangles[:, 0]), axis=1)/2
    assert lengths.min() >= .001
    assert areas.min() >= .0000001


def test_geometric_rounding_is_deterministic(rounded):
    p, basis, fields = rounded
    again, repeat = sculpt.sculpt_mesh(p.positions, p.indices)
    np.testing.assert_array_equal(again, basis)
    for key in fields:
        np.testing.assert_array_equal(repeat[key], fields[key])


def test_legacy_buffer_can_reconstruct_real_float32_key_coordinates(rounded):
    p, basis, _ = rounded
    for name in sculpt.LEGACY_KEYS:
        points = sculpt.v3.key_coordinates_for_export(basis, p.targets[name])
        np.testing.assert_array_equal((basis+p.targets[name]).astype(np.float32), points.astype(np.float32))


def test_quintic_transition_has_zero_endpoint_first_and_second_derivative():
    x = np.array([-1, 0, 1e-6, 1-1e-6, 1, 2])
    s = sculpt.smooth5(0, 1, x)
    assert s[0] == s[1] == 0 and s[-1] == s[-2] == 1
    assert s[2] < 1e-16 and 1-s[3] < 1e-14


@pytest.fixture(scope='module')
def exported():
    if not sculpt.OUT.is_file():
        pytest.skip('Fresh rounded Blender source has not been exported yet')
    return sculpt._rig.gltf.read_glb(sculpt.OUT), json.loads(sculpt.OUT.with_name('study.json').read_text())


def test_actual_export_pins_dependencies_and_every_real_key_coordinate(exported):
    doc, receipt = exported
    assert hashlib.sha256(sculpt.OUT.read_bytes()).hexdigest() == receipt['sha256']
    for name, digest in receipt['authoring']['inputs'].items():
        assert hashlib.sha256((REPO/name).read_bytes()).hexdigest() == digest
    p = doc.primitives[0]
    for name, digest in receipt['authoring']['actual_blender_key_positions_sha256'].items():
        coordinates = p.positions if name == 'Basis' else p.positions+p.targets[name]
        assert sculpt.adapter.array_sha256(coordinates) == digest


def test_actual_export_preserves_non_position_shell_fields_and_legacy_buffers(exported):
    doc, _ = exported
    baseline = sculpt._rig.gltf.read_glb(sculpt.V3_SOURCE)
    sculpt.check_preserved_shell(doc, baseline)
    np.testing.assert_array_equal(doc.primitives[0].targets['artist_leg_calves'], baseline.primitives[0].targets['artist_leg_calves'])


def test_actual_basis_and_morphs_match_reproducible_geometric_authoring(exported, rounded):
    doc, receipt = exported
    _, basis, fields = rounded
    np.testing.assert_array_equal(doc.primitives[0].positions, basis)
    for name, field in fields.items():
        np.testing.assert_array_equal(doc.primitives[0].targets[name], field)
    assert receipt['authoring']['anatomical_sculpt_version'] == 4
    assert receipt['authoring']['local_basis_correction'] is True
    assert not receipt['authoring']['art_approved']
    assert not receipt['authoring']['production_schema']
    assert not receipt['authoring']['prototype_only']
    assert receipt['authoring']['fresh_blender_export']
    assert receipt['authoring']['source_method'] == 'actual_blender_key_blocks'


def test_actual_basis_normals_are_recomputed_geometry(exported):
    doc, _ = exported
    p = doc.primitives[0]
    expected = sculpt.geometry.vertex_normals(p.positions, p.indices).astype(np.float32)
    np.testing.assert_allclose(p.normals, expected, atol=2e-7, rtol=0)
