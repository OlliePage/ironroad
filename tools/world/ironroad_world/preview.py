"""Preview images (world contract §11.1's `design/assets/world/previews/`): a
route-map chart PNG (§7) projecting a region's nodes/legs at their chart
positions, and a top-down vista PNG (§6) projecting one composed vista's
road, props and character position onto the XZ plane.

No conformance test names a preview (`§12` has no `W-PREVIEW-*` row); these
are diagnostic tools for `build`/`compose` (Task 5's `cli.py`) to write
alongside a region or vista document. Ground rules allow no image library, so
this is a small pure-Python PNG writer: 8-bit RGB, no interlacing, filter
type 0 (`None`) on every scanline, `zlib` (stdlib) for DEFLATE.
"""

from __future__ import annotations

import struct
import zlib

import numpy as np

from .graph import Region

__all__ = ["encode_png", "chart_png", "vista_png"]

# §2.1 node-kind colour (diagnostic only; not a contract value).
_KIND_COLORS: dict[str, tuple[int, int, int]] = {
    "waypoint": (150, 150, 150),
    "campfire": (230, 120, 40),
    "merchant": (80, 140, 220),
    "treasure": (210, 180, 40),
    "event": (150, 90, 200),
    "boss": (200, 40, 40),
}

# §2.6 prop-class colour (diagnostic only).
_CLASS_COLORS: dict[str, tuple[int, int, int]] = {
    "tree": (40, 130, 60),
    "rock": (120, 120, 120),
    "ruin": (150, 110, 80),
    "structure": (90, 90, 160),
    "marker": (200, 170, 60),
    "light": (230, 210, 90),
    "creature": (200, 90, 90),
    "boss": (200, 40, 40),
}

_BACKGROUND = (245, 245, 242)
_ROAD_COLOR = (110, 110, 110)
_SHORTCUT_COLOR = (190, 150, 60)
_CHARACTER_COLOR = (30, 30, 220)


def encode_png(pixels: np.ndarray) -> bytes:
    """`pixels`: an `(H, W, 3)` `uint8` array. Returns 8-bit RGB PNG bytes."""
    if pixels.dtype != np.uint8 or pixels.ndim != 3 or pixels.shape[2] != 3:
        raise ValueError("encode_png: expected an (H, W, 3) uint8 array")
    height, width, _channels = pixels.shape

    def chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    sig = b"\x89PNG\r\n\x1a\n"
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    raw = bytearray()
    for row in range(height):
        raw.append(0)  # filter type 0 (None) for every scanline
        raw.extend(pixels[row].tobytes())
    idat = zlib.compress(bytes(raw), 9)
    return sig + chunk(b"IHDR", ihdr) + chunk(b"IDAT", idat) + chunk(b"IEND", b"")


def _fill_circle(canvas: np.ndarray, cx: int, cy: int, r: int, color: tuple[int, int, int]) -> None:
    h, w, _c = canvas.shape
    r = max(r, 1)
    x0, x1 = max(0, cx - r), min(w, cx + r + 1)
    y0, y1 = max(0, cy - r), min(h, cy + r + 1)
    if x0 >= x1 or y0 >= y1:
        return
    ys, xs = np.mgrid[y0:y1, x0:x1]
    mask = (xs - cx) ** 2 + (ys - cy) ** 2 <= r * r
    canvas[y0:y1, x0:x1][mask] = color


def _draw_line(canvas: np.ndarray, x0: int, y0: int, x1: int, y1: int, color: tuple[int, int, int]) -> None:
    h, w, _c = canvas.shape
    steps = max(abs(x1 - x0), abs(y1 - y0), 1)
    for i in range(steps + 1):
        t = i / steps
        x = round(x0 + (x1 - x0) * t)
        y = round(y0 + (y1 - y0) * t)
        if 0 <= x < w and 0 <= y < h:
            canvas[y, x] = color


def chart_png(region: Region, node_states: dict[str, str] | None = None, scale: int = 1) -> bytes:
    """§7's route-map chart, rendered at `region.content_size` (× `scale`):
    legs as lines (shortcuts in a second colour), nodes as filled circles
    coloured by kind, with a small inner ring for `node_states`' §2.10 glyph
    (`hidden` nodes are skipped entirely; `revealed` gets a white outline
    ring, `spent` a black one, `reached` -- the default when `node_states`
    is not given -- a plain fill, no ring).
    """
    width = region.content_size["width"] * scale
    height = region.content_size["height"] * scale
    canvas = np.full((height, width, 3), _BACKGROUND, dtype=np.uint8)

    pos = {n.id: n.position for n in region.nodes}
    for leg in region.legs:
        x0, y0 = pos[leg.from_id]
        x1, y1 = pos[leg.to_id]
        color = _ROAD_COLOR if leg.kind == "road" else _SHORTCUT_COLOR
        _draw_line(canvas, x0 * scale, y0 * scale, x1 * scale, y1 * scale, color)

    states = node_states or {}
    for node in region.nodes:
        state = states.get(node.id, "reached")
        if state == "hidden":
            continue
        x, y = node.position
        color = _KIND_COLORS.get(node.kind, (120, 120, 120))
        _fill_circle(canvas, x * scale, y * scale, 8 * scale, color)
        if state == "spent":
            _fill_circle(canvas, x * scale, y * scale, 3 * scale, (0, 0, 0))
        elif state == "revealed":
            _fill_circle(canvas, x * scale, y * scale, 3 * scale, (255, 255, 255))
    return encode_png(canvas)


def vista_png(doc: dict, px_per_m: float = 1.0, size: int = 512) -> bytes:
    """A top-down projection (XZ plane) of one composed vista document
    (`ironroad_world.composer.compose`'s output): the road as a line strip,
    props as dots sized by `footprint_mm` and coloured by `class`, and the
    character's own position as a small marker, all centred on the
    character.
    """
    canvas = np.full((size, size, 3), _BACKGROUND, dtype=np.uint8)
    px_per_mm = px_per_m / 1000.0

    char_entry = next(
        (r for r in doc["road"] if r["leg"] == doc["leg"] and r["s_mm"] == doc["s_mm"]),
        doc["road"][len(doc["road"]) // 2] if doc["road"] else None,
    )
    cx0 = char_entry["x_mm"] if char_entry else 0
    cz0 = char_entry["z_mm"] if char_entry else 0

    def project(x_mm: int, z_mm: int) -> tuple[int, int]:
        ix = size // 2 + int(round((x_mm - cx0) * px_per_mm))
        iy = size - int(round((z_mm - cz0) * px_per_mm)) - size // 8
        return ix, iy

    prev = None
    for entry in doc["road"]:
        pt = project(entry["x_mm"], entry["z_mm"])
        if prev is not None and entry["leg"] == prev[0]:
            _draw_line(canvas, prev[1][0], prev[1][1], pt[0], pt[1], _ROAD_COLOR)
        prev = (entry["leg"], pt)

    for prop in doc["props"]:
        px, py = project(prop["x_mm"], prop["z_mm"])
        color = _CLASS_COLORS.get(prop["class"], (60, 140, 60))
        radius_px = max(1, int(round(prop["footprint_mm"] * px_per_mm)))
        _fill_circle(canvas, px, py, radius_px, color)

    ix, iy = project(cx0, cz0)
    _fill_circle(canvas, ix, iy, 4, _CHARACTER_COLOR)
    return encode_png(canvas)
