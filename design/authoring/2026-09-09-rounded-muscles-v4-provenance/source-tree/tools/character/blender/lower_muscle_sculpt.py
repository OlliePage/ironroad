# out: design/authoring/2026-09-08-lower-muscles-v2/muscles.source.glb
"""Distinct anatomical leg sculpts on the unchanged v8 body, source study only.

Each real Blender artist key is authored from local anatomical coordinates,
not by partitioning ir_mass_lower. The canonical body, skeleton, material,
weights, topology and five legacy keys remain exact. The production evaluator
still ignores artist_leg_*; this is not a schema migration or art approval.

    Blender -b --python tools/character/blender/lower_muscle_sculpt.py -- \
        --body-sha256 <held-body.py-sha256>

Only the new declared source/receipt are written; the rejected first study
is preserved. No downloaded mesh, image generation, network or .blend source.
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
import _rig
import lower_muscle_study as adapter

REPO = _rig.REPO
BODY_AUTHOR = REPO/'tools/character/blender/body.py'
OUT = REPO/'design/authoring/2026-09-08-lower-muscles-v2/muscles.source.glb'
SKILLS = adapter.SKILLS
ARTIST_KEYS = adapter.ARTIST_KEYS
evaluate_study = adapter.evaluate_study
controls_from_levels = adapter.controls_from_levels
INPUTS = (
    'tools/character/blender/lower_muscle_sculpt.py',
    'tools/character/blender/lower_muscle_study.py',
    'tools/character/blender/body.py',
    'tools/character/blender/_rig.py',
    'tools/character/ironroad_character/contract.py',
    'tools/character/ironroad_character/gltf.py',
    'tools/character/ironroad_character/mathutil.py',
    'tools/character/ironroad_character/appearance.py',
    'design/style/character.png',
)
FIELD_DESIGN = {
    'quads': {
        'shape': 'Anterior rectus and broad lateral vastus belly; lower medial teardrop, no posterior thigh growth',
        'support_y_m': [.515, .945], 'core_y_m': [.575, .84],
        'landmarks_m': {'rectus': [.10, .76, .07], 'lateral_vastus': [.147, .715, .055],
                        'medial_vastus': [.061, .595, .055]},
        'primary_direction': '+Z anterior',
    },
    'hamstrings': {
        'shape': 'Long paired posterior thigh bellies, lateral belly slightly higher; fades beneath the glute',
        'support_y_m': [.53, .915], 'core_y_m': [.60, .81],
        'landmarks_m': {'lateral_belly': [.13, .737, -.07], 'medial_belly': [.08, .685, -.07]},
        'primary_direction': '-Z posterior',
    },
    'glutes': {
        'shape': 'Paired high posterior domes with restrained lateral medius; distinct rounded lower buttock transition',
        'support_y_m': [.885, 1.085], 'core_y_m': [.965, 1.015],
        'landmarks_m': {'posterior_dome': [.09, .965, -.085], 'lateral_medius': [.146, .97, -.035]},
        'primary_direction': '-Z posterior, modest lateral X; no anterior pelvis/abdomen expansion',
    },
    'calves': {
        'shape': 'Posterior medial/lateral gastrocnemius bellies, medial lower; broad soleus fades into fixed Achilles',
        'support_y_m': [.19, .47], 'core_y_m': [.245, .425],
        'landmarks_m': {'medial_belly': [.082, .35, -.055], 'lateral_belly': [.122, .382, -.045]},
        'primary_direction': '-Z posterior',
    },
}


def _g(value, centre, width):
    return np.exp(-.5*((value-centre)/width)**2)


def _s(lo, hi, value):
    return adapter._smooth(lo, hi, value)


def muscle_fields(positions):
    """Independent, bilateral sculpt displacements in canonical metres.

    +Y is up, +Z anterior; the leg axes are near x=+/-0.10 m. Growth is
    transverse only. Broad bellies overlap smoothly within each muscle but
    have distinct centres and directions; no old growth vector is an input.
    Anatomical feathers may overlap between groups without coupling controls.
    """
    p = adapter._points(positions, 'positions')
    x, y, z = p.T
    ax = np.abs(x)
    side = np.sign(x)
    u = ax-.10
    centre_z = np.interp(y, [.15, .35, .50, .75, .95], [0, -.01, .005, -.007, -.01])
    front = _s(-.012, .035, z-centre_z)
    back = _s(-.008, .042, centre_z-z)
    # A quiet central cleft and compact lateral support prevent unrelated
    # abdominal/midline skin or the rest-pose hands from inheriting leg keys.
    domain = _s(.012, .035, ax)*(1-_s(.205, .25, ax))
    result = {name: np.zeros_like(p) for name in ARTIST_KEYS.values()}

    # Front thigh: the outer sweep is broader and higher than the medial
    # teardrop. These are shallow continuous bellies, not carved lines or
    # attached spheres. The patella and anterior pelvis remain fixed.
    q = result[ARTIST_KEYS['quads']]
    q_support = domain*_s(.515, .575, y)*(1-_s(.84, .945, y))*front
    rectus = .024*_g(u, 0, .029)*_g(y, .76, .105)
    lateral = .028*_g(u, .047, .040)*_g(y, .715, .118)
    medial = .024*_g(u, -.039, .024)*_g(y, .595, .057)
    q[:, 2] = q_support*(rectus+lateral+medial)
    q[:, 0] = side*q_support*(
        .019*_g(u, .062, .038)*_g(y, .72, .105)
        -.007*_g(u, -.044, .022)*_g(y, .605, .062))

    # Posterior thigh: longitudinal hamstring bellies lie below the glute,
    # not on the front surface and not at the glute's pelvic-height centre.
    h = result[ARTIST_KEYS['hamstrings']]
    h_support = domain*_s(.53, .60, y)*(1-_s(.81, .915, y))*back
    h[:, 2] = -h_support*(.023*_g(u, .030, .037)*_g(y, .737, .118)
                         +.018*_g(u, -.020, .035)*_g(y, .685, .115))
    h[:, 0] = (side*h_support*.005*np.tanh(u/.035)
               *_g(u, 0, .070)*_g(y, .72, .12))

    # Paired buttock domes above the posterior thigh. The lower feather
    # produces a rounded glute/leg transition without carving a crease.
    # Keep the groin saddle and long posterior thigh boundary out of its
    # steep rise: the dome remains high above the hamstring belly. Side
    # fullness remains posterior to the anterior pelvic surface.
    g = result[ARTIST_KEYS['glutes']]
    g_height = domain*_s(.885, .965, y)*(1-_s(1.015, 1.085, y))
    g[:, 2] = -g_height*back*.042*_g(ax, .09, .057)*_g(y, .945, .063)
    g[:, 0] = (side*g_height*_s(-.005, .05, -z)*.014
               *_g(ax, .146, .040)*_g(y, .97, .065))

    # Calf anatomy: two posterior bellies with slightly different heights;
    # soleus carries a small lower sweep. Front tibia, knee and Achilles stay
    # out of the named growth instead of receiving uniform shin inflation.
    c = result[ARTIST_KEYS['calves']]
    c_support = domain*_s(.19, .245, y)*(1-_s(.425, .47, y))*back
    c[:, 2] = -c_support*(.021*_g(u, -.018, .024)*_g(y, .35, .070)
                         +.018*_g(u, .022, .026)*_g(y, .382, .060)
                         +.006*_g(u, 0, .044)*_g(y, .302, .085))
    c[:, 0] = (side*c_support*.006*np.tanh(u/.025)
               *_g(u, 0, .055)*_g(y, .35, .080))
    return result


def input_hashes():
    return {name: hashlib.sha256((REPO/name).read_bytes()).hexdigest() for name in INPUTS}


def key_coordinates_for_export(basis, delta):
    """Author real key coordinates stable under float32 POSITION/delta export.

    A small coordinate can more than double under a local muscle field;
    subtracting its float32 basis then rounding the delta can otherwise lose
    one ULP on readback. Resolve that rounding before writing the Blender key,
    never by weakening the actual-key digest guard or changing the basis.
    """
    basis = adapter._points(basis, 'positions')
    delta = adapter._points(delta, 'delta')
    if basis.shape != delta.shape:
        raise ValueError('Key delta must match the basis vertex count')
    points = (basis+delta).astype(np.float32)
    for _ in range(8):
        exported_delta = (points.astype(np.float64)-basis).astype(np.float32)
        recovered = (basis+exported_delta).astype(np.float32)
        if np.array_equal(points, recovered):
            if np.max(np.abs(points.astype(np.float64)-(basis+delta))) > adapter.EXTRACTION_ATOL_M:
                raise ValueError('Stable key coordinates exceed the extraction tolerance')
            return points.astype(np.float64)
        points = recovered
    raise ValueError('No stable float32 key coordinate roundtrip')


def checked_output(path):
    path = Path(path)
    if path.resolve() != OUT.resolve() or path.is_symlink():
        raise ValueError('Only the declared lower-muscles-v2 authoring source is allowed')
    if any(p.is_symlink() for p in path.absolute().parents if p != REPO.parent):
        raise ValueError('Authoring output must not pass through a symlink')
    for candidate in (path, path.with_name('study.json')):
        if candidate.exists() or candidate.is_symlink():
            raise ValueError('Existing source/receipt must not be overwritten')
    return path.resolve()


def field_metrics(primitive):
    p = primitive
    expected = muscle_fields(p.positions)
    actual = {name: p.targets[name] for name in ARTIST_KEYS.values()}
    error = max(float(np.abs(actual[name]-expected[name]).max()) for name in expected)
    if error > adapter.EXTRACTION_ATOL_M:
        raise ValueError('Actual Blender coordinates do not preserve the independent sculpt fields')
    fixed = (p.positions[:, 1] <= .18) | (p.positions[:, 1] >= 1.09)
    metrics = {}
    for skill, name in ARTIST_KEYS.items():
        delta = actual[name]
        if np.any(delta[:, 1] != 0) or np.any(delta[fixed] != 0):
            raise ValueError(f'{skill} moved stature or a protected foot/upper-body vertex')
        length = np.linalg.norm(delta, axis=1)
        affected = length > adapter.EXTRACTION_ATOL_M
        metrics[skill] = {
            'maximum_displacement_m': float(length.max()),
            'affected_vertices': int(affected.sum()),
            'support_bounds_m': [p.positions[affected].min(axis=0).tolist(), p.positions[affected].max(axis=0).tolist()],
            'displacement_weighted_centroid_m': np.average(p.positions, weights=length, axis=0).tolist(),
        }
    return {'vertices': len(p.positions), 'triangles': len(p.indices),
            'rest_crown_m': float(p.positions[:, 1].max()), 'rest_sole_m': float(p.positions[:, 1].min()),
            'maximum_extraction_error_m': error, 'artist_fields': metrics,
            'legacy_partition': False, 'regional_growth_conformance': False,
            'multidimensional_acceptance': False, 'garment_conformance': False, 'in_game': False}


def build(body_sha256, output):
    import bpy

    output = checked_output(output)
    before = input_hashes()
    if before['tools/character/blender/body.py'] != body_sha256:
        raise ValueError('body.py is not the explicitly pinned held v8 author')
    spec = importlib.util.spec_from_file_location('lower_sculpt_body_author', BODY_AUTHOR)
    author = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(author)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    obj = author.union_skin(author.anatomy())
    with tempfile.TemporaryDirectory(prefix='ironroad-lower-muscle-sculpt-basis-') as scratch:
        baseline = author.rig_and_export(obj, Path(scratch)/'baseline.source.glb')
    p = baseline.primitives[0]
    for name, delta in muscle_fields(p.positions).items():
        key = obj.shape_key_add(name=name, from_mix=False)
        points = key_coordinates_for_export(p.positions, delta)
        key.data.foreach_set('co', np.asarray([_rig.to_blender(v) for v in points]).ravel())
        key.value = 0
    for key in obj.data.shape_keys.key_blocks:
        key.value = 0
    document = _rig.source_document(obj, asset_id='experimental_lower_muscle_sculpt_v2', kind='body_source')
    document.primitives[0].texcoords = p.texcoords.copy()
    document.primitives[0].material = p.material
    document.materials = copy.deepcopy(baseline.materials)
    adapter.append_artist_targets(document, obj.data)
    adapter.check_preserved_basis(document, baseline)
    checks = field_metrics(document.primitives[0])
    key_digests = {name: adapter.array_sha256(adapter.blender_key_positions(obj.data, name))
                   for name in ARTIST_KEYS.values()}
    document.extras['authoring'] = {
        'experimental_lower_muscles': True, 'anatomical_sculpt_version': 2,
        'stage': 2, 'art_approved': False, 'in_game': False, 'production_schema': False,
        'script': INPUTS[0], 'blender': bpy.app.version_string, 'numpy': np.__version__, 'inputs': before,
        'base_authoring': baseline.extras.get('authoring'), 'artist_keys': ARTIST_KEYS,
        'field_method': 'independent_anatomical_displacement_fields', 'legacy_partition': False,
        'field_design': FIELD_DESIGN, 'actual_blender_key_positions_sha256': key_digests,
        'legacy_keys_preserved': list(p.targets),
        'export_adapter': 'Unchanged _rig exporter plus actual Blender artist key-block readback; production ignores these keys',
        'control_projection': 'Independent display(u(current_level))/1000 per muscle; all legacy ir_* controls remain zero',
        'checks': checks,
    }
    with tempfile.TemporaryDirectory(prefix='ironroad-lower-muscle-sculpt-roundtrip-') as scratch:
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
