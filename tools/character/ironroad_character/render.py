"""Orthographic software renderer: a numpy z-buffer rasteriser, a dependency-free
PNG writer (zlib only, no PIL/imageio), and `contact_sheet` for tiling previews.

Camera convention follows contract §1.6: yaw `phi` is measured about +Y, with
`phi = 0` the camera looking along -Z at the character's face and `phi = 180`
the camera behind the character looking along +Z; elevation `eps` is the
camera's angle above the ground plane. Rendering here is preview-only — no
output of this module is hashed or compared for conformance.
"""

from __future__ import annotations

import math
import struct
import zlib
from dataclasses import dataclass

import numpy as np

from . import contract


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
) -> np.ndarray:
    """Z-buffer rasterise triangles `(V: (N,3) f64, F: (M,3) i64)` into an `(height, width, 4)` uint8 RGBA canvas.

    `origin` is the screen-metre `(x, y)` point (camera-space, per `project`) that maps to pixel `(0, 0)`
    (top-left); +x screen metres map to +column, +y screen metres map to -row (image row 0 is the top,
    matching screen "up"). `colors` is either one flat RGB triple for every triangle or an `(M, 3)` uint8
    array of per-triangle colour. Pixels no triangle covers are left fully transparent (alpha 0)."""
    V = np.asarray(V, dtype=np.float64)
    F = np.asarray(F, dtype=np.int64)
    screen, depth = project(V, camera)
    px = (screen[:, 0] - origin[0]) * camera.pixels_per_metre
    py = (origin[1] - screen[:, 1]) * camera.pixels_per_metre  # flip: +screen-y is up, +row is down

    if isinstance(colors, tuple):
        tri_colors = np.tile(np.array(colors, dtype=np.uint8), (len(F), 1))
    else:
        tri_colors = np.asarray(colors, dtype=np.uint8)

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
        color_block[nearer, 0] = tri_colors[fi, 0]
        color_block[nearer, 1] = tri_colors[fi, 1]
        color_block[nearer, 2] = tri_colors[fi, 2]
        color_block[nearer, 3] = 255
        canvas[y_min : y_max + 1, x_min : x_max + 1] = color_block

    return canvas


def render_orthographic(
    V: np.ndarray,
    F: np.ndarray,
    yaw_deg: float,
    elevation_deg: float,
    pixels_per_metre: float,
    margin_m: float = 0.02,
    color: tuple[int, int, int] = (255, 255, 255),
) -> np.ndarray:
    """Render `(V, F)` orthographically (§1.6 camera convention), sizing the canvas to the mesh's own
    projected extent plus `margin_m` metres on every side. Returns `(H, W, 4)` uint8 RGBA."""
    camera = Camera(yaw_deg=yaw_deg, elevation_deg=elevation_deg, pixels_per_metre=pixels_per_metre)
    screen, _ = project(V, camera)
    lo = screen.min(axis=0) - margin_m
    hi = screen.max(axis=0) + margin_m
    width = max(int(math.ceil((hi[0] - lo[0]) * pixels_per_metre)), 1)
    height = max(int(math.ceil((hi[1] - lo[1]) * pixels_per_metre)), 1)
    origin = (lo[0], hi[1])  # pixel (0, 0) is top-left: min screen-x, max screen-y
    return rasterize(V, F, camera, width, height, origin, colors=color)


def contact_sheet(
    images: list[np.ndarray],
    columns: int | None = None,
    background: tuple[int, int, int, int] = (0, 0, 0, 0),
) -> np.ndarray:
    """Tile `(H, W, 4)` uint8 RGBA `images` (any per-image size) into one `(H2, W2, 4)` grid, left-to-right
    then top-to-bottom; `columns` defaults to `ceil(sqrt(len(images)))`. Cells narrower/shorter than the
    tallest/widest cell are top-left aligned on `background`."""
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
        sheet[y0 : y0 + h, x0 : x0 + w] = img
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
