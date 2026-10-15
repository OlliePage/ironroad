# out: design/authoring/2026-09-09-lower-muscles-v3/muscles.source.glb
"""Stronger independent leg-muscle authoring range, source study only.

Quads and hamstrings double v2's displacement, never its body dimensions.
Glutes use a broader posterior lower feather with a fixed coefficient
calibrated to twice the held v2 peak. Calves are exactly v2. All four are real
fresh Blender keys on the unchanged v8 basis; the five legacy keys and the
production schema/runtime remain untouched. V2 is preserved as history.

    Blender -b --python tools/character/blender/lower_muscle_sculpt_v3.py -- \
        --body-sha256 <held-body.py-sha256>
"""
from __future__ import annotations

import argparse
import copy
import hashlib
import importlib.util
import json
from pathlib import Path
import sys
import tempfile

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
import lower_muscle_sculpt as v2

_rig = v2._rig
adapter = v2.adapter
REPO = v2.REPO
BODY_AUTHOR = v2.BODY_AUTHOR
OUT = REPO/'design/authoring/2026-09-09-lower-muscles-v3/muscles.source.glb'
V2_SOURCE = v2.OUT
V2_SOURCE_SHA256 = '604af3c27971faddae96e0f7abecacfa3c0de250a33acf60aa9b8706a10c02a5'
V2_AUTHOR_SHA256 = '580250cb54afc5000b9ab97ae353758169b44ca67f13a0eaa80943528f33c215'
SKILLS = v2.SKILLS
ARTIST_KEYS = v2.ARTIST_KEYS
evaluate_study = v2.evaluate_study
controls_from_levels = v2.controls_from_levels
key_coordinates_for_export = v2.key_coordinates_for_export
INPUTS = (
    'tools/character/blender/lower_muscle_sculpt_v3.py',
    *v2.INPUTS,
    str(V2_SOURCE.relative_to(REPO)),
    str(V2_SOURCE.with_name('study.json').relative_to(REPO)),
)
# Fixed once on the complete, held v2 basis. Do not normalize using the
# positions argument: one-vertex, reordered and whole-body queries must agree.
# Raw revised peak: .082677048245976m; held v2 peak: .04053227990497895m.
GLUTE_ENVELOPE_COEFFICIENT = .9804965408148012
FIELD_DESIGN = copy.deepcopy(v2.FIELD_DESIGN)
for _skill in ('quads', 'hamstrings'):
    FIELD_DESIGN[_skill]['shape'] += '; twice v2 displacement at authoring maximum'
    FIELD_DESIGN[_skill]['v2_displacement_multiplier'] = 2
FIELD_DESIGN['calves']['v2_displacement_multiplier'] = 1
FIELD_DESIGN['glutes'] = {
    'shape': 'High paired posterior domes with a longer outer lower-buttock feather and restrained lateral medius; not uniform scaling of the v2 shelf',
    'support_y_m': [.74, 1.085], 'core_y_m': [.93, 1.015],
    'landmarks_m': {'posterior_dome': [.09, .957, -.085],
                    'lateral_medius': [.146, .945, -.035]},
    'primary_direction': '-Z posterior, modest lateral X; no anterior pelvis/abdomen expansion',
    'outer_lower_feather_y_m': [.74, .93],
    'medial_lower_feather_y_m': [.895, .965],
    'medial_delay_x_m': [.035, .080],
    'central_domain_feather_x_m': [.012, .065],
    'posterior_dome_y_width_m': .115,
    'fixed_envelope_coefficient': GLUTE_ENVELOPE_COEFFICIENT,
    'coefficient_calibration': {'v2_source_sha256': V2_SOURCE_SHA256,
                                'v2_peak_m': .04053227990497895,
                                'raw_revised_peak_m': .082677048245976,
                                'target_peak_ratio': 2},
    'overlap_note': 'The lower buttock feather overlaps upper hamstring support, not its peak/core; the actual overlap is measured in checks, not hidden by group labels',
    'visual_status': 'Contour smoothing is an unapproved authoring hypothesis; inspect actual side/rear comparison',
}


def muscle_fields(positions):
    """Local deterministic metre displacements, independent of query batch.

The glute's delayed medial onset protects the groin saddle. Its outer
posterior lower ramp is spread through the top of the thigh, reducing the
short v2 shelf without moving the hamstring belly's core. It does overlap
the hamstring feather; the controls remain independent and no legacy delta
or region relabelling enters these fields.
"""
    p = adapter._points(positions, 'positions')
    result = v2.muscle_fields(p)
    for skill in ('quads', 'hamstrings'):
        result[ARTIST_KEYS[skill]] *= 2
    x, y, z = p.T
    ax = np.abs(x)
    centre_z = np.interp(y, [.15, .35, .50, .75, .95], [0, -.01, .005, -.007, -.01])
    back = v2._s(-.008, .042, centre_z-z)
    medial = 1-v2._s(.035, .080, ax)
    onset = .74+(.895-.74)*medial
    finish = .93+(.965-.93)*medial
    domain = v2._s(.012, .065, ax)*(1-v2._s(.205, .25, ax))
    height = domain*v2._s(onset, finish, y)*(1-v2._s(1.015, 1.085, y))
    g = np.zeros_like(p)
    g[:, 2] = -height*back*.082*v2._g(ax, .09, .065)*v2._g(y, .957, .115)
    g[:, 0] = (np.sign(x)*height*v2._s(-.005, .05, -z)*.022
                *v2._g(ax, .146, .05)*v2._g(y, .945, .085))
    result[ARTIST_KEYS['glutes']] = g*GLUTE_ENVELOPE_COEFFICIENT
    return result


def input_hashes():
    return {name: hashlib.sha256((REPO/name).read_bytes()).hexdigest() for name in INPUTS}


def checked_output(path):
    path = Path(path)
    if path.resolve() != OUT.resolve() or path.is_symlink():
        raise ValueError('Only the declared lower-muscles-v3 authoring source is allowed')
    if any(p.is_symlink() for p in path.absolute().parents if p != REPO.parent):
        raise ValueError('Authoring output must not pass through a symlink')
    for candidate in (path, path.with_name('study.json')):
        if candidate.exists() or candidate.is_symlink():
            raise ValueError('Existing source/receipt must not be overwritten')
    return path.resolve()


def field_metrics(primitive):
    p = primitive
    reference = _rig.gltf.read_glb(V2_SOURCE).primitives[0]
    np.testing.assert_array_equal(p.positions, reference.positions)
    expected = muscle_fields(p.positions)
    actual = {name: p.targets[name] for name in ARTIST_KEYS.values()}
    error = max(float(np.abs(actual[name]-expected[name]).max()) for name in expected)
    if error > adapter.EXTRACTION_ATOL_M:
        raise ValueError('Actual Blender coordinates do not preserve the v3 sculpt fields')
    fixed = (p.positions[:, 1] <= .18) | (p.positions[:, 1] >= 1.09)
    metrics, ratios = {}, {}
    for skill, name in ARTIST_KEYS.items():
        delta = actual[name]
        if np.any(delta[:, 1] != 0) or np.any(delta[fixed] != 0):
            raise ValueError(f'{skill} moved stature or a protected foot/upper-body vertex')
        length = np.linalg.norm(delta, axis=1)
        old_length = np.linalg.norm(reference.targets[name], axis=1)
        affected = length > adapter.EXTRACTION_ATOL_M
        ratios[skill] = float(length.max()/old_length.max())
        if skill == 'calves':
            if not np.array_equal(delta, reference.targets[name]):
                raise ValueError('Calves must stay exactly equal to v2')
        elif abs(ratios[skill]-2) > 1e-6:
            raise ValueError(f'{skill} does not achieve the calibrated twice-v2 displacement envelope')
        metrics[skill] = {
            'maximum_displacement_m': float(length.max()),
            'affected_vertices': int(affected.sum()),
            'support_bounds_m': [p.positions[affected].min(axis=0).tolist(), p.positions[affected].max(axis=0).tolist()],
            'displacement_weighted_centroid_m': np.average(p.positions, weights=length, axis=0).tolist(),
        }
    glute_length = np.linalg.norm(actual[ARTIST_KEYS['glutes']], axis=1)
    ham_length = np.linalg.norm(reference.targets[ARTIST_KEYS['hamstrings']], axis=1)
    quad_length = np.linalg.norm(reference.targets[ARTIST_KEYS['quads']], axis=1)
    overlap = ((glute_length > adapter.EXTRACTION_ATOL_M)
               & (ham_length > adapter.EXTRACTION_ATOL_M))
    overlap_metrics = {
        'vertices_also_in_hamstring_support': int(overlap.sum()),
        'support_bounds_m': [p.positions[overlap].min(axis=0).tolist(), p.positions[overlap].max(axis=0).tolist()],
        'maximum_glute_displacement_in_overlap_m': float(glute_length[overlap].max()),
        'maximum_glute_displacement_below_old_glute_support_m': float(glute_length[p.positions[:, 1] < .885].max()),
        'maximum_glute_displacement_below_y_0_84_m': float(glute_length[p.positions[:, 1] < .84].max()),
        'glute_displacement_at_hamstring_peak_m': float(glute_length[ham_length.argmax()]),
        'glute_displacement_at_quad_peak_m': float(glute_length[quad_length.argmax()]),
    }
    if overlap_metrics['glute_displacement_at_hamstring_peak_m'] or overlap_metrics['glute_displacement_at_quad_peak_m']:
        raise ValueError('Glute lower feather moved a preserved hamstring or quad core')
    return {'vertices': len(p.positions), 'triangles': len(p.indices),
            'rest_crown_m': float(p.positions[:, 1].max()), 'rest_sole_m': float(p.positions[:, 1].min()),
            'maximum_extraction_error_m': error, 'artist_fields': metrics,
            'v2_comparison': {'source': str(V2_SOURCE.relative_to(REPO)), 'sha256': V2_SOURCE_SHA256,
                              'maximum_displacement_ratios': ratios,
                              'calf_delta_exact': True, 'glute_uniform_scaling': False,
                              'glute_lower_feather_overlap': overlap_metrics},
            'legacy_partition': False, 'regional_growth_conformance': False,
            'multidimensional_acceptance': False, 'garment_conformance': False, 'in_game': False}


def build(body_sha256, output):
    import bpy

    output = checked_output(output)
    before = input_hashes()
    if before['tools/character/blender/body.py'] != body_sha256:
        raise ValueError('body.py is not the explicitly pinned held v8 author')
    if before[v2.INPUTS[0]] != V2_AUTHOR_SHA256:
        raise ValueError('Historical v2 author changed')
    if before[str(V2_SOURCE.relative_to(REPO))] != V2_SOURCE_SHA256:
        raise ValueError('Historical v2 source changed')
    spec = importlib.util.spec_from_file_location('lower_sculpt_v3_body_author', BODY_AUTHOR)
    author = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(author)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    obj = author.union_skin(author.anatomy())
    with tempfile.TemporaryDirectory(prefix='ironroad-lower-muscle-sculpt-v3-basis-') as scratch:
        baseline = author.rig_and_export(obj, Path(scratch)/'baseline.source.glb')
    p = baseline.primitives[0]
    for name, delta in muscle_fields(p.positions).items():
        key = obj.shape_key_add(name=name, from_mix=False)
        points = key_coordinates_for_export(p.positions, delta)
        key.data.foreach_set('co', np.asarray([_rig.to_blender(v) for v in points]).ravel())
        key.value = 0
    for key in obj.data.shape_keys.key_blocks:
        key.value = 0
    document = _rig.source_document(obj, asset_id='experimental_lower_muscle_sculpt_v3', kind='body_source')
    document.primitives[0].texcoords = p.texcoords.copy()
    document.primitives[0].material = p.material
    document.materials = copy.deepcopy(baseline.materials)
    adapter.append_artist_targets(document, obj.data)
    adapter.check_preserved_basis(document, baseline)
    checks = field_metrics(document.primitives[0])
    key_digests = {name: adapter.array_sha256(adapter.blender_key_positions(obj.data, name))
                   for name in ARTIST_KEYS.values()}
    document.extras['authoring'] = {
        'experimental_lower_muscles': True, 'anatomical_sculpt_version': 3,
        'stage': 2, 'art_approved': False, 'in_game': False, 'production_schema': False,
        'script': INPUTS[0], 'blender': bpy.app.version_string, 'numpy': np.__version__, 'inputs': before,
        'base_authoring': baseline.extras.get('authoring'), 'artist_keys': ARTIST_KEYS,
        'field_method': 'independent_anatomical_displacement_fields', 'legacy_partition': False,
        'field_design': FIELD_DESIGN, 'actual_blender_key_positions_sha256': key_digests,
        'legacy_keys_preserved': list(p.targets),
        'v2_comparison': checks['v2_comparison'],
        'authoring_range': 'Q/H/G approximately twice v2 maximum displacement; no production growth-band approval',
        'export_adapter': 'Unchanged _rig exporter plus actual Blender artist key-block readback; production ignores these keys',
        'control_projection': 'Independent display(u(current_level))/1000 per muscle; all legacy ir_* controls remain zero',
        'rendered_ensemble_controls': dict(zip(SKILLS, (.75, .75, .75, 1))),
        'checks': checks,
    }
    with tempfile.TemporaryDirectory(prefix='ironroad-lower-muscle-sculpt-v3-roundtrip-') as scratch:
        candidate = Path(scratch)/'muscles.source.glb'
        _rig.write_source(document, candidate)
        reread = _rig.gltf.read_glb(candidate)
        roundtrip_checks = field_metrics(reread.primitives[0])
        for name, expected in key_digests.items():
            rp = reread.primitives[0]
            if adapter.array_sha256(rp.positions+rp.targets[name]) != expected:
                raise ValueError(f'GLB roundtrip lost actual Blender key coordinates: {name}')
        payload = candidate.read_bytes()
    if input_hashes() != before:
        raise ValueError('Authoring dependencies changed; no source or receipt written')
    receipt = {'source': str(output.relative_to(REPO)), 'sha256': hashlib.sha256(payload).hexdigest(),
               'authoring': document.extras['authoring'], 'roundtrip_checks': roundtrip_checks,
               'level_examples': {str(level): controls_from_levels(dict.fromkeys(SKILLS, level))
                                  for level in (1, 25, 50, 75, 99)}}
    output.parent.mkdir(parents=True, exist_ok=True)
    with output.open('xb') as stream:
        stream.write(payload)
    with output.with_name('study.json').open('x') as stream:
        stream.write(json.dumps(receipt, indent=2, sort_keys=True)+'\n')
    print(json.dumps({'source': receipt['source'], 'sha256': receipt['sha256'],
                      'roundtrip_checks': roundtrip_checks}, indent=2), flush=True)
    return document


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--body-sha256', required=True)
    parser.add_argument('--out', type=Path, default=OUT)
    args = parser.parse_args(sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else [])
    build(args.body_sha256, args.out)


if __name__ == '__main__':
    main()
