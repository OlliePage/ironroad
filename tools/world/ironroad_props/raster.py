"""Triangles onto a grid of pixels: for painting a model's skin, for what the sky
can see of it, and for the picture of it."""
from __future__ import annotations

import numpy as np

_BATCH = 1_500_000


def draw(corners: np.ndarray, depth: np.ndarray, height: int, width: int, keep=None):
    """Nearest triangle at each pixel's middle.

    `corners` is `(F, 3, 2)` in pixels, across then down; `depth` is `(F, 3)`,
    smaller nearer. Returns the face at each pixel, -1 where there is none, its
    three weights, and the depth. `keep(faces, weights, pixels)` may throw some away."""
    face = np.full(height * width, -1, np.int32)
    near = np.full(height * width, np.inf, np.float32)
    weight = np.zeros((height * width, 3), np.float32)
    corners = corners.astype(np.float64)
    low = np.floor(corners.min(axis=1) - 0.5).astype(np.int64)
    high = np.ceil(corners.max(axis=1) + 0.5).astype(np.int64)
    low = np.maximum(low, 0)
    high = np.minimum(high, (width, height))
    span = (high - low).max(axis=1)
    seen = np.flatnonzero((high > low).all(axis=1))
    a, b, c = corners[:, 0], corners[:, 1], corners[:, 2]
    area = (b[:, 0] - a[:, 0]) * (c[:, 1] - a[:, 1]) - (c[:, 0] - a[:, 0]) * (b[:, 1] - a[:, 1])
    seen = seen[np.abs(area[seen]) > 1e-12]
    order = seen[np.argsort(span[seen])]
    at = 0
    while at < len(order):
        size = int(span[order[at]])
        # As many of much the same size as fit in memory together.
        size = max(size, 4)
        stop = at + np.searchsorted(span[order[at:]], size * 1.5, side="right")
        side = int(span[order[max(stop - 1, at)]])
        stop = min(stop, at + max(1, _BATCH // (side * side)))
        some = order[at:stop]
        side = int(span[some].max())
        at = stop
        step = np.arange(side)
        x = low[some, 0][:, None, None] + step[None, None, :]
        y = low[some, 1][:, None, None] + step[None, :, None]
        x, y = np.broadcast_arrays(x, y)
        px, py = x + 0.5, y + 0.5
        pa, pb, pc = (p[some][:, None, None] for p in (a, b, c))
        whole = area[some][:, None, None]
        wa = ((pb[..., 0] - px) * (pc[..., 1] - py) - (pc[..., 0] - px) * (pb[..., 1] - py)) / whole
        wb = ((pc[..., 0] - px) * (pa[..., 1] - py) - (pa[..., 0] - px) * (pc[..., 1] - py)) / whole
        wc = 1 - wa - wb
        inside = (wa >= -1e-9) & (wb >= -1e-9) & (wc >= -1e-9) & (x < width) & (y < height)
        which = np.broadcast_to(some[:, None, None], inside.shape)[inside]
        wa, wb, wc = wa[inside], wb[inside], wc[inside]
        pixel = y[inside] * width + x[inside]
        if keep is not None and len(which):
            held = keep(which, np.stack([wa, wb, wc], axis=1), pixel)
            which, wa, wb, wc, pixel = which[held], wa[held], wb[held], wc[held], pixel[held]
        z = (wa * depth[which, 0] + wb * depth[which, 1] + wc * depth[which, 2]).astype(np.float32)
        # Furthest first, so that the nearest is written last.
        far = np.lexsort((-which, -z))
        pixel, z, which = pixel[far], z[far], which[far]
        wins = z < near[pixel]
        pixel, z, which = pixel[wins], z[wins], which[wins]
        near[pixel] = z
        face[pixel] = which
        three = np.stack([wa, wb, wc], axis=1)[far][wins]
        weight[pixel] = three
    return face.reshape(height, width), weight.reshape(height, width, 3), near.reshape(height, width)


def spread(image: np.ndarray, known: np.ndarray, steps: int) -> np.ndarray:
    """Carries colour out past the edge of what is painted, so that none of the
    empty part shows where the picture is drawn small."""
    image, known = image.copy(), known.copy()
    for _ in range(steps):
        if known.all():
            break
        total = np.zeros_like(image)
        count = np.zeros(known.shape, np.float32)
        for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
            moved, there = np.roll(image, (dy, dx), (0, 1)), np.roll(known, (dy, dx), (0, 1))
            total += moved * there[..., None]
            count += there
        new = ~known & (count > 0)
        image[new] = total[new] / count[new][:, None]
        known |= new
    return image
