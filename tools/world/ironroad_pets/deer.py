"""A young roe deer: long in the leg, short in the back, all ears, with the last
of its spots and a white rump. It is as big as a real one, so its back comes to
the traveller's hip."""
from __future__ import annotations

import numpy as np

from ironroad_props import paint

from .body import Flesh, lie, mirrored

NAME = "deer"
#: On hooves: it never sits, and lies with its forelegs folded under it.
KIND = "hoofed"
#: It stretches when it has got up.
STRETCHES = True

_LEGS = {
    "FORE": [("pet_upper", "pet_chest", (0.055, 0.530, 0.150)), ("pet_lower", "pet_upper", (0.060, 0.425, 0.068)),
             ("pet_paw", "pet_lower", (0.055, 0.215, 0.118)), ("pet_toe", "pet_paw", (0.053, 0.060, 0.122))],
    "HIND": [("pet_upper", "pet_hips", (0.055, 0.545, -0.205)), ("pet_lower", "pet_upper", (0.068, 0.400, -0.110)),
             ("pet_paw", "pet_lower", (0.060, 0.265, -0.265)), ("pet_toe", "pet_paw", (0.058, 0.062, -0.235))],
}

#: Joint, the one it hangs from, and where it is at rest.
JOINTS = [
    ("pet_root", None, (0, 0, 0)),
    ("pet_hips", "pet_root", (0, 0.600, -0.190)),
    ("pet_spine", "pet_hips", (0, 0.605, -0.060)),
    ("pet_chest", "pet_spine", (0, 0.595, 0.060)),
    ("pet_neck", "pet_chest", (0, 0.610, 0.150)),
    ("pet_head", "pet_neck", (0, 0.822, 0.262)),
    ("pet_ear_L", "pet_head", (0.036, 0.872, 0.254)),
    ("pet_ear_R", "pet_head", (-0.036, 0.872, 0.254)),
    ("pet_tail_1", "pet_hips", (0, 0.600, -0.290)),
    *[(name + "_" + end, parent if parent == trunk else parent + "_" + end, (x * way, y, z))
      for end, way, trunk, leg in (
          ("FL", 1, "pet_chest", "FORE"), ("FR", -1, "pet_chest", "FORE"),
          ("HL", 1, "pet_hips", "HIND"), ("HR", -1, "pet_hips", "HIND"))
      for name, parent, (x, y, z) in _LEGS[leg]],
]

#: Points the app asks for: the soles, and the lowest of the trunk.
SOCKETS = [
    *[(f"pet_tip_{end}", f"pet_toe_{end}", (x, 0, z))
      for end, x, z in (("FL", 0.053, 0.142), ("FR", -0.053, 0.142), ("HL", 0.058, -0.215), ("HR", -0.058, -0.215))],
    ("pet_belly", "pet_hips", (0, 0.465, -0.130)), ("pet_brisket", "pet_chest", (0, 0.436, 0.080)),
]

_LEFT = [
    # Haunch, shank, cannon, pastern and hoof.
    Flesh("pet_upper_HL", (0.046, 0.548, -0.212), (0.066, 0.415, -0.122), (0.0850, 0.0480), wide=0.76, soft=0.05, limb="hind_L"),
    Flesh("pet_lower_HL", (0.067, 0.405, -0.114), (0.060, 0.280, -0.256), (0.0490, 0.0194), wide=0.80, soft=0.03, limb="hind_L"),
    Flesh("pet_paw_HL", (0.060, 0.266, -0.264), (0.058, 0.075, -0.237), (0.0188, 0.0142), soft=0.012, limb="hind_L"),
    Flesh("pet_toe_HL", (0.058, 0.060, -0.234), (0.058, 0.026, -0.220), (0.0160, 0.0171), soft=0.012, limb="hind_L"),
    Flesh("pet_toe_HL", (0.058, 0.020, -0.224), (0.058, 0.012, -0.196), (0.0188, 0.0125), wide=1.10, soft=0.008, limb="hind_L"),
    # Shoulder, forearm, cannon, pastern and hoof.
    Flesh("pet_upper_FL", (0.044, 0.535, 0.138), (0.058, 0.432, 0.080), (0.0700, 0.0400), wide=0.70, soft=0.05, limb="fore_L"),
    Flesh("pet_lower_FL", (0.059, 0.420, 0.070), (0.056, 0.224, 0.117), (0.0353, 0.0177), wide=0.88, soft=0.03, limb="fore_L"),
    Flesh("pet_paw_FL", (0.055, 0.215, 0.119), (0.053, 0.075, 0.122), (0.0182, 0.0137), soft=0.012, limb="fore_L"),
    Flesh("pet_toe_FL", (0.053, 0.060, 0.123), (0.053, 0.026, 0.137), (0.0154, 0.0165), soft=0.012, limb="fore_L"),
    Flesh("pet_toe_FL", (0.053, 0.020, 0.133), (0.053, 0.012, 0.161), (0.0182, 0.0125), wide=1.10, soft=0.008, limb="fore_L"),
]
#: Leaves, held up and out.
_EAR = [
    Flesh("pet_ear_L", (0.032, 0.866, 0.256), (0.070, 0.938, 0.242), (0.019, 0.042), deep=0.40, soft=0.012, limb="ear_L"),
    Flesh("pet_ear_L", (0.070, 0.938, 0.242), (0.110, 1.018, 0.225), (0.042, 0.011), deep=0.40, soft=0.012, limb="ear_L"),
]

FLESH = [
    Flesh("pet_hips", (0, 0.556, -0.212), (0, 0.560, -0.090), (0.096, 0.088), wide=0.98, soft=0.05),
    Flesh("pet_spine", (0, 0.558, -0.090), (0, 0.550, 0.030), (0.087, 0.096), wide=0.94, soft=0.06),
    Flesh("pet_chest", (0, 0.542, 0.030), (0, 0.534, 0.125), (0.104, 0.096), wide=0.90, soft=0.06),
    Flesh("pet_neck", (0, 0.580, 0.135), (0, 0.795, 0.252), (0.079, 0.047), wide=0.84, soft=0.06),
    Flesh("pet_head", (0, 0.848, 0.268), (0, 0.835, 0.314), (0.060, 0.051), wide=0.98, soft=0.03, limb="head"),
    Flesh("pet_head", (0, 0.826, 0.330), (0, 0.796, 0.414), (0.038, 0.0240), wide=0.95, soft=0.03, limb="head"),
    Flesh("pet_head", (0, 0.797, 0.424), (0, 0.797, 0.428), (0.0155, 0.0140), wide=1.1, soft=0.008, limb="head"),
    Flesh("pet_tail_1", (0, 0.596, -0.290), (0, 0.556, -0.322), (0.024, 0.010), soft=0.02, limb="tail_1"),
    *_LEFT, *mirrored(_LEFT), *_EAR, *mirrored(_EAR),
]

EYE = np.array([0.0475, 0.853, 0.306])


def ruffle(at: np.ndarray) -> np.ndarray:
    """Short summer hair: it stands a little on the neck and the rump, and lies
    flat on the face and the legs."""
    y, z = at[:, 1], at[:, 2]
    long = 0.30 * paint.step(0.42, 0.50, y) + 0.5 * paint.step(-0.24, -0.30, z) + 0.35 * paint.step(0.12, 0.18, z)
    long *= 1 - paint.step(0.775, 0.805, y)
    return 0.007 * long * paint.clouds(lie(at, FLESH) * 30, 31, 2, 0.6)


def _spots(at: np.ndarray, wander: np.ndarray) -> np.ndarray:
    """Three rows of pale spots along each side of the back, none quite where a
    ruler would put it."""
    x, y, z = np.abs(at[:, 0]), at[:, 1], at[:, 2]
    round_ = np.arctan2(y - 0.550, x) * 0.088
    along, across = (z + 0.02 * wander) / 0.064, round_ / 0.041
    row = np.floor(across)
    along = along + 0.5 * (row % 2)
    cell = np.floor(along)
    toss = np.sin(cell * 12.9898 + row * 78.233 + np.sign(at[:, 0]) * 3.1) * 43758.5453
    toss -= np.floor(toss)
    a = (along - cell - 0.5 - 0.30 * (toss - 0.5)) * 0.064
    b = (across - row - 0.5 - 0.35 * (np.modf(toss * 7.13)[0] - 0.5)) * 0.041
    size = 0.0115 + 0.0045 * np.modf(toss * 3.77)[0]
    spot = paint.step(size + 0.0025, size - 0.0015, np.hypot(a / 1.25, b))
    here = paint.step(-0.255, -0.225, z) * paint.step(0.125, 0.095, z) * paint.step(0.010, 0.022, round_) * paint.step(0.124, 0.114, round_)
    return spot * here


def coat(spot: paint.Spot) -> tuple[np.ndarray, np.ndarray]:
    at, up = spot.at, spot.up
    x, y, z = np.abs(at[:, 0]), at[:, 1], at[:, 2]
    lies = lie(at, FLESH)
    locks = paint.clouds(lies * 70, 41, 2, 0.6)
    hairs = paint.clouds(lies * 210, 42, 2, 0.6)
    wander = paint.clouds(at * 20, 43, 2)
    height = 0.0020 * locks + 0.0010 * hairs

    # Fawn: brown along the spine, warm on the shoulder and the flank, and paler
    # low down.
    body = paint.step(0.40, 0.47, y)
    spine = paint.step(0.046, 0.012, x + 0.020 * locks) * paint.step(0.35, 0.80, up) * paint.step(0.20, 0.12, z)
    glow = np.exp(-((up - 0.40) / 0.36) ** 2) * body
    tone = np.clip(0.46 + 0.20 * glow - 0.44 * spine + 0.20 * locks + 0.20 * hairs + 0.12 * wander, 0, 1)
    colour = paint.ramp(tone, 0x28160D, 0x5E351D, 0x8E5430, 0xB17A48, 0xD5AB76)
    ragged = 0.014 * locks + 0.008 * hairs + 0.010 * wander
    cream = paint.ramp(0.55 + 0.40 * locks + 0.25 * hairs, 0xA28D70, 0xDCCBAC, 0xF4ECD8)
    colour = paint.blend(colour, cream, _spots(at, wander) * 0.94)

    # Belly, the inside of the thighs, throat, and the rump.
    under = paint.step(0.00, -0.60, up + ragged * 9) * paint.step(0.40, 0.44, y) * paint.step(0.70, 0.62, y)
    inside = paint.step(0.058, 0.044, x + ragged) * paint.step(0.24, 0.31, y) * paint.step(0.47, 0.42, y)
    throat = paint.step(0.030, 0.014, x + ragged) * paint.step(0.10, -0.25, up) * paint.step(0.705, 0.735, y) * paint.step(0.20, 0.22, z)
    rump = paint.step(1.12, 0.88, np.hypot((x + ragged) / 0.074, (y - 0.552) / 0.092)) * paint.step(-0.250, -0.272, z)
    # Chin, and the lip below the nose.
    chin = paint.step(0.790, 0.778, y + ragged * 0.4 - 0.30 * np.clip(0.42 - z, 0, 1)) * paint.step(0.322, 0.345, z)
    lip = np.exp(-(((z - 0.412) / 0.010) ** 2 + ((y - 0.794) / 0.011) ** 2)) * paint.step(0.010, 0.016, x)
    pale = np.clip(np.maximum.reduce([under * 0.85, inside * 0.75, throat * 0.8, rump, chin, lip]), 0, 1)
    colour = paint.blend(colour, cream, pale)

    # The legs are fawn to the hoof, a little darker down the front.
    shin = paint.step(0.30, 0.20, y) * paint.step(-0.004, 0.006, np.where(z > 0, z - 0.120, z + 0.250 - 0.14 * (y - 0.17)))
    colour = paint.blend(colour, paint.ramp(tone, 0x24140D, 0x4A2A18, 0x6E4527), shin * 0.70)

    # The face: dark down the bridge of the nose, pale round the eye.
    dark = paint.ramp(0.45 + 0.5 * locks + 0.3 * hairs, 0x17110E, 0x2A1F19, 0x453528)
    bridge = paint.step(0.024, 0.010, x) * paint.step(0.10, 0.50, up) * paint.step(0.315, 0.345, z)
    brow = paint.step(0.034, 0.018, x) * paint.step(0.862, 0.880, y) * paint.step(0.262, 0.285, z)
    colour = paint.blend(colour, dark, np.maximum(bridge * 0.55, brow * 0.35))
    muzzle = paint.step(0.398, 0.412, z + ragged * 0.4) * (1 - chin) * (1 - lip)
    colour = paint.blend(colour, dark, muzzle * 0.85)

    # Ears: brown behind with a dark edge, cream inside.
    ear = paint.step(0.885, 0.900, y)
    along = np.clip((y - 0.866) / 0.152, 0, 1)
    middle = 0.032 + along * 0.078
    inner = ear * paint.step(0.000, 0.006, z - 0.256 + 0.212 * (y - 0.868))
    colour = paint.blend(colour, dark, ear * 0.30)
    colour = paint.blend(colour, cream, inner * paint.step(0.034, 0.018, np.abs(x - middle)) * 0.80)
    colour = paint.blend(colour, dark, paint.step(0.990, 1.012, y) * 0.60)

    off = np.stack([x, y, z], axis=1) - EYE
    away = np.sqrt((off[:, 0] / 0.0150) ** 2 + (off[:, 1] / 0.0125) ** 2 + (off[:, 2] / 0.0165) ** 2)
    colour = paint.blend(colour, cream, paint.step(1.70, 1.20, away) * 0.28)
    colour = paint.blend(colour, paint.tint(0x0C0807), paint.step(1.12, 0.92, away))
    shine = np.sqrt((off[:, 1] - 0.0045) ** 2 + (off[:, 2] - 0.0035) ** 2)
    colour = paint.blend(colour, paint.tint(0xCFC6B8), paint.step(0.0034, 0.0020, shine) * paint.step(1.0, 0.8, away))
    nose = paint.step(0.4240, 0.4290, z) * paint.step(0.784, 0.790, y)
    colour = paint.blend(colour, paint.tint(0x100D0D), nose)
    hoof = paint.step(0.034, 0.028, y)
    colour = paint.blend(colour, paint.ramp(0.5 + 0.5 * hairs, 0x15110F, 0x2C2420), hoof)
    return height * (1 - np.maximum(nose, hoof)) * (1 - paint.step(1.6, 1.2, away)), colour


#: What it answers to in `design/research/Pets concept.png`, which nobody has approved.
LIKE = [(844, 180, 912, 262)]
#: Metres to a cell of the mesh, and pixels to a side of the painting.
CELL = 0.0165
PIXELS = 512
