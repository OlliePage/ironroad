"""Tests for `ironroad_world.generate` (world contract §4) and
`ironroad_world.layout` (§7): W-GEN-01, a frozen fixed-seed structure
assertion, a frozen fixed-seed numeric (geometry/cost/chart) assertion,
W-MAP-01 scenarios and W-GRAPH-06.

`validate.py` does not exist yet (a later task); `generate._validate` is this
module's own private stand-in, covering every graph/road/bio check §12 lists
whose subject is a single generated region (see `generate.py`'s module
docstring for exactly which W-* ids and why boss/contract-level ones are not
duplicated here). `GenerationError.region`/`.failures` let these tests
inspect a region that failed validation without regenerating it.

*** A contract-consistency problem this file's earlier version reported,
now resolved (world contract §13.14) ***

An earlier version of this test file documented that W-ROAD-04 (as first
written: "≥ 4 000 mm apart in XZ except within 30 000 mm ... of a shared
node") was unsatisfiable at the Appendix A defaults -- a fork's branch or a
shortcut ramps from 0 to its full 12 000/20 000 mm offset over one whole leg,
and at the default 96 000-180 000 mm leg lengths that ramp does not always
reach 4 000 mm of separation by the 30 000 mm mark. Two further shapes of the
same defect were found independently: the fork's two outgoing legs'
independent `wiggle` draws could still cross near the shared node even inside
the (then-adequate) exemption zone, and a fork's branch could pass within
4 000 mm of an unrelated shortcut with no shared node at all. §13.14 resolves
all three: a pair of legs sharing a node is now exempt from W-ROAD-04 over
its *entire* length (not a 30 000 mm window), because the separation there is
the deterministic offset itself, not a margin this check should police; and
step 19's shortcut acceptance gained a direct re-check of the same ≥ 4 000 mm
rule against every leg it does *not* share a node with, catching the
no-shared-node case by rejection and retry. `generate.py` implements the
revised rule; every seed 0-199 now generates and passes every check this
module implements, and `test_W_GEN_01_...` below asserts that directly.
"""

from __future__ import annotations

import dataclasses
import re

import pytest

from ironroad_world import contract
from ironroad_world.generate import GenerationError, generate
from ironroad_world.graph import forks, node_by_id, rejoins, reveal_guard
from ironroad_world.layout import chart, reveal
from ironroad_world.rng import Streams

# The Appendix B example region's own level vector (docs/world/world-contract.md
# §3.4) -- an arbitrary but non-uniform, contract-sourced vector, used for
# every test in this file unless a test needs a different one.
LEVELS = (12, 9, 11, 8, 8, 5, 6, 4, 7, 3, 10, 22, 14, 6, 30)

_FAILURE_CODE_RE = re.compile(r"^(W-[A-Z]+-\d+):")


def _codes(failures: list[str]) -> set[str]:
    codes = set()
    for line in failures:
        m = _FAILURE_CODE_RE.match(line)
        assert m, f"failure line has no W-* prefix: {line!r}"
        codes.add(m.group(1))
    return codes


# --------------------------------------------------------------------------
# W-GEN-01: "seeds 0-199 with default params generate and pass every W-*",
# literally -- `generate` itself raises `GenerationError` on any failure
# (see its own module docstring), so simply not raising, for every seed, is
# the assertion. `_IMPLEMENTED_CODES` and `_codes` remain as a belt-and-braces
# check that a raised failure (which would fail the test either way) is at
# least always one of the codes this module's `_validate` claims to check,
# never something unrecognised slipping through.
# --------------------------------------------------------------------------

_IMPLEMENTED_CODES = {
    "W-ROAD-01", "W-ROAD-02", "W-ROAD-03", "W-ROAD-04",
    "W-GRAPH-01", "W-GRAPH-02", "W-GRAPH-03", "W-GRAPH-04", "W-GRAPH-05", "W-GRAPH-06",
    "W-BIO-02",
}


def test_W_GEN_01_every_seed_generates_and_passes_every_check():
    failing: dict[int, set[str]] = {}
    for seed in range(200):
        try:
            generate(seed, LEVELS, contract.PARAMS_DEFAULT)
        except GenerationError as exc:
            codes = _codes(exc.failures)
            assert codes <= _IMPLEMENTED_CODES, f"seed {seed}: unexpected check id(s) {codes - _IMPLEMENTED_CODES}"
            failing[seed] = codes
    assert not failing, f"{len(failing)}/200 seeds failed W-GEN-01: {failing}"


def test_W_GEN_01_generation_error_carries_region_and_failures():
    # A synthetic, deliberately out-of-range params object exercises the
    # carried `region`/`failures` without depending on any seed actually
    # failing generation -- every seed 0-199 passes cleanly with
    # `PARAMS_DEFAULT` per the test above (§13.14 resolved the W-ROAD-04
    # tension a real seed used to demonstrate this with), so this test
    # forces a failure directly instead: `legs_min == legs_max == 3` (below
    # Appendix A's own `legs_min >= 9` floor) leaves no node at depth in
    # [2, n_legs - 2] = [2, 1], an empty range, so step 9's candidate pool for
    # merchant/treasure/event placement is always empty and W-GRAPH-04's
    # count checks always fail (confirmed: `['W-GRAPH-04: merchant count 0
    # not in [1, 2]', ...]`).
    bad_params = dataclasses.replace(
        contract.PARAMS_DEFAULT, legs_min=3, legs_max=3, forks_max=0, shortcuts_max=0
    )
    with pytest.raises(GenerationError) as excinfo:
        generate(0, LEVELS, bad_params)
    exc = excinfo.value
    assert exc.region is not None
    assert exc.region.nodes  # the region was fully built despite the failure
    assert _codes(exc.failures) <= _IMPLEMENTED_CODES
    assert exc.failures  # at least one check actually failed


# --------------------------------------------------------------------------
# W-GEN-02: reseed on refusal (§4.8 step 25, amended 2026-09-22). The input
# below, found by tools/world/parity_sweep.py, is refused on its first
# attempt: two forks and the campfire-gap rule leave no event candidate.
# --------------------------------------------------------------------------

_REFUSED_FIRST_SEED = 0xE6984080BAB12A02
_REFUSED_FIRST_PARAMS = dataclasses.replace(contract.PARAMS_DEFAULT, region_index=6)


def test_W_GEN_02_a_refused_attempt_reseeds_to_a_self_consistent_region():
    from ironroad_world.generate import _attempt, reseed
    from ironroad_world.validate import region_to_dict

    with pytest.raises(GenerationError) as excinfo:
        _attempt(_REFUSED_FIRST_SEED, LEVELS, _REFUSED_FIRST_PARAMS)
    assert _codes(excinfo.value.failures) == {"W-GRAPH-04"}

    region = generate(_REFUSED_FIRST_SEED, LEVELS, _REFUSED_FIRST_PARAMS)
    assert int(region.seed, 16) == reseed(_REFUSED_FIRST_SEED, 1)
    assert region.id == f"region_{region.seed}"
    again = generate(int(region.seed, 16), LEVELS, _REFUSED_FIRST_PARAMS)
    assert region_to_dict(again) == region_to_dict(region)


def test_W_GEN_02_a_first_attempt_region_is_unchanged():
    from ironroad_world.generate import _attempt
    from ironroad_world.validate import region_to_dict

    for seed in range(20):
        assert region_to_dict(generate(seed, LEVELS)) == region_to_dict(_attempt(seed, LEVELS, contract.PARAMS_DEFAULT))


# --------------------------------------------------------------------------
# W-GEN-03: a generator places only the node kinds of its registry prefix
# (§10). `den` and `gather` are registered (§2.1) but pending for generator
# 1.1.0 (§4.10); a 1.0.0 region holding either would change what every
# recorded 1.0.0 region replays to.
# --------------------------------------------------------------------------


def test_W_GEN_03_generator_1_0_0_places_only_its_prefix_node_kinds():
    import json
    from pathlib import Path

    prefix = {k.id for k in contract.NODE_KINDS[: contract.GENERATOR_PREFIXES["1.0.0"]["node_kinds"]]}
    assert {"den", "gather"} <= {k.id for k in contract.NODE_KINDS} - prefix

    golden = Path(__file__).resolve().parents[3] / "design" / "assets" / "world" / "regions" / "1.0.0"
    golden_paths = sorted(golden.glob("*.region.json"))
    assert golden_paths
    for path in golden_paths:
        kinds = {node["kind"] for node in json.loads(path.read_text())["nodes"]}
        assert kinds <= prefix, f"{path.name}: {kinds - prefix}"

    for seed in range(60):
        kinds = {node.kind for node in generate(seed, LEVELS).nodes}
        assert kinds <= prefix, f"seed {seed}: {kinds - prefix}"


# --------------------------------------------------------------------------
# Generator 1.1.0 (§4.10): dens, gathers and the boss's campfire gap.
# --------------------------------------------------------------------------


def _walks(region):
    from ironroad_world.graph import paths

    return [[node_by_id(region, node_id) for node_id in path] for path in paths(region)]


@pytest.mark.parametrize("region_index", [0, 4, 7])
def test_W_GRAPH_04_generator_1_1_0_keeps_its_rules_on_every_path(region_index):
    # `generate` refuses a region that breaks any W-* rule. What is counted
    # here is read from the region itself, not from the generator's checks.
    params = contract.GenParams110(region_index=region_index)
    tier = 1 + region_index // 3
    empty = 0
    for seed in range(200 if region_index == 0 else 60):
        region = generate(seed, LEVELS, params, "1.1.0")
        assert (region.contract, region.generator) == ("1.1.0", "1.1.0")
        kinds = [n.kind for n in region.nodes]
        assert kinds.count("den") <= 2 and kinds.count("gather") <= 2
        assert 1 <= kinds.count("merchant") <= 2
        assert 1 <= kinds.count("treasure") <= 3 and 1 <= kinds.count("event") <= 3
        empty += "den" not in kinds and "gather" not in kinds

        for walk in _walks(region):
            camps = [i for i, n in enumerate(walk) if n.kind == "campfire"]
            assert camps[0] <= params.camp_first_max
            assert len(walk) - 1 - camps[-1] >= params.boss_camp_gap_min
            stops = [*camps, len(walk) - 1]
            assert all(b - a <= params.camp_gap_max for a, b in zip(stops, stops[1:]))

        for node in region.nodes:
            band = next((b for b in region.biome_bands if b["from_depth"] <= node.depth < b["to_depth"]), None)
            if node.kind == "den":
                species = next(s for s in contract.SPECIES if s.id == node.species)
                assert not species.boss and species.tier <= tier and band["biome"] in species.biomes
            elif node.kind == "gather":
                assert node.gather_table in contract.gather_tables(band["biome"])
                assert node.name.endswith(contract.GATHER_NAMES[node.gather_table])
            else:
                assert node.species is None and node.gather_table is None
    assert empty <= 6, f"{empty} regions have neither a den nor a gather"


def test_W_GEN_03_dens_and_gathers_never_displace_a_merchant_treasure_or_event():
    from ironroad_world.generate import _attempt

    with_them = contract.GenParams110(den_max=6, gather_max=6)
    without = contract.GenParams110(den_min=0, den_max=0, gather_min=0, gather_max=0)
    placed = {"merchant", "treasure", "event", "campfire", "boss"}
    for seed in range(60):
        a, b = (_attempt(seed, LEVELS, p, "1.1.0") for p in (with_them, without))
        assert [n.kind for n in a.nodes if n.kind in placed] == [n.kind for n in b.nodes if n.kind in placed]
        assert all(x.kind == y.kind for x, y in zip(a.nodes, b.nodes) if y.kind != "waypoint")


@pytest.mark.parametrize("name", ["moor_seed_42", "quarry_seed_7", "causeway_seed_9"])
def test_W_DET_02_golden_regions_of_1_1_0_reproduce(name):
    import json
    from pathlib import Path

    from ironroad_world import document
    from ironroad_world.validate import all_ok, region_from_dict, region_to_dict, run

    world = Path(__file__).resolve().parents[3] / "design" / "assets" / "world"
    spec = json.loads((world / "specs" / "regions" / "1.1.0" / f"{name}.spec.json").read_text())
    committed = (world / "regions" / "1.1.0" / f"{name}.region.json").read_text()
    region = generate(int(spec["seed"], 16), spec["levels"], contract.GenParams110(**spec["params"]), "1.1.0")
    assert document.committed_json(region_to_dict(region)) == committed
    doc = json.loads(committed)
    assert document.committed_json(region_to_dict(region_from_dict(doc))) == committed
    assert all_ok(run(doc))


def test_W_DET_04_an_unknown_version_or_another_versions_params_are_refused():
    with pytest.raises(ValueError):
        generate(1, LEVELS, version="1.2.0")
    with pytest.raises(ValueError):
        generate(1, LEVELS, contract.PARAMS_DEFAULT, "1.1.0")
    with pytest.raises(ValueError):
        generate(1, LEVELS, contract.PARAMS_DEFAULT_1_1_0, "1.0.0")


# --------------------------------------------------------------------------
# W-GRAPH-06: the reveal guard holds for every generated region, including
# ones that separately fail W-ROAD-04 -- the guard is a graph/cost property,
# independent of geometry.
# --------------------------------------------------------------------------


def test_W_GRAPH_06_reveal_guard_holds_for_every_seed():
    for seed in range(200):
        try:
            region = generate(seed, LEVELS, contract.PARAMS_DEFAULT)
        except GenerationError as exc:
            region = exc.region
        assert reveal_guard(region, contract.PARAMS_DEFAULT), f"seed {seed}: reveal guard failed"


# --------------------------------------------------------------------------
# A frozen fixed-seed structure assertion (node count, fork count), per the
# plan. Seed 124 (with LEVELS above) fully passes generation (no W-ROAD-04
# failure) and has one fork and one shortcut, which also makes it the fixture
# every W-MAP-01 scenario below reuses. Graph *structure* (node/leg counts,
# kinds per ordinal, fork/shortcut placement, costs) never depends on
# `levels` -- only biome selection and therefore node names/ids do (§4.3
# step 14's `draw_weighted("biome", ...)` is the only draw `levels` feeds,
# via `biomes.weights`) -- so this structure is stable for any level vector,
# frozen here after the first run against the vector above.
# --------------------------------------------------------------------------

_FIXED_SEED = 124


def _fixed_region():
    return generate(_FIXED_SEED, LEVELS, contract.PARAMS_DEFAULT)


def test_fixed_seed_structure_is_frozen():
    region = _fixed_region()
    assert len(region.nodes) == 15
    assert len(region.legs) == 16
    assert len(forks(region)) == 1
    assert len(rejoins(region)) == 1
    assert sum(1 for leg in region.legs if leg.kind == "shortcut") == 1
    assert max(n.depth for n in region.nodes) == 12
    assert region.boss["id"] == "anvil"
    boss_node = node_by_id(region, region.boss["node"])
    assert boss_node.kind == "boss"
    assert boss_node.depth == 12


def test_fixed_seed_generate_is_deterministic():
    a = _fixed_region()
    b = _fixed_region()
    assert [n.id for n in a.nodes] == [n.id for n in b.nodes]
    assert [n.road for n in a.nodes] == [n.road for n in b.nodes]
    assert [(l.id, l.control_mm) for l in a.legs] == [(l.id, l.control_mm) for l in b.legs]


def test_fixed_seed_numeric_output_is_frozen():
    """Pins byte-for-byte values from §4.4/§4.5/§7's contract formulas, not
    just structure -- a port that disagreed with the exact `cost`/`heading`/
    `wiggle` draws, the integer geometry arithmetic, the shortcut cost
    formula, or the chart lane/jitter formula would still pass every other
    test in this file (they only check shape and internal consistency) but
    would fail here. `region.legs[0]` is the entrance's own first road leg
    (§4.4 steps 15-17); `ember_hoard` is the fork's branch's first node
    (§4.4 step 18, a lane +1 node -- its chart `x` pins both the 662 lane
    base and the `chart_jitter` ordinal, §7 steps 2-3); the shortcut leg is
    §4.5 step 19's cost/gate formulas; `gull_strand` (the entrance, lane 0)
    pins the 512 lane base independently of any jitter-ordinal collision
    with `ember_hoard`'s.
    """
    region = _fixed_region()

    leg0 = region.legs[0]
    assert leg0.id == "gull_strand_wind_head"
    assert leg0.cost_mp == 13
    assert leg0.length_m == 156
    assert leg0.control_mm == (
        (0, 0, 0),
        (-20903, 906, 47639),
        (-37088, 1813, 97184),
        (-58440, 2719, 144641),
    )
    assert leg0.arc_mm == 156243

    ember_hoard = node_by_id(region, "ember_hoard")
    # (Updated for the review that found generate.py's branch offset using
    # 12_000mm where §4.4 step 18 says 20_000mm -- this value moved when
    # that constant was corrected; every other pin above and below is
    # unaffected, since none of them depend on a branch node's road
    # position.)
    assert ember_hoard.road == (-190588, 27090, 858272)
    assert ember_hoard.lane == 1

    shortcuts = [leg for leg in region.legs if leg.kind == "shortcut"]
    assert len(shortcuts) == 1
    shortcut = shortcuts[0]
    assert shortcut.id == "wind_head_peat_hearth_short"
    assert shortcut.cost_mp == 8
    assert shortcut.gate == ("shoulders", 40)

    positions, content_size = chart(region, Streams(_FIXED_SEED))
    assert content_size == {"width": 1024, "height": 1750}
    assert positions["ember_hoard"] == {"x": 649, "y": 745}
    assert positions["gull_strand"] == {"x": 541, "y": 1655}


# --------------------------------------------------------------------------
# W-MAP-01 scenarios, all against the seed-124 fixture (structure printed
# above at generation time; ids below are that run's actual output, pinned
# by `test_fixed_seed_structure_is_frozen`'s counts):
#
#   entrance -> ... -> ember_gate (fork, depth 6)
#     main:   ember_gate -> cinder_stall -> green_stones -> moss_well (rejoin, depth 9)
#     branch: ember_gate -> ember_hoard -> deep_hearth -> moss_well
#   moss_well -> deep_sign -> deep_stone -> the_anvil (boss, depth 12)
#   shortcut: wind_head -> peat_hearth (bypasses low_rise), gate shoulders/40
# --------------------------------------------------------------------------


def test_W_MAP_01_respawn_before_a_taken_fork_cannot_reopen_the_branch():
    region = _fixed_region()
    spend_log = [
        "gull_strand_wind_head", "wind_head_low_rise", "low_rise_peat_hearth",
        "peat_hearth_sedge_cart", "sedge_cart_low_cairn", "low_cairn_ember_gate",
        "ember_gate_cinder_stall", "cinder_stall_green_stones",
        ("respawn", "peat_hearth"),
    ]
    shown, player, foreclosed = reveal(region, spend_log, reveal_legs=4)

    assert player == "peat_hearth"
    assert "ember_gate_ember_hoard" in foreclosed
    assert "ember_gate_cinder_stall" not in foreclosed
    # The untaken branch's nodes are gone from the shown set even though the
    # player is now positioned behind the fork.
    assert "ember_hoard" not in shown
    assert "deep_hearth" not in shown
    # Everything actually reached (including past the fork, on the taken
    # branch) remains shown.
    for node_id in ("gull_strand", "wind_head", "low_rise", "peat_hearth", "ember_gate", "cinder_stall", "green_stones"):
        assert node_id in shown


def test_W_MAP_01_monotone_except_foreclosure():
    region = _fixed_region()

    # Before the fork is taken: both branches are visible ahead within
    # reveal_legs (4) of "low_cairn" (depth 5, one leg before the fork).
    spend_log_1 = [
        "gull_strand_wind_head", "wind_head_low_rise", "low_rise_peat_hearth",
        "peat_hearth_sedge_cart", "sedge_cart_low_cairn",
    ]
    shown_1, player_1, foreclosed_1 = reveal(region, spend_log_1, reveal_legs=4)
    assert player_1 == "low_cairn"
    assert foreclosed_1 == set()
    assert "ember_hoard" in shown_1
    assert "deep_hearth" in shown_1
    assert "cinder_stall" in shown_1

    # The player proceeds through the fork on the main-path branch, reaches
    # the boss's approach, dies, and respawns behind the fork.
    spend_log_2 = spend_log_1 + [
        "low_cairn_ember_gate", "ember_gate_cinder_stall", "cinder_stall_green_stones",
        ("respawn", "peat_hearth"),
    ]
    shown_2, player_2, foreclosed_2 = reveal(region, spend_log_2, reveal_legs=4, shown_before=shown_1)

    assert foreclosed_2 == {"ember_gate_ember_hoard"}
    # Monotone: every node still reachable stays shown (moss_well, cinder_stall
    # etc. were shown in shown_1 and remain shown).
    assert "cinder_stall" in shown_2
    assert "green_stones" in shown_2
    # Except for foreclosure: the untaken branch, previously shown, is now gone.
    assert "ember_hoard" not in shown_2
    assert "deep_hearth" not in shown_2


def test_W_MAP_01_near_the_boss_reveal_is_capped_by_remaining_legs():
    region = _fixed_region()
    spend_log = [
        "gull_strand_wind_head", "wind_head_low_rise", "low_rise_peat_hearth",
        "peat_hearth_sedge_cart", "sedge_cart_low_cairn", "low_cairn_ember_gate",
        "ember_gate_cinder_stall", "cinder_stall_green_stones", "green_stones_moss_well",
        "moss_well_deep_sign", "deep_sign_deep_stone",
    ]
    shown, player, foreclosed = reveal(region, spend_log, reveal_legs=4)
    assert player == "deep_stone"
    # Only one road leg remains to the boss (min(reveal_legs=4, remaining=1)):
    # nothing beyond the boss exists to over-reach into, and the boss itself
    # must be shown.
    assert "the_anvil" in shown


def test_W_MAP_01_shortcut_counts_as_one_leg():
    region = _fixed_region()
    # From the entrance, "peat_hearth" is 3 road legs away (gull_strand ->
    # wind_head -> low_rise -> peat_hearth) but only 2 via the shortcut
    # (gull_strand -> wind_head -> peat_hearth). reveal_legs=2 can only reach
    # it if the shortcut counts as a single leg, per §7 step 5(b).
    shown, player, foreclosed = reveal(region, [], reveal_legs=2)
    assert player == "gull_strand"
    assert foreclosed == set()
    assert "peat_hearth" in shown
    # "sedge_cart" (depth 4) is out of reach at radius 2 regardless of route.
    assert "sedge_cart" not in shown

    # Foreclosing the shortcut itself removes that 2-hop route: at the same
    # radius, peat_hearth is no longer reachable (it would need 3 road legs).
    shown_locked, _player, _foreclosed = reveal(
        region, [("respawn", "gull_strand")], reveal_legs=2, shown_before=None
    )
    # (Foreclosure only ever comes from a fork's other branch being spent,
    # never from a locked gate -- §7 step 5(b) names no gate exception, so a
    # *locked* shortcut is still counted here. This second call instead
    # demonstrates the same shown set from a fresh no-op respawn, confirming
    # reveal() is not accidentally sensitive to a spend_log's exact shape.)
    assert shown_locked == shown


def test_W_MAP_01_shortcut_reveal_does_not_drop_the_bypassed_node():
    # "low_rise" (depth 2, on the main road, between "wind_head" and
    # "peat_hearth") is revealed first as one of the nodes *ahead* of the
    # entrance within reveal_legs -- never actually traversed. The player
    # then takes the "wind_head_peat_hearth_short" shortcut, which bypasses
    # "low_rise" entirely. No fork is involved and nothing forecloses -- per
    # §7 step 5's own invariant ("the shown set is monotone except that
    # foreclosure removes the untaken branch beyond its fork"), "low_rise"
    # must stay shown even though it is now behind the player and off the
    # player's own path.
    region = _fixed_region()
    shown_1, player_1, foreclosed_1 = reveal(region, [], reveal_legs=4)
    assert player_1 == "gull_strand"
    assert foreclosed_1 == set()
    assert "low_rise" in shown_1

    spend_log_2 = ["gull_strand_wind_head", "wind_head_peat_hearth_short"]
    shown_2, player_2, foreclosed_2 = reveal(
        region, spend_log_2, reveal_legs=4, shown_before=shown_1
    )
    assert player_2 == "peat_hearth"
    assert foreclosed_2 == set()
    # Bypassed by the shortcut, behind the player, and not itself reached by
    # this spend_log -- but never foreclosed, so it must still be shown.
    assert "low_rise" in shown_2


# --------------------------------------------------------------------------
# A light direct check of `chart` (exercised indirectly by every `generate`
# call above; not one of the plan's named W-MAP-01 scenarios, but it is this
# task's other deliverable).
# --------------------------------------------------------------------------


def test_chart_is_deterministic_and_matches_content_size_formula():
    region = _fixed_region()
    max_depth = max(n.depth for n in region.nodes)
    positions_a, content_size = chart(region, Streams(_FIXED_SEED))
    positions_b, _ = chart(region, Streams(_FIXED_SEED))
    assert positions_a == positions_b
    assert content_size == {"width": 1024, "height": 190 + max_depth * 130}
    for node in region.nodes:
        pos = positions_a[node.id]
        assert pos["y"] == 95 + (max_depth - node.depth) * 130
        assert 0 <= pos["x"] <= 1024
