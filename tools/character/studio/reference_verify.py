"""Reopen the saved study in a fresh Blender process and inspect actual data."""
import json
import hashlib
from pathlib import Path
import sys
import bpy
import numpy as np
sys.path.insert(0, str(Path(__file__).resolve().parent))
from reference_body_skin import (UV_NAME, HEAD_ATTRIBUTE, UPPER_ATTRIBUTE,
                                 TEXTURE_SHA256, _source_uv_for_mesh, upper_body_tone_weights)

out = Path(sys.argv[sys.argv.index('--') + 1])
body = bpy.data.objects['Traveller | level 1 reference study']
base_path=Path(__file__).resolve().parents[3]/'design/authoring/2026-10-04-traveller-reference-study/reference-base.npz'
with np.load(base_path) as base:
    ears=base['group:ears']
    source_data=dict(base)
foundation=np.empty(len(body.data.vertices));body.data.attributes['Beard foundation'].data.foreach_get('value',foundation)
assert np.count_nonzero(ears)>0 and np.max(abs(foundation[ears]))==0
assert bpy.data.objects['Beard | 28000 curved fibres']['strand_count']==28000
assert all(bpy.data.objects['Cornea | '+side].type=='MESH' for side in ('l','r'))
ids = np.unique([v for p in body.data.polygons for v in p.vertices])
points = np.array([v.co[:] for v in body.data.vertices])[ids]
assert np.isfinite(points).all()
assert abs(np.ptp(points[:, 2]) - 1.8) < .003
assert {uv.name for uv in body.data.uv_layers} == {
    'Reference front','Reference rear','Reference side','Face front','Face profile','Rear scalp patch',UV_NAME}
expected_uv = _source_uv_for_mesh(body.data, source_data)
actual_uv = np.empty(expected_uv.size, dtype=np.float32)
body.data.uv_layers[UV_NAME].data.foreach_get('uv', actual_uv)
np.testing.assert_array_equal(actual_uv.reshape(-1, 2), expected_uv)
native_skin = [im for im in bpy.data.images if im.source == 'FILE' and im.packed_file
               and hashlib.sha256(im.packed_file.data).hexdigest() == TEXTURE_SHA256]
assert len(native_skin) == 1
material = body.data.materials[0]
nodes = material.node_tree.nodes
shader = nodes['Principled BSDF']
texture = nodes['Native body | CC0 diffuse']
assert texture.image == native_skin[0]
uv_node = nodes['Native body | Source UV']
assert uv_node.uv_map == UV_NAME
assert texture.inputs['Vector'].links[0].from_node == uv_node
tone = nodes['Native body | Warm skin tone']
assert tone.inputs['Color'].links[0].from_node == texture
head_node = nodes['Native body | Preserve reference head']
assert head_node.attribute_name == HEAD_ATTRIBUTE
for channel, name in (('Base Color', 'Colour blend'), ('Roughness', 'Roughness blend'), ('Normal', 'Normal blend')):
    blend = nodes['Native body | '+name]
    assert shader.inputs[channel].links[0].from_node == blend
    assert blend.inputs[0].links[0].from_node == head_node
    assert blend.inputs[2].is_linked, 'Retained head shading is disconnected'
assert nodes['Native body | Colour blend'].inputs[1].links[0].from_node == tone
assert nodes['Native body | Roughness blend'].inputs[1].links[0].from_node == nodes['Native body | Body roughness .565 to .605']
assert nodes['Native body | Normal blend'].inputs[1].links[0].from_node == nodes['Native body | Pores 0.09 mm']
output = next(n for n in nodes if n.type == 'OUTPUT_MATERIAL' and n.is_active_output)
assert output.inputs['Surface'].links[0].from_node == shader
head_blend = np.empty(len(body.data.vertices))
body.data.attributes[HEAD_ATTRIBUTE].data.foreach_get('value', head_blend)
all_points = np.array([v.co[:] for v in body.data.vertices])
upper_tone = np.empty(len(body.data.vertices), dtype=np.float32)
body.data.attributes[UPPER_ATTRIBUTE].data.foreach_get('value', upper_tone)
np.testing.assert_allclose(upper_tone, upper_body_tone_weights(all_points), atol=1e-6)
tone_region = nodes['Native body | Upper body tone region']
assert tone_region.attribute_name == UPPER_ATTRIBUTE
for channel, multiplier, offset in (('Hue', -.018, .5), ('Saturation', .21, .87)):
    value = nodes['Native body | Regional '+channel]
    assert value.operation == 'MULTIPLY_ADD'
    assert abs(value.inputs[1].default_value-multiplier) < 1e-6
    assert abs(value.inputs[2].default_value-offset) < 1e-6
    assert value.inputs[0].links[0].from_node == tone_region
    assert tone.inputs[channel].links[0].from_node == value
assert np.all(upper_tone[all_points[:, 2] < .72] == 0)
assert np.all(head_blend[all_points[:, 2] >= 1.560] == 1)
assert np.all(head_blend[all_points[:, 2] <= 1.450] == 0)
assert len([o for o in bpy.data.objects if o.type == 'CAMERA']) == 7
assert len([o for o in bpy.data.objects if o.name.startswith('Linen |')]) == 6
assert all(im.packed_file for im in bpy.data.images if im.source == 'FILE')
assert len([im for im in bpy.data.images if im.source == 'FILE']) == 5
counts = {}
for obj in bpy.data.objects:
    if obj.type != 'MESH':
        continue
    co = np.array([v.co[:] for v in obj.data.vertices])
    assert np.isfinite(co).all(), obj.name
    assert not obj.data.validate(verbose=False), obj.name
    counts[obj.name] = {'vertices': len(obj.data.vertices), 'polygons': len(obj.data.polygons)}
scene = bpy.context.scene
scene.render.resolution_x = 240; scene.render.resolution_y = 360
scene.cycles.samples = 8
scene.render.filepath = str(out / 'reopened-source.png')
bpy.ops.render.render(write_still=True)
(out / 'source-verification.json').write_text(json.dumps({
    'passed': True, 'blend': bpy.data.filepath, 'used_body_vertices': len(ids),
    'stature_m': float(np.ptp(points[:, 2])), 'packed_references': 4,
    'packed_native_skin':1, 'native_skin_uv_polygons_verified':len(body.data.polygons),
    'native_skin_sha256':TEXTURE_SHA256, 'head_shading_blend_preserved':True,
    'native_skin_active_material_links_verified':True,
    'regional_body_tone_mask_and_links_verified':True,
    'cameras': 7, 'meshes': counts, 'fresh_process_render': 'reopened-source.png',
    'beard_foundation_excludes_ears':True,'curved_beard_strands':28000,'corneal_interfaces':2,
    'standing_arm_clearance_rig': True, 'full_animation_rig': False, 'production_ready': False,
}, indent=2) + '\n')
print('REFERENCE SOURCE VERIFICATION PASSED')
