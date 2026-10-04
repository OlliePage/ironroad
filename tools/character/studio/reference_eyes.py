"""Deterministic mesh eyes for the reference traveller's metre-scale head.

The helper eye groups own placement. Iris and pupil dimensions match the
original study; a separate curved corneal interface supplies live reflections.
No reference photograph, camera state or muscle value drives these materials.
"""

import math

import bpy

from materials import linear, material


_EYE_RADIUS = 0.0125
_IRIS_RADIUS = 0.0055
_IRIS_DEPTH = 0.0017
_PUPIL_RADIUS = 0.0023
_PUPIL_DEPTH = 0.0007


def _sphere(name, centre, scale, surface):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=48, ring_count=24, location=centre)
    obj = bpy.context.object
    obj.name = name
    obj.scale = scale
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    obj.data.materials.append(surface)
    for polygon in obj.data.polygons:
        polygon.use_smooth = True
    return obj


def _math(nodes, links, operation, *inputs):
    node = nodes.new('ShaderNodeMath')
    node.operation = operation
    for index, value in enumerate(inputs):
        if isinstance(value, (int, float)):
            node.inputs[index].default_value = value
        else:
            links.new(value, node.inputs[index])
    return node.outputs[0]


def _rgba(rgb):
    return (*[linear(value) for value in rgb], 1.0)


def _iris_material(side):
    surface = material('Eye | warm brown radial iris | ' + side, (.27, .15, .06), .44)
    nodes, links = surface.node_tree.nodes, surface.node_tree.links
    shader = nodes.get('Principled BSDF')
    shader.inputs['Specular IOR Level'].default_value = .22

    # Generated coordinates are local to each iris. X/Z form its front disc;
    # using an explicit angle produces fibres instead of isotropic noise spots.
    coordinates = nodes.new('ShaderNodeTexCoord')
    separate = nodes.new('ShaderNodeSeparateXYZ')
    links.new(coordinates.outputs['Generated'], separate.inputs['Vector'])
    x = _math(nodes, links, 'SUBTRACT', separate.outputs['X'], .5)
    z = _math(nodes, links, 'SUBTRACT', separate.outputs['Z'], .5)
    angle = _math(nodes, links, 'ARCTAN2', z, x)
    radius = _math(nodes, links, 'MULTIPLY', 2.0, _math(
        nodes, links, 'SQRT', _math(nodes, links, 'ADD',
                                  _math(nodes, links, 'MULTIPLY', x, x),
                                  _math(nodes, links, 'MULTIPLY', z, z))))
    phase = .3 if side == 'l' else 1.1
    # Integer angular frequencies make the atan2 seam continuous. Slow radial
    # drift breaks up each filament without replacing its spoke direction.
    drift = _math(nodes, links, 'SINE', _math(
        nodes, links, 'ADD', _math(nodes, links, 'MULTIPLY', angle, 17.0),
        _math(nodes, links, 'MULTIPLY_ADD', radius, 9.0, phase)))
    primary = _math(nodes, links, 'SINE', _math(
        nodes, links, 'ADD', _math(nodes, links, 'MULTIPLY', angle, 83.0),
        _math(nodes, links, 'MULTIPLY', drift, 1.2)))
    secondary = _math(nodes, links, 'SINE', _math(
        nodes, links, 'ADD', _math(nodes, links, 'MULTIPLY', angle, 137.0),
        _math(nodes, links, 'MULTIPLY_ADD', radius, 4.0, phase)))
    fibres = _math(nodes, links, 'MULTIPLY_ADD', _math(
        nodes, links, 'ADD', _math(nodes, links, 'MULTIPLY', primary, .65),
        _math(nodes, links, 'MULTIPLY', secondary, .35)), .5, .5)

    colour = nodes.new('ShaderNodeValToRGB')
    colour.label = 'Brown radial iris fibres'
    colour.color_ramp.elements[0].color = _rgba((.16, .09, .04))
    colour.color_ramp.elements[1].color = _rgba((.46, .28, .12))
    links.new(fibres, colour.inputs['Fac'])
    limbal = nodes.new('ShaderNodeValToRGB')
    limbal.label = 'Dark outer iris ring'
    limbal.color_ramp.interpolation = 'EASE'
    limbal.color_ramp.elements[0].position = .84
    limbal.color_ramp.elements[0].color = (0, 0, 0, 1)
    limbal.color_ramp.elements[1].position = .99
    limbal.color_ramp.elements[1].color = (1, 1, 1, 1)
    links.new(radius, limbal.inputs['Fac'])
    blend = nodes.new('ShaderNodeMixRGB')
    links.new(limbal.outputs['Color'], blend.inputs[0])
    links.new(colour.outputs['Color'], blend.inputs[1])
    blend.inputs[2].default_value = _rgba((.065, .039, .020))
    links.new(blend.outputs['Color'], shader.inputs['Base Color'])
    relief = nodes.new('ShaderNodeBump')
    relief.inputs['Strength'].default_value = .12
    relief.inputs['Distance'].default_value = .000035
    links.new(fibres, relief.inputs['Height'])
    links.new(relief.outputs['Normal'], shader.inputs['Normal'])
    surface['construction'] = 'Local angular fibres with a radial limbal ring; no image texture'
    return surface


def _cap_geometry(centre, radius):
    """A forward-facing spherical cap meeting the sclera at its outer rim.

    Its open rim is intentional: this is the air-to-cornea interface, with
    opaque iris/sclera behind it, not a glass bead with a second rear surface.
    """
    segments, rings = 64, 24
    rim = radius * .515
    apex = radius * 1.215
    rim_depth = math.sqrt(radius * radius - rim * rim)
    height = apex - rim_depth
    curvature = (rim * rim + height * height) / (2 * height)
    sphere_centre = apex - curvature
    cx, cy, cz = centre
    points = [(cx, cy - apex, cz)]
    for ring in range(1, rings + 1):
        radial = rim * ring / rings
        depth = sphere_centre + math.sqrt(curvature * curvature - radial * radial)
        for segment in range(segments):
            angle = 2 * math.pi * segment / segments
            points.append((cx + radial * math.cos(angle), cy - depth,
                           cz + radial * math.sin(angle)))
    faces = [(0, 1 + segment, 1 + (segment + 1) % segments)
             for segment in range(segments)]
    for ring in range(rings - 1):
        inner, outer = 1 + ring * segments, 1 + (ring + 1) * segments
        for segment in range(segments):
            following = (segment + 1) % segments
            faces.append((inner + segment, outer + segment,
                          outer + following, inner + following))
    return points, faces


def _cornea(name, centre, surface):
    points, faces = _cap_geometry(centre, _EYE_RADIUS)
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(points, [], faces)
    mesh.update()
    mesh.materials.append(surface)
    for polygon in mesh.polygons:
        polygon.use_smooth = True
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    obj['construction'] = 'Convex corneal interface; rim on the existing sclera'
    return obj


def eyes(p, data):
    """Create the original six named eye meshes plus two clear corneal caps."""
    sclera = material('Eye | warm sclera', (.70, .66, .61), .26)
    shader = sclera.node_tree.nodes.get('Principled BSDF')
    shader.inputs['Coat Weight'].default_value = .25
    shader.inputs['Coat Roughness'].default_value = .08
    pupil = material('Eye | pupil', (.008, .006, .005), .18)
    cornea = material('Eye | clear cornea', (1, 1, 1), .035)
    shader = cornea.node_tree.nodes.get('Principled BSDF')
    shader.inputs['Transmission Weight'].default_value = 1.0
    shader.inputs['IOR'].default_value = 1.376
    objects = []
    for side in ('l', 'r'):
        helpers = p[data[f'group:helper-{side}-eye']]
        if not len(helpers):
            raise ValueError('Missing helper vertices for eye ' + side)
        centre = tuple(float(value) for value in helpers.mean(axis=0))
        if not all(math.isfinite(value) for value in centre):
            raise ValueError('Non-finite centre for eye ' + side)
        cx, cy, cz = centre
        objects.append(_sphere('Eyeball | ' + side, centre,
                               (_EYE_RADIUS,) * 3, sclera))
        objects.append(_sphere('Iris | ' + side, (cx, cy - _EYE_RADIUS * .95, cz),
                               (_IRIS_RADIUS, _IRIS_DEPTH, _IRIS_RADIUS), _iris_material(side)))
        objects.append(_sphere('Pupil | ' + side, (cx, cy - _EYE_RADIUS * 1.055, cz),
                               (_PUPIL_RADIUS, _PUPIL_DEPTH, _PUPIL_RADIUS), pupil))
        objects.append(_cornea('Cornea | ' + side, centre, cornea))
    return objects
