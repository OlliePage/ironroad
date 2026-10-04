"""Solve the level-99 fit fields against the approved silhouette (AD-040).

Measures the approved level-99 figure's front outline in 51-ladder-v3.png
(the large figure and the widget-row figure), as half-width from the head's
centre line on the side away from the barbell, normalised by the figure's
height, in bands down the body. The target per band is the mean of the two
drawings (they disagree by 15-20 %: the widget figure is drawn stockier).

The traveller is measured the same way from his posed vertices with every
skill at 99. The fit fields in mpfb_body.FIT_KNOTS add linearly to the rest
mesh and linear blend skinning is linear in the rest positions, so each
control point's effect on the posed body is precomputed once; a damped
Gauss-Newton solve with bounds and a smoothness penalty between neighbouring
control points then finds the magnitudes. Writes fit99.json.

    python3 tools/character/pixel/mpfb_fit99.py [--iterations 12]
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import mpfb_body as mb  # noqa: E402
import mpfb_render as R  # noqa: E402
import quantise  # noqa: E402

BANDS = np.round(np.arange(0.16, 0.955, 0.02), 2)
APPROVED_LARGE = (1338, 80, 1672, 680)
APPROVED_WIDGET = (1424, 712, 1580, 880)
# The hands hang at different heights in the two approved drawings; their
# bands carry little weight. The head and face are not fitted.
LOW_WEIGHT = (0.58, 0.64)
KNEE = (0.78, 0.83)
BOUNDS = (0.0, 0.12)
RIDGE = 0.01
LEG_BOUND = 0.05  # pulls control points the silhouette does not need back to zero
SMOOTHNESS = 4.0
DAMPING = 1e-3


def outline(mask, bands=BANDS):
    rows = np.flatnonzero(mask.any(1))
    top, bot = rows[0], rows[-1]
    height = bot - top + 1
    head = mask[top : top + int(0.05 * height)]
    cx = np.mean(np.flatnonzero(head.any(0)))
    out = []
    for f in bands:
        y = top + int(round(f * height))
        xs = np.flatnonzero(mask[y])
        xs = xs[xs > cx]
        out.append((xs.max() - cx + 0.5) / height if len(xs) else 0.0)
    return np.array(out)


def approved(bands=BANDS):
    lad = np.asarray(Image.open(quantise.LADDER).convert("RGB")).astype(int)
    masks = []
    for x0, y0, x1, y1 in (APPROVED_LARGE, APPROVED_WIDGET):
        masks.append(np.abs(lad[y0:y1, x0:x1] - [20, 15, 11]).sum(-1) > 40)
    return outline(masks[0], bands), outline(masks[1], bands)


def vertex_outline(P, keep, bands=BANDS, slab=0.010):
    _, up = R.camera()
    P = P[keep]
    v = P @ up
    top, bot = v.max(), v.min()
    height = top - bot
    out = []
    for f in bands:
        s = (np.abs(v - (top - f * height)) < slab) & (P[:, 0] > 0)
        out.append(P[s, 0].max() / height if s.any() else np.nan)
    out = np.array(out)
    bad = np.isnan(out)
    if bad.any():
        out[bad] = np.interp(np.flatnonzero(bad), np.flatnonzero(~bad), out[~bad])
    return out


def params():
    return [
        (s, k)
        for s in mb.FIT_KNOTS
        if s not in mb.FIT_DESIGNED
        for k in range(len(mb.FIT_KNOTS[s][-1]))
    ]


def solve(iterations=12):
    body = mb.load()
    levels = {s: 99 for s in mb.SKILLS}
    saved = dict(mb.FIT)
    mb.FIT.clear()
    rest0 = mb.morph(body, levels)
    mats = mb.pose_matrices(body, "standing", levels)
    posed0 = mb.pose(body, rest0, "standing", levels)
    rot = mats[:, :3, :3]
    plist = params()
    effects = []
    for skill, k in plist:
        d = body.membership[:, mb.SKILLS.index(skill), None] * body.fit_basis[skill][k]
        effects.append(np.einsum("vb,bij,vj->vi", body.weights, rot, d))
    # Measure on the once-subdivided body (as rendered): denser, so a band's
    # outermost point does not jump between sparse vertices.
    sub = R.body_subdivision()
    posed0 = sub.apply(posed0)
    effects = np.stack([sub.apply(e) for e in effects])
    keep = body.groups["body"][sub.parent]
    large, widget = approved()
    target = 0.5 * (large + widget)
    weight = np.where((BANDS >= LOW_WEIGHT[0]) & (BANDS <= LOW_WEIGHT[1]), 0.2, 1.0)
    # The knee should stay a knee, and the feet are not muscle.
    weight = np.where((BANDS >= KNEE[0]) & (BANDS <= KNEE[1]), 0.25, weight)
    weight = np.where(BANDS >= 0.91, 0.0, weight)


    def measure(m):
        return vertex_outline(posed0 + np.tensordot(m, effects, axes=1), keep)

    # Smoothness: neighbouring control points of the same skill stay close.
    rows = []
    for i, (s, k) in enumerate(plist):
        if i + 1 < len(plist) and plist[i + 1][0] == s:
            r = np.zeros(len(plist))
            r[i], r[i + 1] = 1, -1
            rows.append(r)
    D = np.array(rows)
    m = np.array([saved.get(s, [0.0] * 9)[k] if s in saved else 0.0 for s, k in plist])
    before = measure(np.zeros(len(plist)))
    # The legs were already right in shape (round 31); they only get a
    # modest share of the fit, or the thighs balloon.
    upper = np.array([LEG_BOUND if s in ("quads", "calves") else BOUNDS[1] for s, _ in plist])
    for it in range(iterations):
        cur = measure(m)
        resid = weight * (target - cur)
        J = np.zeros((len(BANDS), len(plist)))
        for i in range(len(plist)):
            step = np.zeros(len(plist))
            step[i] = 0.01
            J[:, i] = weight * (measure(m + step) - cur) / 0.01
        A = J.T @ J + SMOOTHNESS * 1e-2 * D.T @ D + (RIDGE + DAMPING) * np.eye(len(plist))
        g = J.T @ resid - SMOOTHNESS * 1e-2 * D.T @ (D @ m) - RIDGE * m
        m = np.clip(m + np.linalg.solve(A, g), BOUNDS[0], upper)
        print(
            f"iteration {it + 1}: rms {np.sqrt(np.mean(resid**2)) * 100:.2f} % of height",
            flush=True,
        )
    after = measure(m)
    fit = {}
    for (s, k), v in zip(plist, m):
        fit.setdefault(s, []).append(round(float(v), 4))
    mb.FIT.update(saved)
    return fit, before, after, large, widget, target


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--iterations", type=int, default=12)
    a = p.parse_args(argv)
    fit, before, after, large, widget, target = solve(a.iterations)
    mb.FIT_FILE.write_text(json.dumps(fit, indent=1) + "\n")
    print(f"wrote {mb.FIT_FILE}")
    print("band  target  before  after   (half-width, % of height)")
    for f, t, b, x in zip(BANDS, target, before, after):
        print(
            f"{f:.2f}  {t * 100:5.1f}  {b * 100:5.1f}  {x * 100:5.1f}  {x / t * 100:4.0f} %"
        )
    print(json.dumps(fit))


if __name__ == "__main__":
    main()
