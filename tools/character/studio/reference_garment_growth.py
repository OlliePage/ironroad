"""A standing garment cage keeps free hems away from individual leg joints."""
import math
import numpy as np
from mathutils.bvhtree import BVHTree


class GarmentEnvelope:
    def __init__(self, model):
        self.model=model
        self.angles=np.linspace(-math.pi,math.pi,128,endpoint=False)
        self.heights=np.linspace(.60,1.19,64)
        names=model.data['bone_names']
        arm_ids=[i for i,b in enumerate(names) if str(b).startswith(
            ('shoulder01','upperarm','lowerarm','wrist','finger','metacarpal'))]
        arms=model.data['skin_weights'][:,arm_ids].sum(1)
        keep=model.visible & (arms<.05) & (model.base[:,2]<1.32) & (model.base[:,2]>.42)
        self.faces=model.data['faces'][keep[model.data['faces']].all(1)]
        band=keep & (model.base[:,2]>.95) & (model.base[:,2]<1.05)
        self.centre=float(np.median(model.base[band,1]))
        self.base=self.coordinates(model.base)

    def coordinates(self, points):
        tree=BVHTree.FromPolygons(points.tolist(),self.faces.tolist(),all_triangles=True)
        rows=[]
        for angle in self.angles:
            d=np.array([math.sin(angle),-math.cos(angle)])
            def radius(z):
                hit=tree.ray_cast((.8*d[0],self.centre+.8*d[1],float(z)),(-d[0],-d[1],0),1.6)[0]
                if hit is None:return 0.
                return max(0.,float(np.dot(np.asarray(hit)[:2]-[0,self.centre],d)))
            # The growing thigh can project farther than the hip below Z=.90.
            # A free skirt hangs around the entire covered upper-thigh volume.
            support=max(radius(z) for z in np.linspace(.78,1.025,32))
            values=[]
            for z in self.heights:
                hanging=float(np.clip((1.025-z)/.065,0,1))
                r=max(radius(z),support*hanging,.045)+.002
                values.append((r*d[0],self.centre+r*d[1],z))
            rows.append(values)
        surface=np.asarray(rows).transpose(1,0,2).reshape(-1,3)
        return np.vstack([surface,[0,self.centre,self.heights[0]],[0,self.centre,self.heights[-1]]])

def attach_garment_shapes(model,cloth,controller):
    envelope=GarmentEnvelope(model)
    n=len(envelope.angles);m=len(envelope.heights)
    directions=np.c_[np.sin(envelope.angles),-np.cos(envelope.angles)]
    bindings=[]
    for obj in cloth:
        p=np.array([v.co[:] for v in obj.data.vertices])
        theta=np.arctan2(p[:,0],-(p[:,1]-envelope.centre))
        ai=(theta+math.pi)*n/(2*math.pi)
        a0=np.floor(ai).astype(int)%n;a1=(a0+1)%n;af=ai-np.floor(ai)
        zi=np.interp(p[:,2],envelope.heights,np.arange(m))
        z0=np.floor(zi).astype(int);z1=np.minimum(z0+1,m-1);zf=zi-z0
        radial=np.c_[np.sin(theta),-np.cos(theta)]
        obj.shape_key_add(name='Basis')
        obj['growth_binding']='Body-fitted radial garment shapes share the ten muscle controls; fixed authored hem height. Standing growth, not cloth simulation.'
        bindings.append((obj,p,a0,a1,af,z0,z1,zf,radial))
    for skill in model.skills:
        for stage in range(2,21):
            current=envelope.coordinates(model.base+model.delta(skill,stage))-envelope.base
            radius=np.maximum(np.sum(current[:-2,:2].reshape(m,n,2)*directions[None,:,:],axis=2),0)
            for obj,p,a0,a1,af,z0,z1,zf,radial in bindings:
                low=radius[z0,a0]*(1-af)+radius[z0,a1]*af
                high=radius[z1,a0]*(1-af)+radius[z1,a1]*af
                dr=low*(1-zf)+high*zf
                if skill in ('quads','hamstrings','glutes'):
                    # A wrap needs ease beyond a body's radial envelope. This
                    # also covers interpolation and simultaneous-skill fitting
                    # differences measured at the outer thigh in the 99 build.
                    t=np.clip((p[:,2]-1.02)/.07,0,1)
                    dr+=.004*((stage-1)/19)*(1-t*t*(3-2*t))
                grown=p.copy();grown[:,:2]+=radial*dr[:,None]
                key=obj.shape_key_add(name=f'{skill} | {stage:02d}')
                key.data.foreach_set('co',grown.ravel())
                driver=key.driver_add('value').driver
                var=driver.variables.new();var.name='level';var.targets[0].id=controller
                var.targets[0].data_path=f'["{skill}"]'
                driver.expression=f'1.0 if min(20,max(1,1+floor((level-1)*20/99))) == {stage} else 0.0'
        print('GARMENT SUPPORT KEYS',skill,flush=True)
    return cloth
