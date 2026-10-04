"""Procedural muscle heads: real geometry for the traveller's top stages (AD-040).

MakeHuman supplies the masses, but at the comic top of the ladder its targets,
scaled past 1, become smooth puffy volumes: it has nothing that separates one
muscle head from the next. This module models each head as a dome of
displacement along the surface normal, placed between anatomical landmarks
taken from the MakeHuman rig, so a level-99 arm has a deltoid with three
heads, a biceps peak, a triceps horseshoe and a forearm that tapers to the
wrist, each lit on its own crown with a crease where it meets its neighbour.

Placement. A limb head is a patch in the rest pose given as a span along a
bone chain (0 at the first bone's head, 1 at the last bone's tail) and a span
of angle round the limb (0 straight ahead, +90 the outer side, +-180 behind,
-90 the inner side). A torso head is a span of height and of angle round the
torso's vertical axis (0 straight ahead, 90 the flank, 180 the spine). Spans
are (low, crown, high), so a head can be fuller to one side, as a quad's
sweep is fuller low on the thigh.

Shape. Inside its span a head rises as (1 - r^2) ** edge, r the normalised
distance from its crown; an edge below 1 gives the steep, rounded side of a
contracted muscle. The heads of one skill are joined by their maximum, so
where two meet the surface dips to a crease between them, and a CREASE term
deepens that dip where two heads overlap: the drawn line of the approved art,
made in geometry.

Isolation. Every head belongs to exactly one skill, scales with that skill's
stage weight only (fading in over the upper stages, `fade`), and is
multiplied by a ramp of that skill's region membership that is zero outside
the region. A vertex outside a skill's region therefore never moves with it.

Heads are applied to the once-subdivided posed body (`subdiv.py`), fine enough
for a crease to be a pixel or two wide; the height is computed from the rest
pose, so it does not depend on the pose.
"""

from __future__ import annotations

from dataclasses import dataclass
from functools import lru_cache

import numpy as np

import mpfb_body as mb

# The heads arrive over the upper stages, so levels 1-60 keep their look.
FADE_FROM, FADE_FULL = 11 / 19, 1.0  # level 60 is stage weight 11/19
# Membership ramp: a head acts at full height once its skill owns this share
# of a vertex, and not at all where the skill owns none of it.
MEMBER_FULL = 0.35
CREASE = 0.9  # how far the surface dips where two heads of one skill overlap
# The thigh's heads are long and close together; full creases there read as
# stripes at pixel size, so they dip less.
SKILL_CREASE = {"quads": 0.55, "hamstrings": 0.55}


@dataclass(frozen=True)
class Head:
    skill: str
    frame: str  # a limb chain (CHAINS), "torso", or "top" (the shoulders' upper surface)
    along: tuple  # (low, crown, high): t along the chain, z on the torso, |x| on top (metres)
    around: tuple  # (low, crown, high): degrees round the limb or torso, z on top (cm)
    height: float  # metres at level 99
    edge: float = 0.8  # under 1: a steeper, rounder side
    flat: float = 1.0  # over 1: a flatter crown (a slab, like a pectoral)
    lean: float = 0.0  # the crown's "around" shifts by this per unit "along" (a fan or spiral)
    # Only the side below the crown ("along" low) has the steep edge; the
    # rest falls away gently (a pectoral's clean lower edge, soft above).
    sharp_low_only: bool = False


CHAINS = {
    "upperarm": ("upperarm01", "upperarm02"),
    "lowerarm": ("lowerarm01", "lowerarm02"),
    "upperleg": ("upperleg01", "upperleg02"),
    "lowerleg": ("lowerleg01", "lowerleg02"),
}

HEADS = (
    # Shoulders: the deltoid's three heads round the cap of the arm.
    Head("shoulders", "upperarm", (-0.24, 0.06, 0.46), (-75, -25, 22), 0.040, 1.0),
    Head("shoulders", "upperarm", (-0.32, 0.05, 0.52), (20, 78, 135), 0.068, 0.9),
    Head("shoulders", "upperarm", (-0.24, 0.06, 0.44), (125, 168, 215), 0.034, 1.0),
    # Biceps: the peak low and to the front; brachialis beside it at the elbow.
    Head("biceps", "upperarm", (0.18, 0.60, 0.95), (-62, -5, 52), 0.050, 0.65),
    Head("biceps", "upperarm", (0.55, 0.82, 0.99), (25, 55, 80), 0.016),
    # Triceps: the horseshoe at the back of the arm, lateral head outside and
    # back, long head behind and inside, medial head low on the inner side;
    # the flat tendon between them stays low.
    Head("triceps", "upperarm", (0.16, 0.45, 0.84), (90, 132, 180), 0.054, 0.9),
    Head("triceps", "upperarm", (0.20, 0.52, 0.90), (-215, -168, -122), 0.038),
    Head("triceps", "upperarm", (0.60, 0.82, 0.99), (-120, -85, -50), 0.016),
    # Forearms: brachioradialis and extensors on top near the elbow, flexors
    # beneath, all tapering to a slim wrist.
    Head("forearms", "lowerarm", (-0.03, 0.26, 0.86), (-25, 30, 90), 0.040, 1.0),
    Head("forearms", "lowerarm", (-0.03, 0.28, 0.80), (85, 135, 195), 0.026, 1.0),
    Head("forearms", "lowerarm", (-0.03, 0.26, 0.82), (-150, -80, -20), 0.030, 1.0),
    # Quads: vastus lateralis (the long outer sweep that gives the thigh its
    # width), rectus femoris down the front, vastus medialis (the teardrop
    # above the inner knee), the adductors filling the inner thigh.
    Head("quads", "upperleg", (-0.15, 0.32, 1.02), (40, 85, 135), 0.050, 0.7, 1.7, -25),
    Head("quads", "upperleg", (-0.02, 0.40, 0.90), (-25, 8, 40), 0.024, 0.7),
    Head("quads", "upperleg", (0.50, 0.86, 1.08), (-95, -50, -15), 0.046, 0.6),
    Head("quads", "upperleg", (-0.05, 0.25, 0.70), (-150, -108, -62), 0.036),
    # Hamstrings: biceps femoris outside, semitendinosus inside, split down the back.
    Head("hamstrings", "upperleg", (0.18, 0.55, 0.95), (110, 145, 182), 0.026),
    Head("hamstrings", "upperleg", (0.18, 0.55, 0.95), (-182, -145, -110), 0.022),
    # Calves: the gastrocnemius diamond high on the shin (the inner head lower
    # and fuller), soleus beneath it, tibialis anterior at the front.
    Head("calves", "lowerleg", (-0.14, 0.14, 0.60), (45, 95, 160), 0.052, 0.65),
    Head("calves", "lowerleg", (-0.12, 0.20, 0.64), (-165, -105, -50), 0.050, 0.65),
    Head("calves", "lowerleg", (0.25, 0.50, 0.85), (40, 95, 150), 0.025),
    Head("calves", "lowerleg", (0.25, 0.52, 0.85), (-150, -95, -40), 0.020),
    Head("calves", "lowerleg", (0.05, 0.30, 0.72), (-5, 25, 62), 0.012),
    # Chest: each pectoral one slab with a clean lower edge, fullest low and
    # out toward the arm, its upper edge running into the collarbone.
    Head("chest", "torso", (0.43, 0.49, 0.665), (1, 42, 95), 0.028, 0.45, 3.0, 0.0, True),
    # Back: lats fanning from the armpit down to the spine at the waist, the
    # upper trapezius rising to the neck, teres and infraspinatus on the
    # shoulder blade, the spinal erectors; serratus fingers on the flank.
    Head("back", "torso", (0.24, 0.40, 0.54), (80, 112, 150), 0.024, 0.7, 1.0, -150),
    Head("back", "torso", (0.12, 0.27, 0.44), (30, 58, 92), 0.026, 1.0, 1.5),
    Head("back", "top", (0.05, 0.12, 0.22), (60, 68, 80), 0.075, 0.8),
    Head("back", "torso", (0.50, 0.57, 0.63), (115, 145, 172), 0.018),
    Head("back", "torso", (0.20, 0.32, 0.46), (150, 168, 182), 0.016),
    Head("back", "torso", (0.415, 0.44, 0.465), (52, 64, 78), 0.008),
    Head("back", "torso", (0.385, 0.41, 0.435), (54, 66, 80), 0.008),
    # Glutes: gluteus maximus behind, medius on the side of the hip.
    Head("glutes", "torso", (-0.06, 0.06, 0.17), (105, 150, 185), 0.028),
    Head("glutes", "torso", (-0.06, 0.08, 0.19), (55, 90, 125), 0.035),
)


def fade(w: float) -> float:
    # Eased out: most of the carving has arrived by level 80, as in the
    # approved ladder, where 80 is nearly as big as 99.
    t = float(np.clip((w - FADE_FROM) / (FADE_FULL - FADE_FROM), 0.0, 1.0))
    return 1.0 - (1.0 - t) ** 2


def _span(x, lo, mid, hi):
    """Signed normalised distance from the crown: -1 at lo, 0 at mid, 1 at hi."""
    return np.where(x < mid, (x - mid) / (mid - lo), (x - mid) / (hi - mid))


def _wrap(a, centre):
    return (a - centre + 180.0) % 360.0 - 180.0 + centre


class Placement:
    """Rest-pose limb and torso coordinates of a set of points, computed once."""

    def __init__(self, body: mb.Body, P: np.ndarray):
        names = list(body.bones)
        self.side = np.where(P[:, 0] >= 0, 1, -1)
        self.limb = {}
        for frame, (a, b) in CHAINS.items():
            t = np.zeros(len(P))
            ang = np.zeros(len(P))
            for side, sign in (("L", 1), ("R", -1)):
                sel = self.side == sign
                h = body.bone_head[names.index(f"{a}.{side}")]
                e = body.bone_tail[names.index(f"{b}.{side}")]
                axis = e - h
                t[sel] = (P[sel] - h) @ axis / (axis @ axis)
                ang[sel] = mb.limb_angle(P[sel], h, e, side)
            self.limb[frame] = (t, ang)
        x, y, z = P[:, 0], P[:, 1], P[:, 2]
        spine_y = np.interp(z, [0.15, 0.30, 0.50, 0.72], [0.0, 0.02, 0.05, 0.0])
        self.torso = (z, np.degrees(np.arctan2(np.abs(x), -(y - spine_y))))
        self.top = (np.abs(x), 100.0 * z)


def head_field(head: Head, place: Placement) -> np.ndarray:
    """Unit-height dome of one head (0 outside its span)."""
    if head.frame == "torso":
        along, around = place.torso
    elif head.frame == "top":
        along, around = place.top
    else:
        along, around = place.limb[head.frame]
    shift = head.lean * (along - head.along[1])
    lo, mid, hi = head.around
    u = _span(along, *head.along)
    v = _span(_wrap(around - shift, mid), lo, mid, hi)
    r2 = u * u + v * v
    sharp = np.clip(1.0 - r2**head.flat, 0.0, 1.0) ** head.edge
    if not head.sharp_low_only:
        return sharp
    soft = np.clip(1.0 - r2, 0.0, 1.0) ** 1.5
    # Blend over the lower half of the span so the profile stays continuous.
    w = mb.smoothstep(0.0, -0.5, u)
    return soft + w * (sharp - soft)


def skill_heights(place: Placement, membership: np.ndarray, skill: str) -> np.ndarray:
    """One skill's heads at level 99 (metres), before its fade."""
    domes = [h.height * head_field(h, place) for h in HEADS if h.skill == skill]
    if not domes:
        return np.zeros(len(membership))
    stack = np.stack(domes)
    top = stack.max(0)
    if len(domes) > 1:
        second = np.sort(stack, axis=0)[-2]
        top = top - SKILL_CREASE.get(skill, CREASE) * np.minimum(second, top)
    i = mb.SKILLS.index(skill)
    own = np.where(
        membership[:, i] > 0, mb.smoothstep(0.0, MEMBER_FULL, membership[:, i]), 0.0
    )
    return own * top


def heights(
    place: Placement, membership: np.ndarray, levels: dict, cache=None
) -> np.ndarray:
    """Displacement along the surface normal (metres) per point."""
    weights = mb.skill_weights(levels)
    out = np.zeros(len(membership))
    for skill in mb.SKILLS:
        f = fade(weights[skill])
        if f > 0:
            full = (
                cache[skill]
                if cache is not None
                else skill_heights(place, membership, skill)
            )
            out += f * full
    return out


@lru_cache(maxsize=1)
def fine_setup():
    """Placement, membership and level-99 heads of the once-subdivided body."""
    import mpfb_render as R

    body = mb.load()
    sub = R.body_subdivision()
    place = Placement(body, sub.apply(body.base))
    member = sub.apply(body.membership)
    return place, member, {s: skill_heights(place, member, s) for s in mb.SKILLS}


def fine_heights(levels: dict) -> np.ndarray:
    place, member, cache = fine_setup()
    return heights(place, member, levels, cache)


@lru_cache(maxsize=1)
def base_setup():
    body = mb.load()
    place = Placement(body, body.base)
    return place, body.membership, {s: skill_heights(place, body.membership, s) for s in mb.SKILLS}


def base_heights(levels: dict) -> np.ndarray:
    place, member, cache = base_setup()
    return heights(place, member, levels, cache)
