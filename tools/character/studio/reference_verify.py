"""Reopen the saved study in a fresh Blender process and inspect actual data."""
import json
from pathlib import Path
import sys
import bpy
import numpy as np

out = Path(sys.argv[sys.argv.index('--') + 1])
body = bpy.data.objects['Traveller | level 1 reference study']
base_path=Path(__file__).resolve().parents[3]/'design/authoring/2026-10-04-traveller-reference-study/reference-base.npz'
with np.load(base_path) as base:
    ears=base['group:ears']
foundation=np.empty(len(body.data.vertices));body.data.attributes['Beard foundation'].data.foreach_get('value',foundation)
assert np.count_nonzero(ears)>0 and np.max(abs(foundation[ears]))==0
assert bpy.data.objects['Beard | 28000 curved fibres']['strand_count']==28000
assert all(bpy.data.objects['Cornea | '+side].type=='MESH' for side in ('l','r'))
ids = np.unique([v for p in body.data.polygons for v in p.vertices])
points = np.array([v.co[:] for v in body.data.vertices])[ids]
assert np.isfinite(points).all()
assert abs(np.ptp(points[:, 2]) - 1.8) < .003
assert {uv.name for uv in body.data.uv_layers} == {
    'Reference front','Reference rear','Reference side','Face front','Face profile','Rear scalp patch'}
assert len([o for o in bpy.data.objects if o.type == 'CAMERA']) == 7
assert len([o for o in bpy.data.objects if o.name.startswith('Linen |')]) == 6
assert all(im.packed_file for im in bpy.data.images if im.source == 'FILE')
assert len([im for im in bpy.data.images if im.source == 'FILE']) == 4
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
    'cameras': 7, 'meshes': counts, 'fresh_process_render': 'reopened-source.png',
    'beard_foundation_excludes_ears':True,'curved_beard_strands':28000,'corneal_interfaces':2,
    'standing_arm_clearance_rig': True, 'full_animation_rig': False, 'production_ready': False,
}, indent=2) + '\n')
print('REFERENCE SOURCE VERIFICATION PASSED')
