"""Carved muscle heads for the pixel traveller's light bands (AD-040).

MakeHuman supplies the masses but no muscle separations: none of its targets
carve the heads of the quads, calves, deltoids or arms. The approved ladder
draws every head lit on its crown with a dark crease around it, so this module
does what a pixel artist does on top of the form shading: for each muscle head
it adds a light offset over the head's crown and a darker crease along its
edge, fading in with that muscle's own skill weight.

It changes shading only, never geometry, and a head only shades samples in
its own skill's display region, so isolation is unchanged: a level-1 muscle
next to a level-99 one stays smooth.

Heads on a limb are patches in the rest pose, given as a span along the bone
chain (fractions, 0 at the first bone's head, 1 at the last bone's tail) and an
angular span around the limb's axis (degrees: 0 straight ahead, +90 the outer
side, +-180 behind, -90 the inner side). Torso heads are ellipses in rest x/z
on the front or back of the torso.
"""

from __future__ import annotations

import hashlib as _source_hashlib
from pathlib import Path as _SourcePath
_LOADED_SOURCE_SHA256 = _source_hashlib.sha256(_SourcePath(__file__).read_bytes()).hexdigest()

import numpy as np

from . import mpfb_body as mb

# skill, chain start, chain end, (t0, t1), (angle0, angle1)
LIMB_HEADS = (
    # Quads: outer sweep, rectus femoris down the front, the teardrop above the
    # inner knee, and the adductor/sartorius line on the inner thigh.
    ("quads", "upperleg01", "upperleg02", (0.18, 0.96), (38, 112)),
    ("quads", "upperleg01", "upperleg02", (0.10, 0.82), (-22, 40)),
    ("quads", "upperleg01", "upperleg02", (0.60, 1.00), (-85, -18)),
    ("quads", "upperleg01", "upperleg02", (0.05, 0.62), (-125, -22)),
    # Hamstrings: biceps femoris and the semi- muscles, split down the back.
    ("hamstrings", "upperleg01", "upperleg02", (0.18, 0.95), (108, 180)),
    ("hamstrings", "upperleg01", "upperleg02", (0.18, 0.95), (-180, -108)),
    # Calves: the two gastrocnemius heads (the diamond) and tibialis anterior.
    ("calves", "lowerleg01", "lowerleg02", (0.04, 0.55), (95, 180)),
    ("calves", "lowerleg01", "lowerleg02", (0.04, 0.62), (-180, -92)),
    ("calves", "lowerleg01", "lowerleg02", (0.06, 0.72), (8, 92)),
    ("calves", "lowerleg01", "lowerleg02", (0.04, 0.55), (-92, 8)),
    # Shoulders: front and side deltoid heads.
    ("shoulders", "upperarm01", "upperarm02", (-0.40, 0.34), (-75, 25)),
    ("shoulders", "upperarm01", "upperarm02", (-0.40, 0.38), (25, 125)),
    ("shoulders", "upperarm01", "upperarm02", (-0.40, 0.30), (125, 215)),
    # Biceps peak and brachialis; triceps lateral and long heads.
    ("biceps", "upperarm01", "upperarm02", (0.26, 0.92), (-70, 55)),
    ("triceps", "upperarm01", "upperarm02", (0.24, 0.80), (105, 185)),
    ("triceps", "upperarm01", "upperarm02", (0.22, 0.92), (-185, -105)),
    # Forearms: brachioradialis/extensors on top, flexors underneath.
    ("forearms", "lowerarm01", "lowerarm02", (-0.06, 0.62), (20, 140)),
    ("forearms", "lowerarm01", "lowerarm02", (-0.06, 0.62), (-150, 20)),
)
# Torso heads, left side (mirrored): skill, centre (x, z), radii (x, z), front?
TORSO_HEADS = (
    ("chest", (0.090, 0.515), (0.085, 0.065), True),  # pectorals
    ("back", (0.148, 0.430), (0.026, 0.020), True),  # serratus
    ("back", (0.154, 0.392), (0.026, 0.020), True),
    ("back", (0.140, 0.470), (0.060, 0.120), False),  # lats
    ("back", (0.060, 0.640), (0.060, 0.070), False),  # traps
)
CROWN = 0.34  # n.L added on a head's crown at full weight (about one band)
CREASE = 0.50  # n.L removed in the crease at full weight (one band or more)
CREASE_WIDTH = 0.16  # of the head's radius
SHOWN_FROM, FULL_AT = 0.30, 0.85  # skill weight range over which heads appear
# Above level 60 the procedural muscle heads (anatomy.py) are real geometry
# and carry the carving, so the drawn heads hand over to them by HANDED_OVER.
HANDOVER_FROM, HANDED_OVER = 11 / 19, 0.85


def strength(w):
    return float(mb.smoothstep(SHOWN_FROM, FULL_AT, w) * (1.0 - mb.smoothstep(HANDOVER_FROM, HANDED_OVER, w)))


def _head_field(u, v, lower_only=False):
    """Light offset (unit strength) for normalised head coordinates u, v in -1..1.

    The crown is lit, the crease runs round the edge; lower_only keeps the
    crease to the head's lower edge (a pec's top blends into the collarbone,
    its bottom is a hard line)."""
    r = np.sqrt(u * u + v * v)
    crown = np.clip(1.0 - r * r, 0.0, 1.0) * CROWN
    edge = mb.smoothstep(1.0 - CREASE_WIDTH, 1.0, r) * (
        1.0 - mb.smoothstep(1.0, 1.0 + CREASE_WIDTH, r)
    )
    if lower_only:
        edge = edge * (1.0 - mb.smoothstep(-0.4, 0.1, v))
    return np.where(r < 1.0 + CREASE_WIDTH, crown - CREASE * edge, 0.0)


def limb_frame(body, start, end, side):
    names = list(body.bones)
    h = body.bone_head[names.index(f"{start}.{side}")]
    e = body.bone_tail[names.index(f"{end}.{side}")]
    axis = e - h
    length2 = axis @ axis
    a = axis / np.sqrt(length2)
    fwd = np.array([0.0, -1.0, 0.0])
    fwd = fwd - (fwd @ a) * a
    fwd /= np.linalg.norm(fwd)
    out = np.array([1.0 if side == "L" else -1.0, 0.0, 0.0])
    out = out - (out @ a) * a - (out @ fwd) * fwd
    out /= np.linalg.norm(out)
    return h, axis, length2, fwd, out


def relief(body, P, region, weights):
    """n.L offset per sample from its rest position P and display region."""
    out = np.zeros(len(P))
    for skill, start, end, (t0, t1), (g0, g1) in LIMB_HEADS:
        s = strength(weights[skill])
        if s <= 0:
            continue
        own = region == mb.SKILLS.index(skill)
        for side in ("L", "R"):
            sel = own & ((P[:, 0] > 0) if side == "L" else (P[:, 0] < 0))
            if not sel.any():
                continue
            h, axis, length2, fwd, outward = limb_frame(body, start, end, side)
            rel = P[sel] - h
            t = rel @ axis / length2
            ang = np.degrees(np.arctan2(rel @ outward, rel @ fwd))
            mid = 0.5 * (g0 + g1)
            ang = (ang - mid + 180.0) % 360.0 - 180.0  # wrap around the head's centre
            u = (t - 0.5 * (t0 + t1)) / (0.5 * (t1 - t0))
            v = ang / (0.5 * (g1 - g0))
            out[sel] += s * _head_field(u, v)
    for skill, (cx, cz), (rx, rz), front in TORSO_HEADS:
        s = strength(weights[skill])
        if s <= 0:
            continue
        sel = (region == mb.SKILLS.index(skill)) & (
            (P[:, 1] < -0.04) if front else (P[:, 1] > 0.0)
        )
        u = (np.abs(P[sel, 0]) - cx) / rx
        v = (P[sel, 2] - cz) / rz
        out[sel] += s * _head_field(u, v, lower_only=(skill == "chest"))
    return out
