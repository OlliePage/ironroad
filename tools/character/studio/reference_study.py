"""Reference-led level-one Blender study: real mesh, fitted linen and cameras.

Reference photographs are projected onto mesh UV layers for look development.
They contain lighting and are not represented as production albedo/bakes.
The neutral clay renders make geometry inspectable independently of that colour.
"""
import argparse
import json
import math
from pathlib import Path
import sys

import bpy
import numpy as np
from mathutils import Vector

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from build import mesh_object, camera, light, restore_quads
from materials import linear, material
from raster import vertex_normals

DEFAULT_REFERENCES = Path('/Volumes/2TB_SSD_Storage/MacOffload/Libraries/GeneratedArt/2026-10-04/traveller-reference-pack-01a10792')


def attribute(obj, name, values):
    a = obj.data.attributes.new(name, 'FLOAT', 'POINT')
    a.data.foreach_set('value', np.asarray(values, dtype=float))


def uv_layer(obj, name, values):
    uv = obj.data.uv_layers.new(name=name)
    idx = np.array([loop.vertex_index for loop in obj.data.loops])
    uv.data.foreach_set('uv', values[idx].ravel())


def tex(nodes, links, path, uv_name):
    image = bpy.data.images.load(str(path), check_existing=True)
    image.pack()
    node = nodes.new('ShaderNodeTexImage'); node.image = image
    node.interpolation = 'Linear'; node.extension = 'EXTEND'
    uv = nodes.new('ShaderNodeUVMap'); uv.uv_map = uv_name
    links.new(uv.outputs['UV'], node.inputs['Vector'])
    return node


def mix(nodes, links, a, b, factor):
    node = nodes.new('ShaderNodeMixRGB')
    links.new(a, node.inputs[1]); links.new(b, node.inputs[2])
    if isinstance(factor, (int, float)):
        node.inputs[0].default_value = factor
    else:
        links.new(factor, node.inputs[0])
    return node.outputs[0]


def attr_node(nodes, name):
    a = nodes.new('ShaderNodeAttribute'); a.attribute_name = name
    return a.outputs['Fac']


def keep_projection_on_skin(path, uv, margin=5, columns=None, preserve_dark_hair=False):
    """Fit UV samples within source skin, without altering the supplied image.

    Reference studio backgrounds and wrap fabric cannot become skin pixels.
    Each row's nearby valid run supplies a bounded extension at its silhouette.
    This remains an authoring projection, with baked light, not final albedo.
    """
    im=bpy.data.images.load(str(path),check_existing=True)
    w,h=im.size
    pixels=np.empty(w*h*4,dtype=np.float32);im.pixels.foreach_get(pixels)
    rgb=pixels.reshape(h,w,4)[:,:,:3]
    sat=(rgb.max(2)-rgb.min(2))/np.maximum(rgb.max(2),.001)
    skin=(sat>.17)&(rgb[:,:,0]>.27)
    if preserve_dark_hair:
        skin|=(sat>.07)&(rgb[:,:,0]>.025)&(rgb[:,:,0]>rgb[:,:,2]*1.04)
    if columns:
        skin[:,:columns[0]]=False;skin[:,columns[1]:]=False
    result=uv.copy()
    for i,(u,v) in enumerate(uv):
        row=int(np.clip(round(v*(h-1)),0,h-1))
        m=np.convolve(skin[row],np.ones(11)/11,'same')>.65
        # Keep samples several pixels inside the image silhouette.
        m=np.convolve(m,np.ones(2*margin+1),'same')>=2*margin+1
        ids=np.flatnonzero(m)
        if len(ids):
            col=u*w
            if not m[int(np.clip(col,0,w-1))]:
                closest=ids[np.argmin(abs(ids-col))]
                result[i,0]=(closest+.5)/w
    return result


def skin_material(obj, points, normals, data, refs):
    x,y,z = points.T
    # All projections become stored per-corner UV coordinates on the model.
    # No texture follows the render camera, so profile/turnaround are real views.
    body_v = np.interp(z, [0,.13,.57,1.08,1.36,1.49,1.55,1.8],
                      [1-1426/1536,1-1324/1536,1-1001/1536,1-593/1536,
                       1-390/1536,1-269/1536,1-221/1536,1-25/1536])
    hip=(z>1.015)&(z<1.13)&(abs(x)<.185)
    body_v[hip]=1-np.interp(z[hip],[1.015,1.13],[580,545])/1536
    upper_thigh=(z>.65)&(z<=1.015)&(abs(x)<.22)
    body_v[upper_thigh]=1-np.interp(z[upper_thigh],[.65,1.015],[950,870])/1536
    side_v_body=np.maximum(body_v,1-1408/1536)
    side_v_body[upper_thigh]=1-np.interp(z[upper_thigh],[.65,1.015],[950,860])/1536
    arms=np.clip((abs(x)-.165)/.045,0,1)*np.clip((z-.75)/.09,0,1)*np.clip((1.55-z)/.05,0,1)
    arm_shift=np.interp(z,[.75,.85,.95,1.05,1.15,1.25,1.35,1.43,1.5,1.55],
                        [.060,.065,.070,.065,.055,.04,.03,.025,.012,0])
    texture_x=x-np.sign(x)*arms*arm_shift
    thigh_fit=np.clip((z-.60)/.15,0,1)*np.clip((1.04-z)/.05,0,1)*(abs(x)<.22)
    texture_x-=np.sign(x)*(abs(x)-.115)*.30*thigh_fit
    uv_layer(obj, 'Reference front', keep_projection_on_skin(refs/'R01.png',np.c_[.5+texture_x*.775, body_v]))
    # Keep lateral skull samples inside the rear reference's scalp. Sampling
    # its ear would otherwise paint a second ear behind the actual mesh ear.
    scalp=np.clip((z-1.53)/.10,0,1);scalp[data['group:ears']]=0
    rear_x=texture_x*(1-.65*scalp)
    uv_layer(obj, 'Reference rear', keep_projection_on_skin(refs/'R03.png',np.c_[.5-rear_x*.775, body_v]))
    side_u_body=.54+y*.8
    chest=np.clip((z-1.16)/.10,0,1)*np.clip((1.55-z)/.08,0,1)*np.clip((.25-abs(x))/.04,0,1)
    side_u_body=side_u_body*(1-chest)+(.55+y*.1)*chest
    uv_layer(obj, 'Reference side', keep_projection_on_skin(refs/'R02.png',np.c_[side_u_body, side_v_body]))
    # R04 head landmarks: eye centres, mouth line, scalp. Fit the colour to the
    # actual eyeball and lip geometry rather than resizing the head for a crop.
    eye_z = float(points[data['group:helper-l-eye'],2].mean())
    lip_z = float(points[data['group:lips'],2].mean())
    face_v = 1-np.interp(z, [1.47,1.545,lip_z,eye_z,1.8], [887,607,483,293,42])/887
    eye_x = abs(float(points[data['group:helper-l-eye'],0].mean()))
    face_extent=np.interp(z,[1.49,1.56,1.62,1.70,1.8],[100,135,153,157,120])
    face_u = (293+np.clip(x*(81/max(eye_x,.02)),-face_extent,face_extent))/1774
    side_u = np.interp(y,[-.20,-.175,-.13,-.049,.06],[620,650,738,975,1145])/1774
    uv_layer(obj,'Face front',np.c_[face_u,face_v])
    side_v=1-np.interp(z,[1.47,1.545,lip_z,eye_z,1.8],[887,607,483,315,42])/887
    outside_ear=(~data['group:ears'])&(side_u*1774>905)&(side_u*1774<1040)&((1-side_v)*887>270)&((1-side_v)*887<460)
    side_u[outside_ear]=np.where(y[outside_ear]<-.049,885,1060)/1774
    uv_layer(obj,'Face profile',keep_projection_on_skin(refs/'R04.png',np.c_[side_u,side_v],columns=(605,1175),preserve_dark_hair=True))
    # A clean scalp swatch supplies colour only. Object-space skin variation
    # below avoids stretching a narrow reference strip around the rear skull.
    scalp_u=np.full_like(z,1055/1774)
    scalp_v=np.full_like(z,1-195/887)
    uv_layer(obj,'Rear scalp patch',np.c_[scalp_u,scalp_v])
    face_mask = np.clip((z-1.49)/.09,0,1)
    front = np.clip((-normals[:,1]-.05)/.78,0,1)
    front[data['group:ears']]=0
    back = np.clip((normals[:,1]-.10)/.75,0,1)
    # The reference profile's ear sits at a different depth. The former hard
    # jump to column 1060 stretched a dark neck sample behind the model's ear.
    # Blend this rear temple into the matching back-of-head projection instead.
    temple=np.clip((y+.065)/.032,0,1)*np.clip((z-1.600)/.045,0,1)*np.clip((1.735-z)/.030,0,1)
    temple[data['group:ears']]=0
    back=np.maximum(back,temple)
    attribute(obj,'Head projection',face_mask)
    attribute(obj,'Front projection',front)
    attribute(obj,'Rear projection',back)
    attribute(obj,'Rear scalp repair',np.clip((z-1.60)/.05,0,1))
    wf=np.maximum(-normals[:,1],0)**4
    wb=np.maximum(normals[:,1],0)**4
    ws=abs(normals[:,0])**4
    attribute(obj,'Body back blend',wb/np.maximum(wf+wb,1e-8))
    attribute(obj,'Body side blend',ws/np.maximum(wf+wb+ws,1e-8))
    t_zone=np.exp(-(x/.031)**2-((z-1.69)/.08)**4)*front*face_mask
    forehead=np.exp(-(x/.066)**4-((z-1.748)/.045)**4)*front*face_mask
    attribute(obj,'Skin roughness',.57-.07*t_zone-.035*forehead)
    mat = material('Skin | reference-projected look development',(.67,.48,.37),.58)
    nodes,links = mat.node_tree.nodes,mat.node_tree.links
    f=tex(nodes,links,refs/'R01.png','Reference front')
    r=tex(nodes,links,refs/'R03.png','Reference rear')
    profile=tex(nodes,links,refs/'R02.png','Reference side')
    head=tex(nodes,links,refs/'R04.png','Face front')
    side=tex(nodes,links,refs/'R04.png','Face profile')
    scalp_patch=tex(nodes,links,refs/'R04.png','Rear scalp patch')
    scalp_coords=nodes.new('ShaderNodeTexCoord')
    scalp_noise=nodes.new('ShaderNodeTexNoise');scalp_noise.inputs['Scale'].default_value=180
    links.new(scalp_coords.outputs['Object'],scalp_noise.inputs['Vector'])
    scalp_variation=nodes.new('ShaderNodeMath');scalp_variation.operation='MULTIPLY_ADD'
    links.new(scalp_noise.outputs['Fac'],scalp_variation.inputs[0])
    scalp_variation.inputs[1].default_value=.10;scalp_variation.inputs[2].default_value=.95
    follicles=nodes.new('ShaderNodeTexVoronoi');follicles.inputs['Scale'].default_value=1600
    links.new(scalp_coords.outputs['Object'],follicles.inputs['Vector'])
    follicle_tone=nodes.new('ShaderNodeMapRange')
    links.new(follicles.outputs['Distance'],follicle_tone.inputs['Value'])
    follicle_tone.inputs['From Min'].default_value=.08;follicle_tone.inputs['From Max'].default_value=.20
    follicle_tone.inputs['To Min'].default_value=.72;follicle_tone.inputs['To Max'].default_value=1
    scalp_factor=nodes.new('ShaderNodeMath');scalp_factor.operation='MULTIPLY'
    links.new(scalp_variation.outputs[0],scalp_factor.inputs[0]);links.new(follicle_tone.outputs[0],scalp_factor.inputs[1])
    scalp_colour=nodes.new('ShaderNodeMixRGB');scalp_colour.blend_type='MULTIPLY';scalp_colour.inputs[0].default_value=1
    links.new(scalp_patch.outputs['Color'],scalp_colour.inputs[1]);links.new(scalp_factor.outputs[0],scalp_colour.inputs[2])
    body_colour=mix(nodes,links,f.outputs['Color'],r.outputs['Color'],attr_node(nodes,'Body back blend'))
    body_colour=mix(nodes,links,body_colour,profile.outputs['Color'],attr_node(nodes,'Body side blend'))
    head_colour=mix(nodes,links,side.outputs['Color'],head.outputs['Color'],attr_node(nodes,'Front projection'))
    head_rear=mix(nodes,links,r.outputs['Color'],scalp_colour.outputs[0],attr_node(nodes,'Rear scalp repair'))
    head_colour=mix(nodes,links,head_colour,head_rear,attr_node(nodes,'Rear projection'))
    # UVs already exclude the grey source background; retain continuous detail.
    result=mix(nodes,links,body_colour,head_colour,attr_node(nodes,'Head projection'))
    beard_base=nodes.new('ShaderNodeRGB');beard_base.label='Warm beard foundation under actual fibres'
    beard_base.outputs[0].default_value=(*[linear(v) for v in (.22,.16,.12)],1)
    beard_weight=nodes.new('ShaderNodeMath');beard_weight.operation='MULTIPLY'
    links.new(attr_node(nodes,'Beard foundation'),beard_weight.inputs[0]);beard_weight.inputs[1].default_value=.60
    result=mix(nodes,links,result,beard_base.outputs[0],beard_weight.outputs[0])
    # Lower reference contrast; the photographed lighting still needs a proper
    # delighting/baking pass before this can become a game skin texture.
    hue=nodes.new('ShaderNodeHueSaturation'); hue.inputs['Saturation'].default_value=.94
    hue.inputs['Value'].default_value=.94
    links.new(result,hue.inputs['Color'])
    shader=nodes.get('Principled BSDF')
    links.new(hue.outputs[0],shader.inputs['Base Color'])
    shader.inputs['Subsurface Weight'].default_value=.045
    shader.inputs['Subsurface Scale'].default_value=.009
    shader.inputs['Subsurface Radius'].default_value=(1,.42,.22)
    shader.inputs['Specular IOR Level'].default_value=.28
    coord=nodes.new('ShaderNodeTexCoord')
    noise=nodes.new('ShaderNodeTexNoise'); noise.inputs['Scale'].default_value=1250
    noise.inputs['Roughness'].default_value=.7
    links.new(coord.outputs['Object'],noise.inputs['Vector'])
    bump=nodes.new('ShaderNodeBump'); bump.inputs['Strength'].default_value=.18
    bump.inputs['Distance'].default_value=.00015
    links.new(noise.outputs['Fac'],bump.inputs['Height']);links.new(bump.outputs['Normal'],shader.inputs['Normal'])
    variation=nodes.new('ShaderNodeMath');variation.operation='MULTIPLY_ADD'
    variation.inputs[1].default_value=.06;variation.inputs[2].default_value=-.03
    links.new(noise.outputs['Fac'],variation.inputs[0])
    roughness=nodes.new('ShaderNodeMath');roughness.operation='ADD'
    links.new(attr_node(nodes,'Skin roughness'),roughness.inputs[0])
    links.new(variation.outputs[0],roughness.inputs[1]);links.new(roughness.outputs[0],shader.inputs['Roughness'])
    mat['qualification']='Reference colour projection, contains baked lighting; not production albedo.'
    return mat


def setup(out):
    scene=bpy.context.scene
    scene.render.engine='CYCLES';scene.cycles.samples=32;scene.cycles.use_denoising=True
    scene.render.threads_mode='FIXED';scene.render.threads=8
    scene.cycles.device='CPU'
    scene.render.image_settings.file_format='PNG';scene.render.image_settings.color_mode='RGBA'
    scene.render.film_transparent=False;scene.view_settings.view_transform='AgX'
    scene.world=bpy.data.worlds.new('Neutral grey studio');scene.world.use_nodes=True
    scene.world.node_tree.nodes['Background'].inputs[0].default_value=(.23,.25,.28,1)
    scene.world.node_tree.nodes['Background'].inputs[1].default_value=.32
    light('Large soft key',(-3,-4,5),(0,0,1),450,4,(1,.96,.91))
    light('Soft fill',(3,-1,3),(0,0,1),200,3,(.90,.95,1))
    light('Shoulder separation',(1,3,4),(0,0,1.2),300,3,(1,1,1))
    ground=material('Studio | warm charcoal',(.24,.245,.25),.88)
    bpy.ops.mesh.primitive_plane_add(size=200,location=(0,0,-.004))
    floor=bpy.context.object;floor.name='Studio ground';floor.data.materials.append(ground)
    cameras={
        'front':camera('01 | Front orthographic',(0,-6,.90),(0,0,.90),1.99),
        'side':camera('02 | Left profile',(6,0,.90),(0,0,.90),1.99),
        'rear':camera('03 | Rear orthographic',(0,6,.90),(0,0,.90),1.99),
        'three-quarter':camera('04 | Three quarter',(3,-6,1.08),(0,0,.92),1.99),
        'portrait':camera('05 | Face three quarter',(1.5,-6,1.68),(0,-.04,1.66),.42),
        'face-front':camera('06 | Face front',(0,-6,1.68),(0,-.04,1.66),.42),
        'face-side':camera('07 | Face profile',(6,-.065,1.67),(0,-.065,1.67),.46),
    }
    bpy.context.preferences.filepaths.temporary_directory=str(out/'tmp')
    bpy.context.preferences.filepaths.save_version=0
    return cameras


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--base',type=Path,required=True)
    parser.add_argument('--out',type=Path,required=True)
    parser.add_argument('--references',type=Path,default=DEFAULT_REFERENCES)
    parser.add_argument('--size',type=int,default=1200)
    parser.add_argument('--views',default='front,three-quarter,portrait')
    parser.add_argument('--clay',action='store_true')
    parser.add_argument('--quick',action='store_true')
    parser.add_argument('--growth-previews',action='store_true')
    parser.add_argument('--build-only',action='store_true',help='Save the editable source for geometry checks before rendering.')
    args=parser.parse_args(sys.argv[sys.argv.index('--')+1:])
    args.out.mkdir(parents=True,exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    from reference_growth import ReferenceTraveller
    model=ReferenceTraveller(args.base)
    data=model.data;p=model.base
    mask=data['group:body']&~data['group:genitals']
    faces=data['faces'][mask[data['faces']].all(1)]
    normals=vertex_normals(p,faces)
    obj=mesh_object('Traveller | level 1 reference study',p,restore_quads(faces),None)
    from reference_beard import beard_density
    foundation=beard_density(p);foundation[data['group:ears']]=0
    attribute(obj,'Beard foundation',foundation)
    from reference_geometry import projection_points
    uv_points=projection_points(data['coords'],data)
    mat=skin_material(obj,uv_points,vertex_normals(uv_points,faces),data,args.references)
    obj.data.materials.append(mat)
    from reference_body_skin import attach_body_skin
    attach_body_skin(obj, data)
    sub=obj.modifiers.new('Anatomical surface | subdivision','SUBSURF')
    sub.levels=2;sub.render_levels=2
    from reference_eyes import eyes as detailed_eyes
    detailed_eyes(p,data)
    from reference_linen import build_linen
    cloth=build_linen(p,faces)
    from reference_controls import attach_growth, bind_linen, set_levels
    controller=attach_growth(obj,model)
    bind_linen(obj,cloth,model,controller)
    from reference_pose import attach_arm_clearance
    attach_arm_clearance(obj,model,controller)
    from reference_surface import attach_face_surface
    attach_face_surface(obj,float(p[data['group:helper-l-eye'],2].mean()),model.raw[:,2]>1.55)
    from reference_beard import beard as curved_beard
    beard_obj=curved_beard(obj)
    from reference_body_hair import attach_body_hair
    body_hair=attach_body_hair(obj)
    cameras=setup(args.out);scene=bpy.context.scene
    scene.render.resolution_x=int(args.size*2/3);scene.render.resolution_y=args.size
    scene.render.resolution_percentage=100
    if args.quick:scene.cycles.samples=16
    note=bpy.data.texts.new('READ ME | Reference study')
    note.write('LEVEL 1 REFERENCE STUDY\n\nReal 3D mesh with native-UV CC0 body skin, retained reference face colour,\ngrowth-attached body hair and fitted linen. Images are packed into this file.\nRender any supplied camera. Select TRAVELLER | muscle levels to change ten\nindependent skills. Each has twenty stages. Head identity and stature stay fixed.\nThis is a standing authoring model. Head colour retains reference lighting;\nbody diffuse contains residual creases. Production albedo, a full pose rig\nand runtime qualification remain outstanding. Body hair requires unchanged\nevaluated body topology at subdivision 2; rebind after topology edits.\nEarlier sources are preserved separately.\n')
    obj['qualification']='Reference body with independent growth and fitted cloth; standing pose only, production albedo and animation outstanding.'
    scene.camera=cameras['three-quarter']
    for screen in bpy.data.screens:
        for area in screen.areas:
            if area.type=='VIEW_3D':
                area.spaces.active.region_3d.view_perspective='CAMERA'
                area.spaces.active.shading.type='MATERIAL'
    bpy.ops.wm.save_as_mainfile(filepath=str(args.out/'traveller-reference-level01.blend'),compress=True)
    if args.build_only:
        return
    for view in args.views.split(','):
        scene.camera=cameras[view]
        scene.render.filepath=str(args.out/f'level01-{view}.png')
        print('RENDER',scene.render.filepath,flush=True);bpy.ops.render.render(write_still=True)
    scene.camera=cameras['front']
    scene.render.film_transparent=True
    bpy.data.objects['Studio ground'].hide_render=True
    scene.render.filepath=str(args.out/'level01-front-cutout.png')
    bpy.ops.render.render(write_still=True)
    from material_ids import render as render_ids, CLASSES
    CLASSES['Reference linen']=(0,1,0)
    render_ids(args.out/'level01-front-material.png')
    scene.render.film_transparent=False
    bpy.data.objects['Studio ground'].hide_render=False
    if args.clay:
        clay=material('Diagnostic | neutral grey',(.52,.52,.52),.7)
        bpy.context.view_layer.material_override=clay
        if beard_obj:beard_obj.hide_render=True
        body_hair.hide_render=True
        for view in args.views.split(','):
            scene.camera=cameras[view];scene.render.filepath=str(args.out/f'clay-{view}.png')
            print('RENDER',scene.render.filepath,flush=True);bpy.ops.render.render(write_still=True)
        bpy.context.view_layer.material_override=None
    if beard_obj:beard_obj.hide_render=False
    body_hair.hide_render=False
    if args.growth_previews:
        cases={'level50':{s:50 for s in model.skills},'level99':{s:99 for s in model.skills},
               'upper':{s:70 for s in model.skills[:6]},'legs':{s:70 for s in model.skills[6:]},
               'mixed':{'chest':50,'shoulders':35,'biceps':65,'quads':25,'calves':50}}
        for name,values in cases.items():
            set_levels(controller,values)
            for view in ('front','three-quarter'):
                scene.camera=cameras[view];scene.render.filepath=str(args.out/f'{name}-{view}.png')
                bpy.ops.render.render(write_still=True)
            scene.camera=cameras['front']
            scene.render.film_transparent=True
            bpy.data.objects['Studio ground'].hide_render=True
            scene.render.filepath=str(args.out/f'{name}-front-cutout.png')
            bpy.ops.render.render(write_still=True)
            render_ids(args.out/f'{name}-front-material.png')
            scene.render.film_transparent=False
            bpy.data.objects['Studio ground'].hide_render=False
        set_levels(controller,{})
    (args.out/'study-receipt.json').write_text(json.dumps({
        'source_base':str(args.base),'references':str(args.references),'stature_m':1.8,
        'source_vertices':len(p),'surface_triangles':len(faces),'linen_objects':len(cloth),
        'views':args.views.split(','),'clay':args.clay,
        'geometry_is_3d':True,'colour_method':'Native-UV CC0 body diffuse, retained reference head projections',
        'body_hair_strands':4200,'body_hair_attachment':'Live subdivided body triangles; fixed topology',
        'game_ready':False,'growth_transferred':True,'growth_controls':10,'growth_stages':20,
        'linen_bound_for_growth':True,'linen_growth_method':'Native radial shape keys, shared skill controls',
        'standing_arm_clearance':True,'full_animation_rig':False,'rig_transferred':False},indent=2)+'\n')


if __name__=='__main__':main()
