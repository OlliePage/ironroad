"""Check rendered crease geometry, including preservation during muscle growth."""
import json
from pathlib import Path
import sys
import bpy
import numpy as np

HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE))
from reference_surface import displacement
from reference_controls import set_levels
from reference_growth import ReferenceTraveller


def evaluated(obj):
    deps=bpy.context.evaluated_depsgraph_get();deps.update()
    ev=obj.evaluated_get(deps);mesh=ev.to_mesh()
    points=np.empty((len(mesh.vertices),3));normals=np.empty_like(points)
    mesh.vertices.foreach_get('co',points.ravel());mesh.vertices.foreach_get('normal',normals.ravel())
    support=np.empty(len(mesh.vertices));mesh.attributes['Facial crease support'].data.foreach_get('value',support)
    ev.to_mesh_clear()
    return points,normals,support


out=Path(sys.argv[sys.argv.index('--')+1])
body=bpy.data.objects['Traveller | level 1 reference study']
controller=bpy.data.objects['TRAVELLER | muscle levels']
modifier=body.modifiers['Facial creases | sculpted surface']
subdivision=body.modifiers['Anatomical surface | subdivision']
assert modifier.show_render and subdivision.show_render
assert subdivision.levels==subdivision.render_levels
names=[m.name for m in body.modifiers]
assert names.index('Standing arm clearance')<names.index(subdivision.name)<names.index(modifier.name)
previous=modifier.show_viewport
results={};neutral_head=None
try:
    for name,values in [('level1',{}),('level99',{s:99 for s in ReferenceTraveller.skills})]:
        set_levels(controller,values)
        modifier.show_viewport=False
        before,normals,support=evaluated(body)
        modifier.show_viewport=True
        after,_,_=evaluated(body)
        assert len(before)==len(after)
        expected=displacement(before,body['facial_surface_eye_z'])*support
        error=float(np.max(abs(after-before-normals*expected[:,None])))
        actual=np.linalg.norm(after-before,axis=1)
        assert error<1e-6,(name,error)
        assert .00010<actual.max()<.0008,(name,actual.max())
        assert actual[before[:,2]<1.55].max()<1e-8,'Surface deformation escaped the head'
        assert actual[support==0].max()<1e-8,'Surface deformation escaped fixed support'
        assert np.isfinite(after).all()
        head=after[support>.999]
        if neutral_head is None:neutral_head=head.copy()
        else:assert np.max(abs(head-neutral_head))<2e-6,'Head surface changed with training'
        results[name]={'vertices':len(after),'maximum_deformation_m':float(actual.max()),
                       'maximum_expected_error_m':error,'affected_vertices':int((actual>1e-6).sum())}
finally:
    modifier.show_viewport=previous
    set_levels(controller,{})
(out/'surface-verification.json').write_text(json.dumps({
    'passed':True,'actual_evaluated_geometry':results,
    'head_surface_invariant_during_balanced_growth':True,
    'not_a_production_displacement_bake':True},indent=2)+'\n')
print('FACIAL SURFACE VERIFIED',results,flush=True)
