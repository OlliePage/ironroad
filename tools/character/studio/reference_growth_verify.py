"""Verify actual saved Blender drivers across every skill stage and mixed builds."""
import argparse
import json
from pathlib import Path
import sys
import bpy
import numpy as np
from mathutils.bvhtree import BVHTree
from mathutils import Vector

HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE))
from reference_growth import ReferenceTraveller
from reference_controls import set_levels
from reference_pose import expected_pose


def evaluated(obj):
    deps=bpy.context.evaluated_depsgraph_get();deps.update()
    ev=obj.evaluated_get(deps);mesh=ev.to_mesh()
    p=np.empty((len(mesh.vertices),3));mesh.vertices.foreach_get('co',p.ravel())
    faces=[list(f.vertices) for f in mesh.polygons]
    ev.to_mesh_clear()
    return p,faces


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--base',type=Path,required=True)
    parser.add_argument('--out',type=Path,required=True)
    args=parser.parse_args(sys.argv[sys.argv.index('--')+1:])
    model=ReferenceTraveller(args.base)
    body=bpy.data.objects['Traveller | level 1 reference study']
    controller=bpy.data.objects['TRAVELLER | muscle levels']
    assert len(body.data.shape_keys.key_blocks)==191
    assert len(body.data.shape_keys.animation_data.drivers)==190
    cloth=[o for o in bpy.data.objects if o.name.startswith('Linen |')]
    assert len(cloth)==6
    assert all(len(o.data.shape_keys.key_blocks)==191 and len(o.data.shape_keys.animation_data.drivers)==190 for o in cloth)
    for garment in cloth:
        basis=np.array([v.co[:] for v in garment.data.shape_keys.key_blocks[0].data])
        for key in garment.data.shape_keys.key_blocks[1:]:
            z=np.array([v.co.z for v in key.data])
            assert np.max(abs(z-basis[:,2]))<2e-7,('Garment hem moved vertically',garment.name,key.name)
    modifier=body.modifiers['Anatomical surface | subdivision']
    arm_modifier=body.modifiers['Standing arm clearance']
    surface_modifier=body.modifiers.get('Facial creases | sculpted surface')
    previous_surface=surface_modifier.show_viewport if surface_modifier else None
    if surface_modifier:surface_modifier.show_viewport=False
    previous_arm=arm_modifier.show_viewport;arm_modifier.show_viewport=False
    previous=modifier.show_viewport;modifier.show_viewport=False
    cases=[(f'{s}-{n:02}',{s:n}) for s in model.skills for n in model.stage_levels]
    cases += [('balanced99',{s:99 for s in model.skills}),('mixed',{'chest':50,'biceps':80,'quads':35,'calves':65})]
    maximum=0;maximum_pose=0;results={}
    thigh=model.visible & (model.base[:,2]>.59) & (model.base[:,2]<.95) & (abs(model.base[:,0])>.005)
    minimum_thigh_half_gap=float('inf')
    try:
        for name,values in cases:
            set_levels(controller,values)
            active=sum(k.value>.5 for k in body.data.shape_keys.key_blocks[1:])
            expected_active=sum(model.stage_levels[1]<=v for v in values.values())
            assert active==expected_active,(name,'active stage keys',active,expected_active)
            active_names={k.name for k in body.data.shape_keys.key_blocks[1:] if k.value>.5}
            for garment in cloth:
                garment_active={k.name for k in garment.data.shape_keys.key_blocks[1:] if k.value>.5}
                assert garment_active==active_names,(name,garment.name,garment_active,active_names)
            observed,_=evaluated(body)
            expected=model.coordinates(values)
            assert np.isfinite(observed).all(),name
            error=float(np.max(abs(observed-expected)));maximum=max(maximum,error)
            assert error<2e-6,(name,error)
            assert np.max(abs(observed[model.identity]-model.base[model.identity]))<2e-6,name
            assert abs(np.ptp(observed[model.visible,2])-1.8)<.003,name
            half_gap=float(np.min(observed[thigh,0]*np.sign(model.base[thigh,0])))
            assert half_gap>0,(name,'Thigh crosses the body midline',half_gap)
            minimum_thigh_half_gap=min(minimum_thigh_half_gap,half_gap)
            results[name]=error
            arm_modifier.show_viewport=True
            posed,_=evaluated(body)
            pose_expected=expected_pose(expected,model.data,values)
            pose_error=float(np.max(abs(posed-pose_expected)));maximum_pose=max(maximum_pose,pose_error)
            assert pose_error<3e-6,(name,'standing arm pose',pose_error)
            assert np.max(abs(posed[model.raw[:,2]>1.515]-observed[model.raw[:,2]>1.515]))<2e-6,name
            for side in (-1,1):
                hand=model.identity & (model.raw[:,2]<1.20) & (model.raw[:,2]>.60) & (side*model.raw[:,0]>.16)
                if hand.any():
                    before=observed[hand]-observed[hand].mean(0)
                    after=posed[hand]-posed[hand].mean(0)
                    assert np.max(abs(np.linalg.norm(before,axis=1)-np.linalg.norm(after,axis=1)))<3e-6,(name,'hand shape')
            arm_modifier.show_viewport=False
        # Driver accuracy is measured on the cage. Garment clearance must use
        # the actual subdivided surface rendered by Blender.
        modifier.show_viewport=True
        arm_modifier.show_viewport=True
        if surface_modifier:surface_modifier.show_viewport=True
        set_levels(controller,{})
        cloth_baseline={o.name:evaluated(o)[0] for o in cloth}
        cloth_results={}
        clearance_cases=[('level1',{}),('balanced99',{s:99 for s in model.skills}),('mixed',{'glutes':99,'quads':50,'hamstrings':80})]
        clearance_cases += [(s+'99',{s:99}) for s in ('quads','hamstrings','glutes')]
        for name,values in clearance_cases:
            set_levels(controller,values)
            p,faces=evaluated(body)
            tree=BVHTree.FromPolygons([Vector(v) for v in p],faces)
            items={}
            for garment in cloth:
                q,_=evaluated(garment)
                assert np.isfinite(q).all(),(name,garment.name)
                moved=float(np.linalg.norm(q-cloth_baseline[garment.name],axis=1).max())
                if name=='balanced99':
                    assert moved>.0001,('Garment did not follow growth',garment.name,moved)
                # Nearest-face sign is a diagnostic, not a complete collision proof.
                inside=0;worst=0.
                for v in q[::8]:
                    hit=tree.find_nearest(Vector(v))
                    if hit[0] is None:continue
                    signed=(Vector(v)-hit[0]).dot(hit[1])
                    if signed<-.001 and hit[3]<.03:
                        inside+=1;worst=min(worst,signed)
                items[garment.name]={'sampled_vertices':len(q[::8]),'near_surface_inside_samples':inside,'worst_signed_metres':worst,
                                    'maximum_motion_m':moved}
                assert inside==0,('Sampled cloth penetrates body',name,garment.name,inside,worst)
            cloth_results[name]=items
    finally:
        set_levels(controller,{})
        modifier.show_viewport=previous
        arm_modifier.show_viewport=previous_arm
        if surface_modifier:surface_modifier.show_viewport=previous_surface
    result={'growth_controls_passed':True,'evaluated_states':len(cases),'worst_coordinate_error_m':maximum,
            'shape_keys':191,'drivers':190,'identity_and_stature_preserved':True,
            'standing_pose_states_verified':len(cases),'worst_pose_coordinate_error_m':maximum_pose,
            'rigid_hand_shape_preserved_during_clearance':True,
            'thigh_midline_crossings':0,'minimum_sampled_thigh_half_gap_m':minimum_thigh_half_gap,
            'linen_driven_meshes':6,'linen_skill_driver_states_verified':len(cases),
            'authored_garment_hem_height_preserved':True,'linen_clearance_diagnostic':cloth_results,
            'state_errors_m':results,'production_ready':False,'visual_proximity_requires_review':True}
    args.out.mkdir(parents=True,exist_ok=True)
    (args.out/'growth-verification.json').write_text(json.dumps(result,indent=2)+'\n')
    print('SAVED GROWTH VERIFIED',len(cases),'states; max error',maximum,flush=True)


if __name__=='__main__':main()
