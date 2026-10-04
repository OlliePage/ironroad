"""Bounded lower-limb reshaping of the existing independent muscle fields.

The reference's standing metre coordinates supply fixed anatomical landmarks.
No new support, baseline displacement, topology, or cross-skill state is added.
"""
import numpy as np


def _smoothstep(low, high, value):
    value = np.clip((value-low)/(high-low), 0, 1)
    return value*value*(3-2*value)


def shape_leg_growth(base, delta, skill, progress):
    """Reshape one additive stage; leave non-leg fields and exact zeros intact.

    Quad/hamstring growth follows the femur rather than extending it. Quad
    emphasis moves distally with the medial belly lower than the lateral one.
    Calf growth retains its upper belly and tapers into the Achilles tendon.
    Glutes are deliberately unchanged by this helper.
    """
    base = np.asarray(base, dtype=float)
    delta = np.asarray(delta, dtype=float)
    if base.shape != delta.shape or base.ndim != 2 or base.shape[1] != 3:
        raise ValueError('Base and delta must share the V-by-3 topology')
    if not np.isfinite(base).all() or not np.isfinite(delta).all():
        raise ValueError('Growth coordinates must be finite')
    if not np.isfinite(progress) or not 0 <= progress <= 1:
        raise ValueError('Growth progress must be between zero and one')
    out = delta.copy()
    if skill not in ('quads', 'hamstrings', 'calves'):
        return out
    zero = np.all(delta == 0, axis=1)
    x, y, z = base.T
    side = np.sign(x)
    strength = .65+.35*progress
    front_core = np.exp(-((abs(x)-.135)/.032)**4)
    front_core *= 1-_smoothstep(-.070, -.035, y)

    if skill in ('quads', 'hamstrings'):
        # Measured knee centre is approximately (+/-.135,-.022,.588), with
        # the femur inclining inward toward the hip. Suppress longitudinal
        # tissue expansion so neither patella nor hip migrates with training.
        axis = np.column_stack((side*.085, np.full(len(x), -.015), -np.ones(len(x))))
        axis /= np.linalg.norm(axis, axis=1)[:, None]
        along = np.einsum('vi,vi->v', out, axis)
        out -= .75*along[:, None]*axis
        knee_taper = _smoothstep(.525, .635, z)
        # Blend the sides into the joint over a wider interval; keep the
        # original taper on the front/core of the patella.
        knee_taper += (1-front_core)*(_smoothstep(.500, .635, z)-knee_taper)
        if skill == 'quads':
            centre_x = .135-.055*np.clip((z-.585)/.400, 0, 1)
            medial = 1-_smoothstep(-.025, .025, abs(x)-centre_x)
            belly_z = .755-.060*medial
            # Multiplying the connected source field avoids an isolated lump.
            # The medial vastus extends lower; lateral mass stays higher.
            distal = .92+.48*np.exp(-((z-belly_z)/.090)**2)
            proximal = 1-.36*_smoothstep(.805, .965, z)
            shape = distal*proximal
            out *= (1+strength*(shape-1))[:, None]
            patella = front_core*np.exp(-((z-.590)/.026)**4)
            knee_taper *= 1-.80*patella
        else:
            # Preserve the existing posterior belly, fading into the tendon
            # rather than growing a second mass at the back of the knee.
            proximal = 1-.15*_smoothstep(.940, 1.055, z)
            out *= proximal[:, None]
        out *= knee_taper[:, None]

        # At maximum the original independent quad+hamstring fields crossed
        # the centre plane. Each gets half the available inward space, leaving
        # a 12 mm half-gap. Redirect part of excess into the same muscle's
        # anterior/posterior section instead of piling both into the midline.
        inward = np.maximum(-side*out[:, 0], 0)
        budget = .5*np.maximum(abs(x)-.012, 0)
        ratio = np.divide(inward, budget, out=np.zeros_like(inward), where=budget > 0)
        allowed = budget*np.tanh(ratio)
        removed = inward-allowed
        out[:, 0] += side*removed
        out[:, 1] += (-.35 if skill == 'quads' else .35)*removed
    else:
        # The existing calf peak is at z.488, already in the upper third.
        # Keep it and lengthen the distal tendon taper, rather than placing a
        # new bulge lower down or widening the ankle with the calf macro.
        axis = np.column_stack((side*.070, np.zeros(len(x)), -np.ones(len(x))))
        axis /= np.linalg.norm(axis, axis=1)[:, None]
        along = np.einsum('vi,vi->v', out, axis)
        out -= .75*along[:, None]*axis
        achilles = _smoothstep(.170, .350, z)
        knee = 1-_smoothstep(.500, .615, z)
        # The earlier upper cutoff removed almost all calf-side width just
        # below the knee. Extend that side transition without swelling its front.
        knee += (1-front_core)*((1-_smoothstep(.500, .655, z))-knee)
        out *= (achilles*knee)[:, None]
        # Tibial crest remains quieter than the posterior gastrocnemius.
        anterior = 1-_smoothstep(-.055, .005, y)
        out[:, 1] *= np.where(out[:, 1] < 0, 1-.45*anterior, 1)

    out[zero] = 0
    return out
