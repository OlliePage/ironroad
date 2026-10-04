"""Fitted facial hair with a feathered root and actual short hair geometry."""
import bpy
import numpy as np
from geometry import mb
from raster import vertex_normals


def groom(model, rig, mats, subset, bind, mesh_object):
    p, body, faces = model.base, model.body, model.faces
    n = vertex_normals(p, faces)
    x,y,z=p.T; ax=np.abs(x)
    mz=float(p[body.groups['lips'],2].mean())
    top=mz+.019+.034*mb.smoothstep(.021,.078,ax)
    under=.721+.038*mb.smoothstep(-.13,-.05,y)
    density=mb.smoothstep(0,.007,top-z)*mb.smoothstep(under,under+.008,z)*mb.smoothstep(-.024,-.050,y)
    mouth=((ax/.027)**4+((z-mz)/.008)**4)**.25
    density*=mb.smoothstep(.95,1.30,mouth)
    philtrum=(1-mb.smoothstep(.007,.012,ax))*mb.smoothstep(mz+.019,mz+.026,z)
    density*=1-philtrum
    density[z>.845]=0
    roots=faces[(density[faces].max(1)>.001)]
    material=mats['beard'].copy(); material.name='Beard | feathered root coverage'
    nodes,links=material.node_tree.nodes,material.node_tree.links
    attr=nodes.new('ShaderNodeAttribute'); attr.attribute_name='Hair density'
    links.new(attr.outputs['Fac'],nodes.get('Principled BSDF').inputs['Alpha'])
    material.surface_render_method='DITHERED'
    beard,used=subset('Beard | fitted stubble foundation',p+n*(.0007+.0011*density[:,None]),roots,material)
    a=beard.data.attributes.new('Hair density','FLOAT','POINT')
    a.data.foreach_set('value',density[used]*.68)
    bind(beard,rig,body.weights[used],body.bones)
    # Stable sparse short strands break up the root boundary and catch light.
    rng=np.random.default_rng(40)
    tri=p[roots]
    areas=np.linalg.norm(np.cross(tri[:,1]-tri[:,0],tri[:,2]-tri[:,0]),axis=1)
    pick=rng.choice(len(roots),10000,p=areas/areas.sum())
    bary=rng.random((len(pick),3)); bary=-np.log(np.maximum(bary,1e-9)); bary/=bary.sum(1)[:,None]
    f=roots[pick]; d=(density[f]*bary).sum(1)
    keep=rng.random(len(d))<d
    f,bary,d=f[keep],bary[keep],d[keep]
    pos=(p[f]*bary[:,:,None]).sum(1)
    normal=(n[f]*bary[:,:,None]).sum(1); normal/=np.linalg.norm(normal,axis=1)[:,None]
    down=np.broadcast_to([0.,0.,-1.],normal.shape).copy()
    tangent=down-(down*normal).sum(1)[:,None]*normal
    tangent/=np.maximum(np.linalg.norm(tangent,axis=1)[:,None],1e-6)
    side=np.cross(normal,tangent)
    root=pos+normal*.0015
    length=rng.uniform(.0018,.0038,(len(f),1))
    tip=root+tangent*length+normal*rng.uniform(.0003,.001,(len(f),1))
    width=rng.uniform(.00012,.00025,(len(f),1))
    coords=np.stack([root-side*width,root+side*width,tip+side*width*.18,tip-side*width*.18],axis=1).reshape(-1,3)
    polygons=np.arange(len(coords)).reshape(-1,4)
    hair=mesh_object('Beard | individually modelled short strands',coords,polygons,mats['beard'])
    weights=np.repeat((body.weights[f]*bary[:,:,None]).sum(1),4,axis=0)
    bind(hair,rig,weights,body.bones)
    # A tapered brow strip follows the real surface and sits at the brow ridge.
    # Project from the front onto the head, then grow short directional hairs.
    from mathutils.bvhtree import BVHTree
    bvh=BVHTree.FromPolygons(p.tolist(),faces.tolist())
    ez=float(p[body.groups['helper-l-eye'],2].mean())

    def patch(name, mat, samples, profile):
        points=[]; polys=[]; source=[]; opacity=[]
        width_samples=7
        for sign in (-1,1):
            start=len(points)
            for i,t in enumerate(np.linspace(0,1,samples)):
                xx,zz,half=profile(t)
                # Tiny irregularities follow hair growth rather than a uniform
                # painted strip. The silhouette remains tapered and readable.
                half*=1+.12*np.sin(63*t)+.06*np.sin(127*t)
                for q in np.linspace(-1,1,width_samples):
                    hit,no,index,_=bvh.ray_cast((sign*xx,-1,zz+half*q),(0,1,0))
                    if hit is None: raise ValueError('Facial-hair projection missed the face')
                    points.append(np.array(hit)+np.array(no)*.001)
                    source.append(int(np.argmin(np.linalg.norm(p-np.array(hit),axis=1))))
                    fade=(1-abs(q)**2)**.55
                    opacity.append(.90*fade*min(1,t*18,(1-t)*18))
            for i in range(samples-1):
                for j in range(width_samples-1):
                    k=start+i*width_samples+j
                    polys.append((k,k+1,k+width_samples+1,k+width_samples))
        material=mat.copy(); material.name=mat.name+' | feathered strands'
        attr=material.node_tree.nodes.new('ShaderNodeAttribute'); attr.attribute_name='Hair density'
        material.node_tree.links.new(attr.outputs['Fac'],material.node_tree.nodes.get('Principled BSDF').inputs['Alpha'])
        material.surface_render_method='DITHERED'
        obj=mesh_object(name,points,polys,material)
        a=obj.data.attributes.new('Hair density','FLOAT','POINT')
        a.data.foreach_set('value',opacity)
        bind(obj,rig,body.weights[source],body.bones)
        return obj

    brow=patch('Brows | tapered feathered growth',mats['brow'],90,
               lambda t:(.010+.036*t,ez+.013+.003*np.sin(np.pi*t)-.0015*t,.001+.002*np.sin(np.pi*t)**.6))
    moustache=patch('Moustache | soft upper lip growth',mats['beard'],72,
                   lambda t:(.003+.027*t,mz+.013-.007*t,.0009+.0028*np.sin(np.pi*t)**.6))
    return [beard,hair,brow,moustache]
