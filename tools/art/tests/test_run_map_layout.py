"""The run map's rules, on numbers alone. No picture is drawn here."""

import math
import sys
from dataclasses import replace
from functools import cache
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import run_map_layout as run_map  # noqa: E402

ROUTES = run_map.demo_routes()
SEEDS = (1, 2, 3)


def levels_for(road):
    """Two levels, a third and three quarters of the way round."""
    return [road.metres[-1] * 0.35, road.metres[-1] * 0.75]


@cache
def land_for(name, seed, with_levels):
    """One route's land, laid out once however many tests ask about it. Nothing here changes a layout."""
    road = run_map.road(ROUTES[name])
    return road, run_map.arrange(road, seed, levels_for(road) if with_levels else [])


def drawn_metres(road):
    """How much road is on the page, in metres of the real run."""
    return sum(run_map.length(line) for line in road.lines) / road.scale


def test_there_are_twenty_routes():
    assert len(ROUTES) == 20
    assert all(len(points) >= 2 for points in ROUTES.values())


@pytest.mark.parametrize("name", ROUTES)
@pytest.mark.parametrize("seed", SEEDS)
def test_every_route_keeps_every_rule(name, seed):
    for with_levels in (False, True):
        assert run_map.faults(*land_for(name, seed, with_levels)) == []


def test_faults_can_be_found():
    road, land = land_for("ring", 1, True)
    assert run_map.faults(road, land) == []

    x, y = road.points[len(road.points) // 3]
    on_the_road = replace(land.mountains[0], x=x, y=y + 20)
    moved = replace(land, mountains=[on_the_road, *land.mountains[1:]])
    assert any("mountain" in fault and "road" in fault for fault in run_map.faults(road, moved))

    assert land.bridges, "the ring is the route whose river has to cross the road"
    assert any("no bridge" in fault for fault in run_map.faults(road, replace(land, bridges=[])))

    bare = run_map.Layout([], [], [], [], [], [], [])
    assert any("empty" in fault for fault in run_map.faults(road, bare))


def test_a_tree_may_not_hide_a_long_piece_of_road():
    road, land = land_for("straight 5 km canal", 1, False)
    x, y = road.points[len(road.points) // 2]
    wide = run_map.Piece("clump", "guard", x, y + 45, 150)
    hidden = run_map.faults(road, replace(land, trees=[*land.trees, wide]))
    assert any("hides" in fault for fault in hidden)


def test_a_clump_may_not_end_on_the_road():
    """A clump is several trees wide. Its middle can stand well clear while the tree at its end cuts the road in two."""
    road, land = land_for("ring", 1, False)
    x, y = max(road.points)  # where the ring runs straight up the page
    grove = run_map.Piece("clump", "grove", x - 49, y, 98)
    assert min(math.dist((grove.x, grove.y), p) for p in road.points) > run_map.HALF + run_map.TREE_CLEAR
    found = run_map.faults(road, replace(land, trees=[*land.trees, grove]))
    assert any("grove" in fault and "foot" in fault for fault in found)


def test_out_and_back_is_drawn_once():
    out = [(x, 0.0) for x in range(0, 1001, 10)]
    road = run_map.road(out + out[-2::-1])
    assert road.metres[-1] == pytest.approx(2000)
    assert drawn_metres(road) == pytest.approx(1000, rel=0.05)
    assert max(road.passes) == 2


def test_laps_of_a_track_are_one_road():
    road = run_map.road(ROUTES["12 laps of a track"])
    assert drawn_metres(road) == pytest.approx(400, rel=0.12)
    assert road.passes[-20] == 12  # the very last point is the finish line, crossed a thirteenth time


def test_the_road_stays_on_the_page():
    for name, points in ROUTES.items():
        for x, y in run_map.road(points).points:
            assert 119 <= x <= 881 and 119 <= y <= 671, name


def test_same_seed_same_land():
    road = run_map.road(ROUTES["figure of eight"])
    first = run_map.arrange(road, 7, levels_for(road))
    assert run_map.arrange(road, 7, levels_for(road)) == first
    assert run_map.arrange(road, 8, levels_for(road)) != first


@pytest.mark.parametrize("name", ROUTES)
def test_levels_stand_beside_their_distance(name):
    for seed in SEEDS:
        road, land = land_for(name, seed, True)
        wanted, standing = levels_for(road), land.level_mountains
        assert [level.metres for level in standing] == wanted
        for level in standing:
            here = road.point(level.metres)
            assert min(math.dist(here, p) for p in run_map.outline(level.rock)) <= 180
            for x0, y0, x1, y1 in (level.name_box, run_map.box(level.rock)):
                assert x0 >= 0 and y0 >= 0 and x1 <= 1000 and y1 <= 790
        a, b = (level.name_box for level in standing)
        assert a[2] <= b[0] or b[2] <= a[0] or a[3] <= b[1] or b[3] <= a[1]
