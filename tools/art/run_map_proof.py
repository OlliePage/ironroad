"""Draws the run map's proof: twenty made-up runs as inked maps, and three of them soaking in.

    python3 tools/art/run_map_proof.py --out design/concepts/train/map-proof

Needs Pillow and numpy, which this Mac's python3 has. It is not part of the test gate. The rules live in
run_map_layout.py; this file only draws what that arranges, with pieces cut from the painted world map.
"""

from __future__ import annotations

import argparse
import functools
import json
import math
import random
import zlib
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

import run_map_layout as plan

ROOT = Path(__file__).resolve().parents[2]
FONT = ROOT / "app/sources/Shared/Fonts/runescape_uf.ttf"
SCALE = 1.6  # pixels for one unit while drawing; the sheet shows each map at half of this
WIDE, TALL = int(plan.WIDTH * SCALE), int(plan.HEIGHT * SCALE)

# The browns of the approved concept (runmap.png), from its darkest ink to its lightest paper.
SEPIA = [(0, (44, 24, 12)), (50, (74, 46, 24)), (65, (92, 60, 33)), (80, (105, 78, 48)), (95, (117, 92, 61)), (110, (134, 106, 72)),
         (125, (150, 121, 82)), (140, (166, 136, 94)), (155, (181, 151, 108)), (170, (195, 166, 122)), (185, (209, 181, 137)),
         (200, (223, 196, 152)), (215, (234, 209, 164)), (255, (246, 226, 186))]
# How dark each part of the painted map becomes once it is ink on that paper.
FADE = ([0, 34, 60, 85, 120, 151, 172, 203, 255], [44, 76, 98, 114, 137, 157, 173, 201, 226])
RED = np.array((176, 48, 28), float)


def soft(a: np.ndarray, size: float) -> np.ndarray:
    """A blur, by averaging three times each way."""
    r = max(1, round(size))
    for axis in (0, 1):
        for _ in range(3):
            padded = np.pad(a, [(r + 1, r) if n == axis else (0, 0) for n in (0, 1)], mode="edge")
            total = np.cumsum(padded, axis=axis, dtype=np.float64)
            n = a.shape[axis]
            a = (np.take(total, np.arange(2 * r + 1, 2 * r + 1 + n), axis) - np.take(total, np.arange(n), axis)) / (2 * r + 1)
    return a


def cloud(rng: np.random.Generator, shape: tuple[int, int], size: int) -> np.ndarray:
    """Smooth random patches between 0 and 1, about this many pixels across."""
    small = rng.random((shape[0] // size + 3, shape[1] // size + 3)).astype(np.float32)
    big = Image.fromarray(small).resize((small.shape[1] * size, small.shape[0] * size), Image.BICUBIC)
    return np.clip(np.asarray(big)[: shape[0], : shape[1]], 0, 1)


def step(a: np.ndarray, low: float, high: float) -> np.ndarray:
    t = np.clip((a - low) / (high - low), 0, 1)
    return t * t * (3 - 2 * t)


def px(points) -> list[tuple[float, float]]:
    return [(x * SCALE, y * SCALE) for x, y in points]


def filled(mask: np.ndarray, most: float) -> np.ndarray:
    """A mask with its small holes filled: where several roads meet, the scraps between them are road too."""
    cell = 4
    open_ground = {(int(j), int(i)) for j, i in np.argwhere(mask[::cell, ::cell] < 0.5)}
    holes = np.zeros(mask[::cell, ::cell].shape)
    while open_ground:
        edge = [open_ground.pop()]
        patch = list(edge)
        while edge:
            j, i = edge.pop()
            for near in ((j + 1, i), (j - 1, i), (j, i + 1), (j, i - 1)):
                if near in open_ground:
                    open_ground.remove(near)
                    edge.append(near)
                    patch.append(near)
        if len(patch) * cell**2 < most * SCALE**2:
            for j, i in patch:
                holes[j, i] = 1
    whole = np.repeat(np.repeat(holes, cell, 0), cell, 1)[: mask.shape[0], : mask.shape[1]]
    return np.maximum(mask, soft(whole, 2) > 0.02)


class Stroke:
    """A sheet of white strokes on black, drawn large and brought down so that edges are smooth."""

    def __init__(self, over: int = 2):
        self.over = over
        self.image = Image.new("L", (WIDE * over, TALL * over), 0)
        self.draw = ImageDraw.Draw(self.image)

    def line(self, points, width: float, shade: int = 255) -> None:
        points = [(x * SCALE * self.over, y * SCALE * self.over) for x, y in points]
        wide = max(1, round(width * SCALE * self.over))
        self.draw.line(points, fill=shade, width=wide, joint="curve")
        if wide > 5:
            for x, y in (points[0], points[-1]):
                self.draw.ellipse((x - wide / 2, y - wide / 2, x + wide / 2, y + wide / 2), fill=shade)

    def shape(self, points, shade: int = 255) -> None:
        self.draw.polygon([(x * SCALE * self.over, y * SCALE * self.over) for x, y in points], fill=shade)

    def done(self) -> np.ndarray:
        return np.asarray(self.image.resize((WIDE, TALL), Image.BOX), float) / 255


# ---------------------------------------------------------------- the pieces and the ground


class Art:
    """The painted world map, turned to ink, and cut into pieces."""

    def __init__(self):
        self.book = json.loads(plan.PIECES.read_text())
        source = Image.open(ROOT / self.book["source"]).convert("L")
        # A little sharpening, because every piece is shown larger than it was painted.
        tone = np.asarray(source.filter(ImageFilter.UnsharpMask(1.2, 55, 0)), float)
        self.tone = np.interp(tone, *FADE)
        self.ready: dict = {}
        self.ground = self._ground()

    def _ground(self) -> np.ndarray:
        """Open moor to stand everything on, quilted from the painting's own moor. Each square is chosen to match
        its neighbours and joined along the line where the two differ least, so there is no seam to see."""
        moors = [(926, 414, 1000, 446), (365, 480, 402, 510), (372, 574, 428, 600), (458, 408, 497, 434),
                 (695, 446, 745, 472), (735, 528, 785, 552), (800, 905, 850, 935), (420, 895, 470, 920)]
        size, lap = 24, 8
        rng = np.random.default_rng(16)
        patches = []
        flat = soft(self.tone, 0.4) - soft(self.tone, 8)
        for x0, y0, x1, y1 in moors:
            for y in range(y0, y1 - size + 1, 2):
                patches += [flat[y : y + size, x : x + size] for x in range(x0, x1 - size + 1, 2)]
        patches = np.array(patches + [p[:, ::-1] for p in patches])
        pitch = size - lap
        rows, columns = 60, 80
        page = np.zeros((rows * pitch + lap, columns * pitch + lap))
        used: list[int] = []
        for j in range(rows):
            for i in range(columns):
                y, x = j * pitch, i * pitch
                there = page[y : y + size, x : x + size]
                odds = np.zeros(len(patches))
                if i:
                    odds += ((patches[:, :, :lap] - there[:, :lap]) ** 2).sum((1, 2))
                if j:
                    odds += ((patches[:, :lap] - there[:lap]) ** 2).sum((1, 2))
                odds[used[-90:]] = np.inf
                pick = int(rng.choice(np.argsort(odds)[:10]))
                used.append(pick)
                patch, keep = patches[pick], np.ones((size, size))
                if i:
                    keep = np.minimum(keep, self._seam((patch[:, :lap] - there[:, :lap]) ** 2, size))
                if j:
                    keep = np.minimum(keep, self._seam(((patch[:lap] - there[:lap]) ** 2).T, size).T)
                page[y : y + size, x : x + size] = patch * keep + there * (1 - keep)
        return page

    @staticmethod
    def _seam(differ: np.ndarray, size: int) -> np.ndarray:
        cost = differ.copy()
        for k in range(1, len(cost)):
            before = np.pad(cost[k - 1], 1, constant_values=np.inf)
            cost[k] += np.minimum(np.minimum(before[:-2], before[1:-1]), before[2:])
        keep = np.ones((size, size))
        at = int(np.argmin(cost[-1]))
        for k in range(len(cost) - 1, -1, -1):
            keep[k, :at] = 0
            keep[k, at] = 0.5
            if k:
                low = max(0, at - 1)
                at = low + int(np.argmin(cost[k - 1, low : at + 2]))
        return keep

    def piece(self, piece: plan.Piece):
        """The piece at its size on the page: its ink, how solid it is, and where its foot falls in it."""
        width = round(piece.width * SCALE / 3) * 3
        key = piece.name, width, piece.flipped
        if key in self.ready:
            return self.ready[key]
        entry, drawing = self.book["pieces"][piece.name], plan.drawings()[piece.name]
        x0, y0, x1, y1 = entry["box"]
        grow = width / drawing["wide"]
        size = max(2, round((x1 - x0) * grow)), max(2, round((y1 - y0) * grow))
        ink = Image.fromarray(self.tone[y0:y1, x0:x1].astype(np.float32)).resize(size, Image.BICUBIC)
        mask = Image.new("L", (size[0] * 3, size[1] * 3), 0)

        def at(points):
            return [((x - x0) * size[0] * 3 / (x1 - x0), (y - y0) * size[1] * 3 / (y1 - y0)) for x, y in points]

        ImageDraw.Draw(mask).polygon(at(entry["outline"]), fill=255)
        solid = np.asarray(mask.resize(size, Image.BOX), float) / 255
        ink = np.asarray(ink, float)
        if "base" in entry:  # the foot of the rock is worn into the ground, its darkest strokes last of all
            worn = Image.new("L", size, 0)
            line = [(x / 3, y / 3) for x, y in at(entry["base"])]
            deep = (9 if entry["kind"] == "mountain" else 3.5) * grow
            ImageDraw.Draw(worn).line(line, fill=255, width=max(2, round(deep * 1.1)), joint="curve")
            near = soft(np.asarray(worn, float) / 255, deep / 3)
            solid *= 1 - step(near * 1.15 + (ink - 140) / 190, 0.35, 0.8)
        elif entry["kind"] in ("ground", "reeds"):
            solid *= 1 - step((ink - 152) / 40 + 0.0, 0.0, 1.0) * 0.8
        foot = (drawing["foot"][0] - x0) * grow, (drawing["foot"][1] - y0) * grow
        if piece.flipped:
            ink, solid, foot = ink[:, ::-1], solid[:, ::-1], (size[0] - foot[0], foot[1])
        self.ready[key] = ink, solid, foot
        return self.ready[key]


# ---------------------------------------------------------------- one map


class Map:
    def __init__(self, art: Art, way: plan.Road, land: plan.Layout, seed: int):
        self.art, self.way, self.land = art, way, land
        self.rng = np.random.default_rng(seed)
        self.pen = random.Random(seed)
        self.rough = cloud(self.rng, (TALL, WIDE), 5) - 0.5
        self.streak = cloud(self.rng, (TALL, WIDE), 41)
        self.under = None

    # -- the land, before any ink is run into it

    def _paper(self) -> np.ndarray:
        g = self.art.ground
        zoom = 1.2 * SCALE
        w, h = int(WIDE / zoom) + 2, int(TALL / zoom) + 2
        x, y = self.rng.integers(0, g.shape[1] - w), self.rng.integers(0, g.shape[0] - h)
        part = g[y : y + h, x : x + w]
        if self.rng.random() < 0.5:
            part = part[:, ::-1]
        moor = np.asarray(Image.fromarray(part.astype(np.float32)).resize((WIDE, TALL), Image.BICUBIC), float)
        relief = cloud(self.rng, (TALL, WIDE), 210) + 0.5 * cloud(self.rng, (TALL, WIDE), 90)
        slope = np.gradient(soft(relief, 14), axis=1) + 0.7 * np.gradient(soft(relief, 14), axis=0)
        slope /= np.abs(slope).max()
        return 170 + moor * 0.85 - 20 * slope + 9 * (cloud(self.rng, (TALL, WIDE), 330) - 0.5)

    def _downs(self, tone: np.ndarray) -> np.ndarray:
        """The brows of low hills: one long stroke and the short ones that fall away from it."""
        sheet = Stroke(1)
        keep_off = plan._Near([p for line in self.way.lines for p in line])
        placed: list[tuple[float, float]] = []
        for _ in range(500):
            x, y = self.pen.uniform(-20, 1000), self.pen.uniform(110, 785)
            if len(placed) > 46 or any(abs(x - a) < 95 and abs(y - b) < 34 for a, b in placed):
                continue
            wide, high = self.pen.uniform(80, 190), self.pen.uniform(7, 24)
            lean = self.pen.uniform(-0.12, 0.12)
            brow = [(x + wide * (t - 0.5), y - high * math.sin(math.pi * t ** 0.8) + lean * wide * (t - 0.5)
                     + 1.2 * math.sin(t * 19 + x)) for t in (k / 26 for k in range(27))]
            if any(keep_off.distance(p, 14) < 14 for p in brow[::2]):
                continue
            placed.append((x, y))
            for a, b in zip(brow[2:-1], brow[3:]):
                sheet.line([a, b], 1.15, self.pen.randint(130, 230))
            for k in range(6, 26):
                if self.pen.random() < 0.75:
                    a = brow[k]
                    far = self.pen.uniform(3, 11) * (0.4 + k / 26)
                    sheet.line([(a[0], a[1] + 1.5), (a[0] + far * 0.45, a[1] + 1.5 + far)], 0.8, self.pen.randint(80, 180))
        self._marks(sheet)
        return tone - 66 * sheet.done()

    def _marks(self, sheet: Stroke) -> None:
        """What a pen leaves on open ground: tufts, stones and little runs of hatching, thick here and thin there."""
        heath = plan._Noise(self.pen, 110)
        for _ in range(5200):
            x, y = self.pen.uniform(0, 1000), self.pen.uniform(40, 790)
            if self.pen.random() > (heath(x, y) * 1.5) ** 2:
                continue
            grown, shade = 0.7 + 0.5 * y / 790, self.pen.randint(80, 200)
            kind = self.pen.random()
            if kind < 0.45:
                for lean in range(-1, 2):
                    sheet.line([(x + lean * 1.3 * grown, y), (x + lean * 2.6 * grown, y - self.pen.uniform(2.5, 5) * grown)], 0.75, shade)
            elif kind < 0.62:
                r = self.pen.uniform(1.6, 3.8) * grown
                ring = [(x + r * 1.4 * math.cos(t / 3), y - r * abs(math.sin(t / 3)) ** 0.8) for t in range(10)]
                sheet.line(ring, 0.85, shade)
                sheet.line([(x + r * 0.3, y - 0.3), (x + r * 1.7, y - 0.3)], 1.2, shade)
            else:
                for row in range(self.pen.randint(1, 3)):
                    left, far = x + self.pen.uniform(-4, 4), self.pen.uniform(4, 12) * grown
                    sheet.line([(left, y + row * 2.6), (left + far * 0.5, y + row * 2.6 - 0.8), (left + far, y + row * 2.6 + 0.4)], 0.75, shade)

    def _water(self, tone: np.ndarray):
        sheet = Stroke()
        for water in self.land.water:
            if water.kind == "lake":
                sheet.shape(water.shape)
            else:
                for k, (a, b) in enumerate(zip(water.shape, water.shape[1:])):
                    sheet.line([a, b], water.width(k) * (1 + 0.16 * math.sin(k * 0.55) + 0.1 * math.sin(k * 0.23)))
        flat = sheet.done()
        # A soft edge, roughened, gives a bank that wanders like a pen; each line below is one height of it.
        edge = soft(flat, 3.2) + self.rough * 0.30
        wet = step(edge, 0.46, 0.56)
        lines = Stroke(1)
        for water in self.land.water:
            if water.kind == "lake":
                x0, y0, x1, y1 = plan._bounds(water.shape)
                for _ in range(int((x1 - x0) * (y1 - y0) / 95)):
                    x, y, far = self.pen.uniform(x0, x1), self.pen.uniform(y0, y1), self.pen.uniform(4, 22)
                    lines.line([(x, y), (x + far / 2, y + self.pen.uniform(-0.9, 0.9)), (x + far, y)], 0.8, self.pen.randint(30, 150))
            else:
                lakes = [w.shape for w in self.land.water if w.kind == "lake"]
                for lane in (-0.36, -0.2, -0.05, 0.1, 0.24, 0.38):
                    start = self.pen.randint(0, 6)
                    while start < len(water.shape) - 8:
                        end = min(len(water.shape) - 2, start + self.pen.randint(4, 15))
                        line = []
                        for k in range(start, end):
                            a, b = water.shape[k], water.shape[k + 1]
                            if any(plan._inside(a, lake) for lake in lakes):
                                break
                            far = math.dist(a, b) or 1
                            off = lane * water.width(k)
                            line.append((a[0] - (b[1] - a[1]) / far * off, a[1] + (b[0] - a[0]) / far * off))
                        if len(line) > 1:
                            lines.line(line, 0.8, self.pen.randint(50, 170))
                        start = end + self.pen.randint(1, 5)
        ripple = lines.done()
        light = np.roll(ripple, (-3, 7), (0, 1))
        deep = step(soft(flat, 26), 0.4, 1.0)
        pool = 184 - 15 * deep + 9 * (cloud(self.rng, (TALL, WIDE), 60) - 0.5) - 52 * ripple + 40 * light
        # Sheer little banks above the water, in shade, as the painting has them.
        above = np.clip(np.roll(soft(flat, 4), -int(5 * SCALE), 0) - soft(flat, 4), 0, 1)
        teeth = step(np.asarray(Image.fromarray(self.rng.random((TALL // 24 + 1, WIDE // 3 + 1)).astype(np.float32)).resize((WIDE, TALL), Image.BICUBIC)), 0.1, 0.9)
        tone = tone - 74 * above * teeth * (1 - wet)
        tone = tone * (1 - wet) + pool * wet
        shore = step(edge, 0.36, 0.45) * (1 - step(edge, 0.50, 0.60))
        foam = step(edge, 0.56, 0.66) * (1 - step(edge, 0.72, 0.84))
        far_line = step(edge, 0.84, 0.90) * (1 - step(edge, 0.93, 0.985))
        tone = tone - 74 * shore + 24 * foam - 13 * far_line * (0.4 + self.rough + 0.5)
        return tone, wet

    def _road(self, tone: np.ndarray):
        sheet = Stroke()
        for line in self.way.lines:
            sheet.line(line, plan.ROAD + 1)
        # Two roads that meet leave slivers too thin to be land; they are road too.
        whole = sheet.image.resize((WIDE, TALL), Image.BOX).filter(ImageFilter.MaxFilter(11)).filter(ImageFilter.MinFilter(11))
        flat = filled(np.asarray(whole, float) / 255, 420)
        edge = soft(flat, 2.0) + self.rough * 0.20 + 0.16 * (cloud(self.rng, (TALL, WIDE), 19) - 0.5)
        body = step(edge, 0.55, 0.72)
        rim = step(edge, 0.28, 0.44) * (1 - step(edge, 0.52, 0.68))
        broken = 0.62 + 0.38 * step(cloud(self.rng, (TALL, WIDE), 17), 0.25, 0.5)
        ruts = Stroke(1)
        for line in self.way.lines:
            for k in range(2, len(line) - 3, 2):
                if self.pen.random() < 0.55:
                    a, b = line[k], line[k + 1]
                    far = math.dist(a, b) or 1
                    nx, ny = -(b[1] - a[1]) / far, (b[0] - a[0]) / far
                    off, reach = self.pen.uniform(-5.4, 5.4), self.pen.uniform(0.5, 1.5)
                    a = a[0] + nx * off, a[1] + ny * off
                    ruts.line([a, (a[0] + (b[0] - line[k][0]) * reach, a[1] + (b[1] - line[k][1]) * reach)], 0.8, self.pen.randint(60, 170))
        # The ground is pressed down beside a road and lies in its shade on the lower side.
        shade = np.clip(np.roll(soft(flat, 5), int(4 * SCALE), 0), 0, 1) * (1 - body)
        verge = Stroke(1)
        for line in self.way.lines:
            for k in range(1, len(line) - 1):
                for side in (-1, 1):
                    if self.pen.random() < 0.34:
                        a, b = line[k], line[k + 1]
                        far = math.dist(a, b) or 1
                        off = side * self.pen.uniform(9, 14)
                        x, y = a[0] - (b[1] - a[1]) / far * off, a[1] + (b[0] - a[0]) / far * off
                        for blade in range(self.pen.randint(1, 4)):
                            verge.line([(x + blade * 1.6, y), (x + blade * 1.6 + self.pen.uniform(-1.2, 1.2), y - self.pen.uniform(2.5, 5))],
                                       0.7, self.pen.randint(80, 180))
        tone = tone - 24 * shade - 46 * verge.done() * (1 - body)
        way = 191 + 9 * (cloud(self.rng, (TALL, WIDE), 26) - 0.5) + 10 * self.rough - 60 * ruts.done()
        tone = tone * (1 - body) + way * body
        return tone - 84 * rim * broken, body

    def _span(self, bridge: plan.Bridge):
        a, b = bridge.start, bridge.end
        far = math.dist(a, b)
        u = ((b[0] - a[0]) / far, (b[1] - a[1]) / far)
        n = (-u[1], u[0])
        if n[1] < 0 or (n[1] == 0 and n[0] < 0):
            n = (-n[0], -n[1])  # towards the bottom of the page: the near side
        return a, u, n, far

    def _deck(self, tone: np.ndarray, body: np.ndarray):
        dark, plank, deck = Stroke(3), Stroke(3), Stroke(3)
        for bridge in self.land.bridges:
            a, u, n, far = self._span(bridge)

            def at(along, off, up=0.0):
                return a[0] + u[0] * along + n[0] * off, a[1] + u[1] * along + n[1] * off - up

            deck.shape([at(0, -9), at(far, -9), at(far, 9), at(0, 9)])
            dark.shape([at(0, 8), at(far, 8), at(far - 2, 9, -4), at(2, 9, -4)], 210)
            for k in range(int(far / 3.6) + 1):
                plank.line([at(k * 3.6, -8.6), at(k * 3.6, 8.6)], 0.8, 190)
            self._rail(dark, at, far, -9)
        d = deck.done()
        tone = tone * (1 - d) + 187 * d
        tone = tone - 62 * plank.done() - 98 * dark.done()
        return tone, np.maximum(body, d)

    def _rail(self, sheet: Stroke, at, far: float, off: float) -> None:
        posts = max(3, round(far / 13))
        for k in range(posts + 1):
            sheet.line([at(far * k / posts, off), at(far * k / posts, off, 9)], 1.3)
        sheet.line([at(-1, off, 8.6), at(far + 1, off, 8.6)], 1.2)
        sheet.line([at(0, off, 4.4), at(far, off, 4.4)], 0.8, 200)
        sheet.line([at(0, off), at(far, off)], 1.1)

    def prepare(self) -> None:
        tone = self._downs(self._paper())
        for piece in self.land.ground:
            if piece.kind == "ground":
                tone, _ = self._lay(tone, None, piece)
        tone, wet = self._water(tone)
        tone, body = self._road(tone)
        tone, body = self._deck(tone, body)
        self.under = tone, wet, body

    def _lay(self, tone: np.ndarray, red: np.ndarray | None, piece: plan.Piece, level: bool = False):
        """Draws one piece over everything already there. Whatever red lies under it is hidden with the road."""
        ink, solid, foot = self.art.piece(piece)
        left, top = round(piece.x * SCALE - foot[0]), round(piece.y * SCALE - foot[1])
        h, w = ink.shape
        x0, y0, x1, y1 = max(0, left), max(0, top), min(WIDE, left + w), min(TALL, top + h)
        if x1 <= x0 or y1 <= y0:
            return tone, red
        cut = slice(y0 - top, y1 - top), slice(x0 - left, x1 - left)
        here = slice(y0, y1), slice(x0, x1)
        a, i = solid[cut], ink[cut]
        # Further up the page is further away: paler, and with less in its shadows.
        far = max(0.0, 1 - piece.y / plan.HEIGHT)
        if piece.kind not in ("ground",) and not level:
            i = i + (172 - i) * (0.03 + 0.27 * far)
        if piece.kind == "ground":
            i = i + (160 - i) * 0.35
        tone[here] = tone[here] * (1 - a) + i * a
        if red is not None:
            red[here] *= 1 - a
        return tone, red

    def _shadow(self, shade: np.ndarray, piece: plan.Piece) -> None:
        """The shade a thing throws on the ground to its right. Two shades lying together are no darker than one."""
        x0, y0, x1, y1 = plan.box(piece)
        wide = (x1 - x0) * SCALE
        big = piece.kind == "mountain"
        long, high = wide * (0.62 if big else 0.75), wide * (0.13 if big else 0.16)
        cx, cy = ((x0 + x1) / 2 + (x1 - x0) * (0.14 if big else 0.22)) * SCALE, y1 * SCALE - high * (0.75 if big else 0.2)
        a, b, c, d = max(0, int(cx - long)), max(0, int(cy - high * 1.6)), min(WIDE, int(cx + long)), min(TALL, int(cy + high * 1.6))
        if c <= a or d <= b:
            return
        yy, xx = np.mgrid[b:d, a:c]
        fall = np.clip(1 - ((xx - cx) / long) ** 2 - ((yy - cy) / (high * 1.5)) ** 2, 0, 1)
        here = slice(b, d), slice(a, c)
        shade[here] = np.maximum(shade[here], (30 if big else 34) * fall)

    def _hachures(self, tone: np.ndarray, body: np.ndarray, wet: np.ndarray) -> np.ndarray:
        """Short strokes running down from the feet of the mountains, which tie the rock to the ground."""
        sheet = Stroke(1)
        for piece in [*self.land.mountains, *(level.rock for level in self.land.level_mountains)]:
            entry = self.art.book["pieces"][piece.name]
            shape = plan.drawings()[piece.name]
            side = -piece.width if piece.flipped else piece.width
            foot, wide = shape["foot"], shape["wide"]
            base = [(piece.x + (x - foot[0]) / wide * side, piece.y + (y - foot[1]) / wide * piece.width) for x, y in entry["base"]]
            for x, y in plan._edge(base, 3.2)[: -int(piece.width / 3.2)]:
                if self.pen.random() < 0.72:
                    out = (x - piece.x) / piece.width
                    far = self.pen.uniform(3, 12) * (0.7 + piece.width / 400)
                    x, y = x + self.pen.uniform(-2, 2), y + self.pen.uniform(-5, 3)
                    sheet.line([(x, y), (x + far * (0.9 * out + 0.12), y + far * 0.62)], 0.8, self.pen.randint(70, 185))
        return tone - 66 * sheet.done() * (1 - body) * (1 - wet)

    # -- a finished picture

    def draw(self, reached: float, names: list[tuple[str, int]] = (), size: tuple[int, int] = (800, 632)) -> Image.Image:
        if self.under is None:
            self.prepare()
        tone, wet, body = (a.copy() for a in self.under)
        way = self.way
        done = [k for k, m in enumerate(way.metres) if m <= reached]
        last = done[-1] + 1 if done else 0
        once, again = Stroke(), Stroke()
        walked = [*way.points[:last], way.point(reached)]
        if len(walked) > 1:
            once.line(walked, 15)
        for k in range(1, last):
            if way.passes[k] > 1 and way.passes[k - 1] > 1:
                again.line(way.points[k - 1 : k + 1], 15, min(255, 90 + 42 * way.passes[k]))
        damp = cloud(np.random.default_rng(5), (TALL, WIDE), 11)
        red = step(soft(filled(once.done(), 420), 1.6) + self.rough * 0.22, 0.42, 0.66) * body * (0.80 + 0.13 * (self.streak - 0.5) + 0.10 * (damp - 0.5))
        deeper = soft(again.done(), 1.6) * red

        tone = self._hachures(tone, body, wet)
        everything = sorted([*self.land.standing(), *(p for p in self.land.ground if p.kind == "reeds")], key=lambda p: (p.y, p.x))
        rocks = {id(level.rock): level for level in self.land.level_mountains}
        level_red, level_brown = np.zeros_like(tone), np.zeros_like(tone)
        shade = np.zeros_like(tone)
        for piece in everything:
            if piece.kind not in ("reeds", "island"):
                self._shadow(shade, piece)
        tone -= shade * (1 - 0.85 * body)
        for piece in everything:
            level = rocks.get(id(piece))
            for tint, on in ((level_red, level and level.metres <= reached), (level_brown, level and level.metres > reached)):
                ink, solid, foot = self.art.piece(piece)
                # The colour soaks down from the summit and is gone by the foot, so the rock still stands in the land.
                fall = step((foot[1] - np.arange(len(solid))) / len(solid), 0.02, 0.5)[:, None]
                self._tint(tint, solid, foot, piece, fall if on else np.zeros_like(fall))
            _, solid, foot = self.art.piece(piece)
            self._tint(wet, solid, foot, piece, np.zeros((len(solid), 1)))
            tone, red = self._lay(tone, red, piece, level=bool(level))

        rail = Stroke(3)
        for bridge in self.land.bridges:
            a, u, n, far = self._span(bridge)

            def at(along, off, up=0.0):
                return a[0] + u[0] * along + n[0] * off, a[1] + u[1] * along + n[1] * off - up

            self._rail(rail, at, far, 9)
        near = rail.done()
        tone, red = tone - 100 * near, red * (1 - near)

        rgb = self._colour(tone, wet, red, deeper, level_red, level_brown)
        picture = Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8))
        self._start(picture)
        for level, (name, number) in zip(self.land.level_mountains, names):
            self._level(picture, level, name, number, level.metres <= reached)
        return picture.resize(size, Image.LANCZOS)

    @staticmethod
    def _tint(tint: np.ndarray, solid: np.ndarray, foot, piece: plan.Piece, colour: np.ndarray) -> None:
        left, top = round(piece.x * SCALE - foot[0]), round(piece.y * SCALE - foot[1])
        h, w = solid.shape
        x0, y0, x1, y1 = max(0, left), max(0, top), min(WIDE, left + w), min(TALL, top + h)
        if x1 > x0 and y1 > y0:
            a = solid[y0 - top : y1 - top, x0 - left : x1 - left]
            tint[y0:y1, x0:x1] = tint[y0:y1, x0:x1] * (1 - a) + colour[y0 - top : y1 - top] * a

    def _colour(self, tone, wet, red, deeper, level_red, level_brown) -> np.ndarray:
        # Old paper: stained in patches, darker towards its edges.
        yy, xx = np.mgrid[0:TALL, 0:WIDE]
        rim = np.minimum(np.minimum(xx, WIDE - xx) / WIDE, np.minimum(yy, TALL - yy) / TALL * 0.8)
        stain = cloud(np.random.default_rng(int(self.rng.integers(1, 9999))), (TALL, WIDE), 170)
        tone = tone + 5 - 34 * (1 - step(rim, 0.0, 0.13)) - 13 * step(stain, 0.55, 0.9) + 2 * self.rough
        tone = np.clip(tone - 24 * level_brown - 8 * level_red, 0, 255)
        shades = [s for s, _ in SEPIA]
        rgb = np.stack([np.interp(tone, shades, [c[n] for _, c in SEPIA]) for n in range(3)], -1)
        # The paper itself is warmer where it is stained and where hands have held it.
        warm = 0.15 + 0.7 * np.clip(1 - step(rim, 0.0, 0.2) + 0.5 * step(stain, 0.45, 0.95), 0, 1)
        rgb = rgb * (1 + warm[..., None] * np.array((0.055, -0.012, -0.12)))
        grey = rgb.mean(-1, keepdims=True)
        rgb = rgb * (1 - 0.24 * wet[..., None]) + (grey * np.array((1.05, 1.0, 0.91))) * 0.24 * wet[..., None]
        light = (tone / 191)[..., None]
        ink = RED * (0.30 + 0.70 * np.clip(light, 0, 1.15))
        ink = ink * (1 - 0.42 * np.clip(deeper, 0, 1))[..., None]
        rgb = rgb * (1 - red[..., None]) + ink * red[..., None]
        rock = np.array((178, 62, 42), float) * (0.22 + 0.92 * (tone / 185)[..., None])
        return rgb * (1 - 0.74 * level_red[..., None]) + rock * 0.74 * level_red[..., None]

    @staticmethod
    def _flag(draw: ImageDraw.ImageDraw, x: float, y: float, tall: float, fill, edge=(48, 26, 14)) -> None:
        """A pole standing at x, y with a swallow-tailed flag."""
        wide = tall * 0.62
        cloth = [(x, y - tall), (x + wide, y - tall - 1), (x + wide * 0.72, y - tall * 0.77), (x + wide, y - tall * 0.52), (x, y - tall * 0.52)]
        if fill:
            draw.polygon(cloth, fill=fill)
        draw.line([*cloth, cloth[0]], fill=edge, width=3, joint="curve")
        draw.line([(x, y), (x, y - tall - 3)], fill=edge, width=5)

    def _start(self, picture: Image.Image) -> None:
        x, y = self.way.points[0]
        self._flag(ImageDraw.Draw(picture), x * SCALE, (y + 2) * SCALE, 30 * SCALE, (186, 56, 32))

    def _level(self, picture: Image.Image, level: plan.LevelMountain, name: str, number: int, reached: bool) -> None:
        draw = ImageDraw.Draw(picture)
        x, y = plan.summit(level.rock)
        self._flag(draw, x * SCALE, (y + 3) * SCALE, (plan.FLAG - 4) * SCALE, (190, 52, 30) if reached else None)
        x0, y0, x1, y1 = (v * SCALE for v in level.name_box)
        for text, size, middle in ((name, 48, 0.24), (str(number), 64, 0.74)):  # whole multiples of the font's 16 dots
            font = ImageFont.truetype(str(FONT), size)
            at = (x0 + x1) / 2, y0 + (y1 - y0) * middle
            draw.fontmode = "1"
            draw.text(at, text, font=font, anchor="mm", fill=(246, 230, 196), stroke_width=5, stroke_fill=(48, 22, 12))


# ---------------------------------------------------------------- the two sheets


def framed(maps: list[tuple[str, Image.Image]], across: int) -> Image.Image:
    wide, tall = maps[0][1].size
    gap, label = 28, 56
    down = math.ceil(len(maps) / across)
    sheet = Image.new("RGB", (gap + across * (wide + gap), gap + down * (tall + label + gap)), (20, 17, 11))
    draw = ImageDraw.Draw(sheet)
    font = ImageFont.truetype(str(FONT), 32)
    draw.fontmode = "1"
    for k, (name, picture) in enumerate(maps):
        x, y = gap + k % across * (wide + gap), gap + k // across * (tall + label + gap)
        draw.rectangle((x - 4, y - 4, x + wide + 3, y + tall + 3), fill=(125, 94, 48))
        sheet.paste(picture, (x, y))
        draw.text((x + wide / 2, y + tall + label / 2 + 4), name, font=font, anchor="mm", fill=(240, 226, 196))
    return sheet


def save(picture: Image.Image, path: Path) -> None:
    """Browns and one red: 256 colours hold them all, at a third of the size. The red is given its own share, or
    there is too little of it on the page for its darker shades to be kept."""
    dots = np.asarray(picture.resize((picture.width // 2, picture.height // 2), Image.NEAREST)).reshape(-1, 3)
    red = dots[:, 0].astype(int) - dots[:, 1] > 62
    colours: list[int] = []
    for some, count in ((dots[~red], 176), (dots[red], 80)):
        some = some[: len(some) // 256 * 256].reshape(-1, 256, 3)
        colours += Image.fromarray(some).quantize(count, Image.MEDIANCUT).getpalette()[: count * 3]
    palette = Image.new("P", (1, 1))
    palette.putpalette(colours)
    picture.quantize(palette=palette, dither=Image.Dither.NONE).save(path, optimize=True)
    print(f"{path}  {picture.width} by {picture.height}, {path.stat().st_size / 1e6:.1f} MB")


GROWING = ("ring", "city blocks", "lollipop")
LEVELS = [("Calves", 48), ("Endurance", 62)]


def title(name: str) -> str:
    return name[0].upper() + name[1:]


@functools.cache
def art() -> Art:
    return Art()


def pictures(name: str, parts: tuple[float, ...], levels: tuple[float, ...] = (), seed: int | None = None,
             size: tuple[int, int] = (800, 632)) -> list[Image.Image]:
    """One route's map with each of these parts of it run. The land is the same in all of them."""
    way = plan.road(plan.demo_routes()[name])
    seed = zlib.crc32(name.encode()) % 1000 if seed is None else seed
    land = plan.arrange(way, seed, [way.metres[-1] * part for part in levels])
    broken = plan.faults(way, land)
    if broken:
        raise SystemExit(f"{name}: {broken}")
    page = Map(art(), way, land, seed)
    return [page.draw(way.metres[-1] * part, LEVELS, size) for part in parts]


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--only", help="draw this one route with two levels, at full size, and nothing else")
    parser.add_argument("--seed", type=int)
    asked = parser.parse_args()
    asked.out.mkdir(parents=True, exist_ok=True)

    if asked.only:
        path = asked.out / f"{asked.only.replace(' ', '-')}.png"
        pictures(asked.only, (0.6,), (0.2, 0.8), asked.seed, (WIDE, TALL))[0].save(path)
        return

    routes, parts = list(plan.demo_routes()), (0.25, 0.6, 1.0)
    with ProcessPoolExecutor(6) as workers:
        whole = [workers.submit(pictures, name, (0.6,)) for name in routes]
        steps = [workers.submit(pictures, name, parts, (0.2, 0.8)) for name in GROWING]
        sheet = [(title(name), page.result()[0]) for name, page in zip(routes, whole)]
        growing = [(f"{title(name)}, {part:.0%} run", picture)
                   for name, page in zip(GROWING, steps) for part, picture in zip(parts, page.result())]
    save(framed(sheet, 5), asked.out / "sheet.png")
    save(framed(growing, 3), asked.out / "growing.png")


if __name__ == "__main__":
    main()
