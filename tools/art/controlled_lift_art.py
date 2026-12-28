"""Editable final pixel artwork for the bounded front-lever pilot.

The polygons below are the final visible artwork, not instructions for another
renderer to invent anatomy.  Coordinates and visible masks are emitted together
so review can distinguish source geometry from actual small-scale legibility.
This file never renders, installs, launches a process, or imports image tools.
"""
from __future__ import annotations

import argparse
import json
import math
from pathlib import Path
from xml.sax.saxutils import escape

PALETTE = {
    "outline": "#382315", "skin_shadow": "#a7672b",
    "skin_mid": "#d39343", "skin": "#efb65f", "skin_light": "#ffd080",
    "far_shadow": "#915725", "far_skin": "#cf9146", "far_light": "#e8ac56",
    "hair_dark": "#392315", "hair": "#654024", "hair_light": "#8e5a30",
    "cloth_dark": "#24262a", "cloth": "#373a40", "cloth_light": "#50545b",
    "metal_dark": "#282b30", "metal": "#53565e", "metal_light": "#8d9197",
    "metal_edge": "#b6b8bc", "sole": "#c9c9c2", "sole_shadow": "#858889",
    "red_shadow": "#a52e24", "red": "#db4030", "red_light": "#f55c43",
}


class Drawing:
    """An SVG polygon ledger: every visible contour has a semantic identity."""

    def __init__(self, name: str):
        self.name = name
        self.parts: list[str] = []
        self.polygons: list[dict] = []
        self.definitions: list[str] = []

    def polygon(self, name: str, points, colour: str, *, group="body", clip=None):
        pts = [[int(round(x)), int(round(y))] for x, y in points]
        text = " ".join(f"{x},{y}" for x, y in pts)
        attr = f' clip-path="url(#{escape(clip)})"' if clip else ""
        self.parts.append(
            f'<polygon id="{escape(name)}" points="{text}" '
            f'fill="{PALETTE[colour]}"{attr}/>'
        )
        self.polygons.append({"name": name, "group": group, "points": pts,
                              "colour": colour, "clip": clip})

    def clip(self, name: str, points):
        text = " ".join(f"{int(round(x))},{int(round(y))}" for x, y in points)
        self.definitions.append(f'<clipPath id="{name}"><polygon points="{text}"/></clipPath>')

    def svg(self) -> str:
        return (
            '<svg xmlns="http://www.w3.org/2000/svg" width="128" height="128" '
            'viewBox="0 0 128 128" shape-rendering="crispEdges">\n'
            '<defs>' + "".join(self.definitions) + '</defs>\n'
            + "\n".join(self.parts) + '\n</svg>\n'
        )


def apparatus(d: Drawing):
    """Posts stay outside the person; the shaft alone meets closed hands."""
    for side, x in (("left", 2), ("right", 120)):
        d.polygon(f"{side}-post-outline", [(x, 13), (x+6, 13), (x+6, 111),
                  (x, 111)], "metal_dark", group="apparatus")
        d.polygon(f"{side}-post-face", [(x+1, 17), (x+4, 17), (x+4, 108),
                  (x+1, 108)], "metal", group="apparatus")
        d.polygon(f"{side}-post-edge", [(x+1, 18), (x+2, 18), (x+2, 108),
                  (x+1, 108)], "metal_light", group="apparatus")
        d.polygon(f"{side}-post-cap", [(x, 12), (x+1, 11), (x+5, 11),
                  (x+6, 12), (x+6, 15), (x, 15)], "metal", group="apparatus")
        d.polygon(f"{side}-cap-glint", [(x+1, 12), (x+5, 12), (x+5, 13),
                  (x+1, 13)], "metal_edge", group="apparatus")
        d.polygon(f"{side}-foot", [(x-1, 108), (x+7, 108), (x+7, 112),
                  (x-1, 112)], "metal_dark", group="apparatus")
        d.polygon(f"{side}-foot-top", [(x, 109), (x+6, 109), (x+6, 110),
                  (x, 110)], "metal_light", group="apparatus")
    d.polygon("shaft-outline", [(5, 14), (123, 14), (123, 18), (5, 18)],
              "metal_dark", group="apparatus")
    d.polygon("shaft-body", [(6, 15), (122, 15), (122, 17), (6, 17)],
              "metal", group="apparatus")
    d.polygon("shaft-highlight", [(7, 15), (121, 15), (121, 16), (7, 16)],
              "metal_edge", group="apparatus")


def body_transform(raising: bool):
    """The two body phases share anatomy, not a substituted movement."""
    angle = math.pi / 6 if raising else 0.0
    c, s = math.cos(angle), math.sin(angle)
    origin = (41, 54 if raising else 66)

    def apply(points):
        return [(round(origin[0] + (x-41)*c - (y-66)*s),
                 round(origin[1] + (x-41)*s + (y-66)*c)) for x, y in points]
    return apply, origin, angle


def anatomy(d: Drawing, transform):
    """Stepped authored contours: face-up ribcage, pelvis and paired legs."""
    def p(name, points, colour, group="body", clip=None):
        d.polygon(name, transform(points), colour, group=group, clip=clip)

    # Far extended leg: one shallow contour reaches continuously from shorts
    # to ankle.  Longitudinal planes preserve mass without a knee notch or a
    # second rounded calf lobe.  Its six-pixel depth offset separates the pair.
    far_leg = [(74,58),(79,56),(84,56),(89,57),(94,58),(99,58),
               (104,59),(108,61),(108,65),(104,67),(99,67),(94,67),
               (89,68),(84,69),(79,68),(75,65)]
    d.clip("far-leg-silhouette", transform(far_leg))
    p("far-leg-outline", far_leg, "outline", "far-leg")
    p("far-leg-skin", [(76,59),(80,58),(84,58),(89,59),(94,60),
      (100,60),(105,61),(107,62),(106,64),(103,65),(98,65),(93,65),
      (88,66),(83,67),(79,66),(76,64)], "far_skin", "far-leg", "far-leg-silhouette")
    p("far-thigh-light", [(79,59),(83,58),(87,59),(91,60),(92,61),
      (88,62),(83,63),(79,62)], "far_light", "far-leg", "far-leg-silhouette")
    p("far-thigh-contour", [(78,65),(83,66),(88,65),(91,64),
      (92,65),(88,66),(83,67),(79,66)], "far_shadow", "far-leg", "far-leg-silhouette")
    p("far-knee-plane", [(89,61),(93,60),(96,61),(95,63),(91,63)],
      "far_light", "far-leg", "far-leg-silhouette")
    p("far-calf-plane", [(94,61),(99,61),(104,62),(106,63),
      (103,64),(99,63),(95,63)], "far_light", "far-leg", "far-leg-silhouette")
    p("far-calf-shadow", [(92,65),(98,65),(104,64),(106,64),
      (104,65),(99,66),(94,66)], "far_shadow", "far-leg", "far-leg-silhouette")
    # Far shoe has its own cuff, heel, toe box and a narrow pale sole.
    p("far-shoe-outline", [(104,58),(108,58),(109,61),(111,62),(112,64),
      (111,67),(104,68),(102,66),(103,62)], "cloth_dark", "far-shoe")
    p("far-shoe-upper", [(105,59),(107,59),(108,62),(110,63),(110,65),
      (104,66),(104,62)], "cloth", "far-shoe")
    p("far-shoe-panel", [(105,62),(107,62),(109,64),(105,64)],
      "cloth_light", "far-shoe")
    p("far-shoe-sole", [(104,66),(110,65),(111,65),(111,66),(104,68),
      (103,67)], "sole_shadow", "far-shoe")
    p("far-sock", [(104,59),(107,59),(107,61),(104,62)], "sole", "far-shoe")

    # Supine profile: nose points away from the chest toward the sky.  The
    # occiput lies behind the ear; chin joins a neutral neck without tucking.
    # This is newly authored anatomy, not a global transform of the old face.
    p("head-outline", [(23,61),(24,58),(26,56),(28,56),(29,54),
      (31,54),(31,57),(33,58),(33,60),(35,61),(36,63),(35,66),
      (36,68),(34,71),(30,73),(26,72),(23,70),(22,67),(22,64)], "outline", "head")
    p("neck", [(32,65),(36,63),(40,63),(43,66),(42,72),(37,73),(33,70)],
      "skin_shadow", "neck")
    p("neck-light", [(35,65),(38,65),(41,67),(40,70),(37,70),(35,68)],
      "skin", "neck")
    p("face", [(25,61),(25,59),(27,57),(29,58),(30,55),(30,58),
      (32,59),(31,61),(34,62),(35,64),(33,66),(34,68),(32,70),
      (29,71),(26,69),(24,67),(24,64)],
      "skin", "head")
    p("face-light", [(26,61),(26,59),(28,58),(29,59),(29,57),
      (30,59),(31,60),(30,62),(32,63),(32,65),(29,66),(26,65)],
      "skin_light", "head")
    p("jaw-shadow", [(26,67),(29,68),(32,66),(34,65),(33,67),
      (34,68),(31,70),(29,71),(27,69)], "skin_mid", "head")
    p("brow", [(26,59),(28,58),(29,59),(27,60)], "hair_dark", "head")
    p("eye", [(27,61),(29,60),(29,61),(28,62)], "outline", "head")
    p("nose-shadow", [(30,58),(32,59),(31,61),(30,61)], "skin_mid", "head")
    p("mouth", [(32,62),(34,62),(34,63),(32,63)], "skin_shadow", "head")
    p("hair-main", [(23,61),(24,59),(25,58),(26,57),(27,58),(26,61),
      (25,63),(25,66),(27,68),(29,70),(29,72),(26,72),(23,70),
      (22,67),(22,64)],
      "hair", "head")
    p("hair-dark-edge", [(22,64),(24,63),(24,67),(26,70),(28,71),
      (28,72),(25,71),(23,69),(22,67)], "hair_dark", "head")
    p("hair-glint", [(24,61),(25,59),(26,58),(26,60),(25,62),
      (24,65),(23,65)], "hair_light", "head")
    p("ear-shadow", [(25,65),(27,64),(29,65),(29,68),(27,69),(25,68)],
      "skin_shadow", "head")
    p("ear", [(26,65),(27,65),(28,66),(27,68),(26,67)], "skin", "head")

    torso = [(34,61),(37,56),(41,53),(46,52),(50,54),(54,57),
             (59,58),(64,57),(69,57),(74,58),(77,61),(77,72),
             (74,77),(68,80),(62,81),(56,79),(51,81),(46,81),
             (41,79),(37,76),(34,71)]
    p("torso-outline", torso, "outline")
    p("torso-base", [(36,62),(39,57),(42,55),(46,54),(49,56),(53,59),
      (59,60),(64,59),(69,59),(73,60),(75,63),(75,71),(72,75),
      (67,78),(62,79),(56,77),(51,79),(46,79),(42,77),(38,74),(36,69)], "skin")
    p("ribcage-light", [(39,61),(41,57),(44,55),(47,56),(50,59),
      (52,62),(51,66),(48,68),(43,67),(40,65)], "skin_light")
    p("clavicle-plane", [(39,59),(42,56),(46,55),(49,57),(50,59),
      (46,58),(43,58),(40,61)], "skin_mid")
    p("pectoral-shadow", [(41,66),(44,68),(48,69),(51,67),(53,64),
      (54,66),(52,70),(48,72),(44,71),(41,69)], "skin_mid")
    p("pectoral-lower-rim", [(43,70),(47,72),(51,70),(53,68),(54,69),
      (52,72),(48,74),(44,72)], "skin_shadow")
    p("rib-side-shadow", [(38,68),(41,73),(46,76),(51,75),(55,77),
      (52,79),(46,79),(42,77),(38,73)], "skin_shadow")
    p("rib-ridge", [(42,71),(46,73),(49,72),(51,73),(48,75),(44,74)], "skin_mid")
    p("waist-highlight", [(64,62),(68,61),(72,61),(74,63),(74,67),
      (71,68),(68,66)], "skin_light")
    p("hip-oblique", [(64,70),(68,68),(72,69),(74,70),(71,73),(66,75),
      (63,74)], "skin_mid")
    # Named muscle overlays never escape the separately declared torso clip.
    clip_id = "torso-muscles"
    d.clip(clip_id, transform([(49,61),(54,61),(62,61),(67,60),(71,62),
                            (71,71),(65,75),(58,75),(51,75),(46,73),(43,70)]))
    p("abdominals-shadow", [(53,61),(59,61),(65,61),(66,64),(65,68),
      (62,70),(56,69),(53,66)], "red_shadow", "muscle-mask", clip_id)
    p("upper-abdominals", [(54,61),(58,61),(59,63),(58,65),(54,64)],
      "red_light", "muscle-mask", clip_id)
    p("middle-abdominals", [(59,62),(63,62),(64,64),(62,66),(59,65)],
      "red", "muscle-mask", clip_id)
    p("lower-abdominals", [(55,65),(58,66),(61,66),(63,67),(61,69),
      (57,68),(55,67)], "red", "muscle-mask", clip_id)
    p("latissimus-shadow", [(43,70),(47,71),(51,71),(54,73),(58,73),
      (61,75),(57,76),(50,76),(46,74)], "red_shadow", "muscle-mask", clip_id)
    p("latissimus", [(46,71),(50,72),(53,72),(55,74),(58,74),
      (57,75),(51,75),(47,73)], "red", "muscle-mask", clip_id)
    p("latissimus-light", [(47,72),(50,73),(53,73),(54,74),(50,74)],
      "red_light", "muscle-mask", clip_id)

    # Near extended leg: shallow knee, continuous lower edge and long shin.
    # Anatomical shading follows the full limb instead of dividing it into
    # round thigh/calf islands that would imply a tucked or flexed knee.
    near_leg = [(76,64),(80,62),(84,62),(88,63),(92,64),(96,65),
                (101,65),(106,66),(108,68),(108,71),(104,73),
                (99,73),(94,73),(90,74),(84,75),(80,75),(77,72),(75,68)]
    d.clip("near-leg-silhouette", transform(near_leg))
    p("near-leg-outline", near_leg, "outline", "near-leg")
    p("near-leg-base", [(78,65),(81,64),(85,64),(89,65),(93,66),
      (97,67),(102,67),(106,68),(106,70),(103,71),(98,71),
      (93,71),(89,72),(84,73),(80,73),(78,71)],
      "skin", "near-leg", "near-leg-silhouette")
    p("near-quad-light", [(79,65),(82,64),(85,65),(89,66),(91,67),
      (88,68),(84,69),(80,69)], "skin_light", "near-leg", "near-leg-silhouette")
    p("near-quad-inner-plane", [(79,70),(83,71),(87,70),(90,69),
      (92,69),(90,71),(86,72),(81,73)], "skin_mid", "near-leg", "near-leg-silhouette")
    p("near-quad-contour", [(79,73),(84,74),(89,73),(92,72),
      (93,72),(90,73),(84,75),(80,74)], "skin_shadow", "near-leg", "near-leg-silhouette")
    p("near-knee-cap", [(89,67),(92,66),(95,67),(95,68),
      (92,69),(90,69)], "skin", "near-leg", "near-leg-silhouette")
    p("near-knee-shadow", [(90,70),(94,69),(96,69),(95,70),
      (92,71)], "skin_mid", "near-leg", "near-leg-silhouette")
    p("near-tibia-light", [(92,67),(97,67),(102,68),(105,69),
      (104,70),(100,69),(95,69),(92,69)], "skin_light", "near-leg", "near-leg-silhouette")
    p("near-calf-belly", [(94,70),(98,70),(103,70),(105,70),
      (103,71),(98,72),(94,72)], "skin_mid", "near-leg", "near-leg-silhouette")
    p("near-calf-highlight", [(96,69),(100,69),(104,70),
      (102,70),(98,70)], "skin", "near-leg", "near-leg-silhouette")
    p("near-calf-shadow", [(93,72),(98,72),(103,71),(105,71),
      (104,72),(99,73),(94,73)], "skin_mid", "near-leg", "near-leg-silhouette")

    p("shorts-outline", [(69,57),(74,55),(79,56),(82,58),(83,62),
      (81,66),(82,69),(80,73),(76,76),(71,77),(68,75),(68,69),(67,63)],
      "cloth_dark", "clothing")
    p("shorts-base", [(71,58),(75,57),(79,58),(81,60),(80,64),
      (78,67),(80,69),(78,72),(74,74),(71,74),(70,69),(70,63)],
      "cloth", "clothing")
    p("shorts-waist-light", [(71,58),(75,57),(79,58),(80,59),
      (76,59),(73,60),(71,62)], "cloth_light", "clothing")
    p("shorts-near-fold", [(72,64),(74,62),(77,61),(78,62),(75,64),
      (74,69),(73,72),(72,71)], "cloth_light", "clothing")
    p("shorts-leg-edge", [(76,70),(79,68),(80,69),(78,72),(75,74),
      (73,74)], "cloth_light", "clothing")

    p("near-shoe-outline", [(105,65),(108,64),(110,66),(110,69),
      (113,71),(114,74),(112,77),(105,77),(103,75),(104,70)],
      "cloth_dark", "near-shoe")
    p("near-shoe-upper", [(106,66),(108,66),(108,70),(111,72),
      (112,74),(110,75),(106,75),(105,73)], "cloth", "near-shoe")
    p("near-shoe-panel", [(106,70),(108,70),(111,73),(109,74),
      (106,73)], "cloth_light", "near-shoe")
    p("near-shoe-sole", [(105,75),(110,75),(113,74),(112,76),
      (106,77),(104,76)], "sole", "near-shoe")
    p("near-sock", [(106,66),(108,66),(108,69),(105,70)], "sole", "near-shoe")


def arm(d: Drawing, name: str, shoulder, wrist, *, far: bool):
    """Closed stepped deltoid/biceps/elbow/forearm contour about a straight axis."""
    sx, sy = shoulder
    wx, wy = wrist
    dx, dy = wx-sx, wy-sy
    length = math.hypot(dx, dy)
    ux, uy = dx/length, dy/length
    # Right side of the projected limb; local longitudinal t runs toward hand.
    vx, vy = -uy, ux

    def local(points):
        return [(sx + t*dx + across*vx, sy + t*dy + across*vy)
                for t, across in points]

    def p(part, points, colour):
        d.polygon(f"{name}-{part}", local(points), colour, group=name)

    shadow = "far_shadow" if far else "skin_shadow"
    base = "far_skin" if far else "skin"
    light = "far_light" if far else "skin_light"
    # Deltoid and upper-arm mass are authored locally while the joint centres
    # and wrist attachment remain unchanged.  The shoulder cap is wider than
    # the elbow, the biceps belly has a distinct lower edge, and the forearm
    # broadens below the elbow before tapering to the original closed grip.
    p("outline", [(-.10,-3),(-.06,-5),(.01,-7),(.10,-7),(.19,-6),
      (.27,-5),(.36,-5),(.44,-3.5),(.51,-3),(.58,-4),(.67,-4.5),
      (.76,-4),(.85,-3),(.94,-2),(1,-2),(1,2),(.94,2),(.85,3),
      (.77,4),(.68,5),(.59,4.5),(.51,3),(.43,4),(.35,5.5),
      (.25,6),(.15,7),(.05,6),(-.04,4)], "outline")
    p("base", [(-.06,-2),(-.02,-4),(.03,-5),(.11,-5.5),(.19,-4.5),
      (.27,-3.5),(.35,-3.5),(.44,-2.5),(.51,-2),(.60,-3),
      (.68,-3.5),(.76,-3),(.85,-2),(.94,-1),(1,-1),(1,1),
      (.93,1),(.84,2),(.76,3),(.68,4),(.60,3.5),(.51,2),
      (.43,3),(.34,4),(.24,5),(.15,5.5),(.06,5),(-.02,3)], base)
    p("deltoid-shadow", [(-.04,1),(.01,4),(.10,5),(.17,5),
      (.24,3.5),(.26,1),(.21,.5),(.16,2.5),(.09,3),(.02,2)], shadow)
    p("deltoid-light", [(-.01,-2),(.04,-4),(.11,-4.5),(.18,-4),
      (.21,-2),(.18,0),(.12,1),(.05,.5)], light)
    p("deltoid-separation", [(.18,1),(.23,-.5),(.27,-.5),(.28,1),
      (.24,3),(.20,3.5)], "skin_mid" if not far else shadow)
    p("upper-light", [(.27,-2.5),(.33,-3),(.39,-2),(.43,-.5),
      (.41,1),(.35,2.5),(.29,3.5),(.26,2)], light)
    p("biceps-mid-plane", [(.29,3.5),(.35,2.5),(.41,1),(.44,1),
      (.42,2.5),(.36,4),(.30,4.5)], "skin_mid" if not far else shadow)
    p("upper-contour", [(.25,4.5),(.31,4.5),(.38,3),(.42,2),
      (.44,2.5),(.40,4),(.34,5),(.26,5.5)], shadow)
    p("elbow", [(.46,-1.5),(.50,-2),(.54,-.5),(.53,1.5),
      (.49,2),(.46,.5)],
      "skin_mid" if not far else shadow)
    p("forearm-light", [(.57,-1.5),(.63,-2.5),(.69,-3),(.75,-2.5),
      (.82,-1.5),(.90,-1),(.89,0),(.80,.5),(.72,1.5),(.64,2),
      (.59,1)], light)
    p("forearm-mid-plane", [(.63,2),(.70,1),(.78,.5),(.86,0),
      (.88,.5),(.80,2),(.72,3),(.66,3.5)], "skin_mid" if not far else shadow)
    p("forearm-contour", [(.59,3),(.65,3.5),(.72,3),(.80,1.5),
      (.88,.5),(.91,1),(.82,3),(.73,4),(.66,4),(.61,3.5)], shadow)
    return [(sx,sy), ((sx+wx)/2,(sy+wy)/2), (wx,wy)]


def hand(d: Drawing, name: str, wrist):
    """A closed overhand fist crossing the shaft, with separated knuckles."""
    x, _ = wrist
    d.polygon(f"{name}-outline", [(x-3,22),(x-4,19),(x-4,15),(x-3,14),
      (x-3,12),(x-1,12),(x-1,13),(x,12),(x+2,12),(x+2,13),
      (x+4,14),(x+4,18),(x+2,21),(x+2,23)], "outline", group=name)
    d.polygon(f"{name}-skin", [(x-2,21),(x-3,18),(x-3,15),(x-2,15),
      (x-2,13),(x-1,13),(x-1,15),(x+1,15),(x+1,13),(x+2,14),
      (x+3,15),(x+3,18),(x+1,20),(x+1,22)], "skin", group=name)
    d.polygon(f"{name}-knuckles", [(x-2,15),(x-1,15),(x-1,17),(x+1,17),
      (x+1,15),(x+2,15),(x+2,18),(x,19),(x-2,18)], "skin_light", group=name)
    d.polygon(f"{name}-thumb", [(x-3,18),(x-1,18),(x,19),(x,21),
      (x-1,22),(x-2,21)], "skin_mid", group=name)


def make_variant(raising: bool):
    name = "front-lever-raise" if raising else "front-lever-hold"
    d = Drawing(name)
    apparatus(d)
    transform, shoulder, angle = body_transform(raising)
    far_shoulder = transform([(35,62)])[0]
    near_wrist = (59,22) if raising else (53,22)
    far_wrist = (44,22) if raising else (43,22)
    far_chain = arm(d, "far-arm", far_shoulder, far_wrist, far=True)
    anatomy(d, transform)
    near_chain = arm(d, "near-arm", shoulder, near_wrist, far=False)
    hand(d, "far-hand", far_wrist)
    hand(d, "near-hand", near_wrist)
    human = [p for p in d.polygons if p["group"] != "apparatus"]
    min_x = min(x for p in human for x,y in p["points"])
    max_x = max(x for p in human for x,y in p["points"])
    return d, {
        "name": name, "canvas": [128,128], "export": [64,64],
        "phase_degrees_below_horizontal": round(math.degrees(angle), 6),
        "anatomy_revision": "pilot04-local-muscular-contours-neutral-supine-profile",
        "preserved_endpoint_contract": "Unchanged shoulder/wrist/body-axis and closed-hand shaft contacts",
        "face_orientation": "Supine; nose projects above forehead/chin, occiput behind ear; neutral neck",
        "body_axis": {key: transform([value])[0] for key,value in {
            "shoulder": (41,66), "hip": (73,66), "knee": (91,66),
            "ankle": (106,66)}.items()},
        "arms": {"far": {"shoulder": far_chain[0], "elbow": far_chain[1],
                          "wrist": far_chain[2]},
                 "near": {"shoulder": near_chain[0], "elbow": near_chain[1],
                           "wrist": near_chain[2]}},
        "contacts": [{"part": "far-hand", "support": "shaft", "at": [far_wrist[0],16]},
                     {"part": "near-hand", "support": "shaft", "at": [near_wrist[0],16]}],
        "forbidden_contacts": ["head/post", "torso/post", "legs/post", "shoes/post"],
        "post_inner_edges": {"left": 8, "right": 120},
        "human_x_bounds": [min_x,max_x],
        "post_clearance_at_64px": {"left": (min_x-8)/2, "right": (120-max_x)/2},
        "mask_names": ["upper-abdominals", "middle-abdominals", "lower-abdominals",
                       "abdominals-shadow", "latissimus", "latissimus-light", "latissimus-shadow"],
        "mask_clip": "torso-muscles",
        "allowed_red_regions": ["abdominals", "latissimus-dorsi"],
        "red_forbidden_regions": ["arms", "deltoids", "hands", "chest", "legs", "shorts"],
        "polygons": d.polygons,
        "acceptance": "UNREVIEWED_FINAL_SOURCE; actual64px independent visual review required",
    }


def generate(out: Path) -> None:
    """Write exactly three new files into a supplied existing non-symlink directory."""
    out = Path(out)
    if not out.is_absolute() or out.is_symlink() or not out.is_dir():
        raise ValueError("--out must be an absolute existing non-symlink directory")
    if out.resolve() != out:
        raise ValueError("--out must be canonical and contain no symlink components")
    names = ("front-lever-hold.svg", "front-lever-raise.svg", "geometry.json")
    if any((out/name).exists() or (out/name).is_symlink() for name in names):
        raise FileExistsError("refusing to overwrite any pilot output")
    variants = [make_variant(False), make_variant(True)]
    for drawing, metadata in variants:
        if min(metadata["post_clearance_at_64px"].values()) < 3:
            raise ValueError(f"{drawing.name}: insufficient apparatus clearance")
    payloads = {f"{d.name}.svg": d.svg() for d,m in variants}
    payloads["geometry.json"] = json.dumps({
        "schema": 1, "method": "direct-final-layered-pixel-svg",
        "style_reference": "design/concepts/records/exercises/bench-press-barbell.png",
        "style_reference_sha256": "f28a3d885e4426f2b1ee7f0eb457714103b90132b3fecb1685fbd59c0ad2a9a6",
        "palette": PALETTE, "variants": [m for d,m in variants],
        "limits": "No claim of final visual, anatomy, mechanical or runtime acceptance",
    }, indent=2) + "\n"
    # Exclusive creation also refuses a path introduced after the initial check.
    # Any partial uniquely owned result remains useful failure evidence for root.
    for name in names:
        with (out/name).open("x", encoding="utf-8") as target:
            target.write(payloads[name])


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True)
    generate(parser.parse_args().out)


if __name__ == "__main__":
    main()
