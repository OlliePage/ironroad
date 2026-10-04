"""Verify attached hair in a saved source without saving or rendering it.

Usage: blender -b SOURCE --python-exit-code 1 --python THIS_FILE -- OUT
Controller/subdivision values change only in memory and are restored in finally.
"""
import argparse
import hashlib
import json
from pathlib import Path
import sys

import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

sys.path.insert(0, str(Path(__file__).resolve().parent))
from reference_controls import set_levels


def _attribute(hair, name, vector=False):
    attribute = hair.data.attributes.get(name)
    expected = 'FLOAT_VECTOR' if vector else 'INT'
    if attribute is None or attribute.domain != 'POINT' or attribute.data_type != expected:
        raise ValueError(f'Missing or incompatible hair root attribute: {name}')
    size = (len(hair.data.vertices), 3) if vector else len(hair.data.vertices)
    values = np.empty(size, dtype=np.float32 if vector else np.int32)
    attribute.data.foreach_get('vector' if vector else 'value', values.ravel())
    return values


def _root_hash(hair):
    digest = hashlib.sha256()
    for name in ('bh_v0', 'bh_v1', 'bh_v2', 'bh_bary', 'bh_offset', 'bh_root_id', 'bh_region'):
        digest.update(_attribute(hair, name, name in ('bh_bary', 'bh_offset')).tobytes())
    return digest.hexdigest()


def _body_hash(body):
    digest = hashlib.sha256()
    values = np.empty(len(body.data.vertices)*3, dtype=np.float32)
    body.data.vertices.foreach_get('co', values)
    digest.update(values.tobytes())
    if body.data.shape_keys:
        for key in body.data.shape_keys.key_blocks:
            key.data.foreach_get('co', values)
            digest.update(key.name.encode())
            digest.update(values.tobytes())
    return digest.hexdigest()


def _evaluated_points(obj):
    deps = bpy.context.evaluated_depsgraph_get()
    deps.update()
    evaluated = obj.evaluated_get(deps)
    mesh = evaluated.to_mesh()
    try:
        points = np.empty((len(mesh.vertices), 3), dtype=np.float32)
        mesh.vertices.foreach_get('co', points.ravel())
        return points
    finally:
        evaluated.to_mesh_clear()


def verify(body, hair, controller):
    count = int(hair['strand_count'])
    assert 3000 <= count <= 5000 and len(hair.data.vertices) == count*8
    triangles = np.stack([_attribute(hair, f'bh_v{i}')[::8] for i in range(3)], axis=1)
    bary = _attribute(hair, 'bh_bary', True)[::8]
    root_ids = _attribute(hair, 'bh_root_id')[::8]
    assert np.array_equal(root_ids, np.arange(count))
    assert np.isfinite(bary).all() and np.all(bary >= 0) and np.allclose(bary.sum(1), 1)
    for name in ('bh_v0', 'bh_v1', 'bh_v2', 'bh_bary', 'bh_root_id', 'bh_region'):
        values = _attribute(hair, name, name == 'bh_bary')
        assert np.array_equal(values, np.repeat(values[::8], 8, axis=0)), name
    offsets = _attribute(hair, 'bh_offset', True).reshape(count, 8, 3)
    root_offsets = offsets[:, :2].mean(1)
    assert np.allclose(root_offsets[:, :2], 0, atol=1e-8)
    assert np.allclose(root_offsets[:, 2], .0001, atol=1e-8, rtol=0)
    assert np.isfinite(offsets).all()
    modifiers = [mod for mod in hair.modifiers if mod.type == 'NODES' and mod.node_group]
    assert len(modifiers) == 1 and modifiers[0].show_viewport and modifiers[0].show_render
    graph = modifiers[0].node_group
    source_node = graph.nodes.get('Live body surface')
    assert source_node and source_node.inputs['Object'].default_value == body
    assert source_node.transform_space == 'RELATIVE'
    assert sum(node.bl_idname == 'GeometryNodeSampleIndex' for node in graph.nodes) == 6
    sub = next(mod for mod in body.modifiers if mod.type == 'SUBSURF')
    assert sub.levels == sub.render_levels == 2 and sub.show_viewport and sub.show_render
    initial_levels = {name: controller[name] for name in controller['skill_names'].split(',')}
    initial_subdivision = sub.levels
    before_body, before_roots = _body_hash(body), _root_hash(hair)
    cases = [('level1', {}), ('balanced99', {name: 99 for name in initial_levels}),
             ('mixed', {'chest': 60, 'forearms': 99, 'calves': 35, 'quads': 70})]
    sample_ids = np.linspace(0, count-1, 256, dtype=int)
    result = {'passed': False, 'source': bpy.data.filepath, 'strand_count': count,
              'root_attributes_sha256': before_roots, 'body_geometry_sha256': before_body,
              'states': {}, 'qualification': 'Fixed evaluated topology and subdivision two; sampled surface clearance is not full strand/cloth collision certification.'}
    anchors = {}
    try:
        for label, levels in cases:
            set_levels(controller, levels)
            deps = bpy.context.evaluated_depsgraph_get()
            deps.update()
            evaluated = body.evaluated_get(deps)
            mesh = evaluated.to_mesh()
            try:
                assert len(mesh.vertices) == hair['body_vertex_count'], (label, 'body vertex count')
                assert len(mesh.polygons) == hair['body_polygon_count'], (label, 'body polygon count')
                corners = np.empty(len(mesh.loops), dtype=np.int32)
                lengths = np.empty(len(mesh.polygons), dtype=np.int32)
                mesh.loops.foreach_get('vertex_index', corners)
                mesh.polygons.foreach_get('loop_total', lengths)
                topology = hashlib.sha256(corners.tobytes()+lengths.tobytes()).hexdigest()
                assert topology == hair['body_topology_sha256'], (label, 'body topology correspondence changed')
                p = np.empty((len(mesh.vertices), 3), dtype=np.float32)
                n = np.empty_like(p)
                mesh.vertices.foreach_get('co', p.ravel())
                mesh.vertices.foreach_get('normal', n.ravel())
                assert triangles.min() >= 0 and triangles.max() < len(p)
                # Object Info RELATIVE uses the hair object's coordinate space.
                transform = np.array(hair.matrix_world.inverted() @ body.matrix_world)
                p = p @ transform[:3, :3].T + transform[:3, 3]
                n = n @ np.linalg.inv(transform[:3, :3])
                n /= np.linalg.norm(n, axis=1, keepdims=True)
                actual = _evaluated_points(hair)
                assert len(actual) == count*8 and np.isfinite(actual).all(), label
                anchor = (p[triangles]*bary[:, :, None]).sum(1)
                normal = (n[triangles]*bary[:, :, None]).sum(1)
                normal /= np.linalg.norm(normal, axis=1, keepdims=True)
                actual_root = (actual[::8]+actual[1::8])*.5
                expected = anchor+normal*.0001
                errors = np.linalg.norm(actual_root-expected, axis=1)
                assert errors.max() < .00001, (label, 'root attachment error', float(errors.max()))
                mesh.calc_loop_triangles()
                faces = [tuple(face.vertices) for face in mesh.loop_triangles]
                tree = BVHTree.FromPolygons(p.tolist(), faces, all_triangles=True)
                distances, signed = [], []
                for index in sample_ids:
                    nearest, nearest_normal, _, distance = tree.find_nearest(Vector(actual_root[index]))
                    assert nearest is not None
                    distances.append(float(distance))
                    signed.append(float((Vector(actual_root[index])-nearest).dot(nearest_normal)))
                assert min(signed) > 0 and max(distances) < .0003, (label, 'surface clearance', min(signed), max(distances))
                assert _root_hash(hair) == before_roots, (label, 'root identity changed')
                anchors[label] = anchor
                result['states'][label] = {
                    'levels': levels, 'body_evaluated_vertices': len(p),
                    'body_topology_sha256': topology,
                    'hair_evaluated_vertices': len(actual), 'roots_checked': count,
                    'root_formula_error_max_m': float(errors.max()),
                    'nearest_surface_samples': len(sample_ids),
                    'surface_distance_max_m': max(distances),
                    'surface_signed_distance_min_m': min(signed),
                    'root_ids_barycentrics_and_offsets_unchanged': True,
                }
                print('BODY HAIR VERIFIED', label, 'root error', float(errors.max()), flush=True)
            finally:
                evaluated.to_mesh_clear()
        for label in ('balanced99', 'mixed'):
            motion = np.linalg.norm(anchors[label]-anchors['level1'], axis=1)
            assert motion.max() > .001, (label, 'no body growth observed')
            result['states'][label]['root_motion_max_m'] = float(motion.max())
        set_levels(controller, {})
        sub.levels = 1
        bpy.context.view_layer.update()
        assert len(_evaluated_points(hair)) == 0, 'Topology-count guard did not hide incompatible roots'
        sub.levels = initial_subdivision
        bpy.context.view_layer.update()
        assert len(_evaluated_points(hair)) == count*8, 'Hair failed to return after restoring subdivision'
        assert _root_hash(hair) == before_roots and _body_hash(body) == before_body
        result.update(passed=True, topology_count_guard_passed=True,
                      body_geometry_and_keys_unchanged=True, root_identity_unchanged=True)
    finally:
        sub.levels = initial_subdivision
        for name, value in initial_levels.items():
            controller[name] = value
        controller.update_tag()
        bpy.context.view_layer.update()
    assert all(controller[name] == value for name, value in initial_levels.items())
    result['original_controller_and_subdivision_restored'] = True
    return result


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('out', type=Path)
    args = parser.parse_args(sys.argv[sys.argv.index('--')+1:])
    body = bpy.data.objects['Traveller | level 1 reference study']
    hair = bpy.data.objects['Body hair | 4200 attached fibres']
    controller = bpy.data.objects['TRAVELLER | muscle levels']
    result = verify(body, hair, controller)
    args.out.mkdir(parents=True, exist_ok=True)
    path = args.out/'body-hair-verification.json'
    path.write_text(json.dumps(result, indent=2)+'\n')
    print('SAVED BODY HAIR VERIFIED', len(result['states']), 'states;', path, flush=True)


if __name__ == '__main__':
    main()
