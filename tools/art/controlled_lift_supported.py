"""Final supported-lift contours; pure drawing data, no I/O or renderer.

The support surfaces, silhouettes and working-muscle overlays are authored on
the same 128-pixel grid.  The ledger describes intent; raster review decides
whether those contacts and endpoints are actually legible at 64 pixels.
"""
import controlled_lift_components as C


def p(d, name, points, colour, group="anatomy", clip=None):
    C.poly(d, name, points, colour, group, clip)


def bench(d):
    p(d, "bench-rear-foot", [(17,114),(31,114),(33,117),(16,117)],
      "metal_dark", "equipment")
    p(d, "bench-front-foot", [(60,114),(74,114),(77,117),(60,117)],
      "metal_dark", "equipment")
    p(d, "bench-rear-leg", [(23,86),(28,86),(28,115),(23,115)],
      "metal", "equipment")
    p(d, "bench-rear-edge", [(24,88),(25,88),(25,114),(24,114)],
      "metal_light", "equipment")
    p(d, "bench-front-leg", [(65,86),(70,86),(70,115),(65,115)],
      "metal", "equipment")
    p(d, "bench-brace", [(26,106),(67,106),(67,110),(26,110)],
      "metal_dark", "equipment")
    p(d, "bench-seat-outline", [(15,83),(70,83),(75,86),(75,91),
      (15,91)], "cloth_dark", "equipment")
    p(d, "bench-seat", [(17,84),(69,84),(72,86),(17,87)],
      "cloth_light", "equipment")
    p(d, "bench-seat-front", [(17,87),(73,87),(73,89),(17,89)],
      "cloth", "equipment")


def seated_legs(d):
    # Each thigh presents a genuinely horizontal supporting upper surface.
    # The straight support boundary is intentionally not a rounded limb helper.
    p(d, "far-thigh-outline", [(44,69),(66,69),(81,69),(91,70),
      (95,73),(93,79),(85,81),(72,81),(54,80),(43,77)], "outline", "far-leg")
    p(d, "far-thigh", [(47,71),(66,71),(80,71),(90,72),(92,74),
      (90,77),(82,79),(68,78),(51,77)], "far_skin", "far-leg")
    p(d, "far-quad-light", [(55,72),(74,72),(88,73),(92,74),
      (87,76),(72,76),(57,75)], "far_light", "far-leg")
    p(d, "far-knee-plane", [(87,73),(92,73),(94,77),(92,81),
      (88,81),(86,77)], "far_skin", "far-leg")
    C.limb(d, "far-lower-leg", (91,78), (97,106), width=5, far=True)
    C.joint(d, "far-knee", (91,78), far=True)
    C.shoe(d, "far-shoe", (94,107), (110,109), far=True)

    p(d, "near-thigh-outline", [(38,77),(59,77),(73,77),(78,78),
      (82,82),(80,89),(73,92),(55,91),(39,87),(35,83)], "outline", "near-leg")
    p(d, "near-thigh", [(40,79),(60,79),(73,79),(77,80),(79,83),
      (76,88),(69,89),(55,88),(41,85)], "skin", "near-leg")
    p(d, "near-quad-upper-light", [(48,80),(63,80),(76,81),
      (79,82),(74,84),(59,84),(48,83)], "skin_light", "near-leg")
    p(d, "near-quad-inner-plane", [(43,84),(56,85),(72,86),
      (79,84),(79,87),(72,89),(55,87)], "skin_mid", "near-leg")
    C.limb(d, "near-lower-leg", (77,86), (79,114), width=6)
    C.joint(d, "near-knee", (77,86))
    p(d, "near-kneecap-light", [(75,82),(79,82),(81,85),(79,88),
      (76,87),(74,85)], "skin_light", "near-leg")
    C.shoe(d, "near-shoe", (76,115), (93,116))


def seated_shorts(d):
    p(d, "seated-shorts-outline", [(40,65),(51,66),(56,73),
      (53,79),(45,85),(36,85),(32,80),(33,72)], "cloth_dark", "clothing")
    p(d, "seated-shorts", [(40,68),(49,68),(53,73),(50,78),
      (43,82),(36,82),(35,78),(36,72)], "cloth", "clothing")
    p(d, "seated-shorts-waist", [(40,68),(49,68),(50,70),
      (43,71),(38,74),(36,73)], "cloth_light", "clothing")
    p(d, "seated-shorts-fold", [(42,74),(47,72),(48,74),
      (43,78),(38,79),(38,77)], "cloth_light", "clothing")


def supported_forearm(d, name, elbow, wrist, *, far, extension):
    """Muscular contour with a flat long lower boundary touching the thigh."""
    x,y=elbow;end=wrist[0]
    contour=[(x-2,y-2),(x+1,y-5),(x+6,y-5),(x+12,y-4),
             (end-5,y-2),(end,y-2),(end+1,y+2),(end-1,y+4),
             (x+2,y+4),(x-2,y+3)]
    d.clip(name+"-clip", contour)
    p(d,name+"-outline",contour,"outline",name)
    p(d,name+"-skin",[(x,y-2),(x+2,y-3),(x+7,y-3),
      (end-5,y),(end-1,y),(end,y+2),(x+2,y+3),(x,y+2)],
      "far_skin" if far else "skin",name)
    p(d,name+"-light",[(x+3,y-2),(x+8,y-2),(end-5,y),
      (end-4,y+1),(x+5,y+1)],"far_light" if far else "skin_light",name)
    p(d,name+"-underside",[(x+1,y+2),(end-2,y+2),(end-1,y+3),
      (x+3,y+3)],"far_shadow" if far else "skin_shadow",name)
    # Surface-specific red: extension is on the dorsal upper face; curl's
    # palm-facing flexor stripe occupies the exposed inner/lower face.
    if extension:
        mask=[(x+3,y-3),(x+8,y-3),(end-7,y-1),(end-5,y),
              (end-7,y+1),(x+5,y)]
        light=[(x+4,y-3),(x+8,y-2),(end-8,y-1),(x+6,y-1)]
    else:
        mask=[(x+3,y),(x+9,y),(end-6,y+1),(end-5,y+2),
              (end-7,y+3),(x+4,y+2)]
        light=[(x+4,y),(x+9,y+1),(end-8,y+1),(x+7,y+2)]
    p(d,name+"-working-muscle",mask,"red", "muscle-mask",name+"-clip")
    p(d,name+"-working-muscle-light",light,"red_light","muscle-mask",name+"-clip")


def wrist_hand(d, name, wrist, bar, *, extension, far=False):
    """A visibly raised hand axis; dorsal fingers and cupped palms differ."""
    x,y=wrist;bx,by=bar
    # Fixed supported wrist is below the shaft. The hand alone rotates upward.
    # Distinct actual hand silhouettes, rather than a shared column whose
    # grip is communicated by tiny colour changes. Extension projects a
    # knuckle ridge above the shaft; flexion cups a broad palm below it.
    if extension:
        contour=[(x-2,y+2),(x-3,y-2),(bx-5,by-1),(bx-4,by-5),
          (bx-2,by-6),(bx+2,by-6),(bx+5,by-3),(bx+5,by+2),
          (bx+3,by+4),(x+2,y+1)]
    else:
        contour=[(x-2,y+2),(x-4,y-1),(bx-5,by+3),(bx-4,by),
          (bx-2,by-2),(bx+2,by-2),(bx+5,by),(bx+5,by+3),
          (bx+2,by+6),(bx-1,by+5),(x+2,y+1)]
    p(d,name+"-outline",contour,"outline",name)
    base="far_skin" if far else "skin"
    light="far_light" if far else "skin_light"
    p(d,name+"-wrist",[(x-1,y+1),(x-1,y-2),(bx-3,by+3),
      (bx+2,by+3),(x+1,y)],base,name)
    if extension:
        p(d,name+"-dorsal-hand",[(bx-3,by+1),(bx-3,by-4),
          (bx-1,by-5),(bx+2,by-5),(bx+4,by-2),(bx+3,by+2)],base,name)
        p(d,name+"-knuckle-light",[(bx-2,by-4),(bx-1,by-5),
          (bx+2,by-5),(bx+3,by-3),(bx-2,by-3)],light,name)
        p(d,name+"-back-hand-tendons",[(bx-2,by-2),(bx,by-2),
          (bx+1,by+1),(bx-1,by+2)],"skin_mid",name)
    else:
        p(d,name+"-cupped-palm",[(bx-3,by+1),(bx-1,by-1),
          (bx+2,by-1),(bx+4,by+1),(bx+3,by+4),
          (bx+1,by+5),(bx-2,by+3)],light,name)
        p(d,name+"-palm-hollow",[(bx-1,by+1),(bx+2,by+1),
          (bx+2,by+3),(bx,by+4),(bx-2,by+2)],base,name)


def wrapped_fingers(d, name, bar, *, extension, far=False):
    bx,by=bar
    base="far_skin" if far else "skin"
    if extension:
        # Overhand: the back of the hand lies above the shaft, fingers close
        # down its visible front. Individual two-pixel fingers remain bounded.
        for n,dx in enumerate((-2,0,2)):
            p(d,f"{name}-finger-{n}",[(bx+dx,by-2),(bx+dx+1,by-2),
              (bx+dx+1,by+3),(bx+dx,by+4)],base,name)
        p(d,name+"-thumb",[(bx-4,by),(bx-2,by+1),
          (bx-2,by+3),(bx-4,by+2)],"skin_mid",name)
    else:
        # Underhand: the palm/finger bowl is below the shaft, with curled
        # fingertips returning over the top edge and thumb across its side.
        for n,dx in enumerate((-2,0,2)):
            p(d,f"{name}-finger-{n}",[(bx+dx,by),(bx+dx+1,by),
              (bx+dx+1,by+3),(bx+dx,by+4)],base,name)
            p(d,f"{name}-tip-{n}",[(bx+dx,by-1),(bx+dx+1,by-1),
              (bx+dx+1,by)],"skin_light",name)
        p(d,name+"-thumb",[(bx-4,by+1),(bx-2,by),
          (bx,by+2),(bx-1,by+4),(bx-3,by+3)],"skin_mid",name)


def wrist_variant(extension):
    name="seated-wrist-extension" if extension else "seated-wrist-curl"
    d=C.Drawing(name)
    bench(d)
    seated_legs(d)
    C.body(d,(57,42),angle=110,scale=.92)
    seated_shorts(d)
    # The far arm is behind the near arm and begins at its own shoulder.
    C.limb(d,"far-upper-arm",(64,41),(67,67),width=5,far=True)
    C.joint(d,"far-elbow",(67,67),far=True)
    supported_forearm(d,"far-supported-forearm",(67,67),(100,67),
                      far=True,extension=extension)
    C.limb(d,"near-upper-arm",(56,46),(58,74),width=6)
    C.joint(d,"near-elbow",(58,74))
    supported_forearm(d,"near-supported-forearm",(58,74),(88,74),
                      far=False,extension=extension)
    near=(90,65);far=(102,58)
    wrist_hand(d,"far-hand",(100,67),far,extension=extension,far=True)
    wrist_hand(d,"near-hand",(88,74),near,extension=extension)
    # A single small shaft links the two grips; tiny end weights are outside
    # the hands and never cover the proximal/middle forearm support boundary.
    C.shaft(d,"small-barbell",(82,70),(112,52),thickness=1.4)
    C.plate(d,"near-small-weight",(82,70),radius=3)
    C.plate(d,"far-small-weight",(112,52),radius=3)
    wrapped_fingers(d,"far-hand",far,extension=extension,far=True)
    wrapped_fingers(d,"near-hand",near,extension=extension)
    meta={"name":name,"phase":"top dorsal wrist extension" if extension else "top palm-side wrist flexion",
      "view":"side-biased three-quarter, seated forward lean",
      "shoulders":{"near":[56,46],"far":[64,41]},
      "elbows":{"near":[58,74],"far":[67,67]},
      "wrists":{"near":[88,74],"far":[100,67]},
      "grips":{"near":list(near),"far":list(far)},
      "knees":{"near":[77,86],"far":[91,78]},
      "visibleKneeRightmost":{"near":82,"far":95},
      "wristClearanceBeyondVisibleKnee128px":{"near":6,"far":5},
      "support":{"nearForearmLowerBoundary":[[60,78],[87,78]],
        "nearThighUpperBoundary":[[59,77],[73,77],[78,78]],
        "farForearmLowerBoundary":[[69,71],[99,71]],
        "farThighUpperBoundary":[[66,69],[81,69],[91,70]],
        "required":"Both elbows and long proximal/mid forearms contact their own thigh; wrists project beyond knees; no elbow curl"},
      "grip":"closed overhand, palms down" if extension else "closed underhand, palms up",
      "redAllowed":["dorsal forearm extensors" if extension else "volar forearm flexors"],
      "redForbidden":["upper arms","shoulders","chest","torso","shorts","legs","hands"],
      "smallExportGate":"Contact, raised hand axes and different grip surfaces must remain visible at64px",
      "polygons":d.polygons}
    return d,meta


def calf_machine(d):
    # The weight stack sits behind the seated person. Foot-side structure is
    # entirely beyond the shoe envelope or well below the free heels.
    p(d,"machine-base",[(8,106),(121,106),(124,109),(124,113),
      (7,113),(7,109)],"metal_dark","equipment")
    p(d,"machine-base-highlight",[(10,107),(120,107),(121,109),
      (10,109)],"metal_light","equipment")
    p(d,"stack-back",[(6,34),(12,34),(12,104),(6,104)],"metal_dark","equipment")
    p(d,"stack-column",[(8,36),(10,36),(10,103),(8,103)],"metal_light","equipment")
    for n,y in enumerate(range(73,99,5)):
        p(d,f"weight-stack-{n}",[(4,y),(17,y),(17,y+3),(4,y+3)],
          "metal","equipment")
    p(d,"seat-support",[(23,82),(30,82),(30,108),(23,108)],"metal","equipment")
    p(d,"seat-support-edge",[(24,85),(26,85),(26,105),(24,105)],"metal_light","equipment")
    p(d,"seat-cushion",[(17,78),(45,78),(48,81),(48,87),
      (17,87)],"cloth_dark","equipment")
    p(d,"seat-top",[(18,79),(44,79),(46,81),(19,82)],"cloth_light","equipment")
    p(d,"backrest-outline",[(14,33),(19,31),(23,34),(23,77),
      (18,81),(14,78)],"cloth_dark","equipment")
    p(d,"backrest-pad",[(16,35),(19,34),(21,36),(21,76),
      (18,78),(16,76)],"cloth_light","equipment")
    C.shaft(d,"foot-lever-low-frame",(43,100),(121,100),thickness=2)
    C.shaft(d,"foot-lever-upright",(122,99),(122,78),thickness=2)
    C.shaft(d,"near-pad-outer-link",(117,76),(122,79),thickness=1)
    C.shaft(d,"far-pad-outer-link",(114,68),(122,77),thickness=1)
    # Two depth-offset narrow forefoot pads on the same pivoting lever. Their
    # lower edges end at each ball; neither extends behind/below a heel.
    p(d,"far-forefoot-pad",[(112,65),(116,65),(116,71),(112,71)],"metal_dark","equipment")
    p(d,"far-pad-edge",[(112,65),(113,65),(113,71),(112,71)],"metal_edge","equipment")
    p(d,"near-forefoot-pad",[(114,72),(118,72),(118,78),(114,78)],"metal_dark","equipment")
    p(d,"near-pad-edge",[(114,72),(115,72),(115,78),(114,78)],"metal_edge","equipment")
    p(d,"lever-pivot",[(119,98),(121,96),(124,97),(125,100),
      (123,103),(120,103),(118,101)],"metal","equipment")
    p(d,"lever-pivot-light",[(121,98),(123,98),(123,101),
      (121,101)],"metal_edge","equipment")


def calf_leg(d, name, *, far):
    # Both complete outlines run almost horizontally, with a shallow knee and
    # tapering shin. Posterior calf colouring is confined BELOW each shin axis.
    dy=-7 if far else 0
    def q(n,pts,col,group=name,clip=None):
        p(d,n,[(x,y+dy) for x,y in pts],col,group,clip)
    silhouette=[(35,72),(47,71),(58,72),(67,73),(77,73),(88,74),
      (99,75),(101,78),(100,82),(93,84),(82,85),(73,84),
      (65,83),(55,84),(44,83),(36,81)]
    d.clip(name+"-clip",[(x,y+dy) for x,y in silhouette])
    q(name+"-outline",silhouette,"outline")
    q(name+"-base",[(38,74),(47,73),(57,74),(67,75),(78,75),
      (89,76),(98,77),(99,79),(97,81),(90,82),(81,83),
      (73,82),(65,81),(54,82),(44,81),(38,79)],
      "far_skin" if far else "skin")
    q(name+"-quad-light",[(39,74),(47,73),(57,75),(64,76),
      (60,78),(48,78),(40,77)],"far_light" if far else "skin_light")
    q(name+"-quad-plane",[(40,79),(52,79),(61,78),(65,79),
      (61,81),(52,82),(43,80)],"far_shadow" if far else "skin_mid")
    q(name+"-knee-plane",[(62,75),(67,75),(70,77),(69,79),
      (64,79),(61,77)],"far_skin" if far else "skin")
    q(name+"-shin-light",[(69,75),(78,75),(89,76),(97,77),
      (96,78),(86,78),(76,77),(70,77)],"far_light" if far else "skin_light")
    q(name+"-posterior-calf",[(69,79),(76,79),(85,79),(93,80),
      (97,80),(94,82),(87,84),(79,84),(72,82)],"red", "muscle-mask",name+"-clip")
    q(name+"-calf-light",[(72,79),(79,79),(88,80),(90,81),
      (84,82),(77,82),(73,81)],"red_light","muscle-mask",name+"-clip")
    q(name+"-calf-shadow",[(74,82),(80,83),(87,83),(94,81),
      (92,83),(85,84),(78,83)],"red_shadow","muscle-mask",name+"-clip")
    C.shoe(d,name+"-shoe",(99,82+dy),(114,75+dy),far=far)
    q(name+"-ankle-cuff",[(97,76),(100,76),(102,79),(101,81),
      (99,81),(98,79)],"sole_shadow" if far else "sole",name+"-shoe")


def calf_variant():
    d=C.Drawing("calf-extension")
    calf_machine(d)
    calf_leg(d,"far-leg",far=True)
    C.body(d,(29,42),angle=90,scale=.9)
    calf_leg(d,"near-leg",far=False)
    p(d,"calf-shorts-outline",[(24,67),(33,66),(40,69),(45,74),
      (44,82),(39,87),(29,86),(23,81),(21,74)],"cloth_dark","clothing")
    p(d,"calf-shorts",[(25,70),(33,69),(38,71),(42,75),
      (41,81),(37,84),(29,83),(25,79),(24,74)],"cloth","clothing")
    p(d,"calf-shorts-waist",[(26,70),(33,69),(37,71),(36,73),
      (29,73),(26,75)],"cloth_light","clothing")
    p(d,"calf-shorts-fold",[(31,76),(37,73),(39,75),
      (35,79),(30,80),(29,78)],"cloth_light","clothing")
    # Handle grips stay beside the seat; neither arm can be mistaken for a leg.
    C.limb(d,"far-upper-arm",(36,44),(43,58),width=4.5,far=True)
    C.joint(d,"far-elbow",(43,58),far=True)
    C.limb(d,"far-forearm",(43,58),(45,72),width=3.5,far=True)
    C.shaft(d,"far-side-handle",(43,75),(48,75),thickness=1)
    C.grip(d,"far-side-grip",(45,73),angle=180)
    C.limb(d,"near-upper-arm",(27,45),(26,61),width=5)
    C.joint(d,"near-elbow",(26,61))
    C.limb(d,"near-forearm",(26,61),(28,77),width=3.8)
    C.shaft(d,"near-side-handle",(24,80),(32,80),thickness=1)
    C.grip(d,"near-side-grip",(28,77),angle=180)
    meta={"name":"calf-extension","phase":"top ankle plantarflexion; hip/knee fixed, horizontal seated machine",
      "view":"side view with small far-leg depth offset",
      "hips":{"near":[37,77],"far":[37,70]},
      "knees":{"near":[66,77],"far":[66,70]},
      "ankles":{"near":[99,78],"far":[99,71]},
      "shoeHeels":{"near":[99,82],"far":[99,75]},
      "shoeToes":{"near":[114,75],"far":[114,68]},
      "forefootPads":{"near":[[114,72],[118,72],[118,78],[114,78]],
        "far":[[112,65],[116,65],[116,71],[112,71]]},
      "support":{"seat":"buttocks/backrest and side handles",
        "feet":"forefeet only on small depth-offset pads of one lever; heels unsupported",
        "nearHeelAir":{"belowHeel":[99,89],"frameTopY":98},
        "farHeelAir":{"belowHeel":[99,81],"frameTopY":98}},
      "redAllowed":["posterior lower-leg calf bellies"],
      "redForbidden":["shin fronts","thighs","torso","shoulders","arms","shorts"],
      "smallExportGate":"Both continuous legs, exposed ankles, pointed shoes, pad/ball contact and heel air must read at64px",
      "polygons":d.polygons}
    return d,meta


def variants():
    """Return three complete final-art drawings and their review ledgers."""
    return [wrist_variant(False),wrist_variant(True),calf_variant()]
