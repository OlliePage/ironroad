"""Arranges drawn country round any road, for the run map's proof.

Numbers only: the standard library, so the test gate needs no Pillow. A page is 1,000 units wide and
790 high, y down. The road is laid first and everything else is placed round it; run_map_proof.py
turns the result into a picture.
"""

from __future__ import annotations

import heapq
import json
import math
import random
from dataclasses import dataclass
from functools import cache
from pathlib import Path

Point = tuple[float, float]

WIDTH = 1000.0
HEIGHT = 790.0
MARGIN = 120.0
ROAD = 16.0
HALF = ROAD / 2
STEP = 4.0  # between points of a finished road

SAME_ROAD_WITHIN = 24.0
SAME_ROAD_FOR = 80.0
MOUNTAIN_CLEAR = 16.0  # from the road's edge
TREE_CLEAR = 20.0  # a tree's foot, from the road's edge
MOST_HIDDEN = 48.0
LONGEST_BRIDGE = 90.0
EMPTY_SQUARE = 200.0
LEVEL_REACH = 180.0
NAME_BOX = (136.0, 62.0)
FLAG = 40.0  # height of the flag above a level's summit

PIECES = Path(__file__).resolve().parents[2] / "design/concepts/train/map-proof/pieces.json"


# ---------------------------------------------------------------- small geometry


def length(line: list[Point]) -> float:
    return sum(math.dist(a, b) for a, b in zip(line, line[1:]))


def _inside(point: Point, polygon: list[Point]) -> bool:
    x, y = point
    hit = False
    for (ax, ay), (bx, by) in zip(polygon, polygon[1:] + polygon[:1]):
        if (ay > y) != (by > y) and x < (bx - ax) * (y - ay) / (by - ay) + ax:
            hit = not hit
    return hit


def _bounds(points) -> tuple[float, float, float, float]:
    xs, ys = [p[0] for p in points], [p[1] for p in points]
    return min(xs), min(ys), max(xs), max(ys)


def _apart(a, b, gap: float = 0.0) -> bool:
    return a[2] + gap <= b[0] or b[2] + gap <= a[0] or a[3] + gap <= b[1] or b[3] + gap <= a[1]


def _to_line(point: Point, a: Point, b: Point) -> float:
    dx, dy = b[0] - a[0], b[1] - a[1]
    t = ((point[0] - a[0]) * dx + (point[1] - a[1]) * dy) / ((dx * dx + dy * dy) or 1)
    t = min(1.0, max(0.0, t))
    return math.dist(point, (a[0] + t * dx, a[1] + t * dy))


class _Near:
    """Finds points close to a place without looking at all of them."""

    def __init__(self, points=(), cell: float = 24.0):
        self.cell = cell
        self.cells: dict[tuple[int, int], list[tuple[Point, int]]] = {}
        for index, point in enumerate(points):
            self.add(point, index)

    def add(self, point: Point, index: int) -> None:
        self.cells.setdefault((int(point[0] // self.cell), int(point[1] // self.cell)), []).append((point, index))

    def around(self, point: Point, reach: float):
        x0, x1 = int((point[0] - reach) // self.cell), int((point[0] + reach) // self.cell)
        y0, y1 = int((point[1] - reach) // self.cell), int((point[1] + reach) // self.cell)
        for i in range(x0, x1 + 1):
            for j in range(y0, y1 + 1):
                for other, index in self.cells.get((i, j), ()):
                    gap = math.dist(point, other)
                    if gap <= reach:
                        yield gap, index

    def distance(self, point: Point, reach: float) -> float:
        return min((gap for gap, _ in self.around(point, reach)), default=math.inf)

    def within(self, bounds, grow: float = 0.0):
        x0, y0, x1, y1 = bounds[0] - grow, bounds[1] - grow, bounds[2] + grow, bounds[3] + grow
        for i in range(int(x0 // self.cell), int(x1 // self.cell) + 1):
            for j in range(int(y0 // self.cell), int(y1 // self.cell) + 1):
                for other, index in self.cells.get((i, j), ()):
                    if x0 <= other[0] <= x1 and y0 <= other[1] <= y1:
                        yield other, index


class _Noise:
    """Slow, smooth hills between 0 and 1, the same for the same seed."""

    def __init__(self, rng: random.Random, size: float):
        self.size = size
        self.values = {(i, j): rng.random() for i in range(-4, 24) for j in range(-4, 24)}

    def __call__(self, x: float, y: float) -> float:
        x, y = x / self.size, y / self.size
        i, j = math.floor(x), math.floor(y)
        u, v = x - i, y - j
        u, v = u * u * (3 - 2 * u), v * v * (3 - 2 * v)
        a, b = self.values.get((i, j), 0.5), self.values.get((i + 1, j), 0.5)
        c, d = self.values.get((i, j + 1), 0.5), self.values.get((i + 1, j + 1), 0.5)
        return (a * (1 - u) + b * u) * (1 - v) + (c * (1 - u) + d * u) * v


# ---------------------------------------------------------------- what a map is made of


@dataclass(frozen=True)
class Road:
    points: list[Point]  # the whole run on the page, later passes moved on to the first
    metres: list[float]  # how far had been run at each point
    passes: list[int]  # 1 the first time over this ground, 2 the second
    lines: list[list[Point]]  # the road to draw: each stretch once
    scale: float  # units on the page for one metre
    height: float

    def point(self, metres: float) -> Point:
        low, high = 0, len(self.metres) - 1
        if metres >= self.metres[high]:
            return self.points[high]
        while high - low > 1:
            middle = (low + high) // 2
            low, high = (middle, high) if self.metres[middle] <= metres else (low, middle)
        span = self.metres[high] - self.metres[low]
        t = min(1.0, max(0.0, (metres - self.metres[low]) / span)) if span else 0.0
        a, b = self.points[low], self.points[high]
        return a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t


@dataclass(frozen=True)
class Piece:
    kind: str  # mountain, rock, tree, clump, reeds, ground, island
    name: str  # which drawing, in pieces.json
    x: float  # the middle of its foot
    y: float
    width: float
    flipped: bool = False


@dataclass(frozen=True)
class Water:
    kind: str  # lake or river
    shape: list[Point]  # a lake's shore, or a river's middle line
    widths: tuple[float, float] = (0.0, 0.0)  # a river's width at its start and at its end

    def width(self, index: int) -> float:
        a, b = self.widths
        return a + (b - a) * index / max(1, len(self.shape) - 1)


@dataclass(frozen=True)
class Bridge:
    start: Point
    end: Point


@dataclass(frozen=True)
class LevelMountain:
    metres: float
    rock: Piece
    name_box: tuple[float, float, float, float]


@dataclass(frozen=True)
class Layout:
    water: list[Water]
    bridges: list[Bridge]
    mountains: list[Piece]
    trees: list[Piece]
    rocks: list[Piece]
    ground: list[Piece]
    level_mountains: list[LevelMountain]

    def standing(self) -> list[Piece]:
        """Everything that stands up, furthest away first, so nearer pieces are drawn over it."""
        levels = [level.rock for level in self.level_mountains]
        return sorted([*self.mountains, *levels, *self.trees, *self.rocks], key=lambda p: (p.y, p.x, p.name))


@cache
def drawings() -> dict[str, dict]:
    """Each piece's outline, measured from the middle of its foot, one unit wide."""
    found = {}
    for name, piece in json.loads(PIECES.read_text())["pieces"].items():
        x0, y0, x1, y1 = _bounds(piece["outline"])
        foot = (x0 + x1) / 2
        if piece["kind"] == "tree":  # a tree stands on its trunk, which is not always its middle
            low = [x for x, y in piece["outline"] if y > y1 - 2.5]
            foot = sum(low) / len(low)
        wide = x1 - x0
        shape = [((x - foot) / wide, (y - y1) / wide) for x, y in piece["outline"]]
        found[name] = {"kind": piece["kind"], "shape": shape, "tall": (y1 - y0) / wide, "foot": (foot, y1), "wide": wide}
    return found


def _names(*kinds: str) -> list[str]:
    return [name for name, piece in drawings().items() if piece["kind"] in kinds]


def outline(piece: Piece) -> list[Point]:
    side = -piece.width if piece.flipped else piece.width
    return [(piece.x + x * side, piece.y + y * piece.width) for x, y in drawings()[piece.name]["shape"]]


def box(piece: Piece) -> tuple[float, float, float, float]:
    return _bounds(outline(piece))


def summit(piece: Piece) -> Point:
    return min(outline(piece), key=lambda p: p[1])


def feet(piece: Piece) -> list[Point]:
    """Where a tree or clump meets the ground. A clump is several trees wide, so its middle alone will not do."""
    shape = outline(piece)
    top, bottom = min(y for _, y in shape), max(y for _, y in shape)
    low = [p for p in shape if p[1] > bottom - 0.12 * (bottom - top)]
    return [(piece.x, piece.y), *_edge(low)]


def _edge(polygon: list[Point], gap: float = 9.0) -> list[Point]:
    """The outline again with no two neighbours further apart than the gap."""
    dense = []
    for a, b in zip(polygon, polygon[1:] + polygon[:1]):
        parts = max(1, math.ceil(math.dist(a, b) / gap))
        dense += [(a[0] + (b[0] - a[0]) * k / parts, a[1] + (b[1] - a[1]) * k / parts) for k in range(parts)]
    return dense


# ---------------------------------------------------------------- the road


def _every(points: list[tuple[float, float, float]], gap: float) -> list[tuple[float, float, float]]:
    """The same line with its points an equal distance apart. Each point is x, y and metres run."""
    total = length([p[:2] for p in points])
    count = max(1, round(total / gap))
    kept, gone, index = [points[0]], 0.0, 0
    for k in range(1, count):
        target = total * k / count
        while index < len(points) - 2 and gone + math.dist(points[index][:2], points[index + 1][:2]) < target:
            gone += math.dist(points[index][:2], points[index + 1][:2])
            index += 1
        a, b = points[index], points[index + 1]
        t = (target - gone) / (math.dist(a[:2], b[:2]) or 1)
        kept.append(tuple(a[n] + (b[n] - a[n]) * t for n in range(3)))
    return [*kept, points[-1]]


def _fit(points, height: float):
    x0, y0, x1, y1 = _bounds(points)
    scale = min((WIDTH - 2 * MARGIN) / max(x1 - x0, 1e-6), (height - 2 * MARGIN) / max(y1 - y0, 1e-6))
    left, top = (WIDTH - (x1 - x0) * scale) / 2, (height - (y1 - y0) * scale) / 2
    return [(left + (x - x0) * scale, top + (y - y0) * scale, m) for x, y, m in points], scale


def _steady(points):
    """GPS wanders by a few metres. Averaging over a road's width or so takes that out and rounds the corners."""
    reach = 14
    weights = [math.exp(-((k / (reach / 2)) ** 2) / 2) for k in range(reach + 1)]
    steady = []
    for i, point in enumerate(points):
        near = min(reach, i, len(points) - 1 - i)  # the same number each side, so the ends stay put
        total = weights[0] + 2 * sum(weights[1 : near + 1])
        x, y = point[0] * weights[0], point[1] * weights[0]
        for k in range(1, near + 1):
            x += weights[k] * (points[i - k][0] + points[i + k][0])
            y += weights[k] * (points[i - k][1] + points[i + k][1])
        steady.append((x / total, y / total, point[2]))
    return steady


def _cut_corners(points):
    cut = [points[0]]
    for a, b in zip(points, points[1:]):
        cut.append(tuple(a[n] * 0.75 + b[n] * 0.25 for n in range(3)))
        cut.append(tuple(a[n] * 0.25 + b[n] * 0.75 for n in range(3)))
    return [*cut, points[-1]]


def _without_knots(points):
    """A loop too small to see through would be a blot of road, so it is left out. An out-and-back has no
    inside, and stays."""
    seen, kept = _Near(), []
    for point in points:
        crossed = [i for gap, i in seen.around(point[:2], STEP) if i < len(kept) and 8 < len(kept) - i < 30]
        if crossed:
            loop = [p[:2] for p in kept[min(crossed) :]]
            inside = abs(sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(loop, loop[1:] + loop[:1]))) / 2
            if inside > 150:
                kept = kept[: min(crossed) + 1]
                seen = _Near([p[:2] for p in kept])
        seen.add(point[:2], len(kept))
        kept.append(point)
    return kept


def _join(points: list[Point]):
    """Moves a later pass on to the road already there. Gives the points, their pass, and the lines to draw."""
    gap_needed = 15  # points along the path: nearer than this and it is only the road's own bend
    first = _Near()  # points of road drawn once
    kept: list[Point] = []
    passes: list[int] = []
    over: dict[int, tuple[int, int]] = {}  # for each drawn point, its passes and when the last one was
    follows: list[int | None] = []  # the drawn point each later point lies on

    def close(i: int) -> int | None:
        found = [(gap, j) for gap, j in first.around(points[i], SAME_ROAD_WITHIN) if i - j > gap_needed]
        return min(found)[1] if found else None

    i = 0
    while i < len(points):
        run = []
        k = i
        misses = 0
        while k < len(points) and misses < 5:
            j = close(k)
            misses = misses + 1 if j is None else 0
            run.append(j)
            k += 1
        while run and run[-1] is None:
            run.pop()
        if len(run) * STEP >= SAME_ROAD_FOR:
            last = next(j for j in run if j is not None)
            targets = []
            for j in run:
                last = j if j is not None else last
                targets.append(last)
            for n, j in enumerate(targets):
                own, there = points[i + n], points[j]
                ease = 1.0 if i + n == 0 else min(1.0, (n + 1) / 9)
                if i + n + 1 < len(points) and i + len(targets) < len(points):
                    ease = min(ease, (len(targets) - n) / 9)
                kept.append((own[0] + (there[0] - own[0]) * ease, own[1] + (there[1] - own[1]) * ease))
                off = math.dist(kept[-1], there) > 3
                times, last_time = max(over.get(m, (1, -gap_needed)) for m in range(j - 2, j + 3))
                if i + n - last_time > gap_needed:
                    times += 1
                over[j] = (times, i + n)
                passes.append(1 if off else times)
                follows.append(None if off else j)
            i += len(run)
        else:
            kept.append(points[i])
            passes.append(1)
            follows.append(None)
            first.add(points[i], i)
            i += 1

    # Coming back from a turn, the first few points lie on the road but were too near the turn to be told apart.
    for n in range(1, len(kept)):
        if follows[n] is not None and follows[n - 1] is None:
            back = n - 1
            while back > 1 and passes[back] == 1:
                partner = min((math.dist(kept[back], kept[m]), m) for m in range(max(0, back - 2 * gap_needed), back - 1))
                if partner[0] > 3 or back - partner[1] < 3:
                    break
                passes[back] = 2
                back -= 1

    lines, line = [], []
    for n, point in enumerate(kept):
        if passes[n] == 1:
            if not line and n:
                line.append(kept[n - 1])
            line.append(point)
        elif line:
            lines.append([*line, point])
            line = []
    if line:
        lines.append(line)
    # Rounding the corners can leave a run that came home a step short of its own start.
    for end, others in ((0, range(gap_needed, len(kept))), (len(kept) - 1, range(len(kept) - gap_needed))):
        near = min(((math.dist(kept[end], kept[m]), m) for m in others), default=(0, 0))
        if STEP < near[0] < SAME_ROAD_WITHIN + HALF:
            lines.append([kept[end], kept[near[1]]])
    return kept, passes, [line for line in lines if len(line) > 1]


def road(points: list[Point], height: float = HEIGHT) -> Road:
    """A run as a road on the page. The points are metres east and south."""
    clean = [points[0]] + [b for a, b in zip(points, points[1:]) if a != b]
    run, track = 0.0, [(*clean[0], 0.0)]
    for a, b in zip(clean, clean[1:]):
        run += math.dist(a, b)
        track.append((*b, run))
    if len(track) > 600:
        track = _every(track, length(clean) / 599)
    track, _ = _fit(track, height)
    track = _without_knots(_every(_steady(_every(track, STEP)), STEP))
    # Thinned again to a road's width before the corners are cut, or the cutting would do nothing that can be seen.
    track = _cut_corners(_cut_corners(_every(track, ROAD)))
    track, _ = _fit(track, height)
    track = _every(track, STEP)
    placed, passes, lines = _join([p[:2] for p in track])
    x0, y0, x1, y1 = _bounds(clean)
    a0, b0, a1, b1 = _bounds(placed)
    scale = math.hypot(a1 - a0, b1 - b0) / math.hypot(x1 - x0, y1 - y0)
    return Road(placed, [p[2] for p in track], passes, lines, scale, height)


# ---------------------------------------------------------------- the land


class _Land:
    """What has been placed so far, and the questions a new piece has to answer."""

    def __init__(self, way: Road, seed: int):
        self.way = way
        self.height = way.height
        self.rng = random.Random(f"{seed}:{len(way.points)}")
        self.drawn = [point for line in way.lines for point in _dotted(line)]
        self.road = _Near(self.drawn)
        self.hills = _Noise(self.rng, 230)
        self.woods = _Noise(self.rng, 120)
        self.heath = _Noise(self.rng, 150)
        self.water: list[Water] = []
        self.shore = _Near()
        self.bridges: list[Bridge] = []
        self.levels: list[LevelMountain] = []
        self.mountains: list[tuple[Piece, list[Point], tuple]] = []
        self.small: list[tuple[Piece, tuple]] = []
        self.covered: set[int] = set()

    # -- questions

    def clear_of_road(self, polygon: list[Point], gap: float) -> bool:
        reach = gap + HALF
        bounds = _bounds(polygon)
        if not any(True for _ in self.road.within(bounds, reach)):
            return True
        if any(self.road.distance(p, reach) < reach for p in _edge(polygon)):
            return False
        return not any(_inside(p, polygon) for p, _ in self.road.within(bounds))

    def in_water(self, point: Point, gap: float = 0.0) -> bool:
        for water in self.water:
            if water.kind == "lake":
                if _inside(point, water.shape):
                    return True
                if gap and any(math.dist(point, p) < gap for p in water.shape):
                    return True
            elif self._in_river(point, water, gap):
                return True
        return False

    @staticmethod
    def _in_river(point: Point, river: Water, gap: float = 0.0) -> bool:
        return any(_to_line(point, a, b) < river.width(k) / 2 + gap
                   for k, (a, b) in enumerate(zip(river.shape, river.shape[1:]))
                   if abs(a[0] - point[0]) < 60 and abs(a[1] - point[1]) < 60)

    def on_a_level(self, bounds, gap: float = 0.0) -> bool:
        for level in self.levels:
            top = summit(level.rock)
            flag = (top[0] - 12, top[1] - FLAG, top[0] + 36, top[1])
            if any(not _apart(bounds, b, gap) for b in (level.name_box, box(level.rock), flag)):
                return True
        return False

    # -- the order of work

    def place_levels(self, levels: list[float]) -> None:
        # A level stands alone, so only the drawings that come down to the ground on both sides will do.
        names = ["pyramid", "fan", "scar", "crown", "headland", "bluff"]
        self.rng.shuffle(names)
        for metres in levels:
            here = self.way.point(metres)
            best = None
            for size in (196, 172, 150, 130, 112, 96):
                for name in names:
                    if size > 2.3 * drawings()[name]["wide"]:
                        continue
                    if any(level.rock.name == name for level in self.levels):
                        continue
                    for ring in range(50, 330, 18):
                        for turn in range(0, 360, 20):
                            x = here[0] + ring * math.cos(math.radians(turn))
                            y = here[1] + ring * math.sin(math.radians(turn)) + size * 0.3
                            rock = Piece("mountain", name, x, y, size)
                            if best and ring >= best[0]:
                                continue
                            level = self._level(metres, here, rock)
                            if level:
                                best = (ring, level)
                if best:
                    break
            if best:
                self.levels.append(best[1])

    def _level(self, metres: float, here: Point, rock: Piece) -> LevelMountain | None:
        bounds = box(rock)
        top = summit(rock)
        wide, tall = NAME_BOX
        middle = min(max(top[0], bounds[0] + 40), bounds[2] - 40)
        name = (middle - wide / 2, top[1] + 22, middle + wide / 2, top[1] + 22 + tall)
        for part in (bounds, name):
            if part[0] < 6 or part[1] < 6 or part[2] > WIDTH - 6 or part[3] > self.height - 6:
                return None
        if top[1] - FLAG < 6 or self.on_a_level((min(bounds[0], name[0]), top[1] - FLAG, max(bounds[2], name[2]), bounds[3]), 8):
            return None
        shape = outline(rock)
        if min(math.dist(here, p) for p in shape) > LEVEL_REACH:
            return None
        if any(True for _ in self.road.within(name, HALF + 4)):
            return None
        if any(True for _ in self.road.within((top[0] - 6, top[1] - FLAG, top[0] + 32, top[1]), HALF)):
            return None
        return LevelMountain(metres, rock, name) if self.clear_of_road(shape, MOUNTAIN_CLEAR) else None

    def place_water(self) -> None:
        for _ in range(6):
            lake = self._lake()
            if lake:
                self.water.append(lake)
                break
        centre = None
        if self.water:
            shape = self.water[0].shape
            centre = (sum(p[0] for p in shape) / len(shape), sum(p[1] for p in shape) / len(shape))
        self._rivers(centre)
        if self.water and self.rng.random() < 0.75:
            second = self._lake(small=True)
            if second:
                self.water.append(second)
        for water in self.water:
            for k, p in enumerate(_edge(water.shape, 12) if water.kind == "lake" else water.shape):
                self.shore.add(p, k)

    def _lake(self, small: bool = False) -> Water | None:
        spots = []
        for x in range(80, 940, 30):
            for y in range(190, int(self.height) - 60, 30):
                room = min(self.road.distance((x, y), 190), 190)
                if room < (62 if small else 74) or self.on_a_level((x - 40, y - 30, x + 40, y + 30)):
                    continue
                if self.water and self.in_water((x, y), 110):
                    continue
                spots.append((room + 90 * self.rng.random() - 0.12 * abs(y - 0.62 * self.height), x, y))
        if not spots:
            return None
        _, x, y = max(spots)
        turns = 64
        wide, tall = (self.rng.uniform(80, 120), self.rng.uniform(34, 50)) if small else (
            self.rng.uniform(170, 250), self.rng.uniform(78, 112))
        lean = [self.rng.uniform(0, math.tau) for _ in range(4)]
        reach = []
        for k in range(turns):
            angle = math.tau * k / turns
            shape = 1 + 0.17 * math.sin(2 * angle + lean[0]) + 0.11 * math.sin(3 * angle + lean[1]) \
                + 0.07 * math.sin(5 * angle + lean[2]) + 0.04 * math.sin(9 * angle + lean[3])
            full = shape / math.hypot(math.cos(angle) / wide, math.sin(angle) / tall)
            far = 12.0
            while far < full:
                p = (x + (far + 6) * math.cos(angle), y + (far + 6) * math.sin(angle))
                if self.road.distance(p, HALF + 24) < HALF + 24 or self.on_a_level((*p, *p), 10):
                    break
                far += 6
            reach.append(min(far, full))
        for _ in range(3):  # no spikes of water between two bends of the road
            reach = [min(reach[k], (reach[k - 1] + reach[k] + reach[(k + 1) % turns]) / 3 + 2) for k in range(turns)]
        shape = [(x + r * math.cos(math.tau * k / turns), y + r * math.sin(math.tau * k / turns)) for k, r in enumerate(reach)]
        x0, y0, x1, y1 = _bounds(shape)
        if x1 - x0 < (90 if small else 120) or y1 - y0 < (34 if small else 56):
            return None
        return Water("lake", shape)

    def _rivers(self, lake: Point | None) -> None:
        """Finds the way water would take to the edge of the page. It may cross the road only at right angles,
        where the road is straight, and there it is given a bridge."""
        size = 10
        columns, rows = range(-5, 106), range(-5, int(self.height) // size + 6)
        bends = _Noise(self.rng, 55)
        clear = HALF + 26
        blocked, cost = set(), {}
        for i in columns:
            for j in rows:
                p = (i * size, j * size)
                if self.road.distance(p, clear) < clear or self.on_a_level((*p, *p), 14):
                    blocked.add((i, j))
                cost[i, j] = 1 + 5 * bends(*p) ** 2 + 0.8 * self.rng.random()
        hops: dict[tuple[int, int], list] = {}
        for line in self.way.lines:
            for k in range(14, len(line) - 14, 3):
                a, p, b = line[k - 12], line[k], line[k + 12]
                along = math.dist(a, b)
                if along < 0.985 * 24 * STEP:
                    continue
                nx, ny = -(b[1] - a[1]) / along, (b[0] - a[0]) / along
                near = {n for _, n in self.road.around(p, 62)}
                if len(near) > 34 or self.on_a_level((p[0] - 50, p[1] - 50, p[0] + 50, p[1] + 50)):
                    continue
                ends = [(round((p[0] + s * 44 * nx) / size), round((p[1] + s * 44 * ny) / size)) for s in (1, -1)]
                if any(e in blocked or e not in cost for e in ends):
                    continue
                for here, there in (ends, ends[::-1]):
                    hops.setdefault(here, []).append((there, (p, (nx, ny))))

        def flow(start: tuple[int, int]):
            best, came = {start: 0.0}, {}
            queue = [(0.0, start)]
            while queue:
                gone, here = heapq.heappop(queue)
                if gone > best[here]:
                    continue
                steps = [((here[0] + a, here[1] + b), None, math.hypot(a, b))
                         for a in (-1, 0, 1) for b in (-1, 0, 1) if a or b]
                steps = [(there, over, far * cost.get(there, 0)) for there, over, far in steps]
                steps += [(there, over, 22.0) for there, over in hops.get(here, ())]
                for there, over, price in steps:
                    if there not in cost or there in blocked:
                        continue
                    if gone + price < best.get(there, math.inf):
                        best[there] = gone + price
                        came[there] = (here, over)
                        heapq.heappush(queue, (gone + price, there))
            return best, came

        def lay(best, came, ends, widths, uphill=False) -> bool:
            ends = [e for e in ends if e in best]
            if not ends:
                return False
            here = min(ends, key=lambda e: best[e])
            path, crossings = [], []
            while here in came:
                before, over = came[here]
                path.append((here[0] * size, here[1] * size))
                if over:
                    crossings.append(over)
                    p, n = over
                    side = 1 if (path[-1][0] - p[0]) * n[0] + (path[-1][1] - p[1]) * n[1] > 0 else -1
                    path += [(p[0] + side * s * n[0], p[1] + side * s * n[1]) for s in (30, 0, -30)]
                here = before
            path.append((here[0] * size, here[1] * size))
            if len(self.bridges) + len(crossings) > 3 or len(path) < 8:
                return False
            path = path[::-1]
            fixed = [p for p, _ in crossings]
            for _ in range(5):  # wear the steps of the grid into bends, but leave the water straight at a bridge
                path = [path[0]] + [
                    b if any(math.dist(b, f) < 34 for f in fixed) else tuple((a[n] + 2 * b[n] + c[n]) / 4 for n in (0, 1))
                    for a, b, c in zip(path, path[1:], path[2:])] + [path[-1]]
            path = [p[:2] for p in _every([(*p, 0.0) for p in path], 7)]
            river = Water("river", path[::-1] if uphill else path, widths)
            spans = []
            for p, n in crossings:
                k = min(range(len(river.shape)), key=lambda k: math.dist(river.shape[k], p))
                half = river.width(k) / 2 + 13
                spans.append(Bridge((p[0] - n[1] * half, p[1] + n[0] * half), (p[0] + n[1] * half, p[1] - n[0] * half)))
            if _wet_road(self.drawn, [river], [*spans, *self.bridges]):
                return False
            self.water.append(river)
            self.bridges += spans
            return True

        bottom = [(i, rows[-1]) for i in columns]
        sides = [(i, j) for i in (columns[0], columns[-1]) for j in rows]
        top = [(i, rows[0]) for i in columns]
        if lake:
            start = (round(lake[0] / size), round(lake[1] / size))
            low = [(i, j) for i, j in sides if j > start[1] + 6]
            best, came = flow(start)
            lay(best, came, bottom + low, (22, 30))
            high = [(i, j) for i, j in sides if j < start[1] - 14]
            wanted = self.rng.uniform(150, 850)
            best = {e: c + 0.05 * abs(e[0] * size - wanted) if e[1] == rows[0] else c for e, c in best.items()}
            lay(best, came, top + high, (9, 22), uphill=True)
        else:
            for _ in range(4):
                start = (self.rng.randrange(5, 95), rows[0])
                if start not in blocked and lay(*flow(start), bottom, (10, 26)):
                    break

    def place_mountains(self) -> None:
        """Ranges first, then single peaks, then foothills in the gaps. Every drawing is enlarged by much the
        same amount, so its pen strokes match its neighbours'."""
        wide = {name: drawings()[name]["wide"] for name in _names("mountain")}
        tiers = [([n for n in wide if wide[n] > 140], 2.1, 0.46), ([n for n in wide if 95 < wide[n] <= 185], 2.2, 0.41),
                 ([n for n in wide if wide[n] <= 125], 2.05, 0.37), ([n for n in wide if wide[n] <= 125], 1.65, 0.35),
                 ([n for n in wide if wide[n] <= 110], 1.3, 0.32)]
        for names, grow, least in tiers:
            gap = 0.42 * grow * sum(wide[n] for n in names) / len(names)
            spots = []
            for i in range(-1, int(WIDTH / gap) + 2):
                for j in range(1, int((self.height + 90) / (gap * 0.7)) + 1):
                    spots.append((i * gap + self.rng.uniform(-0.45, 0.45) * gap, (j + self.rng.uniform(-0.45, 0.45)) * gap * 0.7))
            self.rng.shuffle(spots)
            for x, y in spots:
                if y < 40 or 0.6 * self.hills(x, y) + 0.55 * (1 - y / self.height) < least:
                    continue
                for name in self.rng.sample(names, 3):
                    size = wide[name] * grow * (0.84 + 0.28 * y / self.height) * self.rng.uniform(0.94, 1.06)
                    piece = Piece("mountain", name, round(x, 1), round(y, 1), round(size, 1))
                    if self._stands(piece):
                        self.mountains.append((piece, outline(piece), box(piece)))
                        break

    def _stands(self, piece: Piece) -> bool:
        bounds = box(piece)
        if bounds[3] < 30 or bounds[2] < 0 or bounds[0] > WIDTH or self.on_a_level(bounds, 4):
            return False
        top = summit(piece)
        # Snow catches the eye, so a snowy drawing seen twice looks like a pattern sooner than bare rock does.
        snowy = piece.name in ("massif", "twins", "snowback")
        same = [other for other, _, _ in self.mountains if other.name == piece.name]
        if len(same) >= (2 if snowy else 3) or any(
                math.dist((other.x, other.y), (piece.x, piece.y)) < (560 if snowy else 300) for other in same):
            return False
        shape = None
        for other, form, limits in self.mountains:
            if _apart(bounds, limits):
                continue
            behind, front = (other, piece) if other.y < piece.y else (piece, other)
            if front.y - behind.y < 20:
                return False
            shape = shape or outline(piece)
            peak = summit(behind)
            tall = behind.y - peak[1]
            cover = form if front is other else shape
            seen = [(peak[0], peak[1] + tall * part) for part in (0.0, 0.2, 0.45)]
            seen += [(peak[0] + s * behind.width * 0.13, peak[1] + tall * 0.42) for s in (-1, 1)]
            if any(_inside(p, cover) for p in seen):
                return False
            if abs(top[0] - summit(other)[0]) < 0.16 * piece.width:
                return False
        shape = shape or outline(piece)
        if not self.clear_of_road(shape, MOUNTAIN_CLEAR):
            return False
        if any(_inside(p, shape) for p, _ in self.shore.within(bounds)):
            return False
        return not any(self.in_water(p, 5) for p in _edge(shape, 14))

    def place_trees(self) -> None:
        spots = []
        for i in range(-1, 42):
            for j in range(3, 37):
                spots.append((i * 25 + self.rng.uniform(-11, 11), j * 23 + self.rng.uniform(-10, 10)))
        self.rng.shuffle(spots)
        pines = ["spires", "firs", "pair", "scots", "young", "sentinel", "giant", "spruce", "lone", "guard", "trio"]
        broad = ["round", "oak", "elm", "tall", "cedar", "larch", "thicket", "grove", "scots"]
        kinds = _Noise(self.rng, 260)
        for x, y in spots:
            wood = self.woods(x, y)
            shore = self.shore.distance((x, y), 34) < 34
            foot = any(limits[0] - 14 < x < limits[2] + 14 and -6 < y - piece.y < 26 for piece, _, limits in self.mountains)
            if not (wood > 0.57 or (wood > 0.36 and (foot or shore)) or self.rng.random() < 0.08):
                continue
            pine = kinds(x, y) + (0.22 if y < 0.45 * self.height else -0.05) + self.rng.uniform(-0.16, 0.16) > 0.5
            self.tree(x, y, self.rng.choice(pines if pine else broad))

    def tree(self, x: float, y: float, name: str) -> bool:
        kind = drawings()[name]["kind"]
        wide = drawings()[name]["wide"] * 1.62 * (0.76 + 0.42 * y / self.height) * self.rng.uniform(0.9, 1.1)
        piece = Piece(kind, name, round(x, 1), round(y, 1), round(wide, 1), self.rng.random() < 0.5)
        bounds = box(piece)
        if y > self.height + 26 or bounds[2] < 0 or bounds[0] > WIDTH or self.on_a_level(bounds):
            return False
        if any(self.road.distance(p, HALF + TREE_CLEAR + 4) < HALF + TREE_CLEAR + 4 for p in feet(piece)):
            return False
        ends = [(x, y), (bounds[0] + 3, y), (bounds[2] - 3, y)]
        if any(self.in_water(p, 5) for p in ends):
            return False
        shape = outline(piece)
        for bridge in self.bridges:
            if not _apart(bounds, _bounds([bridge.start, bridge.end]), 14):
                return False
        if any(limits[0] < x < limits[2] and limits[1] < y and _inside((x, y), form) for _, form, limits in self.mountains):
            return False
        hidden = {n for p, n in self.road.within(bounds) if _inside(p, shape)}
        if hidden:
            together = hidden | {n for n in self.covered if any(abs(n - m) < 14 for m in hidden)}
            if (max(together) - min(together) + 2) * STEP > MOST_HIDDEN - 12:
                return False
            ends = self.way.points[0], self.way.points[-1]
            if any(math.dist(self.drawn[n], end) < 60 for n in hidden for end in ends):
                return False
        for other, limits in self.small:
            if abs(other.x - x) < 0.36 * (other.width + wide) / 1.6 and abs(other.y - y) < 11:
                return False
        self.covered |= hidden
        self.small.append((piece, bounds))
        return True

    def low(self, kind: str, name: str, x: float, y: float, width: float, gap: float = 5.0) -> bool:
        """Rocks, reeds and heather: low things that keep off the road altogether."""
        piece = Piece(kind, name, round(x, 1), round(y, 1), round(width, 1), self.rng.random() < 0.5)
        bounds = box(piece)
        if bounds[3] > self.height + 40 or bounds[2] < 0 or bounds[0] > WIDTH or self.on_a_level(bounds):
            return False
        shape = outline(piece)
        if not self.clear_of_road(shape, gap):
            return False
        if any(not _apart(bounds, _bounds([bridge.start, bridge.end]), 14) for bridge in self.bridges):
            return False
        if kind != "reeds" and any(self.in_water(p, 4) for p in _edge(shape, 14)):
            return False
        flat = kind == "ground"
        for other, form, limits in self.mountains:
            if not _apart(bounds, limits) and any(_inside(p, form) for p in _edge(shape, 14)):
                return False
        for other, limits in self.small:
            if (other.kind == "ground") == flat and not _apart(bounds, limits, 3 if kind != "rock" else -6):
                return False
        self.small.append((piece, bounds))
        return True

    def place_rocks(self) -> None:
        for _ in range(420):
            x, y = self.rng.uniform(0, WIDTH), self.rng.uniform(90, self.height + 20)
            if self.heath(x, y) > 0.35 or self.shore.distance((x, y), 40) < 40:
                self.rock(x, y)

    def rock(self, x: float, y: float) -> bool:
        name = self.rng.choice(_names("rock"))
        grown = (0.8 + 0.4 * y / self.height) * self.rng.uniform(0.85, 1.15)
        return self.low("rock", name, x, y, drawings()[name]["wide"] * 1.6 * grown)

    def place_ground(self) -> None:
        shores = []
        for water in self.water:
            others = [w for w in self.water if w is not water]
            for k in range(1, len(water.shape) - 1):
                x, y = water.shape[k]
                if water.kind == "river":
                    x += self.rng.choice((-1, 1)) * (water.width(k) / 2 + 9)
                deep = [w for w in others if (_inside((x, y), w.shape) if w.kind == "lake" else self._in_river((x, y), w))]
                if 0 < x < WIDTH and 0 < y < self.height and not deep:
                    shores.append((x, y))
        for _ in range(90 if shores else 0):
            x, y = self.rng.choice(shores)
            name = self.rng.choice(_names("reeds"))
            if self.woods(x, y) < 0.55:
                self.low("reeds", name, x + self.rng.uniform(-6, 6), y + self.rng.uniform(3, 9),
                         drawings()[name]["wide"] * 1.35 * self.rng.uniform(0.8, 1.1))
        for _ in range(240):
            self.heather(self.rng.uniform(0, WIDTH), self.rng.uniform(60, self.height + 20), 0.5)

    def heather(self, x: float, y: float, least: float) -> bool:
        if self.heath(x, y) < least:
            return False
        name = self.rng.choice(_names("ground"))
        return self.low("ground", name, x, y, drawings()[name]["wide"] * self.rng.uniform(1.1, 1.5), gap=3)

    def fill(self) -> None:
        """Nowhere on the page is left as bare paper."""
        for _ in range(12):
            bare = _empty_squares(self.layout(), self.height)
            if not bare:
                return
            for x0, y0 in bare:
                for _ in range(40):
                    x = self.rng.uniform(max(10, x0 + 15), min(WIDTH - 10, x0 + EMPTY_SQUARE - 15))
                    y = self.rng.uniform(y0 + 35, min(self.height - 6, y0 + EMPTY_SQUARE - 10))
                    draw = self.rng.random()
                    if draw < 0.5 and self.tree(x, y, self.rng.choice(["pair", "oak", "firs", "spires", "scots", "round", "young"])):
                        break
                    if draw >= 0.5 and (self.rock(x, y) if draw < 0.8 else self.heather(x, y, 0)):
                        break

    def islands(self) -> None:
        for water in list(self.water):
            if water.kind != "lake":
                continue
            x0, y0, x1, y1 = _bounds(water.shape)
            for name, least in (("wood-isle", 330), ("rock-isle", 190), ("tree-isle", 170), ("skerry", 120)):
                if x1 - x0 < least:
                    continue
                for _ in range(30):
                    piece = Piece("island", name, self.rng.uniform(x0, x1), self.rng.uniform(y0, y1),
                                  drawings()[name]["wide"] * 1.3)
                    low = [(piece.x + s * piece.width * 0.75, piece.y - part) for s in (-1, 0, 1) for part in (-12, 8, 26)]
                    bounds = box(piece)
                    if all(_inside(p, water.shape) for p in low) and self.clear_of_road(outline(piece), 4) \
                            and not self.on_a_level(bounds) \
                            and all(_apart(bounds, limits, 22) for other, limits in self.small if other.kind == "island"):
                        self.small.append((piece, bounds))
                        break

    def layout(self) -> Layout:
        def of(*kinds):
            return sorted((p for p, _ in self.small if p.kind in kinds), key=lambda p: (p.y, p.x))

        return Layout(self.water, self.bridges, sorted((m[0] for m in self.mountains), key=lambda p: (p.y, p.x)),
                      of("tree", "clump"), of("rock", "island"), of("ground", "reeds"), self.levels)


def _dotted(line: list[Point]) -> list[Point]:
    return [p[:2] for p in _every([(*p, 0.0) for p in line], STEP)]


def arrange(way: Road, seed: int, levels: list[float]) -> Layout:
    """The country round a road. The same road, seed and levels give the same land. Levels are metres run."""
    land = _Land(way, seed)
    land.place_levels(levels)
    land.place_water()
    land.islands()
    land.place_mountains()
    land.place_trees()
    land.place_rocks()
    land.place_ground()
    land.fill()
    return land.layout()


# ---------------------------------------------------------------- checking the rules


def _wet_road(drawn: list[Point], waters: list[Water], bridges: list[Bridge]) -> list[Point]:
    """Points of road that touch water with no bridge under them."""
    wet = []
    for p in drawn:
        for water in waters:
            if water.kind == "lake":
                touching = _inside(p, water.shape) or min(math.dist(p, q) for q in water.shape) < HALF
            else:
                touching = any(_to_line(p, a, b) < water.width(k) / 2 + HALF
                               for k, (a, b) in enumerate(zip(water.shape, water.shape[1:]))
                               if abs(a[0] - p[0]) < 50 and abs(a[1] - p[1]) < 50)
            if touching and not any(_to_line(p, b.start, b.end) < 5 for b in bridges):
                wet.append(p)
    return wet


def _empty_squares(layout: Layout, height: float) -> list[tuple[int, int]]:
    """Squares of 200 units, looked for every 25, that hold no piece's middle and hardly any water."""
    middles = []
    for piece in [*layout.standing(), *layout.ground]:
        x0, y0, x1, y1 = box(piece)
        middles.append(((x0 + x1) / 2, (y0 + y1) / 2))
    for water in layout.water:
        if water.kind == "lake":
            x0, y0, x1, y1 = _bounds(water.shape)
            middles += [(x, y) for x in range(int(x0), int(x1), 30) for y in range(int(y0), int(y1), 30)
                        if _inside((x, y), water.shape)]
        else:
            middles += water.shape
    side = int(EMPTY_SQUARE)
    return [(x, y) for x in range(0, int(WIDTH) - side + 1, 25) for y in range(0, int(height) - side + 1, 25)
            if not any(x <= a < x + side and y <= b < y + side for a, b in middles)]


def faults(way: Road, layout: Layout) -> list[str]:
    """Every rule that is broken, in words. Empty when all are kept."""
    found = []
    drawn = [point for line in way.lines for point in _dotted(line)]
    near = _Near(drawn)

    def gap(polygon: list[Point]) -> float:
        if any(_inside(p, polygon) for p, _ in near.within(_bounds(polygon))):
            return -HALF
        return min(near.distance(p, 60) for p in _edge(polygon, 6)) - HALF

    levels = [level.rock for level in layout.level_mountains]
    for piece in [*layout.mountains, *levels]:
        shape = outline(piece)
        if gap(shape) < MOUNTAIN_CLEAR - 0.5:
            found.append(f"mountain {piece.name} at {piece.x:.0f}, {piece.y:.0f} stands on or too near the road")
        for water in layout.water:
            points = water.shape if water.kind == "river" else _edge(water.shape, 12)
            if any(_inside(p, shape) for p in points) or (water.kind == "lake" and _inside(shape[0], water.shape)):
                found.append(f"mountain {piece.name} at {piece.x:.0f}, {piece.y:.0f} stands in water")
                break

    for piece in layout.trees:
        if min(near.distance(p, 60) for p in feet(piece)) - HALF < TREE_CLEAR - 0.5:
            found.append(f"tree {piece.name} at {piece.x:.0f}, {piece.y:.0f} has its foot too near the road")
        shape = outline(piece)
        hidden = sum(1 for p, _ in near.within(_bounds(shape)) if _inside(p, shape)) * STEP
        if hidden > MOST_HIDDEN:
            found.append(f"tree {piece.name} at {piece.x:.0f}, {piece.y:.0f} hides {hidden:.0f} units of road")

    for piece in [*layout.rocks, *layout.ground]:
        if gap(outline(piece)) < 0:
            found.append(f"{piece.kind} {piece.name} at {piece.x:.0f}, {piece.y:.0f} lies on the road")

    for bridge in layout.bridges:
        if math.dist(bridge.start, bridge.end) > LONGEST_BRIDGE:
            found.append("a bridge is too long")
        if max(near.distance(bridge.start, 60), near.distance(bridge.end, 60)) > 6:
            found.append("a bridge is off the road")
    wet = _wet_road(drawn, layout.water, layout.bridges)
    if wet:
        found.append(f"water meets the road with no bridge at {wet[0][0]:.0f}, {wet[0][1]:.0f}")

    found += [f"the square at {x}, {y} is empty" for x, y in _empty_squares(layout, way.height)]

    for level in layout.level_mountains:
        if any(True for _ in near.within(level.name_box)):
            found.append("a level's name lies on the road")
    order = [piece.y for piece in layout.standing()]
    if order != sorted(order):
        found.append("a nearer piece is drawn before a further one")
    return found


# ---------------------------------------------------------------- twenty made-up runs


def demo_routes() -> dict[str, list[Point]]:
    """Twenty shapes a run can have, in metres east and south. All are sums; none is a real place."""

    def curve(count: int, at) -> list[Point]:
        return [at(k / count) for k in range(count + 1)]

    def noisy(points: list[Point], metres: float, seed: int) -> list[Point]:
        rng = random.Random(seed)
        return [(x + rng.uniform(-metres, metres), y + rng.uniform(-metres, metres)) for x, y in points]

    def walk(*corners: Point) -> list[Point]:
        line = [corners[0]]
        for a, b in zip(corners, corners[1:]):
            parts = max(1, round(math.dist(a, b) / 10))
            line += [(a[0] + (b[0] - a[0]) * k / parts, a[1] + (b[1] - a[1]) * k / parts) for k in range(1, parts + 1)]
        return line

    def turn(t: float) -> float:
        return math.tau * t

    def ring(t: float) -> Point:
        far = 1 + 0.13 * math.sin(2 * turn(t) + 0.6) + 0.09 * math.sin(3 * turn(t) + 2) + 0.035 * math.sin(7 * turn(t))
        return 860 * far * math.sin(turn(t)), 610 * far * math.cos(turn(t))

    def track(t: float) -> Point:  # two straights of 84.39 m and two bends of 36.5 m radius: 398 m
        straight, bend = 84.39, math.pi * 36.5
        gone = t * (2 * straight + 2 * bend)
        if gone < straight:
            return gone, 73
        if gone < straight + bend:
            a = (gone - straight) / 36.5
            return straight + 36.5 * math.sin(a), 36.5 + 36.5 * math.cos(a)
        if gone < 2 * straight + bend:
            return straight - (gone - straight - bend), 0
        a = (gone - 2 * straight - bend) / 36.5
        return -36.5 * math.sin(a), 36.5 - 36.5 * math.cos(a)

    def hairpins() -> list[Point]:
        line, y, right = [], 0.0, True
        for leg in range(6):
            left, far = -300 + 34 * leg, 300 - 16 * leg
            ends = (left, far) if right else (far, left)
            line += [(ends[0] + (ends[1] - ends[0]) * k / 30, y - 26 * k / 30 + 9 * math.sin(k / 4 + leg)) for k in range(31)]
            y -= 26
            if leg < 5:
                way = 1 if right else -1
                line += [(ends[1] + way * 44 * math.sin(math.pi * k / 14), y - 44 + 44 * math.cos(math.pi * k / 14)) for k in range(1, 14)]
                y -= 88
            right = not right
        return line

    def crossing(t: float) -> Point:  # out along one side and home along the other, changing sides six times
        along = math.cos(turn(t)) + 0.1 * math.cos(3 * turn(t))
        return 1250 * along, 270 * math.sin(7 * turn(t)) + 260 * math.sin(2.2 * along)

    long_loop = curve(300, lambda t: (2400 * math.sin(turn(t)), 270 * math.cos(turn(t)) * (1 + 0.15 * math.sin(turn(t)))
                                      + 260 * math.sin(1.7 * math.sin(turn(t)) + 0.3)))
    out = curve(200, lambda t: (2600 * t, 330 * math.sin(4.6 * t) - 190 * math.sin(10 * t + 0.4)))
    stub = curve(100, lambda t: (900 * t, 170 * math.sin(3.4 * t) * t - 210 * t))
    blocks = walk((0, 0), (360, 0), (360, 240), (700, 240), (700, 0), (1060, 0), (1060, 480), (700, 480), (700, 720),
                  (240, 720), (240, 480), (0, 480), (0, 0))
    stem = curve(80, lambda t: (900 * t, 120 * math.sin(5 * t)))
    end = stem[-1]
    loop = curve(200, lambda t: (end[0] + 420 - 420 * math.cos(turn(t)), end[1] - 330 * math.sin(turn(t)) * (1 + 0.16 * math.sin(2 * turn(t)))))
    star = []
    for k, far in enumerate((560, 470, 600, 500, 540)):
        tip = (far * 1.25 * math.sin(turn(k / 5) + 0.3), -far * math.cos(turn(k / 5) + 0.3))
        bend = (tip[0] * 0.5 - tip[1] * 0.14, tip[1] * 0.5 + tip[0] * 0.14)
        star += walk((0, 0), bend, tip, bend, (0, 0))
    coast = curve(400, lambda t: (5200 * t, 620 * math.sin(3.6 * t + 0.3) + 120 * math.sin(17 * t) + 60 * math.sin(39 * t)))
    first = curve(120, lambda t: (330 * math.cos(turn(t)) - 330, 300 * math.sin(turn(t)) * (1 + 0.14 * math.cos(turn(t)))))
    second = curve(120, lambda t: (1330 - 360 * math.cos(turn(t)), -190 - 290 * math.sin(turn(t)) * (1 + 0.18 * math.cos(turn(t)))))
    street = walk((0, 0), (400, -20), (620, -170), (970, -190))
    tunnel = walk((0, 0), (330, 0), (330, 260), (0, 260), (0, 540), (420, 540)) + walk(  # 900 m with no signal between
        (1255, 200), (1560, 200), (1560, 500), (1255, 500), (1255, 760), (760, 760))

    circle = curve(500, ring)
    return {
        "ring": circle,
        "long thin loop": long_loop,
        "out and back": out + out[-2::-1],
        "figure of eight": curve(400, lambda t: (900 * math.sin(turn(t)), 560 * math.sin(2 * turn(t)) * (0.8 + 0.2 * math.sin(turn(t))))),
        "12 laps of a track": [track(k / 80 % 1) for k in range(80 * 12 + 1)],
        "1 km stub": stub,
        "straight 5 km canal": walk((0, 0), (4950, -700)),
        "canal with one bend": walk((0, 0), (2300, 260), (4300, -1100)),
        "city blocks": blocks,
        "hairpins up a hill": hairpins(),
        "spiral": curve(420, lambda t: ((900 - 700 * t) * math.cos(turn(2.1 * t)), (690 - 540 * t) * math.sin(turn(2.1 * t)))),
        "lollipop": stem + loop[1:] + stem[-2::-1],
        "star of five spurs": star,
        "coast path": coast,
        "two parks and a street": first + street[1:] + second[1:],
        "square of 200 m": walk((0, 0), (200, 0), (200, 200), (0, 200), (0, 0)),
        "crosses itself six times": curve(600, crossing),
        "ring with GPS noise": noisy(circle, 8, 1),
        "stub with GPS noise": noisy(stub, 8, 2),
        "city blocks and a tunnel": tunnel,
    }
