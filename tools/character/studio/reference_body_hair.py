"""Sparse body hair with fixed roots on the body's live subdivided surface.

The separate ribbon mesh stores evaluated triangle IDs, barycentric roots and
local strand offsets. Geometry Nodes samples the body after its growth keys
and subdivision; it never asks the body to evaluate this hair object.
"""
import hashlib

import bpy
import numpy as np

from materials import material


_MARKER = 'ironroad_attached_body_hair'
_REGIONS = (('chest', 1600), ('forearms', 1200), ('shins', 1400))
_POINTS_PER_STRAND = 8


def _smooth(low, high, values):
    t = np.clip((values-low)/(high-low), 0., 1.)
    return t*t*(3.-2.*t)


def _normalize(values):
    return values/np.maximum(np.linalg.norm(values, axis=1, keepdims=True), 1e-12)


def _surface(body):
    deps = bpy.context.evaluated_depsgraph_get()
    deps.update()
    evaluated = body.evaluated_get(deps)
    mesh = evaluated.to_mesh()
    try:
        mesh.calc_loop_triangles()
        positions = np.empty((len(mesh.vertices), 3), dtype=np.float32)
        normals = np.empty_like(positions)
        mesh.vertices.foreach_get('co', positions.ravel())
        mesh.vertices.foreach_get('normal', normals.ravel())
        triangles = np.empty((len(mesh.loop_triangles), 3), dtype=np.int32)
        mesh.loop_triangles.foreach_get('vertices', triangles.ravel())
        # Polygon connectivity stays fixed across growth. A quad's display
        # triangulation may select its other diagonal as its shape changes.
        corners = np.empty(len(mesh.loops), dtype=np.int32)
        lengths = np.empty(len(mesh.polygons), dtype=np.int32)
        mesh.loops.foreach_get('vertex_index', corners)
        mesh.polygons.foreach_get('loop_total', lengths)
        topology_hash = hashlib.sha256(corners.tobytes()+lengths.tobytes()).hexdigest()
        return positions, normals, triangles, len(mesh.polygons), topology_hash
    finally:
        evaluated.to_mesh_clear()


def _density(centres, normals):
    x, y, z = centres.T
    front = _smooth(.05, .65, -normals[:, 1])
    chest = (_smooth(1.235, 1.275, z)*(1-_smooth(1.425, 1.475, z)) *
             (1-_smooth(.125, .165, abs(x)))*front)
    chest *= .20+.80*np.exp(-(x/.055)**2)
    # Measured source hands end below .916 m. Keep a clear wrist margin;
    # lateral forearm roots also remain outside the linen's central volume.
    arms = (_smooth(.94, .97, z)*(1-_smooth(1.13, 1.19, z)) *
            _smooth(.205, .235, abs(x)))
    shins = (_smooth(.145, .18, z)*(1-_smooth(.50, .57, z)) *
             (1-_smooth(.19, .23, abs(x)))*(.25+.75*front))
    return (chest, arms, shins)


def _attribute(mesh, name, data_type, values):
    attr = mesh.attributes.new(name, data_type, 'POINT')
    field = 'vector' if data_type == 'FLOAT_VECTOR' else 'value'
    attr.data.foreach_set(field, np.asarray(values).ravel())


def _attachment_nodes(hair, body, vertex_count, polygon_count):
    tree = bpy.data.node_groups.new('Body hair | live triangle attachment', 'GeometryNodeTree')
    tree.interface.new_socket(name='Geometry', in_out='INPUT', socket_type='NodeSocketGeometry')
    tree.interface.new_socket(name='Geometry', in_out='OUTPUT', socket_type='NodeSocketGeometry')
    nodes, links = tree.nodes, tree.links

    def node(kind, label):
        item = nodes.new(kind)
        item.name = label
        item.label = label
        return item

    def vector(operation, left, right=None):
        item = node('ShaderNodeVectorMath', operation.title())
        item.operation = operation
        links.new(left, item.inputs[0])
        if right is not None:
            links.new(right, item.inputs['Scale'] if operation == 'SCALE' else item.inputs[1])
        return item.outputs['Vector']

    def attr(name, data_type):
        item = node('GeometryNodeInputNamedAttribute', name)
        item.data_type = data_type
        item.inputs['Name'].default_value = name
        return item.outputs['Attribute']

    incoming = node('NodeGroupInput', 'Stored strand mesh')
    output = node('NodeGroupOutput', 'Attached strand mesh')
    source = node('GeometryNodeObjectInfo', 'Live body surface')
    source.transform_space = 'RELATIVE'
    source.inputs['Object'].default_value = body
    source.inputs['As Instance'].default_value = False
    position = node('GeometryNodeInputPosition', 'Body vertex position')
    normal = node('GeometryNodeInputNormal', 'Body vertex normal')
    bary = node('ShaderNodeSeparateXYZ', 'Stored barycentric root')
    links.new(attr('bh_bary', 'FLOAT_VECTOR'), bary.inputs[0])
    offset = node('ShaderNodeSeparateXYZ', 'Stored strand offsets')
    links.new(attr('bh_offset', 'FLOAT_VECTOR'), offset.inputs[0])
    positions, normals = [], []
    for index in range(3):
        vertex_id = attr(f'bh_v{index}', 'INT')
        for field, target, label in ((position.outputs[0], positions, 'position'),
                                      (normal.outputs[0], normals, 'normal')):
            sample = node('GeometryNodeSampleIndex', f'Body v{index} {label}')
            sample.data_type = 'FLOAT_VECTOR'
            sample.domain = 'POINT'
            sample.clamp = False
            links.new(source.outputs['Geometry'], sample.inputs['Geometry'])
            links.new(field, sample.inputs['Value'])
            links.new(vertex_id, sample.inputs['Index'])
            target.append(sample.outputs['Value'])

    def weighted(values):
        terms = [vector('SCALE', value, bary.outputs[i]) for i, value in enumerate(values)]
        return vector('ADD', vector('ADD', terms[0], terms[1]), terms[2])

    root = weighted(positions)
    n = vector('NORMALIZE', weighted(normals))
    edge = vector('SUBTRACT', positions[1], positions[0])
    bitangent = vector('NORMALIZE', vector('CROSS_PRODUCT', n, edge))
    tangent = vector('NORMALIZE', vector('CROSS_PRODUCT', bitangent, n))
    terms = [vector('SCALE', value, offset.outputs[i])
             for i, value in enumerate((tangent, bitangent, n))]
    displacement = vector('ADD', vector('ADD', terms[0], terms[1]), terms[2])
    place = node('GeometryNodeSetPosition', 'Reattach stored roots and strand shape')
    links.new(incoming.outputs['Geometry'], place.inputs['Geometry'])
    links.new(root, place.inputs['Position'])
    links.new(displacement, place.inputs['Offset'])

    # Different subdivision counts must hide the geometry rather than sample
    # unrelated vertex IDs. Same-count topology edits require a fresh bind.
    size = node('GeometryNodeAttributeDomainSize', 'Required body topology')
    size.component = 'MESH'
    links.new(source.outputs['Geometry'], size.inputs['Geometry'])
    checks = []
    for socket, expected in (('Point Count', vertex_count), ('Face Count', polygon_count)):
        check = node('ShaderNodeMath', 'Check '+socket)
        check.operation = 'COMPARE'
        links.new(size.outputs[socket], check.inputs[0])
        check.inputs[1].default_value = expected
        check.inputs[2].default_value = .1
        checks.append(check.outputs[0])
    both = node('ShaderNodeMath', 'Topology counts match')
    both.operation = 'MULTIPLY'
    for index, check in enumerate(checks):
        links.new(check, both.inputs[index])
    guard = node('GeometryNodeSwitch', 'Hide if body topology changed')
    guard.input_type = 'GEOMETRY'
    links.new(both.outputs[0], guard.inputs['Switch'])
    links.new(place.outputs['Geometry'], guard.inputs['True'])
    links.new(guard.outputs[0], output.inputs['Geometry'])
    modifier = hair.modifiers.new('Follow live body triangles', 'NODES')
    modifier.node_group = tree


def attach_body_hair(body):
    """Create once at level one, or return the body's existing attached hair.

    The body must retain its current topology and subdivision level two in
    viewport and render. Root identity is fixed for all muscle levels.
    """
    if body.type != 'MESH':
        raise ValueError('Body hair requires the traveller mesh')
    subdivisions = [mod for mod in body.modifiers if mod.type == 'SUBSURF']
    if (len(subdivisions) != 1 or subdivisions[0].levels != 2 or
            subdivisions[0].render_levels != 2 or not subdivisions[0].show_viewport or
            not subdivisions[0].show_render):
        raise ValueError('Body hair requires fixed subdivision level two in viewport and render')
    positions, normals, triangles, polygon_count, topology_hash = _surface(body)
    existing = []
    for obj in bpy.data.objects:
        if not obj.get(_MARKER):
            continue
        for modifier in obj.modifiers:
            if modifier.type == 'NODES' and modifier.node_group:
                source = modifier.node_group.nodes.get('Live body surface')
                if source and source.inputs['Object'].default_value == body:
                    existing.append(obj)
    if len(existing) > 1:
        raise ValueError('Multiple body-hair attachments already refer to this body')
    if existing:
        hair = existing[0]
        if (hair.get('body_topology_sha256') != topology_hash or
                hair.get('body_vertex_count') != len(positions)):
            raise ValueError('Body topology changed; stored hair roots cannot be reused')
        return hair
    if body.data.shape_keys and any(abs(key.value) > 1e-7
                                   for key in body.data.shape_keys.key_blocks[1:]):
        raise ValueError('Create body hair once with all muscle levels at one')
    centres = positions[triangles].mean(1)
    face_normals = _normalize(normals[triangles].mean(1))
    area = np.linalg.norm(np.cross(positions[triangles[:, 1]]-positions[triangles[:, 0]],
                                   positions[triangles[:, 2]]-positions[triangles[:, 0]]), axis=1)
    density = _density(centres, face_normals)
    rng = np.random.default_rng(42017)
    selected, region_ids = [], []
    for index, ((name, count), weights) in enumerate(zip(_REGIONS, density)):
        weights = area*weights
        if not np.isfinite(weights).all() or weights.sum() <= 0:
            raise ValueError(f'No eligible body-hair triangles for {name}')
        selected.extend(rng.choice(len(triangles), count, p=weights/weights.sum()))
        region_ids.extend([index]*count)
    roots = triangles[np.asarray(selected)]
    u, v = rng.random((2, len(roots)))
    s = np.sqrt(u)
    bary = np.c_[1-s, s*(1-v), s*v]
    root_position = (positions[roots]*bary[:, :, None]).sum(1)
    n = _normalize((normals[roots]*bary[:, :, None]).sum(1))
    edge = positions[roots[:, 1]]-positions[roots[:, 0]]
    b = _normalize(np.cross(n, edge))
    t = _normalize(np.cross(b, n))
    direction = np.tile([0., 0., -1.], (len(roots), 1))
    direction[:, 0] = .30*np.tanh(root_position[:, 0]/.045)+rng.normal(0., .15, len(roots))
    direction = _normalize(direction-n*(direction*n).sum(1)[:, None])
    across = np.cross(n, direction)
    length = rng.uniform(.0012, .0039, (len(roots), 1))
    half_width = rng.uniform(.000027, .000045, (len(roots), 1))
    lift = rng.uniform(.00018, .00048, (len(roots), 1))
    curl = rng.uniform(-.00035, .00035, (len(roots), 1))
    offsets = []
    for progress in (0., .34, .70, 1.):
        centre = (direction*length*progress + across*curl*np.sin(progress*np.pi) +
                  n*(.00010+lift*np.sin(progress*np.pi*.85)))
        width = half_width*(1-.95*progress)
        offsets.extend([centre-across*width, centre+across*width])
    world_offsets = np.stack(offsets, axis=1)
    local_offsets = np.stack([(world_offsets*axis[:, None, :]).sum(2) for axis in (t, b, n)], axis=2)
    vertices = (root_position[:, None, :]+world_offsets).reshape(-1, 3)
    starts = np.arange(len(roots))*_POINTS_PER_STRAND
    faces = np.concatenate([np.c_[starts+2*i, starts+2*i+2, starts+2*i+3, starts+2*i+1]
                            for i in range(3)])
    mesh = bpy.data.meshes.new('Body hair | tapered ribbon geometry')
    mesh.from_pydata(vertices.tolist(), [], faces.tolist())
    mesh.update()
    hair = bpy.data.objects.new('Body hair | 4200 attached fibres', mesh)
    bpy.context.collection.objects.link(hair)
    hair.matrix_world = body.matrix_world.copy()
    for index in range(3):
        _attribute(mesh, f'bh_v{index}', 'INT', np.repeat(roots[:, index], _POINTS_PER_STRAND))
    _attribute(mesh, 'bh_bary', 'FLOAT_VECTOR', np.repeat(bary, _POINTS_PER_STRAND, axis=0))
    _attribute(mesh, 'bh_offset', 'FLOAT_VECTOR', local_offsets)
    _attribute(mesh, 'bh_root_id', 'INT', np.repeat(np.arange(len(roots)), _POINTS_PER_STRAND))
    _attribute(mesh, 'bh_region', 'INT', np.repeat(region_ids, _POINTS_PER_STRAND))
    for name, colour in (('dark brown', (.18, .12, .075)),
                         ('warm brown', (.27, .19, .12)), ('muted grey', (.34, .30, .25))):
        surface = material('Body hair | '+name, colour, .58)
        surface.node_tree.nodes.get('Principled BSDF').inputs['Specular IOR Level'].default_value = .20
        mesh.materials.append(surface)
    strand_material = rng.choice(3, len(roots), p=[.65, .30, .05])
    mesh.polygons.foreach_set('material_index', np.tile(strand_material, 3))
    hair[_MARKER] = 1
    hair['strand_count'] = len(roots)
    hair['body_vertex_count'] = len(positions)
    hair['body_polygon_count'] = polygon_count
    hair['body_topology_sha256'] = topology_hash
    hair['initial_triangle_sha256'] = hashlib.sha256(triangles.tobytes()).hexdigest()
    hair['root_schema'] = 'POINT bh_v0/v1/v2 + bh_bary; eight vertices per fixed bh_root_id; bh_offset in sampled triangle tangent/bitangent/normal frame'
    hair['regions'] = 'chest 1600; forearms 1200; shins 1400; no head, hands, feet or central linen region'
    hair['length_range_m'] = [.0012, .0039]
    hair['qualification'] = 'Actual fine tapered ribbons; roots follow evaluated body. Topology order and subdivision two must remain fixed; no production LOD or animation qualification.'
    _attachment_nodes(hair, body, len(positions), polygon_count)
    return hair
