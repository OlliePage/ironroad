"""A tortoise of the hills: a high dark shell with honey in the middle of every
scute and a little moss between them, on four thick legs. It draws its head and
its feet in where another animal would lie down."""
from __future__ import annotations

import numpy as np

from ironroad_props import paint

from .body import Flesh, mirrored

NAME = "tortoise"
#: In a shell: it never sits, and lies on its underside with its head and feet drawn in.
KIND = "shelled"
#: Horn and hide have the shine of worn leather, and no nap.
STUFF = "leather"

_LEGS = {
    "FORE": [("pet_upper", "pet_chest", (0.110, 0.245, 0.160)), ("pet_lower", "pet_upper", (0.152, 0.170, 0.110)),
             ("pet_paw", "pet_lower", (0.158, 0.070, 0.190)), ("pet_toe", "pet_paw", (0.158, 0.028, 0.206))],
    "HIND": [("pet_upper", "pet_hips", (0.110, 0.250, -0.165)), ("pet_lower", "pet_upper", (0.150, 0.172, -0.105)),
             ("pet_paw", "pet_lower", (0.152, 0.072, -0.200)), ("pet_toe", "pet_paw", (0.152, 0.028, -0.184))],
}

#: Joint, the one it hangs from, and where it is at rest. The whole shell goes with the hips.
JOINTS = [
    ("pet_root", None, (0, 0, 0)),
    ("pet_hips", "pet_root", (0, 0.300, -0.160)),
    ("pet_spine", "pet_hips", (0, 0.300, -0.050)),
    ("pet_chest", "pet_spine", (0, 0.290, 0.060)),
    ("pet_neck", "pet_chest", (0, 0.235, 0.215)),
    ("pet_head", "pet_neck", (0, 0.325, 0.372)),
    ("pet_tail_1", "pet_hips", (0, 0.215, -0.290)),
    *[(name + "_" + end, parent if parent == trunk else parent + "_" + end, (x * way, y, z))
      for end, way, trunk, leg in (
          ("FL", 1, "pet_chest", "FORE"), ("FR", -1, "pet_chest", "FORE"),
          ("HL", 1, "pet_hips", "HIND"), ("HR", -1, "pet_hips", "HIND"))
      for name, parent, (x, y, z) in _LEGS[leg]],
]

#: Points the app asks for: the soles, and the lowest of the trunk.
SOCKETS = [
    *[(f"pet_tip_{end}", f"pet_toe_{end}", (x, 0, z))
      for end, x, z in (("FL", 0.158, 0.212), ("FR", -0.158, 0.212), ("HL", 0.152, -0.178), ("HR", -0.152, -0.178))],
    ("pet_belly", "pet_hips", (0, 0.170, -0.130)), ("pet_brisket", "pet_chest", (0, 0.170, 0.100)),
]

_LEFT = [
    Flesh("pet_upper_HL", (0.100, 0.240, -0.165), (0.148, 0.176, -0.112), (0.058, 0.052), soft=0.03, limb="hind_L", joins=0.004),
    Flesh("pet_lower_HL", (0.150, 0.168, -0.110), (0.152, 0.080, -0.196), (0.050, 0.042), soft=0.03, limb="hind_L"),
    Flesh("pet_paw_HL", (0.152, 0.070, -0.199), (0.152, 0.036, -0.186), (0.042, 0.041), soft=0.02, limb="hind_L"),
    Flesh("pet_toe_HL", (0.152, 0.030, -0.186), (0.152, 0.024, -0.158), (0.034, 0.026), wide=1.22, soft=0.02, limb="hind_L"),
    Flesh("pet_upper_FL", (0.098, 0.236, 0.158), (0.150, 0.174, 0.116), (0.058, 0.050), soft=0.03, limb="fore_L", joins=0.004),
    Flesh("pet_lower_FL", (0.152, 0.168, 0.112), (0.158, 0.080, 0.186), (0.049, 0.041), soft=0.03, limb="fore_L"),
    Flesh("pet_paw_FL", (0.158, 0.070, 0.190), (0.158, 0.036, 0.204), (0.041, 0.040), soft=0.02, limb="fore_L"),
    Flesh("pet_toe_FL", (0.158, 0.030, 0.206), (0.158, 0.024, 0.234), (0.034, 0.026), wide=1.22, soft=0.02, limb="fore_L"),
]

FLESH = [
    # The dome, the flat underside, and the rim that flares over the legs.
    Flesh("pet_hips", (0, 0.308, -0.078), (0, 0.308, 0.044), (0.178, 0.172), wide=1.10, deep=1.32, soft=0.03),
    Flesh("pet_hips", (0, 0.212, -0.170), (0, 0.212, 0.150), (0.042, 0.042), wide=3.90, deep=1.9, soft=0.02),
    Flesh("pet_hips", (0, 0.238, -0.130), (0, 0.246, 0.110), (0.033, 0.033), wide=6.20, deep=5.4, soft=0.045),
    Flesh("pet_neck", (0, 0.232, 0.200), (0, 0.312, 0.362), (0.058, 0.046), soft=0.02, limb="neck", joins=0.004),
    Flesh("pet_head", (0, 0.334, 0.374), (0, 0.330, 0.416), (0.058, 0.049), wide=1.10, soft=0.02, limb="neck"),
    Flesh("pet_head", (0, 0.319, 0.424), (0, 0.310, 0.452), (0.039, 0.027), wide=1.08, soft=0.015, limb="neck"),
    Flesh("pet_tail_1", (0, 0.215, -0.285), (0, 0.165, -0.345), (0.026, 0.007), soft=0.01, limb="tail_1", joins=0.004),
    *_LEFT, *mirrored(_LEFT),
]

EYE = np.array([0.0510, 0.347, 0.406])


def _scutes() -> np.ndarray:
    """The middles of the shell's plates: five along the back, four down each
    side, and a row round the rim."""
    middle = [(0, 0.470, z) for z in (0.215, 0.105, -0.015, -0.135, -0.250)]
    middle[0], middle[-1] = (0, 0.420, 0.215), (0, 0.400, -0.262)
    side = [(way * x, y, z) for way in (1, -1) for x, y, z in (
        (0.140, 0.385, 0.165), (0.170, 0.400, 0.048), (0.170, 0.400, -0.075), (0.140, 0.380, -0.195))]
    rim = [(0.208 * np.sin(a), 0.236, 0.300 * np.cos(a) - 0.010) for a in np.radians(np.arange(9, 360, 18))]
    return np.array(middle + side + rim)


SCUTES = _scutes()


def _plates(at: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Which plate a point is on, how far it is from the middle, and from the edge."""
    d = np.sqrt((((at[:, None] - SCUTES[None]) * np.array([1.0, 1.15, 1.0])) ** 2).sum(axis=2))
    # The rim's plates are small, and keep to the rim.
    d[:, 13:] = d[:, 13:] * 1.25 + 0.030
    two = np.argsort(d, axis=1)[:, :2]
    near, next_ = np.take_along_axis(d, two, axis=1).T
    return two[:, 0], near, (next_ - near) / 2


def _on_shell(at: np.ndarray) -> np.ndarray:
    """1 on the upper shell. The skin's own limbs are never nearer to a point of it."""
    shell = np.min([f.far(at) for f in FLESH[:3]], axis=0)
    skin = np.min([f.far(at) for f in FLESH[3:]], axis=0)
    return ((shell < skin) & (at[:, 1] > 0.205)).astype(float)


def ruffle(at: np.ndarray) -> np.ndarray:
    """Every plate of the shell stands up a little in the middle."""
    plate, near, _ = _plates(at)
    return _on_shell(at) * np.where(plate < 13, 0.013 * np.clip(1 - (near / 0.075) ** 2, 0, 1), 0.002)


def coat(spot: paint.Spot) -> tuple[np.ndarray, np.ndarray]:
    at, up = spot.at, spot.up
    x, y, z = np.abs(at[:, 0]), at[:, 1], at[:, 2]
    fine, wide = paint.clouds(at * 95, 61, 2, 0.6), paint.clouds(at * 26, 62, 2)
    shell = _on_shell(at)

    # The skin: grey-olive, in pebbled scales that are largest on the forearms.
    size = np.where(y < 0.20, 0.017, 0.012)
    first, second, toss = paint.cells(at / size[:, None], 63)
    scale = second - first
    skin = np.clip(0.30 + 0.34 * paint.step(0.05, 0.40, scale) + 0.22 * (toss - 0.5) + 0.12 * fine + 0.16 * up, 0, 1)
    colour = paint.ramp(skin, 0x2B2013, 0x544326, 0x80693E, 0xA58C5A, 0xC9B27E)
    height = 0.0028 * paint.step(0.02, 0.35, scale)
    # Claws, and a pale beak.
    claw = paint.step(0.020, 0.014, y) * paint.step(0.012, 0.020, np.where(z > 0, z - 0.206, z + 0.186)) * (np.sin(x * 330) > -0.2)
    colour = paint.blend(colour, paint.tint(0xD8C9A2), claw * 0.95)
    beak = paint.step(0.428, 0.438, z)
    colour = paint.blend(colour, paint.ramp(0.5 + 0.5 * fine, 0x4A4330, 0x7A6E4C), beak * 0.7)

    # The shell: near black at the seams, honey in the middle, ringed as it grew.
    plate, near, edge = _plates(at)
    rim = plate >= 13
    # 0 at a plate's edge and 1 in its middle, in the plate's own shape.
    core = np.clip(2 * edge / np.maximum(near - np.where(rim, 0.030, 0) + 2 * edge, 1e-6), 0, 1)
    rings = np.sin(core * np.where(rim, 13, 24) + 1.2 * wide)
    rays = np.sin(np.arctan2(at[:, 1] - SCUTES[plate, 1] + 0.4 * at[:, 0], at[:, 2] - SCUTES[plate, 2]) * 7 + plate)
    tone = np.clip(0.10 + 0.80 * paint.step(0.10, 0.85, core) + 0.09 * rings + 0.10 * rays * paint.step(0.9, 0.4, core)
                   + 0.10 * fine + 0.10 * wide - 0.22 * paint.step(0.90, 0.98, core), 0, 1)
    horn = paint.ramp(tone, 0x19110B, 0x3E2A18, 0x72491F, 0xA87835, 0xD6AB5E)
    seam = paint.step(0.0065, 0.0020, edge + 0.0015 * fine)
    horn = paint.blend(horn, paint.tint(0x0F0B08), seam)
    moss = paint.step(0.016, 0.004, edge + 0.007 * wide) * paint.step(0.10, 0.55, up) * paint.step(0.10, 0.45, wide + 0.4 * fine)
    horn = paint.blend(horn, paint.ramp(0.5 + 0.5 * fine, 0x2F3A18, 0x5A6A2B, 0x86924A), moss * 0.85)
    colour = paint.blend(colour, horn, shell)
    height = height * (1 - shell) + shell * (0.0030 * paint.step(0.0, 0.010, edge) + 0.0009 * rings)
    # Underneath it is plain yellow horn.
    under = (np.min([f.far(at) for f in FLESH[:3]], axis=0) < np.min([f.far(at) for f in FLESH[3:]], axis=0)) & (shell == 0)
    colour = paint.blend(colour, paint.ramp(0.5 + 0.4 * wide, 0x4F3A1E, 0x86683A, 0xA98B55), under.astype(float))

    off = np.stack([x, y, z], axis=1) - EYE
    from_eye = np.sqrt((off[:, 0] / 0.0130) ** 2 + (off[:, 1] / 0.0095) ** 2 + (off[:, 2] / 0.0115) ** 2)
    colour = paint.blend(colour, paint.tint(0x2A271B), paint.step(1.55, 1.15, from_eye) * 0.8)
    colour = paint.blend(colour, paint.tint(0x0B0908), paint.step(1.05, 0.85, from_eye))
    shine = np.hypot(off[:, 1] - 0.0035, off[:, 2] - 0.0025)
    colour = paint.blend(colour, paint.tint(0xCFC6B8), paint.step(0.0030, 0.0018, shine) * paint.step(1.0, 0.8, from_eye))
    return height * (1 - paint.step(1.5, 1.1, from_eye)), colour


#: What it answers to in `design/research/Pets concept.png`, which nobody has approved.
LIKE = [(920, 180, 988, 262)]
#: Metres to a cell of the mesh, and pixels to a side of the painting.
CELL = 0.0165
PIXELS = 512
