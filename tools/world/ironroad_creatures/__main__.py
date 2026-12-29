"""Draws the creatures of the fights, one picture for each thing they do.

    python -m ironroad_creatures draw [--to DIR] fell_wolf [posture ...]

Into the app's own pictures, or into a folder as plain files. A posture is named
as the fight names it (`FightPosture`); with none named, all are drawn. About
twenty seconds each. Needs numpy (`tools/world/requirements.txt`); nothing is
downloaded.
"""
from __future__ import annotations

import argparse
import json
import struct
import zlib
from pathlib import Path

import numpy as np

from ironroad_props import paint

from . import brush, wolf

CREATURES = {page.NAME: page for page in (wolf,)}
APP = Path(__file__).resolve().parents[3] / "Apps" / "iOS" / "CreatureAssets.xcassets"
#: Pixels to a metre, how many times finer it is worked out than kept, and the
#: size of the net the body is laid in.
SCALE, FINE, CELL = 400, 3, 0.010
_BY = {"author": "xcode", "version": 1}


def png(cut: np.ndarray) -> bytes:
    """A drawing as a see-through PNG: colour as a screen has it, not multiplied by how solid it is."""
    solid = np.clip(cut[..., 3:], 0, 1)
    colour = paint.screen(np.clip(cut[..., :3] / np.maximum(solid, 1e-4), 0, 1))
    pixels = np.round(np.concatenate([colour * (solid > 0), solid], axis=2) * 255).astype(np.uint8)
    height, width = pixels.shape[:2]
    rows = np.diff(pixels.reshape(height, -1).astype(np.int16), axis=0, prepend=0).astype(np.uint8)
    raw = np.concatenate([np.full((height, 1), 2, np.uint8), rows], axis=1).tobytes()

    def chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def named(page, posture: str) -> str:
    """What the app calls it: `Species.art`, and the posture after it."""
    return "_".join(part for part in ("species", page.NAME, posture) if part)


def keep(name: str, data: bytes) -> None:
    folder = APP / f"{name}.imageset"
    folder.mkdir(parents=True, exist_ok=True)
    (APP / "Contents.json").write_text(json.dumps({"info": _BY}, indent=2) + "\n")
    (folder / f"{name}.png").write_bytes(data)
    (folder / "Contents.json").write_text(json.dumps({"images": [{"filename": f"{name}.png", "idiom": "universal"}], "info": _BY}, indent=2) + "\n")


def draw(page, posture: str) -> np.ndarray:
    return brush.picture(page, brush.model(page, page.POSES[page.DRAWINGS[posture]], CELL), page.WINDOW, SCALE, FINE)


def main() -> None:
    parser = argparse.ArgumentParser(prog="ironroad_creatures", description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("job", choices=["draw"])
    parser.add_argument("--to", type=Path)
    parser.add_argument("creature", choices=list(CREATURES))
    parser.add_argument("postures", nargs="*", help="guarding for the plain one")
    args = parser.parse_args()
    page = CREATURES[args.creature]
    for posture in ["" if one == "guarding" else one for one in args.postures] or page.DRAWINGS:
        name, data = named(page, posture), png(draw(page, posture))
        if args.to:
            (args.to / f"{name}.png").write_bytes(data)
        else:
            keep(name, data)
        print(f"{name}: {len(data) // 1024} KB", flush=True)


if __name__ == "__main__":
    main()
