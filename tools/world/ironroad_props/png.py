"""PNG in and out with the standard library alone: 8 bits a channel, no interlace."""
from __future__ import annotations

import struct
import zlib
from pathlib import Path

import numpy as np

_CHANNELS = {0: 1, 2: 3, 4: 2, 6: 4}


def read(path: str | Path) -> np.ndarray:
    """An `(H, W, 3)` `uint8` array; transparency and grey are dropped or spread."""
    data = Path(path).read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError(f"{path}: not a PNG")
    at, packed, head = 8, [], None
    while at < len(data):
        size, kind = struct.unpack(">I4s", data[at:at + 8])
        body = data[at + 8:at + 8 + size]
        if kind == b"IHDR":
            head = struct.unpack(">IIBBBBB", body)
        elif kind == b"IDAT":
            packed.append(body)
        at += 12 + size
    width, height, depth, colour, _, _, interlace = head
    if depth != 8 or interlace or colour not in _CHANNELS:
        raise ValueError(f"{path}: only plain 8-bit PNGs")
    step = _CHANNELS[colour]
    raw = np.frombuffer(zlib.decompress(b"".join(packed)), np.uint8).reshape(height, 1 + width * step)
    out = np.zeros((height, width * step), np.uint8)
    above = np.zeros(width * step, np.int32)
    for row in range(height):
        way, line = raw[row, 0], raw[row, 1:].astype(np.int32)
        if way == 1:
            line = np.cumsum(line.reshape(width, step), axis=0).reshape(-1) & 255
        elif way == 2:
            line = (line + above) & 255
        elif way in (3, 4):
            line = _undo(way, line.tolist(), above.tolist(), step)
        out[row] = line
        above = np.asarray(line, np.int32)
    pixels = out.reshape(height, width, step)
    return pixels[..., :3].copy() if step >= 3 else np.repeat(pixels[..., :1], 3, axis=2)


def _undo(way: int, line: list[int], above: list[int], step: int) -> list[int]:
    for i in range(len(line)):
        a = line[i - step] if i >= step else 0
        b = above[i]
        if way == 3:
            guess = (a + b) >> 1
        else:
            c = above[i - step] if i >= step else 0
            pa, pb, pc = abs(b - c), abs(a - c), abs(a + b - 2 * c)
            guess = a if pa <= pb and pa <= pc else b if pb <= pc else c
        line[i] = (line[i] + guess) & 255
    return line


def encode(pixels: np.ndarray) -> bytes:
    """`pixels`: an `(H, W, 3)` `uint8` array. The same bytes for the same picture."""
    height, width, step = pixels.shape
    if pixels.dtype != np.uint8 or step != 3:
        raise ValueError("encode: expected an (H, W, 3) uint8 array")

    def chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    # Each row as its difference from the one above, or from its left
    # neighbour, whichever is smaller: painted textures pack a third smaller.
    flat = pixels.reshape(height, -1).astype(np.int16)
    up = np.diff(flat, axis=0, prepend=np.zeros((1, flat.shape[1]), np.int16))
    left = flat.copy()
    left[:, step:] -= flat[:, :-step]
    cost = [np.abs(((d + 128) & 255) - 128).sum(axis=1) for d in (left, up)]
    pick = np.where(cost[0] <= cost[1], 1, 2)
    rows = np.where((pick == 1)[:, None], left, up).astype(np.uint8)
    raw = np.concatenate([pick[:, None].astype(np.uint8), rows], axis=1).tobytes()
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))
