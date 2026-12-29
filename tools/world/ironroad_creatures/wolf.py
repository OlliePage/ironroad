"""The fell wolf: heavy in the shoulder and the neck, long in the muzzle, drawn
up in the flank by a hard winter, with an old tear out of its left ear."""
from __future__ import annotations

from dataclasses import replace

import numpy as np

from ironroad_props import paint

from .stand import Meat, Pose

NAME = "fell_wolf"
#: Degrees about up that turn it to face the traveller, who stands nearer and to
#: the left. A beast on four legs is longer than a person, so it comes on more
#: from the front than one who stands on two (162).
TURN = 177
#: What every drawing of it shows, so that they lie on one another: left, bottom,
#: width and height in metres about its mark.
WINDOW = (-0.73, -0.20, 1.46, 1.54)

_LEGS = {
    "FORE": [("pet_upper", "pet_chest", (0.115, 0.600, 0.310)), ("pet_lower", "pet_upper", (0.122, 0.455, 0.185)),
             ("pet_paw", "pet_lower", (0.112, 0.165, 0.205)), ("pet_toe", "pet_paw", (0.112, 0.036, 0.252))],
    "HIND": [("pet_upper", "pet_hips", (0.085, 0.690, -0.420)), ("pet_lower", "pet_upper", (0.125, 0.470, -0.265)),
             ("pet_paw", "pet_lower", (0.110, 0.262, -0.548)), ("pet_toe", "pet_paw", (0.110, 0.036, -0.450))],
}
_ENDS = (("FL", 1, "pet_chest", "FORE"), ("FR", -1, "pet_chest", "FORE"), ("HL", 1, "pet_hips", "HIND"), ("HR", -1, "pet_hips", "HIND"))

#: Joint, the one it hangs from, and where it is at rest: a pet's, with a jaw,
#: and the corner of the lips that goes half as far as the jaw does.
JOINTS = [
    ("pet_root", None, (0, 0, 0)),
    ("pet_hips", "pet_root", (0, 0.740, -0.400)),
    ("pet_spine", "pet_hips", (0, 0.760, -0.140)),
    ("pet_chest", "pet_spine", (0, 0.740, 0.080)),
    ("pet_neck", "pet_chest", (0, 0.780, 0.270)),
    ("pet_head", "pet_neck", (0, 0.940, 0.480)),
    ("pet_jaw", "pet_head", (0, 0.905, 0.580)),
    ("pet_lip", "pet_head", (0, 0.905, 0.580)),
    ("pet_ear_L", "pet_head", (0.052, 1.015, 0.510)),
    ("pet_ear_R", "pet_head", (-0.052, 1.015, 0.510)),
    ("pet_tail_1", "pet_hips", (0, 0.745, -0.530)),
    ("pet_tail_2", "pet_tail_1", (0, 0.645, -0.650)),
    ("pet_tail_3", "pet_tail_2", (0, 0.500, -0.725)),
    *[(f"{name}_{end}", parent if parent == trunk else f"{parent}_{end}", (x * way, y, z))
      for end, way, trunk, leg in _ENDS for name, parent, (x, y, z) in _LEGS[leg]],
]
SOLES = {end: np.array([_LEGS[leg][3][2][0] * way, 0.0, _LEGS[leg][3][2][2]]) for end, way, _, leg in _ENDS}

DOWN, BACK = (0, -1, -0.12), (0, -0.35, -1)
#: The head is this much larger than a wolf's would be: it is what a player
#: reads, and it is drawn some eighty pixels across.
HEAD, NAPE = 1.13, np.array([0, 0.94, 0.48])


def _grown(p) -> tuple:
    return tuple(NAPE + (np.array(p) - NAPE) * HEAD)


def _pair(*left: Meat) -> list[Meat]:
    def other(p):
        return (-p[0], p[1], p[2])
    return [m for f in left for m in (f, Meat(f.joint[:-1] + "R" if f.joint.endswith("L") else f.joint, other(f.start), other(f.end), f.thick,
                                              f.wide, f.deep, f.soft, f.limb.replace("_L", "_R"), hair=f.hair, lie=other(f.lie), rise=f.rise))]


FLESH = [
    # The trunk: deep in the rib, drawn up behind it.
    Meat("pet_hips", (0, 0.700, -0.440), (0, 0.735, -0.240), (0.108, 0.092), wide=0.95, soft=0.06, hair=0.050, lie=BACK),
    Meat("pet_spine", (0, 0.742, -0.240), (0, 0.725, 0.020), (0.090, 0.128), wide=0.86, soft=0.07, hair=0.046, lie=BACK),
    Meat("pet_chest", (0, 0.695, 0.020), (0, 0.665, 0.230), (0.158, 0.152), wide=0.78, soft=0.07, hair=0.056, lie=BACK),
    Meat("pet_chest", (0, 0.815, 0.080), (0, 0.840, 0.230), (0.060, 0.070), wide=0.9, soft=0.07, hair=0.090, lie=(0, 0.05, -1), rise=0.95),
    Meat("pet_chest", (0, 0.610, 0.300), (0, 0.640, 0.350), (0.100, 0.090), wide=0.95, soft=0.06, hair=0.075, lie=(0, -1, -0.25)),
    # The neck and its winter ruff.
    Meat("pet_neck", (0, 0.770, 0.250), (0, 0.925, 0.450), (0.138, 0.090), wide=0.92, soft=0.07, hair=0.085, lie=(0, -0.62, -0.8), rise=0.55),
    Meat("pet_neck", (0, 0.700, 0.345), (0, 0.855, 0.480), (0.105, 0.070), wide=1.0, soft=0.05, hair=0.095, lie=(0, -1, -0.35)),
    # The skull, the brow and the long muzzle: a step down from the brow, a bridge
    # that is narrow and nearly level, and lips that are full only at the front.
    Meat("pet_head", (0, 0.968, 0.500), (0, 0.962, 0.580), (0.076, 0.064), wide=1.08, soft=0.03, limb="head", hair=0.034, lie=(0, 0.1, -1)),
    *_pair(Meat("pet_head", (0.024, 1.000, 0.588), (0.040, 0.981, 0.643), (0.029, 0.0175), soft=0.016, limb="head", hair=0.016, lie=(0.25, 0.35, -1)),
           Meat("pet_head", (0.052, 0.938, 0.540), (0.040, 0.930, 0.640), (0.040, 0.022), soft=0.020, limb="head", hair=0.026, lie=(0.45, -0.25, -1)),
           # What the eye sits in.
           Meat("pet_head", (0.030, 0.950, 0.600), (0.035, 0.943, 0.648), (0.028, 0.017), soft=0.014, limb="head", hair=0.010, lie=(0.3, 0, -1)),
           # Tufts drawn out behind the cheek.
           Meat("pet_head", (0.060, 0.915, 0.520), (0.080, 0.872, 0.478), (0.042, 0.026), soft=0.03, limb="head", hair=0.060, lie=(0.55, -0.75, -0.7)),
           Meat("pet_head", (0.022, 0.914, 0.640), (0.0165, 0.914, 0.712), (0.0235, 0.0190), soft=0.012, limb="head", hair=0.008, lie=(0.1, -0.1, -1)),
           Meat("pet_head", (0.0165, 0.915, 0.738), (0.015, 0.9145, 0.790), (0.0215, 0.0245), soft=0.010, limb="head", hair=0.008, lie=(0.1, -0.1, -1))),
    Meat("pet_head", (0, 0.928, 0.640), (0, 0.930, 0.796), (0.029, 0.0230), wide=0.80, soft=0.014, limb="head", hair=0.010, lie=(0, 0.12, -1)),
    Meat("pet_jaw", (0, 0.890, 0.590), (0, 0.876, 0.690), (0.034, 0.024), wide=1.15, soft=0.02, limb="jaw", hair=0.026, lie=(0, -0.3, -1)),
    Meat("pet_jaw", (0, 0.876, 0.690), (0, 0.880, 0.785), (0.024, 0.0165), wide=1.05, soft=0.015, limb="jaw", hair=0.009, lie=(0, -0.2, -1)),
    Meat("pet_lip", (0, 0.905, 0.560), (0, 0.900, 0.625), (0.036, 0.024), wide=1.2, soft=0.015, limb="jaw", hair=0.0, lie=(0, 0, -1)),
    # The tail, thin at the root.
    Meat("pet_tail_1", (0, 0.745, -0.530), (0, 0.645, -0.650), (0.036, 0.046), soft=0.04, limb="tail", hair=0.060, lie=(0, -0.65, -0.75)),
    Meat("pet_tail_2", (0, 0.645, -0.650), (0, 0.500, -0.725), (0.046, 0.054), soft=0.04, limb="tail", hair=0.075, lie=(0, -0.9, -0.45)),
    Meat("pet_tail_3", (0, 0.500, -0.725), (0, 0.330, -0.755), (0.054, 0.012), soft=0.04, limb="tail", hair=0.075, lie=(0, -1, -0.15)),
    *_pair(
        # The blade of the shoulder rides on the ribs, over the leg.
        Meat("pet_chest", (0.074, 0.790, 0.160), (0.104, 0.625, 0.290), (0.066, 0.066), wide=0.72, soft=0.05, hair=0.060, lie=(0, -0.7, -0.8)),
        Meat("pet_upper_FL", (0.108, 0.620, 0.300), (0.122, 0.462, 0.190), (0.070, 0.046), wide=0.80, soft=0.05, limb="fore_L", hair=0.044, lie=(0, -0.95, -0.5)),
        Meat("pet_lower_FL", (0.122, 0.462, 0.180), (0.114, 0.300, 0.200), (0.054, 0.0285), wide=0.85, soft=0.03, limb="fore_L", hair=0.028, lie=DOWN),
        Meat("pet_lower_FL", (0.114, 0.300, 0.200), (0.112, 0.205, 0.204), (0.0285, 0.0205), wide=0.90, soft=0.03, limb="fore_L", hair=0.018, lie=DOWN),
        # The wrist stands out, with the pastern sloping from it.
        Meat("pet_paw_FL", (0.112, 0.184, 0.206), (0.112, 0.152, 0.208), (0.0250, 0.0262), soft=0.012, limb="fore_L", hair=0.010, lie=DOWN),
        Meat("pet_paw_FL", (0.112, 0.150, 0.186), (0.112, 0.138, 0.178), (0.0130, 0.0110), soft=0.012, limb="fore_L", hair=0.0, lie=DOWN),
        Meat("pet_paw_FL", (0.112, 0.155, 0.208), (0.112, 0.055, 0.242), (0.0215, 0.0225), soft=0.012, limb="fore_L", hair=0.012, lie=DOWN),
        Meat("pet_toe_FL", (0.112, 0.040, 0.246), (0.112, 0.034, 0.284), (0.034, 0.030), soft=0.02, limb="fore_L", hair=0.0, lie=(0, -0.5, 1)),
        Meat("pet_toe_FL", (0.094, 0.028, 0.292), (0.092, 0.023, 0.322), (0.0235, 0.0200), soft=0.008, limb="fore_L", hair=0.0, lie=(0, -0.5, 1)),
        Meat("pet_toe_FL", (0.130, 0.028, 0.292), (0.132, 0.023, 0.322), (0.0235, 0.0200), soft=0.003, limb="fore_L", hair=0.0, lie=(0, -0.5, 1)),
        Meat("pet_toe_FL", (0.072, 0.025, 0.268), (0.068, 0.021, 0.298), (0.0210, 0.0180), soft=0.006, limb="fore_L", hair=0.0, lie=(0, -0.5, 1)),
        Meat("pet_toe_FL", (0.152, 0.025, 0.268), (0.156, 0.021, 0.298), (0.0210, 0.0180), soft=0.006, limb="fore_L", hair=0.0, lie=(0, -0.5, 1)),
        Meat("pet_upper_HL", (0.076, 0.680, -0.410), (0.122, 0.490, -0.285), (0.122, 0.064), wide=0.66, soft=0.06, limb="hind_L", hair=0.050, lie=(0, -0.9, -0.55)),
        Meat("pet_lower_HL", (0.124, 0.475, -0.272), (0.110, 0.278, -0.520), (0.062, 0.0205), wide=0.80, soft=0.03, limb="hind_L", hair=0.034, lie=(0, -0.7, -0.75)),
        # The point of the hock stands out behind.
        Meat("pet_paw_HL", (0.110, 0.262, -0.540), (0.110, 0.292, -0.574), (0.0225, 0.0150), soft=0.012, limb="hind_L", hair=0.010, lie=DOWN),
        Meat("pet_paw_HL", (0.110, 0.250, -0.540), (0.110, 0.060, -0.462), (0.0235, 0.0205), soft=0.015, limb="hind_L", hair=0.012, lie=DOWN),
        Meat("pet_toe_HL", (0.112, 0.040, -0.456), (0.112, 0.034, -0.418), (0.034, 0.030), soft=0.02, limb="hind_L", hair=0.0, lie=(0, -0.5, 1)),
        Meat("pet_toe_HL", (0.094, 0.028, -0.410), (0.092, 0.023, -0.380), (0.0235, 0.0200), soft=0.008, limb="hind_L", hair=0.0, lie=(0, -0.5, 1)),
        Meat("pet_toe_HL", (0.130, 0.028, -0.410), (0.132, 0.023, -0.380), (0.0235, 0.0200), soft=0.003, limb="hind_L", hair=0.0, lie=(0, -0.5, 1)),
        Meat("pet_toe_HL", (0.072, 0.025, -0.434), (0.068, 0.021, -0.404), (0.0210, 0.0180), soft=0.006, limb="hind_L", hair=0.0, lie=(0, -0.5, 1)),
        Meat("pet_toe_HL", (0.152, 0.025, -0.434), (0.156, 0.021, -0.404), (0.0210, 0.0180), soft=0.006, limb="hind_L", hair=0.0, lie=(0, -0.5, 1)),
    ),
]
_ON_HEAD = ("pet_head", "pet_jaw", "pet_lip", "pet_ear_L", "pet_ear_R")
JOINTS = [(name, parent, _grown(p) if name in _ON_HEAD else p) for name, parent, p in JOINTS]
FLESH = [replace(f, start=_grown(f.start), end=_grown(f.end), thick=(f.thick[0] * HEAD, f.thick[1] * HEAD)) if f.joint in _ON_HEAD else f for f in FLESH]
#: How softly each limb runs into the trunk.
JOINS = {"jaw": 0.006, "tail": 0.03, "fore_L": 0.045, "fore_R": 0.045, "hind_L": 0.05, "hind_R": 0.05}


def _measured(at: np.ndarray) -> np.ndarray:
    """The same point on a head of a wolf's own size, as the numbers here have it."""
    on_head = paint.step(0.46, 0.53, at[:, 2]) * paint.step(0.80, 0.87, at[:, 1])
    return at + ((at - NAPE) / HEAD + NAPE - at) * on_head[:, None]


def _scar(at: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """How far a point is from the old wound on the left of its face, from the
    bridge to under the eye, and how far along it."""
    a, b = np.array([0.012, 0.955, 0.730]), np.array([0.056, 0.912, 0.605])
    along = np.clip((at - a) @ (b - a) / ((b - a) @ (b - a)), 0, 1)
    return np.linalg.norm(at - a - along[:, None] * (b - a), axis=1), along


def grows(at: np.ndarray) -> np.ndarray:
    """Whether hair grows there."""
    return _scar(_measured(at))[0] > 0.019


def coat(at: np.ndarray, seed: np.ndarray) -> np.ndarray:
    """The colour of the hair that grows at a point of the creature at rest.
    `seed` is a number of its own for each clump, from 0 to 1."""
    at = _measured(at)
    x, y, z = np.abs(at[:, 0]), at[:, 1], at[:, 2]
    wander = paint.clouds(at * 9, 13, 2)
    tone = 0.30 * (seed - 0.5) + 0.22 * paint.clouds(at * (24, 24, 11), 17, 2)
    ragged = 0.030 * wander + 0.05 * (seed - 0.5)
    # Slate over the back, ash on the flank, bone beneath.
    colour = paint.ramp(0.52 + tone + 0.2 * wander, 0x4C4744, 0x7D756C, 0xA99F91)
    back = paint.step(0.700, 0.800, y + ragged - 0.10 * paint.step(0.30, 0.45, z)) * paint.step(0.135, 0.06, x + ragged)
    back = back * (1 - paint.step(0.60, 0.66, z))
    dark = paint.ramp(0.45 + tone + 0.2 * wander, 0x1D1B1D, 0x393537, 0x5E5751)
    colour = paint.blend(colour, dark, back)
    bone = paint.ramp(0.58 + tone, 0x92846F, 0xC2B59E, 0xEADFC9)
    under = paint.step(0.635, 0.575, y + ragged - 0.10 * paint.step(0.05, -0.25, z)) * paint.step(0.40, 0.30, z)
    throat = paint.step(0.085, 0.045, x + ragged) * paint.step(0.30, 0.37, z) * paint.step(0.900, 0.860, y + ragged - 0.4 * np.clip(z - 0.44, 0, 1))
    cheek = paint.step(0.940, 0.905, y + ragged * 0.5 - 0.5 * np.clip(0.60 - z, 0, 0.1)) * paint.step(0.48, 0.52, z) * paint.step(0.012, 0.028, x)
    leg = paint.step(0.50, 0.38, y + ragged)
    colour = paint.blend(colour, bone, np.clip(np.maximum.reduce([under * 0.85, throat, cheek, leg * 0.26]), 0, 1))
    # Rust where the coat is thin: the shin and behind the shoulder.
    rust = paint.ramp(0.5 + tone, 0x5A3F2C, 0x8A6545, 0xB08C62)
    warm = 0.55 * paint.step(0.10, 0.45, wander) + 0.45 * paint.step(0.48, 0.30, y) * paint.step(0.10, 0.20, y)
    colour = paint.blend(colour, rust, np.clip(warm, 0, 0.6) * (1 - back))
    # The mask: dark from the brow down the bridge, about the eye, and the lips.
    bridge = paint.step(0.032, 0.018, x + ragged * 0.25) * paint.step(0.60, 0.65, z) * paint.step(0.925, 0.940, y)
    brow = paint.step(0.034, 0.014, np.hypot(x - 0.046, np.hypot(y - 0.966, (z - 0.644) * 0.75)))
    crown = paint.step(0.975, 1.005, y + ragged * 0.4) * paint.step(0.46, 0.52, z)
    # The lip is lifted off the long teeth and hangs between them.
    lips = np.exp(-((y - 0.8975 - 0.005 * np.cos((z - 0.795) * 2 * np.pi / 0.10)) / 0.0065) ** 2) * paint.step(0.60, 0.64, z)
    colour = paint.blend(colour, dark, np.clip(np.maximum.reduce([bridge * 0.9, brow * 0.95, crown * 0.7]), 0, 1))
    colour = paint.blend(colour, paint.tint(0x15100F), lips)
    # A hard winter: every rib shows a little behind the shoulder.
    rib = paint.step(0.075, 0.095, x) * paint.step(0.56, 0.62, y) * paint.step(0.80, 0.74, y) * paint.step(-0.17, -0.10, z) * paint.step(0.14, 0.06, z)
    colour = colour * (1 - 0.34 * rib * paint.step(0.1, 0.9, np.cos((z + 0.30 * (y - 0.68)) * 2 * np.pi / 0.062)))[:, None]
    # The skin drawn up in creases over the lifted lip.
    for i in range(3):
        crease = np.exp(-((z - 0.694 - 0.027 * i + 0.55 * (y - 0.92)) / 0.0036) ** 2) * paint.step(0.900, 0.910, y) * paint.step(0.945, 0.930, y) * paint.step(0.008, 0.016, x)
        colour = colour * (1 - 0.55 * crease)[:, None]
    # The hollow where the muzzle leaves the cheek.
    hollow = np.exp(-((z - 0.662) / 0.011) ** 2) * paint.step(0.900, 0.915, y) * paint.step(0.955, 0.940, y) * paint.step(0.016, 0.026, x)
    colour = colour * (1 - 0.40 * hollow)[:, None]
    # The legs on its right are behind the others: darker and colder.
    behind = paint.step(0.02, 0.05, -at[:, 0]) * paint.step(0.54, 0.44, y + ragged)
    colour = colour * (1 - behind[:, None] * np.array([0.40, 0.34, 0.24]))
    # The old wound: bare skin, with a dark edge to it.
    off, along = _scar(at)
    seam = paint.step(0, 0.08, along) * paint.step(1, 0.92, along)
    colour = paint.blend(colour, paint.tint(0x46302A), paint.step(0.0140, 0.0100, off) * seam)
    return paint.blend(colour, paint.tint(0xE0AC98), paint.step(0.0088, 0.0062, off) * seam)


#: Joint, start, end, thickness at each end, and what it is.
HARD = [
    # Broad, and seated on the end of the bridge.
    ("pet_head", (0, 0.9395, 0.806), (0, 0.934, 0.818), (0.0205, 0.0170), "nose"),
    *[("pet_head", (way * 0.0115, 0.933, 0.810), (way * 0.0130, 0.929, 0.820), (0.0125, 0.0100), "nose") for way in (1, -1)],
    *[(joint, (way * x, y, z), (way * x2, y2, z2), (r, 0.0012), "tooth") for way in (1, -1) for joint, (x, y, z), (x2, y2, z2), r in (
        ("pet_head", (0.0255, 0.908, 0.794), (0.0275, 0.861, 0.787), 0.0080),
        ("pet_jaw", (0.0150, 0.886, 0.784), (0.0165, 0.918, 0.786), 0.0060),
        ("pet_head", (0.0085, 0.905, 0.813), (0.0085, 0.890, 0.814), 0.0050),
        ("pet_head", (0.0290, 0.905, 0.752), (0.0295, 0.880, 0.750), 0.0066),
        ("pet_head", (0.0310, 0.904, 0.722), (0.0315, 0.877, 0.718), 0.0074),
        ("pet_head", (0.0340, 0.904, 0.690), (0.0345, 0.878, 0.686), 0.0080),
        ("pet_jaw", (0.0190, 0.888, 0.750), (0.0200, 0.908, 0.748), 0.0060),
        ("pet_jaw", (0.0225, 0.888, 0.718), (0.0235, 0.911, 0.714), 0.0070),
        ("pet_jaw", (0.0070, 0.888, 0.797), (0.0070, 0.902, 0.799), 0.0045),
    )],
    ("pet_jaw", (0, 0.893, 0.640), (0, 0.900, 0.772), (0.0170, 0.0125), "tongue"),
    *[(f"pet_toe_{end}", (at[0] + x, 0.020, at[2] + z), (at[0] + x * 1.12, 0.005, at[2] + z + 0.026), (0.0070, 0.0015), "claw")
      for end, at in SOLES.items() for x, z in ((-0.019, 0.085), (0.019, 0.085), (-0.042, 0.062), (0.042, 0.062))],
]
HARD = [(joint, _grown(a), _grown(b), (r * HEAD, r2 * HEAD), what) if joint in _ON_HEAD else (joint, a, b, (r, r2), what) for joint, a, b, (r, r2), what in HARD]
#: The middle of each eye, how big it is, and which way it looks.
EYES = [("pet_head", _grown((way * 0.0460, 0.961, 0.6440)), 0.0180, (way * 0.62, 0.10, 0.78)) for way in (1, -1)]
#: The root and the tip of each ear, and how wide it is. The left one is torn.
EARS = [("pet_ear_L", _grown((0.056, 1.000, 0.508)), _grown((0.094, 1.132, 0.502)), 0.052 * HEAD, True),
        ("pet_ear_R", _grown((-0.056, 1.000, 0.508)), _grown((-0.094, 1.132, 0.502)), 0.052 * HEAD, False)]


def _braced(**more) -> dict:
    return {"FL": ((0.03, 0, 0.05), 0, 0), "FR": ((-0.03, 0, -0.03), 0, 0), "HL": ((0.03, 0, -0.06), 0, 0), "HR": ((-0.03, 0, 0.03), 0, 0), **more}


#: Each by what the fight calls it (`FightPosture`), with the plain one first:
#: the lighter move is seen coming as `readied` and the heavier as `drawn`.
DRAWINGS = {"": "guard", "readied": "bite", "drawn": "pounce", "struck": "strike", "jolted": "reel", "down": "fall", "raised": "howl"}
POSES = {
    # Head under the shoulder, hackles up, the lip lifted.
    "guard": Pose(place=(0, -0.085, 0), turns={
        "pet_hips": (3, 0, 0), "pet_chest": (3, 0, 0), "pet_neck": (32, -10, 0), "pet_head": (-24, -12, 0), "pet_jaw": (15, 0, 0), "pet_lip": (7, 0, 0),
        "pet_ear_L": (-14, 62, -8), "pet_ear_R": (-16, 0, 8), "pet_tail_1": (10, 8, 0), "pet_tail_2": (-18, 4, 0), "pet_tail_3": (-14, 0, 0)},
        paws=_braced(FL=((0.05, 0, 0.13), 0, 0), FR=((-0.05, 0, -0.06), 0, 0), HL=((0.05, 0, -0.10), 0, 0), HR=((-0.05, 0, 0.06), 0, 0))),
    # Bite: weight back, the neck drawn up like a spring, the jaws wide and level.
    "bite": Pose(place=(0, -0.110, -0.14), turns={
        "pet_hips": (-7, 0, 0), "pet_chest": (2, 0, 0), "pet_neck": (-16, -12, 0), "pet_head": (22, -18, 4), "pet_jaw": (46, 0, 0), "pet_lip": (22, 0, 0),
        "pet_ear_L": (-34, 50, -10), "pet_ear_R": (-44, 0, 16), "pet_tail_1": (-40, 6, 0), "pet_tail_2": (-26, 0, 0), "pet_tail_3": (-16, 0, 0)},
        paws=_braced(FL=((0.07, 0, 0.17), 0, 0), FR=((-0.07, 0, 0.06), 0, 0), HL=((0.05, 0, -0.02), -12, 0), HR=((-0.05, 0, 0.10), -12, 0))),
    # Pounce: "The wolf drops its haunches." All of it is 11 cm to the left on the
    # stage, so that the tail it holds out behind is inside the drawing.
    "pounce": Pose(place=(-0.096, -0.440, -0.067), turns={
        "pet_hips": (-31, 0, 0), "pet_spine": (8, 0, 0), "pet_chest": (12, 0, 0), "pet_neck": (34, -10, 0), "pet_head": (-22, -12, 0), "pet_jaw": (4, 0, 0), "pet_lip": (2, 0, 0),
        "pet_ear_L": (-66, 0, -24), "pet_ear_R": (-66, 0, 24), "pet_tail_1": (58, -22, 0), "pet_tail_2": (6, -14, 0), "pet_tail_3": (-4, -8, 0)},
        paws=_braced(FL=((-0.036, 0, 0.223), 0, 0), FR=((-0.156, 0, 0.103), 0, 0), HL=((-0.006, 0, 0.303), -58, 0), HR=((-0.186, 0, 0.353), -58, 0))),
    # The leap at its longest, jaws first.
    "strike": Pose(place=(0, 0.06, 0.16), turns={
        "pet_hips": (-9, 0, 0), "pet_chest": (-4, 0, 0), "pet_neck": (24, -8, 0), "pet_head": (-22, -10, 0), "pet_jaw": (38, 0, 0), "pet_lip": (18, 0, 0),
        "pet_ear_L": (-66, 0, -20), "pet_ear_R": (-66, 0, 20), "pet_tail_1": (40, -26, 0), "pet_tail_2": (10, -16, 0), "pet_tail_3": (-10, -8, 0)},
        paws={"FL": ((0.03, 0.44, 0.56), 0, 44), "FR": ((-0.03, 0.30, 0.44), 0, 44), "HL": ((0.02, 0.0, -0.34), 38, 0), "HR": ((-0.02, 0.0, -0.22), 32, 0)}),
    # Hit: thrown back on its haunches, the head wrenched round, one paw off the ground.
    "reel": Pose(place=(0, -0.20, -0.20), turns={
        "pet_hips": (-13, 6, 5), "pet_spine": (0, 8, 4), "pet_chest": (2, 10, 6), "pet_neck": (-8, 20, 12), "pet_head": (6, 22, 24), "pet_jaw": (24, 0, 0), "pet_lip": (11, 0, 0),
        "pet_ear_L": (-56, 0, -20), "pet_ear_R": (-56, 0, 20), "pet_tail_1": (10, -10, 0), "pet_tail_2": (-20, -8, 0), "pet_tail_3": (-20, 0, 0)},
        paws={"FL": ((0.08, 0.22, 0.10), 0, 60), "FR": ((-0.05, 0, 0.10), 0, 0), "HL": ((0.08, 0, 0.06), -18, 0), "HR": ((-0.07, 0, 0.16), -18, 0)}),
    # Over the one it has beaten, and telling the whole fell about it.
    "howl": Pose(place=(0, -0.120, -0.08), turns={
        "pet_hips": (-9, 0, 0), "pet_chest": (-4, 0, 0), "pet_neck": (-12, -8, 0), "pet_head": (-26, -14, 0), "pet_jaw": (24, 0, 0), "pet_lip": (11, 0, 0),
        "pet_ear_L": (-24, 50, -10), "pet_ear_R": (-40, 0, 12), "pet_tail_1": (20, -14, 0), "pet_tail_2": (-6, -8, 0), "pet_tail_3": (-16, 0, 0)},
        paws=_braced(FL=((0.05, 0, 0.08), 0, 0), FR=((-0.05, 0, 0.0), 0, 0), HL=((0.05, 0, -0.06), 0, 0), HR=((-0.05, 0, 0.05), 0, 0))),
    # Down on its side, the legs towards the one who felled it: a foreleg and a
    # hind leg folded, the other two flung out.
    "fall": Pose(place=(0.56, 0.165, 0.05), whole=(0, -6, 86), turns={
        "pet_hips": (4, 0, 0), "pet_chest": (4, 0, 0), "pet_neck": (20, 0, -6), "pet_head": (4, 0, -8), "pet_jaw": (18, 0, 0), "pet_lip": (8, 0, 0),
        "pet_ear_L": (-46, 0, 0), "pet_ear_R": (-30, 0, 0), "pet_tail_1": (6, 0, 0), "pet_tail_2": (-12, 0, 0), "pet_tail_3": (-10, 0, 0),
        "pet_upper_FL": (15, 0, 10), "pet_lower_FL": (-75, 0, 0), "pet_paw_FL": (70, 0, 0), "pet_toe_FL": (30, 0, 0),
        "pet_upper_FR": (-14, 0, 2), "pet_lower_FR": (8, 0, 0), "pet_paw_FR": (30, 0, 0), "pet_toe_FR": (24, 0, 0),
        "pet_upper_HL": (-14, 0, 8), "pet_lower_HL": (44, 0, 0), "pet_paw_HL": (-10, 0, 0), "pet_toe_HL": (24, 0, 0),
        "pet_upper_HR": (-50, 0, 2), "pet_lower_HR": (60, 0, 0), "pet_paw_HR": (-20, 0, 0), "pet_toe_HR": (30, 0, 0)}, sees=False),
}
