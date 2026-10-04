"""Build the editable traveller studio and render paired 3D/pixel source images.

Run inside Blender with the isolated external profile. See run.py for safe paths.
The 163-joint authoring rig is deliberately not claimed as the 26-joint game rig.
"""
import argparse
import json
import math
from pathlib import Path
import sys
import time

import bpy
import numpy as np
from mathutils import Matrix, Vector

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from geometry import Traveller, mb, levels
from materials import create_materials, material

CASES = {
    'level-01': {},
    'account-study': dict(zip(mb.SKILLS, [25,30,25,40,25,25,20,20,20,20])),
    'level-50': {s:50 for s in mb.SKILLS},
    'level-99': {s:99 for s in mb.SKILLS},
    'upper-body': dict(zip(mb.SKILLS, [70,70,70,70,70,70,15,15,15,15])),
    'runner': dict(zip(mb.SKILLS, [10,10,10,10,10,10,60,60,60,60])),
    'bench': dict(zip(mb.SKILLS, [80,30,80,30,80,30,20,20,20,20])),
}


def mesh_object(name, coords, faces, mat):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(np.asarray(coords).tolist(), [], [list(f) for f in faces])
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    if mat:
        mesh.materials.append(mat)
    for p in mesh.polygons:
        p.use_smooth = True
    return obj


def subset(name, coords, faces, mat):
    used = np.unique(np.concatenate([np.asarray(f) for f in faces]))
    remap = np.zeros(len(coords), dtype=int)
    remap[used] = np.arange(len(used))
    return mesh_object(name, coords[used], [remap[f] for f in faces], mat), used


def restore_quads(triangles):
    """Undo the source exporter’s fan split before Catmull-Clark subdivision.

    The MakeHuman source emits each quad as (a,b,c),(a,c,d) in order. Keeping
    those diagonals in Catmull-Clark creates pinwheels on the face/scalp.
    """
    out=[]; i=0
    while i<len(triangles):
        a=triangles[i]
        if i+1<len(triangles):
            b=triangles[i+1]
            if a[0]==b[0] and a[2]==b[1] and len(set(a)|set(b))==4:
                out.append(np.array([a[0],a[1],a[2],b[2]])); i+=2; continue
        out.append(a); i+=1
    return out


def armature(model):
    body = model.body
    data = bpy.data.armatures.new('Traveller authoring skeleton')
    rig = bpy.data.objects.new('Traveller | pose rig (authoring)', data)
    bpy.context.collection.objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    rig.select_set(True)
    bpy.ops.object.mode_set(mode='EDIT')
    for i,name in enumerate(body.bones):
        bone = data.edit_bones.new(name)
        bone.head, bone.tail = body.bone_head[i], body.bone_tail[i]
        if (bone.tail - bone.head).length < .0001:
            bone.tail.z += .001
    for i,name in enumerate(body.bones):
        if body.parent[i] >= 0:
            data.edit_bones[name].parent = data.edit_bones[body.bones[body.parent[i]]]
    bpy.ops.object.mode_set(mode='OBJECT')
    rig.select_set(False)
    rig.show_in_front = True
    rig['qualification'] = 'Authoring rig; game-schema conversion and device qualification outstanding.'
    return rig


def bind(obj, rig, weights, names):
    for j,name in enumerate(names):
        vertices = np.where(weights[:,j] > .000001)[0]
        if len(vertices):
            group = obj.vertex_groups.new(name=name)
            for i in vertices:
                group.add([int(i)], float(weights[i,j]), 'REPLACE')
    mod = obj.modifiers.new('Skin | retained MakeHuman weights', 'ARMATURE')
    mod.object = rig
    mod.use_deform_preserve_volume = False


def pose_rig(rig, body, mats):
    # Bone frame roll can differ from MPFB: M_deform * this rig's rest matrix
    # produces the same deformation regardless of that authoring frame.
    for i,name in enumerate(body.bones):
        rig.pose.bones[name].matrix = Matrix(mats[i].tolist()) @ rig.data.bones[name].matrix_local
        bpy.context.view_layer.update()


def face_assets(model, rig, mats):
    body = model.body
    p = model.base
    faces = model.faces
    centres = p[faces].mean(1)
    x,y,z = centres.T
    ax = np.abs(x)
    mouth_z = float(p[body.groups['lips'],2].mean())
    from face import groom
    objects=groom(model,rig,mats,subset,bind,mesh_object)
    # Eyeballs are real meshes behind the eyelids; iris/pupil are curved caps.
    for side in ('l','r'):
        eye=p[body.groups[f'helper-{side}-eye']]
        centre=eye.mean(0)
        centre[1]+=.001
        radius=.0142
        for name,delta,scale,mat in [
            ('Sclera',(0,0,0),(radius,radius,radius),mats['sclera']),
            ('Iris',(0,-radius*.96,0),(.0058,.0015,.0058),mats['iris']),
            ('Pupil',(0,-radius*1.06,0),(.0026,.0008,.0026),mats['pupil']),
        ]:
            bpy.ops.mesh.primitive_uv_sphere_add(segments=32,ring_count=20,location=centre+delta)
            obj=bpy.context.object; obj.name=f'{name} | {side}'
            obj.scale=scale
            bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
            # The body mesh uses rest coordinates in world space; bake translation
            # into these small meshes before attaching the same head transform.
            for v in obj.data.vertices: v.co += obj.location
            obj.location=(0,0,0)
            obj.data.materials.append(mat)
            for f in obj.data.polygons: f.use_smooth=True
            weights=np.zeros((len(obj.data.vertices),len(body.bones)))
            weights[:,body.bones.index('head')]=1
            bind(obj,rig,weights,body.bones)
            objects.append(obj)
    return objects


def camera(name, loc, target, ortho):
    data=bpy.data.cameras.new(name); data.type='ORTHO'; data.ortho_scale=ortho
    obj=bpy.data.objects.new(name,data); bpy.context.collection.objects.link(obj)
    obj.location=loc; obj.rotation_euler=(Vector(target)-obj.location).to_track_quat('-Z','Y').to_euler()
    return obj


def light(name, loc, target, energy, size, colour):
    data=bpy.data.lights.new(name,'AREA'); data.energy=energy; data.shape='DISK'; data.size=size; data.color=colour
    obj=bpy.data.objects.new(name,data); bpy.context.collection.objects.link(obj)
    obj.location=loc; obj.rotation_euler=(Vector(target)-obj.location).to_track_quat('-Z','Y').to_euler()


def studio():
    scene=bpy.context.scene
    scene.render.engine='CYCLES'
    scene.cycles.samples=32
    scene.cycles.use_denoising=True
    scene.cycles.device='CPU'
    scene.render.film_transparent=True
    scene.render.image_settings.file_format='PNG'
    scene.render.image_settings.color_mode='RGBA'
    scene.view_settings.view_transform='AgX'
    scene.render.resolution_percentage=100
    scene.world=bpy.data.worlds.new('Soft studio ambient')
    scene.world.use_nodes=True
    scene.world.node_tree.nodes['Background'].inputs[0].default_value=(.17,.19,.22,1)
    scene.world.node_tree.nodes['Background'].inputs[1].default_value=.35
    light('Key | broad warm daylight',(-3,-4,4),(0,0,.2),480,4,(1,.88,.75))
    light('Fill | cool reflected sky',(3,-2,2),(0,0,.3),180,3,(.72,.84,1))
    light('Rim | soft separation',(1,2,3),(0,0,.2),500,3,(1,.82,.64))
    cams={
        'front':camera('01 | Front',(0,-6,.5),(0,0,.08),2.10),
        'three-quarter':camera('02 | Three quarter',(3,-6,.7),(0,0,.08),2.10),
        'side':camera('03 | Side',(6,0,.5),(0,0,.08),2.10),
        'rear':camera('04 | Rear',(-2,6,.7),(0,0,.08),2.10),
        'portrait':camera('05 | Portrait',(1.3,-6,1.25),(0,-.025,.81),.49),
    }
    return cams


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--out',type=Path,required=True)
    parser.add_argument('--cases',default='account-study')
    parser.add_argument('--views',default='front,three-quarter,portrait')
    parser.add_argument('--save',action='store_true')
    parser.add_argument('--all-keys',action='store_true')
    parser.add_argument('--engine',choices=['EEVEE','CYCLES'],default='EEVEE')
    parser.add_argument('--size',type=int,default=1000)
    parser.add_argument('--pose',default='standing',choices=['standing'])
    args=parser.parse_args(sys.argv[sys.argv.index('--')+1:])
    # A saved authoring file must never display controls that cannot work.
    args.all_keys = args.all_keys or args.save
    if args.save and 'account-study' not in args.cases.split(','):
        parser.error('--save requires account-study in --cases.')
    args.out.mkdir(parents=True,exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.preferences.filepaths.temporary_directory=str(args.out/'tmp')
    bpy.context.preferences.filepaths.save_version=0
    model=Traveller(); body=model.body
    materials=create_materials(); rig=armature(model)
    obj,used=subset('Traveller | anatomical body',model.base,restore_quads(model.faces),materials['skin'])
    obj.data.materials.append(materials['lips'])
    # Anatomical albedo belongs to the mesh and is shared by both finishes.
    # No view-dependent painted highlights or invented muscle lines.
    from materials import linear
    p=model.base[used]; x,y,z=p.T
    srgb=np.tile([.65,.397,.258],(len(p),1))
    ears=body.groups['ears'][used]
    nose=np.exp(-(x/.028)**4-((z-.811)/.043)**4)*mb.smoothstep(-.12,-.17,y)
    srgb+=np.c_[.018*nose,-.012*nose,-.009*nose]
    srgb[ears]+=[.025,-.011,-.005]
    skin_colours=np.array([[linear(float(c)) for c in row]+[1.] for row in srgb])
    colour=obj.data.color_attributes.new(name='Skin albedo',type='FLOAT_COLOR',domain='POINT')
    colour.data.foreach_set('color',skin_colours.ravel())
    nodes=materials['skin'].node_tree.nodes
    colour_node=nodes.new('ShaderNodeVertexColor'); colour_node.layer_name='Skin albedo'
    materials['skin'].node_tree.links.new(colour_node.outputs['Color'],nodes.get('Principled BSDF').inputs['Base Color'])
    for face in obj.data.polygons:
        if body.groups['lips'][used[list(face.vertices)]].all(): face.material_index=1
    obj.shape_key_add(name='Basis')
    bind(obj,rig,body.weights[used],body.bones)
    sub=obj.modifiers.new('Surface | character finish','SUBSURF'); sub.levels=1; sub.render_levels=2
    controller=bpy.data.objects.new('TRAVELLER | muscle levels',None)
    bpy.context.collection.objects.link(controller)
    controller['READ ME']='Body controls only. Saved pose and kit stay fixed. Rebuild with run.py to refresh growth-aware pose and fitted kit.'
    rig['pose_limit']='Saved account-study pose. Level controls deform the body only; rebuild for each full posed build.'
    notes=bpy.data.texts.new('START HERE | Traveller study')
    notes.write('TRAVELLER — BLENDER AUTHORING STUDY\n\nTen independent body level controls, twenty stages each.\nSelect TRAVELLER | muscle levels and use the custom properties.\n\nControls change BODY SHAPE only. The saved pose and posed kit stay fixed.\nRun tools/character/studio/run.py for each complete build: it refreshes\nthe growth-aware pose and fitted kit together.\n\nAuthoring skeleton: 163 bones, retained source weights.\nKit is not rig-bound. Materials are procedural, not game texture bakes.\nGame-rig conversion, garment binding, corrective poses, animation\nand device performance must be qualified before runtime integration.\n')
    for skill in model.skills:
        controller[skill]=1
        controller.id_properties_ui(skill).update(min=1,max=99,description='Skill level; snaps to one of 20 stages.')
    if args.all_keys:
        for skill in model.skills:
            previous=np.zeros_like(model.base)
            for stage in range(2,21):
                delta=model.delta(skill,stage)
                key=obj.shape_key_add(name=f'{skill} | {stage:02d}')
                key.data.foreach_set('co',(model.base[used]+delta[used]-previous[used]).ravel())
                driver=key.driver_add('value').driver
                var=driver.variables.new(); var.name='level'; var.targets[0].id=controller
                var.targets[0].data_path=f'["{skill}"]'
                driver.expression=f'1.0 if min(20,max(1,1+floor((level-1)*20/99))) >= {stage} else 0.0'
                previous=delta
            print('Built twenty-stage control:',skill,flush=True)
    else:
        key=obj.shape_key_add(name='Current build | preview')
        key.value=1
    face_assets(model,rig,materials)
    cameras=studio(); scene=bpy.context.scene
    if args.engine=='EEVEE':
        scene.render.engine='CYCLES' if 'BLENDER_EEVEE' not in {e.identifier for e in bpy.types.RenderSettings.bl_rna.properties['engine'].enum_items} else 'BLENDER_EEVEE'
    scene.render.resolution_x=int(args.size*.72)
    scene.render.resolution_y=args.size
    scene.render.dither_intensity=0
    kit=[]; report={}
    from kit import build_kit
    for case in args.cases.split(','):
        values=CASES[case]
        rest=model.coordinates(values); matrices=model.matrices(values,args.pose)
        posed=model.posed(values,args.pose)
        for skill in model.skills: controller[skill]=values.get(skill,1)
        controller.update_tag(refresh={'OBJECT'})
        obj.data.shape_keys.update_tag()
        bpy.context.view_layer.update()
        if not args.all_keys:
            obj.data.shape_keys.key_blocks[1].data.foreach_set('co',rest[used].ravel())
        pose_rig(rig,body,matrices)
        sub.show_viewport=False
        bpy.context.view_layer.update()
        evaluated=obj.evaluated_get(bpy.context.evaluated_depsgraph_get())
        mesh=evaluated.to_mesh()
        actual=np.empty(len(mesh.vertices)*3); mesh.vertices.foreach_get('co',actual)
        error=float(np.max(np.abs(actual.reshape(-1,3)-posed[used])))
        evaluated.to_mesh_clear(); sub.show_viewport=True
        if error>0.00002:
            raise ValueError(f'Blender skin/shape-key evaluation differs from authoring coordinates: {error} m')
        for old in kit: bpy.data.objects.remove(old,do_unlink=True)
        kit=build_kit(body,rest,posed,matrices,args.pose,materials)
        for part in kit:
            part['qualification']='Posed look-development kit; requires rig binding and motion collision checks before runtime use.'
        bpy.context.view_layer.update()
        report[case]={'levels':{s:values.get(s,1) for s in model.skills},'pose':args.pose,'body_vertices':len(used),'body_triangles':len(model.faces),'kit_objects':len(kit),'blender_skin_max_error_m':error}
        for view in args.views.split(','):
            scene.camera=cameras[view]
            scene.render.filepath=str(args.out/f'{case}-{args.pose}-{view}.png')
            print('RENDER',scene.render.filepath,flush=True)
            bpy.ops.render.render(write_still=True)
            if view=='front':
                from material_ids import render as render_ids
                render_ids(args.out/f'{case}-{args.pose}-front-material.png')
        if args.save and case=='account-study':
            scene.camera=cameras['three-quarter']
            bpy.context.view_layer.objects.active=obj
            bpy.ops.object.select_all(action='DESELECT'); obj.select_set(True)
            for area in bpy.context.screen.areas:
                if area.type=='VIEW_3D':
                    space=area.spaces.active
                    space.region_3d.view_perspective='CAMERA'
                    space.overlay.show_overlays=False
                    space.shading.type='MATERIAL'
                    space.shading.use_scene_lights=True
                    space.shading.use_scene_world=True
            bpy.ops.wm.save_as_mainfile(filepath=str(args.out/f'traveller-{case}.blend'),compress=True)
    (args.out/'render-receipt.json').write_text(json.dumps(report,indent=2)+'\n')


if __name__=='__main__': main()
