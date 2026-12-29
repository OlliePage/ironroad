"""A hill fox: lean, rust and smoke, black to the elbow, with a pale tip to its
brush. Its shape is a real fox's, half as large again so that it can be seen
beside the traveller, and its colours are those of the approved road."""
from __future__ import annotations

import numpy as np

from ironroad_props import paint

from .body import Flesh, mirrored

NAME = "fox"

_LEGS = {
    "FORE": [("pet_upper", "pet_chest", (0.060, 0.425, 0.180)), ("pet_lower", "pet_upper", (0.067, 0.268, 0.086)),
             ("pet_paw", "pet_lower", (0.062, 0.078, 0.119)), ("pet_toe", "pet_paw", (0.062, 0.017, 0.140))],
    "HIND": [("pet_upper", "pet_hips", (0.062, 0.420, -0.180)), ("pet_lower", "pet_upper", (0.076, 0.285, -0.092)),
             ("pet_paw", "pet_lower", (0.070, 0.150, -0.225)), ("pet_toe", "pet_paw", (0.070, 0.017, -0.187))],
}

#: Joint, the one it hangs from, and where it is at rest.
JOINTS = [
    ("pet_root", None, (0, 0, 0)),
    ("pet_hips", "pet_root", (0, 0.440, -0.185)),
    ("pet_spine", "pet_hips", (0, 0.450, -0.060)),
    ("pet_chest", "pet_spine", (0, 0.445, 0.060)),
    ("pet_neck", "pet_chest", (0, 0.480, 0.165)),
    ("pet_head", "pet_neck", (0, 0.590, 0.256)),
    ("pet_ear_L", "pet_head", (0.050, 0.678, 0.250)),
    ("pet_ear_R", "pet_head", (-0.050, 0.678, 0.250)),
    ("pet_tail_1", "pet_hips", (0, 0.450, -0.245)),
    ("pet_tail_2", "pet_tail_1", (0, 0.405, -0.350)),
    ("pet_tail_3", "pet_tail_2", (0, 0.355, -0.470)),
    *[(name + "_" + end, parent if parent == trunk else parent + "_" + end, (x * way, y, z))
      for end, way, trunk, leg in (
          ("FL", 1, "pet_chest", "FORE"), ("FR", -1, "pet_chest", "FORE"),
          ("HL", 1, "pet_hips", "HIND"), ("HR", -1, "pet_hips", "HIND"))
      for name, parent, (x, y, z) in _LEGS[leg]],
]

#: Points the app asks for: the soles, and the lowest of the trunk.
SOCKETS = [
    *[(f"pet_tip_{end}", f"pet_toe_{end}", (x, 0, z))
      for end, x, z in (("FL", 0.062, 0.142), ("FR", -0.062, 0.142), ("HL", 0.070, -0.186), ("HR", -0.070, -0.186))],
    ("pet_belly", "pet_hips", (0, 0.352, -0.130)), ("pet_brisket", "pet_chest", (0, 0.318, 0.095)),
]

_LEFT = [
    # Haunch, shank and foot.
    Flesh("pet_upper_HL", (0.050, 0.415, -0.180), (0.074, 0.298, -0.104), (0.076, 0.044), wide=0.74, soft=0.05, limb="hind_L"),
    Flesh("pet_lower_HL", (0.075, 0.290, -0.096), (0.070, 0.158, -0.220), (0.041, 0.0170), wide=0.85, soft=0.03, limb="hind_L"),
    Flesh("pet_paw_HL", (0.070, 0.152, -0.224), (0.070, 0.030, -0.196), (0.0180, 0.0155), soft=0.012, limb="hind_L"),
    Flesh("pet_toe_HL", (0.070, 0.017, -0.192), (0.070, 0.015, -0.158), (0.0200, 0.0190), wide=1.15, soft=0.014, limb="hind_L"),
    # Shoulder, forearm and foot.
    Flesh("pet_upper_FL", (0.050, 0.415, 0.158), (0.066, 0.278, 0.096), (0.062, 0.034), wide=0.72, soft=0.05, limb="fore_L"),
    Flesh("pet_lower_FL", (0.067, 0.272, 0.090), (0.062, 0.085, 0.118), (0.030, 0.0170), wide=0.9, soft=0.03, limb="fore_L"),
    Flesh("pet_paw_FL", (0.062, 0.080, 0.119), (0.062, 0.024, 0.132), (0.0170, 0.0170), soft=0.012, limb="fore_L"),
    Flesh("pet_toe_FL", (0.062, 0.017, 0.134), (0.062, 0.015, 0.166), (0.0200, 0.0190), wide=1.15, soft=0.014, limb="fore_L"),
]
_EAR = [Flesh("pet_ear_L", (0.049, 0.660, 0.244), (0.094, 0.806, 0.232), (0.051, 0.004), deep=0.42, soft=0.012, limb="ear_L")]

FLESH = [
    Flesh("pet_hips", (0, 0.424, -0.192), (0, 0.434, -0.080), (0.078, 0.070), wide=1.04, soft=0.05),
    Flesh("pet_spine", (0, 0.434, -0.080), (0, 0.428, 0.040), (0.066, 0.082), wide=0.94, soft=0.06),
    Flesh("pet_chest", (0, 0.420, 0.040), (0, 0.415, 0.140), (0.094, 0.094), wide=0.99, soft=0.06),
    Flesh("pet_neck", (0, 0.450, 0.140), (0, 0.565, 0.236), (0.082, 0.054), wide=0.98, soft=0.06),
    # The bib hangs full in front.
    Flesh("pet_neck", (0, 0.430, 0.186), (0, 0.515, 0.240), (0.058, 0.048), wide=1.0, soft=0.05),
    Flesh("pet_head", (0, 0.616, 0.252), (0, 0.603, 0.306), (0.073, 0.060), wide=1.18, soft=0.025, limb="head"),
    # Cheeks, drawn out to the side in tufts.
    Flesh("pet_head", (0.038, 0.592, 0.276), (0.106, 0.553, 0.234), (0.043, 0.007), soft=0.025, limb="head"),
    Flesh("pet_head", (-0.038, 0.592, 0.276), (-0.106, 0.553, 0.234), (0.043, 0.007), soft=0.025, limb="head"),
    Flesh("pet_head", (0, 0.589, 0.328), (0, 0.567, 0.432), (0.040, 0.0155), wide=1.02, soft=0.03, limb="head"),
    Flesh("pet_head", (0, 0.574, 0.438), (0, 0.574, 0.443), (0.0120, 0.0110), soft=0.006, limb="head"),
    # The brush: thin at the root, full at the middle, drawn to a point.
    Flesh("pet_tail_1", (0, 0.440, -0.235), (0, 0.408, -0.345), (0.038, 0.066), soft=0.04, limb="tail_1"),
    Flesh("pet_tail_2", (0, 0.408, -0.345), (0, 0.355, -0.470), (0.066, 0.092), soft=0.04, limb="tail_1"),
    Flesh("pet_tail_3", (0, 0.355, -0.470), (0, 0.328, -0.575), (0.092, 0.076), soft=0.04, limb="tail_1"),
    Flesh("pet_tail_3", (0, 0.328, -0.575), (0, 0.350, -0.735), (0.076, 0.006), soft=0.03, limb="tail_1"),
    *_LEFT, *mirrored(_LEFT), *_EAR, *mirrored(_EAR),
]

EYE = np.array([0.0420, 0.624, 0.328])


def ruffle(at: np.ndarray) -> np.ndarray:
    """How far the hair stands off the body in locks, in metres: long on the
    brush, the neck and the haunches, and none on the face and the legs."""
    x, y, z = np.abs(at[:, 0]), at[:, 1], at[:, 2]
    long = 0.4 * paint.step(0.25, 0.36, y) + 0.6 * paint.step(-0.26, -0.36, z) + 0.5 * paint.step(0.10, 0.17, z) * paint.step(0.575, 0.50, y)
    long *= 1 - paint.step(0.555, 0.585, y) * paint.step(0.19, 0.23, z)
    return 0.013 * long * paint.clouds(_lie(at) * 26, 21, 2, 0.6)


def _lie(at: np.ndarray) -> np.ndarray:
    """Where a point is in its own hair: along the lock, and across it. Hair lies
    back along the body and the brush, and down the legs."""
    near, best = np.full(len(at), np.inf), np.zeros((len(at), 3))
    for one in FLESH:
        d = one.far(at)
        way = np.asarray(one.end, float) - np.asarray(one.start, float)
        way /= max(np.linalg.norm(way), 1e-9)
        lies = at - (at @ way)[:, None] * way * 0.80
        best = np.where((d < near)[:, None], lies, best)
        near = np.minimum(near, d)
    return best


def coat(spot: paint.Spot) -> tuple[np.ndarray, np.ndarray]:
    at, up = spot.at, spot.up
    x, y, z = np.abs(at[:, 0]), at[:, 1], at[:, 2]
    lies = _lie(at)
    locks = paint.clouds(lies * 62, 11, 2, 0.6)
    hairs = paint.clouds(lies * 190, 12, 2, 0.6)
    wander = paint.clouds(at * 22, 13, 2)
    height = 0.0035 * locks + 0.0012 * hairs

    # Rust: burnt along the spine, bright on the shoulder and the flank, and
    # every lock darker at its root than at its tip.
    spine = paint.step(0.050, 0.008, x + 0.034 * locks) * paint.step(0.30, 0.75, up) * paint.step(0.20, 0.10, z)
    glow = np.exp(-((up - 0.42) / 0.34) ** 2) * paint.step(0.30, 0.38, y)
    flank = np.clip(0.40 + 0.26 * glow - 0.36 * spine + 0.30 * locks + 0.24 * hairs + 0.10 * wander, 0, 1)
    colour = paint.ramp(flank, 0x3E1D10, 0x86401C, 0xB25A28, 0xCB7C42, 0xDDA46C)
    # Smoke over the rump and the brush.
    behind = paint.step(-0.10, -0.36, z) * 0.45
    colour = paint.blend(colour, paint.ramp(flank, 0x2A1D16, 0x5C3E2C, 0x8E6446, 0xB08A66), behind * paint.step(-0.2, 0.6, up + locks * 0.6))

    ragged = 0.020 * locks + 0.010 * hairs + 0.012 * wander
    cream = paint.ramp(0.55 + 0.45 * locks + 0.25 * hairs, 0x8C7558, 0xC2AB87, 0xDCCBAB)
    # Belly, breast and throat.
    under = paint.step(0.10, -0.55, up + ragged * 9) * paint.step(0.245, 0.285, y) * paint.step(-0.21, -0.14, z)
    breast = paint.step(0.052, 0.030, x + ragged) * paint.step(0.150, 0.190, z + 0.35 * (y - 0.42)) * paint.step(0.575, 0.545, y) * paint.step(0.25, -0.15, up)
    # Lips, chin and the tufts of the cheek.
    jaw = paint.step(0.594, 0.578, y + ragged * 0.5 - 0.21 * np.clip(z - 0.33, 0, 1) + 0.14 * np.clip(0.070 - x, 0, 1) - 0.004)
    face = jaw * paint.step(0.212, 0.238, z) * paint.step(0.48, 0.525, y)
    tip = paint.step(-0.565, -0.595, z + ragged * 1.6)
    pale = np.clip(np.maximum.reduce([under, breast, face, tip]), 0, 1)
    pale *= 1 - paint.step(0.300, 0.255, y) * paint.step(-0.32, -0.28, z)
    colour = paint.blend(colour, cream, pale)

    # Black stockings, and black behind the ears.
    dark = paint.ramp(0.45 + 0.5 * locks + 0.3 * hairs, 0x120E0C, 0x241B16, 0x3B2D24)
    leg = paint.step(0.235, 0.150, y + ragged * 1.4) * paint.step(-0.30, -0.27, z)
    ear = paint.step(0.698, 0.722, y + ragged * 0.6)
    colour = paint.blend(colour, dark, np.maximum(leg, ear * 0.94))
    # The inside of an ear is pale at its root.
    front = paint.step(0.237, 0.247, z + 0.08 * (y - 0.68)) * paint.step(0.676, 0.692, y) * paint.step(0.796, 0.748, y)
    middle = 0.049 + (y - 0.660) * 0.308
    inner = front * paint.step(0.030, 0.018, np.abs(x - middle) + 0.13 * np.clip(y - 0.69, 0, 1))
    colour = paint.blend(colour, paint.ramp(0.5 + 0.5 * hairs, 0x6B4A38, 0x9A7C62), inner * 0.9)
    height = height * (1 - 0.6 * np.maximum(leg, inner))

    # A dark streak from the eye towards the nose, the eye and the nose itself.
    streak = np.exp(-((y - (0.610 - 0.40 * (z - 0.345))) / 0.007) ** 2) * paint.step(0.335, 0.350, z) * paint.step(0.422, 0.400, z) * paint.step(0.012, 0.020, x)
    colour = paint.blend(colour, paint.tint(0x2A1A12), streak * 0.55)
    off = np.stack([x, y, z], axis=1) - EYE
    off[:, 1] -= 0.22 * off[:, 0]
    away = np.sqrt((off[:, 0] / 0.0140) ** 2 + (off[:, 1] / 0.0095) ** 2 + (off[:, 2] / 0.0165) ** 2)
    colour = paint.blend(colour, paint.tint(0x120B08), paint.step(1.35, 1.05, away))
    colour = paint.blend(colour, paint.tint(0xC98A2E), paint.step(0.92, 0.72, away))
    colour = paint.blend(colour, paint.tint(0x0A0706), paint.step(0.46, 0.34, away))
    nose = paint.step(0.4335, 0.4375, z) * paint.step(0.561, 0.565, y)
    colour = paint.blend(colour, paint.tint(0x14100F), nose)
    return height * (1 - nose) * (1 - paint.step(1.6, 1.2, away)), colour


#: What it answers to in `design/research/Pets concept.png`, which nobody has approved.
LIKE = [(180, 1018, 316, 1146), (440, 470, 590, 600)]
#: Metres to a cell of the mesh, and pixels to a side of the painting.
CELL = 0.0165
PIXELS = 512
