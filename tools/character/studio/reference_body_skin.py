"""Native MakeHuman UV body diffuse, retaining the existing reference face.

Call attach_body_skin after reference_study.skin_material has been assigned.
Only UVs, a stored blend attribute and the material change; growth keys and
vertex coordinates are untouched. The CC0 diffuse is packed into the blend.
"""
from pathlib import Path
import hashlib

import numpy as np


TEXTURE_PATH = (Path(__file__).resolve().parents[3] /
    'design/authoring/2026-10-04-traveller-reference-study/assets/makehuman-skin/'
    'middleage_lightskinned_male_diffuse.png')
TEXTURE_SHA256 = '3f94f3f6a5cab92dedf5cce392a87332312fc435f1cb44c6e7b897daef9a5fbb'
UV_NAME = 'MakeHuman source UV | CC0 skin'
HEAD_ATTRIBUTE = 'Native skin | preserve head'
UPPER_ATTRIBUTE = 'Native skin | upper body tone'
_MARKER = 'ironroad_native_body_skin_version'
_PREFIX = 'Native body | '
_VERSION = 1


def upper_body_tone_weights(coords):
    """Correct pale torso/arms; retain the already warmer lower-body diffuse."""
    def smooth(low, high, values):
        t = np.clip((values-low)/(high-low), 0., 1.)
        return t*t*(3-2*t)
    x, _, z = np.asarray(coords).T
    trunk = smooth(.98, 1.10, z)
    arms = smooth(.20, .235, abs(x))*smooth(.72, .80, z)
    return np.maximum(trunk, arms)


def apply_upper_body_tone(body, mat):
    """Idempotent local colour balance; head still uses its retained shading."""
    mesh = body.data
    basis = mesh.shape_keys.key_blocks[0].data if mesh.shape_keys else mesh.vertices
    coords = np.empty(len(mesh.vertices)*3, dtype=np.float32)
    basis.foreach_get('co', coords)
    attribute = mesh.attributes.get(UPPER_ATTRIBUTE)
    if attribute is None:
        attribute = mesh.attributes.new(UPPER_ATTRIBUTE, 'FLOAT', 'POINT')
    if attribute.domain != 'POINT' or attribute.data_type != 'FLOAT':
        raise ValueError('Upper-body tone attribute must be POINT/FLOAT')
    attribute.data.foreach_set('value', upper_body_tone_weights(coords.reshape(-1, 3)))
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    def ensure(kind, suffix):
        name = _PREFIX+suffix
        node = nodes.get(name) or nodes.new(kind)
        node.name = name
        return node
    region = ensure('ShaderNodeAttribute', 'Upper body tone region')
    region.attribute_name = UPPER_ATTRIBUTE
    tone = nodes[_PREFIX+'Warm skin tone']
    for channel, multiplier, offset in (('Hue', -.018, .5), ('Saturation', .21, .87)):
        value = ensure('ShaderNodeMath', 'Regional '+channel)
        value.operation = 'MULTIPLY_ADD'
        value.inputs[1].default_value = multiplier
        value.inputs[2].default_value = offset
        links.new(region.outputs['Fac'], value.inputs[0])
        links.new(value.outputs[0], tone.inputs[channel])
    tone.inputs['Value'].default_value = .92


def _same_ring(left, right):
    """Accept cyclic rotation/reversed winding, never a crossed quad."""
    for ring in (right, right[::-1]):
        for start in range(len(ring)):
            if left == ring[start:]+ring[:start]:
                return True
    return False


def _source_uv_for_mesh(mesh, data):
    """Match corners by source polygon and vertex, including UV seam splits."""
    required = ('poly_lengths', 'poly_vertices', 'loop_uv')
    missing = [name for name in required if name not in data]
    if missing:
        raise ValueError('Native skin requires retained source arrays: '+', '.join(missing))
    lengths, vertices, uv = (np.asarray(data[name]) for name in required)
    if (lengths.ndim != 1 or vertices.ndim != 1 or
            not np.issubdtype(lengths.dtype, np.integer) or
            not np.issubdtype(vertices.dtype, np.integer) or
            np.any(lengths < 3) or int(lengths.sum()) != len(vertices) or
            uv.shape != (len(vertices), 2) or not np.isfinite(uv).all()):
        raise ValueError('Native skin source polygon/UV arrays are malformed')
    if not len(vertices) or vertices.min() < 0 or vertices.max() >= len(mesh.vertices):
        raise ValueError('Native skin source vertex IDs do not match this mesh')
    lookup = {}
    offset = 0
    for count in lengths:
        ids = tuple(int(v) for v in vertices[offset:offset+count])
        key = frozenset(ids)
        if len(key) != count or key in lookup:
            raise ValueError('Native skin source has degenerate or ambiguous polygons')
        lookup[key] = (ids, dict(zip(ids, uv[offset:offset+count])))
        offset += count
    result = np.full((len(mesh.loops), 2), np.nan, dtype=np.float32)
    seen = set()
    for polygon in mesh.polygons:
        ids = tuple(int(v) for v in polygon.vertices)
        key = frozenset(ids)
        source = lookup.get(key)
        if source is None or key in seen or not _same_ring(ids, source[0]):
            raise ValueError(f'Native skin topology mismatch at polygon {polygon.index}')
        seen.add(key)
        for loop_index in polygon.loop_indices:
            vertex = mesh.loops[loop_index].vertex_index
            if vertex not in source[1]:
                raise ValueError(f'Native skin corner mismatch at loop {loop_index}')
            result[loop_index] = source[1][vertex]
    if not len(mesh.polygons) or not np.isfinite(result).all():
        raise ValueError('Native skin could not map every visible polygon corner')
    return result


def attach_body_skin(body, data):
    """Return the attached material; repeated calls reuse its nodes and UVs.

    `data` is the canonical loaded reference-base mapping. Source topology is
    checked before material mutation; filtered body loops must not receive a
    flat copy of loop_uv. Existing head shading remains exact above z=1.560 m.
    """
    import bpy

    if body.type != 'MESH' or not body.data.materials or body.data.materials[0] is None:
        raise ValueError('Native skin requires a mesh with its reference skin assigned')
    mesh = body.data
    corner_uv = _source_uv_for_mesh(mesh, data)
    if not TEXTURE_PATH.is_file():
        raise FileNotFoundError(f'Durable CC0 skin texture missing: {TEXTURE_PATH}')
    if hashlib.sha256(TEXTURE_PATH.read_bytes()).hexdigest() != TEXTURE_SHA256:
        raise ValueError(f'Durable CC0 skin texture hash mismatch: {TEXTURE_PATH}')
    uv = mesh.uv_layers.get(UV_NAME)
    if uv is None and len(mesh.uv_layers) >= 8:
        raise ValueError('Native skin needs a free UV layer; all eight are occupied')
    head_attribute = mesh.attributes.get(HEAD_ATTRIBUTE)
    if head_attribute is not None and (head_attribute.domain != 'POINT' or
                                       head_attribute.data_type != 'FLOAT'):
        raise ValueError(f'Existing {HEAD_ATTRIBUTE!r} must be a POINT/FLOAT attribute')
    current = mesh.materials[0]
    if not current.use_nodes:
        raise ValueError('Native skin requires the existing reference node material')
    shader = current.node_tree.nodes.get('Principled BSDF')
    channels = ('Base Color', 'Roughness', 'Normal')
    if shader is None or any(not shader.inputs[name].is_linked for name in channels):
        raise ValueError('Call attach_body_skin after assigning reference_study.skin_material')
    installed = current.get(_MARKER)
    if installed is not None and installed != _VERSION:
        raise ValueError(f'Unsupported existing native skin version: {installed}')
    if installed == _VERSION:
        expected = {'Base Color': 'Colour blend', 'Roughness': 'Roughness blend',
                    'Normal': 'Normal blend'}
        for channel, name in expected.items():
            if shader.inputs[channel].links[0].from_node.name != _PREFIX+name:
                raise ValueError(f'Existing native skin {channel} connection was changed')
        texture = current.node_tree.nodes.get(_PREFIX+'CC0 diffuse')
        if texture is None or texture.image is None:
            raise ValueError('Existing native skin is missing its diffuse image')

    if uv is None:
        uv = mesh.uv_layers.new(name=UV_NAME)
    uv.data.foreach_set('uv', corner_uv.ravel())
    if head_attribute is None:
        head_attribute = mesh.attributes.new(HEAD_ATTRIBUTE, 'FLOAT', 'POINT')
    # Read basis coordinates when shape keys exist, so calling again at a
    # developed level cannot move the stored transition into the head.
    basis = mesh.shape_keys.key_blocks[0].data if mesh.shape_keys else mesh.vertices
    coords = np.empty(len(mesh.vertices)*3, dtype=np.float32)
    basis.foreach_get('co', coords)
    t = np.clip((coords.reshape(-1, 3)[:, 2]-1.450)/.110, 0., 1.)
    head_attribute.data.foreach_set('value', t*t*(3.-2.*t))
    if installed == _VERSION:
        if not texture.image.packed_file:
            texture.image.pack()
        apply_upper_body_tone(body, current)
        return current

    # Preserve the source material and its face graph for other users.
    mat = current.copy()
    mat.name = 'Skin | CC0 native UV body + retained reference head'
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    shader = nodes.get('Principled BSDF')
    original = {name: shader.inputs[name].links[0].from_socket for name in channels}

    def node(kind, name):
        item = nodes.new(kind)
        item.name = _PREFIX+name
        item.label = name
        return item

    coordinates = node('ShaderNodeUVMap', 'Source UV')
    coordinates.uv_map = UV_NAME
    texture = node('ShaderNodeTexImage', 'CC0 diffuse')
    texture.image = bpy.data.images.load(str(TEXTURE_PATH), check_existing=True)
    texture.image.colorspace_settings.name = 'sRGB'
    if not texture.image.packed_file:
        texture.image.pack()
    links.new(coordinates.outputs['UV'], texture.inputs['Vector'])
    tone = node('ShaderNodeHueSaturation', 'Warm skin tone')
    tone.inputs['Saturation'].default_value = .87
    tone.inputs['Value'].default_value = .92
    links.new(texture.outputs['Color'], tone.inputs['Color'])
    head = node('ShaderNodeAttribute', 'Preserve reference head')
    head.attribute_name = HEAD_ATTRIBUTE

    def blend(name, body_value, channel):
        item = node('ShaderNodeMixRGB', name)
        links.new(head.outputs['Fac'], item.inputs[0])
        links.new(body_value, item.inputs[1])
        links.new(original[channel], item.inputs[2])
        links.new(item.outputs[0], shader.inputs[channel])

    blend('Colour blend', tone.outputs['Color'], 'Base Color')
    surface = node('ShaderNodeTexCoord', 'Surface coordinates')
    grain = node('ShaderNodeTexNoise', 'Roughness noise')
    grain.inputs['Scale'].default_value = 900
    grain.inputs['Detail'].default_value = 2
    grain.inputs['Roughness'].default_value = .65
    links.new(surface.outputs['Object'], grain.inputs['Vector'])
    roughness = node('ShaderNodeMath', 'Body roughness .565 to .605')
    roughness.operation = 'MULTIPLY_ADD'
    roughness.inputs[1].default_value = .040
    roughness.inputs[2].default_value = .565
    links.new(grain.outputs['Fac'], roughness.inputs[0])
    blend('Roughness blend', roughness.outputs[0], 'Roughness')
    pores = node('ShaderNodeTexVoronoi', 'Dermal pores')
    pores.inputs['Scale'].default_value = 1650
    links.new(surface.outputs['Object'], pores.inputs['Vector'])
    bump = node('ShaderNodeBump', 'Pores 0.09 mm')
    bump.inputs['Strength'].default_value = .12
    bump.inputs['Distance'].default_value = .00009
    bump.invert = True
    links.new(pores.outputs['Distance'], bump.inputs['Height'])
    blend('Normal blend', bump.outputs['Normal'], 'Normal')
    mat[_MARKER] = _VERSION
    mat['body_texture_path'] = str(TEXTURE_PATH)
    mat['body_texture_sha256'] = TEXTURE_SHA256
    mat['body_texture_license'] = 'CC0; September 2020 release in adjacent .mhmat and receipt.json'
    mat['qualification'] = ('Native-UV CC0 body diffuse; residual creases/hair remain. '
                            'Head retains reference lighting; not production albedo.')
    mesh.materials[0] = mat
    apply_upper_body_tone(body, mat)
    return mat
