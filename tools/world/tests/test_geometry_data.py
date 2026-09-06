"""Task 2 conformance: the road sampler and frame (§1.3, §4.4), the region
graph (§3), biome/boss/weather selection (§4.3, §4.5, §4.6, §4.7), names and
ids (§9.2), node stages (§5, including W-STAGE-01 against the character
contract's sockets) and the terrain field's water rule (§6.3).

Synthetic regions here are built directly from `graph.Node`/`Leg`/`Region`
rather than through `generate.py` (Task 3, not yet written): each test
constructs exactly the small graph it needs and computes real road samples
via `road.samples`/`road.arc_table` so every geometric function under test
runs on genuine (if hand-picked) road data.
"""

from __future__ import annotations

import importlib.util
import math
import sys
from pathlib import Path

import pytest

from ironroad_world import biomes, bosses, contract, copy, graph, rng, road, stages, terrain, weather
from ironroad_world.contract import GenParams
from ironroad_world.noise import noise2

# --------------------------------------------------------------------------
# The character contract's package, imported by path (never through
# `ironroad_world`, which must not depend on it at runtime -- only this test
# does, per the plan).
# --------------------------------------------------------------------------

_TOOLS_CHARACTER = Path(__file__).resolve().parents[3] / "tools" / "character"


def _character_contract():
    if str(_TOOLS_CHARACTER) not in sys.path:
        sys.path.insert(0, str(_TOOLS_CHARACTER))
    import ironroad_character.contract as character_contract  # noqa: PLC0415

    return character_contract


# --------------------------------------------------------------------------
# Test doubles: a scripted/recording `Streams` stand-in so a test can assert
# exactly which weights/args a draw saw, and drive specific branches (e.g.
# the "candidates empty" early stop of `biomes.bands`) without depending on
# real SplitMix64 output landing on the right value.
# --------------------------------------------------------------------------


class _FakeStreams:
    def __init__(self, scripted: dict | None = None) -> None:
        self.scripted = scripted or {}
        self.calls: list[tuple] = []

    def draw(self, name, lo, hi, *ordinals):
        self.calls.append(("draw", name, ordinals, lo, hi))
        key = (name, ordinals)
        if key in self.scripted:
            v = self.scripted[key]
            assert lo <= v <= hi, f"scripted draw {key} = {v} outside [{lo}, {hi}]"
            return v
        return lo

    def draw_weighted(self, name, weights, *ordinals):
        self.calls.append(("draw_weighted", name, ordinals, list(weights)))
        key = (name, ordinals)
        if key in self.scripted:
            return self.scripted[key]
        return 0


# --------------------------------------------------------------------------
# Synthetic region builder.
# --------------------------------------------------------------------------


def _leg(ordinal, id_, from_id, to_id, control_mm, kind="road", cost_mp=10, length_m=100, gate=None):
    samples = road.samples(control_mm)
    arc = road.arc_table(samples)
    return graph.Leg(
        ordinal=ordinal, id=id_, from_id=from_id, to_id=to_id, kind=kind,
        cost_mp=cost_mp, length_m=length_m,
        control_mm=tuple(tuple(int(c) for c in p) for p in control_mm),
        gate=gate, samples=samples, arc_table=arc,
    )


def _straight_region():
    """n0 --(50000mm along +Z)--> n1(campfire) --(50000mm)--> n2(boss).
    Dead straight: every consecutive-sample tangent is (0, 0, 1), so the road
    frame is the identity rotation (X=+x, Y=+y, Z=+z) everywhere on it.
    """
    n0 = graph.Node(0, "n0", "waypoint", 0, 0, "N0", (0, 0, 0))
    n1 = graph.Node(1, "n1", "campfire", 1, 0, "N1", (0, 0, 50_000))
    n2 = graph.Node(2, "n2", "boss", 2, 0, "N2", (0, 0, 100_000))
    l0 = _leg(0, "n0_n1", "n0", "n1", [(0, 0, 0), (0, 0, 50_000)])
    l1 = _leg(1, "n1_n2", "n1", "n2", [(0, 0, 50_000), (0, 0, 100_000)])
    return graph.Region(
        contract="1.0.0", generator="hand", id="region_test", name="Test",
        seed="0" * 16, levels=None, params=None,
        biome_bands=[{"from_depth": 0, "to_depth": 2, "biome": "flooded_causeway"}],
        nodes=[n0, n1, n2], legs=[l0, l1],
        boss={"id": "anvil", "node": "n2"}, content_size={"width": 1024, "height": 300},
        music={"weight": 150, "drone": 150, "tempo": 150, "air": 150},
    )


def _forked_region():
    """Fork at n1 (-> n2 main, -> br branch), rejoining at n3, boss n4.

    depths: n0=0, n1=1, n2=2, br=2, n3=3, n4=4.
    leg_ordinal order: n0_n1(0), n1_n2(1), n2_n3(2), n3_n4(3), n1_br(4), br_n3(5).
    """
    n0 = graph.Node(0, "n0", "waypoint", 0, 0, "N0", (0, 0, 0))
    n1 = graph.Node(1, "n1", "waypoint", 1, 0, "N1", (0, 0, 10_000))
    n2 = graph.Node(2, "n2", "waypoint", 2, 0, "N2", (0, 0, 20_000))
    br = graph.Node(3, "br", "waypoint", 2, 1, "BR", (12_000, 0, 20_000))
    n3 = graph.Node(4, "n3", "waypoint", 3, 0, "N3", (0, 0, 30_000))
    n4 = graph.Node(5, "n4", "boss", 4, 0, "N4", (0, 0, 40_000))
    legs = [
        _leg(0, "n0_n1", "n0", "n1", [(0, 0, 0), (0, 0, 10_000)]),
        _leg(1, "n1_n2", "n1", "n2", [(0, 0, 10_000), (0, 0, 20_000)]),
        _leg(2, "n2_n3", "n2", "n3", [(0, 0, 20_000), (0, 0, 30_000)]),
        _leg(3, "n3_n4", "n3", "n4", [(0, 0, 30_000), (0, 0, 40_000)]),
        _leg(4, "n1_br", "n1", "br", [(0, 0, 10_000), (12_000, 0, 20_000)]),
        _leg(5, "br_n3", "br", "n3", [(12_000, 0, 20_000), (0, 0, 30_000)]),
    ]
    return graph.Region(
        contract="1.0.0", generator="hand", id="region_forked", name="Forked",
        seed="0" * 16, levels=None, params=None,
        biome_bands=[{"from_depth": 0, "to_depth": 4, "biome": "lowland_moor"}],
        nodes=[n0, n1, n2, br, n3, n4], legs=legs,
        boss={"id": "anvil", "node": "n4"}, content_size={"width": 1024, "height": 300},
        music={"weight": 150, "drone": 150, "tempo": 150, "air": 150},
    )


# --------------------------------------------------------------------------
# road.py
# --------------------------------------------------------------------------


def test_road_samples_two_point_leg_is_straight_chord():
    p0, p1 = (0, 0, 0), (10_000, 3_000, 40_000)
    samples = road.samples([p0, p1])
    assert samples.shape == (65, 3)
    assert tuple(samples[0]) == p0
    assert tuple(samples[-1]) == p1
    for i, row in enumerate(samples):
        w = i / 64
        expected = tuple(rng.mm(p0[c] + (p1[c] - p0[c]) * w) for c in range(3))
        assert tuple(int(v) for v in row) == expected


def test_road_samples_multi_segment_has_no_duplicate_joints():
    control = [(0, 0, 0), (1_712, 0, 40_000), (-2_130, 0, 80_000), (0, 0, 120_000)]
    samples = road.samples(control)
    # 3 segments * 65 samples each, minus 2 duplicated joints = 193.
    assert samples.shape == (193, 3)
    assert tuple(samples[0]) == control[0]
    assert tuple(samples[-1]) == control[-1]
    # No consecutive duplicate points (the very failure mode dropping the
    # joint avoids -- see road.samples's docstring).
    for i in range(1, len(samples)):
        assert tuple(samples[i]) != tuple(samples[i - 1])


def test_road_samples_multi_segment_pins_interior_barry_goldman_values():
    """Value pin on interior samples of a flat (y=0) multi-segment leg --
    the endpoint-only checks above can never catch an error in the phantom
    points (§1.3 step 2), the knot formula (step 2) or the recursion
    (step 3), because the recursion collapses to the control point at
    t = t_k regardless of how those are computed. These integers are what a
    Swift port must reproduce byte for byte (§8.5/W-DET-02).
    """
    control = [(0, 0, 0), (1_712, 0, 40_000), (-2_130, 0, 80_000), (0, 0, 120_000)]
    samples = road.samples(control)
    pinned = {i: tuple(int(v) for v in samples[i]) for i in (16, 32, 48, 64, 96, 128, 160, 192)}
    assert pinned == {
        16: (558, 0, 10_002),
        32: (1_202, 0, 20_005),
        48: (1_674, 0, 30_005),
        64: (1_712, 0, 40_000),
        96: (-235, 0, 60_001),
        128: (-2_130, 0, 80_000),
        160: (-1_438, 0, 99_996),
        192: (0, 0, 120_000),
    }


def test_road_samples_pins_a_graded_asymmetric_leg():
    """A leg with nonzero y (climbing) and asymmetric knot spacing -- so both
    the y coordinate and a non-symmetric §1.3 step 2 knot formula are
    exercised, not just the flat/symmetric case above.
    """
    control = [(0, 0, 0), (5_000, 2_000, 30_000), (15_000, 6_000, 70_000), (20_000, 8_000, 100_000)]
    samples = road.samples(control)
    assert tuple(int(v) for v in samples[32]) == (2_294, 917, 14_751)
    assert tuple(int(v) for v in samples[96]) == (10_000, 4_000, 50_000)
    assert tuple(int(v) for v in samples[160]) == (17_706, 7_083, 85_249)


def test_arc_table_monotone_and_matches_chord_sum():
    control = [(0, 0, 0), (1_712, 0, 40_000), (-2_130, 0, 80_000), (0, 0, 120_000)]
    samples = road.samples(control)
    arc = road.arc_table(samples)
    assert arc[0] == 0
    assert all(int(arc[i + 1]) >= int(arc[i]) for i in range(len(arc) - 1))
    total = 0
    for i in range(1, len(samples)):
        dx = int(samples[i][0]) - int(samples[i - 1][0])
        dy = int(samples[i][1]) - int(samples[i - 1][1])
        dz = int(samples[i][2]) - int(samples[i - 1][2])
        total += rng.mm(math.sqrt(float(dx * dx + dy * dy + dz * dz)))
    assert int(arc[-1]) == total


def test_arc_table_pins_the_vertical_chord_component():
    """The chord-sum check above recomputes `arc_table` with the identical
    formula on an all-flat (y=0) control set, so it can never catch a
    dropped `dy` term -- it is self-referential, and every generated leg
    climbs (§4.4 step 16 draws `climb` in [-g, g]), so this term is live in
    production. Pin against an independently reasoned value instead: the
    leg's 3-D chord is exactly 50 000mm (a 3-4-5 triangle scaled by 10 000),
    and `arc_mm` -- the sum of per-sample `mm()`-rounded chords -- comes out
    16mm short of that at 49 984 due to §1.3 step 5's per-chord rounding.
    Dropping the `dy * dy` term from the chord formula would instead give
    exactly 40 000 (the z-only distance), so this also catches that bug.
    """
    samples = road.samples([(0, 0, 0), (0, 30_000, 40_000)])
    arc = road.arc_table(samples)
    assert int(arc[-1]) == 49_984


def test_frame_orthonormal_on_a_grade():
    # A leg that climbs while turning: not axis-aligned, so this actually
    # exercises the general case rather than X=(1,0,0) by construction.
    control = [(0, 0, 0), (5_000, 2_000, 30_000), (15_000, 6_000, 70_000), (20_000, 8_000, 100_000)]
    samples = road.samples(control)
    arc = road.arc_table(samples)
    for s in (0, int(arc[-1]) // 3, int(arc[-1]) // 2, int(arc[-1])):
        origin, x_axis, y_axis, z_axis = road.frame(samples, arc, s)
        for axis in (x_axis, y_axis, z_axis):
            norm = math.sqrt(sum(c * c for c in axis))
            assert norm == pytest.approx(1.0, abs=1e-9)
        assert sum(a * b for a, b in zip(x_axis, y_axis)) == pytest.approx(0.0, abs=1e-9)
        assert sum(a * b for a, b in zip(y_axis, z_axis)) == pytest.approx(0.0, abs=1e-9)
        assert sum(a * b for a, b in zip(x_axis, z_axis)) == pytest.approx(0.0, abs=1e-9)
        assert y_axis == (0.0, 1.0, 0.0)
        for c in origin:
            assert c == int(c)


def test_frame_rejects_s_outside_leg():
    samples = road.samples([(0, 0, 0), (0, 0, 1_000)])
    arc = road.arc_table(samples)
    with pytest.raises(ValueError):
        road.frame(samples, arc, -1)
    with pytest.raises(ValueError):
        road.frame(samples, arc, int(arc[-1]) + 1)


def test_left_perp_is_unit_and_perpendicular_in_xz():
    a, b = (0, 0, 0), (3_000, 500, 4_000)
    perp = road.left_perp(a, b)
    assert perp[1] == 0.0
    norm = math.sqrt(perp[0] ** 2 + perp[2] ** 2)
    assert norm == pytest.approx(1.0, abs=1e-9)
    dx, dz = b[0] - a[0], b[2] - a[2]
    assert dx * perp[0] + dz * perp[2] == pytest.approx(0.0, abs=1e-9)


def test_left_perp_pins_the_left_hand_for_heading_plus_z():
    """§1.2/§4.4 step 17: heading +Z is the identity road frame, whose +X is
    the character's own left -- so `left_perp` on a +Z chord must be exactly
    `(1, 0, 0)`, never `(-1, 0, 0)` (the right-perpendicular). The unit +
    perpendicularity checks alone (as in the test above) are satisfied by
    either sign; only a value pin catches the sign flip that step 18 depends
    on ("the branch runs beside the main path... never across it").
    """
    perp = road.left_perp((0, 0, 0), (0, 0, 1_000))
    assert perp == (1.0, 0.0, 0.0)


def test_heading_step_zero_degrees_is_pure_forward():
    x, z = road.heading_step(1_000, 2_000, 5_000, 0)
    assert (x, z) == (1_000, 7_000)


def test_heading_step_matches_literal_floor_division_formula():
    for theta in (-60, -30, 0, 17, 60):
        x, z = road.heading_step(0, 0, 12_345, theta)
        sin_e9 = contract.SIN_E9[theta]
        cos_e9 = contract.COS_E9[theta]
        sgn = -1 if sin_e9 < 0 else (1 if sin_e9 > 0 else 0)
        expected_x = (12_345 * sin_e9 + sgn * 500_000_000) // 1_000_000_000
        expected_z = (12_345 * cos_e9 + 500_000_000) // 1_000_000_000
        assert (x, z) == (expected_x, expected_z)


# --------------------------------------------------------------------------
# graph.py
# --------------------------------------------------------------------------


def test_graph_depths_on_forked_region():
    region = _forked_region()
    d = graph.depths(region)
    assert d == {"n0": 0, "n1": 1, "n2": 2, "br": 2, "n3": 3, "n4": 4}
    # Matches the depth each node was constructed with.
    for node in region.nodes:
        assert d[node.id] == node.depth


def test_graph_depths_uses_the_longest_path_not_the_shortest():
    """§3.1: "the number of legs on the longest road path from the entrance"
    -- a fork whose two branches differ in length must give the rejoin the
    *longer* branch's depth. `_forked_region`'s two branches are the same
    length (2 legs each), so a shortest-path (or last-write) relaxation
    passes it too; here the branch via n2/n3 is 3 legs and the branch via b1
    is 2, so only the longest-path rule gives `nr` depth 4.
    """
    n0 = graph.Node(0, "n0", "waypoint", 0, 0, "N0", (0, 0, 0))
    n1 = graph.Node(1, "n1", "waypoint", 1, 0, "N1", (0, 0, 10_000))
    n2 = graph.Node(2, "n2", "waypoint", 2, 0, "N2", (0, 0, 20_000))
    n3 = graph.Node(3, "n3", "waypoint", 3, 0, "N3", (0, 0, 30_000))
    b1 = graph.Node(4, "b1", "waypoint", 2, 1, "B1", (12_000, 0, 20_000))
    nr = graph.Node(5, "nr", "waypoint", 4, 0, "NR", (0, 0, 40_000))
    boss = graph.Node(6, "boss", "boss", 5, 0, "BOSS", (0, 0, 50_000))
    legs = [
        _leg(0, "n0_n1", "n0", "n1", [(0, 0, 0), (0, 0, 10_000)]),
        _leg(1, "n1_n2", "n1", "n2", [(0, 0, 10_000), (0, 0, 20_000)]),
        _leg(2, "n2_n3", "n2", "n3", [(0, 0, 20_000), (0, 0, 30_000)]),
        _leg(3, "n3_nr", "n3", "nr", [(0, 0, 30_000), (0, 0, 40_000)]),
        _leg(4, "n1_b1", "n1", "b1", [(0, 0, 10_000), (12_000, 0, 20_000)]),
        _leg(5, "b1_nr", "b1", "nr", [(12_000, 0, 20_000), (0, 0, 40_000)]),
        _leg(6, "nr_boss", "nr", "boss", [(0, 0, 40_000), (0, 0, 50_000)]),
    ]
    region = graph.Region(
        contract="1.0.0", generator="hand", id="region_unequal", name="Unequal",
        seed="0" * 16, levels=None, params=None,
        biome_bands=[{"from_depth": 0, "to_depth": 5, "biome": "lowland_moor"}],
        nodes=[n0, n1, n2, n3, b1, nr, boss], legs=legs,
        boss={"id": "anvil", "node": "boss"}, content_size={"width": 1024, "height": 300},
        music={"weight": 150, "drone": 150, "tempo": 150, "air": 150},
    )
    d = graph.depths(region)
    assert d["nr"] == 4  # via n2/n3 (3 legs), not via b1 (2 legs).
    assert d["boss"] == 5


def test_graph_forks_and_rejoins():
    region = _forked_region()
    assert graph.forks(region) == ["n1"]
    assert graph.rejoins(region) == ["n3"]


def test_graph_paths_dfs_in_leg_ordinal_order():
    region = _forked_region()
    assert graph.paths(region) == [
        ["n0", "n1", "n2", "n3", "n4"],
        ["n0", "n1", "br", "n3", "n4"],
    ]


def test_graph_is_dag_true_and_false():
    region = _forked_region()
    assert graph.is_dag(region)
    region.legs.append(
        _leg(6, "n4_n0", "n4", "n0", [(0, 0, 40_000), (0, 0, 0)])
    )
    assert not graph.is_dag(region)


def test_graph_reachable_within():
    region = _forked_region()
    assert graph.reachable_within(region, "n0", 0) == {"n0"}
    assert graph.reachable_within(region, "n0", 1) == {"n0", "n1"}
    assert graph.reachable_within(region, "n0", 2) == {"n0", "n1", "n2", "br"}
    # Foreclosing the branch leg removes br from what's reachable through it.
    assert graph.reachable_within(region, "n0", 2, foreclosed={"n1_br"}) == {"n0", "n1", "n2"}


def test_graph_road_path_finds_leg_sequence_and_none_when_unreachable():
    region = _forked_region()
    assert graph.road_path(region, "n0", "n4") == ["n0_n1", "n1_n2", "n2_n3", "n3_n4"]
    assert graph.road_path(region, "n0", "n0") == []
    assert graph.road_path(region, "n4", "n0") is None


def test_graph_reveal_guard_rejects_a_shortcut_that_outruns_reveal_legs():
    region = _forked_region()
    tight_params = GenParams(largest_single_spend=18, reveal_legs=3)
    # Baseline: no shortcuts, guard holds under any params (all road-leg
    # costs are 10, so a single-leg hop is +1 depth for 10 <= 18 spend).
    assert graph.reveal_guard(region, tight_params)

    # A shortcut jumping straight from the entrance to the boss (depth
    # difference 4) is well inside budget (cost 5 <= 18) but breaks a guard
    # with reveal_legs=3.
    region.legs.append(
        _leg(6, "n0_n4_short", "n0", "n4", [(0, 0, 0), (0, 0, 40_000)], kind="shortcut", cost_mp=5)
    )
    assert not graph.reveal_guard(region, tight_params)
    # The same shortcut is fine once reveal_legs covers the jump (default).
    assert graph.reveal_guard(region, contract.PARAMS_DEFAULT)


# --------------------------------------------------------------------------
# biomes.py
# --------------------------------------------------------------------------


def test_biomes_weights_no_affinity_is_always_the_floor():
    lowland_moor = contract.BIOMES[0]
    assert lowland_moor.affinity == ()
    low_levels = [1] * 15
    high_levels = [99] * 15
    assert biomes.weights(low_levels, contract.PARAMS_DEFAULT)[0] == lowland_moor.floor_permille
    assert biomes.weights(high_levels, contract.PARAMS_DEFAULT)[0] == lowland_moor.floor_permille


def test_biomes_weights_full_affinity_adds_exactly_affinity_gain():
    high_levels = [99] * 15
    for biome in contract.BIOMES:
        if not biome.affinity:
            continue
        w = biomes.weights(high_levels, contract.PARAMS_DEFAULT)[biome.ordinal]
        assert w == biome.floor_permille + contract.PARAMS_DEFAULT.affinity_gain


def test_biomes_weights_zero_affinity_is_the_floor():
    min_levels = [1] * 15
    expected = [b.floor_permille for b in contract.BIOMES]
    assert biomes.weights(min_levels, contract.PARAMS_DEFAULT) == expected


def test_biomes_bands_partitions_and_stops_early_when_candidates_run_out():
    # n_legs=4: only depth 2 is ever a legal cut (range(2, n_legs-1) == [2]).
    # Scripted to ask for 4 bands; after accepting cut 2, the second cut's
    # candidate set is empty (|2-2| < 2), so bands() must stop at 2 bands
    # without drawing "band_cut" for j=1.
    streams = _FakeStreams({("bands", ()): 4, ("band_cut", (0,)): 0})
    result = biomes.bands(streams, 4)
    assert result == [{"from_depth": 0, "to_depth": 2}, {"from_depth": 2, "to_depth": 4}]
    assert ("draw", "band_cut", (1,), 0, 0) not in streams.calls


def test_biomes_bands_candidates_exclude_n_legs_minus_1():
    """§4.3 step 13: candidates are depths `p` in `2 .. n_legs - 2` inclusive
    -- for `n_legs=6` that is `{2, 3, 4}` (3 values), never `n_legs - 1` (5).
    A `range(2, n_legs)` off-by-one would instead offer 4 candidates,
    silently widening `hi` on the "band_cut" draw; `n_legs=4` (as the test
    above uses) can't tell these apart because both readings give the same
    single candidate {2}.
    """
    streams = _FakeStreams({("bands", ()): 2})
    biomes.bands(streams, 6)
    call = next(c for c in streams.calls if c[0] == "draw" and c[1] == "band_cut" and c[2] == (0,))
    _, _, _, lo, hi = call
    assert (lo, hi) == (0, 2)  # 3 candidates: [2, 3, 4].


def test_biomes_bands_no_cuts_when_n_bands_is_two_and_none_accepted():
    streams = _FakeStreams({("bands", ()): 2})
    # n_legs large enough that a candidate exists, but scripted draw picks
    # the only candidate at index 0 regardless -- verify the partition uses
    # exactly what was drawn.
    result = biomes.bands(streams, 10)
    assert result[0]["from_depth"] == 0
    assert result[-1]["to_depth"] == 10
    assert all(result[i]["to_depth"] == result[i + 1]["from_depth"] for i in range(len(result) - 1))


def test_biomes_biome_of_band_zeroes_previous():
    weights = [1000] * len(contract.BIOMES)
    streams = _FakeStreams({("biome", (1,)): 2})
    idx = biomes.biome_of_band(streams, weights, 1, previous=0)
    assert idx == 2
    recorded_weights = next(c[3] for c in streams.calls if c[0] == "draw_weighted" and c[2] == (1,))
    assert recorded_weights[0] == 0
    assert recorded_weights[1] == 1000


def test_biomes_biome_of_band_band_zero_does_not_zero_anything():
    weights = [1000] * len(contract.BIOMES)
    streams = _FakeStreams({("biome", (0,)): 0})
    biomes.biome_of_band(streams, weights, 0, previous=None)
    recorded_weights = next(c[3] for c in streams.calls if c[0] == "draw_weighted" and c[2] == (0,))
    assert recorded_weights == weights


# --------------------------------------------------------------------------
# bosses.py -- W-BOSS-02: any three consecutive region_index values yield
# three distinct leans.
# --------------------------------------------------------------------------


def test_bosses_pick_rotation_over_region_index_0_to_30():
    for region_index in range(0, 31):
        boss = bosses.pick(region_index)
        assert boss.lean == contract.LEANS[region_index % 3]
        assert boss.tier == min(3, 1 + region_index // 3)

    for region_index in range(0, 29):
        leans = {bosses.pick(region_index + k).lean for k in range(3)}
        assert leans == set(contract.LEANS)


def test_bosses_pick_is_lowest_ordinal_match():
    # tier 1 has three bosses with all three leans (anvil max_hit, warden
    # defence, moss_witch accuracy); region_index=0 -> tier 1, max_hit ->
    # anvil (ordinal 0), the lowest-ordinal tier-1 max_hit boss.
    assert bosses.pick(0).id == "anvil"


# --------------------------------------------------------------------------
# copy.py
# --------------------------------------------------------------------------


def test_copy_name_for_waypoint_uses_biome_tails():
    biome = contract.biome_by_id("lowland_moor")
    streams = _FakeStreams({("name_head", (3,)): 1, ("name_tail", (3,)): 2})
    name = copy.name_for(streams, 3, "waypoint", biome)
    assert name == f"{biome.heads[1]} {biome.tails[2]}"


def test_copy_name_for_non_waypoint_uses_kind_tails():
    biome = contract.biome_by_id("lowland_moor")
    streams = _FakeStreams({("name_head", (0,)): 0, ("name_tail", (0,)): 1})
    name = copy.name_for(streams, 0, "campfire", biome)
    assert name == f"{biome.heads[0]} {contract.KIND_TAILS['campfire'][1]}"


def test_copy_id_for_slugs_and_deduplicates():
    assert copy.id_for("Grey Cairn", taken=set()) == "grey_cairn"
    assert copy.id_for("Grey  Cairn!!", taken=set()) == "grey_cairn"
    assert copy.id_for("Grey Cairn", taken={"grey_cairn"}) == "grey_cairn_2"
    assert copy.id_for("Grey Cairn", taken={"grey_cairn", "grey_cairn_2"}) == "grey_cairn_3"


def test_copy_leg_id_road_and_shortcut_forms():
    assert copy.leg_id("moor_gate", "grey_cairn", "road", taken=set()) == "moor_gate_grey_cairn"
    assert copy.leg_id("grey_cairn", "grey_ford", "shortcut", taken=set()) == "grey_cairn_grey_ford_short"
    assert copy.leg_id("a", "b", "road", taken={"a_b"}) == "a_b_2"


def test_copy_region_name():
    biome = contract.biome_by_id("lowland_moor")
    streams = _FakeStreams({("region_name", ()): 0})
    assert copy.region_name(streams, biome) == f"The {biome.heads[0]}"


def test_copy_boss_node_id_prefixes_the_only_when_name_starts_with_the():
    anvil = contract.boss_by_id("anvil")
    assert copy.boss_node_id(anvil) == "the_anvil"
    plain = contract.Boss(99, "plain", "Plainboss", 1, "max_hit", "crush", 8_000, "boss_plain", "drops_plain")
    assert copy.boss_node_id(plain) == "plain"


def test_copy_scan_collects_only_display_fields():
    doc = {
        "name": "The Moor",
        "biome": "lowland_moor",
        "nodes": [{"name": "Grey Cairn", "kind": "waypoint"}],
        "gate": {"skill": "quads", "level": 70},
    }
    result = copy.scan(doc)
    assert result == ["The Moor", "Grey Cairn"]
    assert "lowland_moor" not in result
    assert "quads" not in result
    assert "waypoint" not in result


def test_copy_scan_over_a_biome_record_and_a_gate_verb():
    biome = contract.biome_by_id("lowland_moor")
    scanned = copy.scan(biome)
    assert set(biome.heads) <= set(scanned)
    assert set(biome.tails) <= set(scanned)
    assert biome.road_style not in scanned
    assert biome.id not in scanned

    climb = contract.GATE_VERBS[0]
    scanned_verb = copy.scan(climb)
    assert climb.display in scanned_verb
    assert climb.verb not in scanned_verb
    assert climb.glyph not in scanned_verb


# --------------------------------------------------------------------------
# stages.py, including W-STAGE-01.
# --------------------------------------------------------------------------


def test_stages_table_has_all_sockets_plus_own():
    waypoint = stages.STAGES["stage_waypoint"]
    names = {s.socket for s in waypoint}
    assert names == {"character_mark", "pet_mark", "marker"}

    boss_stage = stages.STAGES["stage_boss"]
    names = {s.socket for s in boss_stage}
    assert names == {"character_mark", "pet_mark", "boss_mark", "pile_mark", "sentry"}


def test_stages_table_stage_shortcut_is_gate_only_not_all_plus_gate():
    """§5 says `stage_shortcut` "coexists with the node's own stage" (whose
    `all` row already puts `character_mark`/`pet_mark` in the same vista,
    §6.1), and Appendix C's schema writes
    `"shortcut_stages": [{..., "sockets": {"gate": {...}}}]` with `gate`
    alone and no elision, unlike the node-stage row above it which is
    written with a trailing `...`. Folding `all` into `stage_shortcut` too
    (as every other stage does) would double up `character_mark`/`pet_mark`
    at ~the same world point every time a shortcut leaves a node -- this is
    the one stage that must NOT carry `all`.
    """
    shortcut_stage = stages.STAGES["stage_shortcut"]
    names = {s.socket for s in shortcut_stage}
    assert names == {"gate"}


def test_stages_stage_frame_and_sockets_world_on_a_straight_leg():
    region = _straight_region()
    n1 = graph.node_by_id(region, "n1")
    origin, x_axis, y_axis, z_axis = stages.stage_frame(region, n1)
    assert origin == (0, 0, 50_000)
    assert x_axis == (1.0, 0.0, 0.0)
    assert y_axis == (0.0, 1.0, 0.0)
    assert z_axis == (0.0, 0.0, 1.0)

    sockets = stages.sockets_world(region, n1)
    fire = sockets["fire"]
    assert (fire["x_mm"], fire["y_mm"], fire["z_mm"]) == (550, 0, 50_300)
    bedroll = sockets["bedroll"]
    assert (bedroll["x_mm"], bedroll["y_mm"], bedroll["z_mm"]) == (-600, 0, 49_900)
    pet = sockets["pet_mark"]
    assert (pet["x_mm"], pet["y_mm"], pet["z_mm"]) == (350, 0, 49_100)


def test_stages_stage_frame_entrance_uses_outgoing_leg_at_s0():
    region = _straight_region()
    n0 = graph.node_by_id(region, "n0")
    origin, x_axis, y_axis, z_axis = stages.stage_frame(region, n0)
    assert origin == (0, 0, 0)
    assert x_axis == (1.0, 0.0, 0.0)


def test_stages_sockets_world_on_a_diagonal_leg_pins_rotated_world_coordinates():
    """§5's socket placement is `world = origin + x*X + y*Y + z*Z` in the
    node's stage frame -- on a leg whose heading is not +Z, dropping the
    rotation (e.g. `origin[0] + socket.x_mm` unrotated) still passes every
    other test in this file, all of which use axis-aligned (+Z) legs.

    The control points are exact multiples of 64 (480, 640 per step -- a
    3-4-5 triangle scaled by 160), so all 65 samples are exact integers with
    no `mm()` rounding, and the frame's axes come out to the exact rationals
    (0.6, 0.8) / (0.8, -0.6) rather than an ambiguous rounded float.
    """
    n0 = graph.Node(0, "n0", "waypoint", 0, 0, "N0", (0, 0, 0))
    n1 = graph.Node(1, "n1", "waypoint", 1, 0, "N1", (30_720, 0, 40_960))
    leg = _leg(0, "n0_n1", "n0", "n1", [(0, 0, 0), (30_720, 0, 40_960)])
    region = graph.Region(
        contract="1.0.0", generator="hand", id="region_diag", name="Diag",
        seed="0" * 16, levels=None, params=None,
        biome_bands=[{"from_depth": 0, "to_depth": 1, "biome": "lowland_moor"}],
        nodes=[n0, n1], legs=[leg],
        boss={"id": "anvil", "node": "n1"}, content_size={"width": 1024, "height": 300},
        music={"weight": 150, "drone": 150, "tempo": 150, "air": 150},
    )
    origin, x_axis, y_axis, z_axis = stages.stage_frame(region, n1)
    assert origin == (30_720, 0, 40_960)
    assert x_axis == pytest.approx((0.8, 0.0, -0.6), abs=1e-9)
    assert z_axis == pytest.approx((0.6, 0.0, 0.8), abs=1e-9)

    sockets = stages.sockets_world(region, n1)
    character_mark = sockets["character_mark"]
    assert (character_mark["x_mm"], character_mark["y_mm"], character_mark["z_mm"]) == (30_720, 0, 40_960)
    marker = sockets["marker"]
    assert (marker["x_mm"], marker["y_mm"], marker["z_mm"]) == (31_800, 0, 40_900)
    pet = sockets["pet_mark"]
    assert (pet["x_mm"], pet["y_mm"], pet["z_mm"]) == (30_460, 0, 40_030)


def test_stages_stage_frame_rejoin_uses_the_main_path_incoming_leg():
    """§5: "a rejoin: its main-path incoming leg" -- `n3` in `_forked_region`
    has two incoming road legs (`n2_n3` from the lane-0 main path, `br_n3`
    from the lane-1 branch). The stage frame must come from `n2_n3`; this
    pins it by comparing the actual *frame* (not merely which leg id is
    picked) against both candidates, since `_forked_region`'s ordinals
    happen to also make `n2_n3` the lowest-ordinal incoming leg -- a bug that
    picked "lowest ordinal" instead of "lane-0 from-node" would pass a test
    that only checked the leg id here.
    """
    region = _forked_region()
    n3 = graph.node_by_id(region, "n3")
    main_leg = graph.leg_by_id(region, "n2_n3")
    branch_leg = graph.leg_by_id(region, "br_n3")

    got = stages.stage_frame(region, n3)
    expected_main = road.frame(main_leg.samples, main_leg.arc_table, main_leg.arc_mm)
    expected_branch = road.frame(branch_leg.samples, branch_leg.arc_table, branch_leg.arc_mm)

    assert got == expected_main
    assert got[1] != expected_branch[1]  # the X axes differ; not interchangeable


def test_W_STAGE_01_socket_coincidence_with_character_contract():
    character_contract = _character_contract()
    char_sockets = {s.name: s for s in character_contract.SOCKETS}
    checks = {"fire": "socket_fire", "bedroll": "socket_bedroll", "pet_mark": "socket_pet"}
    world_by_socket = {s.socket: s for s in contract.STAGE_SOCKETS if s.stage in ("all", "stage_campfire")}
    for world_name, char_name in checks.items():
        w = world_by_socket[world_name]
        c = char_sockets[char_name]
        w_mm = (w.x_mm, w.y_mm, w.z_mm)
        c_mm = tuple(coord * 1000.0 for coord in c.position)
        for wc, cc in zip(w_mm, c_mm):
            assert abs(wc - cc) <= 2, f"{world_name} vs {char_name}: {w_mm} vs {c_mm}"


# --------------------------------------------------------------------------
# weather.py
# --------------------------------------------------------------------------


def test_weather_for_day_integer_weights_match_the_step_4_6_formula():
    levels = [1] * 15
    idx_endurance = contract.SKILL_IDS.index("endurance")
    idx_conditioning = contract.SKILL_IDS.index("conditioning")
    idx_prayer = contract.SKILL_IDS.index("prayer")
    levels[idx_endurance] = 99
    levels[idx_conditioning] = 99
    levels[idx_prayer] = 1

    streams = _FakeStreams()
    result = weather.weather_for_day(streams, levels, day=7)

    recorded = next(c for c in streams.calls if c[0] == "draw_weighted" and c[1] == "weather")
    assert recorded[2] == (7,)
    weights = recorded[3]
    assert all(isinstance(w, int) for w in weights)
    # u(99) = 1000, u(1) = 0. wet_bonus = (1000 + 1000) // 2 = 1000.
    assert weights == [1000, 1000, 2000, 2000, 2000, 1500]
    assert result is contract.WEATHER_STATES[0]  # FakeStreams defaults to index 0


def test_weather_for_day_prayer_term_is_isolated_and_exact():
    """§4.6: `w[mist] += u(prayer) // 2` is a *separate* addend from the wet
    bonus (`w[drizzle/rain/mist] += (u(endurance) + u(conditioning)) // 2`).
    The formula test above sets `u(prayer) = 0`, so a mutation that used
    `u_prayer` unhalved (or folded it into the wet bonus) would still pass
    it; isolate the term here by zeroing endurance/conditioning instead
    (wet_bonus = 0) so only the prayer halving is on trial.
    """
    levels = [1] * 15
    idx_prayer = contract.SKILL_IDS.index("prayer")
    levels[idx_prayer] = 99

    streams = _FakeStreams()
    weather.weather_for_day(streams, levels, day=1)
    recorded = next(c for c in streams.calls if c[0] == "draw_weighted" and c[1] == "weather")
    weights = recorded[3]

    idx_mist = next(s.ordinal for s in contract.WEATHER_STATES if s.id == "mist")
    idx_drizzle = next(s.ordinal for s in contract.WEATHER_STATES if s.id == "drizzle")
    assert weights[idx_mist] == 1000 + biomes.u(99) // 2
    assert weights[idx_mist] != 1000 + biomes.u(99)  # not the un-halved value
    assert weights[idx_drizzle] == 1000  # wet bonus is zero; unaffected by prayer


def test_light_for_hour_boundaries_and_rain_override():
    assert weather.light_for_hour(4, "clear") == "night"
    assert weather.light_for_hour(5, "clear") == "dawn"
    assert weather.light_for_hour(7, "clear") == "dawn"
    assert weather.light_for_hour(8, "clear") == "day"
    assert weather.light_for_hour(16, "clear") == "day"
    assert weather.light_for_hour(17, "clear") == "dusk"
    assert weather.light_for_hour(19, "clear") == "dusk"
    assert weather.light_for_hour(20, "clear") == "night"
    assert weather.light_for_hour(23, "clear") == "night"

    # Rain replaces dawn/day/dusk with storm, but never night.
    assert weather.light_for_hour(10, "rain") == "storm"
    assert weather.light_for_hour(6, "rain") == "storm"
    assert weather.light_for_hour(18, "rain") == "storm"
    assert weather.light_for_hour(2, "rain") == "night"


def test_music_gains_matches_step_4_7_formula():
    levels = [1] * 15
    idx_prayer = contract.SKILL_IDS.index("prayer")
    idx_flex = contract.SKILL_IDS.index("flexibility")
    idx_endurance = contract.SKILL_IDS.index("endurance")
    idx_conditioning = contract.SKILL_IDS.index("conditioning")
    levels[idx_prayer] = 99
    levels[idx_flex] = 99
    levels[idx_endurance] = 50
    levels[idx_conditioning] = 50

    gains = weather.music_gains(levels)
    assert gains["weight"] == 150  # all ten lifting skills are still level 1 -> u=0 -> floor 150
    assert gains["drone"] == max(150, biomes.u(99))
    assert gains["air"] == max(150, biomes.u(99))
    assert gains["tempo"] == max(150, (biomes.u(50) + biomes.u(50)) // 2)
    assert all(isinstance(v, int) for v in gains.values())


# --------------------------------------------------------------------------
# terrain.py -- the water rule (§6.3).
# --------------------------------------------------------------------------


def test_terrain_water_rule_no_water_biome_is_never_water():
    region = _straight_region()
    region.biome_bands = [{"from_depth": 0, "to_depth": 2, "biome": "lowland_moor"}]
    field = terrain.TerrainField(region)
    streams = rng.Streams(seed=1)
    assert contract.biome_by_id("lowland_moor").water_mm is None
    for x in (-3_000, 0, 3_000):
        assert field.is_water(x, 25_000, streams) is False


def test_terrain_water_rule_both_side_biome_always_wins_at_full_ramp():
    # flooded_causeway: amplitude 300, base -350, water -50; base+amplitude
    # == water exactly, so the noise-perturbed terrain can never exceed the
    # water plane once ramp(d) saturates to 1 -- true for any noise seed.
    region = _straight_region()  # already flooded_causeway, water_side "both"
    field = terrain.TerrainField(region)
    streams = rng.Streams(seed=123)
    for x in (-6_000, 6_000):  # d=6000 >= 1200+2800 -> ramp = 1, both sides
        assert field.is_water(x, 25_000, streams) is True


def test_terrain_water_rule_right_side_biome_is_never_water_on_the_left():
    region = _straight_region()
    region.biome_bands = [{"from_depth": 0, "to_depth": 2, "biome": "shingle_coast"}]
    field = terrain.TerrainField(region)
    streams = rng.Streams(seed=7)
    biome = contract.biome_by_id("shingle_coast")
    assert biome.water_side == "right"
    # Left of the road (u > 0, i.e. world x > 0 on this leg) is never water
    # regardless of noise, because the water-side test fails outright.
    assert field.is_water(6_000, 25_000, streams) is False


def test_terrain_water_rule_right_side_u_sign_decides_regardless_of_noise():
    """§2.3/§6.3: "water side covers the sign of u (right is u < 0)". Both
    query points below have `d < 1_200` (ramp = 0), so the noise term is
    multiplied by zero and `h` is deterministically the biome's `base`
    (-400) on *both* sides, for *any* noise seed -- and `base` is already
    below the water plane (-50), so only the `water_side`/`u` test decides
    which point is water. The previous test alone can pass a flipped
    `u < 0` -> `u > 0` if the one noise sample it happens to use keeps
    terrain above the water plane; this removes noise from the outcome
    entirely, so flipping the sign swaps these two assertions, not merely
    weakens them.
    """
    region = _straight_region()
    region.biome_bands = [{"from_depth": 0, "to_depth": 2, "biome": "shingle_coast"}]
    field = terrain.TerrainField(region)
    streams = rng.Streams(seed=3)
    biome = contract.biome_by_id("shingle_coast")
    assert biome.water_side == "right"
    assert biome.base_mm < biome.water_mm  # base alone is already "underwater"

    # x=500: d=500 < 1_200, ramp=0. u=+500 > 0 (left): not the water side.
    assert field.is_water(500, 25_000, streams) is False
    # x=-500: same ramp=0, but u=-500 < 0: the water side.
    assert field.is_water(-500, 25_000, streams) is True


def test_terrain_height_is_an_int_within_the_biomes_amplitude_bounds():
    region = _straight_region()
    region.biome_bands = [{"from_depth": 0, "to_depth": 2, "biome": "lowland_moor"}]
    field = terrain.TerrainField(region)
    streams = rng.Streams(seed=42)
    biome = contract.biome_by_id("lowland_moor")
    h = field.height(500, 25_000, streams)
    assert isinstance(h, int)
    assert biome.base_mm - biome.amplitude_mm - 1 <= h <= biome.base_mm + biome.amplitude_mm + 1


def _expected_height_mm(y_s: int, d: float, amplitude: int, base: int, n: float) -> int:
    """§6.3's formula, evaluated independently of `terrain.py`:
    `h = y_s + base + A * (2 * noise2(...) - 1) * ramp(d)`,
    `ramp(d) = clamp((d - 1200) / 2800, 0, 1)`.
    """
    ramp = max(0.0, min(1.0, (d - 1_200.0) / 2_800.0))
    h = float(y_s) + base + amplitude * (2.0 * n - 1.0) * ramp
    return rng.mm(h)


def test_terrain_height_matches_the_hand_written_formula_across_the_ramp():
    """Pins §6.3's height formula by value, at `d` values straddling both
    ramp breakpoints (1_200 and 4_000), on a biome with a non-zero `base`
    (shingle_coast, -400) -- catching a dropped `* ramp`, a dropped `base`,
    a sign flip, or a swapped `noise2(x, z)` argument order, none of which
    the bounds-only check above would notice.
    """
    region = _straight_region()
    region.biome_bands = [{"from_depth": 0, "to_depth": 2, "biome": "shingle_coast"}]
    biome = contract.biome_by_id("shingle_coast")
    field = terrain.TerrainField(region)
    streams = rng.Streams(seed=99)

    # z=25_000 lands exactly on road sample 32 of the entrance leg
    # (0, 0, 25_000); querying (x, 25_000) then makes x alone the
    # nearest-sample distance d. x > 0 (u > 0, the left) keeps the water
    # rule (shingle_coast is "right") out of it entirely.
    for x_mm, d in ((800, 800.0), (2_000, 2_000.0), (4_000, 4_000.0), (5_500, 5_500.0)):
        n = noise2(streams, x_mm / 18_000.0, 25_000 / 18_000.0)
        expected = _expected_height_mm(0, d, biome.amplitude_mm, biome.base_mm, n)
        assert field.height(x_mm, 25_000, streams) == expected
    # d=800 < 1_200: ramp=0, so the noise term drops out and the height is
    # exactly the biome's base -- pins `base` even independent of noise.
    assert field.height(800, 25_000, streams) == biome.base_mm


def test_terrain_blend_across_a_band_boundary_midpoint_and_beyond():
    """§6.4: at the band-boundary node itself (`d=0`) the terrain numbers are
    exactly the `p=500` midpoint of the two bands' amplitude/base; more than
    40_000mm along the road from it, they are the unblended value of the
    band that actually owns that leg.
    """
    n0 = graph.Node(0, "n0", "waypoint", 0, 0, "N0", (0, 0, 0))
    n1 = graph.Node(1, "n1", "waypoint", 1, 0, "N1", (0, 0, 100_000))
    n2 = graph.Node(2, "n2", "boss", 2, 0, "N2", (0, 0, 228_000))
    l0 = _leg(0, "n0_n1", "n0", "n1", [(0, 0, 0), (0, 0, 100_000)])
    l1 = _leg(1, "n1_n2", "n1", "n2", [(0, 0, 100_000), (0, 0, 228_000)])
    region = graph.Region(
        contract="1.0.0", generator="hand", id="region_blend", name="Blend",
        seed="0" * 16, levels=None, params=None,
        biome_bands=[
            {"from_depth": 0, "to_depth": 1, "biome": "lowland_moor"},
            {"from_depth": 1, "to_depth": 2, "biome": "pine_scarp"},
        ],
        nodes=[n0, n1, n2], legs=[l0, l1],
        boss={"id": "anvil", "node": "n2"}, content_size={"width": 1024, "height": 300},
        music={"weight": 150, "drone": 150, "tempo": 150, "air": 150},
    )
    field = terrain.TerrainField(region)
    streams = rng.Streams(seed=5)
    lowland = contract.biome_by_id("lowland_moor")
    pine = contract.biome_by_id("pine_scarp")

    # At the boundary node itself (x=4_000, z=100_000): d=0 for the blend,
    # so p = ((0 + 40_000) * 1000) // 80_000 = 500, the midpoint.
    expected_amplitude_at_node = lowland.amplitude_mm + ((pine.amplitude_mm - lowland.amplitude_mm) * 500) // 1000
    assert expected_amplitude_at_node not in (lowland.amplitude_mm, pine.amplitude_mm)
    n_at_node = noise2(streams, 4_000 / 18_000.0, 100_000 / 18_000.0)
    expected_at_node = _expected_height_mm(0, 4_000.0, expected_amplitude_at_node, 0, n_at_node)
    assert field.height(4_000, 100_000, streams) == expected_at_node

    # 50_000mm along the far leg (whose from-node, n1, is the boundary):
    # 50_000 > 40_000, so this is unblended pine_scarp.
    n_far = noise2(streams, 4_000 / 18_000.0, 150_000 / 18_000.0)
    expected_far = _expected_height_mm(0, 4_000.0, pine.amplitude_mm, 0, n_far)
    assert field.height(4_000, 150_000, streams) == expected_far


def test_terrain_shortcut_samples_are_excluded_beyond_8000mm():
    """§6.3: "a shortcut's samples count only within 8 000 mm of the
    shortcut" -- a query point just past that radius must fall back to the
    nearest *road* sample, even though the shortcut's sample is
    geometrically closer.
    """
    n0 = graph.Node(0, "n0", "waypoint", 0, 0, "N0", (0, 0, 0))
    n1 = graph.Node(1, "n1", "boss", 1, 0, "N1", (0, 0, 50_000))
    road_leg = _leg(0, "n0_n1", "n0", "n1", [(0, 0, 0), (0, 0, 50_000)])
    shortcut_leg = _leg(
        1, "n0_n1_short", "n0", "n1",
        [(20_000, 9_000, 0), (20_000, 9_000, 50_000)],
        kind="shortcut",
    )
    region = graph.Region(
        contract="1.0.0", generator="hand", id="region_short", name="Short",
        seed="0" * 16, levels=None, params=None,
        biome_bands=[{"from_depth": 0, "to_depth": 1, "biome": "lowland_moor"}],
        nodes=[n0, n1], legs=[road_leg, shortcut_leg],
        boss={"id": "anvil", "node": "n1"}, content_size={"width": 1024, "height": 300},
        music={"weight": 150, "drone": 150, "tempo": 150, "air": 150},
    )
    field = terrain.TerrainField(region)
    streams = rng.Streams(seed=11)
    lowland = contract.biome_by_id("lowland_moor")

    # Query (11_500, 25_000): 8_500mm from the shortcut's sample at
    # (20_000, 9_000, 25_000) -- past the 8_000mm radius, so it must be
    # excluded even though it is closer than the road sample at
    # (0, 0, 25_000) (11_500mm away). If the exclusion were disabled, the
    # shortcut's y=9_000 would shift the result by roughly 9 metres.
    n = noise2(streams, 11_500 / 18_000.0, 25_000 / 18_000.0)
    expected = _expected_height_mm(0, 11_500.0, lowland.amplitude_mm, lowland.base_mm, n)
    got = field.height(11_500, 25_000, streams)
    assert got == expected
    assert abs(got - 9_000) > 5_000  # not the shortcut's elevated sample
