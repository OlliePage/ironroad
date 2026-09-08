# out: assets/character/sources/base_body.source.glb
"""Stage-two anatomical body study; not an approved production asset.

Blender 5.2 LTS, no external mesh or network. All dimensions are canonical
metres. Lofts describe anatomy, a voxel union joins the skin, and a symmetric
decimation stays under the contract budget. The source exporter is _rig.py;
the application, shipped body, garments and clips are deliberately untouched.

    Blender -b --python tools/character/blender/body.py -- --out /tmp/body.source.glb

--preview-dir makes *authoring* views, never in-game acceptance evidence.
AD-018 is the appearance target. The zero-channel figure is untrained, not
the muscular, equipped progression example in that anchor. No hair, facial
bones, finger bones, clothing or new contract key is introduced.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
from pathlib import Path
import struct
import sys
import zlib

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
import _rig

REPO = _rig.REPO
VOXEL_M = 0.0035
TRIANGLE_TARGET = 23500


def smooth(a, b, x):
    t = np.clip((np.asarray(x) - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def gaussian(x, centre, width):
    return np.exp(-0.5 * ((np.asarray(x) - centre) / width) ** 2)


def joint(name):
    return np.array(_rig.contract.JOINTS[_rig.contract.joint_index(name)].position)


def curved_stations(stations, subdivisions=5):
    """Monotone cubic sections: rounded anatomy without overshooting a joint."""
    rows = np.array([[*c,r,d] for c,r,d in stations],dtype=float)
    distances = np.r_[0,np.cumsum(np.linalg.norm(np.diff(rows[:,:3],axis=0),axis=1))]
    slopes = np.diff(rows,axis=0)/np.diff(distances)[:,None]
    tangent = np.zeros_like(rows)
    tangent[0],tangent[-1] = slopes[0],slopes[-1]
    for i in range(1,len(rows)-1):
        same = slopes[i-1]*slopes[i]>0
        tangent[i,same] = 2/(1/slopes[i-1,same]+1/slopes[i,same])
    result=[]
    for i in range(len(rows)-1):
        h=distances[i+1]-distances[i]
        for t in np.linspace(0,1,subdivisions,endpoint=False):
            row = ((2*t**3-3*t*t+1)*rows[i]+(t**3-2*t*t+t)*h*tangent[i]
                   +(-2*t**3+3*t*t)*rows[i+1]+(t**3-t*t)*h*tangent[i+1])
            result.append((row[:3],row[3],row[4]))
    result.append((rows[-1,:3],rows[-1,3],rows[-1,4]))
    return result


def mesh_object(name, points, faces):
    import bpy
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([_rig.to_blender(p) for p in points], [], faces)
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    return obj


def loft(name, stations, sides=40, axis=(0, 1, 0), radial=(1, 0, 0), sculpt=None):
    """Closed section loft. Stations are (centre, radius radial, radius cross)."""
    stations = curved_stations(stations)
    axis = np.asarray(axis, dtype=float)
    axis /= np.linalg.norm(axis)
    radial = np.asarray(radial, dtype=float)
    radial /= np.linalg.norm(radial)
    cross = np.cross(radial, axis)
    points, faces = [], []
    for centre, r, depth in stations:
        centre = np.asarray(centre)
        for i in range(sides):
            angle = i * 2 * math.pi / sides
            p = centre + r * math.cos(angle) * radial + depth * math.sin(angle) * cross
            points.append(sculpt(p) if sculpt else p)
    for ring in range(len(stations) - 1):
        for i in range(sides):
            a = ring * sides + i
            b = ring * sides + (i + 1) % sides
            faces.append((a, a + sides, b + sides, b))
    points.extend((np.asarray(stations[0][0]), np.asarray(stations[-1][0])))
    bottom, top = len(points) - 2, len(points) - 1
    for i in range(sides):
        k = (i + 1) % sides
        faces.append((bottom, i, k))
        faces.append((top, (len(stations)-1)*sides+k, (len(stations)-1)*sides+i))
    return mesh_object(name, points, faces)


def ellipsoid(name, centre, radii, sides=32, rings=18):
    cy = centre[1]
    stations = []
    # Nonzero end rings plus a cap avoid repeated vertices at a pole.
    for angle in np.linspace(-math.pi/2 + .04, math.pi/2 - .04, rings):
        stations.append(((centre[0], cy + radii[1] * math.sin(angle), centre[2]),
                         radii[0] * math.cos(angle), radii[2] * math.cos(angle)))
    return loft(name, stations, sides)


def head_sculpt(p):
    x, y, z = p
    front = smooth(.015, .07, z)
    ax = abs(x)
    # Eye sockets, brow ridge, nasal bridge/tip, cheek and muzzle/chin planes.
    detail = (-.013 * gaussian(ax, .033, .015) * gaussian(y, 1.690, .009)
              + .006 * gaussian(ax, .034, .025) * gaussian(y, 1.708, .008)
              + .018 * gaussian(x, 0, .011) * gaussian(y, 1.681, .028)
              + .025 * gaussian(x, 0, .013) * gaussian(y, 1.658, .010)
              + .006 * gaussian(ax, .049, .022) * gaussian(y, 1.666, .015)
              + .008 * gaussian(x, 0, .033) * gaussian(y, 1.627, .014)
              - .0035 * gaussian(x, 0, .026) * gaussian(y, 1.629, .0025)
              + .006 * gaussian(x, 0, .023) * gaussian(y, 1.601, .010))
    return (x, y, z + front * detail)


def torso_sculpt(p):
    x, y, z = p
    front, back = smooth(0, .07, z), smooth(0, .07, -z)
    # Broad shallow anatomical masses, not a row of inflated spheres.
    pec = .008 * gaussian(abs(x), .079, .055) * gaussian(y, 1.345, .040)
    sternum = -.003 * gaussian(x, 0, .014) * gaussian(y, 1.345, .065)
    abs_read = .0025 * gaussian(x, 0, .060) * gaussian(y, 1.205, .070)
    scapula = .006 * gaussian(abs(x), .09, .045) * gaussian(y, 1.37, .05)
    spine = -.003 * gaussian(x, 0, .010) * gaussian(y, 1.30, .12)
    return (x, y, z + front * (pec + sternum + abs_read) - back * (scapula + spine))


def anatomy():
    """Every primitive is authored here; no procedural mannequin is imported."""
    parts = []
    torso = [(.875, .078, .067), (.91, .135, .085), (.96, .152, .100),
             (1.01, .148, .100), (1.06, .125, .084), (1.12, .130, .085),
             (1.18, .144, .090), (1.24, .160, .100), (1.30, .174, .104),
             (1.35, .184, .101), (1.40, .189, .090), (1.44, .180, .074),
             (1.47, .126, .056), (1.50, .055, .044), (1.54, .043, .040),
             (1.59, .044, .038)]
    parts.append(loft('anatomy_trunk', [((0, y, 0), x, z) for y, x, z in torso], 64, sculpt=torso_sculpt))
    # Rounded cranium, cheekbone-to-jaw taper, explicit chin; crown = 1.800 m.
    head = [(1.565, .020, .025, .020), (1.585, .043, .047, .015),
            (1.605, .060, .060, .005), (1.628, .066, .074, .000),
            (1.652, .072, .088, -.003), (1.675, .075, .093, -.004),
            (1.700, .075, .096, -.009), (1.725, .074, .094, -.012),
            (1.75, .070, .085, -.014), (1.77, .060, .073, -.014),
            (1.785, .043, .052, -.014), (1.796, .019, .024, -.014),
            (1.800, .003, .004, -.014)]
    # Densify the loft before sculpting, so the eyelids/nose are not lost
    # between a few widely spaced section planes.
    hs = np.asarray(head)
    ys = np.linspace(hs[0, 0], hs[-1, 0], 80)
    sections = [((0, y, np.interp(y, hs[:, 0], hs[:, 3])),
                 np.interp(y, hs[:, 0], hs[:, 1]), np.interp(y, hs[:, 0], hs[:, 2])) for y in ys]
    parts.append(loft('anatomy_head', sections, 96, sculpt=head_sculpt))
    for side, sign in [('L', 1), ('R', -1)]:
        parts.append(ellipsoid('ear_'+side, (sign*.075, 1.673, -.002), (.015, .026, .014)))
        parts.append(ellipsoid('eye_'+side, (sign*.033,1.690,.077), (.013,.006,.013),32,14))
        a, b, c = joint('upper_arm_'+side), joint('lower_arm_'+side), joint('hand_'+side)
        axis = (c-a)/np.linalg.norm(c-a)
        radial = np.array([sign/math.sqrt(2), 1/math.sqrt(2), 0])
        # Shoulder cap blending into biceps/triceps; radial depth is distinct.
        sections = [(a+axis*t, r, d) for t,r,d in
                    [(0,.046,.051),(.035,.058,.060),(.070,.060,.061),
                     (.090,.055,.057),(.145,.048,.053),(.200,.043,.047),
                     (.250,.037,.037),(.290,.033,.033),(.315,.037,.038),
                     (.360,.041,.040),(.410,.037,.036),(.470,.029,.029),
                     (.520,.023,.024),(.558,.021,.021)]]
        sections.insert(0,((sign*.145,1.443,0),.028,.044))
        parts.append(loft('arm_'+side, sections, 40, axis, radial))
        # The palm is flattened *across* the palm normal, fingers separate.
        # Palms face inward, thumb lies on +Z; no grip or extra bones.
        palm_start = c-axis*.012
        parts.append(loft('palm_'+side,
                          [(palm_start+axis*t,r,d) for t,r,d in
                           [(0,.021,.023),(.028,.020,.037),(.065,.016,.039),(.095,.012,.032)]],
                          28, axis, radial))
        for finger, (offset,length) in enumerate([(-.029,.052),(-.010,.070),(.010,.075),(.029,.064)]):
            base = c + axis*.078 + np.array([0,0,offset])
            direction = axis + np.array([0,0,offset*.8])
            direction /= np.linalg.norm(direction)
            parts.append(loft('finger_'+side+str(finger),
                              [(base+direction*t,r,r) for t,r in
                               [(0,.0095),(.018,.009),(.036,.0078),(length-.006,.0065),(length,.0025)]],
                              12, direction, radial))
        thumb_base = c + axis*.025 + np.array([0,0,.025])
        td = axis*.60 + np.array([0,0,.80])
        parts.append(loft('thumb_'+side,
                          [(thumb_base+td*t,r,r) for t,r in [(0,.017),(.027,.014),(.053,.010),(.070,.003)]],
                          16, td, radial))
        # Glute/thigh profile narrows into the patella then the asymmetric
        # calf belly, Achilles, heel and instep; feet remain parallel.
        leg = [(.025,.041,.105,.065),(.05,.043,.108,.066),(.08,.040,.078,.037),
               (.12,.030,.042,.010),(.18,.027,.030,0),(.24,.034,.036,-.007),
               (.30,.045,.047,-.012),(.36,.051,.052,-.009),(.42,.044,.046,-.001),
               (.47,.036,.039,.004),(.50,.037,.040,.005),(.55,.043,.047,0),
               (.62,.053,.059,-.003),(.70,.063,.070,-.006),(.78,.071,.078,-.008),
               (.86,.076,.085,-.010),(.93,.075,.089,-.011),(.97,.056,.075,-.008),
               (1.005,.042,.060,-.008)]
        sections = [((sign*.100,y,z),x,d) for y,x,d,z in leg]
        # A flat, gently rounded sole is joined to the instep, not a sphere.
        sections.insert(0,((sign*.100,0,.065),.036,.097))
        parts.append(loft('leg_'+side, sections, 48))
    return parts


def union_skin(parts):
    import bmesh
    import bpy
    def audit(label,obj):
        temp=bmesh.new()
        temp.from_mesh(obj.data)
        bmesh.ops.triangulate(temp,faces=list(temp.faces))
        temp.verts.index_update()
        bad=[e for e in temp.edges if len(e.link_faces)!=2]
        F=np.array([[v.index for v in f.verts] for f in temp.faces])
        E=np.sort(np.concatenate([F[:,[0,1]],F[:,[1,2]],F[:,[2,0]]]),axis=1)
        _,counts=np.unique(E,axis=0,return_counts=True)
        print(label,'faces',len(temp.faces),'non-manifold edges',len(bad),
              'indexed bad edges',int(np.count_nonzero(counts!=2)),flush=True)
        temp.free()
    bpy.ops.object.select_all(action='DESELECT')
    for part in parts:
        part.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.join()
    obj = bpy.context.object
    obj.name = 'base_body_source'
    # Correct the explicit loft windings before voxel union.
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    bm.to_mesh(obj.data)
    bm.free()
    remesh = obj.modifiers.new('join_anatomy', 'REMESH')
    remesh.mode = 'VOXEL'
    remesh.voxel_size = VOXEL_M
    remesh.adaptivity = 0.0
    bpy.ops.object.modifier_apply(modifier=remesh.name)
    audit('voxel union',obj)
    sm = obj.modifiers.new('skin_transition', 'SMOOTH')
    sm.factor, sm.iterations = .35, 3
    bpy.ops.object.modifier_apply(modifier=sm.name)
    dec = obj.modifiers.new('phone_budget', 'DECIMATE')
    dec.ratio = min(1.0, TRIANGLE_TARGET / (len(obj.data.polygons)*2))
    dec.use_collapse_triangulate = True
    # Blender's symmetry-aware collapse can create duplicate indexed edges
    # across a tight midline feature. Mirror the clean half explicitly below.
    dec.use_symmetry = False
    bpy.ops.object.modifier_apply(modifier=dec.name)
    audit('decimation',obj)
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.triangulate(bm,faces=list(bm.faces))
    for waist_y in (1.110,1.125):
        bmesh.ops.bisect_plane(bm,geom=list(bm.verts)+list(bm.edges)+list(bm.faces),
                              dist=1e-8,plane_co=(0,0,waist_y),plane_no=(0,0,1))
    bmesh.ops.bisect_plane(bm,geom=list(bm.verts)+list(bm.edges)+list(bm.faces),
                          dist=1e-8,plane_co=(0,0,0),plane_no=(1,0,0),clear_inner=True)
    on_plane=[f for f in bm.faces if all(abs(v.co.x)<1e-7 for v in f.verts)]
    bmesh.ops.delete(bm,geom=on_plane,context='FACES_ONLY')
    for v in bm.verts:
        if abs(v.co.x)<1e-7:
            v.co.x=0
    bmesh.ops.triangulate(bm,faces=list(bm.faces))
    # A link-condition checked collapse, one edge at a time. In particular,
    # never weld distinct surfaces merely because their vertices are near.
    for _ in range(2000):
        candidates=sorted((e for e in bm.edges if e.calc_length()<.0014),key=lambda e:e.calc_length())
        changed=False
        for e in candidates:
            a,b=e.verts
            if a.is_boundary and b.is_boundary and not e.is_boundary:
                continue
            na={edge.other_vert(a) for edge in a.link_edges}
            nb={edge.other_vert(b) for edge in b.link_edges}
            opposite={v for f in e.link_faces for v in f.verts}-{a,b}
            if na&nb!=opposite:
                continue
            if (a.co.x==0)!=(b.co.x==0):
                position=(a.co if a.co.x==0 else b.co).copy()
            else:
                position=(a.co+b.co)*.5
            bmesh.ops.pointmerge(bm,verts=[a,b],merge_co=position)
            changed=True
            break
        if not changed:
            break
    bmesh.ops.triangulate(bm,faces=list(bm.faces))
    # An interior chord whose endpoints both lie on the mirror boundary must
    # not become the same indexed edge in both halves. Give that chord its
    # own interior midpoint before joining the boundary loops.
    chords=[e for e in bm.edges if len(e.link_faces)==2 and all(v.co.x==0 for v in e.verts)]
    print('interior mirror chords',len(chords),flush=True)
    for e in chords:
        a,b=e.verts
        incident=list(e.link_faces)
        rings=[list(f.verts) for f in incident]
        mid=bm.verts.new((a.co+b.co)*.5)
        mid.co.x=.0015
        bmesh.ops.delete(bm,geom=incident,context='FACES_ONLY')
        bm.edges.remove(e)
        for ring in rings:
            for i in range(3):
                u,v,c=ring[i],ring[(i+1)%3],ring[(i+2)%3]
                if (u==a and v==b) or (u==b and v==a):
                    bm.faces.new((u,mid,c))
                    bm.faces.new((mid,v,c))
                    break
    # A topologically protected sliver cannot be collapsed. Separate its
    # endpoints before quantisation instead; a sub-millimetre adjustment to
    # the authored skin is preferable to a zero-length interchange edge.
    for _ in range(12):
        short=[e for e in bm.edges if e.calc_length()<.0014]
        if not short:
            break
        for e in short:
            a,b=e.verts
            delta=b.co-a.co
            length=delta.length
            if length<1e-10:
                delta.x,delta.y,delta.z=0,0,1
            else:
                delta/=length
            midpoint=(a.co+b.co)*.5
            if a.co.x==0 and b.co.x!=0:
                b.co=a.co+delta*.0016
            elif b.co.x==0 and a.co.x!=0:
                a.co=b.co-delta*.0016
            else:
                a.co=midpoint-delta*.0008
                b.co=midpoint+delta*.0008
    print('remaining short edges',sum(e.calc_length()<.0013 for e in bm.edges),flush=True)
    bmesh.ops.recalc_face_normals(bm,faces=list(bm.faces))
    bmesh.ops.delete(bm,geom=[v for v in bm.verts if not v.link_faces],context='VERTS')
    bm.verts.index_update()
    # Mirror by index, reusing *only* exact boundary vertices. This is not a
    # distance-based weld (which can join opposite lips or crotch surfaces).
    points=[tuple(v.co) for v in bm.verts]
    faces=[tuple(v.index for v in f.verts) for f in bm.faces]
    reflected={}
    for i,p in enumerate(list(points)):
        if p[0]==0:
            reflected[i]=i
        else:
            reflected[i]=len(points)
            points.append((-p[0],p[1],p[2]))
    faces.extend(tuple(reflected[i] for i in reversed(f)) for f in list(faces))
    bm.free()
    replacement=bpy.data.meshes.new('symmetric_skin')
    replacement.from_pydata(points,[],faces)
    replacement.update()
    obj.data=replacement
    audit('symmetric skin',obj)
    # Voxel sampling moves the sole and crown slightly. Affine canonicalising
    # the source restores the mandated stature before any keys are authored.
    co = np.array([v.co[:] for v in obj.data.vertices])
    co[:, 2] = (co[:, 2]-co[:, 2].min())*1.8/np.ptp(co[:, 2])
    obj.data.vertices.foreach_set('co', co.ravel())
    for polygon in obj.data.polygons:
        polygon.use_smooth = True
    return obj


def anatomy_fields(V):
    """Shared continuous anatomical coordinates for skin weights and growth."""
    x,y,z = V.T
    ax = np.abs(x)
    arm_distance = ((ax-.2)-(y-1.46))/math.sqrt(2)
    arm_radial = ((ax-.2)+(y-1.46))/math.sqrt(2)
    armness = smooth(.12,.23,ax)*smooth(-.09,-.02,arm_radial)
    armness = np.maximum(armness,smooth(.215,.255,ax))
    return x,y,z,ax,arm_distance,arm_radial,armness


def regions_and_skin(V):
    x,y,z,ax,t,r,armness = anatomy_fields(V)
    names = np.full(len(V), 'torso_upper', dtype=object)
    names[y<1.12] = 'torso_lower'
    names[y<1.015] = 'pelvis'
    names[y>1.50] = 'neck'
    names[y>1.578] = 'head'
    for side,sign in [('L',1),('R',-1)]:
        m = x*sign>0
        names[m & (y<.89)] = 'thigh_'+side
        names[m & (y<.51)] = 'shin_'+side
        names[m & (y<.15)] = 'foot_'+side
        a = m & (armness>.55)
        names[a] = 'upper_arm_'+side
        names[a & (t>.292)] = 'forearm_'+side
        names[a & (t>.549)] = 'hand_'+side
    region = np.array([_rig.contract.region_index(name) for name in names],dtype=np.uint8)
    W = np.zeros((len(V),len(_rig.contract.JOINTS)))
    # Piecewise smooth adjacent weights keep hinges local. A hand never has
    # a nearest-bone tie with a nearby hip or thigh.
    def put(name,weight):
        W[:,_rig.contract.joint_index(name)] += weight
    trunk = 1-armness
    head = smooth(1.55,1.59,y)
    neck = smooth(1.46,1.53,y)*(1-head)
    s3 = smooth(1.21,1.34,y)*(1-head-neck)
    s2 = smooth(1.10,1.20,y)*(1-head-neck-s3)
    s1 = smooth(.99,1.10,y)*(1-head-neck-s3-s2)
    hips = np.clip(1-head-neck-s3-s2-s1,0,1)
    legs = 1-smooth(.86,.97,y)
    for name,w in [('head',head),('neck',neck),('spine_03',s3),('spine_02',s2),('spine_01',s1),('hips',hips)]:
        put(name,w*trunk*(1-legs))
    for side,sign in [('L',1),('R',-1)]:
        m = (x*sign>=0).astype(float)
        knee = 1-smooth(.455,.545,y)
        ankle = 1-smooth(.10,.20,y)
        toe = smooth(.09,.17,z)
        put('upper_leg_'+side,m*trunk*legs*(1-knee))
        put('lower_leg_'+side,m*trunk*legs*knee*(1-ankle))
        put('foot_'+side,m*trunk*legs*ankle*(1-toe))
        put('toes_'+side,m*trunk*legs*ankle*toe)
        elbow = smooth(.25,.33,t)
        wrist = smooth(.51,.565,t)
        put('upper_arm_'+side,m*armness*(1-elbow))
        put('lower_arm_'+side,m*armness*elbow*(1-wrist))
        put('hand_'+side,m*armness*wrist)
    order = np.argsort(-W,axis=1,kind='stable')[:,:4]
    weights = np.take_along_axis(W,order,axis=1)
    weights /= weights.sum(axis=1,keepdims=True)
    return region,order,weights


def mass_fields(V):
    """Continuous radial muscle growth fields in canonical coordinates."""
    x,y,z,ax,t,r,armness = anatomy_fields(V)
    sign = np.sign(x)
    upper = np.zeros_like(V)
    lower = np.zeros_like(V)
    # Trunk/chest full 30%; deltoid reach raises the shoulder loop visibly.
    trunk_amount = .30*smooth(1.015,1.20,y)*(1-smooth(1.46,1.575,y))
    trunk_amount += .13*gaussian(y,1.44,.035)
    upper[:,0] = x*trunk_amount
    upper[:,2] = z*trunk_amount
    # Grow around the arm centreline, never lengthen the frozen limb.
    amount = np.interp(t,[-.05,0,.06,.13,.22,.29,.36,.43,.50,.56],
                       [.30,.48,.56,.52,.40,.25,.42,.40,.22,0])
    amount *= 1-smooth(.49,.545,t)
    arm_delta = np.column_stack((sign*r/math.sqrt(2),r/math.sqrt(2),z))*amount[:,None]
    upper = upper*(1-armness[:,None])+arm_delta*armness[:,None]
    # Lower body: narrow skeletal hips, fuller thigh/calf, protected foot.
    thigh = .32*gaussian(y,.75,.13)
    calf = .34*gaussian(y,.35,.085)
    leg_amount = (thigh+calf)*smooth(.15,.23,y)*(1-smooth(.85,1.02,y))
    # Smooth across the crotch: a discontinuous sign(x) centre would pull
    # neighbouring midline vertices in opposite directions and tear skin.
    lower[:,0] = (x-.10*np.tanh(x/.045))*leg_amount
    lower[:,2] = z*leg_amount
    pelvis_amount = .09*smooth(.86,.98,y)*(1-smooth(1.04,1.12,y))
    lower[:,0] += x*pelvis_amount
    lower[:,2] += z*pelvis_amount
    lower *= (1-armness[:,None])
    return upper,lower


def growth(V):
    """Whole-corner authoring; the loader alone derives the two correctives.

    Integrating the upper radial field avoids the negative Jacobian of a
    single large offset in the armpit. Samples remain ordinary linear glTF
    targets: this is an authoring operation, not a different runtime deformer.
    """
    shaped=V.copy()
    for _ in range(24):
        velocity,_=mass_fields(shaped)
        shaped+=velocity*(.84/24)
    upper=shaped-V
    _,lower=mass_fields(V)
    x,y,z=V.T
    # Definition on soft tissue: no head, hands, feet, or overall scaling.
    lean = np.zeros_like(V)
    modulation = .0010*np.sin((y-1.1)*75)*gaussian(x,0,.07)*gaussian(y,1.24,.09)
    lean[:,2] = modulation*smooth(.01,.07,z)
    lean[:,2] -= .0006*gaussian(x,0,.012)*gaussian(y,1.30,.11)*smooth(.01,.07,-z)
    # Corners are whole shapes with definition located on the enlarged body.
    return {'ir_mass_upper':upper,'ir_mass_lower':lower,'ir_lean':lean,
            'src_corner_upper_lean':upper+lean*1.15,
            'src_corner_lower_lean':lower+lean}


def png_rgba(pixels):
    """Minimal deterministic PNG encoder; avoids external image dependencies."""
    pixels = np.asarray(pixels,dtype=np.uint8)
    h,w,_ = pixels.shape
    def chunk(name,data):
        return struct.pack('>I',len(data))+name+data+struct.pack('>I',zlib.crc32(name+data)&0xffffffff)
    data = b''.join(b'\0'+row.tobytes() for row in pixels)
    return (b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',w,h,8,6,0,0,0))
            +chunk(b'IDAT',zlib.compress(data,9))+chunk(b'IEND',b''))


def skin_surface(V):
    """Front-face island plus shared body/back study UVs, no split vertices.

    Front facial features are projected in X/Y, never by depth (which would
    repeat eyes on the nose). Rear-facing skin lives in the neutral lower
    tile. A fully painted production atlas and normal map remain art work.
    """
    uv = np.column_stack((np.clip((V[:,2]+.16)/.39,0,1),
                          .55+.40*(1-np.clip(V[:,1]/1.81,0,1))))
    head=V[:,1]>1.56
    uv[head,0]=np.clip(.5+V[head,0]/.19,0,1)
    uv[head,1]=np.clip(.05+.35*(1.8-V[head,1])/.24
                       +.5*(1-smooth(.02,.055,V[head,2])),0,1)
    size = 1024
    u,v = np.meshgrid((np.arange(size)+.5)/size,(np.arange(size)+.5)/size)
    x,y=(u-.5)*.19,1.8-(v-.05)*.24/.35
    freckles = np.sin(u*1891+np.sin(v*172))*np.sin(v*2947+u*721)
    varied = .012*np.sin(u*73+v*41)+.008*np.sin(v*193-u*97)+.009*freckles
    colour = np.empty((size,size,4))
    colour[:,:,:3] = np.array([.57,.395,.285])+varied[:,:,None]
    colour[:,:,3] = 1
    # Sun-touched scalp, warm ears/cheeks, restrained neutral lip line.
    scalp = smooth(1.724,1.76,y)*smooth(0,.035,v)
    colour[:,:,:3] *= 1-.18*scalp[:,:,None]
    lip = gaussian(y,1.629,.003)*gaussian(x,0,.023)
    colour[:,:,:3] = colour[:,:,:3]*(1-lip[:,:,None]*.45)+np.array([.37,.18,.14])*lip[:,:,None]*.45
    brow=gaussian(y,1.707,.0025)*gaussian(abs(x),.033,.012)
    eye=gaussian(y,1.690,.003)*gaussian(abs(x),.033,.0035)
    sclera=gaussian(y,1.690,.003)*gaussian(abs(x),.033,.010)
    colour[:,:,:3]=colour[:,:,:3]*(1-sclera[:,:,None]*.8)+np.array([.63,.59,.52])*sclera[:,:,None]*.8
    dark=np.maximum(brow*.72,eye*.95)
    colour[:,:,:3]=colour[:,:,:3]*(1-dark[:,:,None])+np.array([.09,.07,.052])*dark[:,:,None]
    return uv,png_rgba(np.round(np.clip(colour,0,1)*255))


def rig_and_export(obj,out):
    arm = _rig.build_armature()
    assert not _rig.check_armature(arm)
    _rig.attach(obj,arm)
    V = _rig.canonical_array(np.array([v.co[:] for v in obj.data.vertices]))
    regions,joints,weights = regions_and_skin(V)
    _rig.set_region_attribute(obj,regions)
    for i in range(len(V)):
        for j,w in zip(joints[i],weights[i]):
            if w>0:
                obj.vertex_groups[_rig.contract.JOINTS[j].name].add([i],float(w),'REPLACE')
    obj.shape_key_add(name='Basis')
    for name,delta in growth(V).items():
        key = obj.shape_key_add(name=name)
        key.data.foreach_set('co',np.array([_rig.to_blender(p) for p in V+delta]).ravel())
    doc = _rig.source_document(obj)
    uv,texture = skin_surface(V)
    doc.primitives[0].texcoords = uv
    doc.primitives[0].material = 'skin_anatomical_study'
    doc.materials = {'skin_anatomical_study':{
        'baseColorFactor':(1,1,1,1),'metallicFactor':0.0,'roughnessFactor':.72,
        'baseColorTexture':texture,'metallicRoughnessTexture':None,'normalTexture':None,
        'extras':{'ironroad':{'weathering':0.0,'definition':0.0}}}}
    import bpy
    inputs=['tools/character/blender/body.py','tools/character/blender/_rig.py',
            'tools/character/ironroad_character/contract.py','tools/character/ironroad_character/gltf.py',
            'tools/character/ironroad_character/mathutil.py','design/style/character.png']
    doc.extras['authoring'] = {'stage':2,'art_approved':False,'script':'tools/character/blender/body.py',
                               'anchor':'design/style/character.png','voxel_m':VOXEL_M,
                               'blender':bpy.app.version_string,
                               'inputs':{p:hashlib.sha256((REPO/p).read_bytes()).hexdigest() for p in inputs}}
    source_sanity(doc)
    _rig.write_source(doc,out)
    print(json.dumps({'source':str(out),'vertices':len(V),'triangles':len(doc.primitives[0].indices),
                      'sha256':hashlib.sha256(out.read_bytes()).hexdigest()},indent=2),flush=True)
    return doc


def source_sanity(doc):
    """Fail before exporting a broken rest mesh; full gates remain external."""
    p=doc.primitives[0]
    V=_rig.mathutil.quantize(np.asarray(p.positions),.0001)
    F=np.asarray(p.indices)
    edges=np.concatenate([F[:,[0,1]],F[:,[1,2]],F[:,[2,0]]])
    unique,counts=np.unique(np.sort(edges,axis=1),axis=0,return_counts=True)
    if not np.all(counts==2):
        raise ValueError('Source has a non-manifold indexed edge; no export written')
    if len(np.unique(F))!=len(V):
        raise ValueError('Source contains unused vertices; no export written')
    lengths=np.linalg.norm(V[unique[:,0]]-V[unique[:,1]],axis=1)
    area=np.linalg.norm(np.cross(V[F[:,1]]-V[F[:,0]],V[F[:,2]]-V[F[:,0]]),axis=1)/2
    if lengths.min()<.001 or area.min()<1e-7 or len(F)>30000:
        raise ValueError('Source fails quantised edge/triangle limits; no export written')
    parent=list(range(len(V)))
    def root(i):
        while parent[i]!=i:
            parent[i]=parent[parent[i]]
            i=parent[i]
        return i
    for a,b in unique:
        parent[root(int(b))]=root(int(a))
    if len({root(i) for i in range(len(V))})!=1:
        raise ValueError('Source is not one connected skin; no export written')


def authoring_previews(obj,doc,directory):
    """Debug the actual exported geometry, with a conspicuous stage-two label."""
    import bpy
    from mathutils import Vector
    directory.mkdir(parents=True,exist_ok=True)
    # A fresh unrigged rest mesh ensures the debugging image contains the
    # exported positions, not Blender's active shape-key editing state.
    obj.hide_render=True
    p=doc.primitives[0]
    obj=mesh_object('exported_rest_preview',p.positions,p.indices)
    for polygon in obj.data.polygons:
        polygon.use_smooth=True
    mat = bpy.data.materials.new('skin_preview')
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get('Principled BSDF')
    texture_path=directory/'skin-study.png'
    texture_path.write_bytes(doc.materials[p.material]['baseColorTexture'])
    texture=mat.node_tree.nodes.new('ShaderNodeTexImage')
    texture.image=bpy.data.images.load(str(texture_path))
    mat.node_tree.links.new(texture.outputs['Color'],bsdf.inputs['Base Color'])
    uv=obj.data.uv_layers.new(name='study_uv')
    for loop in obj.data.loops:
        u,v=p.texcoords[loop.vertex_index]
        uv.data[loop.index].uv=(u,1-v)
    bsdf.inputs['Roughness'].default_value = .68
    bsdf.inputs['Subsurface Weight'].default_value = .06
    obj.data.materials.clear()
    obj.data.materials.append(mat)
    bpy.ops.mesh.primitive_plane_add(size=200)
    floor = bpy.context.object
    floor.name = 'authoring_floor'
    floor.location.z = -.002
    fm = bpy.data.materials.new('authoring_floor_material')
    fm.diffuse_color = (.065,.068,.07,1)
    floor.data.materials.append(fm)
    scene = bpy.context.scene
    scene.render.engine = 'CYCLES'
    scene.cycles.samples = 24
    scene.cycles.use_denoising = True
    scene.world = bpy.data.worlds.new('authoring_world')
    scene.world.use_nodes = True
    scene.world.node_tree.nodes['Background'].inputs[0].default_value = (.12,.14,.17,1)
    scene.world.node_tree.nodes['Background'].inputs[1].default_value = .45
    for name,pos,power,size,color in [('key',(-3,-4,5),500,3,(1,.84,.66)),
                                      ('fill',(3,-2,3),180,3,(.70,.81,1)),
                                      ('rim',(1,3,4),600,2,(1,.9,.74))]:
        data = bpy.data.lights.new(name,'AREA')
        data.energy,data.shape,data.size,data.color = power,'DISK',size,color
        light = bpy.data.objects.new(name,data)
        scene.collection.objects.link(light)
        light.location = pos
        light.rotation_euler = (Vector((0,0,1))-light.location).to_track_quat('-Z','Y').to_euler()
    cam_data = bpy.data.cameras.new('authoring_camera')
    cam = bpy.data.objects.new('authoring_camera',cam_data)
    scene.collection.objects.link(cam)
    scene.camera = cam
    cam_data.type = 'ORTHO'
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = 'PNG'
    scene.view_settings.view_transform = 'AgX'
    scene.render.resolution_x,scene.render.resolution_y = 800,960
    scene.render.use_stamp=True
    scene.render.use_stamp_note=True
    scene.render.stamp_note_text='AUTHORING STUDY - NOT IN-GAME OR ART APPROVED'
    scene.render.use_stamp_time=False
    scene.render.use_stamp_date=False
    scene.render.use_stamp_frame=False
    scene.render.use_stamp_render_time=False
    scene.render.use_stamp_camera=False
    scene.render.use_stamp_filename=False
    scene.render.stamp_font_size=16
    for name,yaw,centre,scale in [('front',0,.95,2.0),('rear',160,.95,2.0),('face',15,1.67,.34)]:
        theta = math.radians(yaw)
        cam.location = (math.sin(theta)*4,-math.cos(theta)*4,centre+.12)
        cam.rotation_euler = (Vector((0,0,centre))-cam.location).to_track_quat('-Z','Y').to_euler()
        cam_data.ortho_scale = scale
        scene.render.filepath = str(directory/(name+'.png'))
        bpy.ops.render.render(write_still=True)


def main():
    import bpy
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out',type=Path,default=REPO/'assets/character/sources/base_body.source.glb')
    parser.add_argument('--preview-dir',type=Path)
    args = parser.parse_args(sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else [])
    bpy.ops.wm.read_factory_settings(use_empty=True)
    obj = union_skin(anatomy())
    doc = rig_and_export(obj,args.out.resolve())
    if args.preview_dir:
        authoring_previews(obj,doc,args.preview_dir.resolve())


if __name__=='__main__':
    main()
