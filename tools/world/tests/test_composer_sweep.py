"""The committed composer parity sweep is what the reference produces today,
and it reaches the cases a port is likeliest to get wrong. If a registry
change stops a pinned case reaching its rule, its test says so: pin another.

The Swift composer (`game/sources/IronroadCore/World/WorldComposer.swift`) is
tested against `design/assets/world/parity/1.0.0/composer-sweep.json`; if the
reference changed without the sweep being regenerated, the Swift test would be
checking the port against a reference that no longer exists. This fails first.
"""

from __future__ import annotations

import json

import composer_sweep
import pytest
from ironroad_world import composer, contract, graph


@pytest.fixture(scope="module")
def sweep() -> dict:
    return json.loads(composer_sweep.OUTPUT.read_text())


def test_W_DET_02_composer_sweep_is_current():
    assert composer_sweep.main(["--check"]) == 0


def test_every_weather_meets_every_light(sweep):
    met = {(s["weather"], s["light"]) for r in sweep["regions"] for s in r["scenes"]}
    assert met == {(w.id, l.id) for w in contract.WEATHER_STATES for l in contract.LIGHT_RIGS}


def test_scenes_cover_shortcuts_and_both_gate_states(sweep):
    gates = {state for r in sweep["regions"] for s in r["scenes"] for state in s["gates"].values()}
    assert gates == {"open", "locked"}
    assert any(s["node_state"] is None for r in sweep["regions"] for s in r["scenes"])
    assert any(s["node_state"] for r in sweep["regions"] for s in r["scenes"])


def test_the_pinned_scene_is_over_budget(sweep, monkeypatch):
    (key, [(leg_id, s_mm)]) = next(iter(composer_sweep.OVER_BUDGET.items()))
    entry = next(r for r in sweep["regions"] if (r["levels"], r["profile"]) == key)
    assert any((s["leg"], s["s_mm"]) == (leg_id, s_mm) for s in entry["scenes"])
    region = composer_sweep.region_of(entry["seed"], *key)
    dropped = []
    original = composer._apply_row_budget

    def spy(props, distances, meta):
        kept = original(props, distances, meta)
        dropped.append(len(props) - len(kept[0]))
        return kept

    monkeypatch.setattr(composer, "_apply_row_budget", spy)
    composer.compose(region, leg_id, s_mm, "clear", "day")
    assert dropped[0] > 0


def _apart_from(monkeypatch, name: str, stand_in, seed: str, *key: str) -> bool:
    """Whether the props of a region change when one part of the composer is
    swapped out."""

    def placed() -> dict:
        return composer.place_region(composer_sweep.region_of(seed, *key))["props_by_leg"]

    right = placed()
    with monkeypatch.context() as patch:
        patch.setattr(composer, name, stand_in)
        return placed() != right


@pytest.mark.parametrize("levels", ["beginner", "lifter"])
def test_a_pinned_region_has_a_prop_refused_for_the_leg_behind(monkeypatch, levels):
    seed = composer_sweep.SHORT_LEGS[levels]
    assert _apart_from(monkeypatch, "_giving_leg", lambda region, node: None, seed, levels, "short_legs")


@pytest.mark.parametrize("levels", ["swimmer", "floor"])
def test_a_pinned_region_has_a_prop_refused_for_a_leg_already_placed_ahead(monkeypatch, levels):
    def only_the_entrance(region, node_id, kind=None):
        # `_in_apron` asks for the entrance's road, and must still get it.
        return graph.outgoing_legs(region, node_id, kind) if node_id == graph.entrance_id(region) else []

    seed = composer_sweep.SHORT_LEGS[levels]
    assert _apart_from(monkeypatch, "outgoing_legs", only_the_entrance, seed, levels, "short_legs")


def test_a_pinned_region_has_a_prop_refused_on_an_apron(monkeypatch):
    seed = composer_sweep.SHORT_LEGS["peak"]
    assert _apart_from(monkeypatch, "_in_apron", lambda region, x, z: False, seed, "peak", "short_legs")


def test_every_region_has_a_scene_under_a_tight_budget(sweep):
    assert all(any("row_budget" in s for s in r["scenes"]) for r in sweep["regions"])


def test_sightlines_include_hidden_and_clear_roads(sweep):
    hides = [case[-1] for case in sweep["sightlines"]]
    assert 60 <= sum(hides) <= len(hides) - 60


def test_ground_points_cover_land_and_water(sweep):
    assert {point[3] for r in sweep["regions"] for point in r["ground"]} == {0, 1}
