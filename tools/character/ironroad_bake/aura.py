"""The prayer aura, §6 and §2.12: pool, cast and contact shadow as image-space
ellipses with a radial alpha falloff, the rim as a dilated-silhouette
outline, motes as a deterministic SplitMix64 point set, and the halo as
camera-facing disc geometry the rasteriser z-tests like anything else
(design "Aura", plan Task 5).

Colours are the design's D4 frozen palette: pool and cast in gold `#F2C94C`,
motes in `#FFE9A3`, the halo white at the centre shading to gold at the rim
(design: "halo gold to white at the centre" -- read as naming where the
white sits, matching a glow's usual bright core).
"""

from __future__ import annotations

import math
from functools import lru_cache

import numpy as np
from ironroad_character import contract, render

__all__ = [
    "GOLD",
    "MOTE_COLOR",
    "WHITE",
    "pool",
    "cast",
    "contact_shadow",
    "rim_outline",
    "motes",
    "halo_disc",
]

GOLD = (0xF2, 0xC9, 0x4C)
MOTE_COLOR = (0xFF, 0xE9, 0xA3)
WHITE = (255, 255, 255)

_POOL_ALPHA = 0.35
_CAST_ALPHA = 0.18
_CONTACT_SHADOW_ALPHA = 0.35
_CONTACT_SHADOW_COLOR = (0, 0, 0)
_CAST_MAX_RADIUS_M = 0.95


# --------------------------------------------------------------------------
# Shared: a world-plane ellipse, affine-mapped to pixels (orthographic
# projection of a plane is an affine map), radial-falloff filled.
# --------------------------------------------------------------------------


def _ground_plane_affine(camera: render.Camera, origin: tuple[float, float], ppm: float, ground_world: np.ndarray):
    """`(M (2,2), p0 (2,))`: pixel = `M @ (x, z) + p0` for a point `ground_world + (x, 0, z)`,
    `x`/`z` local offsets on the ground plane (metres). Orthographic projection is linear, so this
    holds exactly for every `(x, z)`, not just a sampled boundary."""
    right, up, _ = render.camera_axes(camera.yaw_deg, camera.elevation_deg)
    ground_world = np.asarray(ground_world, dtype=np.float64)

    def _px(offset_xz: tuple[float, float]) -> np.ndarray:
        V = ground_world + np.array([offset_xz[0], 0.0, offset_xz[1]], dtype=np.float64)
        sx = V @ right
        sy = V @ up
        return np.array([(sx - origin[0]) * ppm, (origin[1] - sy) * ppm])

    p0 = _px((0.0, 0.0))
    dx = _px((1.0, 0.0)) - p0
    dz = _px((0.0, 1.0)) - p0
    M = np.stack([dx, dz], axis=1)  # columns: d(pixel)/dx, d(pixel)/dz
    return M, p0


def _fill_ellipse(
    canvas: np.ndarray,
    camera: render.Camera,
    origin: tuple[float, float],
    ppm: float,
    ground_world: np.ndarray,
    radius_x: float,
    radius_z: float,
    color: tuple[int, int, int],
    peak_alpha: float,
    falloff: bool,
) -> None:
    """Composite a ground-plane ellipse (world radii `radius_x`, `radius_z`) onto `canvas` in
    place, straight-alpha "over": `peak_alpha` at the centre, `0` at the edge if `falloff`, else a
    flat `peak_alpha` everywhere inside."""
    height, width = canvas.shape[:2]
    M, p0 = _ground_plane_affine(camera, origin, ppm, ground_world)
    half_w = math.sqrt((M[0, 0] * radius_x) ** 2 + (M[0, 1] * radius_z) ** 2)
    half_h = math.sqrt((M[1, 0] * radius_x) ** 2 + (M[1, 1] * radius_z) ** 2)
    x_min = max(int(math.floor(p0[0] - half_w)), 0)
    x_max = min(int(math.ceil(p0[0] + half_w)), width - 1)
    y_min = max(int(math.floor(p0[1] - half_h)), 0)
    y_max = min(int(math.ceil(p0[1] + half_h)), height - 1)
    if x_max < x_min or y_max < y_min:
        return

    try:
        M_inv = np.linalg.inv(M)
    except np.linalg.LinAlgError:
        return

    cols = np.arange(x_min, x_max + 1) + 0.5
    rows = np.arange(y_min, y_max + 1) + 0.5
    gx, gy = np.meshgrid(cols, rows)
    dpx = gx - p0[0]
    dpy = gy - p0[1]
    local_x = M_inv[0, 0] * dpx + M_inv[0, 1] * dpy
    local_z = M_inv[1, 0] * dpx + M_inv[1, 1] * dpy
    t = np.sqrt((local_x / radius_x) ** 2 + (local_z / radius_z) ** 2)
    inside = t <= 1.0
    if not inside.any():
        return
    alpha = np.where(inside, peak_alpha * (1.0 - t) if falloff else peak_alpha, 0.0)
    alpha = np.clip(alpha, 0.0, 1.0)

    block = canvas[y_min : y_max + 1, x_min : x_max + 1].astype(np.float64)
    src_a = alpha[..., None]
    src_rgb = np.array(color, dtype=np.float64)[None, None, :]
    dst_a = block[..., 3:4] / 255.0
    out_a = src_a + dst_a * (1.0 - src_a)
    safe_a = np.where(out_a == 0, 1.0, out_a)
    out_rgb = (src_rgb * src_a + block[..., :3] * dst_a * (1.0 - src_a)) / safe_a
    out = np.concatenate([out_rgb, out_a * 255.0], axis=-1)
    canvas[y_min : y_max + 1, x_min : x_max + 1] = np.clip(np.round(out), 0, 255).astype(np.uint8)


def pool(canvas: np.ndarray, camera: render.Camera, origin: tuple[float, float], ppm: float, ground_world: np.ndarray, a: float, color: tuple[int, int, int] = GOLD) -> None:
    """The §6 pool ellipse (radii `(0.36, 0.48) x (1 + 0.5a)`, minor along z, major along x) onto
    `canvas` in place: a radial alpha falloff from 0.35 at the centre to 0 at the edge."""
    growth = 1.0 + 0.5 * a
    radius_z = contract.POOL_RADII["z"] * growth
    radius_x = contract.POOL_RADII["x"] * growth
    _fill_ellipse(canvas, camera, origin, ppm, ground_world, radius_x, radius_z, color, _POOL_ALPHA, falloff=True)


def cast(canvas: np.ndarray, camera: render.Camera, origin: tuple[float, float], ppm: float, ground_world: np.ndarray, a: float, color: tuple[int, int, int] = GOLD) -> None:
    """The §6 cast disc (radius `min(0.45 + 0.50a, 0.95)`) onto `canvas` in place: a radial alpha
    falloff from 0.18 at the centre to 0 at the edge."""
    radius = min(0.45 + 0.50 * a, _CAST_MAX_RADIUS_M)
    _fill_ellipse(canvas, camera, origin, ppm, ground_world, radius, radius, color, _CAST_ALPHA, falloff=True)


def contact_shadow(canvas: np.ndarray, camera: render.Camera, origin: tuple[float, float], ppm: float, ground_world: np.ndarray) -> None:
    """A flat, dark ground ellipse (radii `(0.18, 0.12)` m, x/z) at alpha 0.35, no falloff."""
    _fill_ellipse(canvas, camera, origin, ppm, ground_world, 0.18, 0.12, _CONTACT_SHADOW_COLOR, _CONTACT_SHADOW_ALPHA, falloff=False)


# --------------------------------------------------------------------------
# Rim: dilate the silhouette, keep only the new ring
# --------------------------------------------------------------------------


def _dilated(mask: np.ndarray, steps: int) -> np.ndarray:
    """`mask` grown by one pixel up, down, left and right, `steps` times."""
    for _ in range(steps):
        grown = mask.copy()
        grown[1:] |= mask[:-1]
        grown[:-1] |= mask[1:]
        grown[:, 1:] |= mask[:, :-1]
        grown[:, :-1] |= mask[:, 1:]
        mask = grown
    return mask


def rim_outline(rgba: np.ndarray, a: float, color: tuple[int, int, int] = GOLD, width_px: float = 2.0) -> None:
    """Composite the §6 rim onto `rgba` in place: the alpha-covered silhouette dilated by
    `round(width_px)` pixels, minus the silhouette itself, at alpha `0.8a`.

    Only the ring's own pixels (fancy-indexed, not the whole canvas) go through the float
    compositing maths: on a full supersampled character canvas the ring is a small fraction of the
    frame, and materialising a whole extra float64 copy of the canvas to composite a thin outline
    measured at 694 ms of a per-frame equipment-profile render -- about 45 % of that frame's wall
    time -- for work that touches under 5 % of its pixels."""
    mask = rgba[..., 3] > 0
    if not mask.any():
        return
    n = max(int(round(width_px)), 0)
    if n == 0:
        return
    ring = _dilated(mask, n) & ~mask
    if not ring.any():
        return
    peak = np.clip(0.8 * a, 0.0, 1.0)
    dst = rgba[ring].astype(np.float64)  # (K, 4)
    src_rgb = np.array(color, dtype=np.float64)
    dst_a = dst[:, 3] / 255.0
    src_a = np.full(dst.shape[0], peak)
    out_a = src_a + dst_a * (1.0 - src_a)
    safe_a = np.where(out_a == 0, 1.0, out_a)
    out_rgb = (src_rgb[None, :] * src_a[:, None] + dst[:, :3] * dst_a[:, None] * (1.0 - src_a[:, None])) / safe_a[:, None]
    out = np.concatenate([out_rgb, (out_a * 255.0)[:, None]], axis=-1)
    rgba[ring] = np.clip(np.round(out), 0, 255).astype(np.uint8)


# --------------------------------------------------------------------------
# Motes: FNV-1a(key) seeds a SplitMix64 stream
# --------------------------------------------------------------------------


def _fnv1a_64(data: bytes) -> int:
    h = 0xCBF29CE484222325
    for byte in data:
        h = ((h ^ byte) * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
    return h


def _splitmix64(state: int):
    state = (state + 0x9E3779B97F4A7C15) & 0xFFFFFFFFFFFFFFFF
    z = state
    z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & 0xFFFFFFFFFFFFFFFF
    z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & 0xFFFFFFFFFFFFFFFF
    z = z ^ (z >> 31)
    return state, z


@lru_cache(maxsize=8)
def _mote_seeds(key_hex: str, count: int) -> np.ndarray:
    """`(count, 4)`: each mote's place across and down the bounds, and the way it drifts."""
    state = _fnv1a_64(key_hex.encode("ascii"))
    seeds = []
    for _ in range(count):
        state, r1 = _splitmix64(state)
        state, r2 = _splitmix64(state)
        state, r3 = _splitmix64(state)
        angle = (r3 / 2**64) * 2.0 * math.pi
        seeds.append((r1 / 2**64, r2 / 2**64, math.cos(angle), math.sin(angle)))
    return np.array(seeds, dtype=np.float64)


def motes(
    rgba: np.ndarray,
    key_hex: str,
    bounds_px: tuple[int, int, int, int],
    a: float,
    frame: int,
    reduce_motion: bool,
    color: tuple[int, int, int] = MOTE_COLOR,
    corner: tuple[int, int] = (0, 0),
) -> None:
    """Composite `12 + 48a` two-pixel motes onto `rgba` in place, within `bounds_px`
    `(x0, y0, x1, y1)` (the character's own bounding box): positions from a SplitMix64 stream
    seeded by `FNV-1a(key_hex)`, drifting with `frame` unless `reduce_motion`. `rgba` can be a part
    of the canvas that `bounds_px` is on, from `corner` `(x, y)`."""
    count = int(round(12 + 48 * a))
    if count <= 0:
        return
    x0, y0, x1, y1 = bounds_px
    w, h = max(x1 - x0, 1), max(y1 - y0, 1)
    across, down, drift_x, drift_y = _mote_seeds(key_hex, count).T
    drift = 0.6 * (0 if reduce_motion else int(frame))
    px = np.rint(x0 + (across * w + drift * drift_x) % w).astype(np.int64) - corner[0]
    py = np.rint(y0 + (down * h + drift * drift_y) % h).astype(np.int64) - corner[1]
    x = (px[:, None] + np.array([0, 1, 0, 1])).reshape(-1)
    y = (py[:, None] + np.array([0, 0, 1, 1])).reshape(-1)
    held = (y >= 0) & (y < rgba.shape[0]) & (x >= 0) & (x < rgba.shape[1])
    rgba[y[held], x[held]] = (*color, 255)


# --------------------------------------------------------------------------
# Halo: camera-facing disc geometry, z-tested with the rest of the scene
# --------------------------------------------------------------------------


def halo_disc(center_world: np.ndarray, camera: render.Camera, radius: float = contract.HALO_RADIUS, segments: int = 24, bands: int = 4):
    """`(V (N,3), F (M,3), colors (M,3) uint8)`: a tessellated disc of `radius` metres at
    `center_world`, in the plane perpendicular to the camera's forward (a camera-facing
    billboard), white at the centre shading to gold at the rim in `bands` flat-shaded rings
    (design D4). Meant to be concatenated into the same z-buffered draw call as the rest of the
    character (§6: "drawn before the character with the depth test on")."""
    right, up, _ = render.camera_axes(camera.yaw_deg, camera.elevation_deg)
    center = np.asarray(center_world, dtype=np.float64)
    angles = np.linspace(0.0, 2.0 * math.pi, segments, endpoint=False)
    ring_dirs = np.cos(angles)[:, None] * right[None, :] + np.sin(angles)[:, None] * up[None, :]

    V = [center]
    F: list[list[int]] = []
    C: list[tuple[int, int, int]] = []
    prev_start = None
    for band in range(1, bands + 1):
        r = radius * band / bands
        ring = center[None, :] + r * ring_dirs
        ring_start = len(V)
        V.extend(list(ring))
        t = (band - 0.5) / bands
        color = tuple(int(round(WHITE[k] + (GOLD[k] - WHITE[k]) * t)) for k in range(3))
        if band == 1:
            for i in range(segments):
                j = (i + 1) % segments
                F.append([0, ring_start + i, ring_start + j])
                C.append(color)
        else:
            for i in range(segments):
                j = (i + 1) % segments
                a0, a1 = prev_start + i, prev_start + j
                b0, b1 = ring_start + i, ring_start + j
                F.append([a0, b0, b1])
                C.append(color)
                F.append([a0, b1, a1])
                C.append(color)
        prev_start = ring_start

    return np.array(V, dtype=np.float64), np.array(F, dtype=np.int64), np.array(C, dtype=np.uint8)
