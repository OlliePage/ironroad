"""Stronger source-only leg fields; v2 history and production stay unchanged."""
from __future__ import annotations

import hashlib
import importlib.util
import json
from pathlib import Path

import numpy as np
import pytest

REPO = Path(__file__).resolve().parents[3]
SCRIPT = REPO/'tools/character/blender/lower_muscle_sculpt_v3.py'
spec = importlib.util.spec_from_file_location('lower_muscle_sculpt_v3', SCRIPT)
sculpt = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sculpt)


@pytest.fixture(scope='module')
def v2_primitive():
    return sculpt._rig.gltf.read_glb(sculpt.V2_SOURCE).primitives[0]


@pytest.mark.parametrize('skill', ['quads', 'hamstrings'])
def test_quads_and_hamstrings_double_only_the_previous_displacement(skill):
    rng = np.random.default_rng(902)
    p = rng.uniform([-.23, .1, -.14], [.23, 1.1, .12], (3000, 3))
    key = sculpt.ARTIST_KEYS[skill]
    np.testing.assert_array_equal(sculpt.muscle_fields(p)[key],
                                  2*sculpt.v2.muscle_fields(p)[key])


def test_calf_field_remains_exactly_v2():
    rng = np.random.default_rng(913)
    p = rng.uniform([-.23, .1, -.14], [.23, 1.1, .12], (3000, 3))
    key = sculpt.ARTIST_KEYS['calves']
    np.testing.assert_array_equal(sculpt.muscle_fields(p)[key], sculpt.v2.muscle_fields(p)[key])


def test_glute_envelope_is_twice_v2_without_uniformly_amplifying_the_old_shelf(v2_primitive):
    p = v2_primitive.positions
    old = v2_primitive.targets['artist_leg_glutes']
    actual = sculpt.muscle_fields(p)['artist_leg_glutes']
    ratio = np.linalg.norm(actual, axis=1).max()/np.linalg.norm(old, axis=1).max()
    assert ratio == pytest.approx(2, abs=1e-12)
    assert not np.allclose(actual, 2*old, atol=.001)
    # The longer outer feather is a shape change, not a renamed multiplier.
    outer_lower = np.array([[.09, .82, -.09], [.09, .875, -.09]])
    old_lower = sculpt.v2.muscle_fields(outer_lower)['artist_leg_glutes']
    new_lower = sculpt.muscle_fields(outer_lower)['artist_leg_glutes']
    np.testing.assert_array_equal(old_lower, 0)
    assert new_lower[0, 2] < -.01 and new_lower[1, 2] < new_lower[0, 2]


def test_field_values_do_not_depend_on_batch_shape_or_vertex_order(v2_primitive):
    p = v2_primitive.positions[[884, 3800, 4207, 3391, 3817, 3818, 3809, 3632]]
    batch = sculpt.muscle_fields(p)
    singles = [sculpt.muscle_fields(row[None, :]) for row in p]
    permuted = sculpt.muscle_fields(p[::-1])
    for key in sculpt.ARTIST_KEYS.values():
        np.testing.assert_array_equal(batch[key], np.vstack([row[key] for row in singles]))
        np.testing.assert_array_equal(batch[key], permuted[key][::-1])


@pytest.mark.parametrize('index,skill', list(enumerate(('quads', 'hamstrings', 'glutes', 'calves'))))
def test_named_cores_stay_independent(index, skill):
    cores = np.array([[.10, .74, .075], [.10, .72, -.075],
                      [.09, .95, -.095], [.095, .35, -.06]])
    fields = sculpt.muscle_fields(cores)
    assert np.linalg.norm(fields[sculpt.ARTIST_KEYS[skill]][index]) > .02
    for other in sculpt.SKILLS:
        if other != skill:
            np.testing.assert_array_equal(fields[sculpt.ARTIST_KEYS[other]][index], 0)


def test_glute_cleft_and_anterior_pelvis_stay_out_of_the_lower_feather():
    p = np.array([[0, .875, -.066], [.02, .875, -.065], [.10, .96, .06], [.1, 1.07, .07]])
    np.testing.assert_array_equal(sculpt.muscle_fields(p)['artist_leg_glutes'], 0)


def test_all_fields_keep_stature_feet_knees_and_upper_body_fixed():
    x, y, z = np.meshgrid(np.linspace(-.8, .8, 17),
                          [0, .08, .18, .49, .50, .51, 1.10, 1.4, 1.8],
                          np.linspace(-.15, .15, 7))
    p = np.column_stack((x.ravel(), y.ravel(), z.ravel()))
    for delta in sculpt.muscle_fields(p).values():
        np.testing.assert_array_equal(delta, 0)


def test_all_fields_are_bilateral_without_vertical_displacement():
    rng = np.random.default_rng(976)
    p = rng.uniform([.005, .1, -.14], [.24, 1.1, .12], size=(5000, 3))
    mirror = p.copy()
    mirror[:, 0] *= -1
    a, b = sculpt.muscle_fields(p), sculpt.muscle_fields(mirror)
    for key in a:
        np.testing.assert_array_equal(a[key][:, 1], 0)
        expected = a[key].copy()
        expected[:, 0] *= -1
        np.testing.assert_array_equal(b[key], expected)


def test_longitudinal_and_medial_feathers_are_continuous():
    y = np.linspace(.10, 1.13, 10001)
    for x, z in ((.10, -.07), (.06, .065), (.16, .025), (.035, -.065)):
        p = np.column_stack((np.full_like(y, x), y, np.full_like(y, z)))
        for delta in sculpt.muscle_fields(p).values():
            assert np.linalg.norm(np.diff(delta, axis=0), axis=1).max() < .00045


def test_float32_key_stability_also_covers_the_stronger_displacements():
    rng = np.random.default_rng(901)
    basis = rng.uniform([-.2, .1, -.1], [.2, 1.1, .1], (10000, 3)).astype(np.float32).astype(float)
    delta = rng.uniform(-.09, .09, basis.shape)
    delta[:, 1] = 0
    points = sculpt.key_coordinates_for_export(basis, delta)
    stored = (points-basis).astype(np.float32)
    np.testing.assert_array_equal((basis+stored).astype(np.float32), points.astype(np.float32))
    assert np.abs(points-basis-delta).max() <= sculpt.adapter.EXTRACTION_ATOL_M


def test_v2_author_source_and_receipt_remain_pinned():
    assert hashlib.sha256((REPO/sculpt.v2.INPUTS[0]).read_bytes()).hexdigest() == sculpt.V2_AUTHOR_SHA256
    assert hashlib.sha256(sculpt.V2_SOURCE.read_bytes()).hexdigest() == sculpt.V2_SOURCE_SHA256
    old_receipt = json.loads(sculpt.V2_SOURCE.with_name('study.json').read_text())
    assert old_receipt['sha256'] == sculpt.V2_SOURCE_SHA256
    assert old_receipt['authoring']['inputs'][sculpt.v2.INPUTS[0]] == sculpt.V2_AUTHOR_SHA256


def test_output_guard_rejects_v2_or_other_targets():
    for path in (sculpt.V2_SOURCE, REPO/'assets/character/sources/base_body.source.glb', Path('/tmp/not-the-v3-source.glb')):
        with pytest.raises(ValueError, match='declared'):
            sculpt.checked_output(path)


@pytest.fixture(scope='module')
def exported():
    if not sculpt.OUT.is_file():
        pytest.skip('Fresh v3 Blender sculpt has not been generated yet')
    doc = sculpt._rig.gltf.read_glb(sculpt.OUT)
    receipt = json.loads(sculpt.OUT.with_name('study.json').read_text())
    return doc, receipt


def test_actual_export_pins_every_dependency_and_actual_blender_key(exported):
    doc, receipt = exported
    assert hashlib.sha256(sculpt.OUT.read_bytes()).hexdigest() == receipt['sha256']
    authoring = receipt['authoring']
    assert authoring['anatomical_sculpt_version'] == 3
    assert not authoring['art_approved'] and not authoring['production_schema']
    assert set(authoring['inputs']) == set(sculpt.INPUTS)
    for name, digest in authoring['inputs'].items():
        assert hashlib.sha256((REPO/name).read_bytes()).hexdigest() == digest, name
    for name, digest in authoring['actual_blender_key_positions_sha256'].items():
        p = doc.primitives[0]
        assert sculpt.adapter.array_sha256(p.positions+p.targets[name]) == digest


def test_actual_export_preserves_v8_shell_legacy_targets_and_v2_calves(exported, v2_primitive):
    doc, _ = exported
    baseline = sculpt._rig.gltf.read_glb(REPO/'assets/character/sources/base_body.source.glb')
    sculpt.adapter.check_preserved_basis(doc, baseline)
    np.testing.assert_array_equal(doc.primitives[0].targets['artist_leg_calves'],
                                  v2_primitive.targets['artist_leg_calves'])


def test_actual_peak_ratios_and_lower_feather_overlap_are_measured(exported):
    doc, receipt = exported
    measured = sculpt.field_metrics(doc.primitives[0])
    assert measured == receipt['roundtrip_checks']
    ratios = measured['v2_comparison']['maximum_displacement_ratios']
    for skill in ('quads', 'hamstrings', 'glutes'):
        assert ratios[skill] == pytest.approx(2, abs=1e-6)
    assert ratios['calves'] == 1
    overlap = measured['v2_comparison']['glute_lower_feather_overlap']
    assert overlap['vertices_also_in_hamstring_support'] > 0
    assert overlap['maximum_glute_displacement_below_old_glute_support_m'] > .04
    assert overlap['glute_displacement_at_hamstring_peak_m'] == 0
    assert overlap['glute_displacement_at_quad_peak_m'] == 0


def test_zero_controls_are_exact_and_threequarter_is_a_real_linear_blend(exported):
    doc, _ = exported
    p = doc.primitives[0]
    np.testing.assert_array_equal(sculpt.evaluate_study(p, dict.fromkeys(sculpt.SKILLS, 0)), p.positions)
    controls = dict(zip(sculpt.SKILLS, (.75, .75, .75, 1)))
    expected = p.positions+sum(p.targets[sculpt.ARTIST_KEYS[k]]*v for k, v in controls.items())
    np.testing.assert_array_equal(sculpt.evaluate_study(p, controls), expected)
