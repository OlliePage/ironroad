"""Reopen the saved study in a fresh Blender process and inspect actual data."""
import json
from pathlib import Path
import sys
import bpy
import numpy as np

out = Path(sys.argv[sys.argv.index('--') + 1])
body = bpy.data.objects['Traveller | level 1 reference study']
ids = np.unique([v for p in body.data.polygons for v in p.vertices])
points = np.array([v.co[:] for v in body.data.vertices])[ids]
assert np.isfinite(points).all()
assert abs(np.ptp(points[:, 2]) - 1.8) < .003
assert len(body.data.uv_layers) == 5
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
    'standing_arm_clearance_rig': True, 'full_animation_rig': False, 'production_ready': False,
}, indent=2) + '\n')
print('REFERENCE SOURCE VERIFICATION PASSED')
