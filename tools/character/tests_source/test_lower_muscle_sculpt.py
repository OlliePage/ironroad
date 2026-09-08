"""Distinct source-only muscle fields, not production or visual approval."""
from __future__ import annotations

import hashlib
import importlib.util
import json
from pathlib import Path

import numpy as np
import pytest

REPO = Path(__file__).resolve().parents[3]
SCRIPT = REPO / 'tools/character/blender/lower_muscle_sculpt.py'
spec = importlib.util.spec_from_file_location('lower_muscle_sculpt', SCRIPT)
sculpt = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sculpt)


@pytest.fixture
def cores():
    return np.array([[.10, .74, .075], [.10, .72, -.075],
                     [.09, .95, -.095], [.095, .35, -.06]])


@pytest.mark.parametrize('index,skill', list(enumerate(('quads', 'hamstrings', 'glutes', 'calves'))))
def test_distinct_anatomical_cores_move_only_their_named_key(cores, index, skill):
    fields = sculpt.muscle_fields(cores)
    delta = fields[sculpt.ARTIST_KEYS[skill]][index]
    assert np.linalg.norm(delta) > .02
    assert delta[2] > .02 if skill == 'quads' else delta[2] < -.02
    for other in sculpt.SKILLS:
        if other != skill:
            np.testing.assert_array_equal(fields[sculpt.ARTIST_KEYS[other]][index], 0)


def test_quad_lobes_differ_in_longitudinal_and_medial_lateral_shape():
    p = np.array([[.152, .72, .065], [.060, .605, .065],
                  [.060, .80, .065], [.10, .50, .06]])
    q = sculpt.muscle_fields(p)['artist_leg_quads']
    assert q[0, 0] > .006  # outer broad vastus
    assert q[1, 0] < -.003  # medial teardrop above the patella
    assert q[1, 2] > q[2, 2]  # lower, not another upper-thigh sphere
    np.testing.assert_array_equal(q[3], 0)


def test_glutes_stay_posterior_above_hamstrings_and_off_front_pelvis():
    p = np.array([[.10, .955, -.085], [.10, .71, -.075],
                  [.10, .96, .06], [.10, 1.08, .07]])
    fields = sculpt.muscle_fields(p)
    g, h = fields['artist_leg_glutes'], fields['artist_leg_hamstrings']
    assert g[0, 2] < -.03 and h[1, 2] < -.025
    np.testing.assert_array_equal(g[1:], 0)
    np.testing.assert_array_equal(h[[0, 2, 3]], 0)


def test_all_fields_preserve_stature_feet_knees_and_upper_body_exactly():
    x, y, z = np.meshgrid(np.linspace(-.8, .8, 17),
                          [0, .08, .18, .49, .50, .51, 1.10, 1.4, 1.8],
                          np.linspace(-.15, .15, 7))
    p = np.column_stack((x.ravel(), y.ravel(), z.ravel()))
    for delta in sculpt.muscle_fields(p).values():
        np.testing.assert_array_equal(delta, 0)


def test_fields_are_bilateral_and_have_no_vertical_displacement():
    rng = np.random.default_rng(701)
    p = rng.uniform([.005, .1, -.14], [.24, 1.1, .12], size=(6000, 3))
    mirrored = p.copy()
    mirrored[:, 0] *= -1
    a, b = sculpt.muscle_fields(p), sculpt.muscle_fields(mirrored)
    for key in a:
        np.testing.assert_array_equal(a[key][:, 1], 0)
        expected = a[key].copy()
        expected[:, 0] *= -1
        np.testing.assert_array_equal(b[key], expected)
        assert np.linalg.norm(a[key], axis=1).max() < .05


def test_joint_and_muscle_boundary_fields_are_continuous():
    y = np.linspace(.10, 1.13, 10001)
    for x, z in ((.10, -.07), (.06, .065), (.16, .025)):
        p = np.column_stack((np.full_like(y, x), y, np.full_like(y, z)))
        for delta in sculpt.muscle_fields(p).values():
            assert np.linalg.norm(np.diff(delta, axis=0), axis=1).max() < .0002


@pytest.mark.parametrize('bad', [[], [[1, 2]], [[1, np.nan, 3]], [[[1, 2, 3]]]])
def test_invalid_coordinates_fail(bad):
    with pytest.raises(ValueError, match='positions'):
        sculpt.muscle_fields(bad)


def test_field_authoring_takes_no_legacy_delta_input():
    import inspect
    assert list(inspect.signature(sculpt.muscle_fields).parameters) == ['positions']
    assert 'partition_lower_delta' not in inspect.getsource(sculpt.muscle_fields)


def test_actual_key_coordinates_survive_position_delta_float32_roundtrip():
    rng = np.random.default_rng(903)
    basis = rng.uniform([-.20, .1, -.1], [.2, 1.1, .1], (10000, 3)).astype(np.float32).astype(float)
    delta = rng.uniform(-.045, .045, basis.shape)
    delta[:, 1] = 0
    points = sculpt.key_coordinates_for_export(basis, delta)
    stored_delta = (points-basis).astype(np.float32)
    np.testing.assert_array_equal((basis+stored_delta).astype(np.float32), points.astype(np.float32))
    assert np.abs(points-(basis+delta)).max() <= sculpt.adapter.EXTRACTION_ATOL_M
    np.testing.assert_array_equal(points[:, 1], basis[:, 1])


@pytest.fixture(scope='module')
def exported():
    if not sculpt.OUT.is_file():
        pytest.skip('Distinct Blender muscle sculpt has not been generated yet')
    doc = sculpt._rig.gltf.read_glb(sculpt.OUT)
    receipt = json.loads(sculpt.OUT.with_name('study.json').read_text())
    return doc, receipt


def test_actual_export_pins_every_dependency_and_real_blender_key(exported):
    doc, receipt = exported
    assert hashlib.sha256(sculpt.OUT.read_bytes()).hexdigest() == receipt['sha256']
    authoring = receipt['authoring']
    assert authoring['field_method'] == 'independent_anatomical_displacement_fields'
    assert not authoring['art_approved'] and not authoring['production_schema']
    assert not authoring['legacy_partition']
    assert set(authoring['inputs']) == set(sculpt.INPUTS)
    for name, digest in authoring['inputs'].items():
        assert hashlib.sha256((REPO/name).read_bytes()).hexdigest() == digest, name
    for name, digest in authoring['actual_blender_key_positions_sha256'].items():
        p = doc.primitives[0]
        assert sculpt.adapter.array_sha256(p.positions+p.targets[name]) == digest


def test_export_preserves_v8_basis_and_every_legacy_field(exported):
    doc, _ = exported
    baseline = sculpt._rig.gltf.read_glb(REPO/'assets/character/sources/base_body.source.glb')
    sculpt.adapter.check_preserved_basis(doc, baseline)


def test_actual_artist_fields_are_not_relabelled_old_lower_growth(exported):
    doc, _ = exported
    p = doc.primitives[0]
    legacy = p.targets['ir_mass_lower']
    for key in sculpt.ARTIST_KEYS.values():
        delta = p.targets[key]
        # Old partition vectors are scalar multiples of one radial field.
        # New muscle-specific shape directions must actually differ.
        active = np.linalg.norm(delta, axis=1) > .002
        cross = np.linalg.norm(np.cross(delta[active], legacy[active]), axis=1)
        assert np.count_nonzero(cross > 1e-5) > 30, key
    assert not np.allclose(sum(p.targets[k] for k in sculpt.ARTIST_KEYS.values()), legacy, atol=.001)


def test_glute_lower_transition_does_not_reverse_rest_triangle_normals(exported):
    from ironroad_character import geometry
    doc, _ = exported
    p = doc.primitives[0]
    reference = geometry.face_normals(p.positions, p.indices)
    for controls in ((0, 0, 1, 0), (1, 1, 1, 1)):
        positions = sculpt.evaluate_study(p, dict(zip(sculpt.SKILLS, controls)))
        normals = geometry.face_normals(positions, p.indices)
        dots = np.einsum('ij,ij->i', reference, normals)
        assert np.all(dots >= 0), np.flatnonzero(dots < 0).tolist()


def test_exported_protected_regions_and_zero_controls_are_exact(exported):
    doc, _ = exported
    p = doc.primitives[0]
    fixed = (p.positions[:, 1] <= .18) | (p.positions[:, 1] >= 1.09)
    for key in sculpt.ARTIST_KEYS.values():
        np.testing.assert_array_equal(p.targets[key][fixed], 0)
        np.testing.assert_array_equal(p.targets[key][:, 1], 0)
    np.testing.assert_array_equal(sculpt.evaluate_study(p, dict.fromkeys(sculpt.SKILLS, 0)), p.positions)
