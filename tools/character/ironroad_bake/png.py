"""A dependency-free PNG decoder for embedded textures (glTF `baseColorTexture`
bytes, §4.2): 8-bit colour types 2 (RGB) and 6 (RGBA), non-interlaced,
filters 0-4 (struct + zlib only -- no PIL/imageio, matching
`ironroad_character.render.encode_png`'s own no-third-party-imaging rule).

Unfiltering is per scanline, each depending only on its own raw bytes and the
previous scanline's already-unfiltered bytes (the PNG spec's own causality
rule): filters 0 (None) and 2 (Up) have no intra-row dependency and are
vectorised directly; filter 1 (Sub) has an intra-row dependency but only
across `bpp`-strided "lanes" (each pixel's own channel), so it vectorises as
a per-lane cumulative sum mod 256; filters 3 (Average) and 4 (Paeth) mix an
intra-row predictor with the row-average/Paeth-selector, which is not a
reducible scan, so those two are unfiltered with a per-column Python loop --
only on the rows that actually use them.
"""

from __future__ import annotations

import struct
import zlib

import numpy as np

__all__ = ["decode"]

_PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"
_COLOR_TYPE_BPP = {2: 3, 6: 4}  # RGB, RGBA


def _paeth(a: int, b: int, c: int) -> int:
    p = a + b - c
    pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    if pb <= pc:
        return b
    return c


def _read_chunks(data: bytes) -> tuple[dict, bytearray]:
    if data[:8] != _PNG_SIGNATURE:
        raise ValueError("png.decode: not a PNG file (bad signature)")
    pos = 8
    idat = bytearray()
    ihdr: dict | None = None
    n = len(data)
    while pos < n:
        (length,) = struct.unpack(">I", data[pos : pos + 4])
        tag = data[pos + 4 : pos + 8]
        chunk = data[pos + 8 : pos + 8 + length]
        crc_stored = struct.unpack(">I", data[pos + 8 + length : pos + 12 + length])[0]
        if zlib.crc32(tag + chunk) != crc_stored:
            raise ValueError(f"png.decode: bad CRC on {tag!r} chunk")
        if tag == b"IHDR":
            width, height, bit_depth, color_type, compression, filter_method, interlace = struct.unpack(
                ">IIBBBBB", chunk
            )
            ihdr = {
                "width": width,
                "height": height,
                "bit_depth": bit_depth,
                "color_type": color_type,
                "compression": compression,
                "filter_method": filter_method,
                "interlace": interlace,
            }
        elif tag == b"IDAT":
            idat.extend(chunk)
        elif tag == b"IEND":
            break
        pos += 12 + length
    if ihdr is None:
        raise ValueError("png.decode: no IHDR chunk")
    return ihdr, idat


def _unfilter_sub(line: np.ndarray, bpp: int) -> np.ndarray:
    """Filter 1: `out[i] = in[i] + out[i - bpp]` -- a cumulative sum mod 256
    within each of the `bpp` byte-lanes (one per pixel channel)."""
    n = line.shape[0]
    pad = (-n) % bpp
    if pad:
        line = np.concatenate([line, np.zeros(pad, dtype=np.uint8)])
    lanes = line.reshape(-1, bpp).astype(np.uint32)
    out_lanes = np.cumsum(lanes, axis=0) & 0xFF
    out = out_lanes.astype(np.uint8).reshape(-1)
    return out[:n]


def _unfilter_up(line: np.ndarray, prev: np.ndarray) -> np.ndarray:
    """Filter 2: `out[i] = in[i] + prev_row_out[i]` -- no intra-row dependency."""
    return ((line.astype(np.uint16) + prev.astype(np.uint16)) & 0xFF).astype(np.uint8)


def _unfilter_average(line: np.ndarray, prev: np.ndarray, bpp: int) -> np.ndarray:
    n = line.shape[0]
    out = bytearray(n)
    for i in range(n):
        a = out[i - bpp] if i >= bpp else 0
        b = int(prev[i])
        out[i] = (int(line[i]) + ((a + b) // 2)) & 0xFF
    return np.frombuffer(bytes(out), dtype=np.uint8)


def _unfilter_paeth(line: np.ndarray, prev: np.ndarray, bpp: int) -> np.ndarray:
    n = line.shape[0]
    out = bytearray(n)
    for i in range(n):
        a = out[i - bpp] if i >= bpp else 0
        b = int(prev[i])
        c = int(prev[i - bpp]) if i >= bpp else 0
        out[i] = (int(line[i]) + _paeth(a, b, c)) & 0xFF
    return np.frombuffer(bytes(out), dtype=np.uint8)


def decode(png_bytes: bytes) -> np.ndarray:
    """Decode 8-bit, non-interlaced RGB or RGBA PNG bytes to an `(H, W, 4)` uint8 RGBA array
    (RGB gets alpha 255 for every pixel). Raises `ValueError` naming the feature for anything
    else (16-bit depth, palette/greyscale colour types, interlacing, an unsupported filter type)."""
    ihdr, idat = _read_chunks(png_bytes)
    if ihdr["bit_depth"] != 8:
        raise ValueError(f"png.decode: unsupported bit depth {ihdr['bit_depth']} (only 8-bit is supported)")
    color_type = ihdr["color_type"]
    if color_type not in _COLOR_TYPE_BPP:
        raise ValueError(f"png.decode: unsupported colour type {color_type} (only RGB=2 and RGBA=6 are supported)")
    if ihdr["interlace"] != 0:
        raise ValueError("png.decode: interlaced PNGs are not supported")

    width, height = ihdr["width"], ihdr["height"]
    bpp = _COLOR_TYPE_BPP[color_type]
    stride = width * bpp
    raw = zlib.decompress(bytes(idat))

    out = np.zeros((height, stride), dtype=np.uint8)
    prev = np.zeros(stride, dtype=np.uint8)
    offset = 0
    for row in range(height):
        filter_type = raw[offset]
        offset += 1
        line = np.frombuffer(raw, dtype=np.uint8, count=stride, offset=offset)
        offset += stride
        if filter_type == 0:
            unfiltered = line.copy()
        elif filter_type == 1:
            unfiltered = _unfilter_sub(line, bpp)
        elif filter_type == 2:
            unfiltered = _unfilter_up(line, prev)
        elif filter_type == 3:
            unfiltered = _unfilter_average(line, prev, bpp)
        elif filter_type == 4:
            unfiltered = _unfilter_paeth(line, prev, bpp)
        else:
            raise ValueError(f"png.decode: unsupported filter type {filter_type}")
        out[row] = unfiltered
        prev = unfiltered

    pixels = out.reshape(height, width, bpp)
    if bpp == 4:
        return pixels
    rgba = np.empty((height, width, 4), dtype=np.uint8)
    rgba[..., :3] = pixels
    rgba[..., 3] = 255
    return rgba
