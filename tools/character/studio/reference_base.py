"""Export a fresh, neutral MakeHuman base for the reference-led level-one study.

Run inside the existing isolated Blender/MPFB installation. The older growth
proof is preserved; this base does not inherit its pixel head or fist pose.
"""
from pathlib import Path
import argparse
import sys
import json
import bpy
import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / 'pixel'))
import mpfb_build as source

GROWTH_REGIONS = ('chest', 'back', 'shoulders', 'upperarm', 'forearms',
                  'upperleg', 'glutes', 'calves')


def muscle_target_deltas(human, rest_coords):
    """Extract only MPFB's eight additive muscle targets in local rest metres."""
    data = {}
    previous_active = human.active_shape_key_index
    try:
        for key in GROWTH_REGIONS:
            delta = np.zeros_like(rest_coords)
            for name in source.TARGETS[key]:
                target = source.TargetService.load_target(
                    human, source.target_path(name), weight=1.0,
                    name=f'__reference_growth_{key}__')
                try:
                    delta += source.evaluated_coords(human) - rest_coords
                finally:
                    human.shape_key_remove(target)
                if not np.array_equal(source.evaluated_coords(human), rest_coords):
                    raise AssertionError(f'Muscle target {name} changed the neutral shape')
            data[f'growth:target:{key}'] = delta
    finally:
        human.active_shape_key_index = previous_active
    return data


def pose_mapping(human, rig, rest_coords, posed_coords, scale):
    """Return the fixed-pose derivative from local rest metres to export metres.

    MPFB transfers the mesh's location to its new armature parent. Blender's
    armature matrices must therefore be conjugated into the mesh's local space;
    using the armature location as another translation would apply it twice.
    Unweighted helper vertices retain the identity deformation, as in Blender.
    """
    bones = [bone.name for bone in rig.data.bones if bone.use_deform]
    weights = source.skin_weights(human, bones).astype(np.float64)
    totals = weights.sum(axis=1, keepdims=True)
    bound = totals[:, 0] > 0
    np.divide(weights, totals, out=weights, where=totals > 0)
    mesh_to_rig = np.array(rig.matrix_world.inverted() @ human.matrix_world)
    rig_to_mesh = np.linalg.inv(mesh_to_rig)
    matrices = rig_to_mesh @ source.deform_matrices(rig, bones) @ mesh_to_rig
    linear = np.einsum('vb,bij->vij', weights, matrices[:, :3, :3])
    translation = np.einsum('vb,bi->vi', weights, matrices[:, :3, 3])
    linear[~bound] = np.eye(3)
    reconstructed = np.einsum('vij,vj->vi', linear, rest_coords) + translation
    error = float(np.max(np.abs(reconstructed - posed_coords)))
    validation = {
        'weighted_pose_reconstruction_max_error_m': error,
        'unweighted_vertices': int((~bound).sum()),
        'mesh_to_armature': mesh_to_rig.tolist(),
        'pose_mapping_method': 'weighted_deform_matrices',
    }
    # Preserve-volume skinning uses a different, but still fixed-pose affine,
    # map for each vertex. Measure that map without changing any modifier.
    preserve_volume = any(mod.type == 'ARMATURE' and mod.show_viewport
                          and mod.use_deform_preserve_volume
                          for mod in human.modifiers)
    if preserve_volume or error > 3e-6:
        epsilon = .005
        deltas = [np.broadcast_to(axis * epsilon, rest_coords.shape)
                  for axis in np.eye(3)]
        evaluations = evaluate_rest_deltas(human, posed_coords, deltas)
        linear = np.stack([(coords - posed_coords) / epsilon
                           for coords in evaluations], axis=2)
        validation.update(
            pose_mapping_method='evaluated_armature_jacobian',
            basis_probe_displacement_m=epsilon,
            original_coords_restored_exactly=True,
        )
    return {
        'rest_coords': rest_coords,
        'skin_weights': weights,
        'bone_names': np.asarray(bones),
        'pose_linear': linear * scale,
    }, validation


def evaluate_rest_deltas(human, original_coords, deltas):
    """Evaluate additive metre displacements without changing the identity mix."""
    keys = human.data.shape_keys
    if keys is None or not keys.use_relative:
        raise RuntimeError('Validation requires the existing relative MPFB shape keys')
    basis = keys.reference_key
    basis_coords = np.empty((len(human.data.vertices), 3))
    basis.data.foreach_get('co', basis_coords.ravel())
    previous_active = human.active_shape_key_index
    probe = human.shape_key_add(name='__reference_pose_mapping_probe__', from_mix=False)
    evaluations = []
    try:
        probe.relative_key = basis
        probe.value = 1.0
        for delta in deltas:
            probe.data.foreach_set('co', (basis_coords + delta).ravel())
            keys.update_tag()
            evaluations.append(source.evaluated_coords(human))
    finally:
        human.shape_key_remove(probe)
        human.active_shape_key_index = previous_active
        restored = source.evaluated_coords(human)
    if not np.array_equal(restored, original_coords):
        raise AssertionError('Pose validation did not restore the exact original coordinates')
    return evaluations


def validate_pose_mapping(human, original_coords, pose_linear, scale):
    """Check Blender's response to a reversible, spatially varying 0.2 mm delta.

    Normalization stays fixed at the unmodified base's scale and ground offset.
    A relative shape key adds only the synthetic delta to the existing identity
    mix, before skinning. The original evaluated coordinates must be restored
    exactly after the temporary key is removed.
    """
    index = np.arange(len(original_coords), dtype=np.float64)
    delta = 0.0002 * np.column_stack((
        np.sin(index * .137), np.cos(index * .173), np.sin(index * .071 + .4)))
    positive, negative = evaluate_rest_deltas(human, original_coords, (delta, -delta))
    observed = (positive - negative) * (0.5 * scale)
    expected = np.einsum('vij,vj->vi', pose_linear, delta)
    error = float(np.max(np.abs(observed - expected)))
    if error > 2e-6:
        raise AssertionError(f'Blender finite-difference mapping error: {error:.8g} m')
    return {'finite_difference_max_error_m': error, 'original_coords_restored_exactly': True}


def compare_existing_base(path, data):
    """Require every old archive field to remain identical before writing."""
    with np.load(path, allow_pickle=False) as previous:
        changed = [key for key in previous.files
                   if key not in data or not np.array_equal(previous[key], data[key])]
    if changed:
        raise AssertionError(f'Existing reference fields changed: {changed}')
    return str(path)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('out', type=Path)
    parser.add_argument('--validate-pose-mapping', action='store_true',
                        help='Check a temporary synthetic rest delta through Blender')
    parser.add_argument('--compare-base', type=Path,
                        help='Require all fields of an existing archive to be unchanged')
    args = parser.parse_args(sys.argv[sys.argv.index('--') + 1:])
    out = args.out
    out.parent.mkdir(parents=True, exist_ok=True)
    bpy.context.preferences.filepaths.temporary_directory = str(out.parent / 'tmp')
    source.IDENTITY.update(age=.58, proportions=.65)
    source.IDENTITY_TARGETS = {
        'head/head-square': .20,
        'head/head-round': .08,
        'chin/chin-width-incr': .18,
        'chin/chin-prominent-incr': .20,
        'nose/nose-scale-depth-incr': .22,
        'nose/nose-scale-vert-incr': .12,
        'nose/nose-curve-convex': .12,
        'eyebrows/eyebrows-angle-down': .32,
        'eyebrows/eyebrows-trans-forward': .20,
        'eyes/l-eye-eyefold-up': .25,
        'eyes/r-eye-eyefold-up': .25,
        'eyes/l-eye-bag-incr': .13,
        'eyes/r-eye-bag-incr': .13,
        'torso/measure-shoulder-dist-decr': .55,
        'torso/torso-scale-horiz-decr': .10,
        'hip/hip-scale-horiz-decr': .40,
    }
    # Each build uses the same identity. Build the muscular macro first because
    # source.human clears the scene; the neutral body remains the exported base.
    bulk_coords = source.evaluated_coords(
        source.human({'muscle': 1.0, 'weight': .50})).copy()
    human = source.human({'muscle': .10, 'weight': .27})
    groups = source.group_masks(human)
    rest_coords = source.evaluated_coords(human).copy()
    if len(rest_coords) != 19158:
        raise AssertionError(f'Unexpected source topology: {len(rest_coords)} vertices')
    if bulk_coords.shape != rest_coords.shape:
        raise AssertionError('Muscular macro changed the source vertex topology')
    growth = {'growth:bulk': bulk_coords - rest_coords}
    growth.update(muscle_target_deltas(human, rest_coords))
    rig = source.HumanService.add_builtin_rig(human, 'default')
    steps = [('upperarm01.L', 'Y', 25), ('upperarm01.R', 'Y', -25),
             ('lowerarm01.L', 'X', 50), ('lowerarm01.R', 'X', 50),
             ('upperleg01.L', 'Y', 1), ('upperleg01.R', 'Y', -1),
             ('foot.L', 'Z', 5), ('foot.R', 'Z', -5)]
    for side in ('L', 'R'):
        steps += [(f'finger{finger}-{joint}.{side}', 'LX', angle)
                  for finger, angle in [(2, 7), (3, 10), (4, 12), (5, 15)]
                  for joint in (1, 2, 3)]
    source.pose_rig(rig, steps)
    coords = source.evaluated_coords(human)
    original_coords = coords.copy()
    visible = groups['body']
    low, high = coords[visible, 2].min(), coords[visible, 2].max()
    scale = 1.8 / (high-low)
    coords[:, 2] -= low
    coords *= scale
    data = {'coords': coords, 'faces': source.triangles(human.data)}
    mapping, validation = pose_mapping(human, rig, rest_coords, original_coords, scale)
    data.update(mapping)
    data.update(growth)
    data['normalization_scale'] = np.asarray(scale)
    data['normalization_low'] = np.asarray(low)
    if args.validate_pose_mapping:
        validation.update(validate_pose_mapping(
            human, original_coords, data['pose_linear'], scale))
    for key, mask in groups.items():
        data['group:'+key] = mask
    # Preserve the source UV layout along with the explicit quad topology.
    lengths = np.array([len(p.vertices) for p in human.data.polygons])
    data['poly_lengths'] = lengths
    data['poly_vertices'] = np.concatenate([np.array(p.vertices) for p in human.data.polygons])
    uv = human.data.uv_layers.active
    if uv:
        data['loop_uv'] = np.array([list(loop.uv) for loop in uv.data])
    if args.compare_base:
        validation['identical_existing_base'] = compare_existing_base(args.compare_base, data)
    np.savez_compressed(out, **data)
    (out.parent/'base-provenance.json').write_text(json.dumps({
        'source':'MakeHuman MPFB installed CC0 base; new neutral level-one study',
        'identity_macros':source.IDENTITY, 'targets':source.IDENTITY_TARGETS,
        'body_macros':{'muscle':.10,'weight':.27}, 'stature_m':1.8,
        'posed_neutral':True, 'runtime_rig_qualified':False,
        'rest_coords_space':'unposed mesh-local metres before normalization',
        'pose_linear_space':'rest displacement to normalized fixed-pose displacement',
        'growth_space':'additive unposed mesh-local metres before normalization',
        'growth_bulk_macros':{'muscle':1.0,'weight':.50},
        'growth_targets':{key:source.TARGETS[key] for key in GROWTH_REGIONS},
        'growth_targets_neutral_restored_exactly':True,
        'normalization_scale':float(scale), 'normalization_low':float(low),
        'pose_mapping_validation':validation,
        'vertices':len(coords), 'quads':int((lengths==4).sum())},indent=2)+'\n')
    print('REFERENCE BASE SAVED', out, flush=True)


if __name__ == '__main__':
    main()
