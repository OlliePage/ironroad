"""Deterministic curved beard ribbons rooted on the actual subdivided face."""
import bpy
import numpy as np
from build import mesh_object
from materials import material


def beard_density(points):
    x,y,z=np.asarray(points).T
    def smooth(a):
        a=np.clip(a,0,1);return a*a*(3-2*a)
    top=1.638+.047*np.clip((abs(x)-.018)/.055,0,1)
    lower=1.548+.050*np.clip((y+.155)/.105,0,1)
    density=smooth((top-z)/.004)*smooth((z-lower)/.006)
    density*=smooth((-y-.043)/.012)*smooth((.089-abs(x))/.009)
    lip=smooth((.033-abs(x))/.006)*smooth((.010-abs(z-1.616))/.003)
    return density*(1-lip)


def beard(body):
    deps=bpy.context.evaluated_depsgraph_get();deps.update()
    evaluated=body.evaluated_get(deps);mesh=evaluated.to_mesh();mesh.calc_loop_triangles()
    p=np.empty((len(mesh.vertices),3));normals=np.empty_like(p)
    mesh.vertices.foreach_get('co',p.ravel());mesh.vertices.foreach_get('normal',normals.ravel())
    groom=np.empty(len(mesh.vertices));mesh.attributes['Beard foundation'].data.foreach_get('value',groom)
    faces=np.array([t.vertices[:] for t in mesh.loop_triangles],dtype=int)
    evaluated.to_mesh_clear()
    centres=p[faces].mean(1);x,y,z=centres.T
    density=beard_density(centres)*groom[faces].mean(1)
    ids=np.flatnonzero(density>.001)
    rng=np.random.default_rng(81)
    area=np.linalg.norm(np.cross(p[faces[ids,1]]-p[faces[ids,0]],p[faces[ids,2]]-p[faces[ids,0]]),axis=1)
    area*=density[ids]
    selected=rng.choice(ids,28000,p=area/area.sum());f=faces[selected]
    # Uniform triangle area sampling, with fixed seed for stable roots.
    u,v=rng.random((2,len(f)));s=np.sqrt(u)
    bary=np.c_[1-s,s*(1-v),s*v]
    root=(p[f]*bary[:,:,None]).sum(1)
    normal=(normals[f]*bary[:,:,None]).sum(1)
    normal/=np.maximum(np.linalg.norm(normal,axis=1)[:,None],1e-9)
    direction=np.tile([0.,0.,-1.],(len(f),1))
    moustache=(abs(root[:,0])<.038)&(root[:,2]>1.626)
    direction[moustache,0]=np.sign(root[moustache,0])*.70
    direction[:,0]+=rng.normal(0,.16,len(f))
    tangent=direction-normal*(direction*normal).sum(1)[:,None]
    tangent/=np.maximum(np.linalg.norm(tangent,axis=1)[:,None],1e-9)
    across=np.cross(normal,tangent)
    chin=np.exp(-((root[:,2]-1.582)/.027)**2)
    lengths=rng.uniform(.003,.005,(len(f),1))*(1+.45*chin[:,None])
    widths=rng.uniform(.000045,.000080,(len(f),1))
    lift=rng.uniform(.0010,.0022,(len(f),1))*(1+.35*chin[:,None])
    root+=normal*.00015
    vertices=[]
    for t in (0.,.34,.70,1.):
        centre=root+tangent*lengths*t+normal*lift*np.sin(t*np.pi*.65)
        width=widths*(1-.93*t)
        vertices.extend([centre-across*width,centre+across*width])
    co=np.stack(vertices,axis=1).reshape(-1,3)
    start=np.arange(len(f))*8
    polygons=[]
    for j in range(3):
        polygons.extend(np.c_[start+j*2,start+j*2+1,start+j*2+3,start+j*2+2].tolist())
    mat=material('Beard | warm dark curved fibres',(.17,.125,.095),.48)
    obj=mesh_object('Beard | 28000 curved fibres',co,polygons,mat)
    for name,rgb,rough in [('brown',(.24,.165,.11),.5),('grey',(.34,.31,.28),.55)]:
        obj.data.materials.append(material('Beard | scattered '+name,rgb,rough))
    for surface in obj.data.materials:
        surface.node_tree.nodes.get('Principled BSDF').inputs['Specular IOR Level'].default_value=.22
    strands=rng.choice(3,len(f),p=[.85,.12,.03])
    obj.data.polygons.foreach_set('material_index',np.tile(strands,3))
    obj['root_method']='Fixed-seed area sampling of evaluated level-one surface; head does not grow.'
    obj['strand_count']=28000
    obj['ear_exclusion']='Interpolated source ear mask excludes ear surfaces from root sampling.'
    obj['qualification']='Actual curved ribbon geometry; game hair cards/LOD and animation unqualified.'
    return obj
