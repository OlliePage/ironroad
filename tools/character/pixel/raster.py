"""A deterministic numpy triangle rasteriser for the pixel traveller (AD-040).

Nearest surface per pixel centre with barycentrics, no GPU, byte-identical
output by construction. Split out of `render_pixel.py` so the MakeHuman
renderer (`mpfb_render.py`) can share it.
"""

from __future__ import annotations

import hashlib as _source_hashlib
from pathlib import Path as _SourcePath
_LOADED_SOURCE_SHA256 = _source_hashlib.sha256(_SourcePath(__file__).read_bytes()).hexdigest()

import numpy as np


def rasterize(xy, depth, faces, width, height):
    """Nearest-surface triangle and barycentrics per pixel centre (x right, y down, larger depth nearer)."""
    tri = xy[faces]
    x0, y0 = tri[:, 0, 0], tri[:, 0, 1]
    x1, y1 = tri[:, 1, 0], tri[:, 1, 1]
    x2, y2 = tri[:, 2, 0], tri[:, 2, 1]
    area = (x1 - x0) * (y2 - y0) - (x2 - x0) * (y1 - y0)
    lo_x = np.ceil(tri[:, :, 0].min(1) - 0.5).astype(np.int64)
    hi_x = np.floor(tri[:, :, 0].max(1) - 0.5).astype(np.int64)
    lo_y = np.ceil(tri[:, :, 1].min(1) - 0.5).astype(np.int64)
    hi_y = np.floor(tri[:, :, 1].max(1) - 0.5).astype(np.int64)
    lo_x, lo_y = np.maximum(lo_x, 0), np.maximum(lo_y, 0)
    hi_x, hi_y = np.minimum(hi_x, width - 1), np.minimum(hi_y, height - 1)
    span = np.maximum(hi_x - lo_x, hi_y - lo_y) + 1
    usable = (np.abs(area) > 1e-12) & (hi_x >= lo_x) & (hi_y >= lo_y)
    frags = []
    previous = 0
    size = 1
    while previous < span[usable].max(initial=0):
        sel = np.flatnonzero(usable & (span > previous) & (span <= size))
        if len(sel):
            g = np.arange(size)
            gx = lo_x[sel, None, None] + g[None, None, :]
            gy = lo_y[sel, None, None] + g[None, :, None]
            valid = (gx <= hi_x[sel, None, None]) & (gy <= hi_y[sel, None, None])
            cx, cy = gx + 0.5, gy + 0.5
            a = area[sel, None, None]
            w0 = (
                (x1[sel, None, None] - cx) * (y2[sel, None, None] - cy)
                - (x2[sel, None, None] - cx) * (y1[sel, None, None] - cy)
            ) / a
            w1 = (
                (x2[sel, None, None] - cx) * (y0[sel, None, None] - cy)
                - (x0[sel, None, None] - cx) * (y2[sel, None, None] - cy)
            ) / a
            w2 = 1.0 - w0 - w1
            inside = valid & (w0 >= 0) & (w1 >= 0) & (w2 >= 0)
            t_idx, gy_i, gx_i = np.nonzero(inside)
            tris = sel[t_idx]
            bw = np.stack([w0[inside], w1[inside], w2[inside]], axis=1)
            d = (bw * depth[faces[tris]]).sum(1)
            pix = gy[t_idx, gy_i, 0] * width + gx[t_idx, 0, gx_i]
            frags.append((pix, d, tris, bw))
        previous = size
        size *= 2
    pix = np.concatenate([f[0] for f in frags])
    d = np.concatenate([f[1] for f in frags])
    tris = np.concatenate([f[2] for f in frags])
    bw = np.concatenate([f[3] for f in frags])
    order = np.lexsort((tris, -d, pix))
    pix, d, tris, bw = pix[order], d[order], tris[order], bw[order]
    first = np.ones(len(pix), dtype=bool)
    first[1:] = pix[1:] != pix[:-1]
    tri_buf = -np.ones(width * height, dtype=np.int64)
    depth_buf = np.full(width * height, -np.inf)
    bary = np.zeros((width * height, 3))
    tri_buf[pix[first]] = tris[first]
    depth_buf[pix[first]] = d[first]
    bary[pix[first]] = bw[first]
    return (
        tri_buf.reshape(height, width),
        depth_buf.reshape(height, width),
        bary.reshape(height, width, 3),
    )


def vertex_normals(points, faces):
    n = np.zeros_like(points)
    fn = np.cross(
        points[faces[:, 1]] - points[faces[:, 0]],
        points[faces[:, 2]] - points[faces[:, 0]],
    )
    for k in range(3):
        np.add.at(n, faces[:, k], fn)
    return n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
