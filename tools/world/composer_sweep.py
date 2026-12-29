"""The composer parity sweep: what a port of `ironroad_world.composer` must
reproduce beyond the six golden scenes (W-DET-02, W-DET-03, `wd-composer-swift`).

The golden scenes all stand at the start of a leg, by day, under cloud. This
file widens that to sixty regions, drawn from the generator sweep's level
vectors and parameter profiles. For each it records one hash over every prop
the reference places there, and a hash for each of about a dozen scenes: at
the entrance, at the boss, short of every fork, either side of every rejoin,
on every shortcut and at its gate, beside every change of biome, and anywhere.
Between them the scenes meet every weather and every light. A port reproduces
a hash only if it reproduces every byte of the scene.

Seven more regions have legs a quarter as long, so that one scene can hold
several nodes, forks and rejoins. Five of them, found by searching a few
thousand, are pinned because a prop there is refused its place for a leg
behind, for a leg already placed ahead, or for an apron, which happens nowhere
in the sixty.

Two rules almost never act on a scene. Along every road of the sixty, at
two-metre steps, a band's rows go over budget (W-COMP-05) at one place in
61 197 and nothing that could frame the view ever hides the road (W-COMP-01).
So that one place is pinned too, each region adds a scene under a budget of
three rows a band, and `sightlines` and `cameras` record the hidden-road test
and where the camera stands, which no scene shows.

It also records the registry values the composer reads, the ground's height
and water at points on and off the road, each region's weather by day, and the
light by hour.

This script lives beside the package, not inside it, for the reason
`parity_sweep.py` gives: `manifest.py` fingerprints every module in there.

    python tools/world/composer_sweep.py            # rewrite the committed sweep
    python tools/world/composer_sweep.py --check    # exit 1 if it is stale
"""

from __future__ import annotations

import argparse
import dataclasses
import json
import os
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

_TOOLS_WORLD = Path(__file__).resolve().parent
sys.path.insert(0, str(_TOOLS_WORLD))

from ironroad_world import contract, document, graph  # noqa: E402
from ironroad_world.composer import (  # noqa: E402
    _camera_position, _segment_hits_cylinder, compose, place_region,
)
from ironroad_world.generate import generate  # noqa: E402
from ironroad_world.rng import Streams, mm, splitmix64_next  # noqa: E402
from ironroad_world.road import frame  # noqa: E402
from ironroad_world.weather import light_for_hour, weather_for_day  # noqa: E402
from parity_sweep import LEVEL_VECTORS, PROFILES  # noqa: E402

REPO = _TOOLS_WORLD.parent.parent
# The regions composed are generator 1.0.0's. The composer has not changed since,
# and reads a den's and a gather's stage as it reads every other node's.
GENERATOR = "1.0.0"
OUTPUT = REPO / "design" / "assets" / "world" / "parity" / GENERATOR / "composer-sweep.json"

_PROP_FIELDS = (
    "kind", "band", "class", "asset", "s_mm", "u_mm", "footprint_mm", "height_mm",
    "x_mm", "y_mm", "z_mm", "yaw_mdeg", "stretch", "k",
)  # fmt: skip

# The one place in the sixty where a band holds more rows than its budget.
OVER_BUDGET = {("peak", "close_camps"): [("pine_rest_ridge_ledge", 166_000)]}

# Each level vector's seed for a region of short legs, and what is refused
# there: `beginner` and `lifter` a prop for the leg behind, `swimmer` and
# `floor` one for a leg already placed ahead, `peak` one on the entry apron.
SHORT_LEGS = {
    "beginner": f"{90:016x}",
    "lifter": f"{26:016x}",
    "swimmer": f"{47:016x}",
    "floor": f"{278:016x}",
    "peak": f"{819:016x}",
    "contemplative": f"{1:016x}",
    "lopsided": f"{2:016x}",
}
COMPOSER_PROFILES = {k: v for k, v in PROFILES.items() if k != "refused"} | {"short_legs": {"metres_per_mp": 3}}


class _Rolls:
    """The sweep's own draws: which scenes it picks never depends on the
    streams it is there to check."""

    def __init__(self, state: int) -> None:
        self.state = state

    def below(self, n: int) -> int:
        self.state, value = splitmix64_next(self.state)
        return value % n


def _cells() -> list[tuple[int, str, str, str]]:
    """`(index, seed, levels, profile)`: every second pair of a level vector
    and a profile, so each is met several times, then the short legs."""
    pairs = [
        (levels, profile)
        for v, levels in enumerate(LEVEL_VECTORS)
        for p, profile in enumerate(p for p in COMPOSER_PROFILES if p != "short_legs")
        if (v + p) % 2 == 0
    ]
    # Small seeds and full-width ones by turns.
    seeds = [f"{i if i % 2 == 0 else splitmix64_next(i)[1]:016x}" for i in range(len(pairs))]
    cells = [(seed, *pair) for seed, pair in zip(seeds, pairs)]
    cells += [(seed, levels, "short_legs") for levels, seed in SHORT_LEGS.items()]
    return [(index, *cell) for index, cell in enumerate(cells)]


def _positions(region: graph.Region, rolls: _Rolls) -> list[tuple[str, int]]:
    """Where to stand: the places a composer is likeliest to go wrong, then
    three at random."""

    def roads_into(node_id: str) -> list[graph.Leg]:
        return graph.incoming_legs(region, node_id, kind="road")

    def short_of(leg: graph.Leg, reach: int) -> tuple[str, int]:
        return leg.id, leg.arc_mm - rolls.below(min(reach, leg.arc_mm) + 1)

    first = graph.outgoing_legs(region, graph.entrance_id(region), kind="road")[0]
    out = [(first.id, 0)]
    out += [(leg.id, leg.arc_mm) for leg in roads_into(graph.boss_id(region))]
    for fork in graph.forks(region):
        out += [short_of(leg, 15_000) for leg in roads_into(fork)]
    for rejoin in graph.rejoins(region):
        out += [short_of(leg, 15_000) for leg in roads_into(rejoin)]
        out += [(leg.id, rolls.below(12_001)) for leg in graph.outgoing_legs(region, rejoin, kind="road")]
    for leg in region.legs:
        if leg.kind == "shortcut":
            out.append((leg.id, rolls.below(leg.arc_mm + 1)))
            out += [short_of(before, 8_000) for before in roads_into(leg.from_id)]
    for band in region.biome_bands[1:]:
        boundary = next(n for n in region.nodes if n.depth == band["from_depth"] and n.lane == 0)
        out.append(short_of(roads_into(boundary.id)[0], 40_000))
    for _ in range(3):
        leg = region.legs[rolls.below(len(region.legs))]
        out.append((leg.id, rolls.below(leg.arc_mm + 1)))
    return out


def _scene(region: graph.Region, leg_id: str, s_mm: int, turn: int, row_budget: int | None = None) -> dict:
    """One scene; `turn` walks the weathers, lights, node states and gates."""
    shortcuts = [leg.id for leg in region.legs if leg.kind == "shortcut"]
    gates = [
        {},
        {sc: "locked" for sc in shortcuts},
        {sc: "open" for sc in shortcuts},
        {sc: "open" for sc in shortcuts[:1]},
    ][turn % 4]
    node_state = None
    if turn % 3:
        node_state = {
            "node": graph.leg_by_id(region, leg_id).to_id,
            "state": contract.NODE_STATES[turn % len(contract.NODE_STATES)].id,
            "respawn": turn % 2 == 0,
            "pile": turn % 5 == 0,
            "upgrade_offered": turn % 7 == 0,
        }
    weather = contract.WEATHER_STATES[turn % len(contract.WEATHER_STATES)].id
    light = contract.LIGHT_RIGS[(turn // len(contract.WEATHER_STATES)) % len(contract.LIGHT_RIGS)].id
    budgets = dict(contract.BUDGETS)
    if row_budget is not None:
        contract.BUDGETS.update(dict.fromkeys(budgets, row_budget))
    try:
        vista = compose(region, leg_id, s_mm, weather, light, node_state, gates)
    finally:
        contract.BUDGETS.update(budgets)
    scene = {
        "leg": leg_id, "s_mm": s_mm, "weather": weather, "light": light,
        "node_state": node_state, "gates": gates,
        "sha256": document.sha256_canonical(vista),
    }  # fmt: skip
    return scene if row_budget is None else {**scene, "row_budget": row_budget}


def _sightlines() -> list[list[int]]:
    """`[camera x, y, z, target x, y, z, centre x, z, radius, ground, height,
    hides]`: whether a prop stands between the camera and a point on the road."""
    rolls = _Rolls(0)
    # Straight down onto the target, beside the prop and through it.
    cases = [[0, 3_500, 0, 0, 0, 0, 900, 0, 800, 0, 3_000], [0, 3_500, 0, 0, 0, 0, 700, 0, 800, 0, 3_000]]
    for _ in range(238):
        camera = [rolls.below(4_001) - 2_000, 2_500 + rolls.below(2_001), -5_000]
        target = [rolls.below(12_001) - 6_000, rolls.below(3_001) - 1_500, 1_000 + rolls.below(14_001)]
        along = rolls.below(1_401) - 200  # per mille of the way, from short of the camera to past the target
        beside, y, z = (c + (t - c) * along // 1_000 for c, t in zip(camera, target))
        radius = 300 + rolls.below(1_701)
        height = (800, 1_500, 3_000, 6_000)[rolls.below(4)]
        ground = y - height * (rolls.below(1_601) - 300) // 1_000
        cases.append([*camera, *target, beside + rolls.below(3 * radius) - 3 * radius // 2, z, radius, ground, height])
    # The composer's camera is in floats, and its other numbers whole millimetres.
    return [
        [*case, int(_segment_hits_cylinder(tuple(map(float, case[:3])), tuple(case[3:6]), *case[6:]))]
        for case in cases
    ]


def _ground(region: graph.Region, rolls: _Rolls) -> list[list[int]]:
    """`[x_mm, z_mm, height_mm, water]`: nine points within 14 m of a road,
    where the ground ramps and the water starts, three far out, and two by
    each apron, where only the apron keeps the ground level."""
    terrain = place_region(region)["terrain"]
    streams = Streams(int(region.seed, 16))
    out = []

    def add(leg: graph.Leg, s_mm: int, reach: int, past: int = 0) -> None:
        origin, x_axis, _y, z_axis = frame(leg.samples, leg.arc_table, s_mm)
        u = rolls.below(2 * reach + 1) - reach
        x, z = (round(origin[c] + u * x_axis[c] + past * z_axis[c]) for c in (0, 2))
        out.append([x, z, terrain.height(x, z, streams), int(terrain.is_water(x, z, streams))])

    for i in range(12):
        leg = region.legs[rolls.below(len(region.legs))]
        add(leg, rolls.below(leg.arc_mm + 1), 14_000 if i < 9 else 250_000)
    first = graph.outgoing_legs(region, graph.entrance_id(region), kind="road")[0]
    last = graph.incoming_legs(region, graph.boss_id(region), kind="road")[0]
    for _ in range(2):
        add(first, 0, 3_000, past=-6_000 - rolls.below(8_001))
        add(last, last.arc_mm, 3_000, past=6_000 + rolls.below(8_001))
    return out


def _cameras(region: graph.Region, rolls: _Rolls) -> list[list[int]]:
    """`[leg, s_mm, x, y, z]`: the camera at three places, in micrometres."""
    out = []
    for _ in range(3):
        leg = region.legs[rolls.below(len(region.legs))]
        s_mm = rolls.below(leg.arc_mm + 1)
        out.append([leg.ordinal, s_mm, *(mm(c * 1_000) for c in _camera_position(leg, s_mm))])
    return out


def region_of(seed: str, levels_name: str, profile: str) -> graph.Region:
    params = dataclasses.replace(
        contract.PARAMS_DEFAULT,
        **{k: tuple(v) if isinstance(v, list) else v for k, v in COMPOSER_PROFILES[profile].items()},
    )
    return generate(int(seed, 16), LEVEL_VECTORS[levels_name], params)


def _region_entry(cell: tuple[int, str, str, str]) -> dict:
    index, seed, levels_name, profile = cell
    region = region_of(seed, levels_name, profile)
    placed = {
        leg.id: [
            {"leg": leg.id, **{f: prop[f] for f in _PROP_FIELDS if f in prop}}
            for prop in place_region(region)["props_by_leg"][leg.id]
        ]
        for leg in region.legs
    }
    rolls = _Rolls(index)
    positions = _positions(region, rolls) + OVER_BUDGET.get((levels_name, profile), [])
    spare = region.legs[rolls.below(len(region.legs))]
    days = [0, 1, *(20_000 + rolls.below(2_000) for _ in range(6))]
    return {
        "levels": levels_name,
        "profile": profile,
        "seed": seed,
        "placed": {"props": sum(map(len, placed.values())), "sha256": document.sha256_canonical(placed)},
        "scenes": [
            *(_scene(region, leg_id, s_mm, 17 * index + i) for i, (leg_id, s_mm) in enumerate(positions)),
            _scene(region, spare.id, rolls.below(spare.arc_mm + 1), index, row_budget=3),
        ],
        "ground": _ground(region, rolls),
        "cameras": _cameras(region, rolls),
        "weather": [
            [day, weather_for_day(Streams(int(region.seed, 16)), region.levels, day).id] for day in days
        ],
    }


def _registry() -> dict:
    return {
        "biomes": [
            {
                "id": b.id,
                "amplitude_mm": b.amplitude_mm,
                "base_mm": b.base_mm,
                "water_mm": b.water_mm,
                "water_side": b.water_side,
                "near": [list(row) for row in b.props_near],
                "mid": [list(row) for row in b.props_mid],
                "far": [list(row) for row in b.props_far],
                "framing": list(b.framing),
                "focal": list(b.focal),
                "assets": {cls: list(ids) for cls, ids in b.assets},
                "marker_assets": list(b.marker_assets),
            }
            for b in contract.BIOMES
        ],
        "weather_visibility_mm": {w.id: w.visibility_mm for w in contract.WEATHER_STATES},
        "lights": [rig.id for rig in contract.LIGHT_RIGS],
        "bands": [[b.id, b.u_lo_mm, b.u_hi_mm] for b in contract.BANDS if b.id in contract.BUDGETS],
        "budgets": contract.BUDGETS,
        "footprint_mm": contract.CLASS_MIN_FOOTPRINT_MM,
        "height_mm": contract.CLASS_DEFAULT_HEIGHT_MM,
        "node_stages": {k.id: k.stage for k in contract.NODE_KINDS},
        "stage_radius_mm": {
            "default": contract.STAGE_RADIUS_DEFAULT,
            **{b.id: b.stage_radius_mm for b in contract.BOSSES},
        },
        "stage_sockets": [
            [s.stage, s.socket, s.x_mm, s.y_mm, s.z_mm, s.yaw_deg] for s in contract.STAGE_SOCKETS
        ],
    }


def build() -> dict:
    # Placing a region's props takes the reference about a second.
    with ProcessPoolExecutor(max_workers=min(4, os.cpu_count() or 1)) as pool:
        regions = list(pool.map(_region_entry, _cells()))
    return {
        "generator": GENERATOR,
        "about": "Regenerate with `python tools/world/composer_sweep.py`; see its docstring.",
        "level_vectors": {k: list(v) for k, v in LEVEL_VECTORS.items()},
        "profiles": COMPOSER_PROFILES,
        "registry": _registry(),
        "light_by_hour": {
            w.id: [light_for_hour(hour, w.id) for hour in range(24)] for w in contract.WEATHER_STATES
        },
        "sightlines": _sightlines(),
        "regions": regions,
    }


def _text(value, depth: int = 0) -> str:
    """JSON broken over lines down to one scene each, a list of plain values
    on one, so the file stays small and a diff names the scene that moved."""
    nested = isinstance(value, dict) or (
        isinstance(value, list) and any(isinstance(item, (dict, list)) for item in value)
    )
    if depth == 4 or not nested or not value:
        return json.dumps(value, sort_keys=True, separators=(",", ":"))
    inner = "\n" + " " * (depth + 1)
    if isinstance(value, dict):
        rows = [f"{json.dumps(k)}: {_text(value[k], depth + 1)}" for k in sorted(value)]
        return "{" + inner + ("," + inner).join(rows) + "\n" + " " * depth + "}"
    rows = [_text(item, depth + 1) for item in value]
    return "[" + inner + ("," + inner).join(rows) + "\n" + " " * depth + "]"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--check", action="store_true", help="exit 1 if the committed sweep is stale")
    args = parser.parse_args(argv)
    sweep = build()
    text = _text(sweep) + "\n"
    if args.check:
        if not OUTPUT.exists() or OUTPUT.read_text() != text:
            print(
                f"composer_sweep: {OUTPUT.relative_to(REPO)} is stale; rerun without --check",
                file=sys.stderr,
            )
            return 1
        print(f"composer_sweep: {OUTPUT.relative_to(REPO)} is current")
        return 0
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(text)
    print(
        f"composer_sweep: wrote {len(sweep['regions'])} regions, "
        f"{sum(r['placed']['props'] for r in sweep['regions'])} props and "
        f"{sum(len(r['scenes']) for r in sweep['regions'])} scenes to {OUTPUT.relative_to(REPO)}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
