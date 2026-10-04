"""Map a pixel-traveller render onto the approved ladder's palette (AD-040).

The palette is at most 16 colours taken from the figures in
`51-ladder-v3.png`: a deterministic k-means over 4-bit-per-channel colour
bins, each bin weighted by the square root of its pixel count so that small
but important hues (the blue bar, the leather) keep an entry beside the
large skin areas. Every opaque render pixel takes its nearest palette colour;
no dithering. Enlargement is nearest-neighbour.

    python3 tools/character/pixel/quantise.py IN.png OUT.png [--scale 4]
    python3 tools/character/pixel/quantise.py --print-palette
"""

from __future__ import annotations

import argparse
from functools import lru_cache
from pathlib import Path

import numpy as np
from PIL import Image

REPO = Path(__file__).resolve().parents[3]
LADDER = REPO / "design/concepts/character/2026-10-04-pixel-traveller/51-ladder-v3.png"
BACKGROUND = (20, 15, 11)
COLOURS = 16


@lru_cache(maxsize=1)
def palette() -> np.ndarray:
    rgb = np.asarray(Image.open(LADDER).convert("RGB")).astype(np.int64)
    figure = np.abs(rgb - BACKGROUND).sum(-1) > 30
    figure[:85] = False  # the level captions
    px = rgb[figure]
    bins = (px // 16) * 16 + 8
    keys, counts = np.unique(
        bins[:, 0] * 65536 + bins[:, 1] * 256 + bins[:, 2], return_counts=True
    )
    colours = np.stack([keys // 65536, (keys // 256) % 256, keys % 256], 1).astype(
        float
    )
    weight = np.sqrt(counts.astype(float))
    lum = colours @ [0.299, 0.587, 0.114]
    order = np.argsort(lum, kind="stable")
    centres = colours[order[np.linspace(0, len(order) - 1, COLOURS).astype(int)]].copy()
    for _ in range(60):
        nearest = np.argmin(((colours[:, None] - centres[None]) ** 2).sum(-1), axis=1)
        for k in range(COLOURS):
            m = nearest == k
            if m.any():
                centres[k] = (colours[m] * weight[m, None]).sum(0) / weight[m].sum()
    centres = np.round(centres).astype(np.uint8)
    unique = np.unique(centres, axis=0)
    return unique[np.argsort(unique.astype(int) @ [299, 587, 114], kind="stable")]


def quantise(rgba: np.ndarray) -> np.ndarray:
    pal = palette().astype(np.int64)
    out = rgba.copy()
    opaque = rgba[..., 3] > 0
    px = rgba[opaque][:, :3].astype(np.int64)
    nearest = np.argmin(((px[:, None] - pal[None]) ** 2).sum(-1), axis=1)
    out[opaque, :3] = pal[nearest]
    out[opaque, 3] = 255
    out[~opaque] = 0
    return out


def enlarge(rgba: np.ndarray, scale: int) -> np.ndarray:
    return np.repeat(np.repeat(rgba, scale, axis=0), scale, axis=1)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("input", nargs="?", type=Path)
    parser.add_argument("output", nargs="?", type=Path)
    parser.add_argument("--scale", type=int, default=4)
    parser.add_argument("--print-palette", action="store_true")
    args = parser.parse_args(argv)
    if args.print_palette or not args.input:
        for c in palette():
            print("#%02x%02x%02x" % tuple(int(v) for v in c))
        return
    rgba = np.asarray(Image.open(args.input).convert("RGBA"))
    Image.fromarray(enlarge(quantise(rgba), args.scale), "RGBA").save(
        args.output, compress_level=9
    )
    print(f"wrote {args.output}")


if __name__ == "__main__":
    main()
