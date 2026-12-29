"""Crop, shelf-pack and write one bake's sprite atlas (design "Atlas format,
schema 1", plan Task 6).
"""

from __future__ import annotations

import json
from pathlib import Path

import numpy as np

from ironroad_character import render

__all__ = ["crop", "pack", "write_atlas"]


def crop(rgba: np.ndarray) -> tuple[np.ndarray, tuple[int, int]]:
    """`(cropped, origin)`: `rgba` cropped to its alpha bounding box with a 1 px transparent
    margin (reused from the surrounding canvas, clamped at an edge); `origin` is the crop's
    top-left in `rgba`'s own pixel coordinates. A fully transparent `rgba` crops to a single
    transparent pixel at `(0, 0)`."""
    alpha = rgba[..., 3]
    rows = np.where(alpha.any(axis=1))[0]
    cols = np.where(alpha.any(axis=0))[0]
    if rows.size == 0 or cols.size == 0:
        return np.zeros((1, 1, 4), dtype=np.uint8), (0, 0)
    y0, y1 = int(rows.min()), int(rows.max())
    x0, x1 = int(cols.min()), int(cols.max())
    y0m = max(y0 - 1, 0)
    y1m = min(y1 + 1, rgba.shape[0] - 1)
    x0m = max(x0 - 1, 0)
    x1m = min(x1 + 1, rgba.shape[1] - 1)
    cropped = rgba[y0m : y1m + 1, x0m : x1m + 1].copy()
    return cropped, (x0m, y0m)


DEFAULT_MAX_WIDTH = 2048
DEFAULT_MAX_HEIGHT = 8192


def pack(sprites: list[np.ndarray], max_width: int = DEFAULT_MAX_WIDTH, max_height: int = DEFAULT_MAX_HEIGHT) -> tuple[list[dict], list[np.ndarray]]:
    """Shelf-pack `sprites` (already-cropped `(h, w, 4)` uint8 RGBA arrays) in the given order,
    paged so no sheet exceeds `max_width x max_height` (a single very large journey bake's shelf-
    packed sprites easily exceed the ~16384 px GPU texture-size limit and a multi-hundred-MB decode
    on one page, M5): a shelf that would push the current page's height past `max_height` starts a
    new page instead, deterministically (page boundaries depend only on sprite order and size, not
    on anything that varies run to run). Returns `(rects, sheets)`: `rects[i] = {"x", "y", "w", "h",
    "page"}` in that page's own pixel coordinates (`page` a 0-based index into `sheets`), `sheets`
    the list of packed `(H, W, 4)` uint8 RGBA images (`W` at most `max_width` unless a single sprite
    is itself wider; each `H` at most `max_height` unless a single sprite is itself taller)."""
    if not sprites:
        return [], [np.zeros((1, 1, 4), dtype=np.uint8)]

    x = 0
    y = 0
    shelf_h = 0
    page = 0
    rects: list[dict] = []
    page_entries: list[tuple[dict, np.ndarray]] = []
    sheets: list[np.ndarray] = []

    def flush_page() -> None:
        nonlocal page_entries
        if not page_entries:
            return
        total_height = max((r["y"] + r["h"]) for r, _ in page_entries)
        total_width = max((r["x"] + r["w"]) for r, _ in page_entries)
        sheet = np.zeros((total_height, total_width, 4), dtype=np.uint8)
        for r, spr in page_entries:
            sheet[r["y"] : r["y"] + r["h"], r["x"] : r["x"] + r["w"]] = spr
        sheets.append(sheet)
        page_entries = []

    for spr in sprites:
        h, w = spr.shape[0], spr.shape[1]
        if x > 0 and x + w > max_width:
            y += shelf_h
            x = 0
            shelf_h = 0
        if y + h > max_height and page_entries:
            flush_page()
            page += 1
            x = 0
            y = 0
            shelf_h = 0
        rect = {"x": x, "y": y, "w": w, "h": h, "page": page}
        rects.append(rect)
        page_entries.append((rect, spr))
        x += w
        shelf_h = max(shelf_h, h)
    flush_page()

    return rects, sheets


def write_atlas(out_dir, atlas_dict: dict, sheets: list[np.ndarray], pool=None) -> None:
    """Write `atlas.json` (indent 2, sorted keys) and `sheet_<page>.png` (`render.encode_png`) for
    every page under `out_dir`. With a `multiprocessing` `pool` the pages, seconds of zlib each, are
    encoded side by side."""
    out_dir = Path(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / "atlas.json").write_text(json.dumps(atlas_dict, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    for i, encoded in enumerate((pool.map if pool else map)(render.encode_png, sheets)):
        (out_dir / f"sheet_{i}.png").write_bytes(encoded)
