"""Tests for ironroad_bake.png: round trip through render.encode_png (filter 0
only), hand-built rows exercising filters 1-4 against an independent
reference unfilter written in this file, and the demo tunic's committed
weave texture.
"""

from __future__ import annotations

import struct
import zlib
from pathlib import Path

import numpy as np
import pytest

from ironroad_character import gltf, render
from ironroad_bake import png

REPO_ROOT = Path(__file__).resolve().parents[3]
TUNIC_PATH = REPO_ROOT / "design" / "assets" / "character" / "garments" / "tunic_linen" / "tunic_linen.glb"


# --------------------------------------------------------------------------
# An independent reference unfilter (not a call into png.py), adapted from
# the same PNG spec algorithm as tests/test_render.py's read_png_rgba.
# --------------------------------------------------------------------------


def _ref_paeth(a: int, b: int, c: int) -> int:
    p = a + b - c
    pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    if pb <= pc:
        return b
    return c


def _ref_unfilter(filtered_rows: list[tuple[int, bytes]], bpp: int) -> list[bytes]:
    """`[(filter_type, raw_bytes), ...]` -> `[unfiltered_bytes, ...]`."""
    stride = len(filtered_rows[0][1])
    prev = bytearray(stride)
    out_rows = []
    for filter_type, raw in filtered_rows:
        line = bytearray(raw)
        for i in range(stride):
            a = line[i - bpp] if i >= bpp else 0
            b = prev[i]
            c = prev[i - bpp] if i >= bpp else 0
            if filter_type == 0:
                pass
            elif filter_type == 1:
                line[i] = (line[i] + a) & 0xFF
            elif filter_type == 2:
                line[i] = (line[i] + b) & 0xFF
            elif filter_type == 3:
                line[i] = (line[i] + (a + b) // 2) & 0xFF
            elif filter_type == 4:
                line[i] = (line[i] + _ref_paeth(a, b, c)) & 0xFF
            else:
                raise ValueError(filter_type)
        out_rows.append(bytes(line))
        prev = line
    return out_rows


def _assemble_png(width: int, height: int, color_type: int, filtered_rows: list[tuple[int, bytes]]) -> bytes:
    """A minimal hand-assembled PNG (IHDR + one IDAT + IEND) from explicit
    per-row `(filter_type, raw_bytes)` pairs -- unlike render.encode_png,
    which only ever emits filter 0."""

    def chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data))

    ihdr = struct.pack(">IIBBBBB", width, height, 8, color_type, 0, 0, 0)
    raw = bytearray()
    for filter_type, row_bytes in filtered_rows:
        raw.append(filter_type)
        raw.extend(row_bytes)
    idat = zlib.compress(bytes(raw), 9)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", idat) + chunk(b"IEND", b"")


def _rgba_pixels(width: int, height: int) -> np.ndarray:
    rows = np.arange(height)[:, None]
    cols = np.arange(width)[None, :]
    img = np.empty((height, width, 4), dtype=np.uint8)
    img[..., 0] = (rows * 13 + cols * 5) % 256
    img[..., 1] = (rows * 7) % 256
    img[..., 2] = (cols * 17) % 256
    img[..., 3] = (rows + cols * 3) % 256
    return img


# --------------------------------------------------------------------------
# Round trip through render.encode_png (filter 0 only)
# --------------------------------------------------------------------------


def test_round_trips_render_encode_png():
    rows = np.arange(9)[:, None]
    cols = np.arange(11)[None, :]
    img = np.empty((9, 11, 4), dtype=np.uint8)
    img[..., 0] = (rows * 7 + cols) % 256
    img[..., 1] = (rows * 3) % 256
    img[..., 2] = (cols * 11) % 256
    img[..., 3] = np.where((rows + cols) % 2 == 0, 255, 0)

    encoded = render.encode_png(img)
    decoded = png.decode(encoded)
    np.testing.assert_array_equal(decoded, img)


# --------------------------------------------------------------------------
# Hand-built rows for filters 1-4, checked against the independent reference
# --------------------------------------------------------------------------


@pytest.mark.parametrize("filter_type", [0, 1, 2, 3, 4])
def test_each_filter_type_matches_the_independent_reference(filter_type):
    width, height, bpp = 6, 5, 4
    img = _rgba_pixels(width, height)
    stride = width * bpp

    # Every row uses the SAME filter type (deterministic, no randomness): the
    # raw filtered bytes are derived by hand from the known pixel bytes and
    # the causal unfilter rule, applied in the forward direction row by row.
    filtered_rows: list[tuple[int, bytes]] = []
    prev = bytearray(stride)
    for row in range(height):
        # Forward-filter directly from the known unfiltered pixel bytes
        # (this is the encoder's own arithmetic, independent of png.py).
        unfilt = img[row].reshape(-1).tobytes()
        out = bytearray(stride)
        for i in range(stride):
            left = unfilt[i - bpp] if i >= bpp else 0
            up = prev[i]
            up_left = prev[i - bpp] if i >= bpp else 0
            if filter_type == 0:
                out[i] = unfilt[i]
            elif filter_type == 1:
                out[i] = (unfilt[i] - left) & 0xFF
            elif filter_type == 2:
                out[i] = (unfilt[i] - up) & 0xFF
            elif filter_type == 3:
                out[i] = (unfilt[i] - (left + up) // 2) & 0xFF
            elif filter_type == 4:
                out[i] = (unfilt[i] - _ref_paeth(left, up, up_left)) & 0xFF
        filtered_rows.append((filter_type, bytes(out)))
        prev = bytearray(unfilt)

    png_bytes = _assemble_png(width, height, 6, filtered_rows)

    expected_rows = _ref_unfilter(filtered_rows, bpp)
    expected = np.frombuffer(b"".join(expected_rows), dtype=np.uint8).reshape(height, width, 4)
    np.testing.assert_array_equal(expected, img)  # sanity: forward+reference-unfilter round-trips

    decoded = png.decode(png_bytes)
    np.testing.assert_array_equal(decoded, img)


def test_rgb_gets_alpha_255():
    width, height, bpp = 3, 2, 3
    img_rgb = np.arange(width * height * bpp, dtype=np.uint8).reshape(height, width, bpp)
    filtered_rows = [(0, img_rgb[r].reshape(-1).tobytes()) for r in range(height)]
    png_bytes = _assemble_png(width, height, 2, filtered_rows)
    decoded = png.decode(png_bytes)
    assert decoded.shape == (height, width, 4)
    np.testing.assert_array_equal(decoded[..., :3], img_rgb)
    assert (decoded[..., 3] == 255).all()


def test_rejects_16_bit_depth():
    ihdr = struct.pack(">IIBBBBB", 1, 1, 16, 6, 0, 0, 0)

    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data))

    bad = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(b"\x00" + b"\x00" * 8)) + chunk(b"IEND", b"")
    with pytest.raises(ValueError, match="bit depth"):
        png.decode(bad)


def test_rejects_interlacing():
    ihdr = struct.pack(">IIBBBBB", 1, 1, 8, 6, 0, 0, 1)

    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data))

    bad = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(b"\x00" + b"\x00" * 4)) + chunk(b"IEND", b"")
    with pytest.raises(ValueError, match="[Ii]nterlac"):
        png.decode(bad)


# --------------------------------------------------------------------------
# The demo tunic's committed weave texture
# --------------------------------------------------------------------------


@pytest.mark.skipif(not TUNIC_PATH.exists(), reason="committed tunic_linen.glb not present")
def test_demo_tunic_weave_texture_is_64x64_with_two_colors():
    doc = gltf.read_glb(TUNIC_PATH)
    linen = doc.materials["linen"]
    texture_bytes = linen["baseColorTexture"]
    assert texture_bytes is not None
    decoded = png.decode(texture_bytes)
    assert decoded.shape == (64, 64, 4)
    colors = {tuple(int(c) for c in px) for px in decoded.reshape(-1, 4)}
    assert colors == {(255, 255, 255, 255), (236, 232, 220, 255)}
