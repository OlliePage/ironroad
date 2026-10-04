"""Reference-driven identity shaping, before any independent muscle growth."""
import numpy as np


def _sculpt_face(p, data):
    """Shape facial planes before the shared orbital-height adjustment.

    Distances are metres. Broad bone planes carry the likeness; the much
    smaller lid and fold terms describe transitions in the existing topology.
    """
    x, y, z = p.copy().T
    ax = abs(x)
    side = np.sign(x)
    eye_z = float(p[data['group:helper-l-eye'], 2].mean())
    eye_x = abs(float(p[data['group:helper-l-eye'], 0].mean()))
    face = data['group:body'].astype(float)
    for name in ('ears', 'helper-l-eye', 'helper-r-eye'):
        face[data['group:'+name]] = 0
    face *= np.clip((-y-.035)/.06, 0, 1)
    face *= np.clip((z-1.55)/.015, 0, 1)*np.clip((1.755-z)/.015, 0, 1)

    # The inner brow is lower than the lateral arch. Separate the orbital
    # ridge from its upper-lid fold instead of swelling the entire eye socket.
    brow_z = eye_z+.010+.006*np.exp(-((ax-.036)/.018)**2)
    brow = np.exp(-((ax-.029)/.026)**4-((z-brow_z)/.0085)**2)*face
    p[:, 1] -= .0060*brow
    glabella = np.exp(-(x/.014)**4-((z-eye_z-.014)/.020)**2)*face
    p[:, 1] -= .0025*glabella
    corrugator = np.exp(-((ax-.0065)/.0038)**2-((z-eye_z-.027)/.017)**4)*face
    furrow = np.exp(-(x/.0032)**2-((z-eye_z-.029)/.019)**4)*face
    p[:, 1] += .00055*furrow-.00075*corrugator
    medial = np.exp(-((ax-.016)/.010)**2-((z-eye_z-.012)/.009)**2)*face
    p[:, 2] -= .0007*medial

    # Give the dorsum a continuous, wider wedge into the brow, with a distinct
    # projecting tip. Avoid carrying the nose change into the upper lip.
    # A narrow dorsal ridge blending into wider sidewalls reads as a wedge in
    # profile, rather than a broad flat strip carried from root to nose tip.
    bridge = np.exp(-(x/.013)**2-((z-1.672)/.026)**4)*face
    p[:, 1] -= .0085*bridge
    sidewall = np.exp(-((ax-.010)/.008)**2-((z-1.674)/.023)**4)*face
    p[:, 0] += side*.0012*sidewall
    nose = np.exp(-((z-1.642)/.013)**4)*np.clip((-y-.135)/.035, 0, 1)*face
    p[:, 0] *= 1+.10*nose
    tip = np.exp(-(x/.014)**4-((z-1.649)/.010)**2)*np.clip((-y-.145)/.025, 0, 1)*face
    p[:, 1] -= .0038*tip
    p[:, 2] -= .0008*tip

    # Raised zygomatic planes and a recessed lower cheek break the smooth oval
    # without adding separate lumps along the beard line.
    cheek = np.exp(-((ax-.053)/.023)**4-((z-1.664)/.017)**2)*face
    p[:, 1] -= .0048*cheek
    p[:, 0] += side*.0018*cheek
    hollow = np.exp(-((ax-.048)/.018)**4-((z-1.635)/.018)**2)*face
    p[:, 1] += .0032*hollow
    p[:, 0] -= side*.0008*hollow
    temple = np.exp(-((ax-.069)/.015)**4-((z-1.710)/.026)**2)*face
    p[:, 0] -= side*.0014*temple

    # Place the mandibular angle around the side/back of the jaw, not only on
    # its frontal outline. The former front-only mask missed the gonial plane.
    jaw_surface = (data['group:body'] & ~data['group:ears']
                   & ~data['group:helper-l-eye'] & ~data['group:helper-r-eye'])
    jaw = np.exp(-((ax-.057)/.021)**4-((z-1.602)/.020)**2
                 -((y+.058)/.056)**4)*jaw_surface
    jaw *= np.clip((z-1.55)/.015, 0, 1)
    p[:, 0] += side*.0036*jaw
    p[:, 1] -= .0015*jaw
    chin = np.exp(-(x/.033)**4-((z-1.580)/.018)**2)*face
    p[:, 1] -= .0058*chin
    chin_side = np.exp(-((ax-.024)/.013)**2-((z-1.583)/.016)**2)*face
    p[:, 0] += side*.0009*chin_side
    lip_chin_fold = np.exp(-(x/.025)**4-((z-1.601)/.0055)**2)*face
    p[:, 1] += .0012*lip_chin_fold

    # The lid follows an arch over each eye; taper at the canthi so neither
    # corner acquires the former constant-height horizontal fold.
    lid = np.exp(-((ax-eye_x)/.017)**4)*np.clip((-y-.137)/.010, 0, 1)*face
    lid_u = np.clip(((ax-eye_x)/.017)**2, 0, 1)
    upper_z = eye_z+.002+.0015*(1-lid_u)
    upper = np.exp(-((z-upper_z)/.0038)**2)*lid*(1-.35*lid_u)
    p[:, 2] += .0018*upper
    p[:, 1] -= .0018*upper
    crease = np.exp(-((z-upper_z-.0048)/.0025)**2)*lid
    p[:, 1] += .0010*crease
    lower = np.exp(-((z-eye_z+.0055)/.0032)**2)*lid
    p[:, 2] -= .0004*lower


def _rebalance_orbital_height(p, data):
    """Shorten the visible forehead without changing crown or body height.

    The full eye shells and surrounding orbital band translate together by
    8.5 mm. Smooth, disjoint ramps reconnect that band to the unmoved nasal tip
    and crown. The side/rear skull and ears stay in their original positions.
    """
    y, z = p[:, 1].copy(), p[:, 2].copy()
    lower = np.clip((z-1.653)/.014, 0, 1)
    upper = np.clip((1.8-z)/.083, 0, 1)
    front = np.clip((-y-.075)/.030, 0, 1)
    lower = lower*lower*(3-2*lower)
    upper = upper*upper*(3-2*upper)
    front = front*front*(3-2*front)
    displacement = .0085*lower*upper*front
    # Support is fixed to the source head, so grown shoulders cannot enter this
    # identity adjustment merely by expanding into the same height interval.
    displacement *= np.asarray(data['coords'])[:, 2] > 1.55
    displacement[data['group:ears']] = 0
    for name in ('helper-l-eye', 'helper-r-eye'):
        displacement[data['group:'+name]] = .0085
    p[:, 2] += displacement


def refine(coords, data):
    p = np.asarray(coords, dtype=float).copy()
    p[:, 2] = np.interp(p[:, 2], [0,.45,.95,1.14,1.3142,1.48,1.55,1.8],
                       [0,.50,1.00,1.17,1.36,1.49,1.55,1.8])
    leg_shift = np.interp(p[:,2], [0,.1,.2,.4,.55,.7,.9,1.0],
                          [-.020,-.020,-.025,-.035,-.030,-.020,0,0])
    p[:,0] += np.sign(p[:,0])*leg_shift*(abs(p[:,0])<.25)
    x,y,z = p.copy().T
    front = np.clip((-y-.04)/.07,0,1)
    _sculpt_face(p, data)
    _rebalance_orbital_height(p, data)
    # Bring the whole arm inward around the shoulder; do not shorten the arm.
    if 'skin_weights' in data:
        bones = list(data['bone_names'])
        ids = [i for i,b in enumerate(bones) if str(b).startswith(
            ('shoulder01','upperarm','lowerarm','wrist','finger','metacarpal'))]
        arm = data['skin_weights'][:,ids].sum(1)
    else:
        arm = np.clip((abs(x)-.16)/.07,0,1)*np.clip((z-.74)/.10,0,1)*np.clip((1.52-z)/.09,0,1)
    angle = np.radians(6)
    side = np.sign(x)
    dx,dz = x-side*.205,z-1.455
    moved_x = side*.205+np.cos(angle)*dx+side*np.sin(angle)*dz-side*.012
    moved_z = 1.455-side*np.sin(angle)*dx+np.cos(angle)*dz
    p[:,0] += arm*(moved_x-x)
    p[:,2] += arm*(moved_z-z)
    torso = (1-arm)*np.clip((1.53-z)/.04,0,1)*np.clip((z-1.02)/.08,0,1)
    p[:,0] *= 1+.035*np.exp(-((z-1.16)/.10)**4)*torso
    p[:,1] -= .005*np.exp(-(x/.09)**4-((z-1.145)/.065)**4)*front*torso
    clavicle_z = 1.455-.12*abs(x)
    p[:,1] -= .0018*np.exp(-((z-clavicle_z)/.006)**2)*front*torso
    pec = np.exp(-((abs(x)-.085)/.06)**4-((z-1.308)/.012)**2)*front*torso
    p[:,1] += .0018*pec
    leg = np.exp(-((abs(x)-.11)/.065)**4)
    knee = np.exp(-((z-.58)/.028)**4)*leg*np.clip((-y-.008)/.06,0,1)
    p[:,1] -= .003*knee
    calf = np.exp(-((z-.36)/.105)**4)*leg
    p[:,1] += .0035*calf*np.clip((y+.04)/.08,0,1)
    from reference_body_sculpt import apply_body_sculpt
    return apply_body_sculpt(p, data)


def projection_points(coords, data):
    """Keep the accepted v1 UV layout attached while the actual mesh is sculpted."""
    p=np.asarray(coords,dtype=float).copy()
    # Match the reference's longer leg and raised chest landmarks smoothly.
    p[:,2]=np.interp(p[:,2],[0,.45,.95,1.14,1.3142,1.48,1.55,1.8],
                     [0,.50,1.00,1.17,1.36,1.49,1.55,1.8])
    # Bring the knees below the hips; keep the grounded, slightly wider feet.
    leg_shift=np.interp(p[:,2],[0,.1,.2,.4,.55,.7,.9,1.0],
                        [-.020,-.020,-.025,-.035,-.030,-.020,0,0])
    p[:,0]+=np.sign(p[:,0])*leg_shift*(abs(p[:,0])<.25)
    x,y,z=p.T
    front=np.clip((-y-.04)/.07,0,1)
    eye_z=float(p[data['group:helper-l-eye'],2].mean())
    brow=np.exp(-((abs(x)-.032)/.023)**4-((z-eye_z-.014)/.012)**2)*front
    p[:,1]-=.0065*brow
    bridge=np.exp(-(x/.012)**4-((z-eye_z+.032)/.032)**4)*front
    p[:,1]-=.004*bridge
    jaw=np.exp(-((z-1.58)/.036)**4)*front
    p[:,0]*=1+.025*jaw
    chin=np.exp(-(x/.038)**4-((z-1.58)/.018)**2)*front
    p[:,1]-=.004*chin
    cheek=np.exp(-((abs(x)-.054)/.019)**4-((z-1.653)/.024)**2)*front
    p[:,1]-=.0025*cheek
    return p
