"""Terrain (world contract §6.3, §6.4): the world-space height field, its
water rule, and the band-boundary/shortcut blending §6.4 defines.

`TerrainField(region)` indexes every leg's road samples (aprons included) once;
`height`/`is_water` then answer per-point queries against that index, calling
`noise.noise2` (§8.2) for the field's perturbation term.

Scope note (reported, not silently assumed): §6.4's 40 000 mm band-boundary
blend is resolved by looking only at the *current* road sample's own leg and
its two endpoint nodes -- if one of them is a band-boundary node, blending
uses that node's two adjacent bands. Given every road leg is at least
`leg_cost_min * metres_per_mp` = 96 m long by construction (Appendix A
defaults) and a band boundary can only fall at a node, a 40 000 mm blend zone
in practice never needs to look past the current leg's own endpoints; this
implementation does not walk further along the graph. Likewise, the contract
does not say which side's water numbers a shortcut's blended sample should
use (§6.4 blends `amplitude`/`base` explicitly but says nothing about
`water`/`water_side` on a shortcut) -- this uses the shortcut's `from`-node
band's water numbers, unblended, as the literal-but-arbitrary choice.
"""

from __future__ import annotations

import math

from . import contract
from .graph import Node, Region, boss_id, entrance_id, incoming_legs, node_by_id, outgoing_legs
from .noise import noise2
from .rng import mm

__all__ = ["TerrainField"]


def _clamp(x: float, lo: float, hi: float) -> float:
    return lo if x < lo else hi if x > hi else x


def _band_for_depth(region: Region, depth: int):
    bands = region.biome_bands
    last = bands[-1]
    if depth >= last["to_depth"]:
        return last
    for band in bands:
        if band["from_depth"] <= depth < band["to_depth"]:
            return band
    return last


def _biome_for_node(region: Region, node: Node) -> contract.Biome:
    return contract.biome_by_id(_band_for_depth(region, node.depth)["biome"])


def _biome_for_road_leg(region: Region, leg) -> contract.Biome:
    """A road leg's own band biome (§4.3 step 13: "band m owns the legs whose
    from-node depth d satisfies ..."), unblended.
    """
    from_node = node_by_id(region, leg.from_id)
    return contract.biome_by_id(_band_for_depth(region, from_node.depth)["biome"])


def _boundary_map(region: Region) -> dict[int, tuple[contract.Biome, contract.Biome]]:
    """`{boundary_depth: (biome_before, biome_after)}` for every internal cut
    between `region.biome_bands` entries (§6.4's "band boundary node").
    """
    bands = region.biome_bands
    boundaries: dict[int, tuple[contract.Biome, contract.Biome]] = {}
    for m in range(1, len(bands)):
        depth = bands[m]["from_depth"]
        boundaries[depth] = (
            contract.biome_by_id(bands[m - 1]["biome"]),
            contract.biome_by_id(bands[m]["biome"]),
        )
    return boundaries


class _Sample:
    __slots__ = ("x", "y", "z", "leg", "s_mm", "tx", "tz")

    def __init__(self, x: int, y: int, z: int, leg, s_mm: int, tx: float, tz: float) -> None:
        self.x = x
        self.y = y
        self.z = z
        self.leg = leg
        self.s_mm = s_mm
        self.tx = tx
        self.tz = tz


def _tangent_at(pts: list[tuple[int, int, int]], i: int) -> tuple[float, float]:
    if i < len(pts) - 1:
        a, b = pts[i], pts[i + 1]
    else:
        a, b = pts[i - 1], pts[i]
    dx = float(b[0] - a[0])
    dz = float(b[2] - a[2])
    length = math.sqrt(dx * dx + dz * dz)
    return (dx / length, dz / length) if length > 0 else (0.0, 1.0)


class TerrainField:
    """§6.3/§6.4's world-space field over one region's road samples, aprons
    included. Built once per region; `height`/`is_water` are per-point
    queries that additionally need a `Streams` instance (for `noise2`).
    """

    APRON_MM = 12_000
    APRON_STEP_MM = 2_000  # §6.1's own road-sampling step; reused here since
    # the contract fixes no separate apron-sampling granularity (reported).
    SHORTCUT_RADIUS_MM = 8_000

    def __init__(self, region: Region) -> None:
        self.region = region
        self._boundaries = _boundary_map(region)
        self._samples: list[_Sample] = []
        self._build()

    def _build(self) -> None:
        region = self.region
        for leg in region.legs:
            pts = [tuple(int(c) for c in p) for p in leg.samples]
            arc = [int(v) for v in leg.arc_table]
            for i, pt in enumerate(pts):
                tx, tz = _tangent_at(pts, i)
                self._samples.append(_Sample(pt[0], pt[1], pt[2], leg, arc[i], tx, tz))

        entrance = entrance_id(region)
        entrance_leg = next(l for l in outgoing_legs(region, entrance, kind="road"))
        self._add_apron(entrance_leg, at_start=True)

        boss = boss_id(region)
        boss_leg = next(l for l in incoming_legs(region, boss, kind="road"))
        self._add_apron(boss_leg, at_start=False)

    def _add_apron(self, leg, at_start: bool) -> None:
        pts = [tuple(int(c) for c in p) for p in leg.samples]
        arc = [int(v) for v in leg.arc_table]
        if at_start:
            tx, tz = _tangent_at(pts, 0)
            ox, oy, oz = pts[0]
            base_s = arc[0]
            sign = -1
        else:
            tx, tz = _tangent_at(pts, len(pts) - 1)
            ox, oy, oz = pts[-1]
            base_s = arc[-1]
            sign = 1

        dist = self.APRON_STEP_MM
        while dist <= self.APRON_MM:
            x = ox + sign * tx * dist
            z = oz + sign * tz * dist
            self._samples.append(_Sample(mm(x), oy, mm(z), leg, base_s + sign * dist, tx, tz))
            dist += self.APRON_STEP_MM

    def _nearest(self, x_mm: int, z_mm: int) -> tuple[_Sample, float]:
        best: _Sample | None = None
        best_d2: float | None = None
        shortcut_r2 = self.SHORTCUT_RADIUS_MM * self.SHORTCUT_RADIUS_MM
        for sample in self._samples:
            dx = sample.x - x_mm
            dz = sample.z - z_mm
            d2 = float(dx * dx + dz * dz)
            if sample.leg.kind == "shortcut" and d2 > shortcut_r2:
                continue
            if best_d2 is None or d2 < best_d2:
                best_d2 = d2
                best = sample
        if best is None:
            raise ValueError("TerrainField: no road sample within range (shortcut-only region?)")
        return best, math.sqrt(best_d2)

    def _blend_at(self, leg, s_mm: int):
        if not self._boundaries:
            return None
        from_node = node_by_id(self.region, leg.from_id)
        to_node = node_by_id(self.region, leg.to_id)
        candidates = []
        if to_node.depth in self._boundaries:
            candidates.append((s_mm - leg.arc_mm, self._boundaries[to_node.depth]))
        if from_node.depth in self._boundaries:
            candidates.append((s_mm - 0, self._boundaries[from_node.depth]))
        if not candidates:
            return None
        d, (biome_a, biome_b) = min(candidates, key=lambda c: abs(c[0]))
        if abs(d) > 40_000:
            return None
        p = int(_clamp(((d + 40_000) * 1000) // 80_000, 0, 1000))
        amplitude = biome_a.amplitude_mm + ((biome_b.amplitude_mm - biome_a.amplitude_mm) * p) // 1000
        base = biome_a.base_mm + ((biome_b.base_mm - biome_a.base_mm) * p) // 1000
        return amplitude, base

    def _shortcut_numbers(self, leg, s_mm: int):
        from_node = node_by_id(self.region, leg.from_id)
        to_node = node_by_id(self.region, leg.to_id)
        biome_from = _biome_for_node(self.region, from_node)
        biome_to = _biome_for_node(self.region, to_node)
        length = leg.arc_mm
        p = (s_mm * 1000) // length if length else 0
        amplitude = biome_from.amplitude_mm + ((biome_to.amplitude_mm - biome_from.amplitude_mm) * p) // 1000
        base = biome_from.base_mm + ((biome_to.base_mm - biome_from.base_mm) * p) // 1000
        return amplitude, base, biome_from.water_mm, biome_from.water_side

    def _numbers_at(self, sample: _Sample):
        leg = sample.leg
        if leg.kind == "shortcut":
            amplitude, base, water_mm, water_side = self._shortcut_numbers(leg, sample.s_mm)
            return amplitude, base, water_mm, water_side
        biome = _biome_for_road_leg(self.region, leg)
        blended = self._blend_at(leg, sample.s_mm)
        if blended is not None:
            amplitude, base = blended
        else:
            amplitude, base = biome.amplitude_mm, biome.base_mm
        return amplitude, base, biome.water_mm, biome.water_side

    def _evaluate(self, x_mm: int, z_mm: int, streams) -> tuple[int, bool]:
        """§6.3: `h(x, z) = y_s + base + A * (2 * noise2(x/18000, z/18000) -
        1) * ramp(d)`, `ramp(d) = clamp((d - 1200) / 2800, 0, 1)`; where the
        biome has a water height and `(x, z)` is on the water side, `h =
        max(h, y_s + water)` and such a point is water.
        """
        sample, d = self._nearest(x_mm, z_mm)
        amplitude, base, water_mm, water_side = self._numbers_at(sample)
        ramp = _clamp((d - 1200.0) / 2800.0, 0.0, 1.0)
        n = noise2(streams, x_mm / 18_000.0, z_mm / 18_000.0)
        h = float(sample.y) + base + amplitude * (2.0 * n - 1.0) * ramp

        is_water = False
        if water_mm is not None:
            u = (x_mm - sample.x) * sample.tz - (z_mm - sample.z) * sample.tx
            on_water_side = water_side == "both" or (water_side == "right" and u < 0)
            if on_water_side:
                water_h = float(sample.y) + water_mm
                if water_h >= h:
                    h = water_h
                    is_water = True
        return mm(h), is_water

    def height(self, x_mm: int, z_mm: int, streams) -> int:
        """`h(x, z)` (§6.3), quantised to millimetres."""
        h, _ = self._evaluate(x_mm, z_mm, streams)
        return h

    def is_water(self, x_mm: int, z_mm: int, streams) -> bool:
        """Whether `(x, z)` is water (§6.3: the water plane dominates the
        terrain height there). DEVIATION from the plan's literal
        `is_water(x, z)` signature: this needs `streams` too, because the
        contract's own rule ("h = max(h, y_s + water) and points at that
        height are water") is defined in terms of the noise-perturbed `h`,
        not from geometry alone -- for `shingle_coast` (amplitude 600, base
        -400, water -50) `base + amplitude = 200 > water`, so the noise term
        can push terrain above the water height and the two are not always
        distinguishable without evaluating it.
        """
        _, is_water = self._evaluate(x_mm, z_mm, streams)
        return is_water
