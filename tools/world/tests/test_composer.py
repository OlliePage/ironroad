"""Tests for `ironroad_world.composer` (world contract §6) and
`ironroad_world.app_model` (the current and revised app validators): W-COMP-
01..05 on composed vistas of the seed-124 fixture (the same forked/shortcut
region `test_generate.py` uses, chosen here for the same reason: it has a
fork, a rejoin and a shortcut, so the plan's named scenarios -- s = 0 of a
rejoin's outgoing leg, and the boss leg -- are both real points on it),
W-DET-03, and W-APP-01.

No `document.py` region-to-dict converter exists yet (Task 1's file; the
plan lists "region ⇄ dict" among its deliverables, but it was not
implemented) -- `_region_doc` below builds the minimal Appendix B subset
`app_model.validate_linear`/`validate_graph` need, directly from a `Region`,
scoped to this test file rather than reaching into another task's module.
"""

from __future__ import annotations

import dataclasses
import inspect
import math

from ironroad_world import app_model, contract
from ironroad_world import road as road_mod
from ironroad_world import stages as stages_mod
from ironroad_world.composer import (
    _APRON_MM,
    _build_road_array,
    _camera_position,
    _backward_walk,
    _evaluate_candidate,
    _forward_walk,
    _in_apron,
    _item_distance,
    _segment_hits_cylinder,
    _select_framing,
    _window_hi,
    compose,
    place_region,
)
from ironroad_world.terrain import TerrainField
from ironroad_world.generate import generate
from ironroad_world.graph import boss_id, entrance_id, incoming_legs, leg_by_id, node_by_id, outgoing_legs
from ironroad_world.rng import Streams, mm

LEVELS = (12, 9, 11, 8, 8, 5, 6, 4, 7, 3, 10, 22, 14, 6, 30)
_FIXED_SEED = 124


def _region():
    return generate(_FIXED_SEED, LEVELS, contract.PARAMS_DEFAULT)


# The seed-124 fixture's structure (frozen by `test_generate.py`):
#   entrance gull_strand -> ... -> ember_gate (fork, depth 6)
#     main:   ember_gate -> cinder_stall -> green_stones -> moss_well (rejoin, depth 9)
#     branch: ember_gate -> ember_hoard -> deep_hearth -> moss_well
#   moss_well -> deep_sign -> deep_stone -> the_anvil (boss, depth 12)
#   shortcut: wind_head -> peat_hearth (bypasses low_rise)
#
# Points exercised below cover: the entrance leg (s = 0 and mid-leg), a node
# with an outgoing shortcut, the rejoin's own outgoing leg at s = 0 (the
# plan's named scenario), the boss leg at s = 0 (the plan's other named
# scenario) and near the boss (boss apron in view), and a fork branch leg.
_POINTS = [
    ("gull_strand_wind_head", 0),
    ("gull_strand_wind_head", 40000),
    ("wind_head_low_rise", 0),
    ("moss_well_deep_sign", 0),
    ("deep_stone_the_anvil", 0),
    ("deep_stone_the_anvil", 125000),
    ("ember_gate_ember_hoard", 0),
]

_WEATHER = "overcast"
_LIGHT = "day"


def _compose(region, leg_id, s_mm):
    return compose(region, leg_id, s_mm, _WEATHER, _LIGHT, None, {})


# --------------------------------------------------------------------------
# W-COMP-01: framing never occludes the road within 15 000 mm ahead.
# --------------------------------------------------------------------------


def test_W_COMP_01_framing_never_occludes_the_road():
    region = _region()
    entrance = entrance_id(region)
    boss = boss_id(region)
    checked_any_framing = False
    for leg_id, s_mm in _POINTS:
        doc = _compose(region, leg_id, s_mm)
        leg = leg_by_id(region, leg_id)
        camera = _camera_position(leg, s_mm)
        fw_segs, _fw_nodes = _forward_walk(region, leg, s_mm, boss, 60_000)
        bw_segs, _bw_nodes = _backward_walk(region, leg, s_mm, entrance, 12_000)
        _road_arr, ahead_points = _build_road_array(fw_segs, bw_segs)
        for side in ("left", "right"):
            idx = doc["framing"][side]
            if idx is None:
                continue
            checked_any_framing = True
            prop = doc["props"][idx]
            for pt in ahead_points:
                occluded = _segment_hits_cylinder(
                    camera, pt, prop["x_mm"], prop["z_mm"], prop["footprint_mm"], prop["y_mm"], prop["height_mm"],
                )
                assert not occluded, f"{leg_id}@{s_mm} {side} framing prop occludes the road ahead"
    assert checked_any_framing, "no framing prop was ever selected across the fixture points -- test is vacuous"


# --------------------------------------------------------------------------
# W-COMP-02: no non-stage footprint obstructs the carriageway.
# --------------------------------------------------------------------------


def test_W_COMP_02_no_prop_obstructs_the_carriageway():
    region = _region()
    checked_any_prop = False
    for leg_id, s_mm in _POINTS:
        doc = _compose(region, leg_id, s_mm)
        for prop in doc["props"]:
            checked_any_prop = True
            assert abs(prop["u_mm"]) - prop["footprint_mm"] >= 1_200, prop
    assert checked_any_prop


# --------------------------------------------------------------------------
# W-COMP-03: no composer prop inside a stage radius or an apron.
# --------------------------------------------------------------------------


def _independent_in_apron(region, entrance: str, boss: str, x_mm: int, z_mm: int) -> bool:
    """An independent re-derivation of §6's two named aprons, straight from
    the contract text (not composer._in_apron): the entry apron is the
    12 000 mm strip behind leg 0's (the entrance's outgoing road leg) own
    `s = 0` along its start tangent, and the boss apron is the 12 000 mm
    strip past the boss's incoming road leg's own `s = L` along its end
    tangent, both `|u| <= 8 000` across -- a point-in-strip test against a
    prop's world XZ position, geometrically independent of whichever leg the
    prop itself was placed on.
    """
    for entry_leg in outgoing_legs(region, entrance, kind="road"):
        origin, x_axis, _y_axis, z_axis = road_mod.frame(entry_leg.samples, entry_leg.arc_table, 0)
        dx, dz = x_mm - origin[0], z_mm - origin[2]
        along = -(dx * z_axis[0] + dz * z_axis[2])
        lateral = dx * x_axis[0] + dz * x_axis[2]
        if 0 < along <= 12_000 and abs(lateral) <= 8_000:
            return True
    for boss_leg in incoming_legs(region, boss, kind="road"):
        origin, x_axis, _y_axis, z_axis = road_mod.frame(boss_leg.samples, boss_leg.arc_table, boss_leg.arc_mm)
        dx, dz = x_mm - origin[0], z_mm - origin[2]
        along = dx * z_axis[0] + dz * z_axis[2]
        lateral = dx * x_axis[0] + dz * x_axis[2]
        if 0 < along <= 12_000 and abs(lateral) <= 8_000:
            return True
    return False


def test_W_COMP_03_no_prop_inside_a_stage_radius_or_apron():
    region = _region()
    entrance = entrance_id(region)
    boss = boss_id(region)
    for leg_id, s_mm in _POINTS:
        doc = _compose(region, leg_id, s_mm)
        for prop in doc["props"]:
            for node in region.nodes:
                radius = (
                    contract.boss_by_id(region.boss["id"]).stage_radius_mm
                    if node.kind == "boss" else contract.STAGE_RADIUS_DEFAULT
                )
                dx = prop["x_mm"] - node.road[0]
                dz = prop["z_mm"] - node.road[2]
                assert math.hypot(dx, dz) > radius, (prop, node.id, radius)

            assert not _independent_in_apron(region, entrance, boss, prop["x_mm"], prop["z_mm"]), prop


def test_apron_rejection_does_not_reject_props_inside_the_leg():
    """Regression for the QA-3 finding: §6's aprons lie *behind* leg 0's own
    `s = 0` and *past* the boss's incoming leg's own `s = L` -- outside
    `[0, L]`, where no ordinary candidate's own `s` ever reaches (the first
    rejection test already confines it there). A candidate just forward of
    the entrance, or just before the boss, must survive placement: it is not
    inside either apron under the literal reading."""
    region = _region()
    entrance = entrance_id(region)
    boss = boss_id(region)
    cache = place_region(region)
    entry_leg = outgoing_legs(region, entrance, kind="road")[0]
    boss_leg = incoming_legs(region, boss, kind="road")[0]

    entry_candidates = [
        p for p in cache["props_by_leg"].get(entry_leg.id, [])
        if 0 < p["s_mm"] <= 12_000 and abs(p["u_mm"]) <= 8_000
    ]
    boss_candidates = [
        p for p in cache["props_by_leg"].get(boss_leg.id, [])
        if 0 < (boss_leg.arc_mm - p["s_mm"]) <= 12_000 and abs(p["u_mm"]) <= 8_000
    ]
    assert entry_candidates, "fixture has no candidate near the entrance's own s=0 -- test is vacuous"
    assert boss_candidates, "fixture has no candidate near the boss leg's own s=L -- test is vacuous"
    # Being present in the cache at all means they survived every §6.2
    # rejection test, the apron clause included.


# --------------------------------------------------------------------------
# W-COMP-04: exactly one focal; a selected station reports the same world
# position from every vista that selects it.
# --------------------------------------------------------------------------


def test_W_COMP_04_exactly_one_focal():
    region = _region()
    for leg_id, s_mm in _POINTS:
        doc = _compose(region, leg_id, s_mm)
        focal = doc["focal"]
        is_station = "station" in focal
        is_stage = "stage" in focal
        assert is_station != is_stage, focal


def test_W_COMP_04_stations_are_world_fixed_across_adjacent_s():
    region = _region()
    # Both points see leg 0's first station (k=1 at s=60000) as the vista's
    # focal (>=20000mm ahead of each, and nearer than the leg's own to-node).
    doc_a = _compose(region, "gull_strand_wind_head", 10_000)
    doc_b = _compose(region, "gull_strand_wind_head", 30_000)
    assert doc_a["focal"]["station"] == 1
    assert doc_b["focal"]["station"] == 1
    pos_a = (doc_a["focal"]["x_mm"], doc_a["focal"]["y_mm"], doc_a["focal"]["z_mm"])
    pos_b = (doc_b["focal"]["x_mm"], doc_b["focal"]["y_mm"], doc_b["focal"]["z_mm"])
    assert pos_a == pos_b


# --------------------------------------------------------------------------
# W-COMP-05: table-row props per band inside the window stay within budget.
# --------------------------------------------------------------------------


def test_W_COMP_05_row_prop_budget_per_band():
    region = _region()
    for leg_id, s_mm in _POINTS:
        doc = _compose(region, leg_id, s_mm)
        counts = {"near": 0, "mid": 0, "far": 0}
        for prop in doc["props"]:
            if prop["kind"] == "row":
                counts[prop["band"]] += 1
        assert counts["near"] <= contract.BUDGETS["near"], counts
        assert counts["mid"] <= contract.BUDGETS["mid"], counts
        assert counts["far"] <= contract.BUDGETS["far"], counts


def test_W_COMP_05_budget_is_enforced_even_when_the_window_holds_more():
    """Regression for the QA-3 finding: a vista's continuation path can visit
    more table-row props in a band than the budget allows (most sharply at a
    fork, where §6.1 follows both outgoing branches into one document); the
    composer must still emit no more than the budget per band. Forces a tiny
    budget so the drop path is exercised deterministically regardless of
    whether the fixture's own default-budget counts happen to be tight."""
    region = _region()
    original = dict(contract.BUDGETS)
    contract.BUDGETS["near"] = 3
    contract.BUDGETS["mid"] = 3
    contract.BUDGETS["far"] = 3
    try:
        for leg_id, s_mm in _POINTS:
            doc = _compose(region, leg_id, s_mm)
            counts = {"near": 0, "mid": 0, "far": 0}
            for prop in doc["props"]:
                if prop["kind"] == "row":
                    counts[prop["band"]] += 1
            assert counts["near"] <= 3, counts
            assert counts["mid"] <= 3, counts
            assert counts["far"] <= 3, counts
    finally:
        contract.BUDGETS.clear()
        contract.BUDGETS.update(original)


# --------------------------------------------------------------------------
# Regression: the far band's window reaches past `_AHEAD_MM` (QA-1).
# --------------------------------------------------------------------------


def test_far_band_props_beyond_the_ahead_window_are_not_truncated():
    """§2.6's far window is `[-12 000, +visibility_mm]` (up to 300 000 mm on
    clear weather), independent of the `road`/terrain array's fixed +60 000 mm
    reach. A far table-row prop whose continuation-path distance from the
    vista point is > 60 000 mm but still within `visibility_mm` must appear
    in `props`."""
    region = _region()
    boss = boss_id(region)
    cache = place_region(region)
    leg = next(l for l in region.legs if l.kind == "road")
    fw_segs, _nodes = _forward_walk(region, leg, 0, boss, 300_000)

    far_beyond_60k = None
    for leg2 in region.legs:
        if leg2.kind != "road":
            continue
        for item in cache["props_by_leg"].get(leg2.id, []):
            if item["kind"] != "row" or item["band"] != "far":
                continue
            dist = _item_distance(item, leg2, fw_segs, [])
            if dist is not None and dist > 60_000:
                far_beyond_60k = (leg2.id, item["s_mm"])
                break
        if far_beyond_60k:
            break
    assert far_beyond_60k is not None, "fixture has no far row prop past 60 000 mm -- test is vacuous"

    doc = compose(region, leg.id, 0, "clear", "day", None, {})
    target_leg, target_s = far_beyond_60k
    assert any(
        p["leg"] == target_leg and p["s_mm"] == target_s and p["band"] == "far" and p["kind"] == "row"
        for p in doc["props"]
    ), "far prop beyond +60 000 mm was dropped despite lying within the clear-weather visibility window"


# --------------------------------------------------------------------------
# W-DET-03: same inputs -> same bytes; adjacent s share world-fixed props;
# gear and idle_days are not inputs (not in `compose`'s signature at all).
# --------------------------------------------------------------------------


def test_W_DET_03_same_inputs_same_output():
    region = _region()
    a = _compose(region, "gull_strand_wind_head", 40_000)
    b = _compose(region, "gull_strand_wind_head", 40_000)
    assert a == b


def test_W_DET_03_adjacent_s_share_every_world_fixed_prop_both_windows_contain():
    region = _region()
    a = _compose(region, "gull_strand_wind_head", 40_000)
    b = _compose(region, "gull_strand_wind_head", 42_000)

    def key(p):
        return (p["leg"], p["kind"], p["class"], p["s_mm"], p["u_mm"])

    props_a = {key(p): p for p in a["props"]}
    props_b = {key(p): p for p in b["props"]}
    shared = set(props_a) & set(props_b)
    assert shared, "expected at least one prop shared between adjacent windows"
    for k in shared:
        assert props_a[k] == props_b[k]

    # Stations are always world-fixed regardless of window overlap.
    stations_a = [p for p in a["props"] if p["kind"] == "station"]
    stations_b = [p for p in b["props"] if p["kind"] == "station"]
    assert stations_a == stations_b


def test_W_DET_03_gear_and_idle_days_are_not_parameters_of_compose():
    sig = inspect.signature(compose)
    assert "gear" not in sig.parameters
    assert "idle_days" not in sig.parameters


# --------------------------------------------------------------------------
# W-APP-01: the linear golden region satisfies the current app validator's
# rules; a forked region satisfies the revised one (and not the old one, on
# exactly the axis the revision replaces -- duplicate/gapped leg indices,
# since two branch nodes can share a depth).
# --------------------------------------------------------------------------


def _region_doc(region) -> dict:
    """The minimal Appendix B subset `app_model`'s two validators read.
    Stands in for `document.py`'s not-yet-implemented region-to-dict
    converter (see module docstring)."""
    return {
        "nodes": [
            {"id": n.id, "kind": n.kind, "depth": n.depth, "position": {"x": n.position[0], "y": n.position[1]}}
            for n in region.nodes
        ],
        "legs": [{"id": l.id, "from": l.from_id, "to": l.to_id, "kind": l.kind} for l in region.legs],
        "content_size": region.content_size,
    }


def test_W_APP_01_linear_golden_passes_the_current_app_validator():
    params = dataclasses.replace(contract.PARAMS_DEFAULT, forks_max=0, shortcuts_max=0)
    region = generate(42, LEVELS, params)
    doc = _region_doc(region)
    failures = app_model.validate_linear(doc)
    assert failures == [], failures


def test_W_APP_01_forked_region_satisfies_the_revised_validator():
    region = _region()
    doc = _region_doc(region)
    failures = app_model.validate_graph(doc)
    assert failures == [], failures

    # The old linear validator specifically fails on this region, on the
    # axis §3.1 says the revision replaces (branch nodes share a depth with
    # main-path nodes, e.g. ember_hoard and cinder_stall both at depth 7).
    old_failures = app_model.validate_linear(doc)
    assert any("legIndex" in f for f in old_failures), old_failures


# --------------------------------------------------------------------------
# Regression (QA-4): value-level checks pinning §6.1/§6.2 formulas, stream
# draw order, array order/scale, terrain blending, stage sockets and the
# framing occlusion test directly, rather than only the aggregate W-COMP-0x
# invariants above (which a wrong formula, order or bound can still satisfy).
# --------------------------------------------------------------------------


def test_stretch_prop_and_station_formulas_match_contract_streams_directly():
    """Rebuilds every marker, framing-slot, table-row and focal-station
    candidate for one concrete stretch/leg (`gull_strand_wind_head`,
    `leg_ordinal = 0`, `j = 0`) straight from `rng.Streams` and the contract
    tables (§6.1, §6.2 steps 2-3), independently of `composer.py`'s own
    helpers, and asserts every candidate the composer actually kept matches
    byte-for-byte (`s_mm`, `u_mm`, `side`, `yaw_mdeg`, `asset`, `class`).
    Also asserts the rejection path is genuinely exercised on this stretch
    (some formula-derived candidates are *not* kept), so the check is not
    vacuously satisfied by every candidate surviving.
    """
    region = _region()
    leg = leg_by_id(region, "gull_strand_wind_head")
    assert leg.ordinal == 0, "fixture leg is no longer leg 0 -- pick another"
    cache = place_region(region)
    stretch = cache["stretches"][leg.id][0]
    assert stretch["biome_id"] == "shingle_coast", "fixture stretch 0's biome changed -- update this test's biome"
    biome = contract.biome_by_id("shingle_coast")
    streams = Streams(int(region.seed, 16))

    # --- markers (§6.1) ---
    expected_markers = {}
    for k in range(3):
        off = streams.draw("marker", -1500, 1500, 0, 0, k)
        asset_idx = streams.draw("marker_asset", 0, 2, 0, 0, k)
        yaw = streams.draw("marker_yaw", 0, 359, 0, 0, k)
        side_sign = 1 if (0 + k) % 2 == 0 else -1
        s_mm = 20_000 * 0 + 4_000 + 6_000 * k + off
        expected_markers[s_mm] = {
            "u_mm": side_sign * 1700, "side": 0 if side_sign > 0 else 1,
            "yaw_mdeg": yaw * 1000, "asset": biome.marker_assets[asset_idx],
        }
    kept_markers = stretch["markers"]
    assert kept_markers, "fixture stretch keeps no markers -- test is vacuous"
    assert len(kept_markers) < 3, "fixture keeps every marker candidate -- the rejection path is unexercised here"
    for m in kept_markers:
        exp = expected_markers.get(m["s_mm"])
        assert exp is not None, f"kept marker s_mm={m['s_mm']} matches no formula-derived candidate"
        assert (m["u_mm"], m["side"], m["yaw_mdeg"], m["asset"]) == (exp["u_mm"], exp["side"], exp["yaw_mdeg"], exp["asset"])

    # --- framing slots (§6.2 step 2) ---
    expected_slots = []
    for side_idx, side_sign in ((0, 1), (1, -1)):
        for i in range(3):
            asset_idx = streams.draw("frame_asset", 0, len(biome.framing) - 1, 0, 0, side_idx, i)
            asset = biome.framing[asset_idx]
            cls = asset.split("_", 1)[0]
            rho = contract.CLASS_MIN_FOOTPRINT_MM[cls]
            u_off = streams.draw("frame_u", 0, 2500, 0, 0, side_idx, i)
            yaw = streams.draw("frame_yaw", 0, 359, 0, 0, side_idx, i)
            u_abs = 1500 + rho + u_off
            s_mm = 20_000 * 0 + 5_000 + 6_000 * i
            expected_slots.append({
                "s_mm": s_mm, "u_mm": side_sign * u_abs, "side": side_idx,
                "yaw_mdeg": yaw * 1000, "class": cls, "asset": asset,
            })
    kept_slots = stretch["slots"]
    assert len(kept_slots) == len(expected_slots), "fixture no longer keeps every slot candidate -- update this test"
    for kept, exp in zip(kept_slots, expected_slots):
        assert (kept["s_mm"], kept["u_mm"], kept["side"], kept["yaw_mdeg"], kept["class"], kept["asset"]) == (
            exp["s_mm"], exp["u_mm"], exp["side"], exp["yaw_mdeg"], exp["class"], exp["asset"],
        )

    # --- table rows (§6.2 step 3) ---
    rows = biome.props_near + biome.props_mid + biome.props_far
    n_near = len(biome.props_near)
    n_mid = len(biome.props_mid)
    band_specs = {b.id: b for b in contract.BANDS}
    expected_rows = {}
    total_candidates = 0
    for r, (cls, per_100m) in enumerate(rows):
        band = "near" if r < n_near else ("mid" if r < n_near + n_mid else "far")
        bs = band_specs[band]
        n_hi = (per_100m * 20 * 1 + 50) // 100
        n_lo = (per_100m * 20 * 0 + 50) // 100
        n_j = n_hi - n_lo
        assets = contract.biome_assets(biome, cls)
        for i in range(n_j):
            total_candidates += 1
            s_off = streams.draw("prop_s", 0, 19_999, 0, 0, r, i)
            u_abs = streams.draw("prop_u", bs.u_lo_mm, bs.u_hi_mm, 0, 0, r, i)
            side = streams.draw("prop_side", 0, 1, 0, 0, r, i)
            yaw = streams.draw("prop_yaw", 0, 359, 0, 0, r, i)
            asset_idx = streams.draw("prop_asset", 0, len(assets) - 1, 0, 0, r, i)
            side_sign = 1 if side == 0 else -1
            expected_rows[(r, s_off)] = {
                "u_mm": side_sign * u_abs, "side": side, "yaw_mdeg": yaw * 1000,
                "class": cls, "asset": assets[asset_idx], "band": band,
            }
    kept_rows = stretch["rows"]
    assert kept_rows, "fixture stretch keeps no table rows -- test is vacuous"
    assert len(kept_rows) < total_candidates, "fixture keeps every row candidate -- the rejection path is unexercised here"
    for kept in kept_rows:
        s_off = kept["s_mm"] - 20_000 * 0
        exp = expected_rows.get((kept["row"], s_off))
        assert exp is not None, f"kept row {kept} matches no formula-derived candidate"
        assert (kept["u_mm"], kept["side"], kept["yaw_mdeg"], kept["class"], kept["asset"], kept["band"]) == (
            exp["u_mm"], exp["side"], exp["yaw_mdeg"], exp["class"], exp["asset"], exp["band"],
        )

    # --- focal stations (§6.1; stations are never rejected) ---
    focal_band_lo = {"tree": 1_200, "rock": 1_200, "ruin": 8_000, "structure": 8_000}
    stations_by_k = {s["k"]: s for s in cache["stations"][leg.id]}
    assert {1, 2} <= set(stations_by_k), "fixture no longer has stations k=1,2 on leg 0 -- update this test"
    for k in (1, 2):
        cls_idx = streams.draw("focal_class", 0, len(biome.focal) - 1, 0, k)
        cls = biome.focal[cls_idx]
        assets = contract.biome_assets(biome, cls)
        asset_idx = streams.draw("focal_asset", 0, len(assets) - 1, 0, k)
        side = streams.draw("focal_side", 0, 1, 0, k)
        rho = contract.CLASS_MIN_FOOTPRINT_MM[cls]
        band_lo = focal_band_lo[cls]
        off = streams.draw("focal_off", 0, 1500, 0, k)
        u_abs = max(band_lo, 1_200 + rho) + off
        yaw = streams.draw("focal_yaw", 0, 359, 0, k)
        station = stations_by_k[k]
        assert station["s_mm"] == 60_000 * k
        assert station["class"] == cls and station["asset"] == assets[asset_idx]
        assert station["side"] == side
        assert station["u_mm"] == (u_abs if side == 0 else -u_abs)
        assert station["yaw_mdeg"] == yaw * 1000


def test_terrain_entry_blends_across_a_band_boundary_per_contract_formula():
    """§6.2 step 1 / §6.4: leg `low_rise_peat_hearth`'s from-node (`low_rise`)
    sits exactly at a band-boundary depth, so stretch 0's unclamped midpoint
    (`10 000`, §6.2 step 1's literal `20 000·j + 10 000`) blends
    `shingle_coast` into `lowland_moor`. Recomputes the blend weight, the
    interpolated `amplitude_mm`/`base_mm`, the `blend` stream's biome choice
    and the *raw* (unblended) water numbers straight from the contract text,
    independently of `composer._terrain_numbers_at`/`_select_stretch_biome`,
    and checks them against the actual terrain array entry -- also pinning
    the QA-4 fix that both call sites share one, unclamped midpoint."""
    region = _region()
    leg = leg_by_id(region, "low_rise_peat_hearth")
    from_node = node_by_id(region, leg.from_id)
    boundary_depths = {b["from_depth"] for b in region.biome_bands[1:]}
    assert from_node.depth in boundary_depths, "fixture leg's from-node is no longer a boundary -- pick another"

    biome_a = contract.biome_by_id("shingle_coast")  # the band before the boundary
    biome_b = contract.biome_by_id("lowland_moor")   # the band after (also this leg's own band biome)
    midpoint = 10_000  # 20_000*0 + 10_000, unclamped
    d = midpoint - 0    # signed distance from the midpoint to the boundary node at this leg's s=0
    p = min(1000, max(0, ((d + 40_000) * 1000) // 80_000))
    expected_amplitude = biome_a.amplitude_mm + ((biome_b.amplitude_mm - biome_a.amplitude_mm) * p) // 1000
    expected_base = biome_a.base_mm + ((biome_b.base_mm - biome_a.base_mm) * p) // 1000

    streams = Streams(int(region.seed, 16))
    idx = streams.draw_weighted("blend", [1000 - p, p], leg.ordinal, 0)
    expected_biome_id = biome_b.id if idx == 1 else biome_a.id

    doc = compose(region, leg.id, 0, "overcast", "day", None, {})
    entry = next((e for e in doc["terrain"] if e["leg"] == leg.id and e["from_s_mm"] == 0), None)
    assert entry is not None, "stretch 0's terrain entry is missing -- the midpoint fix may have dropped it"
    assert entry["biome"] == expected_biome_id
    assert entry["amplitude_mm"] == expected_amplitude
    assert entry["base_mm"] == expected_base
    # Appendix C: water numbers are the raw, unblended ones of the leg's own
    # (band-owning) biome -- `biome_b` here, not the blended pair.
    assert entry["water_mm"] == biome_b.water_mm
    assert entry["water_side"] == biome_b.water_side


def test_road_array_plain_window_length_spacing_and_tangent_scale():
    """Appendix C's `road` array on a window that stays on a single leg:
    exactly 37 entries (`(60 000+12 000)/2 000 + 1`) at 2 000 mm spacing from
    `s-12 000` to `s+60 000`, each carrying the leg id, with `tx_e6`/`tz_e6`
    the horizontal unit tangent times 10^6 (`mm()`-rounded, §8.2)."""
    region = _region()
    leg = leg_by_id(region, "low_rise_peat_hearth")
    s_mm = 60_000
    assert 0 <= s_mm - 12_000 and s_mm + 60_000 <= leg.arc_mm, "fixture leg/point no longer stays on one leg"
    boss = boss_id(region)
    entrance = entrance_id(region)
    fw_segs, _ = _forward_walk(region, leg, s_mm, boss, 60_000)
    bw_segs, _ = _backward_walk(region, leg, s_mm, entrance, 12_000)
    arr, _ahead = _build_road_array(fw_segs, bw_segs)

    assert len(arr) == 37
    assert arr[0]["s_mm"] == s_mm - 12_000
    assert arr[-1]["s_mm"] == s_mm + 60_000
    for a, b in zip(arr, arr[1:]):
        assert b["s_mm"] - a["s_mm"] == 2_000
        assert a["leg"] == leg.id == b["leg"]

    mid = next(e for e in arr if e["s_mm"] == s_mm)
    _origin, _x_axis, _y_axis, z_axis = road_mod.frame(leg.samples, leg.arc_table, s_mm)
    assert mid["tx_e6"] == mm(z_axis[0] * 1_000_000)
    assert mid["tz_e6"] == mm(z_axis[2] * 1_000_000)


def test_road_array_orders_a_forks_branches_by_ascending_leg_ordinal():
    """§6.1: "past a fork the lower `leg_ordinal` branch's samples come
    first". Walks up to a real fork (`ember_gate`, both branches well past
    the fixture's own 60 000 mm window) and checks every distance step past
    it carries the lower-ordinal branch (`ember_gate_cinder_stall`) before
    the higher-ordinal one (`ember_gate_ember_hoard`)."""
    region = _region()
    leg = leg_by_id(region, "low_cairn_ember_gate")
    boss = boss_id(region)
    branch_main = leg_by_id(region, "ember_gate_cinder_stall")
    branch_alt = leg_by_id(region, "ember_gate_ember_hoard")
    assert branch_main.ordinal < branch_alt.ordinal, "fixture branch ordinals changed -- update this test"

    s_mm = leg.arc_mm - 2_000
    fw_segs, _ = _forward_walk(region, leg, s_mm, boss, 60_000)
    arr, _ahead = _build_road_array(fw_segs, [])
    paired = [e for e in arr if e["leg"] in (branch_main.id, branch_alt.id)]
    assert paired and len(paired) % 2 == 0, "fixture point does not reach the fork with both branches -- test is vacuous"
    for i in range(0, len(paired), 2):
        assert paired[i]["leg"] == branch_main.id
        assert paired[i + 1]["leg"] == branch_alt.id


def test_stage_sockets_match_the_stages_module_and_shortcut_gates_default_locked():
    """Appendix C's stage/`shortcut_stages` sockets are `stages.sockets_world`
    placed at `stages.stage_frame` (module docstring's resolved ambiguity:
    world position, local yaw scaled `x1000`) -- checked here at a waypoint
    node (`wind_head`, all-zero yaws) and independently at a campfire node
    (`peat_hearth`) whose `anvil`/`npc` sockets carry a non-zero yaw (90 deg),
    so the `x1000` scale is actually exercised. Also checks an unrecorded
    shortcut gate defaults to `"locked"` (module docstring's resolved
    ambiguity), not e.g. `"open"`."""
    region = _region()

    node = node_by_id(region, "wind_head")
    doc = compose(region, "wind_head_low_rise", 0, "overcast", "day", None, {})
    assert doc["stage"]["node"] == "wind_head"
    frame_origin, _x, _y, frame_z = stages_mod.stage_frame(region, node)
    expected_sockets = stages_mod.sockets_world(region, node, None)
    assert (doc["stage"]["frame"]["x_mm"], doc["stage"]["frame"]["y_mm"], doc["stage"]["frame"]["z_mm"]) == tuple(frame_origin)
    assert doc["stage"]["frame"]["tx_e6"] == mm(frame_z[0] * 1_000_000)
    assert doc["stage"]["frame"]["tz_e6"] == mm(frame_z[2] * 1_000_000)
    assert set(doc["stage"]["sockets"]) == set(expected_sockets)
    for name, sock in expected_sockets.items():
        got = doc["stage"]["sockets"][name]
        assert (got["x_mm"], got["y_mm"], got["z_mm"]) == (sock["x_mm"], sock["y_mm"], sock["z_mm"])
        assert got["yaw_mdeg"] == sock["yaw_deg"] * 1000

    assert doc["shortcut_stages"], "fixture point has no shortcut stage in view -- test is vacuous"
    for sc in doc["shortcut_stages"]:
        assert sc["state"] == "locked"

    campfire_node = node_by_id(region, "peat_hearth")
    campfire_doc = compose(region, "peat_hearth_sedge_cart", 0, "overcast", "day", None, {})
    assert campfire_doc["stage"]["node"] == "peat_hearth"
    expected_campfire_sockets = stages_mod.sockets_world(region, campfire_node, None)
    assert any(sock["yaw_deg"] != 0 for sock in expected_campfire_sockets.values()), \
        "fixture campfire node has no nonzero-yaw socket -- test would not exercise the x1000 scale"
    for name, sock in expected_campfire_sockets.items():
        got = campfire_doc["stage"]["sockets"][name]
        assert (got["x_mm"], got["y_mm"], got["z_mm"]) == (sock["x_mm"], sock["y_mm"], sock["z_mm"])
        assert got["yaw_mdeg"] == sock["yaw_deg"] * 1000


def test_window_hi_matches_the_band_windows_and_the_dawn_mist_special_case():
    """§2.6's near/mid window highs, and §2.5's "`mist` visibility reads
    60 000" special case, which applies only to the far band at dawn under
    mist -- not to mist alone, and not to dawn under other weather."""
    assert _window_hi("near", "overcast", "day") == 15_000
    assert _window_hi("mid", "overcast", "day") == 60_000
    assert _window_hi("far", "overcast", "day") == 300_000
    assert _window_hi("far", "mist", "day") == 90_000
    assert _window_hi("far", "mist", "dawn") == 60_000
    assert _window_hi("far", "clear", "dawn") == 300_000


def test_select_framing_skips_an_occluded_candidate_for_the_next_one():
    """W-COMP-01 / §6.1: framing is "the nearest ... prop ... that does not
    intersect" the camera-to-road-sample segment -- not simply the nearest.
    Hand-builds two same-side candidates where the nearer one is occluded by
    an ahead point directly behind it from the camera, and asserts the
    farther, unoccluded one is selected instead (not `null`, and not the
    occluded one)."""
    camera = (0, 0, -5_000)
    ahead_points = [(0, 0, 2_000)]
    near_occluded = {
        "kind": "row", "band": "near", "class": "tree", "u_mm": 500,
        "x_mm": 0, "z_mm": 1_000, "y_mm": 0, "footprint_mm": 1_000, "height_mm": 6_000,
    }
    far_clear = {
        "kind": "row", "band": "near", "class": "tree", "u_mm": 600,
        "x_mm": 5_000, "z_mm": 3_000, "y_mm": 0, "footprint_mm": 1_000, "height_mm": 6_000,
    }
    # Sanity, using the same occlusion primitive the composer itself uses:
    assert _segment_hits_cylinder(camera, ahead_points[0], near_occluded["x_mm"], near_occluded["z_mm"], near_occluded["footprint_mm"], near_occluded["y_mm"], near_occluded["height_mm"])
    assert not _segment_hits_cylinder(camera, ahead_points[0], far_clear["x_mm"], far_clear["z_mm"], far_clear["footprint_mm"], far_clear["y_mm"], far_clear["height_mm"])

    props_out = [near_occluded, far_clear]
    distances = [5_000, 9_000]
    result = _select_framing(props_out, distances, camera, ahead_points)
    assert result["left"] == 1, "the occluded nearer candidate should have been skipped in favour of the next one"


def test_props_array_preserves_sign_and_leg_ordinal_order_from_the_cache():
    """Appendix C: `props` is ordered by `(leg_ordinal, placement order)`, and
    every field is copied from the world-fixed cache verbatim (in particular
    `u_mm`'s sign, which distinguishes the two sides of the road). Checks
    `compose()`'s own `props` output against `place_region`'s cache directly
    for a multi-leg vista, rather than only the cache-level formulas above."""
    region = _region()
    cache = place_region(region)
    leg = leg_by_id(region, "wind_head_low_rise")
    doc = compose(region, leg.id, 0, "overcast", "day", None, {})
    assert doc["props"], "vista has no props -- test is vacuous"

    seen_ordinals = [leg_by_id(region, p["leg"]).ordinal for p in doc["props"]]
    assert seen_ordinals == sorted(seen_ordinals), "props are not grouped in ascending leg_ordinal order"
    assert len(set(seen_ordinals)) > 1, "vista touches only one leg -- test does not exercise cross-leg order"

    by_key = {}
    for source_leg_id, items in cache["props_by_leg"].items():
        for item in items:
            key = (source_leg_id, item["kind"], item.get("k"), item.get("stretch"), item["s_mm"], item["yaw_mdeg"], item["asset"])
            by_key[key] = item
    checked_any_negative_u = False
    for p in doc["props"]:
        key = (p["leg"], p["kind"], p.get("k"), p.get("stretch"), p["s_mm"], p["yaw_mdeg"], p["asset"])
        cached = by_key.get(key)
        assert cached is not None, f"prop {p} in compose() output matches no cached candidate"
        assert p["u_mm"] == cached["u_mm"], "u_mm sign/value was not preserved from the cache into the vista"
        if p["u_mm"] < 0:
            checked_any_negative_u = True
    assert checked_any_negative_u, "vista has no negative-u_mm prop -- a dropped sign would not be caught"


def test_camera_position_matches_the_contract_offset_formula():
    """The §1.4 camera (module docstring's resolved reading): `origin + 3 500
    along +Y − 5 000 along the leg's +Z tangent`."""
    region = _region()
    leg = leg_by_id(region, "gull_strand_wind_head")
    s_mm = 40_000
    origin, _x_axis, y_axis, z_axis = road_mod.frame(leg.samples, leg.arc_table, s_mm)
    expected = (
        origin[0] + 3_500 * y_axis[0] - 5_000 * z_axis[0],
        origin[1] + 3_500 * y_axis[1] - 5_000 * z_axis[1],
        origin[2] + 3_500 * y_axis[2] - 5_000 * z_axis[2],
    )
    assert _camera_position(leg, s_mm) == expected


def test_sky_visibility_mm_reflects_the_dawn_mist_special_case_in_the_document():
    """§2.5's "`mist` visibility reads 60 000" special case must reach the
    actual `sky.visibility_mm` field of a composed vista, not just the
    internal `_window_hi` helper checked above."""
    region = _region()
    leg = leg_by_id(region, "gull_strand_wind_head")
    doc_dawn_mist = compose(region, leg.id, 0, "mist", "dawn", None, {})
    doc_day_mist = compose(region, leg.id, 0, "mist", "day", None, {})
    assert doc_dawn_mist["sky"]["visibility_mm"] == 60_000
    assert doc_day_mist["sky"]["visibility_mm"] == 90_000  # mist's own §2.4 visibility, no special case


def test_apron_constant_and_in_apron_boundary():
    """`_APRON_MM` (§6: "12 000 mm along the end tangent") gates `_in_apron`
    directly: a point 5 000 mm behind the entrance leg's own `s = 0`, on its
    centreline, lies in the entry apron; a point 13 000 mm behind does not."""
    region = _region()
    assert _APRON_MM == 12_000
    entrance = entrance_id(region)
    entry_leg = outgoing_legs(region, entrance, kind="road")[0]
    origin, _x_axis, _y_axis, z_axis = road_mod.frame(entry_leg.samples, entry_leg.arc_table, 0)
    inside = (origin[0] - 5_000 * z_axis[0], origin[2] - 5_000 * z_axis[2])
    outside = (origin[0] - 13_000 * z_axis[0], origin[2] - 13_000 * z_axis[2])
    assert _in_apron(region, round(inside[0]), round(inside[1]))
    assert not _in_apron(region, round(outside[0]), round(outside[1]))


def test_evaluate_candidate_rejects_below_the_carriageway_and_creature_margins():
    """§6.2's rejection rule: `|u| - rho < 1 200` (the carriageway margin, all
    classes) and, additionally for `creature`, `|u| - rho < 3 000`. Hand-built
    candidates straddling each boundary, on a leg/`s` far from any node or
    other placed prop so no other rejection test can fire."""
    region = _region()
    leg = next(l for l in region.legs if l.kind == "road" and l.arc_mm > 100_000)
    terrain = TerrainField(region)
    streams = Streams(int(region.seed, 16))
    s_mm = leg.arc_mm // 2

    def cand(cls: str, u_abs: int, footprint: int):
        return {
            "s_mm": s_mm, "u_mm": u_abs, "class": cls, "footprint_mm": footprint,
            "height_mm": 1000, "band": "near",
        }

    assert _evaluate_candidate(region, leg, terrain, streams, cand("marker", 1299, 100), []) is None
    assert _evaluate_candidate(region, leg, terrain, streams, cand("marker", 1300, 100), []) is not None
    assert _evaluate_candidate(region, leg, terrain, streams, cand("creature", 3199, 200), []) is None
    assert _evaluate_candidate(region, leg, terrain, streams, cand("creature", 3200, 200), []) is not None
