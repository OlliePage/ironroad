"""Reopen a saved Blender file and exercise all twenty stages of every control."""
import json
from pathlib import Path
import sys

import bpy
import numpy as np

sys.path.insert(0,str(Path(__file__).resolve().parent))
from geometry import Traveller
from build import CASES

out=Path(sys.argv[sys.argv.index('--')+1])
model=Traveller(); body=model.body
obj=bpy.data.objects['Traveller | anatomical body']
rig=bpy.data.objects['Traveller | pose rig (authoring)']
controller=bpy.data.objects['TRAVELLER | muscle levels']
assert len(obj.data.shape_keys.key_blocks)==191
assert len(rig.data.bones)==163
assert all(int(controller[s])==CASES['account-study'][s] for s in model.skills)
assert 'START HERE | Traveller study' in bpy.data.texts
assert all(image.packed_file or image.source in ('GENERATED','VIEWER') for image in bpy.data.images)
sub=obj.modifiers['Surface | character finish']; sub.show_viewport=False
used=np.unique(model.faces)
matrices=model.matrices(CASES['account-study'])
deform=np.einsum('vb,bij->vij',body.weights[used],matrices)
errors=[]


def check(values):
    for skill in model.skills: controller[skill]=values.get(skill,1)
    controller.update_tag(refresh={'OBJECT'})
    obj.data.shape_keys.update_tag()
    bpy.context.view_layer.update()
    evaluated=obj.evaluated_get(bpy.context.evaluated_depsgraph_get())
    mesh=evaluated.to_mesh()
    actual=np.empty(len(mesh.vertices)*3); mesh.vertices.foreach_get('co',actual)
    expected=np.einsum('vij,vj->vi',deform,np.c_[model.coordinates(values)[used],np.ones(len(used))])[:,:3]
    error=float(np.max(np.abs(actual.reshape(-1,3)-expected)))
    evaluated.to_mesh_clear()
    assert error<.00002,(values,error)
    errors.append(error)


check(CASES['account-study'])
for skill in model.skills:
    for level in model.stage_levels: check({skill:level})
check(CASES['account-study'])
sub.show_viewport=True
invalid=[]
for mesh in bpy.data.meshes:
    if mesh.validate(clean_customdata=False): invalid.append(mesh.name)
assert not invalid,invalid
assert all(np.isfinite(np.asarray([v.co[:] for v in mesh.vertices])).all() for mesh in bpy.data.meshes)
report={'saved_file':bpy.data.filepath,'shape_keys_including_basis':191,'bones':163,
        'evaluations':len(errors),'max_body_error_m':max(errors),
        'all_twenty_stages_each_skill':True,'invalid_meshes':invalid,'external_images':0,
        'scope':'Body sliders evaluated with the saved account pose. Kit and growth-aware pose require rebuild.'}
(out/'reopen-verification.json').write_text(json.dumps(report,indent=2)+'\n')
print('SAVED SOURCE VERIFIED:',json.dumps(report),flush=True)
