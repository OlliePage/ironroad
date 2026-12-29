"""From a pet's own page (`fox.py`) to a painted, jointed model."""
from __future__ import annotations

import numpy as np

from ironroad_props import bake, paint
from ironroad_props.shape import Piece

from . import body
from .glb import Pet


def build(page, pixels: int | None = None) -> Pet:
    points, faces = body.mesh(page.FLESH, page.CELL)
    # In its hair: the joints and the paint still go by the body underneath.
    points = np.round(points + body.smooth(points, faces) * page.ruffle(points)[:, None], 6)
    # Each part of the body is painted flat from the six sides it is seen from.
    part = body.parts(points, faces, page.FLESH)
    corners = points[faces]
    out = np.cross(corners[:, 1] - corners[:, 0], corners[:, 2] - corners[:, 0])
    axis = np.abs(out).argmax(axis=1)
    sign = np.take_along_axis(out, axis[:, None], 1)[:, 0] > 0
    others = np.array([[2, 1], [0, 2], [0, 1]])[axis]
    flat = np.take_along_axis(corners, others[:, None, :].repeat(3, axis=1), axis=2)
    paint.SURFACES[page.NAME] = page.coat
    normals = body.smooth(points, faces)
    piece = Piece(points, faces, page.NAME, points, np.ptp(points, axis=0), normals=normals,
                  charts=part * 6 + axis * 2 + sign, flat=flat)
    model = bake.bake(page.NAME, [piece], pixels or page.PIXELS, bump=1.2, shade=0.85)

    # A corner is kept once for each place it has in the picture.
    index = faces.reshape(-1)
    uv = model.uv.reshape(-1, 2)
    keys, first, number = np.unique(np.column_stack([index, np.round(uv * 65536).astype(np.int64)]), axis=0,
                                    return_index=True, return_inverse=True)
    held, share = body.weights(points[keys[:, 0]], page.FLESH, [name for name, _, _ in page.JOINTS])
    return Pet(page.NAME, page.JOINTS, page.SOCKETS, points[keys[:, 0]], uv[first], held, share,
               number.reshape(-1, 3), normals[keys[:, 0]], model.skin, getattr(page, "STUFF", "coat"))
