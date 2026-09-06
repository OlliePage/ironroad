"""Composition of the journey view (world contract §6): `place_region`, the
whole region's world-fixed prop placement (§6.1 stations, §6.2 stretches),
computed once and cached on the `Region`; and `compose`, the vista document
(Appendix C) at one `(leg, s, weather, light, node_state, gates)`.

Composition order is contract (§6): legs in ascending `leg_ordinal`; within a
leg, its focal stations first, then stretches in ascending `j`; within a
stretch, markers, then framing slots, then table rows. `place_region` walks
every leg once, in that order, drawing every candidate's streams whether or
not it is kept (§6.2's rejection rule), and caches the kept candidates (with
their world position, computed once since every prop is world-fixed, §13.8);
`compose` then selects, by continuation-path distance and band window, from
that cache -- it never draws.

Resolved ambiguities/interpretations reported here rather than left silent
(none is stated outright by the contract; each is the most literal reading
consistent with everything else the contract says):

- **A leg's "band biome"** (used for stations and for a stretch with no
  nearby boundary, §6.1/§6.2 step 1) is the band owning its `from`-node's
  depth (§4.3 step 13's own ownership rule) for a road leg. For a *shortcut*
  -- never owned by a band, §4.3 step 13 only addresses road legs -- this
  uses the shortcut's `from`-node's band, the same choice `terrain.py` makes
  for a shortcut's (unblended) water numbers, for the same reason: it is the
  only single per-shortcut biome the contract's own conventions supply.
- **The apron rejection clause** (§6.2, "it lies in an apron (0 < Δs ≤ 12 000
  ... and |u| ≤ 8 000)") is read literally against §6's own definition of the
  two aprons: the entry apron is the 12 000 mm strip *behind* leg 0's (the
  entrance's own outgoing leg) `s = 0` along its start tangent, and the boss
  apron is the 12 000 mm strip *past* the boss's incoming leg's `s = L` along
  its end tangent -- both `|u| <= 8 000` across. This is a point-in-strip test
  against the candidate's world XZ centre, not an `s_mm` band on the
  candidate's own leg: a normal candidate's own `s` is already confined to
  `[0, L]` by the first rejection test, so no candidate can ever lie behind
  its own leg's `s = 0` or past its own leg's `s = L` -- this clause can only
  ever fire on a candidate belonging to a *different* leg whose world
  position happens to fall inside one of the two fixed strips (a tightly
  curving road near the entrance or the boss). It is therefore near-vacuous
  on most regions, which is consistent with §6.1 naming only these two named
  aprons and no others.
- **A stage socket's position is world millimetres, its yaw stays local**
  (Appendix C: "a socket's `yaw_mdeg` ... [is] relative to the stage frame,
  ... the renderer composes [it] with `tx_e6, tz_e6`"; the stage's own
  `frame` field is world, so the renderer needs the frame's own rotation to
  finish composing a *local* yaw -- but a *world* position needs no such
  further composition, and `stages.sockets_world`'s own name and docstring
  ("the world-millimetre socket positions the composer places props at")
  settle it). So `stage.sockets[...].x_mm/y_mm/z_mm` come from
  `stages.sockets_world`; `yaw_mdeg` is `1000 ×` the raw §5 table yaw,
  unrotated.
- **The vista's `camera` field** is always `"journey"` (the one world camera
  §1.4 defines); the boss encounter's different bake profile (§5, §13.11) is
  a character-sprite concern the composer does not decide.
- **A `gates` entry missing for a shortcut** defaults to `"locked"` (the safe
  reading: an unrecorded shortcut has certainly not been unlocked).
- **The framing occlusion test's geometry** (§6.1, §1.4): the contract states
  the rule ("does not intersect any segment from the camera to a road sample
  ahead") but not the intersection test itself. This implementation tests a
  candidate's footprint disc, extruded vertically from its ground anchor to
  `height_mm`, against each camera-to-sample line segment as a finite
  vertical cylinder: closest XZ approach of the segment to the disc's centre
  within its radius, and (at that approach) a `y` range overlapping the
  cylinder's height band.
- **The terrain array's `biome` field** (Appendix C) reports the stretch's
  own *selected* biome (post §6.2 step 1 blend, i.e. the prop-table biome),
  not the leg's nominal band biome -- the more informative of the two
  readings and the one that actually matches what is rendered there.
- **The far band's vista window** (§2.6: `[-12 000, +visibility]`, up to
  300 000 mm) is honoured by walking the continuation path far enough ahead
  to reach it when selecting stretch props, even though the `road` array,
  the terrain array and the stage/`ahead_points` selection stay walked to
  `_AHEAD_MM` (+60 000 mm) exactly as Appendix C and §6.1 fix them.
- **W-COMP-05's per-band table-row budget** (§6.5: near ≤ 16, mid ≤ 40, far
  ≤ 80) is a stated composer guarantee, but §6.1's continuation path visits
  *both* branches of a fork inside one vista with no stated per-branch split,
  so a vista straddling a fork can otherwise collect more table-row props in
  one band than the budget allows. Resolved the most literal way that still
  keeps the guarantee true of every emitted document: table-row props over
  budget in a band are dropped, furthest continuation-path distance first,
  tied by descending `leg_ordinal` then descending placement order within the
  leg's cached prop list. This is reported as an ambiguity, not silently
  decided: the alternative reading -- budget the near/mid/far counts per
  branch rather than per document -- is equally defensible and would need a
  contract sentence to choose between them.
"""

from __future__ import annotations

import math

from . import contract
from . import road as road_mod
from .graph import (
    Leg,
    Node,
    Region,
    boss_id as graph_boss_id,
    entrance_id as graph_entrance_id,
    incoming_legs,
    leg_by_id,
    node_by_id,
    outgoing_legs,
)
from .rng import Streams, mm
from .stages import STAGES, sockets_at_frame, sockets_world, stage_frame
from .terrain import TerrainField

__all__ = ["place_region", "compose"]

_STRETCH_MM = 20_000
_APRON_MM = 12_000
_AHEAD_MM = 60_000
_BEHIND_MM = 12_000
_FOCAL_SEARCH_MM = 150_000
_STEP_MM = 2_000
_FRAMING_RANGE_MM = 15_000

# §6.1 focal station formula's `band_lo(class)`: "8 000 for ruin and
# structure, 1 200 for tree and rock" -- the only four classes any biome's
# Appendix E `focal` column ever names.
_FOCAL_BAND_LO_MM: dict[str, int] = {"tree": 1_200, "rock": 1_200, "ruin": 8_000, "structure": 8_000}


def _clampi(x: int, lo: int, hi: int) -> int:
    return lo if x < lo else hi if x > hi else x


def _band_for_depth(region: Region, depth: int) -> dict:
    bands = region.biome_bands
    for band in bands:
        if band["from_depth"] <= depth < band["to_depth"]:
            return band
    return bands[-1]


def _leg_owning_biome(region: Region, leg: Leg) -> contract.Biome:
    """A road leg's own band biome (§4.3 step 13); a shortcut's `from`-node's
    band biome (see module docstring)."""
    from_node = node_by_id(region, leg.from_id)
    return contract.biome_by_id(_band_for_depth(region, from_node.depth)["biome"])


def _boundary_map(region: Region) -> dict[int, tuple[contract.Biome, contract.Biome]]:
    bands = region.biome_bands
    result: dict[int, tuple[contract.Biome, contract.Biome]] = {}
    for m in range(1, len(bands)):
        depth = bands[m]["from_depth"]
        result[depth] = (contract.biome_by_id(bands[m - 1]["biome"]), contract.biome_by_id(bands[m]["biome"]))
    return result


def _nearest_boundary_for_s(region: Region, leg: Leg, s_mm: int):
    """§6.2 step 1 / §6.4's band-boundary lookup at an arbitrary `s_mm` on
    `leg` (a stretch midpoint for step 1, any point for the terrain array):
    `(d, biome_a, biome_b)` if a band-boundary node lies within 40 000 mm,
    else `None`. Mirrors `terrain.py`'s private `_blend_at`, kept independent
    (a small, documented duplication) rather than reaching into that class.
    """
    boundaries = _boundary_map(region)
    if not boundaries:
        return None
    from_node = node_by_id(region, leg.from_id)
    to_node = node_by_id(region, leg.to_id)
    candidates = []
    if to_node.depth in boundaries:
        candidates.append((s_mm - leg.arc_mm, boundaries[to_node.depth]))
    if from_node.depth in boundaries:
        candidates.append((s_mm - 0, boundaries[from_node.depth]))
    if not candidates:
        return None
    d, (biome_a, biome_b) = min(candidates, key=lambda c: abs(c[0]))
    if abs(d) > 40_000:
        return None
    return d, biome_a, biome_b


def _select_stretch_biome(region: Region, leg: Leg, j: int, streams: Streams) -> contract.Biome:
    """§6.2 step 1: the stretch's prop-table/framing biome."""
    # §6.2 step 1 applies to every leg alike, shortcuts included: the only
    # band-boundary nodes "along the road" of a shortcut are its own endpoints,
    # which _nearest_boundary_for_s already measures from.
    own = _leg_owning_biome(region, leg)
    midpoint = _stretch_midpoint(j)
    boundary = _nearest_boundary_for_s(region, leg, midpoint)
    if boundary is None:
        return own
    d, biome_a, biome_b = boundary
    p_b = _clampi(((d + 40_000) * 1000) // 80_000, 0, 1000)
    idx = streams.draw_weighted("blend", [1000 - p_b, p_b], leg.ordinal, j)
    return biome_b if idx == 1 else biome_a


def _terrain_numbers_at(region: Region, leg: Leg, s_mm: int):
    """§6.3/§6.4's `(amplitude_mm, base_mm, water_mm, water_side)` at `s_mm`
    on `leg`, unperturbed by noise (the terrain array reports the smooth
    numbers, not a sampled height) -- mirrors `terrain.TerrainField`'s own
    per-leg blending, kept independent (see `_nearest_boundary_for_s`).
    """
    if leg.kind == "shortcut":
        from_node = node_by_id(region, leg.from_id)
        to_node = node_by_id(region, leg.to_id)
        biome_from = contract.biome_by_id(_band_for_depth(region, from_node.depth)["biome"])
        biome_to = contract.biome_by_id(_band_for_depth(region, to_node.depth)["biome"])
        length = leg.arc_mm
        p = (s_mm * 1000) // length if length else 0
        amplitude = biome_from.amplitude_mm + ((biome_to.amplitude_mm - biome_from.amplitude_mm) * p) // 1000
        base = biome_from.base_mm + ((biome_to.base_mm - biome_from.base_mm) * p) // 1000
        return amplitude, base, biome_from.water_mm, biome_from.water_side
    biome = _leg_owning_biome(region, leg)
    boundary = _nearest_boundary_for_s(region, leg, s_mm)
    if boundary is not None:
        d, biome_a, biome_b = boundary
        p = _clampi(((d + 40_000) * 1000) // 80_000, 0, 1000)
        amplitude = biome_a.amplitude_mm + ((biome_b.amplitude_mm - biome_a.amplitude_mm) * p) // 1000
        base = biome_a.base_mm + ((biome_b.base_mm - biome_a.base_mm) * p) // 1000
    else:
        amplitude, base = biome.amplitude_mm, biome.base_mm
    return amplitude, base, biome.water_mm, biome.water_side


def _giving_leg(region: Region, node: Node) -> Leg | None:
    """§5's stage-frame leg for `node`, as a `Leg` (not just its frame):
    `None` for the entrance (no incoming road leg at all -- its own outgoing
    leg at `s = 0` gives its frame instead, which the caller must special
    -case since that leg has not been walked yet from behind). Mirrors
    `stages.stage_frame`'s node-selection logic (kept independent since that
    function returns a frame, not the leg itself, which the composer's
    backward walk needs to keep walking).
    """
    incoming_road = incoming_legs(region, node.id, kind="road")
    if not incoming_road:
        return None
    if len(incoming_road) >= 2:
        for leg in incoming_road:
            if node_by_id(region, leg.from_id).lane == 0:
                return leg
        return min(incoming_road, key=lambda l: l.ordinal)
    return incoming_road[0]


def _stretch_count(arc_mm: int) -> int:
    return max(1, (arc_mm + _STRETCH_MM - 1) // _STRETCH_MM)


def _stretch_midpoint(j: int) -> int:
    """§6.2 step 1 / Appendix C's stretch midpoint, `20 000·j + 10 000`,
    literal and unclamped even for a short last stretch (the same value both
    the biome blend at step 1 and the terrain array must use -- see module
    docstring; a midpoint past the leg's own `L` simply fails
    `_item_distance`'s own-leg test and the terrain entry is omitted, which is
    the contract's own literal consequence, not an invented rule)."""
    return _STRETCH_MM * j + _STRETCH_MM // 2


def _band_of(u_abs: int) -> str:
    if u_abs < 8_000:
        return "near"
    if u_abs < 40_000:
        return "mid"
    return "far"


def _framing_class(asset_id: str) -> str:
    return asset_id.split("_", 1)[0]


def _stage_radius(region: Region, node: Node) -> int:
    if node.kind == "boss":
        return contract.boss_by_id(region.boss["id"]).stage_radius_mm
    return contract.STAGE_RADIUS_DEFAULT


def _apron_membership(ref_leg: Leg, at_start: bool, x_mm: int, z_mm: int) -> bool:
    """Point-in-strip test for one of the two named aprons (§6, §6.2): the
    12 000 mm strip along `ref_leg`'s own tangent, behind its `s = 0` (the
    entry apron, `at_start=True`) or past its `s = L` (the boss apron,
    `at_start=False`), `|u| <= 8 000` across it.
    """
    s_ref = 0 if at_start else ref_leg.arc_mm
    origin, x_axis, _y_axis, z_axis = road_mod.frame(ref_leg.samples, ref_leg.arc_table, s_ref)
    sign = -1 if at_start else 1
    dx = x_mm - origin[0]
    dz = z_mm - origin[2]
    along = sign * (dx * z_axis[0] + dz * z_axis[2])
    lateral = dx * x_axis[0] + dz * x_axis[2]
    return 0 < along <= _APRON_MM and abs(lateral) <= 8_000


def _in_apron(region: Region, x_mm: int, z_mm: int) -> bool:
    """§6.2's apron rejection clause (see module docstring): the entry apron
    belongs to leg 0 (the entrance's own outgoing road leg), behind its
    `s = 0`; the boss apron belongs to the boss's incoming road leg(s), past
    its `s = L`. Tested against the candidate's world XZ centre, not its own
    leg's `s_mm`.
    """
    entrance = graph_entrance_id(region)
    boss = graph_boss_id(region)
    for entry_leg in outgoing_legs(region, entrance, kind="road"):
        if _apron_membership(entry_leg, True, x_mm, z_mm):
            return True
    for boss_leg in incoming_legs(region, boss, kind="road"):
        if _apron_membership(boss_leg, False, x_mm, z_mm):
            return True
    return False


def _world_xz(leg: Leg, s_mm: int, u_mm: int) -> tuple[int, int, int]:
    origin, x_axis, _y_axis, _z_axis = road_mod.frame(leg.samples, leg.arc_table, s_mm)
    x = origin[0] + u_mm * x_axis[0]
    z = origin[2] + u_mm * x_axis[2]
    return mm(x), origin[1], mm(z)


# --------------------------------------------------------------------------
# §6.2 rejection (the shared test every marker/slot/row candidate passes
# through). Draws are never taken here -- the caller always draws first,
# regardless of the outcome (§6.2's own "draws taken regardless").
# --------------------------------------------------------------------------


def _evaluate_candidate(region: Region, leg: Leg, terrain: TerrainField, streams: Streams, cand: dict, placed_so_far: list[dict]):
    s_mm = cand["s_mm"]
    if not (0 <= s_mm <= leg.arc_mm):
        return None
    u_abs = abs(cand["u_mm"])
    footprint = cand["footprint_mm"]
    if u_abs - footprint < 1_200:
        return None
    x_mm, y_road, z_mm = _world_xz(leg, s_mm, cand["u_mm"])
    for other in placed_so_far:
        dx = x_mm - other["x_mm"]
        dz = z_mm - other["z_mm"]
        if math.hypot(dx, dz) < footprint + other["footprint_mm"]:
            return None
    for node in region.nodes:
        radius = _stage_radius(region, node)
        dx = x_mm - node.road[0]
        dz = z_mm - node.road[2]
        if math.hypot(dx, dz) <= radius:
            return None
    if _in_apron(region, x_mm, z_mm):
        return None
    if cand["class"] == "creature" and u_abs - footprint < 3_000:
        return None
    y_mm = terrain.height(x_mm, z_mm, streams)
    cand["x_mm"] = x_mm
    cand["y_mm"] = y_mm
    cand["z_mm"] = z_mm
    cand["band"] = cand.get("band") or _band_of(u_abs)
    return cand


# --------------------------------------------------------------------------
# §6.1 focal stations.
# --------------------------------------------------------------------------


def _place_stations(region: Region, leg: Leg, biome: contract.Biome, streams: Streams, terrain: TerrainField) -> list[dict]:
    stations: list[dict] = []
    k = 1
    while True:
        s_k = 60_000 * k
        if s_k > leg.arc_mm - 20_000:
            break
        cls_idx = streams.draw("focal_class", 0, len(biome.focal) - 1, leg.ordinal, k)
        cls = biome.focal[cls_idx]
        assets = contract.biome_assets(biome, cls)
        asset_idx = streams.draw("focal_asset", 0, len(assets) - 1, leg.ordinal, k)
        asset = assets[asset_idx]
        side = streams.draw("focal_side", 0, 1, leg.ordinal, k)
        rho = contract.CLASS_MIN_FOOTPRINT_MM[cls]
        band_lo = _FOCAL_BAND_LO_MM[cls]
        off = streams.draw("focal_off", 0, 1500, leg.ordinal, k)
        u_abs = max(band_lo, 1_200 + rho) + off
        yaw = streams.draw("focal_yaw", 0, 359, leg.ordinal, k)
        u_mm = u_abs if side == 0 else -u_abs
        x_mm, y_mm_road, z_mm = _world_xz(leg, s_k, u_mm)
        y_mm = terrain.height(x_mm, z_mm, streams)
        stations.append({
            "kind": "station", "k": k, "class": cls, "asset": asset,
            "s_mm": s_k, "u_mm": u_mm, "side": side, "yaw_mdeg": yaw * 1000,
            "footprint_mm": rho, "height_mm": contract.CLASS_DEFAULT_HEIGHT_MM[cls],
            "x_mm": x_mm, "y_mm": y_mm, "z_mm": z_mm, "band": _band_of(u_abs),
        })
        k += 1
    return stations


# --------------------------------------------------------------------------
# §6.2 stretches: markers, framing slots, table rows, in that order.
# --------------------------------------------------------------------------


def _place_markers(leg: Leg, j: int, biome: contract.Biome, streams: Streams, terrain: TerrainField, region: Region, placed: list[dict]) -> list[dict]:
    kept = []
    for k in range(3):
        off = streams.draw("marker", -1500, 1500, leg.ordinal, j, k)
        asset_idx = streams.draw("marker_asset", 0, 2, leg.ordinal, j, k)
        yaw = streams.draw("marker_yaw", 0, 359, leg.ordinal, j, k)
        side_sign = 1 if (j + k) % 2 == 0 else -1
        s_mm = 20_000 * j + 4_000 + 6_000 * k + off
        cand = {
            "kind": "marker", "stretch": j, "class": "marker", "asset": biome.marker_assets[asset_idx],
            "s_mm": s_mm, "u_mm": side_sign * 1700, "side": 0 if side_sign > 0 else 1,
            "yaw_mdeg": yaw * 1000, "footprint_mm": contract.CLASS_MIN_FOOTPRINT_MM["marker"],
            "height_mm": contract.CLASS_DEFAULT_HEIGHT_MM["marker"], "band": "near",
        }
        result = _evaluate_candidate(region, leg, terrain, streams, cand, placed)
        if result is not None:
            kept.append(result)
            placed.append(result)
    return kept


def _place_slots(leg: Leg, j: int, biome: contract.Biome, streams: Streams, terrain: TerrainField, region: Region, placed: list[dict]) -> list[dict]:
    kept = []
    for side_idx, side_sign in ((0, 1), (1, -1)):
        for i in range(3):
            asset_idx = streams.draw("frame_asset", 0, len(biome.framing) - 1, leg.ordinal, j, side_idx, i)
            asset = biome.framing[asset_idx]
            cls = _framing_class(asset)
            rho = contract.CLASS_MIN_FOOTPRINT_MM[cls]
            u_off = streams.draw("frame_u", 0, 2500, leg.ordinal, j, side_idx, i)
            yaw = streams.draw("frame_yaw", 0, 359, leg.ordinal, j, side_idx, i)
            u_abs = 1500 + rho + u_off
            s_mm = 20_000 * j + 5_000 + 6_000 * i
            cand = {
                "kind": "slot", "stretch": j, "class": cls, "asset": asset,
                "s_mm": s_mm, "u_mm": side_sign * u_abs, "side": side_idx,
                "yaw_mdeg": yaw * 1000, "footprint_mm": rho,
                "height_mm": contract.CLASS_DEFAULT_HEIGHT_MM[cls], "band": "near",
            }
            result = _evaluate_candidate(region, leg, terrain, streams, cand, placed)
            if result is not None:
                kept.append(result)
                placed.append(result)
    return kept


def _place_rows(leg: Leg, j: int, biome: contract.Biome, streams: Streams, terrain: TerrainField, region: Region, placed: list[dict]) -> list[dict]:
    kept = []
    rows = biome.props_near + biome.props_mid + biome.props_far
    n_near = len(biome.props_near)
    n_mid = len(biome.props_mid)
    for r, (cls, per_100m) in enumerate(rows):
        band = "near" if r < n_near else ("mid" if r < n_near + n_mid else "far")
        band_spec = next(b for b in contract.BANDS if b.id == band)
        n_hi = (per_100m * 20 * (j + 1) + 50) // 100
        n_lo = (per_100m * 20 * j + 50) // 100
        n_j = n_hi - n_lo
        assets = contract.biome_assets(biome, cls)
        rho = contract.CLASS_MIN_FOOTPRINT_MM[cls]
        for i in range(n_j):
            s_off = streams.draw("prop_s", 0, 19_999, leg.ordinal, j, r, i)
            u_abs = streams.draw("prop_u", band_spec.u_lo_mm, band_spec.u_hi_mm, leg.ordinal, j, r, i)
            side = streams.draw("prop_side", 0, 1, leg.ordinal, j, r, i)
            yaw = streams.draw("prop_yaw", 0, 359, leg.ordinal, j, r, i)
            asset_idx = streams.draw("prop_asset", 0, len(assets) - 1, leg.ordinal, j, r, i)
            side_sign = 1 if side == 0 else -1
            cand = {
                "kind": "row", "stretch": j, "row": r, "class": cls, "asset": assets[asset_idx],
                "s_mm": 20_000 * j + s_off, "u_mm": side_sign * u_abs, "side": side,
                "yaw_mdeg": yaw * 1000, "footprint_mm": rho,
                "height_mm": contract.CLASS_DEFAULT_HEIGHT_MM[cls], "band": band,
            }
            result = _evaluate_candidate(region, leg, terrain, streams, cand, placed)
            if result is not None:
                kept.append(result)
                placed.append(result)
    return kept


def _place_leg(region: Region, leg: Leg, streams: Streams, terrain: TerrainField, cache: dict) -> None:
    biome_own = _leg_owning_biome(region, leg)
    stations = _place_stations(region, leg, biome_own, streams, terrain)
    cache["stations"][leg.id] = stations

    giving = None
    from_node = node_by_id(region, leg.from_id)
    if from_node.id != graph_entrance_id(region):
        giving = _giving_leg(region, from_node)

    leg_stretches: dict[int, dict] = {}
    leg_props: list[dict] = list(stations)
    n = _stretch_count(leg.arc_mm)
    for j in range(n):
        biome = _select_stretch_biome(region, leg, j, streams)

        base_placed: list[dict] = list(stations)
        if j > 0:
            prev = leg_stretches[j - 1]
            base_placed += prev["markers"] + prev["slots"] + prev["rows"]
        else:
            if giving is not None:
                g_n = _stretch_count(giving.arc_mm)
                g_last = cache["stretches"].get(giving.id, {}).get(g_n - 1)
                if g_last:
                    base_placed += g_last["markers"] + g_last["slots"] + g_last["rows"]
        if j == n - 1:
            for nxt in outgoing_legs(region, leg.to_id, kind="road"):
                if nxt.ordinal < leg.ordinal:
                    nxt_0 = cache["stretches"].get(nxt.id, {}).get(0)
                    if nxt_0:
                        base_placed += nxt_0["markers"] + nxt_0["slots"] + nxt_0["rows"]

        placed_so_far = list(base_placed)
        markers = _place_markers(leg, j, biome, streams, terrain, region, placed_so_far)
        slots = _place_slots(leg, j, biome, streams, terrain, region, placed_so_far)
        rows = _place_rows(leg, j, biome, streams, terrain, region, placed_so_far)

        leg_stretches[j] = {"markers": markers, "slots": slots, "rows": rows, "biome_id": biome.id}
        leg_props.extend(markers)
        leg_props.extend(slots)
        leg_props.extend(rows)

    cache["stretches"][leg.id] = leg_stretches
    cache["props_by_leg"][leg.id] = leg_props


def place_region(region: Region) -> dict:
    """§6.1/§6.2's whole-region placement, computed once and cached on
    `region` (a plain attribute -- `Region` is not `slots=True`). Every leg
    is walked in ascending `leg_ordinal`, focal stations then stretches, so a
    stretch's placed-set rule can look at an already-composed neighbour's
    kept props (§6.2's "no stretch ever tests a leg composed later").
    """
    cache = getattr(region, "_composer_cache", None)
    if cache is not None:
        return cache
    streams = Streams(int(region.seed, 16))
    terrain = TerrainField(region)
    cache = {"terrain": terrain, "stations": {}, "stretches": {}, "props_by_leg": {}}
    for leg in sorted(region.legs, key=lambda l: l.ordinal):
        _place_leg(region, leg, streams, terrain, cache)
    region._composer_cache = cache
    return cache


# --------------------------------------------------------------------------
# The continuation path (§6, §6.1's "the continuation path").
# --------------------------------------------------------------------------


class _Seg:
    __slots__ = ("leg", "lo", "hi", "dist_lo", "dist_hi", "kind", "first")

    def __init__(self, leg: Leg, lo: int, hi: int, dist_lo: int, dist_hi: int, kind: str, first: bool = False) -> None:
        self.leg = leg
        self.lo = lo
        self.hi = hi
        self.dist_lo = dist_lo
        self.dist_hi = dist_hi
        self.kind = kind  # "road" | "apron_end" (past the boss) | "apron_start" (behind the entrance)
        self.first = first


def _forward_walk(region: Region, leg: Leg, s_start: int, boss: str, max_dist: int):
    segments: list[_Seg] = []
    nodes: list[tuple[str, int]] = []

    def walk(cur_leg: Leg, s_from: int, dist_from: int, first: bool) -> None:
        length = cur_leg.arc_mm
        dist_to = dist_from + (length - s_from)
        segments.append(_Seg(cur_leg, s_from, length, dist_from, dist_to, "road", first))
        nodes.append((cur_leg.to_id, dist_to))
        if dist_to >= max_dist:
            return
        if cur_leg.to_id == boss:
            remaining = min(_APRON_MM, max_dist - dist_to)
            if remaining > 0:
                segments.append(_Seg(cur_leg, 0, remaining, dist_to, dist_to + remaining, "apron_end"))
            return
        for nxt in outgoing_legs(region, cur_leg.to_id, kind="road"):
            walk(nxt, 0, dist_to, False)

    walk(leg, s_start, 0, True)
    return segments, nodes


def _backward_walk(region: Region, leg: Leg, s_start: int, entrance: str, max_dist: int):
    segments: list[_Seg] = []
    nodes: list[tuple[str, int]] = []
    cur_leg = leg
    cur_hi = s_start
    dist_from = 0
    while dist_from < max_dist:
        span = min(cur_hi, max_dist - dist_from)
        lo = cur_hi - span
        segments.append(_Seg(cur_leg, lo, cur_hi, dist_from, dist_from + span, "road", dist_from == 0))
        dist_from += span
        if lo > 0:
            break
        nodes.append((cur_leg.from_id, dist_from))
        if cur_leg.from_id == entrance:
            remaining = min(_APRON_MM, max_dist - dist_from)
            if remaining > 0:
                segments.append(_Seg(cur_leg, 0, remaining, dist_from, dist_from + remaining, "apron_start"))
            break
        from_node = node_by_id(region, cur_leg.from_id)
        giving = _giving_leg(region, from_node)
        if giving is None:
            break
        cur_leg = giving
        cur_hi = giving.arc_mm
    return segments, nodes


def _apron_frame(leg: Leg, at_start: bool, delta_mm: int):
    s_ref = 0 if at_start else leg.arc_mm
    origin, x_axis, y_axis, z_axis = road_mod.frame(leg.samples, leg.arc_table, s_ref)
    sign = -1 if at_start else 1
    x = origin[0] + sign * delta_mm * z_axis[0]
    z = origin[2] + sign * delta_mm * z_axis[2]
    return (mm(x), origin[1], mm(z)), x_axis, y_axis, z_axis


def _resolve_forward(seg: _Seg, dist: int):
    if seg.kind == "road":
        s_mm = seg.lo + (dist - seg.dist_lo)
        origin, x_axis, y_axis, z_axis = road_mod.frame(seg.leg.samples, seg.leg.arc_table, s_mm)
        return seg.leg.id, s_mm, origin, z_axis
    delta = seg.lo + (dist - seg.dist_lo)
    origin, _x_axis, _y_axis, z_axis = _apron_frame(seg.leg, False, delta)
    return seg.leg.id, seg.leg.arc_mm + delta, origin, z_axis


def _resolve_backward(seg: _Seg, dist: int):
    if seg.kind == "road":
        s_mm = seg.hi - (dist - seg.dist_lo)
        origin, x_axis, y_axis, z_axis = road_mod.frame(seg.leg.samples, seg.leg.arc_table, s_mm)
        return seg.leg.id, s_mm, origin, z_axis
    delta = dist - seg.dist_lo
    origin, _x_axis, _y_axis, z_axis = _apron_frame(seg.leg, True, delta)
    return seg.leg.id, -delta, origin, z_axis


def _build_road_array(fw_segs: list[_Seg], bw_segs: list[_Seg]):
    """§6.1's `road` array: samples every 2 000 mm from `s - 12 000` to
    `s + 60 000`, ascending distance, the lower-`leg_ordinal` branch first
    past a fork. Also returns `ahead_points`, the `(x, y, z)` world points
    with `0 < distance <= 15 000` -- the framing occlusion test's targets.
    """
    entries = []
    ahead_points: list[tuple[int, int, int]] = []
    for d in range(-_BEHIND_MM, _AHEAD_MM + 1, _STEP_MM):
        if d < 0:
            b = -d
            matches = [seg for seg in bw_segs if seg.dist_lo < b <= seg.dist_hi]
            resolved = [(seg.leg, *_resolve_backward(seg, b)[1:]) for seg in matches]
        else:
            matches = [
                seg for seg in fw_segs
                if (seg.first and seg.dist_lo <= d <= seg.dist_hi) or (not seg.first and seg.dist_lo < d <= seg.dist_hi)
            ]
            resolved = [(seg.leg, *_resolve_forward(seg, d)[1:]) for seg in matches]
        resolved.sort(key=lambda r: r[0].ordinal)
        for leg, s_mm, origin, z_axis in resolved:
            entries.append({
                "leg": leg.id, "s_mm": s_mm,
                "x_mm": origin[0], "y_mm": origin[1], "z_mm": origin[2],
                "tx_e6": mm(z_axis[0] * 1_000_000), "tz_e6": mm(z_axis[2] * 1_000_000),
            })
            if 0 < d <= _FRAMING_RANGE_MM:
                ahead_points.append((origin[0], origin[1], origin[2]))
    return entries, ahead_points


def _item_distance(item: dict, leg: Leg, fw_segs: list[_Seg], bw_segs: list[_Seg]):
    s_p = item["s_mm"]
    for seg in fw_segs:
        if seg.kind == "road" and seg.leg.id == leg.id and seg.lo <= s_p <= seg.hi:
            return seg.dist_lo + (s_p - seg.lo)
    for seg in bw_segs:
        if seg.kind == "road" and seg.leg.id == leg.id and seg.lo <= s_p <= seg.hi:
            return -(seg.dist_lo + (seg.hi - s_p))
    return None


def _window_hi(band: str, weather_id: str, light: str) -> int:
    if band == "near":
        return 15_000
    if band == "mid":
        return 60_000
    state = next(s for s in contract.WEATHER_STATES if s.id == weather_id)
    if light == "dawn" and weather_id == "mist":
        return 60_000
    return state.visibility_mm


# --------------------------------------------------------------------------
# The focal landmark (§6.1).
# --------------------------------------------------------------------------


def _select_focal(region: Region, leg: Leg, s_mm: int, cache: dict, boss: str):
    immediate_next_dist = leg.arc_mm - s_mm
    fw_segs, _nodes = _forward_walk(region, leg, s_mm, boss, _FOCAL_SEARCH_MM)
    best = None  # (distance, leg_ordinal, k, station_dict)
    for seg in fw_segs:
        if seg.kind != "road":
            continue
        for station in cache["stations"].get(seg.leg.id, []):
            s_k = station["s_mm"]
            if not (seg.lo <= s_k <= seg.hi):
                continue
            dist = seg.dist_lo + (s_k - seg.lo)
            if dist < 20_000:
                continue
            key = (dist, seg.leg.ordinal, station["k"])
            if best is None or key < best[0]:
                best = (key, seg.leg, station)
    if best is not None and best[0][0] < immediate_next_dist:
        _key, station_leg, station = best
        return {
            "station": station["k"], "class": station["class"], "asset": station["asset"],
            "leg": station_leg.id, "s_mm": station["s_mm"], "u_mm": station["u_mm"],
            "footprint_mm": station["footprint_mm"], "height_mm": station["height_mm"],
            "x_mm": station["x_mm"], "y_mm": station["y_mm"], "z_mm": station["z_mm"],
            "yaw_mdeg": station["yaw_mdeg"],
        }
    return {"stage": leg.to_id}


# --------------------------------------------------------------------------
# Framing (§6.1) and its occlusion test (§1.4, W-COMP-01).
# --------------------------------------------------------------------------


def _segment_hits_cylinder(cam, target, cx: int, cz: int, radius: int, ground_y: int, height_mm: int) -> bool:
    ax, ay, az = cam
    bx, by, bz = target
    dx = bx - ax
    dz = bz - az
    fx = ax - cx
    fz = az - cz
    a = dx * dx + dz * dz
    b = 2 * (fx * dx + fz * dz)
    c = fx * fx + fz * fz - radius * radius
    if a == 0:
        if c > 0:
            return False
        t_lo, t_hi = 0.0, 1.0
    else:
        disc = b * b - 4 * a * c
        if disc < 0:
            return False
        sqrt_disc = math.sqrt(disc)
        t1 = (-b - sqrt_disc) / (2 * a)
        t2 = (-b + sqrt_disc) / (2 * a)
        t_lo, t_hi = max(0.0, min(t1, t2)), min(1.0, max(t1, t2))
        if t_lo > t_hi:
            return False
    y_lo = ay + (by - ay) * t_lo
    y_hi = ay + (by - ay) * t_hi
    seg_y_min, seg_y_max = min(y_lo, y_hi), max(y_lo, y_hi)
    cyl_lo, cyl_hi = ground_y, ground_y + height_mm
    return seg_y_max >= cyl_lo and seg_y_min <= cyl_hi


def _camera_position(leg: Leg, s_mm: int):
    origin, _x_axis, y_axis, z_axis = road_mod.frame(leg.samples, leg.arc_table, s_mm)
    return (
        origin[0] + 3500 * y_axis[0] - 5000 * z_axis[0],
        origin[1] + 3500 * y_axis[1] - 5000 * z_axis[1],
        origin[2] + 3500 * y_axis[2] - 5000 * z_axis[2],
    )


def _passes_occlusion(cand: dict, camera, ahead_points) -> bool:
    for pt in ahead_points:
        if _segment_hits_cylinder(camera, pt, cand["x_mm"], cand["z_mm"], cand["footprint_mm"], cand["y_mm"], cand["height_mm"]):
            return False
    return True


def _select_framing(props_out: list[dict], distances: list[int], camera, ahead_points):
    left_candidates = []
    right_candidates = []
    for idx, (prop, dist) in enumerate(zip(props_out, distances)):
        if prop["kind"] not in ("slot", "row"):
            continue
        if prop["band"] != "near":
            continue
        if prop["class"] not in ("tree", "rock"):
            continue
        if not (0 < dist <= _FRAMING_RANGE_MM):
            continue
        target = left_candidates if prop["u_mm"] > 0 else right_candidates
        target.append((dist, idx, prop))
    result = {"left": None, "right": None}
    for side, candidates in (("left", left_candidates), ("right", right_candidates)):
        candidates.sort(key=lambda c: c[0])
        for _dist, idx, prop in candidates:
            if _passes_occlusion(prop, camera, ahead_points):
                result[side] = idx
                break
    return result


# --------------------------------------------------------------------------
# The stage (§5, §6.1) and shortcut stages.
# --------------------------------------------------------------------------


def _format_stage_frame(frame_tuple) -> dict:
    origin, _x_axis, _y_axis, z_axis = frame_tuple
    return {
        "x_mm": origin[0], "y_mm": origin[1], "z_mm": origin[2],
        "tx_e6": mm(z_axis[0] * 1_000_000), "tz_e6": mm(z_axis[2] * 1_000_000),
    }


def _format_sockets(world_sockets: dict, stage_name: str) -> dict:
    local_yaw = {s.socket: s.yaw_deg for s in STAGES[stage_name]}
    return {
        name: {"x_mm": pos["x_mm"], "y_mm": pos["y_mm"], "z_mm": pos["z_mm"], "yaw_mdeg": local_yaw[name] * 1000}
        for name, pos in world_sockets.items()
    }


def _build_stage(region: Region, node_id: str, node_state) -> dict:
    node = node_by_id(region, node_id)
    stage_name = contract.node_kind_by_id(node.kind).stage
    frame_tuple = stage_frame(region, node)
    world_sockets = sockets_world(region, node, node_state)
    return {
        "node": node.id, "kind": node.kind,
        "frame": _format_stage_frame(frame_tuple),
        "sockets": _format_sockets(world_sockets, stage_name),
    }


def _build_shortcut_stages(region: Region, node_id: str, gates: dict) -> list[dict]:
    out = []
    for sc in outgoing_legs(region, node_id, kind="shortcut"):
        frame_tuple = road_mod.frame(sc.samples, sc.arc_table, 0)
        world_sockets = sockets_at_frame(frame_tuple, "stage_shortcut")
        out.append({
            "leg": sc.id,
            "state": gates.get(sc.id, "locked"),
            "frame": _format_stage_frame(frame_tuple),
            "sockets": _format_sockets(world_sockets, "stage_shortcut"),
        })
    return out


# --------------------------------------------------------------------------
# W-COMP-05's per-band table-row budget (see module docstring).
# --------------------------------------------------------------------------


def _apply_row_budget(props: list[dict], distances: list[int], meta: list[tuple[int, int]]):
    """Drop table-row props past each band's §6.5 budget: furthest
    continuation-path distance first, tied by descending `leg_ordinal` then
    descending placement order within the leg's cached prop list (see module
    docstring's resolved ambiguity). Markers, slots and stations are never
    counted or dropped (§2.6: bounded by construction). Order of the
    surviving props is otherwise unchanged.
    """
    to_drop: set[int] = set()
    for band, budget in contract.BUDGETS.items():
        idxs = [i for i, p in enumerate(props) if p["kind"] == "row" and p["band"] == band]
        if len(idxs) <= budget:
            continue
        idxs.sort(key=lambda i: (distances[i], meta[i][0], meta[i][1]), reverse=True)
        to_drop.update(idxs[: len(idxs) - budget])
    if not to_drop:
        return props, distances
    kept_props = [p for i, p in enumerate(props) if i not in to_drop]
    kept_distances = [d for i, d in enumerate(distances) if i not in to_drop]
    return kept_props, kept_distances


# --------------------------------------------------------------------------
# The public entry point.
# --------------------------------------------------------------------------


def compose(region: Region, leg_id: str, s_mm: int, weather: str, light: str, node_state=None, gates=None) -> dict:
    """`compose(region, leg_id, s_mm, weather, light, node_state, gates) ->
    vista document` (§6, Appendix C). A pure function of its arguments and
    `region`'s already-generated content: the only randomness it touches is
    `place_region`'s cache, computed once per region and never redrawn here
    (W-DET-03).
    """
    gates = gates or {}
    leg = leg_by_id(region, leg_id)
    if not (0 <= s_mm <= leg.arc_mm):
        raise ValueError(f"compose: s_mm={s_mm} outside [0, {leg.arc_mm}] for leg {leg_id!r}")

    cache = place_region(region)
    entrance = graph_entrance_id(region)
    boss = graph_boss_id(region)

    fw_segs, fw_nodes = _forward_walk(region, leg, s_mm, boss, _AHEAD_MM)
    bw_segs, bw_nodes = _backward_walk(region, leg, s_mm, entrance, _BEHIND_MM)

    # The far band's window (§2.6) can reach up to `visibility_mm` (300 000
    # mm), well past `_AHEAD_MM`; stretch-prop selection walks far enough to
    # honour it, while the road array, terrain array and stage selection stay
    # walked to exactly `_AHEAD_MM` per Appendix C / §6.1 (see module
    # docstring).
    far_hi = _window_hi("far", weather, light)
    prop_ahead_mm = max(_AHEAD_MM, far_hi)
    if prop_ahead_mm > _AHEAD_MM:
        fw_prop_segs, _fw_prop_nodes = _forward_walk(region, leg, s_mm, boss, prop_ahead_mm)
    else:
        fw_prop_segs = fw_segs

    road_arr, ahead_points = _build_road_array(fw_segs, bw_segs)

    touched_legs = {}
    for seg in fw_segs + bw_segs:
        if seg.kind == "road":
            touched_legs[seg.leg.id] = seg.leg
    ordered_legs = sorted(touched_legs.values(), key=lambda l: l.ordinal)

    prop_touched_legs = {}
    for seg in fw_prop_segs + bw_segs:
        if seg.kind == "road":
            prop_touched_legs[seg.leg.id] = seg.leg
    ordered_prop_legs = sorted(prop_touched_legs.values(), key=lambda l: l.ordinal)

    props_out: list[dict] = []
    distances: list[int] = []
    prop_meta: list[tuple[int, int]] = []
    for leg_obj in ordered_prop_legs:
        leg_props = cache["props_by_leg"].get(leg_obj.id, [])
        for placement_order, item in enumerate(leg_props):
            dist = _item_distance(item, leg_obj, fw_prop_segs, bw_segs)
            if dist is None:
                continue
            hi = _window_hi(item["band"], weather, light)
            if not (-_BEHIND_MM <= dist <= hi):
                continue
            entry = {
                "kind": item["kind"], "band": item["band"], "class": item["class"], "asset": item["asset"],
                "leg": leg_obj.id, "s_mm": item["s_mm"], "u_mm": item["u_mm"],
                "footprint_mm": item["footprint_mm"], "height_mm": item["height_mm"],
                "x_mm": item["x_mm"], "y_mm": item["y_mm"], "z_mm": item["z_mm"],
                "yaw_mdeg": item["yaw_mdeg"],
            }
            if "stretch" in item:
                entry["stretch"] = item["stretch"]
            if "k" in item:
                entry["k"] = item["k"]
            props_out.append(entry)
            distances.append(dist)
            prop_meta.append((leg_obj.ordinal, placement_order))

    props_out, distances = _apply_row_budget(props_out, distances, prop_meta)

    camera = _camera_position(leg, s_mm)
    framing = _select_framing(props_out, distances, camera, ahead_points)
    focal = _select_focal(region, leg, s_mm, cache, boss)

    stage_candidates = [(nid, d) for nid, d in fw_nodes if d <= _AHEAD_MM]
    stage_candidates += [(nid, -d) for nid, d in bw_nodes if d <= _BEHIND_MM]
    stage_node = None
    if stage_candidates:
        stage_node = min(stage_candidates, key=lambda item: (abs(item[1]), 0 if item[1] >= 0 else 1))[0]
    stage_doc = _build_stage(region, stage_node, node_state) if stage_node is not None else None
    shortcut_stages = _build_shortcut_stages(region, stage_node, gates) if stage_node is not None else []

    terrain_arr = []
    for leg_obj in ordered_legs:
        n = _stretch_count(leg_obj.arc_mm)
        for j in range(n):
            from_s = _STRETCH_MM * j
            midpoint = _stretch_midpoint(j)
            dist = _item_distance({"s_mm": midpoint}, leg_obj, fw_segs, bw_segs)
            if dist is None or not (-_BEHIND_MM <= dist <= _AHEAD_MM):
                continue
            amplitude, base, water_mm, water_side = _terrain_numbers_at(region, leg_obj, midpoint)
            # The terrain record names the BAND biome -- the one whose water
            # numbers it carries -- not the step-1 prop-table biome, so a
            # record is never self-contradictory across a band blend.
            biome_id = _leg_owning_biome(region, leg_obj).id
            terrain_arr.append({
                "from_s_mm": from_s, "leg": leg_obj.id, "biome": biome_id,
                "amplitude_mm": amplitude, "base_mm": base,
                "water_mm": water_mm, "water_side": water_side,
                "_dist": dist,
            })
    terrain_arr.sort(key=lambda e: e["_dist"])
    for e in terrain_arr:
        del e["_dist"]

    weather_state = next(s for s in contract.WEATHER_STATES if s.id == weather)
    visibility = 60_000 if (light == "dawn" and weather == "mist") else weather_state.visibility_mm

    return {
        "contract": region.contract, "generator": region.generator,
        "region": region.id, "leg": leg.id, "s_mm": s_mm,
        "weather": weather, "light": light, "camera": "journey",
        "node_state": node_state, "gates": dict(gates),
        "road": road_arr, "focal": focal, "framing": framing, "props": props_out,
        "stage": stage_doc, "shortcut_stages": shortcut_stages,
        "terrain": terrain_arr,
        "sky": {"light": light, "weather": weather, "visibility_mm": visibility},
    }
