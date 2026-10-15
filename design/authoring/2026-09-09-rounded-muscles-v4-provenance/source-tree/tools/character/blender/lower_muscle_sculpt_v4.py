# out: design/authoring/2026-09-09-rounded-muscles-v4/muscles.source.glb
"""Rounded lower-body foundation and full independent muscle surfaces.

Fresh deterministic Blender geometry, never a shading-only correction.
The v8 author supplies topology/rig. Bounded XYZ fairing, paired ellipsoid
surface projection and shared geometric collars round the local pelvis and
thigh Basis and Q/H/G surfaces. Calves, upper body, feet, stature,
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
SELECTED_PROTOTYPE = {
    'sha256': 'eca0d2b009e0d23a6d6913de6c5de827de5a1b44fc50ad4efc5ca9274e4b4e4d',
    'name': 'array-collars8', 'art_approved': False,
    'float32_array_sha256': {
        'Basis': '8df2e4e2bd3a333ca963444e461baf56416c8f0231820fb1c2e4feb689763964',
        'artist_leg_quads': '036872ab1a8eb3032b27a5fff6abe768e771f06e13cdde089017e4bef3f8dfe1',
        'artist_leg_hamstrings': '0c8544525b586150322966f82f68260355452daf8f02e4d61bde22e45786cff7',
        'artist_leg_glutes': '12ec481ab4cd0c1e33a463971d4eccdbe7904a9ca220ee5c7cdebe133d83accd',
        'artist_leg_calves': '31c03cdf0b0a29a13041513c6f1ec01cfb3f7da29e506eb8bb1e3a8ae0202874',
    },
}
OUT = REPO/'design/authoring/2026-09-09-rounded-muscles-v4/muscles.source.glb'
SKILLS, ARTIST_KEYS = v3.SKILLS, v3.ARTIST_KEYS
LEGACY_KEYS = ('ir_mass_upper', 'ir_mass_lower', 'ir_lean',
               'src_corner_upper_lean', 'src_corner_lower_lean')
evaluate_study, controls_from_levels = v3.evaluate_study, v3.controls_from_levels
INPUTS = ('tools/character/blender/lower_muscle_sculpt_v4.py', *v3.INPUTS,
          str(V3_SOURCE.relative_to(REPO)), str(V3_SOURCE.with_name('study.json').relative_to(REPO)))
# Fixed against the held complete v3 mesh; no input-dependent peak normalization.
INITIAL_FIELD_GAINS = {'quads': .9924720124929522, 'hamstrings': .9908524359365671}
FIELD_GAINS = {'quads': 1.0693033912765832, 'hamstrings': 1.0451618340233866,
               'glutes': 1.034008831482097, 'calves': 1.0}
BASIS_DOMAIN = {'y_open_m': [.515, 1.115], 'absolute_x_less_than_m': .23,
                'changed_axes': ['x', 'y', 'z'], 'reference': 'held v3 Basis coordinates'}
ROUNDING = {
    'method': 'paired_xyz_fairing_then_actual_ellipsoid_union_then_shared_geometric_collars',
    'initial_fairing': {'edge_weight_power': 1, 'positive_step': .4, 'negative_step': -.42,
                       'pairs': 40, 'longitudinal_feathers_m': [[.515, .61], [1.025, 1.115]],
                       'lateral_feather_m': [.205, .23], 'fixed_field_gains': INITIAL_FIELD_GAINS},
    'ellipsoid': {'centre_m': [.10, .94, -.005], 'y_radius_m': .16,
                  'basis_x_z_radii_m': [.095, .098], 'grown_x_z_radii_m': [.112, .176],
                  'smooth_union_radius_width': .10, 'upper_feather_m': [1.075, 1.115],
                  'outer_lower_feather_m': [.775, .82], 'medial_lower_feather_m': [.89, .96]},
    'collars': {'passes': 8, 'step': .30, 'edge_weights': 'inverse mean length over Basis and isolated Q/H/G endpoints',
                'longitudinal_feathers_m': [[.515, .565], [1.065, 1.115]],
                'medial_protection_m': [.035, .065], 'lateral_feather_m': [.205, .23],
                'zero_delta_neighbours_frozen': False, 'fixed_field_gains': FIELD_GAINS},
    'minimum_weight_distance_m': .001,
    'float32_boundaries': ['held v3 Basis and actual v3 deltas', 'paired-faired Basis and Q/H key deltas',
                          'ellipsoid Basis and G key delta', 'collar-faired Basis and Q/H/G key deltas'],
    'normal_policy': 'recomputed area-weighted actual Basis normals, including affected one-ring neighbours',
    'volume_note': 'Actual volumes are reported; the fuller glute dome intentionally adds more tissue than v3',
}
FIELD_DESIGN = copy.deepcopy(v3.FIELD_DESIGN)
for _skill in ('quads', 'hamstrings'):
    FIELD_DESIGN[_skill]['shape'] += '; actual XYZ surface fairing and shared geometric collars soften tendon transitions'
FIELD_DESIGN['glutes'] = {
    'shape': 'Actual paired ellipsoid endpoints replace the pointed carrier; shared collars join rounded cheeks to posterior thigh and lateral pelvis',
    'allowed_support_domain': BASIS_DOMAIN, 'core_y_m': [.90, 1.005],
    'ellipsoid': ROUNDING['ellipsoid'],
    'feather_polynomial': 'quintic smoothstep, C2 endpoints',
    'primary_direction': '-Z posterior and lateral X, with local Y redistribution at joins; posterior-dominant field with numerical collar tails measured',
}
for _skill in ('quads', 'hamstrings', 'glutes'):
    FIELD_DESIGN[_skill]['allowed_support_domain'] = BASIS_DOMAIN
    FIELD_DESIGN[_skill]['overlap_note'] = 'Topology-aware anatomical collars cross old zero-delta neighbours; overlap and peak-core cross-displacements are measured, not claimed disjoint'


def smooth5(lo, hi, value):
    t = np.clip((value-lo)/(hi-lo), 0, 1)
    return t*t*t*(t*(6*t-15)+10)


def edit_domain(positions):
    p = adapter._points(positions, 'positions')
    return (p[:, 1] > .515) & (p[:, 1] < 1.115) & (np.abs(p[:, 0]) < .23)


def _mesh_adjacency(positions, faces):
    p = adapter._points(positions, 'positions')
    f = np.asarray(faces, dtype=np.int64)
    if f.ndim != 2 or f.shape[1] != 3 or f.min() < 0 or f.max() >= len(p):
        raise ValueError('Faces must be an indexed triangle mesh matching positions')
    edges = np.unique(np.sort(np.concatenate((f[:, [0, 1]], f[:, [1, 2]], f[:, [2, 0]])), axis=1), axis=0)
    src, dst = np.r_[edges[:, 0], edges[:, 1]], np.r_[edges[:, 1], edges[:, 0]]
    return edges, src, dst


def _fair(points, src, dst, weights, active, steps, repeats):
    """Fixed shared linear operator; callers explicitly choose geometric support."""
    result = np.asarray(points, dtype=float).copy()
    count = np.bincount(src, weights=weights, minlength=len(result))
    if np.any(count == 0):
        raise ValueError('Fairing cannot contain unused vertices')
    for _ in range(repeats):
        for step in steps:
            mean = np.column_stack([np.bincount(src, weights=weights*result[dst, c], minlength=len(result))/count
                                    for c in range(3)])
            result += step*active[:, None]*(mean-result)
    return result


def _stored_delta(basis, delta):
    points = v3.key_coordinates_for_export(basis, delta)
    return (points-basis).astype(np.float32).astype(float)


def _oval_surface(points, reference, x_radius, z_radius):
    """Smooth union with a real paired ellipsoid, never a collapsed cross-section."""
    x, y, z = points.T
    side = np.where(x >= 0, 1., -1.)
    fy = np.sqrt(np.maximum(1-((y-.94)/.16)**2, 1e-12))
    dx, dz = np.abs(x)-.10, z+.005
    radius = np.sqrt((dx/(x_radius*fy))**2+(dz/(z_radius*fy))**2)
    h = np.maximum(.10-np.abs(radius-1), 0)/.10
    union_radius = np.maximum(radius, 1)+h*h*.10*.25
    scale = union_radius/np.maximum(radius, 1e-8)
    target = points.copy()
    target[:, 0] = x+(side*(.10+dx*scale)-x)*smooth5(.060, .13, np.abs(x))
    target[:, 2] = -.005+dz*scale
    medial = 1-smooth5(.035, .080, np.abs(reference[:, 0]))
    onset, finish = .775+(.89-.775)*medial, .82+(.96-.82)*medial
    weight = (smooth5(.01, .055, np.abs(reference[:, 0]))*smooth5(0, .055, -dz)
              *smooth5(onset, finish, reference[:, 1])*(1-smooth5(1.075, 1.115, reference[:, 1]))
              *(1-smooth5(.205, .23, np.abs(reference[:, 0]))))
    return points+(target-points)*weight[:, None]


def sculpt_mesh(positions, faces):
    """Round a full indexed source mesh; topology is an explicit input.

This is a full-mesh authoring operator, not a per-point runtime query.
The final shared collars include zero-growth neighbours, so actual tissue
can transition continuously across the old field support boundary.
"""
    p = adapter._points(positions, 'positions').astype(np.float32).astype(float)
    _, src, dst = _mesh_adjacency(p, faces)
    weights = 1/np.maximum(np.linalg.norm(p[src]-p[dst], axis=1), .001)
    mask = (smooth5(.515, .61, p[:, 1])*(1-smooth5(1.025, 1.115, p[:, 1]))
            *(1-smooth5(.205, .23, np.abs(p[:, 0]))))
    basis = _fair(p, src, dst, weights, mask, (.4, -.42), 40).astype(np.float32).astype(float)
    original = {name: _stored_delta(p, delta)
                for name, delta in v3.muscle_fields(p).items()}
    fields = {ARTIST_KEYS['calves']: original[ARTIST_KEYS['calves']].copy()}
    for skill in ('quads', 'hamstrings'):
        name = ARTIST_KEYS[skill]
        active = mask*(np.linalg.norm(original[name], axis=1) > 0)
        delta = _fair(original[name], src, dst, weights, active, (.4, -.42), 40)*INITIAL_FIELD_GAINS[skill]
        fields[name] = _stored_delta(basis, delta)
    basis = _oval_surface(basis, p, .095, .098).astype(np.float32).astype(float)
    fields[ARTIST_KEYS['glutes']] = _stored_delta(basis, _oval_surface(basis, p, .112, .176)-basis)
    samples = [basis]+[basis+fields[ARTIST_KEYS[skill]] for skill in ('quads', 'hamstrings', 'glutes')]
    weights = 1/np.maximum(np.mean([np.linalg.norm(endpoint[src]-endpoint[dst], axis=1)
                                  for endpoint in samples], axis=0), .001)
    collar = (smooth5(.515, .565, p[:, 1])*(1-smooth5(1.065, 1.115, p[:, 1]))
              *(1-smooth5(.205, .23, np.abs(p[:, 0])))*smooth5(.035, .065, np.abs(p[:, 0])))
    basis = _fair(basis, src, dst, weights, collar, (.30,), 8).astype(np.float32).astype(float)
    for skill in ('quads', 'hamstrings', 'glutes'):
        name = ARTIST_KEYS[skill]
        delta = _fair(fields[name], src, dst, weights, collar, (.30,), 8)*FIELD_GAINS[skill]
        fields[name] = _stored_delta(basis, delta)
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
    protected = ~edit_domain(old.positions)
    np.testing.assert_array_equal(p.positions[protected], old.positions[protected])
    for name in ARTIST_KEYS.values():
        np.testing.assert_array_equal(p.targets[name][protected], old.targets[name][protected])
    np.testing.assert_array_equal(p.positions[:, 1].min(), old.positions[:, 1].min())
    np.testing.assert_array_equal(p.positions[:, 1].max(), old.positions[:, 1].max())


def _asset_version_diagnostics(p, old):
    """Asset redesign differences, NOT runtime morph-vs-current-Basis gates."""
    edges, _, _ = _mesh_adjacency(old.positions, old.indices)
    old_length = np.linalg.norm(old.positions[edges[:, 0]]-old.positions[edges[:, 1]], axis=1)
    new_length = np.linalg.norm(p.positions[edges[:, 0]]-p.positions[edges[:, 1]], axis=1)
    ratio = new_length/old_length
    raw_old = np.cross(old.positions[old.indices[:, 1]]-old.positions[old.indices[:, 0]],
                       old.positions[old.indices[:, 2]]-old.positions[old.indices[:, 0]])
    raw_new = np.cross(p.positions[p.indices[:, 1]]-p.positions[p.indices[:, 0]],
                       p.positions[p.indices[:, 2]]-p.positions[p.indices[:, 0]])
    dot = np.einsum('ij,ij->i', raw_old, raw_new)/(np.linalg.norm(raw_old, axis=1)*np.linalg.norm(raw_new, axis=1))
    unusual = []
    for i in np.flatnonzero((ratio < .25) | (ratio > 4)):
        unusual.append({'vertices': edges[i].tolist(), 'ratio': float(ratio[i]),
                        'old_length_m': float(old_length[i]), 'new_length_m': float(new_length[i]),
                        'regions': [_rig.contract.REGIONS[int(old.region[j])].id for j in edges[i]]})
    return {'scope': 'old v3 asset vs newly authored zero Basis; not a runtime growth gate',
            'edge_ratio_range': [float(ratio.min()), float(ratio.max())],
            'edges_outside_runtime_numeric_range_diagnostic_only': unusual,
            'face_normal_dot_min': float(dot.min()), 'face_normal_dot_negative_count': int((dot < 0).sum()),
            'new_raw_basis_min_edge_m': float(new_length.min()),
            'new_raw_basis_min_face_area_m2': float(np.linalg.norm(raw_new, axis=1).min()/2)}


def field_metrics(document, reference):
    p, old = document.primitives[0], reference.primitives[0]
    check_preserved_shell(document, reference)
    expected_basis, expected_fields = sculpt_mesh(old.positions, old.indices)
    np.testing.assert_array_equal(p.positions, expected_basis)
    arrays = {'Basis': p.positions, **{name: p.targets[name] for name in ARTIST_KEYS.values()}}
    for name, digest in SELECTED_PROTOTYPE['float32_array_sha256'].items():
        if adapter.array_sha256(arrays[name]) != digest:
            raise ValueError(f'Fresh author differs from selected collars8 geometry: {name}')
    offset = p.positions-old.positions
    amount = np.linalg.norm(offset, axis=1)
    changed = amount > 0
    old_volume = geometry.signed_volume(old.positions, old.indices)
    new_volume = geometry.signed_volume(p.positions, p.indices)
    metrics = {}
    for skill, name in ARTIST_KEYS.items():
        delta = p.targets[name]
        error = float(np.abs(delta-expected_fields[name]).max())
        np.testing.assert_array_equal(delta, expected_fields[name])
        if skill == 'calves':
            np.testing.assert_array_equal(delta, old.targets[name])
        length = np.linalg.norm(delta, axis=1)
        active = length > adapter.EXTRACTION_ATOL_M
        volume = geometry.signed_volume(p.positions+delta, p.indices)
        old_grown_volume = geometry.signed_volume(old.positions+old.targets[name], old.indices)
        metrics[skill] = {
            'maximum_displacement_m': float(length.max()),
            'v3_peak_ratio': float(length.max()/np.linalg.norm(old.targets[name], axis=1).max()),
            'fixed_gain': FIELD_GAINS[skill], 'affected_vertices': int(active.sum()),
            'maximum_y_displacement_m': float(np.abs(delta[:, 1]).max()),
            'peak_vertex': int(np.argmax(length)), 'peak_reference_position_m': old.positions[np.argmax(length)].tolist(),
            'support_bounds_m': [old.positions[active].min(axis=0).tolist(), old.positions[active].max(axis=0).tolist()],
            'grown_volume_m3': volume, 'v3_grown_volume_ratio': volume/old_grown_volume,
            'volume_gain_over_basis_m3': volume-new_volume,
            'v3_volume_gain_ratio': (volume-new_volume)/(old_grown_volume-old_volume),
            'maximum_extraction_error_m': error,
        }
        anterior = (old.positions[:, 2] > .04) & (old.positions[:, 1] > .90)
        if skill == 'glutes':
            metrics[skill]['anterior_collar_tail'] = {
                'reference_domain': 'old Z > .04 m and old Y > .90 m',
                'maximum_displacement_m': float(length[anterior].max()),
                'vertices_over_point_one_mm': int((length[anterior] > .0001).sum()),
            }
    overlaps = {}
    for i, left in enumerate(SKILLS):
        for right in SKILLS[i+1:]:
            dl, dr = p.targets[ARTIST_KEYS[left]], p.targets[ARTIST_KEYS[right]]
            simultaneous = np.minimum(np.linalg.norm(dl, axis=1), np.linalg.norm(dr, axis=1))
            shared = simultaneous > adapter.EXTRACTION_ATOL_M
            overlaps[f'{left}:{right}'] = {
                'shared_vertices': int(shared.sum()),
                'reference_bounds_m': [old.positions[shared].min(axis=0).tolist(), old.positions[shared].max(axis=0).tolist()] if shared.any() else None,
                'max_shared_displacements_m': [float(np.linalg.norm(d[shared], axis=1).max()) if shared.any() else 0 for d in (dl, dr)],
                'maximum_simultaneous_smaller_displacement_m': float(simultaneous.max()),
                'both_over_point_one_mm_vertices': int((simultaneous > .0001).sum()),
                'both_over_one_mm_vertices': int((simultaneous > .001).sum()),
            }
    peak_cross = {skill: {other: float(np.linalg.norm(p.targets[ARTIST_KEYS[other]][metrics[skill]['peak_vertex']]))
                          for other in SKILLS} for skill in SKILLS}
    all_delta = sum(p.targets[name] for name in ARTIST_KEYS.values())
    old_all_delta = sum(old.targets[name] for name in ARTIST_KEYS.values())
    all_volume = geometry.signed_volume(p.positions+all_delta, p.indices)
    old_all_volume = geometry.signed_volume(old.positions+old_all_delta, old.indices)
    return {'vertices': len(p.positions), 'triangles': len(p.indices),
            'rest_crown_m': float(p.positions[:, 1].max()), 'rest_sole_m': float(p.positions[:, 1].min()),
            'basis_change': {'allowed_domain': BASIS_DOMAIN, 'changed_vertices': int(changed.sum()),
                             'maximum_displacement_m': float(amount.max()),
                             'maximum_xyz_displacement_m': np.abs(offset).max(axis=0).tolist(),
                             'maximum_y_displacement_m': float(np.abs(offset[:, 1]).max()),
                             'changed_bounds_m': [old.positions[changed].min(axis=0).tolist(), old.positions[changed].max(axis=0).tolist()],
                             'old_volume_m3': old_volume, 'volume_m3': new_volume, 'v3_volume_ratio': new_volume/old_volume,
                             'y_coordinates_exact': bool(np.array_equal(p.positions[:, 1], old.positions[:, 1])),
                             'stature_exact': True, 'normals_recomputed': True},
            'artist_fields': metrics, 'legacy_delta_buffers_exact': True, 'calf_delta_exact': True,
            'actual_peak_cross_displacements_m': peak_cross, 'anatomical_feather_overlaps': overlaps,
            'all_max_volume_m3': all_volume, 'all_max_v3_volume_ratio': all_volume/old_all_volume,
            'all_max_added_volume_v3_ratio': (all_volume-new_volume)/(old_all_volume-old_volume),
            'asset_version_diagnostics': _asset_version_diagnostics(p, old),
            'selected_prototype_geometry_exact': True,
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
    np.testing.assert_array_equal(p.positions.astype(np.float32), reference.primitives[0].positions)
    np.testing.assert_array_equal(p.indices, reference.primitives[0].indices)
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
        'prototype_only': False, 'fresh_blender_export': True, 'source_method': 'actual_blender_key_blocks',
        'script': INPUTS[0], 'blender': bpy.app.version_string, 'numpy': np.__version__, 'inputs': before,
        'script_sha256': before[INPUTS[0]], 'selected_prototype': SELECTED_PROTOTYPE,
        'base_authoring': baseline.extras.get('authoring'), 'artist_keys': ARTIST_KEYS,
        'local_basis_correction': True, 'basis_change_domain': BASIS_DOMAIN,
        'local_basis_y_redistribution': True,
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
