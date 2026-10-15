# out: design/authoring/2026-09-09-rounded-muscles-v4/muscles.source.glb
"""Rounded lower-body foundation and full independent muscle surfaces.

Fresh deterministic Blender geometry, never a shading-only correction.
The v8 author supplies topology/rig; a bounded transverse geometric fairing
rounds the local pelvis/thigh Basis and Q/H/G surfaces. The glute receives a
domed contour with C2 feather endpoints. Calves, upper body, feet, stature,
skin weights, UVs and five legacy displacement buffers stay unchanged.

    Blender -b --python tools/character/blender/lower_muscle_sculpt_v4.py -- \
        --body-sha256 <held-body.py-sha256>

Source study only: old conformance does not cover the changed Basis.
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
import lower_muscle_sculpt_v3 as v3

_rig, adapter = v3._rig, v3.adapter


class geometry:
    """The two numpy-only authoring operations; Blender has no scipy.

    The external geometry gate still uses the unchanged complete module.
    """
    vertex_normals = staticmethod(_rig.vertex_normals)

    @staticmethod
    def signed_volume(positions, faces):
        tri = np.asarray(positions)[np.asarray(faces)]
        return float(np.einsum('ij,ij->i', tri[:, 0], np.cross(tri[:, 1], tri[:, 2])).sum()/6)


REPO, BODY_AUTHOR = v3.REPO, v3.BODY_AUTHOR
V3_SOURCE = v3.OUT
V3_SOURCE_SHA256 = 'a4a8287061b0ee996cee669479824870ee0204cef0e9a54ae6ca30149596e5b9'
V3_AUTHOR_SHA256 = '54d92c85904ea416fbc63bff9bfc35feb37775ab3c5eff40bc3bf7a892031291'
OUT = REPO/'design/authoring/2026-09-09-rounded-muscles-v4/muscles.source.glb'
SKILLS, ARTIST_KEYS = v3.SKILLS, v3.ARTIST_KEYS
LEGACY_KEYS = ('ir_mass_upper', 'ir_mass_lower', 'ir_lean',
               'src_corner_upper_lean', 'src_corner_lower_lean')
evaluate_study, controls_from_levels = v3.evaluate_study, v3.controls_from_levels
INPUTS = ('tools/character/blender/lower_muscle_sculpt_v4.py', *v3.INPUTS,
          str(V3_SOURCE.relative_to(REPO)), str(V3_SOURCE.with_name('study.json').relative_to(REPO)))
# Fixed on held complete v3 topology/Basis, not normalized per input batch.
# The modest gains restore the prior strongest peak after geometric fairing.
FIELD_GAINS = {'quads': 1.000990650329252, 'hamstrings': 1.004651340180069,
               'glutes': .97631159354146, 'calves': 1.0}
BASIS_DOMAIN = {'y_open_m': [.515, 1.115], 'absolute_x_less_than_m': .23,
                'changed_axes': ['x', 'z'], 'reference': 'held v3 Basis coordinates'}
ROUNDING = {'method': 'inverse_squared_edge_weighted_transverse_normal_paired_fairing',
            'positive_step': .35, 'negative_step': -.36, 'pairs': 20,
            'minimum_weight_distance_m': .001,
            'longitudinal_feathers_m': [[.515, .61], [1.025, 1.115]],
            'medial_protection_m': [.012, .050], 'lateral_feather_m': [.205, .23],
            'normal_policy': 'actual area-weighted Basis normals; transverse directions fixed on original Basis',
            'volume_note': 'Paired steps counter shrinkage; actual Basis and grown volume ratios are measured, not assumed'}
FIELD_DESIGN = copy.deepcopy(v3.FIELD_DESIGN)
for _skill in ('quads', 'hamstrings'):
    FIELD_DESIGN[_skill]['shape'] += '; actual transverse surface fairing softens local ridges and tendon transitions'
FIELD_DESIGN['glutes'] = {
    'shape': 'Paired full posterior domes, rounded lateral sweep and C2 lower/upper feathers; replaces broad high plateau',
    'support_y_m': [.72, 1.105], 'core_y_m': [.90, 1.005],
    'posterior_dome_m': [.095, .955, -.085], 'posterior_dome_y_width_m': .085,
    'outer_lower_feather_y_m': [.72, .90], 'medial_lower_feather_y_m': [.89, .96],
    'upper_feather_y_m': [1.005, 1.105], 'feather_polynomial': 'quintic smoothstep, C2 endpoints',
    'primary_direction': '-Z posterior with rounded lateral X; no anterior abdominal expansion',
    'overlap_note': 'Upper posterior-thigh feather may overlap hamstrings; independent controls are not claimed to have disjoint support',
}


def smooth5(lo, hi, value):
    t = np.clip((value-lo)/(hi-lo), 0, 1)
    return t*t*t*(t*(6*t-15)+10)


def edit_domain(positions):
    p = adapter._points(positions, 'positions')
    return (p[:, 1] > .515) & (p[:, 1] < 1.115) & (np.abs(p[:, 0]) < .23)


def _fairing_operator(positions, faces):
    p = adapter._points(positions, 'positions')
    f = np.asarray(faces, dtype=np.int64)
    if f.ndim != 2 or f.shape[1] != 3 or f.min() < 0 or f.max() >= len(p):
        raise ValueError('Faces must be an indexed triangle mesh matching positions')
    edges = np.unique(np.sort(np.concatenate((f[:, [0, 1]], f[:, [1, 2]], f[:, [2, 0]])), axis=1), axis=0)
    src, dst = np.r_[edges[:, 0], edges[:, 1]], np.r_[edges[:, 1], edges[:, 0]]
    weights = 1/np.maximum(np.linalg.norm(p[src]-p[dst], axis=1), .001)**2
    count = np.bincount(src, weights=weights, minlength=len(p))
    if np.any(count == 0):
        raise ValueError('Fairing cannot contain unused vertices')
    normal = geometry.vertex_normals(p, f)
    normal[:, 1] = 0
    normal /= np.maximum(np.linalg.norm(normal, axis=1, keepdims=True), 1e-9)
    mask = (v3.v2._s(.515, .61, p[:, 1])*(1-v3.v2._s(1.025, 1.115, p[:, 1]))
            *(1-v3.v2._s(.205, .23, np.abs(p[:, 0])))*v3.v2._s(.012, .050, np.abs(p[:, 0])))

    def fair(points, active):
        result = np.asarray(points, dtype=float).copy()
        for _ in range(ROUNDING['pairs']):
            for step in (ROUNDING['positive_step'], ROUNDING['negative_step']):
                mean = np.column_stack([np.bincount(src, weights=weights*result[dst, c], minlength=len(p))/count
                                        for c in range(3)])
                difference = np.einsum('ij,ij->i', mean-result, normal)[:, None]*normal
                result += step*active[:, None]*difference
        return result
    return fair, mask


def _rounded_glute_field(p):
    x, y, z = p.T
    ax = np.abs(x)
    back = smooth5(-.015, .050, -.010-z)
    medial = 1-smooth5(.025, .075, ax)
    low, high = .72+(.89-.72)*medial, .90+(.96-.90)*medial
    support = (smooth5(.01, .06, ax)*(1-smooth5(.20, .23, ax))
               *smooth5(low, high, y)*(1-smooth5(1.005, 1.105, y)))
    d = np.zeros_like(p)
    d[:, 2] = -.082*support*back*v3.v2._g(ax, .095, .068)*v3.v2._g(y, .955, .085)
    d[:, 0] = (np.sign(x)*.022*support*smooth5(-.005, .065, -z)
                *v3.v2._g(ax, .14, .06)*v3.v2._g(y, .955, .085))
    return d


def sculpt_mesh(positions, faces):
    """Round a full indexed source mesh; topology is an explicit input.

This is a geometric surface operator, not a per-point field query. The
fixed paired fairing is linear in positions/deltas; the support boundary of
each named group stays fixed so topology diffusion cannot silently bleed
the artist control across the body's anterior/posterior anatomy.
"""
    p = adapter._points(positions, 'positions')
    fair, mask = _fairing_operator(p, faces)
    basis = fair(p, mask).astype(np.float32).astype(float)
    original = {name: (v3.key_coordinates_for_export(p, delta)-p).astype(np.float32).astype(float)
                for name, delta in v3.muscle_fields(p).items()}
    fields = {}
    for skill, name in ARTIST_KEYS.items():
        if skill == 'calves':
            fields[name] = original[name].copy()
            continue
        delta = _rounded_glute_field(p) if skill == 'glutes' else original[name]
        active = mask*(np.linalg.norm(delta, axis=1) > 0)
        delta = fair(delta, active)*FIELD_GAINS[skill]
        points = v3.key_coordinates_for_export(basis, delta)
        fields[name] = (points-basis).astype(np.float32).astype(float)
    return basis, fields


def input_hashes():
    return {name: hashlib.sha256((REPO/name).read_bytes()).hexdigest() for name in INPUTS}


def checked_output(path):
    path = Path(path)
    if path.resolve() != OUT.resolve() or path.is_symlink():
        raise ValueError('Only the declared rounded-muscles-v4 source is allowed')
    if any(p.is_symlink() for p in path.absolute().parents if p != REPO.parent):
        raise ValueError('Authoring output must not pass through a symlink')
    if any(p.exists() or p.is_symlink() for p in (path, path.with_name('study.json'))):
        raise ValueError('Existing source/receipt must not be overwritten')
    return path.resolve()


def check_preserved_shell(document, reference):
    p, old = document.primitives[0], reference.primitives[0]
    for attribute in ('indices', 'joints', 'weights', 'region', 'texcoords'):
        np.testing.assert_array_equal(getattr(p, attribute), getattr(old, attribute))
    for name in LEGACY_KEYS:
        np.testing.assert_array_equal(p.targets[name], old.targets[name])
    assert p.material == old.material and document.materials == reference.materials
    for attribute in ('names', 'parents', 'rest_positions', 'rest_rotations'):
        np.testing.assert_array_equal(getattr(document.skeleton, attribute), getattr(reference.skeleton, attribute))
    np.testing.assert_array_equal(p.positions[:, 1], old.positions[:, 1])
    protected = ~edit_domain(old.positions)
    np.testing.assert_array_equal(p.positions[protected], old.positions[protected])


def field_metrics(document, reference):
    p, old = document.primitives[0], reference.primitives[0]
    check_preserved_shell(document, reference)
    expected_basis, expected_fields = sculpt_mesh(old.positions, old.indices)
    np.testing.assert_array_equal(p.positions, expected_basis)
    offset = p.positions-old.positions
    amount = np.linalg.norm(offset, axis=1)
    changed = amount > 0
    old_volume = geometry.signed_volume(old.positions, old.indices)
    new_volume = geometry.signed_volume(p.positions, p.indices)
    metrics = {}
    for skill, name in ARTIST_KEYS.items():
        delta = p.targets[name]
        error = float(np.abs(delta-expected_fields[name]).max())
        if error > adapter.EXTRACTION_ATOL_M:
            raise ValueError(f'Actual {skill} key differs from the rounded authoring coordinates')
        if skill == 'calves':
            np.testing.assert_array_equal(delta, old.targets[name])
        np.testing.assert_array_equal(delta[:, 1], 0)
        length = np.linalg.norm(delta, axis=1)
        active = length > adapter.EXTRACTION_ATOL_M
        volume = geometry.signed_volume(p.positions+delta, p.indices)
        old_grown_volume = geometry.signed_volume(old.positions+old.targets[name], old.indices)
        metrics[skill] = {
            'maximum_displacement_m': float(length.max()),
            'v3_peak_ratio': float(length.max()/np.linalg.norm(old.targets[name], axis=1).max()),
            'fixed_gain': FIELD_GAINS[skill], 'affected_vertices': int(active.sum()),
            'support_bounds_m': [old.positions[active].min(axis=0).tolist(), old.positions[active].max(axis=0).tolist()],
            'grown_volume_m3': volume, 'v3_grown_volume_ratio': volume/old_grown_volume,
            'volume_gain_over_basis_m3': volume-new_volume,
            'v3_volume_gain_ratio': (volume-new_volume)/(old_grown_volume-old_volume),
            'maximum_extraction_error_m': error,
        }
    return {'vertices': len(p.positions), 'triangles': len(p.indices),
            'rest_crown_m': float(p.positions[:, 1].max()), 'rest_sole_m': float(p.positions[:, 1].min()),
            'basis_change': {'allowed_domain': BASIS_DOMAIN, 'changed_vertices': int(changed.sum()),
                             'maximum_displacement_m': float(amount.max()),
                             'changed_bounds_m': [old.positions[changed].min(axis=0).tolist(), old.positions[changed].max(axis=0).tolist()],
                             'old_volume_m3': old_volume, 'volume_m3': new_volume, 'v3_volume_ratio': new_volume/old_volume,
                             'y_coordinates_exact': True, 'normals_recomputed': True},
            'artist_fields': metrics, 'legacy_delta_buffers_exact': True, 'calf_delta_exact': True,
            'legacy_partition': False, 'regional_growth_conformance': False,
            'multidimensional_acceptance': False, 'garment_conformance': False, 'in_game': False}


def build(body_sha256, output):
    import bpy

    output = checked_output(output)
    before = input_hashes()
    if before['tools/character/blender/body.py'] != body_sha256:
        raise ValueError('body.py differs from the explicitly pinned author')
    if before[v3.INPUTS[0]] != V3_AUTHOR_SHA256 or before[str(V3_SOURCE.relative_to(REPO))] != V3_SOURCE_SHA256:
        raise ValueError('Historical v3 author/source changed')
    reference = _rig.gltf.read_glb(V3_SOURCE)
    spec = importlib.util.spec_from_file_location('rounded_v4_body_author', BODY_AUTHOR)
    author = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(author)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    obj = author.union_skin(author.anatomy())
    with tempfile.TemporaryDirectory(prefix='ironroad-rounded-v4-fresh-basis-') as scratch:
        baseline = author.rig_and_export(obj, Path(scratch)/'baseline.source.glb')
    p = baseline.primitives[0]
    basis, fields = sculpt_mesh(p.positions, p.indices)
    flat_basis = np.asarray([_rig.to_blender(point) for point in basis]).ravel()
    obj.data.vertices.foreach_set('co', flat_basis)
    obj.data.shape_keys.key_blocks['Basis'].data.foreach_set('co', flat_basis)
    for name in LEGACY_KEYS:
        delta = reference.primitives[0].targets[name]
        np.testing.assert_array_equal(p.targets[name].astype(np.float32), delta.astype(np.float32))
        points = v3.key_coordinates_for_export(basis, delta)
        obj.data.shape_keys.key_blocks[name].data.foreach_set('co', np.asarray([_rig.to_blender(point) for point in points]).ravel())
    for name, delta in fields.items():
        key = obj.shape_key_add(name=name, from_mix=False)
        points = v3.key_coordinates_for_export(basis, delta)
        key.data.foreach_set('co', np.asarray([_rig.to_blender(point) for point in points]).ravel())
    for key in obj.data.shape_keys.key_blocks:
        key.value = 0
    obj.data.update()
    document = _rig.source_document(obj, asset_id='experimental_rounded_lower_muscles_v4', kind='body_source')
    target = document.primitives[0]
    target.texcoords, target.material = p.texcoords.copy(), p.material
    document.materials = copy.deepcopy(baseline.materials)
    adapter.append_artist_targets(document, obj.data)
    # A moved float32 Basis changes subtraction rounding, even when the
    # authored key coordinates are identical. Preserve the old delta bytes
    # ONLY if they recover every actual Blender float32 key coordinate exactly.
    legacy_representation = {}
    for name in LEGACY_KEYS:
        points = adapter.blender_key_positions(obj.data, name)
        preserved_delta = reference.primitives[0].targets[name]
        np.testing.assert_array_equal((target.positions+preserved_delta).astype(np.float32), points.astype(np.float32))
        legacy_representation[name] = {
            'naive_delta_scalar_mismatches': int(np.count_nonzero(target.targets[name].astype(np.float32) != preserved_delta)),
            'preserved_buffer_float32_coordinate_mismatches': 0,
        }
        target.targets[name] = preserved_delta.copy()
    # Compare stored/decoded values with stored/decoded v3, not Blender's
    # pre-export double precision against float32 GLB buffers.
    with tempfile.TemporaryDirectory(prefix='ironroad-rounded-v4-storage-check-') as scratch:
        stored = Path(scratch)/'geometry.source.glb'
        _rig.write_source(document, stored)
        checks = field_metrics(_rig.gltf.read_glb(stored), reference)
    key_digests = {name: adapter.array_sha256(adapter.blender_key_positions(obj.data, name))
                   for name in ('Basis', *LEGACY_KEYS, *ARTIST_KEYS.values())}
    document.extras['authoring'] = {
        'experimental_lower_muscles': True, 'anatomical_sculpt_version': 4,
        'stage': 2, 'art_approved': False, 'in_game': False, 'production_schema': False,
        'script': INPUTS[0], 'blender': bpy.app.version_string, 'numpy': np.__version__, 'inputs': before,
        'base_authoring': baseline.extras.get('authoring'), 'artist_keys': ARTIST_KEYS,
        'local_basis_correction': True, 'basis_change_domain': BASIS_DOMAIN,
        'surface_rounding': ROUNDING, 'field_design': FIELD_DESIGN, 'fixed_field_gains': FIELD_GAINS,
        'field_method': 'independent_anatomical_displacement_fields_with_actual_surface_rounding',
        'legacy_partition': False, 'legacy_keys_preserved': list(p.targets),
        'legacy_float32_representation': legacy_representation,
        'actual_blender_key_positions_sha256': key_digests,
        'export_adapter': 'Actual key-block readback; original legacy delta bytes retained only after exact float32 coordinate reconstruction guard',
        'prior_conformance_covers_changed_basis': False, 'checks': checks,
    }
    with tempfile.TemporaryDirectory(prefix='ironroad-rounded-v4-roundtrip-') as scratch:
        candidate = Path(scratch)/'muscles.source.glb'
        _rig.write_source(document, candidate)
        reread = _rig.gltf.read_glb(candidate)
        roundtrip_checks = field_metrics(reread, reference)
        rp = reread.primitives[0]
        for name, digest in key_digests.items():
            points = rp.positions if name == 'Basis' else rp.positions+rp.targets[name]
            if adapter.array_sha256(points) != digest:
                raise ValueError(f'Roundtrip lost actual Blender key coordinates: {name}')
        payload = candidate.read_bytes()
    if input_hashes() != before:
        raise ValueError('Authoring inputs changed during export; no source written')
    receipt = {'source': str(output.relative_to(REPO)), 'sha256': hashlib.sha256(payload).hexdigest(),
               'authoring': document.extras['authoring'], 'roundtrip_checks': roundtrip_checks}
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
