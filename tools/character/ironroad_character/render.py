"""Orthographic software renderer: a numpy z-buffer rasteriser, a dependency-free
PNG writer (zlib only, no PIL/imageio), and `contact_sheet` for tiling previews.

Camera convention follows contract §1.6: yaw `phi` is measured about +Y, with
`phi = 0` the camera looking along -Z at the character's face and `phi = 180`
the camera behind the character looking along +Z; elevation `eps` is the
camera's angle above the ground plane. Rendering here is preview-only — no
output of this module is hashed or compared for conformance.

`rasterize`/`render_orthographic` optionally take per-vertex `normals` and
Lambert-shade under a fixed camera-relative key light (`key_light_world`,
`KEY_LIGHT_CAMERA`/`AMBIENT`/`DIFFUSE`); `render_orthographic` additionally
supersamples (default 3x) and downsamples with premultiplied alpha for
anti-aliased edges. With `normals=None`/`supersample=1` the output is
byte-identical to the unlit, unsupersampled renderer.
"""

from __future__ import annotations

import math
import struct
import zlib
from dataclasses import dataclass

import numpy as np

from . import contract

# The proof renderer's fixed key light: (lx, ly, lz) toward the light, in
# the (right, up, -forward) camera basis -- upper-left, behind the camera.
KEY_LIGHT_CAMERA = (-0.35, 0.60, 0.72)
AMBIENT = 0.30
DIFFUSE = 0.70


@dataclass(frozen=True)
class Camera:
    """An orthographic camera: yaw/elevation in degrees (contract §1.6), scale in pixels per metre."""

    yaw_deg: float
    elevation_deg: float
    pixels_per_metre: float


def camera_axes(yaw_deg: float, elevation_deg: float) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """`(right, up, forward)` unit vectors (shape (3,) float64 each) in canonical space for yaw/elevation (§1.6)."""
    phi = math.radians(yaw_deg)
    eps = math.radians(elevation_deg)
    # Horizontal look direction: phi=0 -> -Z (the face), phi=180 -> +Z (the back).
    # This is the right-hand rotation of (0, 0, -1) about +Y by phi:
    # R_y(phi) = [[cos, 0, sin], [0, 1, 0], [-sin, 0, cos]].
    hx, hz = -math.sin(phi), -math.cos(phi)
    # Elevation tilts the look direction down toward the ground as eps grows.
    forward = np.array([hx * math.cos(eps), -math.sin(eps), hz * math.cos(eps)], dtype=np.float64)
    forward = forward / np.linalg.norm(forward)
    world_up = np.array([0.0, 1.0, 0.0], dtype=np.float64)
    right = np.cross(forward, world_up)
    right = right / np.linalg.norm(right)
    up = np.cross(right, forward)
    return right, up, forward


def project(V: np.ndarray, camera: Camera) -> tuple[np.ndarray, np.ndarray]:
    """Orthographic projection of `(N, 3)` float64 world positions: returns screen metres `(N, 2)` (x right, y up)
    and camera-space depth `(N,)` (increases away from the camera, along `forward`)."""
    V = np.asarray(V, dtype=np.float64)
    right, up, forward = camera_axes(camera.yaw_deg, camera.elevation_deg)
    screen = np.stack([V @ right, V @ up], axis=-1)
    depth = V @ forward
    return screen, depth


def key_light_world(camera: Camera) -> np.ndarray:
    """The key light's direction *toward* the light, in world space, for `camera`:
    `KEY_LIGHT_CAMERA`'s (right, up, -forward) camera-basis components combined
    via `camera_axes`, normalised to unit length."""
    right, up, forward = camera_axes(camera.yaw_deg, camera.elevation_deg)
    lx, ly, lz = KEY_LIGHT_CAMERA
    light = lx * right + ly * up - lz * forward
    return light / np.linalg.norm(light)


def canvas_and_origin(V: np.ndarray, camera: Camera, margin_m: float) -> tuple[int, int, tuple[float, float]]:
    """The `(width, height)` canvas and screen-metre `origin` that `render_orthographic`
    uses: sized to `V`'s own projected extent under `camera` plus `margin_m` metres
    on every side (Appendix E's "canvas: derived", per-mesh rather than the whole render volume)."""
    screen, _ = project(V, camera)
    lo = screen.min(axis=0) - margin_m
    hi = screen.max(axis=0) + margin_m
    width = max(int(math.ceil((hi[0] - lo[0]) * camera.pixels_per_metre)), 1)
    height = max(int(math.ceil((hi[1] - lo[1]) * camera.pixels_per_metre)), 1)
    origin = (lo[0], hi[1])  # pixel (0, 0) is top-left: min screen-x, max screen-y
    return width, height, origin


def canvas_for_render_volume(pixels_per_metre: float, elevation_deg: float = 0.0) -> tuple[int, int]:
    """`(width, height)` pixels that fit `contract.RENDER_VOLUME` at any yaw, for a camera at this
    elevation and scale — the derivation contract Appendix E calls "canvas: derived"."""
    (x0, x1), (y0, y1), (z0, z1) = contract.RENDER_VOLUME
    # Worst-case horizontal extent over all yaws is the footprint's diagonal.
    horiz_extent = math.hypot(x1 - x0, z1 - z0)
    eps = math.radians(elevation_deg)
    vert_extent = (y1 - y0) * math.cos(eps) + horiz_extent * math.sin(abs(eps))
    width = math.ceil(horiz_extent * pixels_per_metre)
    height = math.ceil(vert_extent * pixels_per_metre)
    return width, height


def _triangle_bbox_px(pts: np.ndarray, width: int, height: int) -> tuple[int, int, int, int]:
    """Inclusive pixel bbox `(x_min, x_max, y_min, y_max)` of a `(3, 2)` array of pixel coords, clipped to canvas."""
    x_min = max(int(math.floor(pts[:, 0].min())), 0)
    x_max = min(int(math.ceil(pts[:, 0].max())), width - 1)
    y_min = max(int(math.floor(pts[:, 1].min())), 0)
    y_max = min(int(math.ceil(pts[:, 1].max())), height - 1)
    return x_min, x_max, y_min, y_max


def rasterize(
    V: np.ndarray,
    F: np.ndarray,
    camera: Camera,
    width: int,
    height: int,
    origin: tuple[float, float],
    colors: np.ndarray | tuple[int, int, int] = (255, 255, 255),
    normals: np.ndarray | None = None,
) -> np.ndarray:
    """Z-buffer rasterise triangles `(V: (N,3) f64, F: (M,3) i64)` into an `(height, width, 4)` uint8 RGBA canvas.

    `origin` is the screen-metre `(x, y)` point (camera-space, per `project`) that maps to pixel `(0, 0)`
    (top-left); +x screen metres map to +column, +y screen metres map to -row (image row 0 is the top,
    matching screen "up"). `colors` is either one flat RGB triple for every triangle or an `(M, 3)` uint8
    array of per-triangle colour. Pixels no triangle covers are left fully transparent (alpha 0).

    `normals` is optional per-vertex `(N, 3)` world-space normals. When given, every covered pixel is
    Lambert-shaded under the fixed key light (`key_light_world`, `AMBIENT`/`DIFFUSE`) from its own
    barycentric-interpolated, renormalised normal; a normal facing away from the camera (an open shell
    seen from inside, or reversed winding) is negated first so it shades like its front, and a
    zero-length interpolated normal is taken as facing the camera. With `normals=None` the output
    is byte-identical to the flat-coloured renderer."""
    V = np.asarray(V, dtype=np.float64)
    F = np.asarray(F, dtype=np.int64)
    screen, depth = project(V, camera)
    px = (screen[:, 0] - origin[0]) * camera.pixels_per_metre
    py = (origin[1] - screen[:, 1]) * camera.pixels_per_metre  # flip: +screen-y is up, +row is down

    if isinstance(colors, tuple):
        tri_colors = np.tile(np.array(colors, dtype=np.uint8), (len(F), 1))
    else:
        tri_colors = np.asarray(colors, dtype=np.uint8)

    lit = normals is not None
    if lit:
        N = np.asarray(normals, dtype=np.float64)
        _, _, forward = camera_axes(camera.yaw_deg, camera.elevation_deg)
        light = key_light_world(camera)

    canvas = np.zeros((height, width, 4), dtype=np.uint8)
    zbuf = np.full((height, width), np.inf, dtype=np.float64)

    for fi in range(len(F)):
        i0, i1, i2 = F[fi]
        p0 = np.array([px[i0], py[i0]])
        p1 = np.array([px[i1], py[i1]])
        p2 = np.array([px[i2], py[i2]])
        area = (p1[0] - p0[0]) * (p2[1] - p0[1]) - (p2[0] - p0[0]) * (p1[1] - p0[1])
        if area == 0:
            continue  # degenerate in screen space
        x_min, x_max, y_min, y_max = _triangle_bbox_px(np.stack([p0, p1, p2]), width, height)
        if x_max < x_min or y_max < y_min:
            continue
        xs = np.arange(x_min, x_max + 1) + 0.5
        ys = np.arange(y_min, y_max + 1) + 0.5
        gx, gy = np.meshgrid(xs, ys)

        w0 = ((p1[0] - gx) * (p2[1] - gy) - (p2[0] - gx) * (p1[1] - gy)) / area
        w1 = ((p2[0] - gx) * (p0[1] - gy) - (p0[0] - gx) * (p2[1] - gy)) / area
        w2 = 1.0 - w0 - w1
        # w0..w2 are already correctly-signed barycentric coordinates (dividing by `area`,
        # whatever its sign, normalises them), so "inside" needs no branch on winding.
        inside = (w0 >= 0) & (w1 >= 0) & (w2 >= 0)
        if not inside.any():
            continue

        tri_depth = w0 * depth[i0] + w1 * depth[i1] + w2 * depth[i2]
        block = zbuf[y_min : y_max + 1, x_min : x_max + 1]
        nearer = inside & (tri_depth < block)
        if not nearer.any():
            continue
        block[nearer] = tri_depth[nearer]
        zbuf[y_min : y_max + 1, x_min : x_max + 1] = block

        color_block = canvas[y_min : y_max + 1, x_min : x_max + 1]
        if lit:
            n0, n1, n2 = N[i0], N[i1], N[i2]
            n_interp = w0[..., None] * n0 + w1[..., None] * n1 + w2[..., None] * n2
            n_len = np.linalg.norm(n_interp, axis=-1, keepdims=True)
            zero_len = (n_len[..., 0] == 0)
            safe_len = np.where(n_len == 0, 1.0, n_len)
            n_unit = n_interp / safe_len
            n_unit = np.where(zero_len[..., None], -forward[np.newaxis, np.newaxis, :], n_unit)
            facing_away = np.einsum("...k,k->...", n_unit, forward) > 0
            n_unit = np.where(facing_away[..., None], -n_unit, n_unit)
            n_dot_l = np.einsum("...k,k->...", n_unit, light)
            shade = AMBIENT + DIFFUSE * np.clip(n_dot_l, 0.0, None)
            shaded = np.clip(np.round(tri_colors[fi].astype(np.float64)[np.newaxis, np.newaxis, :] * shade[..., None]), 0, 255).astype(np.uint8)
            color_block[nearer, 0] = shaded[..., 0][nearer]
            color_block[nearer, 1] = shaded[..., 1][nearer]
            color_block[nearer, 2] = shaded[..., 2][nearer]
        else:
            color_block[nearer, 0] = tri_colors[fi, 0]
            color_block[nearer, 1] = tri_colors[fi, 1]
            color_block[nearer, 2] = tri_colors[fi, 2]
        color_block[nearer, 3] = 255
        canvas[y_min : y_max + 1, x_min : x_max + 1] = color_block

    return canvas


def _downsample_premultiplied(canvas: np.ndarray, s: int) -> np.ndarray:
    """Downsample an `(H*s, W*s, 4)` uint8 RGBA canvas to `(H, W, 4)` by averaging each `s x s`
    block with premultiplied alpha: `a = mean(alpha)`, `rgb = sum(rgb * alpha) / sum(alpha)`
    (0 where the alpha sum is 0), rounded to uint8."""
    hs, ws, _ = canvas.shape
    h, w = hs // s, ws // s
    blocks = canvas.reshape(h, s, w, s, 4).astype(np.float64)
    alpha = blocks[..., 3]  # (h, s, w, s)
    rgb = blocks[..., :3]  # (h, s, w, s, 3)
    alpha_sum = alpha.sum(axis=(1, 3))  # (h, w)
    rgb_sum = (rgb * alpha[..., np.newaxis]).sum(axis=(1, 3))  # (h, w, 3)
    safe_sum = np.where(alpha_sum == 0, 1.0, alpha_sum)
    rgb_avg = np.where(alpha_sum[..., np.newaxis] == 0, 0.0, rgb_sum / safe_sum[..., np.newaxis])
    a_avg = alpha_sum / (s * s)
    out = np.empty((h, w, 4), dtype=np.uint8)
    out[..., :3] = np.clip(np.round(rgb_avg), 0, 255).astype(np.uint8)
    out[..., 3] = np.clip(np.round(a_avg), 0, 255).astype(np.uint8)
    return out


def render_orthographic(
    V: np.ndarray,
    F: np.ndarray,
    yaw_deg: float,
    elevation_deg: float,
    pixels_per_metre: float,
    margin_m: float = 0.02,
    color: tuple[int, int, int] = (255, 255, 255),
    normals: np.ndarray | None = None,
    supersample: int = 3,
) -> np.ndarray:
    """Render `(V, F)` orthographically (§1.6 camera convention), sizing the canvas to the mesh's own
    projected extent plus `margin_m` metres on every side. Returns `(H, W, 4)` uint8 RGBA.

    `normals` is passed through to `rasterize` for Lambert shading. `supersample` (default 3) rasterises
    at `supersample` times the pixel density and downsamples with premultiplied alpha for anti-aliased
    edges; `supersample=1` reproduces the unsupersampled renderer's output exactly."""
    camera = Camera(yaw_deg=yaw_deg, elevation_deg=elevation_deg, pixels_per_metre=pixels_per_metre)
    width, height, origin = canvas_and_origin(V, camera, margin_m)
    if supersample == 1:
        return rasterize(V, F, camera, width, height, origin, colors=color, normals=normals)
    s = int(supersample)
    ss_camera = Camera(yaw_deg=yaw_deg, elevation_deg=elevation_deg, pixels_per_metre=pixels_per_metre * s)
    ss_canvas = rasterize(V, F, ss_camera, width * s, height * s, origin, colors=color, normals=normals)
    return _downsample_premultiplied(ss_canvas, s)


def contact_sheet(
    images: list[np.ndarray],
    columns: int | None = None,
    background: tuple[int, int, int, int] = (0, 0, 0, 0),
) -> np.ndarray:
    """Tile `(H, W, 4)` uint8 RGBA `images` (any per-image size) into one `(H2, W2, 4)` grid, left-to-right
    then top-to-bottom; `columns` defaults to `ceil(sqrt(len(images)))`. Cells narrower/shorter than the
    tallest/widest cell are top-left aligned on `background`. Each image is alpha-composited over the
    `background` (straight-alpha "over"), so a transparent or anti-aliased pixel shows the ground through
    it; over the default transparent background an image lands unchanged."""
    if not images:
        raise ValueError("contact_sheet requires at least one image")
    n = len(images)
    if columns is None:
        columns = int(math.ceil(math.sqrt(n)))
    rows = int(math.ceil(n / columns))
    cell_w = max(img.shape[1] for img in images)
    cell_h = max(img.shape[0] for img in images)
    sheet = np.empty((rows * cell_h, columns * cell_w, 4), dtype=np.uint8)
    sheet[:, :] = np.array(background, dtype=np.uint8)
    for idx, img in enumerate(images):
        r, c = divmod(idx, columns)
        h, w = img.shape[:2]
        y0, x0 = r * cell_h, c * cell_w
        src = np.asarray(img, dtype=np.float64)
        dst = sheet[y0 : y0 + h, x0 : x0 + w].astype(np.float64)
        sa = src[..., 3:4] / 255.0
        da = dst[..., 3:4] / 255.0
        out_a = sa + da * (1.0 - sa)
        safe_a = np.where(out_a == 0, 1.0, out_a)
        out_rgb = (src[..., :3] * sa + dst[..., :3] * da * (1.0 - sa)) / safe_a
        out = np.concatenate([out_rgb, out_a * 255.0], axis=-1)
        sheet[y0 : y0 + h, x0 : x0 + w] = np.clip(np.round(out), 0, 255).astype(np.uint8)
    return sheet


def encode_png(rgba: np.ndarray) -> bytes:
    """Encode an `(H, W, 4)` uint8 RGBA array as PNG bytes: 8-bit truecolour+alpha, no filtering, zlib
    deflate only — no PIL/imageio, no third-party imaging library."""
    rgba = np.asarray(rgba, dtype=np.uint8)
    if rgba.ndim != 3 or rgba.shape[2] != 4:
        raise ValueError("encode_png expects an (H, W, 4) uint8 RGBA array")
    height, width, _ = rgba.shape

    def chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data))

    signature = b"\x89PNG\r\n\x1a\n"
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)  # bit depth 8, colour type 6 = RGBA
    # Filter type 0 (None) on every scanline.
    raw = bytearray()
    row_bytes = width * 4
    for row in range(height):
        raw.append(0)
        raw.extend(rgba[row].tobytes())
    idat = zlib.compress(bytes(raw), 9)
    return signature + chunk(b"IHDR", ihdr) + chunk(b"IDAT", idat) + chunk(b"IEND", b"")


def write_png(path: str, rgba: np.ndarray) -> None:
    """Write an `(H, W, 4)` uint8 RGBA array to `path` as a PNG file (see `encode_png`)."""
    with open(path, "wb") as f:
        f.write(encode_png(rgba))
