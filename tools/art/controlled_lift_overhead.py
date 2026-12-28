"""Five final layered exercise drawings; source authoring only, no file I/O.

The accepted recurring man's head/torso and straight-arm vocabulary are reused
through the shared component boundary. All load paths, catches, feet and working
muscle overlays are authored here. Numeric records are review aids, not visual
or exercise acceptance. The batch owner controls rendering and publication.
"""
from __future__ import annotations

import math

import controlled_lift_components as C
import controlled_lift_art as core


def _p(d, name, pts, colour, group="anatomy", clip=None):
    C.poly(d, name, pts, colour, group, clip)


def _clip_existing(d, clip_name, outline):
    """Clip a visible anatomical overlay to its actual final skin silhouette."""
    source = next(p for p in d.polygons if p["name"] == outline)
    d.clip(clip_name, source["points"])
    return clip_name


def _strip(d, name, a, b, width, *, clip, region="quadriceps"):
    """Local front-muscle plane, leaving tan side/back flesh visible."""
    dx, dy = b[0]-a[0], b[1]-a[1]
    length = math.hypot(dx, dy)
    vx, vy = -dy/length, dx/length

    def points(values):
        return [(a[0]+t*dx+w*vx, a[1]+t*dy+w*vy) for t,w in values]
    _p(d, name+"-shadow", points([(.13,-width*.53),(.28,-width*.64),
       (.55,-width*.50),(.80,-width*.22),(.86,width*.04),
       (.68,width*.25),(.40,width*.33),(.21,width*.18)]),
       "red_shadow", "muscle-mask", clip)
    _p(d, name, points([(.17,-width*.40),(.30,-width*.49),
       (.53,-width*.35),(.75,-width*.15),(.77,width*.04),
       (.58,width*.17),(.34,width*.23),(.21,width*.10)]),
       "red", "muscle-mask", clip)
    _p(d, name+"-light", points([(.22,-width*.32),(.32,-width*.38),
       (.49,-width*.26),(.63,-width*.12),(.57,width*.02),
       (.38,width*.11),(.25,width*.04)]), "red_light", "muscle-mask", clip)
    return {"name": name, "region": region, "clip": clip}


def _shorts(d, center, *, glute=True, covered_overlay=True):
    """Charcoal shorts; covered muscle overlays only where the brief permits."""
    x,y = center
    if glute and not covered_overlay:
        # Pull/Jerk/Clean have no authority to colour charcoal clothing red.
        # Their small posterior hip crescent is exposed skin outside the
        # shorts' left edge. Clothing is painted later and remains all grey.
        exposed=[(x-16,y-4),(x-15,y-7),(x-13,y-8),(x-11,y-5),
                 (x-11,y+1),(x-13,y+4),(x-15,y+2)]
        _p(d,"glute-exposed-outline",exposed,"outline","exposed-glute")
        _p(d,"glute-exposed-skin",[(x-15,y-4),(x-14,y-6),(x-13,y-6),
           (x-12,y-4),(x-12,y+1),(x-13,y+2),(x-14,y+1)],"skin","exposed-glute")
        clip="glute-exposed-skin-clip"
        d.clip(clip,[(x-15,y-4),(x-14,y-6),(x-13,y-6),(x-12,y-4),
                    (x-12,y+1),(x-13,y+2),(x-14,y+1)])
        _p(d,"gluteus-exposed",[(x-14,y-4),(x-13,y-5),(x-12,y-3),
           (x-12,y),(x-13,y+1),(x-14,y)],"red","muscle-mask",clip)
        _p(d,"gluteus-exposed-light",[(x-14,y-3),(x-13,y-4),
           (x-13,y-1),(x-14,y)],"red_light","muscle-mask",clip)
    pts = [(x-10,y-9),(x-6,y-11),(x+4,y-11),(x+10,y-8),
           (x+11,y-2),(x+10,y+5),(x+5,y+8),(x,y+6),
           (x-4,y+8),(x-10,y+6),(x-12,y+1),(x-12,y-5)]
    _p(d,"shorts-outline",pts,"cloth_dark","clothing")
    _p(d,"shorts-body",[(x-9,y-7),(x-5,y-9),(x+3,y-9),(x+8,y-6),
       (x+9,y-1),(x+8,y+4),(x+4,y+6),(x,y+4),(x-4,y+6),
       (x-9,y+4),(x-10,y),(x-10,y-4)],"cloth","clothing")
    _p(d,"shorts-waist",[(x-8,y-8),(x-4,y-10),(x+3,y-9),(x+7,y-7),
       (x+5,y-6),(x,y-7),(x-5,y-6)],"cloth_light","clothing")
    _p(d,"shorts-near-fold",[(x-7,y-4),(x-4,y-6),(x-2,y-4),
       (x-2,y+2),(x-4,y+5),(x-6,y+4),(x-5,y)],"cloth_light","clothing")
    _p(d,"shorts-far-fold",[(x+4,y-5),(x+7,y-4),(x+7,y+1),
       (x+4,y+4),(x+2,y+3),(x+4,y)],"cloth_light","clothing")
    if glute and covered_overlay:
        clip = _clip_existing(d,"glute-short-clip","shorts-outline")
        _p(d,"gluteus-local-shadow",[(x-9,y-2),(x-7,y-3),(x-4,y-2),
           (x-3,y+1),(x-5,y+4),(x-8,y+3),(x-9,y+1)],
           "red_shadow","muscle-mask",clip)
        _p(d,"gluteus-local",[(x-8,y-1),(x-6,y-2),(x-4,y-1),
           (x-4,y+1),(x-6,y+3),(x-8,y+1)],"red","muscle-mask",clip)
        _p(d,"gluteus-local-light",[(x-7,y-1),(x-5,y-1),(x-5,y+1),
           (x-6,y+2)],"red_light","muscle-mask",clip)


def _leg(d, name, hip, knee, ankle, heel, toe, *, far=False, quad=True,
         straight=False, width=6.5):
    """Final thigh and tapered shin planes with an inspectable actual knee."""
    if straight:
        C.limb(d,name+"-extended",hip,ankle,width=width,far=far)
        # A shallow patellar plane locates the joint without flexing the axis.
        C.joint(d,name+"-patella",knee,far=far)
        clip = _clip_existing(d,name+"-thigh-clip",name+"-extended-outline")
    else:
        C.limb(d,name+"-thigh",hip,knee,width=width,far=far)
        C.limb(d,name+"-shin",knee,ankle,width=width*.69,far=far)
        C.joint(d,name+"-patella",knee,far=far)
        clip = _clip_existing(d,name+"-thigh-clip",name+"-thigh-outline")
    # The visible shin remains wholly tan. The quadriceps mask stops before
    # the patella and is clipped to the real thigh surface, not its bounding box.
    masks = [_strip(d,name+"-quadriceps",hip,knee,width,clip=clip)] if quad else []
    C.shoe(d,name+"-shoe",heel,toe,far=far)
    return {"hip":hip,"knee":knee,"ankle":ankle,"heel":heel,"toe":toe,
            "mask_regions":masks,"shin_colour":"natural tan"}


def _bar(d, y, *, left=15, right=113, radius=9, name="barbell"):
    """One external load: continuous shaft, collared sleeves, two faceted plates."""
    C.shaft(d,name+"-shaft",(left-7,y),(right+7,y),thickness=2)
    for side,x in (("left",left),("right",right)):
        C.plate(d,name+"-"+side+"-plate",(x,y),radius=radius)
        _p(d,name+"-"+side+"-rim-glint",[(x-3,y-radius+2),(x+1,y-radius+2),
           (x+4,y-radius+4),(x+4,y-radius+5),(x,y-radius+3),(x-3,y-radius+3)],
           "metal_light","equipment")
        collar = x+radius+2 if side == "left" else x-radius-2
        _p(d,name+"-"+side+"-collar",[(collar-1,y-3),(collar+1,y-3),
           (collar+1,y+3),(collar-1,y+3)],"metal","equipment")
        _p(d,name+"-"+side+"-collar-edge",[(collar-1,y-2),(collar,y-2),
           (collar,y+2),(collar-1,y+2)],"metal_light","equipment")
    return {"shaft":[[left-7,y],[right+7,y]],"plates":[[left,y],[right,y]],
            "plate_radius":radius,"plane":"external, anterior to body"}


def _deltoid(d,name,shoulder,wrist):
    """Only the proximal shoulder cap is red; upper arm below stays tan."""
    sx,sy=shoulder; dx=wrist[0]-sx;dy=wrist[1]-sy
    length=math.hypot(dx,dy);vx,vy=-dy/length,dx/length
    def points(values):return [(sx+t*dx+w*vx,sy+t*dy+w*vy) for t,w in values]
    clip = _clip_existing(d,name+"-deltoid-clip",name+"-outline")
    _p(d,name+"-deltoid-shadow",points([(-.02,-3),(.03,-5),(.11,-5),
       (.17,-3),(.17,2),(.11,4),(.02,3),(-.03,1)]),
       "red_shadow","muscle-mask",clip)
    _p(d,name+"-deltoid",points([(.01,-2),(.06,-4),(.11,-4),
       (.14,-2),(.12,1),(.07,2),(.02,1)]),"red","muscle-mask",clip)
    _p(d,name+"-deltoid-light",points([(.04,-2),(.07,-3),(.10,-2),
       (.10,0),(.06,1)]),"red_light","muscle-mask",clip)


def _traps(d,origin,*,raised=False):
    x,y=origin
    if raised:
        # Raised shoulder contours meet the neck just below the earlobes,
        # expressing a shrug in the silhouette as well as the muscle colour.
        _p(d,"shrug-shoulder-outline",[(x-15,y-2),(x-11,y-6),(x-6,y-7),
           (x-1,y-4),(x+3,y-4),(x+8,y-7),(x+13,y-4),(x+16,y+1),
           (x+11,y+7),(x-9,y+7)],"outline")
        _p(d,"shrug-shoulder-skin",[(x-13,y-1),(x-10,y-4),(x-6,y-5),
           (x-1,y-2),(x+4,y-2),(x+8,y-5),(x+11,y-3),(x+14,y+1),
           (x+10,y+5),(x-8,y+5)],"skin")
        _p(d,"shrug-near-trapezius",[(x-10,y-3),(x-6,y-5),(x-2,y-2),
           (x-1,y+1),(x-6,y+2),(x-10,y)],"red","muscle-mask")
        _p(d,"shrug-near-trapezius-light",[(x-8,y-3),(x-6,y-4),
           (x-3,y-2),(x-4,y),(x-7,y)],"red_light","muscle-mask")
        _p(d,"shrug-far-trapezius",[(x+5,y-2),(x+8,y-5),(x+10,y-3),
           (x+11,y),(x+7,y+1)],"red","muscle-mask")
    else:
        _p(d,"near-upper-trapezius",[(x-1,y-5),(x-4,y-4),(x-7,y-1),
           (x-4,y),(x,y-2)],"red","muscle-mask")
        _p(d,"near-upper-trapezius-light",[(x-2,y-4),(x-4,y-3),
           (x-5,y-1),(x-2,y-2)],"red_light","muscle-mask")
        _p(d,"far-upper-trapezius",[(x+6,y-6),(x+9,y-4),
           (x+11,y-2),(x+8,y-2),(x+6,y-4)],"red","muscle-mask")


def _straight_arm(d,name,shoulder,wrist,*,far=False,deltoid=False):
    chain=core.arm(d,name,shoulder,wrist,far=far)
    if deltoid:_deltoid(d,name,shoulder,wrist)
    return {"shoulder":chain[0],"elbow":chain[1],"wrist":chain[2],
            "elbow_state":"fully extended; collinear load chain"}


def _record(d,phase,origin,arms,legs,bar,*,allowed,must,contacts,extra=None):
    record={"name":d.name,"canvas":[128,128],"export":[64,64],
      "phase":phase,"body_origin":origin,"arms":arms,"legs":legs,"barbell":bar,
      "contacts":contacts,"allowed_red_regions":allowed,
      "red_forbidden_regions":["chest","abdomen","forearms","hands","shins","calves"],
      "mechanical_requirements":must,
      "mask_names":[p["name"] for p in d.polygons if p["group"]=="muscle-mask"],
      "polygons":d.polygons,
      "acceptance":"UNREVIEWED FINAL SOURCE; actual 64px independent acceptance required"}
    if "deltoids" not in allowed:record["red_forbidden_regions"].append("deltoids")
    if extra:record.update(extra)
    return d,record


def clean_pull():
    d=C.Drawing("clean-pull");origin=(55,37)
    legs={
      "far":_leg(d,"far-leg",(62,72),(65,91),(68,110),(63,110),(79,118),
                 far=True,straight=True,width=6),
      "near":_leg(d,"near-leg",(51,73),(50,92),(49,111),(44,110),(61,118),
                  straight=True,width=7),
    }
    # Arms hang from a raised shoulder girdle, never curl the upper-thigh load.
    far=_straight_arm(d,"far-arm",(66,34),(83,73),far=True)
    C.body(d,origin)
    _shorts(d,(56,72),covered_overlay=False)
    _traps(d,origin,raised=True)
    near=_straight_arm(d,"near-arm",(44,35),(36,73))
    bar=_bar(d,79,left=18,right=110,radius=9)
    C.grip(d,"far-hand",(83,73),angle=180)
    C.grip(d,"near-hand",(36,73),angle=180)
    return _record(d,"terminal triple extension and shrug",origin,
      {"near":near,"far":far},legs,bar,
      allowed=["quadriceps","gluteus-maximus","upper-trapezius"],
      must=["both straight arms down","bar anterior to upper thighs",
            "both heels raised above forefoot support","hips and knees extended",
            "raised shoulder silhouette; short neck; lower legs tan"],
      contacts=[{"part":"near-hand","support":"shaft","at":[36,79]},
                {"part":"far-hand","support":"shaft","at":[83,79]},
                {"part":"near-forefoot","support":"implied ground","at":[60,121]},
                {"part":"far-forefoot","support":"implied ground","at":[78,121]}],
      extra={"heel_rise_source_px":{"near":8,"far":8},
             "bar_phase":"upper thigh; external foreground layer",
             "glute_highlight_surface":"exposed skin only; shorts entirely charcoal"})


def clean_and_jerk():
    d=C.Drawing("clean-and-jerk");origin=(56,43)
    legs={
      "rear":_leg(d,"rear-leg",(50,77),(31,93),(23,109),(15,108),(28,116),
                  far=True,width=6.5),
      "front":_leg(d,"front-leg",(57,78),(81,95),(85,112),(82,116),(100,116),
                   width=7),
    }
    far=_straight_arm(d,"far-arm",(65,45),(86,16),far=True,deltoid=True)
    C.body(d,origin)
    _shorts(d,(55,78),covered_overlay=False)
    near=_straight_arm(d,"near-arm",(47,46),(39,16),deltoid=True)
    bar=_bar(d,10,left=15,right=113,radius=8)
    C.grip(d,"far-hand",(86,16))
    C.grip(d,"near-hand",(39,16))
    return _record(d,"split jerk locked receiving position",origin,
      {"near":near,"far":far},legs,bar,
      allowed=["deltoids","quadriceps","gluteus-maximus"],
      must=["two straight shoulder-elbow-wrist chains","front foot flat",
            "long split; front knee flexed; front shin near vertical",
            "rear knee soft; rear heel raised","bar clear above head",
            "no red below either knee; chest and upper trapezius tan"],
      contacts=[{"part":"near-hand","support":"shaft","at":[39,10]},
                {"part":"far-hand","support":"shaft","at":[86,10]},
                {"part":"front-sole","support":"implied ground","at":[91,119]},
                {"part":"rear-forefoot","support":"implied ground","at":[26,119]}],
      extra={"rear_heel_rise_source_px":8,"front_heel_toe_y":[116,116],
             "bar_bottom_y":12,"head_top_y":24,
             "glute_highlight_surface":"exposed skin only; shorts entirely charcoal"})


def hang_snatch():
    d=C.Drawing("hang-snatch");origin=(54,46)
    legs={
      "far":_leg(d,"far-leg",(61,81),(77,98),(78,113),(74,116),(91,116),
                 far=True,width=6.5),
      "near":_leg(d,"near-leg",(51,81),(39,98),(39,113),(34,116),(51,116),
                  width=7),
    }
    far=_straight_arm(d,"far-arm",(65,46),(96,16),far=True,deltoid=True)
    C.body(d,origin)
    _shorts(d,(55,82))
    _traps(d,origin)
    near=_straight_arm(d,"near-arm",(47,48),(28,16),deltoid=True)
    bar=_bar(d,10,left=12,right=116,radius=8)
    C.grip(d,"far-hand",(96,16))
    C.grip(d,"near-hand",(28,16))
    return _record(d,"wide-grip partial squat overhead catch",origin,
      {"near":near,"far":far},legs,bar,
      allowed=["quadriceps","gluteus-maximus","deltoids","upper-trapezius"],
      must=["two fully extended elbows","wide snatch grip",
            "hips above knees; flexed knees","both complete shoes flat on one plane",
            "visible black bar-head gap","only local deltoid caps red; arms otherwise tan"],
      contacts=[{"part":"near-hand","support":"shaft","at":[28,10]},
                {"part":"far-hand","support":"shaft","at":[96,10]},
                {"part":"near-sole","support":"implied ground","at":[43,119]},
                {"part":"far-sole","support":"implied ground","at":[82,119]}],
      extra={"hip_y":[81,81],"knee_y":[98,98],"bar_bottom_y":12,
             "head_top_y":27,"flat_shoe_heel_toe_y":[116,116],
             "glute_highlight_surface":"small local overlay on mostly charcoal shorts"})


def _rack_arm(d,name,shoulder,elbow,wrist,*,far=False):
    """High forward elbow, folded forearm returning to light fingertip support."""
    C.limb(d,name+"-upper",shoulder,elbow,width=6.5,far=far)
    C.limb(d,name+"-forearm",elbow,wrist,width=4.2,far=far)
    C.joint(d,name+"-elbow",elbow,far=far)
    # Elbow ridge and long triceps plane articulate its real direction.
    ex,ey=elbow
    _p(d,name+"-elbow-plane",[(ex-2,ey-1),(ex+1,ey-2),(ex+3,ey),
       (ex+1,ey+2),(ex-1,ey+1)],"far_light" if far else "skin_light",name)
    return {"shoulder":shoulder,"elbow":elbow,"wrist":wrist,
            "elbow_state":"high and forward of anterior shoulder shelf"}


def _rack_fingers(d,name,wrist,bar_y,*,far=False):
    """Open front-rack fingers: wrist below shaft; fingertips hook underneath.

    Unlike a palm-borne press grip, the small fingers do not carry the bar away
    from the shoulders. The separately recorded deltoid shelf bears the load.
    """
    x,y=wrist
    _p(d,name+"-outline",[(x-3,y+1),(x-4,y-2),(x-3,bar_y+2),
       (x-2,bar_y),(x-1,bar_y-1),(x,bar_y),(x+1,bar_y-1),
       (x+3,bar_y),(x+4,bar_y+2),(x+3,bar_y+4),(x+2,y-1),(x+2,y+2)],
       "outline",name)
    _p(d,name+"-palm",[(x-2,y),(x-2,y-3),(x-1,bar_y+3),
       (x+2,bar_y+3),(x+2,y-1),(x+1,y+1)],"far_skin" if far else "skin",name)
    _p(d,name+"-hook-one",[(x-2,bar_y+3),(x-2,bar_y+1),
       (x-1,bar_y),(x,bar_y+1),(x,bar_y+3)],"skin_light",name)
    _p(d,name+"-hook-two",[(x+1,bar_y+3),(x+1,bar_y+1),
       (x+2,bar_y),(x+3,bar_y+1),(x+3,bar_y+3)],"skin",name)
    _p(d,name+"-finger-shadow",[(x-1,bar_y+3),(x+2,bar_y+3),
       (x+2,bar_y+4),(x-1,bar_y+5)],"skin_mid",name)


def _rack_catch(deep):
    name="clean" if deep else "hang-clean"
    d=C.Drawing(name)
    oy=59 if deep else 40;origin=(54,oy);shift=oy-59
    def at(point):return (point[0],point[1]+shift)
    if deep:
        legs={
          "far":_leg(d,"far-leg",(62,94),(82,84),(83,112),(78,116),(96,116),
                     far=True,width=7),
          "near":_leg(d,"near-leg",(49,95),(32,85),(31,112),(26,116),(44,116),
                      width=7.5),
        }
    else:
        legs={
          "far":_leg(d,"far-leg",(62,75),(76,97),(78,113),(73,116),(91,116),
                     far=True,width=6.5),
          "near":_leg(d,"near-leg",(50,76),(39,97),(38,113),(33,116),(51,116),
                      width=7),
        }
    far=_rack_arm(d,"far-arm",at((65,61)),at((87,53)),at((76,63)),far=True)
    C.body(d,origin)
    _shorts(d,(55,95 if deep else 76),covered_overlay=not deep)
    _traps(d,origin)
    # Distinct deltoid shelves cradle the shaft in front of the neck. They
    # remain natural tan, since these two catches highlight traps/quads/glutes.
    for side,x,y in (("near",49,58+shift),("far",65,57+shift)):
        _p(d,side+"-rack-shelf-outline",[(x-5,y+3),(x-4,y),(x-1,y-2),
           (x+3,y-1),(x+5,y+2),(x+3,y+7),(x-2,y+8)],"outline",side+"-shoulder")
        _p(d,side+"-rack-shelf",[(x-3,y+3),(x-3,y+1),(x,y-1),
           (x+2,y),(x+3,y+3),(x+1,y+6),(x-2,y+6)],"skin",side+"-shoulder")
        _p(d,side+"-rack-shelf-light",[(x-2,y+1),(x,y),(x+2,y+1),
           (x+1,y+3),(x-2,y+4)],"skin_light",side+"-shoulder")
    near=_rack_arm(d,"near-arm",at((46,63)),at((82,57)),at((62,65)))
    bar=_bar(d,59+shift,left=21,right=107,radius=8)
    _rack_fingers(d,"far-hand",at((76,63)),59+shift,far=True)
    _rack_fingers(d,"near-hand",at((62,65)),59+shift)
    return _record(d,"deep front-squat catch" if deep else "quarter-squat front-rack catch",
      origin,{"near":near,"far":far},legs,bar,
      allowed=["quadriceps","gluteus-maximus","upper-trapezius"],
      must=["shaft borne on anterior shoulder shelf, not suspended by hands",
            "high forward elbows; fingertips underneath shaft",
            "both soles flat; no split stance","bar clear of head; plates beyond elbows",
            "hips below knees" if deep else "hips above knees in quarter catch"],
      contacts=[{"part":"near-anterior-deltoid","support":"shaft","at":[49,59+shift]},
                {"part":"far-anterior-deltoid","support":"shaft","at":[65,59+shift]},
                {"part":"near-fingertips","support":"underside of shaft","at":[62,61+shift]},
                {"part":"far-fingertips","support":"underside of shaft","at":[76,61+shift]},
                {"part":"near-sole","support":"implied ground","at":[35 if deep else 42,119]},
                {"part":"far-sole","support":"implied ground","at":[87 if deep else 82,119]}],
      extra={"load_support":"two visible front-deltoid shelves; fingers guide only",
             "hip_y":[legs["near"]["hip"][1],legs["far"]["hip"][1]],
             "knee_y":[legs["near"]["knee"][1],legs["far"]["knee"][1]],
             "head_bottom_y":oy-5,"bar_y":59+shift,
             "elbow_forward_x":[82,87],"shoulder_x":[46,65],
             "glute_highlight_surface":("exposed skin only; shorts entirely charcoal" if deep
                                        else "small local overlay on mostly charcoal shorts")})


def variants() -> list[tuple[C.Drawing,dict]]:
    """Return five complete drawings without opening files or allocating paths."""
    return [clean_pull(),clean_and_jerk(),hang_snatch(),_rack_catch(True),_rack_catch(False)]
