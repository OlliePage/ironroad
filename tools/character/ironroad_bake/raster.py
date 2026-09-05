"""A vectorised z-buffer rasteriser: byte-identical to
`ironroad_character.render.rasterize` when unlit (flat per-triangle colours,
no normals), and a superset that adds Lambert + rim + Blinn-Phong shading and
nearest-texel texturing for the bake's shaded, textured sprites (design
"Renderer (P4a)").

Algorithm: project every vertex once with `render.project`; compute each
triangle's screen-space pixel bounding box with the same floor/ceil/clip
`render._triangle_bbox_px` uses; bucket triangles by the smallest bbox size
class in `(4, 8, 16, 32)` that contains their bbox (larger triangles fall
through to a per-triangle loop identical in spirit to `render.rasterize`'s
own loop); for each bucket, build the whole class's `(T, s, s)` grid of pixel
centres by broadcasting and evaluate barycentric weights for every triangle
in the class in one numpy pass, with the exact same formulas, the same
division by the signed area and the same `>= 0` inside test `render.rasterize`
uses. Every triangle's passing fragments `(pixel_index, depth, tri, w0, w1,
w2)` are pooled (buckets and loop together) and resolved globally: sorted by
`(pixel, depth, tri)` so the nearest fragment wins and an exact depth tie
goes to the triangle with the lower index in `F` -- the same rule
`render.rasterize`'s sequential z-buffer produces, because a later triangle
there only overwrites on a *strictly* smaller depth. Only the winning
fragments are shaded, in one vectorised pass.
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from ironroad_character import render

__all__ = ["Shading", "Material", "rasterize"]

_SIZE_CLASSES: tuple[int, ...] = (4, 8, 16, 32)


@dataclass(frozen=True)
class Shading:
    """The constants of the design's "Renderer (P4a)" shading model. Every
    field is a knob a test can zero out to isolate one term (e.g. `ambient=0,
    diffuse=0, spec_ks_base=0, spec_ks_metallic=0` isolates the rim term)."""

    ambient: float = render.AMBIENT
    diffuse: float = render.DIFFUSE
    rim_strength: float = 0.35
    rim_power: float = 3.0
    rim_color: tuple[float, float, float] = (0.80, 0.90, 1.00)
    spec_ks_base: float = 0.08
    spec_ks_metallic: float = 0.42
    spec_power_base: float = 8.0
    spec_power_scale: float = 56.0


@dataclass(frozen=True)
class Material:
    """One entry of a `materials_per_tri` table: `base_color` is RGBA in
    [0, 1]; `texture_index` indexes the `textures` list passed to `rasterize`
    (`None` for no texture); `definition` scales the specular term. `unlit`
    skips the shading formula for this material's fragments (they show their
    own flat `base_color`) while still competing for pixels in the same
    z-buffer pass as every lit fragment -- for geometry that must be depth-
    tested against the rest of the scene but not shaded like it (the aura
    halo disc, §6)."""

    base_color: tuple[float, float, float, float] = (1.0, 1.0, 1.0, 1.0)
    metallic: float = 0.0
    roughness: float = 1.0
    texture_index: int | None = None
    definition: float = 1.0
    unlit: bool = False


_DEFAULT_MATERIAL = Material()


def _bbox_px(x: np.ndarray, y: np.ndarray, width: int, height: int) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """Per-triangle inclusive pixel bbox `(x_min, x_max, y_min, y_max)`, each `(M,)` int64,
    clipped to the canvas exactly as `render._triangle_bbox_px` clips one triangle at a time.
    Both ends of each axis are clamped to the *same* `[0, width-1]`/`[0, height-1]` range, and
    `np.clip` is monotonic, so `x_max >= x_min` and `y_max >= y_min` always hold here (a triangle
    entirely off-canvas on one side still clamps to a single degenerate column/row, not a crossed
    one) -- there is no bbox this function can return with a non-positive width or height."""
    x_min = np.clip(np.floor(x.min(axis=1)).astype(np.int64), 0, width - 1)
    x_max = np.clip(np.ceil(x.max(axis=1)).astype(np.int64), 0, width - 1)
    y_min = np.clip(np.floor(y.min(axis=1)).astype(np.int64), 0, height - 1)
    y_max = np.clip(np.ceil(y.max(axis=1)).astype(np.int64), 0, height - 1)
    return x_min, x_max, y_min, y_max


def _bucket_fragments(sel: np.ndarray, s: int, px0, py0, px1, py1, px2, py2, area, x_min, y_min, bw, bh):
    """Fragments `(tri, row, col, w0, w1, w2)` for the triangles indexed by `sel`, all of whose
    bbox fits within an `s x s` grid, built as one broadcast `(T, s, s)` barycentric evaluation."""
    T = sel.size
    offs = np.arange(s, dtype=np.int64)
    row = (y_min[sel][:, None, None] + offs[None, :, None])
    col = (x_min[sel][:, None, None] + offs[None, None, :])
    row = np.broadcast_to(row, (T, s, s))
    col = np.broadcast_to(col, (T, s, s))
    gx = col.astype(np.float64) + 0.5
    gy = row.astype(np.float64) + 0.5

    p0x = px0[sel][:, None, None]
    p0y = py0[sel][:, None, None]
    p1x = px1[sel][:, None, None]
    p1y = py1[sel][:, None, None]
    p2x = px2[sel][:, None, None]
    p2y = py2[sel][:, None, None]
    areas = area[sel][:, None, None]

    w0 = ((p1x - gx) * (p2y - gy) - (p2x - gx) * (p1y - gy)) / areas
    w1 = ((p2x - gx) * (p0y - gy) - (p0x - gx) * (p2y - gy)) / areas
    w2 = 1.0 - w0 - w1

    in_bbox = (offs[None, None, :] < bw[sel][:, None, None]) & (offs[None, :, None] < bh[sel][:, None, None])
    inside = (w0 >= 0) & (w1 >= 0) & (w2 >= 0) & in_bbox

    flat = inside.reshape(-1)
    if not flat.any():
        empty_i = np.zeros(0, dtype=np.int64)
        empty_f = np.zeros(0, dtype=np.float64)
        return empty_i, empty_i, empty_i, empty_f, empty_f, empty_f

    tri_grid = np.broadcast_to(sel[:, None, None], (T, s, s))
    return (
        tri_grid.reshape(-1)[flat],
        row.reshape(-1)[flat],
        col.reshape(-1)[flat],
        w0.reshape(-1)[flat],
        w1.reshape(-1)[flat],
        w2.reshape(-1)[flat],
    )


def _loop_fragments(sel: np.ndarray, px0, py0, px1, py1, px2, py2, area, x_min, x_max, y_min, y_max):
    """Fragments for large triangles (bbox exceeds every bucket class), one triangle at a time --
    the same per-triangle grid `render.rasterize`'s own loop builds."""
    tri_parts, row_parts, col_parts, w0_parts, w1_parts, w2_parts = [], [], [], [], [], []
    for fi in sel:
        xw = int(x_max[fi] - x_min[fi] + 1)
        yw = int(y_max[fi] - y_min[fi] + 1)
        rows = y_min[fi] + np.arange(yw, dtype=np.int64)
        cols = x_min[fi] + np.arange(xw, dtype=np.int64)
        col, row = np.meshgrid(cols, rows)
        gx = col.astype(np.float64) + 0.5
        gy = row.astype(np.float64) + 0.5
        a = area[fi]
        w0 = ((px1[fi] - gx) * (py2[fi] - gy) - (px2[fi] - gx) * (py1[fi] - gy)) / a
        w1 = ((px2[fi] - gx) * (py0[fi] - gy) - (px0[fi] - gx) * (py2[fi] - gy)) / a
        w2 = 1.0 - w0 - w1
        inside = (w0 >= 0) & (w1 >= 0) & (w2 >= 0)
        if not inside.any():
            continue
        tri_parts.append(np.full(int(inside.sum()), fi, dtype=np.int64))
        row_parts.append(row[inside].astype(np.int64))
        col_parts.append(col[inside].astype(np.int64))
        w0_parts.append(w0[inside])
        w1_parts.append(w1[inside])
        w2_parts.append(w2[inside])
    if not tri_parts:
        empty_i = np.zeros(0, dtype=np.int64)
        empty_f = np.zeros(0, dtype=np.float64)
        return empty_i, empty_i, empty_i, empty_f, empty_f, empty_f
    return (
        np.concatenate(tri_parts),
        np.concatenate(row_parts),
        np.concatenate(col_parts),
        np.concatenate(w0_parts),
        np.concatenate(w1_parts),
        np.concatenate(w2_parts),
    )


def _sample_nearest(texture: np.ndarray, u: np.ndarray, v: np.ndarray) -> np.ndarray:
    """Nearest-texel RGBA (float, 0..255) at `(u, v)` in [0, 1]-ish (wrapped, `REPEAT`), glTF's
    top-left origin (u right, v down) -- no flip. `texture` is `(Th, Tw, 4)` uint8."""
    th, tw = texture.shape[0], texture.shape[1]
    tx = np.mod(np.floor(u * tw).astype(np.int64), tw)
    ty = np.mod(np.floor(v * th).astype(np.int64), th)
    return texture[ty, tx].astype(np.float64)


def rasterize(
    V: np.ndarray,
    F: np.ndarray,
    camera: render.Camera,
    width: int,
    height: int,
    origin: tuple[float, float],
    *,
    colors: np.ndarray | tuple[int, int, int] = (255, 255, 255),
    normals: np.ndarray | None = None,
    uvs: np.ndarray | None = None,
    textures: list[np.ndarray] | None = None,
    materials_per_tri: np.ndarray | None = None,
    materials: list[Material] | None = None,
    shading: Shading | None = None,
) -> np.ndarray:
    """Z-buffer rasterise `(V, F)` into an `(height, width, 4)` uint8 RGBA canvas (see module
    docstring for the algorithm). With `normals=None` and no `materials_per_tri`, byte-identical to
    `render.rasterize(V, F, camera, width, height, origin, colors=colors)`.

    `uvs` is `(N, 2)` per-vertex texture coordinates; `textures` a list of decoded `(Th, Tw, 4)`
    uint8 images; `materials_per_tri` an `(M,)` index into `materials` (a list of `Material`); a
    material with `texture_index is not None` multiplies its `base_color` by the nearest sampled
    texel. `shading` defaults to `Shading()`.
    """
    V = np.asarray(V, dtype=np.float64)
    F = np.asarray(F, dtype=np.int64)
    M = F.shape[0]
    screen, depth = render.project(V, camera)
    px = (screen[:, 0] - origin[0]) * camera.pixels_per_metre
    py = (origin[1] - screen[:, 1]) * camera.pixels_per_metre

    canvas = np.zeros((height, width, 4), dtype=np.uint8)
    if M == 0:
        return canvas

    if isinstance(colors, tuple):
        tri_colors = np.tile(np.array(colors, dtype=np.uint8), (M, 1))
    else:
        tri_colors = np.asarray(colors, dtype=np.uint8)

    i0, i1, i2 = F[:, 0], F[:, 1], F[:, 2]
    px0, py0 = px[i0], py[i0]
    px1, py1 = px[i1], py[i1]
    px2, py2 = px[i2], py[i2]
    area = (px1 - px0) * (py2 - py0) - (px2 - px0) * (py1 - py0)

    x_stack = np.stack([px0, px1, px2], axis=1)
    y_stack = np.stack([py0, py1, py2], axis=1)
    x_min, x_max, y_min, y_max = _bbox_px(x_stack, y_stack, width, height)
    bw = x_max - x_min + 1
    bh = y_max - y_min + 1
    # No `(bw > 0) & (bh > 0)` term: _bbox_px's own clamping guarantees both
    # are always >= 1 (see its docstring), so that guard was always true.
    valid = area != 0
    max_dim = np.maximum(bw, bh)

    tri_parts, row_parts, col_parts, w0_parts, w1_parts, w2_parts = [], [], [], [], [], []
    prev = 0
    for s in _SIZE_CLASSES:
        sel = np.nonzero(valid & (max_dim <= s) & (max_dim > prev))[0]
        prev = s
        if sel.size == 0:
            continue
        t, r, c, w0, w1, w2 = _bucket_fragments(sel, s, px0, py0, px1, py1, px2, py2, area, x_min, y_min, bw, bh)
        tri_parts.append(t)
        row_parts.append(r)
        col_parts.append(c)
        w0_parts.append(w0)
        w1_parts.append(w1)
        w2_parts.append(w2)

    large = np.nonzero(valid & (max_dim > prev))[0]
    if large.size:
        t, r, c, w0, w1, w2 = _loop_fragments(large, px0, py0, px1, py1, px2, py2, area, x_min, x_max, y_min, y_max)
        tri_parts.append(t)
        row_parts.append(r)
        col_parts.append(c)
        w0_parts.append(w0)
        w1_parts.append(w1)
        w2_parts.append(w2)

    frag_tri = np.concatenate(tri_parts) if tri_parts else np.zeros(0, dtype=np.int64)
    if frag_tri.size == 0:
        return canvas
    frag_row = np.concatenate(row_parts)
    frag_col = np.concatenate(col_parts)
    frag_w0 = np.concatenate(w0_parts)
    frag_w1 = np.concatenate(w1_parts)
    frag_w2 = np.concatenate(w2_parts)
    frag_pixel = frag_row * width + frag_col
    frag_depth = frag_w0 * depth[i0[frag_tri]] + frag_w1 * depth[i1[frag_tri]] + frag_w2 * depth[i2[frag_tri]]

    # Primary key (last) is the pixel; secondary is depth (nearest wins); the
    # least-significant key is the triangle index, so an exact depth tie
    # keeps the lower-indexed triangle -- what render.rasterize's sequential
    # z-buffer (`nearer = inside & (tri_depth < block)`, strict less-than)
    # also produces, since a later triangle can only overwrite on a strictly
    # smaller depth.
    order = np.lexsort((frag_tri, frag_depth, frag_pixel))
    sorted_pixel = frag_pixel[order]
    _, first_pos = np.unique(sorted_pixel, return_index=True)
    winners = order[first_pos]

    w_tri = frag_tri[winners]
    w_row = frag_row[winners]
    w_col = frag_col[winners]
    w0 = frag_w0[winners]
    w1 = frag_w1[winners]
    w2 = frag_w2[winners]

    lit = normals is not None
    have_materials = materials_per_tri is not None

    if have_materials:
        materials_per_tri = np.asarray(materials_per_tri, dtype=np.int64)
        mat_list = materials if materials is not None else [_DEFAULT_MATERIAL]
        w_mat_idx = materials_per_tri[w_tri]
        base = np.empty((w_tri.shape[0], 3), dtype=np.float64)
        definition = np.empty(w_tri.shape[0], dtype=np.float64)
        metallic = np.empty(w_tri.shape[0], dtype=np.float64)
        roughness = np.empty(w_tri.shape[0], dtype=np.float64)
        unlit_flags = np.empty(w_tri.shape[0], dtype=bool)
        u = v = None
        if uvs is not None:
            uvs_arr = np.asarray(uvs, dtype=np.float64)
            u = w0 * uvs_arr[i0[w_tri], 0] + w1 * uvs_arr[i1[w_tri], 0] + w2 * uvs_arr[i2[w_tri], 0]
            v = w0 * uvs_arr[i0[w_tri], 1] + w1 * uvs_arr[i1[w_tri], 1] + w2 * uvs_arr[i2[w_tri], 1]
        for mi in np.unique(w_mat_idx):
            mat = mat_list[int(mi)]
            m = w_mat_idx == mi
            rgb = np.array(mat.base_color[:3], dtype=np.float64) * 255.0
            if mat.texture_index is not None and textures is not None and u is not None:
                texel = _sample_nearest(textures[mat.texture_index], u[m], v[m])
                base[m] = (rgb[None, :] / 255.0) * texel[:, :3]
            else:
                base[m] = np.broadcast_to(rgb, (int(m.sum()), 3))
            definition[m] = mat.definition
            metallic[m] = mat.metallic
            roughness[m] = mat.roughness
            unlit_flags[m] = mat.unlit
    else:
        base = tri_colors[w_tri].astype(np.float64)
        definition = np.ones(w_tri.shape[0], dtype=np.float64)
        metallic = np.zeros(w_tri.shape[0], dtype=np.float64)
        roughness = np.ones(w_tri.shape[0], dtype=np.float64)
        unlit_flags = np.zeros(w_tri.shape[0], dtype=bool)

    if lit:
        sh = shading if shading is not None else Shading()
        N = np.asarray(normals, dtype=np.float64)
        _, _, forward = render.camera_axes(camera.yaw_deg, camera.elevation_deg)
        light = render.key_light_world(camera)
        n0, n1, n2 = N[i0[w_tri]], N[i1[w_tri]], N[i2[w_tri]]
        n_interp = w0[:, None] * n0 + w1[:, None] * n1 + w2[:, None] * n2
        n_len = np.linalg.norm(n_interp, axis=-1, keepdims=True)
        zero_len = n_len[..., 0] == 0
        safe_len = np.where(n_len == 0, 1.0, n_len)
        n_unit = n_interp / safe_len
        n_unit = np.where(zero_len[:, None], -forward[None, :], n_unit)
        facing_away = np.einsum("ij,j->i", n_unit, forward) > 0
        n_unit = np.where(facing_away[:, None], -n_unit, n_unit)

        n_dot_l = np.einsum("ij,j->i", n_unit, light)
        shade = sh.ambient + sh.diffuse * np.clip(n_dot_l, 0.0, None)

        view = -forward
        n_dot_v = np.clip(np.einsum("ij,j->i", n_unit, view), 0.0, None)
        rim = sh.rim_strength * np.power(np.clip(1.0 - n_dot_v, 0.0, 1.0), sh.rim_power)
        rim_color = np.array(sh.rim_color, dtype=np.float64)

        h = light[None, :] + view[None, :]
        h_norm = np.linalg.norm(h, axis=-1, keepdims=True)
        h_unit = h / np.where(h_norm == 0, 1.0, h_norm)
        n_dot_h = np.clip(np.einsum("ij,ij->i", n_unit, h_unit), 0.0, None)
        p = sh.spec_power_base + sh.spec_power_scale * (1.0 - roughness)
        ks = sh.spec_ks_base + sh.spec_ks_metallic * metallic
        spec = ks * np.power(n_dot_h, p) * definition

        shaded = base * shade[:, None] + (rim[:, None] * rim_color[None, :]) * 255.0 + (spec * 255.0)[:, None]
        # A material marked `unlit` (e.g. the halo disc, §6: "drawn ... with
        # the depth test on" but not shaded like the rest of the scene)
        # still competes for pixels in the same z-buffer pass -- it just
        # skips the shading formula and shows its own flat base colour.
        rgb = np.where(unlit_flags[:, None], base, shaded)
    else:
        rgb = base

    out = np.clip(np.round(rgb), 0, 255).astype(np.uint8)
    canvas[w_row, w_col, 0] = out[:, 0]
    canvas[w_row, w_col, 1] = out[:, 1]
    canvas[w_row, w_col, 2] = out[:, 2]
    canvas[w_row, w_col, 3] = 255
    return canvas
