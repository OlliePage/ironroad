"""The contract's registries (§2), as data, plus the small functions defined
directly on that data (§2.4, §3.4.3, §8.9, §11.5-adjacent lookups) and the
markdown table parser that lets `tests/test_registry.py` (T-REG-01) prove this
module has not drifted from `docs/character/character-contract.md`.

Every registry below is copied verbatim from the contract's §2 tables, in the
document's order. Order is contract (§10.2): never reorder, never renumber.
"""

from __future__ import annotations

import json
import re
from dataclasses import dataclass, field
from pathlib import Path
from types import MappingProxyType
from typing import Mapping

import numpy as np

from . import CONTRACT_VERSION
from . import mathutil

__all__ = [
    "CONTRACT_VERSION",
    "KEY_SCHEMA",
    "BODY_SHA256",
    "FPS",
    "DISPLAY_STEP",
    "QUANTUM_M",
    "SOFT_MAX_OFFSET",
    "CONTACT_RADIUS",
    "MIN_CONTACT",
    "RIGID_HELD_AXIS_EXTENT",
    "RIGID_SCALE_RANGE",
    "RIGID_ANISOTROPY_MAX",
    "RIGID_AFFINE_RESIDUAL",
    "HANG_BLEND",
    "COMPOSED_VS_WRAP_MAX",
    "TRANSMISSION_MIN",
    "COVERAGE_RAY_MAX",
    "CLEARANCE_MIN",
    "SOURCE_CLEARANCE",
    "GRAZE_MAX",
    "RENDER_VOLUME",
    "CAMP_THRESHOLDS_DEFAULT",
    "BODY_TRIANGLE_BUDGET",
    "MAX_MATERIALS",
    "MAX_TEXTURE",
    "MAX_GLB_BYTES",
    "BEARING_LAYER",
    "CLEARANCE_LAYER",
    "CARRY_HOLD",
    "SHARED_JOINTS",
    "STANCE_PAIRS",
    "DEFAULT_CONTACT_PAIRS",
    "CHAIN_LIMITS",
    "CAMP_MARKER_DISTANCES",
    "POOL_RADII",
    "HALO_RADIUS",
    "Skill",
    "Axis",
    "Channel",
    "ShapeKey",
    "Joint",
    "Socket",
    "Region",
    "Slot",
    "Feature",
    "Clip",
    "CampState",
    "AuraTier",
    "Loop",
    "CampProp",
    "SKILLS",
    "AXES",
    "CHANNELS",
    "SHAPE_KEYS",
    "JOINTS",
    "SOCKETS",
    "REGIONS",
    "SLOTS",
    "FEATURES",
    "CLIPS",
    "CAMP_STATES",
    "AURA_TIERS",
    "LOOPS",
    "CAMP_PROPS",
    "key_weights",
    "joint_index",
    "joint_by_name",
    "parent_index",
    "deforming_joints",
    "region_of_joint",
    "region_index",
    "triangle_region",
    "shared_joints",
    "socket_rotation",
    "slot_by_id",
    "clip_by_name",
    "camp_prop_by_id",
    "registries_from_markdown",
    "snapshot",
    "load_snapshot",
]

# --------------------------------------------------------------------------
# Constants
# --------------------------------------------------------------------------

KEY_SCHEMA = 1  # §9.3
BODY_SHA256 = None  # §3.0: unset while 1.0.0 ships the procedural exemplar

FPS = 30  # §1.1
DISPLAY_STEP = 25  # §9.2
QUANTUM_M = 1e-4  # §1.5: 0.1 mm
SOFT_MAX_OFFSET = 0.060  # §4.4.1 (T-GAR-05)
CONTACT_RADIUS = 0.060  # §4.4.2 contact-set radius
MIN_CONTACT = 8  # §4.4.2: fewer than this and the whole piece is the contact set
RIGID_HELD_AXIS_EXTENT = 0.040  # §4.4.2: an axis with less rest extent than this is held at 1
RIGID_SCALE_RANGE = (0.8, 1.9)  # §4.4.2 (T-GAR-07)
RIGID_ANISOTROPY_MAX = 1.50  # §4.4.2 (T-GAR-08)
RIGID_AFFINE_RESIDUAL = 0.0005  # §4.4.2 (T-GAR-08): 0.5 mm
HANG_BLEND = (0.060, 0.160)  # §4.4.3: lambda ramps from |d|=0.060 to |d|=0.160
COMPOSED_VS_WRAP_MAX = 0.005  # §4.4.1 (T-GAR-15): 5 mm
TRANSMISSION_MIN = 0.35  # §4.7 (T-GAR-12)
COVERAGE_RAY_MAX = 0.15  # §4.5
CLEARANCE_MIN = 0.002  # §4.6 (T-GAR-10): 2 mm at every grid sample
SOURCE_CLEARANCE = (-0.001, 0.002)  # §4.2 (T-GAR-03): >= -1 mm hidden, >= +2 mm elsewhere
GRAZE_MAX = 0.05  # §8.9 rule 4: total intersection length per region pair

# §1.6: x, y, z ranges in metres that every conforming asset stays inside.
RENDER_VOLUME = ((-1.20, 1.20), (-0.05, 2.20), (-1.20, 1.20))

# §2.11 / §9.6 default camp-state thresholds, in idle days.
CAMP_THRESHOLDS_DEFAULT = {
    "standing": 0,
    "restless": 2,
    "seated": 4,
    "unpacked": 7,
    "fire": 14,
    "camped": 21,
}

BODY_TRIANGLE_BUDGET = 30000  # §3.1 (T-BDY-01)

MAX_MATERIALS = {"garment": 4, "prop": 2}  # §4.2
MAX_TEXTURE = 1024  # §4.2: embedded PNG side, pixels
MAX_GLB_BYTES = 4_000_000  # §4.2 (T-GAR-14)


# --------------------------------------------------------------------------
# Registry dataclasses
# --------------------------------------------------------------------------


@dataclass(frozen=True)
class Skill:
    id: str
    group: str


@dataclass(frozen=True)
class Axis:
    id: str
    driven_by: str


@dataclass(frozen=True)
class Channel:
    id: str
    type: str  # geometry | pose | material | light


@dataclass(frozen=True)
class ShapeKey:
    name: str
    support: tuple[str, ...]
    required: bool


@dataclass(frozen=True)
class Joint:
    name: str
    parent: str | None
    position: tuple[float, float, float]


@dataclass(frozen=True)
class Socket:
    name: str
    parent: str
    position: tuple[float, float, float]
    y_axis: tuple[float, float, float]
    z_axis: tuple[float, float, float]


@dataclass(frozen=True)
class Region:
    id: str
    joints: tuple[str, ...]
    adjacent: tuple[str, ...]


Envelope = tuple[tuple[float, float], tuple[float, float], tuple[float, float]]


@dataclass(frozen=True)
class Slot:
    id: str
    kind: str
    sockets: tuple[str, ...]
    silhouette: bool
    depth_mm: int
    budget: int
    envelope_space: str  # 'canonical' | 'socket'
    envelope: Envelope


@dataclass(frozen=True)
class Feature:
    id: str
    anchor: str
    hidden_by_slots: tuple[str, ...]
    unconditional_slots: tuple[str, ...]


@dataclass(frozen=True)
class Clip:
    name: str
    kind: str
    frames: int
    markers: Mapping[str, int]
    root_motion_z: float

    def __post_init__(self) -> None:
        # QA: a frozen dataclass only prevents reassigning the attribute; a
        # plain dict value would still be mutable in place. Store an
        # immutable view instead.
        object.__setattr__(self, "markers", MappingProxyType(dict(self.markers)))


@dataclass(frozen=True)
class CampState:
    id: str
    after: str | None
    threshold_days: int
    idle_clip: str
    enter_clip: str | None
    rise_clip: str | None
    props: tuple[str, ...]


@dataclass(frozen=True)
class AuraTier:
    id: str
    level_min: int
    level_max: int
    layers: tuple[str, ...]


@dataclass(frozen=True)
class Loop:
    id: str
    region: str
    kind: str  # 'y': plane y = joint.y + offset; 'bone': perpendicular at fraction
    # `offset` along joint -> child, axes ('z', 'uxz')
    joint: str
    offset: float
    axes: tuple[str, ...]


@dataclass(frozen=True)
class CampProp:
    id: str
    socket: str
    depth_mm: int
    budget: int
    envelope: Envelope


# --------------------------------------------------------------------------
# §2.1 Skills
# --------------------------------------------------------------------------

SKILLS: tuple[Skill, ...] = (
    Skill("chest", "lifting, upper"),
    Skill("back", "lifting, upper"),
    Skill("shoulders", "lifting, upper"),
    Skill("biceps", "lifting, upper"),
    Skill("triceps", "lifting, upper"),
    Skill("forearms", "lifting, upper"),
    Skill("quads", "lifting, lower"),
    Skill("hamstrings", "lifting, lower"),
    Skill("glutes", "lifting, lower"),
    Skill("calves", "lifting, lower"),
    Skill("core", "trunk"),
    Skill("endurance", "cardio"),
    Skill("conditioning", "cardio"),
    Skill("flexibility", "passive"),
    Skill("prayer", "passive"),
)

# --------------------------------------------------------------------------
# §2.2 Axes (reported, not consumed)
# --------------------------------------------------------------------------

AXES: tuple[Axis, ...] = (
    Axis("mass", "mean of lifting #0-#9"),
    Axis("leanness", "endurance, conditioning"),
    Axis("proportion", "upper six against lower four; 500 is balanced"),
    Axis("bearing", "core, flexibility"),
    Axis("weathering", "endurance"),
)

# --------------------------------------------------------------------------
# §2.3 Channels
# --------------------------------------------------------------------------

CHANNELS: tuple[Channel, ...] = (
    Channel("mass_upper", "geometry"),
    Channel("mass_lower", "geometry"),
    Channel("lean", "geometry"),
    Channel("bearing", "pose"),
    Channel("weathering", "material"),
    Channel("prayer", "light"),
)

# --------------------------------------------------------------------------
# §2.4 Shape keys
# --------------------------------------------------------------------------

_SUPPORT_MASS_UPPER = (
    "neck",
    "torso_upper",
    "torso_lower",
    "upper_arm_L",
    "upper_arm_R",
    "forearm_L",
    "forearm_R",
)
_SUPPORT_MASS_LOWER = (
    "torso_lower",
    "pelvis",
    "thigh_L",
    "thigh_R",
    "shin_L",
    "shin_R",
)
_SUPPORT_LEAN = (
    "neck",
    "torso_upper",
    "torso_lower",
    "pelvis",
    "upper_arm_L",
    "forearm_L",
    "upper_arm_R",
    "forearm_R",
    "thigh_L",
    "shin_L",
    "thigh_R",
    "shin_R",
)

SHAPE_KEYS: tuple[ShapeKey, ...] = (
    ShapeKey("ir_mass_upper", _SUPPORT_MASS_UPPER, True),
    ShapeKey("ir_mass_lower", _SUPPORT_MASS_LOWER, True),
    ShapeKey("ir_lean", _SUPPORT_LEAN, True),
    ShapeKey("ir_mass_upper_x_lean", _SUPPORT_MASS_UPPER, True),
    ShapeKey("ir_mass_lower_x_lean", _SUPPORT_MASS_LOWER, True),
    ShapeKey("ir_mass_upper_h", _SUPPORT_MASS_UPPER, False),
    ShapeKey("ir_mass_lower_h", _SUPPORT_MASS_LOWER, False),
)

# --------------------------------------------------------------------------
# §2.5 Joints
# --------------------------------------------------------------------------

JOINTS: tuple[Joint, ...] = (
    Joint("root", None, (0.000, 0.000, 0.000)),
    Joint("hips", "root", (0.000, 0.960, 0.000)),
    Joint("spine_01", "hips", (0.000, 1.060, 0.000)),
    Joint("spine_02", "spine_01", (0.000, 1.180, 0.000)),
    Joint("spine_03", "spine_02", (0.000, 1.320, 0.000)),
    Joint("neck", "spine_03", (0.000, 1.500, 0.000)),
    Joint("head", "neck", (0.000, 1.580, 0.000)),
    Joint("shoulder_L", "spine_03", (0.030, 1.470, 0.020)),
    Joint("upper_arm_L", "shoulder_L", (0.200, 1.460, 0.000)),
    Joint("lower_arm_L", "upper_arm_L", (0.405, 1.255, 0.000)),
    Joint("hand_L", "lower_arm_L", (0.589, 1.071, 0.000)),
    Joint("shoulder_R", "spine_03", (-0.030, 1.470, 0.020)),
    Joint("upper_arm_R", "shoulder_R", (-0.200, 1.460, 0.000)),
    Joint("lower_arm_R", "upper_arm_R", (-0.405, 1.255, 0.000)),
    Joint("hand_R", "lower_arm_R", (-0.589, 1.071, 0.000)),
    Joint("upper_leg_L", "hips", (0.100, 0.940, 0.000)),
    Joint("lower_leg_L", "upper_leg_L", (0.100, 0.500, 0.000)),
    Joint("foot_L", "lower_leg_L", (0.100, 0.080, 0.000)),
    Joint("toes_L", "foot_L", (0.100, 0.020, 0.140)),
    Joint("upper_leg_R", "hips", (-0.100, 0.940, 0.000)),
    Joint("lower_leg_R", "upper_leg_R", (-0.100, 0.500, 0.000)),
    Joint("foot_R", "lower_leg_R", (-0.100, 0.080, 0.000)),
    Joint("toes_R", "foot_R", (-0.100, 0.020, 0.140)),
    Joint("cape_01", "spine_03", (0.000, 1.440, -0.100)),
    Joint("cape_02", "cape_01", (0.000, 1.120, -0.150)),
    Joint("cape_03", "cape_02", (0.000, 0.800, -0.170)),
)

# --------------------------------------------------------------------------
# §2.6 Sockets
# --------------------------------------------------------------------------

_AXIS_X = (1.0, 0.0, 0.0)
_AXIS_Y = (0.0, 1.0, 0.0)
_AXIS_Z = (0.0, 0.0, 1.0)

SOCKETS: tuple[Socket, ...] = (
    Socket("socket_ground", "root", (0.0, 0.0, 0.0), _AXIS_Y, _AXIS_Z),
    Socket("socket_head", "head", (0.0, 1.690, 0.0), _AXIS_Y, _AXIS_Z),
    Socket("socket_halo", "head", (0.0, 1.700, -0.020), _AXIS_Y, _AXIS_Z),
    Socket("socket_cape", "spine_03", (0.0, 1.440, -0.080), _AXIS_Y, _AXIS_Z),
    Socket("socket_neck", "spine_03", (0.0, 1.420, 0.070), _AXIS_Y, _AXIS_Z),
    Socket("socket_ammunition", "spine_03", (-0.100, 1.400, -0.140), _AXIS_Y, _AXIS_Z),
    # §2.6: "a weapon authored with its grip at the origin and its tip along
    # +Y stands upright" -- the socket's axes are the canonical axes (§13.16).
    Socket("socket_weapon", "hand_R", (-0.639, 1.021, 0.000), _AXIS_Y, _AXIS_Z),
    Socket("socket_body", "spine_02", (0.0, 1.250, 0.0), _AXIS_Y, _AXIS_Z),
    Socket("socket_shield", "lower_arm_L", (0.532, 1.198, 0.000), (-0.7071, 0.7071, 0.0), (0.7071, 0.7071, 0.0)),
    Socket("socket_legs", "hips", (0.0, 0.960, 0.0), _AXIS_Y, _AXIS_Z),
    Socket("socket_hands_L", "hand_L", (0.589, 1.071, 0.0), _AXIS_Y, _AXIS_Z),
    Socket("socket_hands_R", "hand_R", (-0.589, 1.071, 0.0), _AXIS_Y, _AXIS_Z),
    Socket("socket_feet_L", "foot_L", (0.100, 0.080, 0.0), _AXIS_Y, _AXIS_Z),
    Socket("socket_feet_R", "foot_R", (-0.100, 0.080, 0.0), _AXIS_Y, _AXIS_Z),
    Socket("socket_ring", "hand_L", (0.660, 1.000, 0.010), _AXIS_Y, _AXIS_Z),
    Socket("socket_pack", "spine_03", (0.0, 1.240, -0.160), _AXIS_Y, _AXIS_Z),
    Socket("socket_pet", "root", (0.350, 0.0, -0.900), _AXIS_Y, _AXIS_Z),
    Socket("socket_fire", "root", (0.550, 0.0, 0.300), _AXIS_Y, _AXIS_Z),
    Socket("socket_bedroll", "root", (-0.600, 0.0, -0.100), _AXIS_Y, _AXIS_Z),
    Socket("socket_pack_ground", "root", (0.450, 0.0, -0.350), _AXIS_Y, _AXIS_Z),
)

# --------------------------------------------------------------------------
# §2.7 Body regions
# --------------------------------------------------------------------------

REGIONS: tuple[Region, ...] = (
    Region("head", ("head",), ("neck",)),
    Region("neck", ("neck",), ("head", "torso_upper")),
    Region(
        "torso_upper",
        ("spine_02", "spine_03", "shoulder_L", "shoulder_R"),
        ("neck", "torso_lower", "upper_arm_L", "upper_arm_R"),
    ),
    Region("torso_lower", ("spine_01",), ("torso_upper", "pelvis")),
    Region("pelvis", ("hips",), ("torso_lower", "thigh_L", "thigh_R")),
    Region("upper_arm_L", ("upper_arm_L",), ("torso_upper", "forearm_L")),
    Region("forearm_L", ("lower_arm_L",), ("upper_arm_L", "hand_L")),
    Region("hand_L", ("hand_L",), ("forearm_L",)),
    Region("upper_arm_R", ("upper_arm_R",), ("torso_upper", "forearm_R")),
    Region("forearm_R", ("lower_arm_R",), ("upper_arm_R", "hand_R")),
    Region("hand_R", ("hand_R",), ("forearm_R",)),
    Region("thigh_L", ("upper_leg_L",), ("pelvis", "shin_L")),
    Region("shin_L", ("lower_leg_L",), ("thigh_L", "foot_L")),
    Region("foot_L", ("foot_L", "toes_L"), ("shin_L",)),
    Region("thigh_R", ("upper_leg_R",), ("pelvis", "shin_R")),
    Region("shin_R", ("lower_leg_R",), ("thigh_R", "foot_R")),
    Region("foot_R", ("foot_R", "toes_R"), ("shin_R",)),
)

# --------------------------------------------------------------------------
# §2.8 Equipment slots
# --------------------------------------------------------------------------

SLOTS: tuple[Slot, ...] = (
    Slot("head", "garment", ("socket_head",), True, 7, 2500,
         "canonical", ((-0.30, 0.30), (1.40, 2.10), (-0.30, 0.30))),
    Slot("cape", "garment", ("socket_cape",), True, 9, 3000,
         "canonical", ((-0.60, 0.60), (0.05, 2.10), (-0.60, 0.15))),
    Slot("neck", "prop", ("socket_neck",), False, 6, 2000,
         "socket", ((-0.20, 0.20), (-0.22, 0.13), (-0.22, 0.08))),
    Slot("ammunition", "prop", ("socket_ammunition",), False, 8, 2000,
         "socket", ((-0.30, 0.35), (-0.50, 0.50), (-0.31, 0.19))),
    Slot("weapon", "prop", ("socket_weapon",), True, 11, 2000,
         "socket", ((-0.20, 0.20), (-0.30, 1.00), (-0.20, 0.20))),
    Slot("body", "garment", ("socket_body",), True, 2, 6000,
         "canonical", ((-0.75, 0.75), (0.70, 1.62), (-0.35, 0.35))),
    Slot("shield", "prop", ("socket_shield",), True, 10, 2000,
         "socket", ((-0.35, 0.35), (-0.35, 0.35), (-0.05, 0.20))),
    Slot("legs", "garment", ("socket_legs",), True, 1, 4000,
         "canonical", ((-0.45, 0.45), (0.00, 1.15), (-0.35, 0.35))),
    Slot("hands", "garment", ("socket_hands_L", "socket_hands_R"), True, 4, 1500,
         "canonical", ((-0.90, 0.90), (0.80, 1.35), (-0.20, 0.20))),
    Slot("feet", "garment", ("socket_feet_L", "socket_feet_R"), True, 3, 1500,
         "canonical", ((-0.35, 0.35), (0.00, 0.35), (-0.20, 0.35))),
    Slot("ring", "prop", ("socket_ring",), False, 5, 500,
         "socket", ((-0.025, 0.025), (-0.025, 0.025), (-0.025, 0.025))),
)

# --------------------------------------------------------------------------
# §2.9 Occludable features
# --------------------------------------------------------------------------

FEATURES: tuple[Feature, ...] = (
    Feature("halo", "socket_halo", ("head", "cape"), ("head",)),
)

# --------------------------------------------------------------------------
# §2.10 Animation clips
# --------------------------------------------------------------------------


def _mk_markers(pairs: dict[str, int]) -> MappingProxyType:
    return MappingProxyType(dict(pairs))


_WALK_MARKERS = {"contact_L": 0, "passing_L": 8, "contact_R": 16, "passing_R": 24}

CLIPS: tuple[Clip, ...] = (
    Clip("idle_stand", "loop", 120, {}, 0.0),
    Clip("idle_restless", "loop", 240, {}, 0.0),
    Clip("walk", "loop", 32, dict(_WALK_MARKERS), 1.280),
    Clip("walk_heavy", "loop", 32, dict(_WALK_MARKERS), 1.180),
    Clip("walk_light", "loop", 32, dict(_WALK_MARKERS), 1.360),
    Clip("sit_down", "once", 45, {}, 0.0),
    Clip("idle_seated", "loop", 120, {}, 0.0),
    Clip("unpack", "once", 60, {"pack_down": 40}, 0.0),
    Clip("idle_unpacked", "loop", 120, {}, 0.0),
    Clip("light_fire", "once", 75, {"fire_on": 55}, 0.0),
    Clip("idle_fire", "loop", 120, {}, 0.0),
    Clip("make_camp", "once", 90, {"bedroll_out": 70}, 0.0),
    Clip("idle_camped", "loop", 180, {}, 0.0),
    Clip("rise_seated", "once", 40, {}, 0.0),
    Clip("rise_unpacked", "once", 60, {"pack_up": 35}, 0.0),
    Clip("rise_fire", "once", 75, {"fire_out": 25, "pack_up": 55}, 0.0),
    Clip("rise_camped", "once", 100, {"bedroll_in": 25, "fire_out": 50, "pack_up": 80}, 0.0),
)

# --------------------------------------------------------------------------
# §2.11 Camp states
# --------------------------------------------------------------------------

CAMP_STATES: tuple[CampState, ...] = (
    CampState("standing", None, 0, "idle_stand", None, None, ("pack_worn",)),
    CampState("restless", "standing", 2, "idle_restless", "crossfade", "crossfade", ("pack_worn",)),
    CampState("seated", "restless", 4, "idle_seated", "sit_down", "rise_seated", ("pack_worn",)),
    CampState("unpacked", "seated", 7, "idle_unpacked", "unpack", "rise_unpacked", ("pack_ground",)),
    CampState("fire", "unpacked", 14, "idle_fire", "light_fire", "rise_fire", ("pack_ground", "fire")),
    CampState("camped", "fire", 21, "idle_camped", "make_camp", "rise_camped", ("pack_ground", "fire", "bedroll")),
)

# --------------------------------------------------------------------------
# §2.12 Aura tiers
# --------------------------------------------------------------------------

AURA_TIERS: tuple[AuraTier, ...] = (
    AuraTier("pool", 1, 19, ("pool",)),
    AuraTier("rim", 20, 49, ("pool", "rim")),
    AuraTier("motes", 50, 79, ("pool", "rim", "motes")),
    AuraTier("cast", 80, 98, ("pool", "rim", "motes", "cast")),
    AuraTier("halo", 99, 99, ("pool", "rim", "motes", "cast", "halo")),
)

# --------------------------------------------------------------------------
# §2.13 Measurement loops
# --------------------------------------------------------------------------

LOOPS: tuple[Loop, ...] = (
    Loop("neck", "neck", "y", "neck", 0.040, ("x",)),
    Loop("shoulders", "torso_upper", "y", "spine_03", 0.120, ("x",)),
    Loop("chest", "torso_upper", "y", "spine_03", 0.0, ("x", "z")),
    Loop("waist", "torso_lower", "y", "spine_01", 0.0, ("x", "z")),
    Loop("hips", "pelvis", "y", "hips", 0.0, ("x", "z")),
    Loop("upper_arm_L", "upper_arm_L", "bone", "upper_arm_L", 0.45, ("z", "uxz")),
    Loop("forearm_L", "forearm_L", "bone", "lower_arm_L", 0.50, ("z", "uxz")),
    Loop("thigh_L", "thigh_L", "y", "upper_leg_L", -0.190, ("x", "z")),
    Loop("calf_L", "shin_L", "y", "lower_leg_L", -0.140, ("x", "z")),
)

# --------------------------------------------------------------------------
# §2.14 Camp props
# --------------------------------------------------------------------------

CAMP_PROPS: tuple[CampProp, ...] = (
    CampProp("pack_worn", "socket_pack", 3, 800,
             ((-0.20, 0.20), (-0.25, 0.25), (-0.25, 0.02))),
    CampProp("pack_ground", "socket_pack_ground", 0, 800,
             ((-0.25, 0.25), (0.0, 0.45), (-0.25, 0.25))),
    CampProp("fire", "socket_fire", 0, 600,
             ((-0.35, 0.35), (0.0, 0.60), (-0.35, 0.35))),
    CampProp("bedroll", "socket_bedroll", 0, 400,
             ((-0.40, 0.40), (0.0, 0.15), (-0.85, 0.85))),
)

# --------------------------------------------------------------------------
# §8.5 Bearing layer
# --------------------------------------------------------------------------

# (joint, axis, degrees at b = 0); additive rotation of degrees * (1 - b).
BEARING_LAYER: tuple[tuple[str, str, float], ...] = (
    ("spine_01", "+X", 4.0),
    ("spine_02", "+X", 3.0),
    ("spine_03", "+X", 2.0),
    ("neck", "+X", -3.0),
    ("head", "+X", -4.0),
    ("shoulder_L", "+Y", -6.0),
    ("shoulder_R", "+Y", 6.0),
)

# --------------------------------------------------------------------------
# §8.6 Clearance layer
# --------------------------------------------------------------------------

# (joint, axis, degrees at channel 1000, scaled by channel weight).
CLEARANCE_LAYER: tuple[tuple[str, str, float, str], ...] = (
    ("upper_arm_L", "+Z", 10.0, "mu"),
    ("upper_arm_R", "+Z", -10.0, "mu"),
    ("upper_leg_L", "+Z", 4.0, "ml"),
    ("upper_leg_R", "+Z", -4.0, "ml"),
)

# §8.3 A weapon in hand on the walk: (joint, degrees about +X, +Y and +Z, X first).
# They stand in for the clip's own turns of these joints. The forearm points
# ahead and down and the weapon stands nearly upright, a little out and forward.
CARRY_HOLD: tuple[tuple[str, tuple[float, float, float]], ...] = (
    ("upper_arm_R", (0.0, 0.0, 12.0)),
    ("lower_arm_R", (-3.0, 62.0, 17.0)),
    ("hand_R", (29.0, 26.0, 7.0)),
)

# --------------------------------------------------------------------------
# §8.7 The drape chain
# --------------------------------------------------------------------------

CHAIN_LIMITS = {
    "swing_deg": (-3.0, 45.0),
    "sway_deg": (-20.0, 20.0),
}

# --------------------------------------------------------------------------
# §8.2 Camp marker distances: marker name -> (socket, max distance in metres)
# --------------------------------------------------------------------------

CAMP_MARKER_DISTANCES: dict[str, tuple[str, float]] = {
    "pack_down": ("socket_pack_ground", 0.45),
    "pack_up": ("socket_pack_ground", 0.45),
    "fire_on": ("socket_fire", 0.45),
    "fire_out": ("socket_fire", 0.45),
    "bedroll_out": ("socket_bedroll", 0.55),
    "bedroll_in": ("socket_bedroll", 0.55),
}

# --------------------------------------------------------------------------
# §6 Aura sizes
# --------------------------------------------------------------------------

# Pool base radii in metres, before the `(1 + 0.5*a)` growth of §6: major
# along +X, minor along +Z.
POOL_RADII = {"x": 0.48, "z": 0.36}
HALO_RADIUS = 0.26  # §6: flat disc billboard radius, metres

# --------------------------------------------------------------------------
# §8.9: the self-intersection rule's exemptions
# --------------------------------------------------------------------------

# Rule 1, adjacent-pair table: frozenset({region_a, region_b}) -> ((joint, radius),).
# r = 0.25 m for the torso_upper/upper_arm pairs, 0.08 m otherwise.
SHARED_JOINTS: dict[frozenset[str], tuple[tuple[str, float], ...]] = {
    frozenset({"head", "neck"}): (("head", 0.08),),
    frozenset({"neck", "torso_upper"}): (("neck", 0.08),),
    frozenset({"torso_upper", "torso_lower"}): (("spine_02", 0.08),),
    frozenset({"torso_lower", "pelvis"}): (("spine_01", 0.08),),
    frozenset({"torso_upper", "upper_arm_L"}): (("upper_arm_L", 0.25),),
    frozenset({"torso_upper", "upper_arm_R"}): (("upper_arm_R", 0.25),),
    frozenset({"upper_arm_L", "forearm_L"}): (("lower_arm_L", 0.08),),
    frozenset({"forearm_L", "hand_L"}): (("hand_L", 0.08),),
    frozenset({"upper_arm_R", "forearm_R"}): (("lower_arm_R", 0.08),),
    frozenset({"forearm_R", "hand_R"}): (("hand_R", 0.08),),
    frozenset({"pelvis", "thigh_L"}): (("upper_leg_L", 0.08),),
    frozenset({"thigh_L", "shin_L"}): (("lower_leg_L", 0.08),),
    frozenset({"shin_L", "foot_L"}): (("foot_L", 0.08),),
    frozenset({"pelvis", "thigh_R"}): (("upper_leg_R", 0.08),),
    frozenset({"thigh_R", "shin_R"}): (("lower_leg_R", 0.08),),
    frozenset({"shin_R", "foot_R"}): (("foot_R", 0.08),),
}

# Rule 2: stance pairs -- (regions, candidate joints, radius).
STANCE_PAIRS: tuple[tuple[frozenset[str], tuple[str, ...], float], ...] = (
    (frozenset({"thigh_L", "thigh_R"}), ("hips",), 0.30),
    (frozenset({"shin_L", "shin_R"}), ("lower_leg_L", "lower_leg_R"), 0.20),
)

# Rule 3: the reference clips' declared contact pairs, for clips 5-16 (the
# camp set, §2.10).
DEFAULT_CONTACT_PAIRS: tuple[frozenset[str], ...] = (
    frozenset({"shin_L", "shin_R"}),
    frozenset({"foot_L", "foot_R"}),
    frozenset({"thigh_L", "shin_L"}),
    frozenset({"thigh_R", "shin_R"}),
    frozenset({"foot_L", "thigh_R"}),
    frozenset({"foot_R", "thigh_L"}),
    frozenset({"foot_L", "shin_R"}),
    frozenset({"foot_R", "shin_L"}),
    frozenset({"hand_L", "thigh_L"}),
    frozenset({"hand_R", "thigh_R"}),
    frozenset({"torso_lower", "thigh_L"}),
    frozenset({"torso_lower", "thigh_R"}),
    frozenset({"torso_upper", "thigh_L"}),
    frozenset({"torso_upper", "thigh_R"}),
    frozenset({"forearm_L", "thigh_L"}),
    frozenset({"forearm_R", "thigh_R"}),
    frozenset({"hand_L", "shin_L"}),
    frozenset({"hand_R", "shin_R"}),
    frozenset({"pelvis", "shin_L"}),
    frozenset({"pelvis", "shin_R"}),
    frozenset({"pelvis", "torso_lower"}),
)


# --------------------------------------------------------------------------
# Lookups
# --------------------------------------------------------------------------

_JOINT_BY_NAME: dict[str, Joint] = {j.name: j for j in JOINTS}
_JOINT_INDEX: dict[str, int] = {j.name: i for i, j in enumerate(JOINTS)}
_REGION_BY_ID: dict[str, Region] = {r.id: r for r in REGIONS}
_REGION_INDEX: dict[str, int] = {r.id: i for i, r in enumerate(REGIONS)}
_SLOT_BY_ID: dict[str, Slot] = {s.id: s for s in SLOTS}
_CLIP_BY_NAME: dict[str, Clip] = {c.name: c for c in CLIPS}
_CAMP_PROP_BY_ID: dict[str, CampProp] = {p.id: p for p in CAMP_PROPS}
_JOINT_TO_REGION: dict[str, str] = {
    joint_name: region.id for region in REGIONS for joint_name in region.joints
}
_DEFORMING_JOINTS: tuple[str, ...] = tuple(
    j.name for j in JOINTS if j.name != "root" and not j.name.startswith("cape_")
)


def key_weights(mu: float, ml: float, le: float, present: set[str]) -> dict[str, float]:
    """Weight of every key in `present`, from the continuous channel weights (§2.4, §3.4.3)."""
    weights: dict[str, float] = {}

    if "ir_mass_upper_h" in present:
        weights["ir_mass_upper_h"] = 1.0 - abs(2.0 * mu - 1.0)
        weights["ir_mass_upper"] = max(0.0, 2.0 * mu - 1.0)
    else:
        weights["ir_mass_upper"] = mu

    if "ir_mass_lower_h" in present:
        weights["ir_mass_lower_h"] = 1.0 - abs(2.0 * ml - 1.0)
        weights["ir_mass_lower"] = max(0.0, 2.0 * ml - 1.0)
    else:
        weights["ir_mass_lower"] = ml

    weights["ir_lean"] = le
    weights["ir_mass_upper_x_lean"] = mu * le
    weights["ir_mass_lower_x_lean"] = ml * le

    return {name: w for name, w in weights.items() if name in present}


def joint_index(name: str) -> int:
    """Ordinal position of joint `name` in JOINTS."""
    return _JOINT_INDEX[name]


def joint_by_name(name: str) -> Joint:
    """The Joint named `name`."""
    return _JOINT_BY_NAME[name]


def parent_index(i: int) -> int:
    """Ordinal position of JOINTS[i]'s parent, or -1 if `i` is the root."""
    parent = JOINTS[i].parent
    return -1 if parent is None else _JOINT_INDEX[parent]


def deforming_joints() -> tuple[str, ...]:
    """The 22 deforming joints of §2.5 (all joints except `root` and `cape_01..03`)."""
    return _DEFORMING_JOINTS


def region_of_joint(joint_name: str) -> str:
    """The §2.7 region id whose dominant-joint column names `joint_name`."""
    return _JOINT_TO_REGION[joint_name]


def region_index(id: str) -> int:
    """Ordinal position of region `id` in REGIONS."""
    return _REGION_INDEX[id]


def triangle_region(vertex_regions) -> int:
    """A triangle's region: the region held by 2+ of its 3 vertices, else the lowest ordinal (§2.7)."""
    a, b, c = (int(v) for v in vertex_regions)
    if a == b or a == c:
        return a
    if b == c:
        return b
    return min(a, b, c)


def shared_joints(region_a: str, region_b: str) -> tuple[tuple[str, float], ...]:
    """(joint, radius) candidates the §8.9 rule-1 exemption admits for this region pair; () if none."""
    if region_a == region_b:
        region = _REGION_BY_ID[region_a]
        return tuple((j, 0.08) for j in region.joints)
    return SHARED_JOINTS.get(frozenset({region_a, region_b}), ())


def socket_rotation(name: str) -> np.ndarray:
    """Unit quaternion `(x, y, z, w)` for socket `name`'s rest orientation, from its y_axis/z_axis."""
    socket = next(s for s in SOCKETS if s.name == name)
    y_axis = np.asarray(socket.y_axis, dtype=np.float64)
    z_axis = np.asarray(socket.z_axis, dtype=np.float64)
    y_axis = y_axis / np.linalg.norm(y_axis)
    z_axis = z_axis / np.linalg.norm(z_axis)
    x_axis = np.cross(y_axis, z_axis)  # local +X is +Y x +Z (§2.6)
    x_axis = x_axis / np.linalg.norm(x_axis)
    # Re-orthogonalise z against x, y to guard against any input rounding.
    z_axis = np.cross(x_axis, y_axis)
    matrix = np.stack([x_axis, y_axis, z_axis], axis=-1)  # columns are the local axes in world space
    return mathutil.q_from_matrix(matrix)


def slot_by_id(id: str) -> Slot:
    """The Slot with id `id`."""
    return _SLOT_BY_ID[id]


def clip_by_name(name: str) -> Clip:
    """The Clip named `name`."""
    return _CLIP_BY_NAME[name]


def camp_prop_by_id(id: str) -> CampProp:
    """The CampProp with id `id`."""
    return _CAMP_PROP_BY_ID[id]


# --------------------------------------------------------------------------
# Markdown registry parser (T-REG-01)
# --------------------------------------------------------------------------

_SECTION_HEADING_RE = re.compile(r"^### (\d+\.\d+)\b")


def registries_from_markdown(path) -> dict[str, list[dict]]:
    """Parse every `### n.n` table of the contract at `path` into `{"n.n": [{header: cell, ...}, ...]}`.

    Cell text is stripped and internal whitespace is collapsed to a single
    space; the minus sign U+2212 ("−") is normalised to ASCII "-". Only
    the first table under each heading is parsed. This covers every §2.n
    registry table as well as the §8.5 and §8.6 pose-layer tables.
    """
    lines = Path(path).read_text(encoding="utf-8").splitlines()
    sections: dict[str, list[dict]] = {}
    current: str | None = None
    i = 0
    n = len(lines)
    while i < n:
        line = lines[i]
        heading = _SECTION_HEADING_RE.match(line)
        if heading:
            current = heading.group(1)
            i += 1
            continue
        if current is not None and current not in sections and line.strip().startswith("|"):
            table_lines = []
            while i < n and lines[i].strip().startswith("|"):
                table_lines.append(lines[i])
                i += 1
            sections[current] = _parse_markdown_table(table_lines)
            continue
        i += 1
    return sections


def _parse_markdown_table(table_lines: list[str]) -> list[dict]:
    header = _split_table_row(table_lines[0])
    rows = []
    # table_lines[1] is the "|---|---|...|" separator row.
    for line in table_lines[2:]:
        cells = _split_table_row(line)
        if len(cells) != len(header):
            continue
        rows.append(dict(zip(header, cells)))
    return rows


def _split_table_row(line: str) -> list[str]:
    line = line.strip()
    if line.startswith("|"):
        line = line[1:]
    if line.endswith("|"):
        line = line[:-1]
    return [_clean_cell(cell) for cell in line.split("|")]


def _clean_cell(cell: str) -> str:
    cell = cell.strip().replace("−", "-")
    return re.sub(r"\s+", " ", cell)


# --------------------------------------------------------------------------
# Snapshots (§10.2, T-REG-04)
# --------------------------------------------------------------------------

_SNAPSHOTS_DIR = Path(__file__).resolve().parent / "snapshots"


def snapshot() -> dict:
    """A JSON-safe dict naming every registry entry's name and ordinal position (§10.2)."""
    return {
        "contract": CONTRACT_VERSION,
        "skills": [s.id for s in SKILLS],
        "axes": [a.id for a in AXES],
        "channels": [c.id for c in CHANNELS],
        "shape_keys": [k.name for k in SHAPE_KEYS],
        "joints": [j.name for j in JOINTS],
        "sockets": [s.name for s in SOCKETS],
        "regions": [r.id for r in REGIONS],
        "slots": [s.id for s in SLOTS],
        "features": [f.id for f in FEATURES],
        "clips": [c.name for c in CLIPS],
        "camp_states": [c.id for c in CAMP_STATES],
        "aura_tiers": [a.id for a in AURA_TIERS],
        "loops": [l.id for l in LOOPS],
        "camp_props": [p.id for p in CAMP_PROPS],
    }


def load_snapshot(version: str) -> dict:
    """The frozen registry snapshot for contract `version` (§10.2)."""
    path = _SNAPSHOTS_DIR / f"contract_{version}.json"
    return json.loads(path.read_text(encoding="utf-8"))
