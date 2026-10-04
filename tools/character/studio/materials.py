"""Blender look-development materials shared by dimensional and pixel renders."""
import bpy


def linear(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055)**2.4


def material(name, rgb, roughness=.6, metallic=0, detail=None):
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = (*[linear(v) for v in rgb], 1)
    mat.use_nodes = True
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    shader = nodes.get('Principled BSDF')
    shader.inputs['Base Color'].default_value = mat.diffuse_color
    shader.inputs['Roughness'].default_value = roughness
    shader.inputs['Metallic'].default_value = metallic
    if detail:
        scale, strength, distance = detail
        tex = nodes.new('ShaderNodeTexNoise')
        tex.inputs['Scale'].default_value = scale
        tex.inputs['Detail'].default_value = 2.0
        bump = nodes.new('ShaderNodeBump')
        bump.inputs['Strength'].default_value = strength
        bump.inputs['Distance'].default_value = distance
        links.new(tex.outputs['Fac'], bump.inputs['Height'])
        links.new(bump.outputs['Normal'], shader.inputs['Normal'])
    return mat


def create_materials():
    m = {
        'skin': material('Skin | warm ochre, restrained pores', (.65,.405,.27), .53, detail=(240,.12,.00028)),
        'lips': material('Lips | muted warm skin', (.48,.26,.20), .59),
        'beard': material('Beard | short dark umber', (.16,.105,.075), .88, detail=(160,.7,.0011)),
        'brow': material('Brows | dark umber', (.105,.071,.049), .92),
        'sclera': material('Eyes | warm ivory', (.67,.62,.51), .32),
        'iris': material('Eyes | brown iris', (.16,.095,.049), .34),
        'pupil': material('Eyes | pupil', (.016,.010,.007), .19),
        'cloth': material('Linen | undyed warm flax', (.69,.62,.48), .9, detail=(190,.35,.00065)),
        'cloth_edge': material('Linen | rolled hem and seam', (.50,.435,.33), .94, detail=(145,.30,.0005)),
        'iron': material('Iron | forged dark plates', (.22,.235,.25), .43, .78, (85,.20,.00025)),
        'steel': material('Steel | blued shaft', (.22,.34,.42), .30, .82),
        'leather': material('Leather | worn chestnut', (.32,.16,.075), .68, detail=(95,.25,.0005)),
        'leather_dark': material('Leather | wrapped edges', (.16,.075,.032), .74),
    }
    s = m['skin'].node_tree.nodes.get('Principled BSDF')
    s.inputs['Subsurface Weight'].default_value = .065
    s.inputs['Subsurface Radius'].default_value = (.9,.4,.22)
    s.inputs['Subsurface Scale'].default_value = .045
    return m
