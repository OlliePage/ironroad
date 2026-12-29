"""A vectorised z-buffer rasteriser: byte-identical to
`ironroad_character.render.rasterize` when unlit (flat per-triangle colours,
no normals), and a superset that adds Lambert + rim + Blinn-Phong shading and
nearest-texel texturing for the bake's shaded, textured sprites (design
"Renderer (P4a)").

Algorithm: project every vertex once with `render.project`; find, for each
triangle, the block of pixel *centres* its screen-space box holds (most of the
body's triangles are two or three pixels across, and many hold none); evaluate
every block of one size in one numpy pass, with the exact same formulas, the
same division by the signed area and the same `>= 0` inside test
`render.rasterize` uses. Every triangle's passing fragments `(pixel, depth,
tri, w0, w1, w2)` are pooled and resolved with a z-buffer: the nearest
fragment wins and an exact depth tie goes to the triangle with the lower index
in `F` -- the same rule `render.rasterize`'s sequential z-buffer produces,
because a later triangle there only overwrites on a *strictly* smaller depth.
Only the winning fragments are shaded, in one vectorised pass.

`window` draws one rectangle of the canvas and returns only that: the pixels
are those the whole canvas would have there, bit for bit, because every
coordinate stays the whole canvas's own. A sprite covers a small part of the
render volume, so the bake never makes the rest.
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from ironroad_character import render

__all__ = ["Shading", "Material", "rasterize", "covered_window"]

Window = tuple[int, int, int, int]  # x0, y0, x1, y1: columns [x0, x1), rows [y0, y1)

# Sizes a block of pixel centres is rounded up to, so that a few dozen numpy passes draw every
# triangle up to 32 px across. A larger block keeps its own size.
_BLOCK_SIZES = np.array([1, 2, 3, 4, 5, 6, 8, 10, 12, 16, 24, 32], dtype=np.int64)
# At most this many candidate pixels in one pass, which keeps the arrays in the processor's cache.
_PASS_PIXELS = 32768
# Below this area (px^2) a sliver's barycentric weights are little more than rounding error, and can
# call a pixel centre just outside its own box "inside". It gets render.rasterize's wider box, so
# that the two agree even there.
_SLIVER_AREA_PX = 1e-2
_EDGE_PX = 1e-6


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


def covered_window(V: np.ndarray, camera: render.Camera, width: int, height: int, origin: tuple[float, float], margin: int, align: int) -> Window:
    """The part of a `width x height` canvas that `V` covers under `camera`, with `margin` pixels
    round it and every side on a multiple of `align` (which must divide both canvas sides)."""
    screen, _ = render.project(V, camera)
    px = (screen[:, 0] - origin[0]) * camera.pixels_per_metre
    py = (origin[1] - screen[:, 1]) * camera.pixels_per_metre

    def side(values: np.ndarray, limit: int) -> tuple[int, int]:
        lo = int(np.floor(values.min())) - margin
        hi = int(np.ceil(values.max())) + 1 + margin
        lo = min(max(lo // align * align, 0), limit - align)
        return lo, max(min(-(-hi // align) * align, limit), lo + align)

    x0, x1 = side(px, width)
    y0, y1 = side(py, height)
    return x0, y0, x1, y1


def _centres(lo: np.ndarray, hi: np.ndarray, sliver: np.ndarray, first: int, end: int) -> tuple[np.ndarray, np.ndarray]:
    """Per triangle, the first and last pixel whose centre lies between `lo` and `hi`, within
    `[first, end)`. None does where the last comes before the first."""
    start = np.where(sliver, np.floor(lo), np.ceil(lo - 0.5 - _EDGE_PX)).astype(np.int64)
    stop = np.where(sliver, np.ceil(hi), np.floor(hi - 0.5 + _EDGE_PX)).astype(np.int64)
    return np.maximum(start, first), np.minimum(stop, end - 1)


def _fragments(px: np.ndarray, py: np.ndarray, F: np.ndarray, window: Window):
    """Every `(tri, row, col, w0, w1, w2)` whose pixel centre a triangle holds, inside `window`."""
    x, y = px[F], py[F]  # (M, 3)
    area = (x[:, 1] - x[:, 0]) * (y[:, 2] - y[:, 0]) - (x[:, 2] - x[:, 0]) * (y[:, 1] - y[:, 0])
    sliver = np.abs(area) < _SLIVER_AREA_PX
    x_min, x_max = _centres(x.min(axis=1), x.max(axis=1), sliver, window[0], window[2])
    y_min, y_max = _centres(y.min(axis=1), y.max(axis=1), sliver, window[1], window[3])
    bw = x_max - x_min + 1
    bh = y_max - y_min + 1
    held = np.flatnonzero((area != 0) & (bw > 0) & (bh > 0))
    if held.size == 0:
        return None

    def rounded(size: np.ndarray) -> np.ndarray:
        step = np.searchsorted(_BLOCK_SIZES, size)
        return np.where(step < _BLOCK_SIZES.size, _BLOCK_SIZES[np.minimum(step, _BLOCK_SIZES.size - 1)], size)

    block = rounded(bw[held]) * 2**32 + rounded(bh[held])
    order = np.argsort(block, kind="stable")
    held, block = held[order], block[order]
    starts = np.flatnonzero(np.r_[True, block[1:] != block[:-1]])
    ends = np.r_[starts[1:], block.size]

    parts = []
    for start, end in zip(starts, ends):
        w, h = int(block[start] // 2**32), int(block[start] % 2**32)
        across, down = np.arange(w, dtype=np.int64), np.arange(h, dtype=np.int64)
        at_once = max(_PASS_PIXELS // (w * h), 1)
        for first in range(start, end, at_once):
            sel = held[first : min(first + at_once, end)]
            col = x_min[sel][:, None] + across  # (T, w)
            row = y_min[sel][:, None] + down  # (T, h)
            dx = x[sel][:, :, None] - (col.astype(np.float64) + 0.5)[:, None, :]  # (T, 3, w): corner minus centre
            dy = y[sel][:, :, None] - (row.astype(np.float64) + 0.5)[:, None, :]  # (T, 3, h)
            dx, dy = dx[:, :, None, :], dy[:, :, :, None]
            areas = area[sel][:, None, None]
            w0 = (dx[:, 1] * dy[:, 2] - dx[:, 2] * dy[:, 1]) / areas
            w1 = (dx[:, 2] * dy[:, 0] - dx[:, 0] * dy[:, 2]) / areas
            w2 = 1.0 - w0 - w1
            inside = (w0 >= 0) & (w1 >= 0) & (w2 >= 0)
            # A rounded-up block, or a sliver's, can pass the triangle's own box or the window.
            if (bw[sel] != w).any():
                inside &= (across < bw[sel][:, None])[:, None, :]
            if (bh[sel] != h).any():
                inside &= (down < bh[sel][:, None])[:, :, None]
            t, r, c = np.nonzero(inside)
            if t.size:
                parts.append((sel[t], row[t, r], col[t, c], w0[t, r, c], w1[t, r, c], w2[t, r, c]))
    return tuple(np.concatenate(column) for column in zip(*parts)) if parts else None


def _nearest(pixel: np.ndarray, depth: np.ndarray, tri: np.ndarray, n_pixels: int, n_tris: int) -> np.ndarray:
    """The winning fragment of every covered pixel, in the order of the pixels: the nearest, and of
    two at exactly one depth the one whose triangle comes first in `F`."""
    nearest = np.full(n_pixels, np.inf)
    np.minimum.at(nearest, pixel, depth)
    front = np.flatnonzero(depth == nearest[pixel])
    lowest = np.full(n_pixels, n_tris, dtype=np.int64)
    np.minimum.at(lowest, pixel[front], tri[front])
    front = front[tri[front] == lowest[pixel[front]]]
    winner = np.full(n_pixels, -1, dtype=np.int64)
    winner[pixel[front]] = front
    return winner[winner >= 0]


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
    window: Window | None = None,
) -> np.ndarray:
    """Z-buffer rasterise `(V, F)` into an `(height, width, 4)` uint8 RGBA canvas (see module
    docstring for the algorithm). With `normals=None` and no `materials_per_tri`, byte-identical to
    `render.rasterize(V, F, camera, width, height, origin, colors=colors)`.

    `uvs` is `(N, 2)` per-vertex texture coordinates; `textures` a list of decoded `(Th, Tw, 4)`
    uint8 images; `materials_per_tri` an `(M,)` index into `materials` (a list of `Material`); a
    material with `texture_index is not None` multiplies its `base_color` by the nearest sampled
    texel. `shading` defaults to `Shading()`. With `window` the result is that part of the canvas.
    """
    V = np.asarray(V, dtype=np.float64)
    F = np.asarray(F, dtype=np.int64)
    M = F.shape[0]
    screen, depth = render.project(V, camera)
    px = (screen[:, 0] - origin[0]) * camera.pixels_per_metre
    py = (origin[1] - screen[:, 1]) * camera.pixels_per_metre

    x0, y0, x1, y1 = window = window if window is not None else (0, 0, width, height)
    canvas = np.zeros((y1 - y0, x1 - x0, 4), dtype=np.uint8)
    fragments = _fragments(px, py, F, window) if M else None
    if fragments is None:
        return canvas

    if isinstance(colors, tuple):
        tri_colors = np.tile(np.array(colors, dtype=np.uint8), (M, 1))
    else:
        tri_colors = np.asarray(colors, dtype=np.uint8)

    i0, i1, i2 = F[:, 0], F[:, 1], F[:, 2]
    frag_tri, frag_row, frag_col, frag_w0, frag_w1, frag_w2 = fragments
    frag_pixel = (frag_row - y0) * (x1 - x0) + (frag_col - x0)
    frag_depth = frag_w0 * depth[i0[frag_tri]] + frag_w1 * depth[i1[frag_tri]] + frag_w2 * depth[i2[frag_tri]]
    winners = _nearest(frag_pixel, frag_depth, frag_tri, canvas.shape[0] * canvas.shape[1], M)

    w_tri = frag_tri[winners]
    w_row = frag_row[winners] - y0
    w_col = frag_col[winners] - x0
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
