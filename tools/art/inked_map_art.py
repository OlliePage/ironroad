"""Puts the run map's drawings into the app, as ink on nothing, from the approved proof's own pieces.

    python3 tools/art/inked_map_art.py

Needs Pillow and numpy. It is not part of the test gate. Run inked_map_shapes.py too when a piece changes. The painter that
draws with these is app/sources/iOS/Train/InkedMapPainter.swift.
"""

from __future__ import annotations

import json
import math
import random

import numpy as np
from PIL import Image

import run_map_layout as plan
import run_map_proof as proof

OUT = proof.ROOT / "app/sources/iOS/InkedMapAssets.xcassets"
GROWN = 2  # each piece is kept at twice the size it was painted, which is about as large as a page shows it
SHEET = 1100  # units of parchment each way; a page takes its own part of it, turned over or not
# The mountains a level may have: the ones that come down to the ground on both sides.
LONE = ("pyramid", "fan", "scar", "crown", "headland", "bluff")
INFO = '"info": {\n    "author": "xcode",\n    "version": 1\n  }\n}\n'


def coloured(tone: np.ndarray, warm: float = 0.2) -> np.ndarray:
    """A grey drawing in the browns of the approved concept."""
    shades = [shade for shade, _ in proof.SEPIA]
    colour = np.stack([np.interp(tone, shades, [c[n] for _, c in proof.SEPIA]) for n in range(3)], -1)
    return colour * (1 + warm * np.array((0.055, -0.012, -0.12)))


def saved(name: str, picture: Image.Image, kind: str = "png", **how) -> None:
    folder = OUT / f"{name}.imageset"
    folder.mkdir(parents=True, exist_ok=True)
    picture.save(folder / f"{name}.{kind}", **how)
    images = f'{{\n  "images": [\n    {{\n      "filename": "{name}.{kind}",\n      "idiom": "universal",\n      "scale": "1x"\n    }}\n  ],\n  '
    (folder / "Contents.json").write_text(images + INFO)


def solid_ink(colour: np.ndarray, solid: np.ndarray) -> Image.Image:
    whole = np.concatenate([np.clip(colour, 0, 255), solid[..., None] * 255], -1)
    return Image.fromarray(np.round(whole).astype(np.uint8), "RGBA")


def named(piece: str) -> str:
    return "".join(part.capitalize() for part in piece.split("-"))


def pieces(art: proof.Art) -> None:
    for name, entry in art.book["pieces"].items():
        wide = plan.drawings()[name]["wide"]
        tone, solid, foot = art.piece(plan.Piece(entry["kind"], name, 0, 0, wide * GROWN / proof.SCALE))
        if entry["kind"] == "ground":
            tone = tone + (160 - tone) * 0.35
        colour = coloured(tone + 5)
        if entry["kind"] in ("tree", "clump", "reeds"):  # a trace of green, as the approved board has
            colour = coloured(tone - 6) * np.array((0.91, 0.935, 0.80))
        saved("InkedMap" + named(name), solid_ink(colour, solid), optimize=True)
        if name not in LONE:
            continue
        # The colour soaks down from the summit and is gone by the foot, so the rock still stands in the land.
        fall = proof.step((foot[1] - np.arange(len(solid))) / len(solid), 0.02, 0.5)[:, None]
        waiting = coloured(np.clip(tone + 5 - 24 * fall, 0, 255))
        saved("InkedMap" + named(name) + "Waiting", solid_ink(waiting, solid), optimize=True)
        reached = np.clip(tone + 5 - 8 * fall, 0, 255)
        rock = np.array((162, 52, 34), float) * (0.22 + 0.92 * (reached / 185)[..., None])
        colour = coloured(reached) * (1 - 0.78 * fall[..., None]) + rock * 0.78 * fall[..., None]
        saved("InkedMap" + named(name) + "Reached", solid_ink(colour, solid), optimize=True)


class Sheet(proof.Map):
    """A sheet of open ground with nobody's road on it."""

    def __init__(self, art: proof.Art):
        proof.WIDE = proof.TALL = int(SHEET * proof.SCALE)
        self.art, self.rng, self.pen = art, np.random.default_rng(16), random.Random(16)
        self.rough = proof.cloud(self.rng, (proof.TALL, proof.WIDE), 5) - 0.5

    def painted(self) -> Image.Image:
        tone = self._paper() + 5 - 66 * self.marked() + 2 * self.rough
        stain = proof.cloud(self.rng, tone.shape, 170)
        tone -= 13 * proof.step(stain, 0.55, 0.9)
        rgb = coloured(tone, 0)
        warm = 0.2 + 0.35 * proof.step(stain, 0.45, 0.95)
        rgb = rgb * (1 + warm[..., None] * np.array((0.055, -0.012, -0.12)))
        return Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8))

    def marked(self) -> np.ndarray:
        """The brows of low hills, and what a pen leaves on open ground."""
        sheet, pen, placed = proof.Stroke(1), self.pen, []
        for _ in range(900):
            x, y = pen.uniform(-20, SHEET), pen.uniform(30, SHEET)
            if len(placed) > 70 or any(abs(x - a) < 95 and abs(y - b) < 34 for a, b in placed):
                continue
            placed.append((x, y))
            wide, high, lean = pen.uniform(80, 190), pen.uniform(7, 24), pen.uniform(-0.12, 0.12)
            brow = [(x + wide * (t - 0.5), y - high * math.sin(math.pi * t**0.8) + lean * wide * (t - 0.5) + 1.2 * math.sin(t * 19 + x))
                    for t in (k / 26 for k in range(27))]
            for a, b in zip(brow[2:-1], brow[3:]):
                sheet.line([a, b], 1.15, pen.randint(110, 200))
            for a in brow[6:26]:
                if pen.random() < 0.75:
                    far = pen.uniform(3, 11)
                    sheet.line([(a[0], a[1] + 1.5), (a[0] + far * 0.45, a[1] + 1.5 + far)], 0.8, pen.randint(70, 160))
        heath = plan._Noise(pen, 110)
        for _ in range(8500):
            x, y = pen.uniform(0, SHEET), pen.uniform(0, SHEET)
            if pen.random() > (heath(x, y) * 1.5) ** 2:
                continue
            shade, kind = pen.randint(80, 200), pen.random()
            if kind < 0.45:
                for lean in range(-1, 2):
                    sheet.line([(x + lean * 1.3, y), (x + lean * 2.6, y - pen.uniform(2.5, 5))], 0.75, shade)
            elif kind < 0.62:
                r = pen.uniform(1.6, 3.8)
                sheet.line([(x + r * 1.4 * math.cos(t / 3), y - r * abs(math.sin(t / 3)) ** 0.8) for t in range(10)], 0.85, shade)
                sheet.line([(x + r * 0.3, y - 0.3), (x + r * 1.7, y - 0.3)], 1.2, shade)
            else:
                for row in range(pen.randint(1, 3)):
                    left, far = x + pen.uniform(-4, 4), pen.uniform(4, 12)
                    sheet.line([(left, y + row * 2.6), (left + far * 0.5, y + row * 2.6 - 0.8), (left + far, y + row * 2.6 + 0.4)], 0.75, shade)
        return sheet.done()


def shade() -> Image.Image:
    """The soft shade a thing throws on the ground."""
    yy, xx = np.mgrid[-1:1:64j, -1:1:128j]
    fall = np.clip(1 - xx**2 - yy**2, 0, 1)
    return solid_ink(np.zeros((64, 128, 3)) + np.array((58, 36, 18)), fall)


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "Contents.json").write_text("{\n  " + INFO)
    art = proof.Art()
    pieces(art)
    saved("InkedMapShade", shade(), optimize=True)
    saved("InkedMapParchment", Sheet(art).painted(), "jpg", quality=86, optimize=True)
    print(len(json.loads(plan.PIECES.read_text())["pieces"]), "pieces")
