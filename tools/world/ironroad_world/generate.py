"""The generator (world contract §4): `generate(seed, levels, params) -> Region`,
executing §4.0-§4.8 in the order written, with the streams and ordinals named
there, then validating the result and raising if any MUST fails.

`_validate` below implements, as a private helper local to this module,
every §12 row that applies to a single generated region and whose subject is
"region" or "generator" in the graph/road/biome/boss families: W-ROAD-01..03,
W-GRAPH-01..06, W-BIO-02, plus W-ROAD-04 -- the last delegated to
`validate._road_04` (Task 5's file, the literal §13.14 row) rather than
reimplemented here, so there is exactly one implementation of it; see
`_check_road_separation`'s own docstring. (W-BIO-01, W-BOSS-01, W-BOSS-02 and
W-BOSS-03 are checks on `contract.py`'s registries and the `bosses.pick`
rotation across `region_index` values, not on one generated region's
document, and are already exercised by `tests/test_foundations.py` and
`tests/test_geometry_data.py`; W-STAGE-01, W-COPY-02, W-REG-01 and W-NPC-01
are likewise contract-level and already tested there.) `_validate` returns a
list of failure strings, empty if the region satisfies every check it covers;
`generate` raises `GenerationError` joining them if the list is non-empty.

Every random draw below goes through the one `Streams` instance created for
this call (§4.0, §8.1); no other source of randomness, and no reliance on
dict/set iteration order for anything that affects a draw.
"""

from __future__ import annotations

import math

import numpy as np

from . import biomes, bosses, contract, copy as copy_mod, road, weather
from .graph import (
    Leg,
    Node,
    Region,
    boss_id as graph_boss_id,
    depths as graph_depths,
    entrance_id as graph_entrance_id,
    forks as graph_forks,
    incoming_legs,
    is_dag,
    node_by_id,
    outgoing_legs,
    paths as graph_paths,
    rejoins as graph_rejoins,
    reveal_guard,
)
from .layout import chart as chart_layout
from .rng import MASK, Streams, fnv1a64, mm, stream_key_bytes

__all__ = ["generate", "reseed", "GenerationError", "RESEED_ATTEMPTS"]

_PLACEMENT_KINDS: tuple[str, ...] = ("merchant", "treasure", "event")


class GenerationError(ValueError):
    """Raised by `generate` when the emitted region fails a MUST check.

    Carries `region` (the fully-built, otherwise-complete `Region`) and
    `failures` (the raw list `_validate` returned) so a caller -- notably
    `tests/test_generate.py`'s W-GEN-01, which must distinguish "every check
    failed" from "one specific, already-reported check failed" across 200
    seeds -- can inspect exactly what did and did not hold without
    re-running generation.
    """

    def __init__(self, message: str, region: Region, failures: list[str]) -> None:
        super().__init__(message)
        self.region = region
        self.failures = failures


def _clamp(x: int, lo: int, hi: int) -> int:
    return lo if x < lo else hi if x > hi else x


# --------------------------------------------------------------------------
# §4.1 -- skeleton of legs.
# --------------------------------------------------------------------------


def _build_skeleton(streams: Streams, params) -> tuple[list[Node], list[Leg], int, list[tuple[int, int, int, int]]]:
    """Steps 1-4. Returns `(nodes, legs, n_legs, placed_forks)` with `nodes`
    and `legs` in creation order and placeholder string ids (`str(ordinal)`
    for nodes, `f"leg{ordinal}"` for legs) -- §9.2's real names/ids are not
    computable until every node's kind and band biome are known (step 22), so
    every node/leg is built and linked by these placeholder ids first and
    renamed in place at the end (`_assign_names_and_ids`). `placed_forks` is
    `[(a, b, sign, k), ...]` in acceptance order (fork order, per §4.0).
    """
    n_legs = streams.draw("length", params.legs_min, params.legs_max)

    nodes: list[Node] = []
    legs: list[Leg] = []
    for i in range(n_legs + 1):
        nodes.append(Node(ordinal=i, id=str(i), kind="waypoint", depth=i, lane=0, name="", road=(0, 0, 0)))
    for j in range(n_legs):
        legs.append(
            Leg(
                ordinal=j, id=f"leg{j}", from_id=str(j), to_id=str(j + 1),
                kind="road", cost_mp=0, length_m=0, control_mm=(),
            )
        )

    c = streams.draw("camp_first", 1, params.camp_first_max)
    nodes[c].kind = "campfire"

    n_forks = streams.draw("forks", 0, params.forks_max)
    placed_forks: list[tuple[int, int, int, int]] = []
    next_node_ordinal = n_legs + 1
    next_leg_ordinal = n_legs

    for k in range(n_forks):
        accepted = False
        for _attempt in range(8):
            length = streams.draw("fork_len", 2, 3, k)
            lo = max(3, c)
            hi = n_legs - 4
            if lo > hi:
                continue  # "skipped without drawing" fork_at
            a = streams.draw("fork_at", lo, hi, k)
            b = a + length
            if all(b <= ap or a >= bp for ap, bp, _s, _k in placed_forks):
                sign = 1 if k % 2 == 0 else -1
                branch_ordinals = list(range(next_node_ordinal, next_node_ordinal + (b - a - 1)))
                next_node_ordinal += b - a - 1
                for offset, ordinal in enumerate(branch_ordinals, start=1):
                    depth = a + offset
                    nodes.append(
                        Node(
                            ordinal=ordinal, id=str(ordinal), kind="waypoint", depth=depth, lane=sign,
                            name="", road=(0, 0, 0),
                        )
                    )
                # Branch legs n_a -> br_{a+1} -> ... -> br_{b-1} -> n_b, in order.
                chain_ids = [str(a)] + [str(o) for o in branch_ordinals] + [str(b)]
                for from_id, to_id in zip(chain_ids, chain_ids[1:]):
                    legs.append(
                        Leg(
                            ordinal=next_leg_ordinal, id=f"leg{next_leg_ordinal}", from_id=from_id, to_id=to_id,
                            kind="road", cost_mp=0, length_m=0, control_mm=(),
                        )
                    )
                    next_leg_ordinal += 1
                placed_forks.append((a, b, sign, k))
                accepted = True
                break
        # else: after 8 rejected attempts, fork k is skipped.
        del accepted

    return nodes, legs, n_legs, placed_forks


# --------------------------------------------------------------------------
# §4.2 -- node kinds.
# --------------------------------------------------------------------------


def _campfire_gaps(region: Region, params, n_legs: int) -> None:
    """Step 5, mutating node kinds in place. Walks every entrance-boss path
    (DFS, legs in creation order -- `graph.paths`, valid here because only
    road legs exist yet) tracking legs since the last campfire on that path;
    at `camp_gap_max` the current node becomes a campfire, unless it is the
    boss (`n_legs`, the path's last node), in which case the node *before* it
    does instead.

    From generator 1.1.0, step 5' (§4.10): a campfire due deeper than
    `n_legs - boss_camp_gap_min` goes to that depth instead, and the count
    goes on from there. Every road leg joins one depth to the next, so a
    path's node at depth `d` is `path[d]`.
    """
    boss_gap = getattr(params, "boss_camp_gap_min", None)
    for path in graph_paths(region):
        legs_since = 0
        for i in range(1, len(path)):
            node = node_by_id(region, path[i])
            if node.kind == "campfire":
                legs_since = 0
                continue
            legs_since += 1
            if legs_since == params.camp_gap_max:
                if boss_gap is not None and i > n_legs - boss_gap:
                    node_by_id(region, path[n_legs - boss_gap]).kind = "campfire"
                    legs_since = i - (n_legs - boss_gap)
                elif i == len(path) - 1:
                    prev = node_by_id(region, path[i - 1])
                    prev.kind = "campfire"
                else:
                    node.kind = "campfire"
                    legs_since = 0


def _choose_kind(remaining: dict[str, int], has_node: dict[str, bool]) -> str:
    """Step 9. A kind with remaining > 0 and no node yet, in
    merchant/treasure/event order; else the kind with the largest remaining
    count (ties broken in that order); `event` if every count is zero.
    """
    for kind in _PLACEMENT_KINDS:
        if remaining[kind] > 0 and not has_node[kind]:
            return kind
    if all(remaining[kind] == 0 for kind in _PLACEMENT_KINDS):
        return "event"
    best = _PLACEMENT_KINDS[0]
    for kind in _PLACEMENT_KINDS[1:]:
        if remaining[kind] > remaining[best]:
            best = kind
    return best


def _place_kinds(streams: Streams, region: Region, n_legs: int, placed_forks, params) -> None:
    """Steps 6-11: the boss, the three counts, candidates, forced placements,
    then free placements. Mutates node kinds in place.
    """
    node_by_ordinal = {n.ordinal: n for n in region.nodes}
    node_by_ordinal[n_legs].kind = "boss"

    n_merchant = streams.draw("n_merchant", 1, 2)
    n_treasure = streams.draw("n_treasure", 1, 3)
    n_event = streams.draw("n_event", 1, 3)
    remaining = {"merchant": n_merchant, "treasure": n_treasure, "event": n_event}
    has_node = {"merchant": False, "treasure": False, "event": False}

    fork_nodes = {a for a, _b, _s, _k in placed_forks}
    rejoin_nodes = {b for _a, b, _s, _k in placed_forks}
    candidates = [
        n for n in sorted(region.nodes, key=lambda n: n.ordinal)
        if n.kind == "waypoint" and 2 <= n.depth <= n_legs - 2
        and n.depth not in fork_nodes and n.depth not in rejoin_nodes
    ]
    # `fork_nodes`/`rejoin_nodes` above are depths (== node ordinal on the
    # main path, where fork/rejoin nodes always live), matching "neither a
    # fork nor a rejoin node" (§4.2 step 8) without a degree recount.

    def place(node: Node, kind: str) -> None:
        node.kind = kind
        has_node[kind] = True
        if remaining[kind] > 0:
            remaining[kind] -= 1

    # Step 10: forced placements, one placed fork at a time, in order.
    main_by_depth = {n.depth: n for n in region.nodes if n.lane == 0}
    branch_nodes_by_fork: dict[int, list[Node]] = {}
    for a, b, _sign, k in placed_forks:
        branch_nodes_by_fork[k] = sorted(
            (n for n in region.nodes if n.lane != 0 and a < n.depth < b and _fork_of(n, placed_forks) == k),
            key=lambda n: n.depth,
        )

    for a, b, _sign, k in placed_forks:
        main_segment = [main_by_depth[d] for d in range(a + 1, b)]
        inserted_branch = branch_nodes_by_fork[k]
        for branch in (main_segment, inserted_branch):
            interior_waypoints = [n for n in branch if n.kind == "waypoint"]
            if interior_waypoints:
                target = min(interior_waypoints, key=lambda n: n.depth)
                place(target, _choose_kind(remaining, has_node))

    # Step 11: free placements.
    counters = {"merchant": 0, "treasure": 0, "event": 0}
    while any(remaining[kind] > 0 for kind in _PLACEMENT_KINDS):
        pool = [n for n in candidates if n.kind == "waypoint"]
        if not pool:
            break
        kind = _choose_kind(remaining, has_node)
        idx = streams.draw("place_" + kind, 0, len(pool) - 1, counters[kind])
        place(pool[idx], kind)
        counters[kind] += 1


def _fork_of(node: Node, placed_forks) -> int | None:
    for a, b, _sign, k in placed_forks:
        if a < node.depth < b:
            return k
    return None


# --------------------------------------------------------------------------
# §4.3 -- biome bands.
# --------------------------------------------------------------------------


def _assign_biomes(streams: Streams, levels, params, n_legs: int) -> list[dict]:
    """Steps 12-14. Returns `biome_bands` as `[{"from_depth", "to_depth",
    "biome": <ordinal>}, ...]` (the ordinal, not yet the string id -- names
    are resolved to `contract.BIOMES[...].id` by the caller once the list is
    final, matching the document field).
    """
    w = biomes.weights(levels, params)
    band_ranges = biomes.bands(streams, n_legs)
    result: list[dict] = []
    previous: int | None = None
    for m, band in enumerate(band_ranges):
        ordinal = biomes.biome_of_band(streams, w, m, previous)
        result.append({"from_depth": band["from_depth"], "to_depth": band["to_depth"], "biome": ordinal})
        previous = ordinal
    return result


def _band_for_depth(biome_bands: list[dict], depth: int, n_legs: int) -> dict:
    for band in biome_bands:
        if band["from_depth"] <= depth < band["to_depth"]:
            return band
    if depth == n_legs:
        return biome_bands[-1]
    raise ValueError(f"_band_for_depth: depth {depth} not covered by any band")


# --------------------------------------------------------------------------
# §4.10 -- dens and gathers, from generator 1.1.0.
# --------------------------------------------------------------------------


def _tier(params) -> int:
    """The region's tier, which its boss's is (§4.5 step 21)."""
    return min(3, 1 + params.region_index // 3)


def _place_dens_and_gathers(
    streams: Streams, region: Region, placed_forks, biome_bands: list[dict], n_legs: int, params
) -> None:
    """Steps 14a and 14b. Dens and gathers take turns, so a road with one
    place left for a gather keeps it. Each takes a stop still plain: any but
    the entrance, a fork or a rejoin, the first and the last of the road
    included, which steps 10 and 11 never fill and no shortcut passes by."""
    joins = {depth for a, b, _sign, _k in placed_forks for depth in (a, b)}
    stops = [
        n for n in sorted(region.nodes, key=lambda n: n.ordinal)
        if n.kind == "waypoint" and n.depth >= 1 and n.depth not in joins
    ]

    def biome(node: Node) -> str:
        return contract.BIOMES[_band_for_depth(biome_bands, node.depth, n_legs)["biome"]].id

    def lives_at(node: Node) -> tuple[contract.Species, ...]:
        return contract.eligible_species(biome(node), _tier(params), region.generator)

    n_den = streams.draw("n_den", params.den_min, params.den_max)
    n_gather = streams.draw("n_gather", params.gather_min, params.gather_max)
    for i in range(max(n_den, n_gather)):
        homes = [n for n in stops if n.kind == "waypoint" and lives_at(n)]
        if i < n_den and homes:
            node = homes[streams.draw("place_den", 0, len(homes) - 1, i)]
            eligible = lives_at(node)
            node.kind = "den"
            node.species = eligible[streams.draw("den_species", 0, len(eligible) - 1, i)].id
        plain = [n for n in stops if n.kind == "waypoint"]
        if i < n_gather and plain:
            node = plain[streams.draw("place_gather", 0, len(plain) - 1, i)]
            tables = contract.gather_tables(biome(node))
            node.kind = "gather"
            node.gather_table = tables[streams.draw("gather_table", 0, len(tables) - 1, i)]


# --------------------------------------------------------------------------
# §4.4 -- costs, lengths and geometry.
# --------------------------------------------------------------------------


def _assign_costs(streams: Streams, region: Region, params) -> None:
    """Step 15, in `leg_ordinal` order (every leg is still a road leg at this
    point -- shortcuts are step 19).
    """
    for leg in sorted(region.legs, key=lambda l: l.ordinal):
        leg.cost_mp = streams.draw("cost", params.leg_cost_min, params.leg_cost_max, leg.ordinal)
        leg.length_m = leg.cost_mp * params.metres_per_mp


def _main_path_geometry(streams: Streams, region: Region, n_legs: int) -> None:
    """Step 16: the heading walk. `n_0.road` is already `(0, 0, 0)`.

    The main-path leg `n_j -> n_{j+1}` is looked up by ordinal (`region.legs[j]`,
    valid because `_build_skeleton` appends the `n_legs` main-path legs first,
    in order, before any fork's branch legs) rather than by `from_id`: a
    fork's first branch leg (`n_a -> br_{a+1}`) shares its `from_id` with the
    main-path leg leaving the same node, so a `{from_id: leg}` dict would
    silently pick whichever of the two a dict comprehension visits last.
    """
    main_by_depth = {n.depth: n for n in region.nodes if n.lane == 0}
    theta = 0
    for j in range(n_legs):
        from_node = main_by_depth[j]
        to_node = main_by_depth[j + 1]
        leg = region.legs[j]
        assert leg.ordinal == j and leg.from_id == from_node.id and leg.to_id == to_node.id
        heading_draw = streams.draw("heading", -25, 25, j)
        theta = _clamp(theta + heading_draw, -60, 60)
        length_mm = leg.length_m * 1000
        x, z = road.heading_step(from_node.road[0], from_node.road[2], length_mm, theta)
        g = 100 * leg.length_m
        climb = streams.draw("climb", -g, g, j)
        y = from_node.road[1] + climb
        to_node.road = (x, y, z)


def _branch_geometry(region: Region, placed_forks) -> None:
    """Step 18's node-position half (the leg-geometry half is done uniformly
    for every road leg by `_leg_geometry`, see module-level note there): each
    branch node offset 12 m sideways from its main-path counterpart, along
    the left-perpendicular of the neighbouring main-path chord. No draw.
    """
    main_by_depth = {n.depth: n for n in region.nodes if n.lane == 0}
    for a, b, sign, k in placed_forks:
        branch = sorted(
            (n for n in region.nodes if n.lane != 0 and a < n.depth < b and _fork_of(n, placed_forks) == k),
            key=lambda n: n.depth,
        )
        for n in branch:
            i = n.depth - a
            prev_road = main_by_depth[a + i - 1].road
            next_road = main_by_depth[a + i + 1].road
            x_axis = road.left_perp(prev_road, next_road)
            base = main_by_depth[a + i].road
            n.road = (mm(base[0] + sign * 20_000 * x_axis[0]), base[1], mm(base[2] + sign * 20_000 * x_axis[2]))


def _leg_geometry(streams: Streams, leg: Leg, from_node: Node, to_node: Node) -> None:
    """Steps 17/18's shared control-point-and-sample computation, applied
    uniformly to every road leg once every node has its final `road` position
    (main-path via `_main_path_geometry`, branch via `_branch_geometry`).
    This reordering is licensed by §4.0: every draw here is keyed by the
    leg's own `leg_ordinal` (and `i`), so which leg is processed first never
    changes any result -- only the *sequential*, running-`theta` heading walk
    of step 16 has an order the contract requires, and that already ran.

    Step 17's `wiggle` draw is taken only for a main-path leg (`from_node`
    and `to_node` both lane 0); a branch leg (either endpoint lane != 0) gets
    the pure lerp control points step 18 specifies "with **no wiggle**" --
    the draw itself is never taken for one, not merely discarded, since the
    contract names no such draw for a branch leg at all.
    """
    is_branch = from_node.lane != 0 or to_node.lane != 0
    x_leg = road.left_perp(from_node.road, to_node.road)
    points: list[tuple[int, int, int]] = [from_node.road]
    for i in (1, 2):
        base = tuple(from_node.road[c] + (to_node.road[c] - from_node.road[c]) * (i / 3) for c in range(3))
        if is_branch:
            p = base
        else:
            wiggle = streams.draw("wiggle", -3000, 3000, leg.ordinal, i)
            p = tuple(base[c] + wiggle * x_leg[c] for c in range(3))
        points.append(tuple(mm(v) for v in p))
    points.append(to_node.road)
    leg.control_mm = tuple(points)
    samples_arr = road.samples(leg.control_mm)
    arc_arr = road.arc_table(samples_arr)
    leg.samples = tuple(tuple(int(c) for c in row) for row in samples_arr)
    leg.arc_table = tuple(int(v) for v in arc_arr)


# --------------------------------------------------------------------------
# §4.5 -- shortcuts and the boss.
# --------------------------------------------------------------------------


def _add_shortcuts(streams: Streams, region: Region, n_legs: int, params) -> None:
    """Step 19. Appends accepted shortcut legs (kind `shortcut`) to
    `region.legs`, each geometrised immediately (no separate uniform pass,
    since a shortcut's `X` offsets need the main path's road positions,
    already final by this point).
    """
    main_by_depth = {n.depth: n for n in region.nodes if n.lane == 0}
    # The main-path road legs, indexed by ordinal (== their from-depth):
    # `region.legs[0:n_legs]` by construction (`_build_skeleton` appends them
    # first, in order, before any fork's branch legs). A `{from_id: leg}`
    # dict would be wrong here for the same reason `_main_path_geometry`
    # avoids one: a fork's first branch leg can share its `from_id` with the
    # main-path leg leaving the same node.
    main_leg_by_depth = list(region.legs[:n_legs])
    n_short = streams.draw("n_shortcut", 0, params.shortcuts_max)
    accepted_shortcuts: list[tuple[int, int]] = []
    next_leg_ordinal = max(leg.ordinal for leg in region.legs) + 1

    for k in range(n_short):
        for _attempt in range(8):
            length = streams.draw("short_len", 2, 3, k)
            d = streams.draw("short_at", 1, n_legs - length - 1, k)
            seg_nodes = list(range(d, d + length + 1))
            interior = seg_nodes[1:-1]
            interior_ok = all(
                main_by_depth[dep].kind == "waypoint"
                and len(incoming_legs(region, main_by_depth[dep].id, kind="road")) == 1
                and len(outgoing_legs(region, main_by_depth[dep].id, kind="road")) == 1
                for dep in interior
            )
            if not interior_ok:
                continue
            all_nodes = set(seg_nodes)
            disjoint = all(
                not (all_nodes & (set(range(pd, pd + pl + 1)))) for pd, pl in accepted_shortcuts
            )
            if not disjoint:
                continue

            from_node = main_by_depth[d]
            to_node = main_by_depth[d + length]
            bypassed = main_leg_by_depth[d : d + length]
            cost_mp = max(params.leg_cost_min, (2 * sum(l.cost_mp for l in bypassed) + 2) // 5)
            length_m = cost_mp * params.metres_per_mp

            control_points: list[tuple[int, int, int]] = [from_node.road]
            for i in range(1, length):
                dep = d + i
                prev_road = main_by_depth[dep - 1].road
                next_road = main_by_depth[dep + 1].road
                x_axis = road.left_perp(prev_road, next_road)
                base = main_by_depth[dep].road
                control_points.append(
                    (mm(base[0] - 36_000 * x_axis[0]), base[1], mm(base[2] - 36_000 * x_axis[2]))
                )
            control_points.append(to_node.road)

            candidate_leg = Leg(
                ordinal=next_leg_ordinal, id=f"leg{next_leg_ordinal}", from_id=from_node.id, to_id=to_node.id,
                kind="shortcut", cost_mp=cost_mp, length_m=length_m, control_mm=tuple(control_points),
            )
            samples_arr = road.samples(candidate_leg.control_mm)
            arc_arr = road.arc_table(samples_arr)
            candidate_leg.samples = tuple(tuple(int(c) for c in row) for row in samples_arr)
            candidate_leg.arc_table = tuple(int(v) for v in arc_arr)

            region.legs.append(candidate_leg)
            if not reveal_guard(region, params) or not _shortcut_clears_road_04(candidate_leg, region):
                region.legs.pop()
                continue

            gate_skill_idx = streams.draw_weighted("gate_skill", params.gate_weights, k)
            gate_level = params.gate_ladder[streams.draw("gate_level", 0, len(params.gate_ladder) - 1, k)]
            candidate_leg.gate = (contract.SKILL_IDS[gate_skill_idx], gate_level)

            accepted_shortcuts.append((d, length))
            next_leg_ordinal += 1
            break
        # else: after 8 rejected attempts, shortcut k is skipped.


# --------------------------------------------------------------------------
# §4.7 -- music gains.
# --------------------------------------------------------------------------

# (No local helper needed: `weather.music_gains(levels)` is called directly.)


# --------------------------------------------------------------------------
# §4.8 -- names, ids, chart and output.
# --------------------------------------------------------------------------


def _assign_names_and_ids(
    streams: Streams, region: Region, biome_bands: list[dict], boss: contract.Boss, n_legs: int
) -> None:
    """Step 22, mutating `region.nodes`/`region.legs` in place: real names
    and ids replace every placeholder, in `node_ordinal` order for nodes then
    `leg_ordinal` order for legs. Node ids and leg ids are treated as
    separate collision namespaces (Appendix B lists `nodes[]` and `legs[]`
    as distinct arrays and nothing in §9.2 says otherwise) -- a resolved
    ambiguity, reported rather than assumed silently.
    """
    id_map: dict[str, str] = {}
    taken_node_ids: set[str] = set()

    for node in sorted(region.nodes, key=lambda n: n.ordinal):
        if node.kind == "boss":
            node.name = boss.name
            new_id = copy_mod.boss_node_id(boss)
        else:
            band = _band_for_depth(biome_bands, node.depth, n_legs)
            biome = contract.BIOMES[band["biome"]]
            node.name = copy_mod.name_for(streams, node.ordinal, node.kind, biome, node.gather_table)
            new_id = copy_mod.id_for(node.name, taken_node_ids)
        id_map[node.id] = new_id
        taken_node_ids.add(new_id)
        node.id = new_id

    for leg in region.legs:
        leg.from_id = id_map[leg.from_id]
        leg.to_id = id_map[leg.to_id]

    taken_leg_ids: set[str] = set()
    for leg in sorted(region.legs, key=lambda l: l.ordinal):
        new_id = copy_mod.leg_id(leg.from_id, leg.to_id, leg.kind, taken_leg_ids)
        taken_leg_ids.add(new_id)
        leg.id = new_id


# --------------------------------------------------------------------------
# The public entry point.
# --------------------------------------------------------------------------


RESEED_ATTEMPTS = 8


def reseed(seed: int, k: int) -> int:
    """§4.8 step 25: `fnv1a64(seed ‖ "reseed" ‖ k)`, the seed of retry `k`."""
    return fnv1a64(stream_key_bytes(int(seed) & MASK, "reseed", (k,)))


def generate(seed: int, levels, params=None, version: str = "1.0.0") -> Region:
    """`generate(seed, levels, params) -> region document` (§4), by the rules
    of generator `version` (§8.3): `params` are that version's own, and its
    Appendix A defaults when absent. An unknown version is a `ValueError`,
    and so are parameters another version records. Executes
    §4.0-§4.8 in the order written and validates (§12). An attempt that fails
    a MUST is discarded and retried under `reseed(seed, k)`, k = 1..7 (§4.8
    step 25, amended 2026-09-22); the first passing attempt is returned, and
    `GenerationError` from the last attempt is raised if none passes.
    `levels` is the 15-int skill-level vector in character contract §2.1
    order (`contract.SKILL_IDS` here).
    """
    if version not in contract.PARAMS_BY_GENERATOR:
        raise ValueError(f"generate: no generator {version!r} (have {sorted(contract.PARAMS_BY_GENERATOR)})")
    if params is None:
        params = contract.PARAMS_BY_GENERATOR[version]()
    if type(params) is not contract.PARAMS_BY_GENERATOR[version]:
        raise ValueError(f"generate: {type(params).__name__} are not generator {version}'s parameters")
    try:
        return _attempt(seed, levels, params, version)
    except GenerationError as first:
        refusal = first
    for k in range(1, RESEED_ATTEMPTS):
        try:
            return _attempt(reseed(seed, k), levels, params, version)
        except GenerationError as exc:
            refusal = exc
    raise refusal


def _attempt(seed: int, levels, params, version: str = "1.0.0") -> Region:
    """One attempt of §4.0-§4.8 under `seed`; raises `GenerationError` if the
    region fails a MUST."""
    streams = Streams(seed)
    levels = tuple(int(v) for v in levels)

    # §4.1 steps 1-4.
    nodes, legs, n_legs, placed_forks = _build_skeleton(streams, params)
    region = Region(
        contract=contract.GENERATOR_CONTRACTS[version], generator=version, id="", name="",
        seed="", levels=levels, params=params, biome_bands=[], nodes=nodes, legs=legs,
    )

    # §4.2 steps 5-11.
    _campfire_gaps(region, params, n_legs)
    _place_kinds(streams, region, n_legs, placed_forks, params)

    # §4.3 steps 12-14.
    biome_bands = _assign_biomes(streams, levels, params, n_legs)

    # §4.10 steps 14a and 14b.
    if version != "1.0.0":
        _place_dens_and_gathers(streams, region, placed_forks, biome_bands, n_legs, params)

    # §4.4 steps 15-18.
    _assign_costs(streams, region, params)
    _main_path_geometry(streams, region, n_legs)
    _branch_geometry(region, placed_forks)
    for leg in sorted((l for l in region.legs if l.kind == "road"), key=lambda l: l.ordinal):
        from_node = node_by_id(region, leg.from_id)
        to_node = node_by_id(region, leg.to_id)
        _leg_geometry(streams, leg, from_node, to_node)

    # §4.5 steps 19-21.
    _add_shortcuts(streams, region, n_legs, params)
    boss = bosses.pick(params.region_index)

    # §4.6/§4.7: weather is not part of the stored document (it is a runtime,
    # per-day composer input, §4.6); music is.
    music = weather.music_gains(levels)

    # §4.8 step 22.
    _assign_names_and_ids(streams, region, biome_bands, boss, n_legs)
    region.biome_bands = [
        {"from_depth": b["from_depth"], "to_depth": b["to_depth"], "biome": contract.BIOMES[b["biome"]].id}
        for b in biome_bands
    ]
    region.name = copy_mod.region_name(streams, contract.BIOMES[biome_bands[0]["biome"]])
    region.boss = {"id": boss.id, "node": node_by_id(region, graph_boss_id(region)).id}
    region.music = music

    # §4.8 step 23.
    positions, content_size = chart_layout(region, streams)
    for node in region.nodes:
        node.position = (positions[node.id]["x"], positions[node.id]["y"])
    region.content_size = content_size

    # §4.8 step 24.
    seed_int = int(seed) & MASK
    seed_hex = f"{seed_int:016x}"
    region.seed = seed_hex
    region.id = f"region_{seed_hex}"

    # §4.8 step 25: validate.
    failures = _validate(region, params)
    if failures:
        raise GenerationError(
            f"generate(seed={seed}): {len(failures)} check(s) failed:\n" + "\n".join(failures),
            region, failures,
        )
    return region


# --------------------------------------------------------------------------
# §12 conformance checks this module can run against a single generated
# region, standing in for `validate.py` (see module docstring).
# --------------------------------------------------------------------------


def _validate(region: Region, params) -> list[str]:
    failures: list[str] = []
    failures += _check_road(region, params)
    failures += _check_graph(region, params)
    failures += _check_bio(region)
    return failures


def _main_leg_ids(region: Region) -> set[str]:
    """The road legs directly on the main path (lane 0 at both ends, depths
    exactly one apart) -- the "main-path road legs" W-ROAD-02's 15% check
    binds; a fork's inserted branch legs are exempt (§4.4 step 18).
    """
    result = set()
    for leg in region.legs:
        if leg.kind != "road":
            continue
        from_node = node_by_id(region, leg.from_id)
        to_node = node_by_id(region, leg.to_id)
        if from_node.lane == 0 and to_node.lane == 0 and to_node.depth == from_node.depth + 1:
            result.add(leg.id)
    return result


def _check_road(region: Region, params) -> list[str]:
    failures: list[str] = []
    main_leg_ids = _main_leg_ids(region)

    for leg in region.legs:
        pts = leg.samples
        # W-ROAD-01: grade <= 0.15 mm/mm between consecutive samples.
        for i in range(1, len(pts)):
            ax, ay, az = pts[i - 1]
            bx, by, bz = pts[i]
            horiz = math.sqrt(float((bx - ax) ** 2 + (bz - az) ** 2))
            dy = abs(by - ay)
            if horiz == 0:
                if dy != 0:
                    failures.append(f"W-ROAD-01: leg {leg.id!r} sample {i} has zero horizontal run but dy={dy}")
                continue
            if dy > 0.15 * horiz:
                failures.append(f"W-ROAD-01: leg {leg.id!r} sample {i} grade {dy / horiz:.4f} > 0.15")

        # W-ROAD-03: consecutive samples >= 100mm apart in XZ.
        for i in range(1, len(pts)):
            ax, _ay, az = pts[i - 1]
            bx, _by, bz = pts[i]
            horiz = math.sqrt(float((bx - ax) ** 2 + (bz - az) ** 2))
            if horiz < 100:
                failures.append(f"W-ROAD-03: leg {leg.id!r} samples {i - 1}/{i} only {horiz:.1f}mm apart")

        # W-ROAD-02a: control points start/end on their nodes.
        from_node = node_by_id(region, leg.from_id)
        to_node = node_by_id(region, leg.to_id)
        if tuple(leg.control_mm[0]) != tuple(from_node.road):
            failures.append(f"W-ROAD-02: leg {leg.id!r} control_mm[0] != from-node road")
        if tuple(leg.control_mm[-1]) != tuple(to_node.road):
            failures.append(f"W-ROAD-02: leg {leg.id!r} control_mm[-1] != to-node road")

        # W-ROAD-02b: arc_mm equals the recomputed arc.
        recomputed = road.arc_table(np.asarray(leg.samples, dtype=np.int64))
        if int(recomputed[-1]) != leg.arc_mm:
            failures.append(f"W-ROAD-02: leg {leg.id!r} arc_mm {leg.arc_mm} != recomputed {int(recomputed[-1])}")

        # W-ROAD-02c: main-path road legs within 15% of length_m * 1000.
        if leg.id in main_leg_ids:
            nominal = leg.length_m * 1000
            if nominal > 0 and abs(leg.arc_mm - nominal) > 0.15 * nominal:
                failures.append(
                    f"W-ROAD-02: main-path leg {leg.id!r} arc_mm {leg.arc_mm} not within 15% of {nominal}"
                )

    failures += _check_road_separation(region)
    return failures


def _road_04_min_dist(leg_a: Leg, leg_b: Leg) -> float | None:
    """The minimum XZ distance between `leg_a`'s and `leg_b`'s samples, or
    `None` if the pair shares a node: a leg touching the other at either
    endpoint is treated as exempt over its entire length here, not just the
    shared-node near half §13.14 actually grants (see `validate._road_04`,
    the literal row) -- looser than the literal rule for a shared-node pair,
    not stricter, so a candidate this accepts is not guaranteed to also
    clear the literal check for that pair's far half. Used only by
    `_shortcut_clears_road_04` below, as a cheap early reject during
    shortcut-acceptance search for the common (non-shared-node) case; the
    literal check `_check_road_separation` runs on the *finished* region
    regardless (delegating to `validate._road_04`) and `generate()` raises
    on it failing, so a shortcut this pre-filter wrongly let through is
    still caught there -- rejecting generation rather than the one
    shortcut, which is why this is not the final §12 gate itself. Never
    observed across the 200-seed default-parameter sweep W-GEN-01 checks.
    """
    if {leg_a.from_id, leg_a.to_id} & {leg_b.from_id, leg_b.to_id}:
        return None
    s1 = np.asarray(leg_a.samples, dtype=np.float64)
    s2 = np.asarray(leg_b.samples, dtype=np.float64)
    dx = s1[:, None, 0] - s2[None, :, 0]
    dz = s1[:, None, 2] - s2[None, :, 2]
    return float(np.sqrt((dx * dx + dz * dz).min()))


def _check_road_separation(region: Region) -> list[str]:
    """W-ROAD-04, delegated to `validate._road_04` -- the literal row, with
    the shared-node exemption limited to the near half of each leg (§13.14) --
    so there is exactly one implementation of this check, not two that can
    disagree (see `validate.py`'s module docstring and `validate._road_04`'s
    own; a prior version of this function reimplemented the row with the
    exemption §13.14 rejected, a whole shared leg rather than just its near
    half, which let generation accept regions the real check then failed).
    Imported locally to avoid a module-load cycle: `validate.py` already
    imports this module at the top level.
    """
    from . import validate as validate_mod

    finding = validate_mod._road_04(region)[0]
    return [] if finding.ok else list(finding.measured)


def _shortcut_clears_road_04(candidate: Leg, region: Region) -> bool:
    """§4.5 step 19's road-separation acceptance test: the candidate shortcut
    (already appended to `region.legs`) must be >= 4000mm in XZ from every
    leg it does not share a node with -- `_road_04_min_dist`'s whole-leg-
    exempt distance (see its own docstring on the gap this leaves for a
    shared-node pair's far half, caught instead by `_check_road_separation`
    on the finished region). Run early so a candidate that would fail it
    (e.g. passing within 4000mm of a fork's branch with no node in common)
    is rejected and retried like any other step-19 rejection, rather than
    surfacing as a W-ROAD-04 failure after the fact.
    """
    for leg in region.legs:
        if leg is candidate:
            continue
        min_dist = _road_04_min_dist(candidate, leg)
        if min_dist is not None and min_dist < 4000.0:
            return False
    return True


def _check_graph(region: Region, params) -> list[str]:
    failures: list[str] = []

    # W-GRAPH-01: one entrance, one boss sink, all connected both ways, DAG.
    try:
        entrance = graph_entrance_id(region)
    except ValueError as exc:
        failures.append(f"W-GRAPH-01: {exc}")
        entrance = None
    try:
        boss = graph_boss_id(region)
    except ValueError as exc:
        failures.append(f"W-GRAPH-01: {exc}")
        boss = None
    if not is_dag(region):
        failures.append("W-GRAPH-01: region is not acyclic")
    if entrance is not None and boss is not None:
        forward = {entrance}
        frontier = {entrance}
        adj: dict[str, list[str]] = {}
        radj: dict[str, list[str]] = {}
        for leg in region.legs:
            adj.setdefault(leg.from_id, []).append(leg.to_id)
            radj.setdefault(leg.to_id, []).append(leg.from_id)
        while frontier:
            nxt = {v for u in frontier for v in adj.get(u, []) if v not in forward}
            forward |= nxt
            frontier = nxt
        backward = {boss}
        frontier = {boss}
        while frontier:
            nxt = {u for v in frontier for u in radj.get(v, []) if u not in backward}
            backward |= nxt
            frontier = nxt
        all_ids = {n.id for n in region.nodes}
        if forward != all_ids:
            failures.append(f"W-GRAPH-01: {all_ids - forward} not reachable from entrance")
        if backward != all_ids:
            failures.append(f"W-GRAPH-01: {all_ids - backward} cannot reach the boss")

    # W-GRAPH-02: boss has the greatest depth; depths consistent with graph.depths.
    computed_depths = graph_depths(region)
    stored_depths = {n.id: n.depth for n in region.nodes}
    if computed_depths != stored_depths:
        failures.append("W-GRAPH-02: stored node depths disagree with graph.depths")
    if boss is not None and stored_depths:
        max_depth = max(stored_depths.values())
        if stored_depths.get(boss) != max_depth:
            failures.append("W-GRAPH-02: boss does not have the greatest depth")

    # W-GRAPH-03: at most 2 forks, each with 2 branches, both interiors
    # non-empty of non-waypoint nodes.
    fork_nodes = graph_forks(region)
    rejoin_nodes = set(graph_rejoins(region))
    if len(fork_nodes) > 2:
        failures.append(f"W-GRAPH-03: {len(fork_nodes)} forks > 2")
    for fork in fork_nodes:
        outs = outgoing_legs(region, fork, kind="road")
        if len(outs) != 2:
            failures.append(f"W-GRAPH-03: fork {fork!r} has {len(outs)} outgoing road legs, expected 2")
            continue
        for leg in outs:
            interior: list[str] = []
            cur = leg.to_id
            while cur not in rejoin_nodes:
                interior.append(cur)
                nxt = outgoing_legs(region, cur, kind="road")
                if len(nxt) != 1:
                    break
                cur = nxt[0].to_id
            if not any(node_by_id(region, nid).kind != "waypoint" for nid in interior):
                failures.append(f"W-GRAPH-03: fork {fork!r} branch via {leg.id!r} has no non-waypoint interior node")

    # W-GRAPH-04: campfire spacing, kind counts, longest-path length.
    kind_counts: dict[str, int] = {}
    for n in region.nodes:
        kind_counts[n.kind] = kind_counts.get(n.kind, 0) + 1
    if not (1 <= kind_counts.get("merchant", 0) <= 2):
        failures.append(f"W-GRAPH-04: merchant count {kind_counts.get('merchant', 0)} not in [1, 2]")
    if not (1 <= kind_counts.get("treasure", 0) <= 3):
        failures.append(f"W-GRAPH-04: treasure count {kind_counts.get('treasure', 0)} not in [1, 3]")
    if not (1 <= kind_counts.get("event", 0) <= 3):
        failures.append(f"W-GRAPH-04: event count {kind_counts.get('event', 0)} not in [1, 3]")
    if stored_depths:
        n_legs = max(stored_depths.values())
        if not (params.legs_min <= n_legs <= params.legs_max):
            failures.append(f"W-GRAPH-04: longest path {n_legs} not in [{params.legs_min}, {params.legs_max}]")
    for path in graph_paths(region):
        legs_since = 0
        first_campfire_at: int | None = None
        for i in range(1, len(path)):
            node = node_by_id(region, path[i])
            if node.kind == "campfire":
                if first_campfire_at is None:
                    first_campfire_at = i
                legs_since = 0
                continue
            legs_since += 1
            if legs_since > params.camp_gap_max:
                failures.append(f"W-GRAPH-04: path through {path[i]!r} exceeds camp_gap_max without a campfire")
        if first_campfire_at is None or first_campfire_at > params.camp_first_max:
            failures.append("W-GRAPH-04: no campfire within camp_first_max of the entrance on some path")
    if isinstance(params, contract.GenParams110):
        failures += _check_dens_and_gathers(region, params, kind_counts)

    # W-GRAPH-05: shortcut interiors are plain waypoints, never end at the
    # boss, no shared nodes between shortcuts, cost less than the bypassed path.
    shortcuts = [leg for leg in region.legs if leg.kind == "shortcut"]
    seen_nodes: set[str] = set()
    for sc in shortcuts:
        if sc.to_id == boss:
            failures.append(f"W-GRAPH-05: shortcut {sc.id!r} ends at the boss")
        if sc.from_id in seen_nodes or sc.to_id in seen_nodes:
            failures.append(f"W-GRAPH-05: shortcut {sc.id!r} shares a node with another shortcut")
        seen_nodes.add(sc.from_id)
        seen_nodes.add(sc.to_id)
        bypass_path = _road_path_ids(region, sc.from_id, sc.to_id)
        if bypass_path is None:
            failures.append(f"W-GRAPH-05: shortcut {sc.id!r} bypasses no road path")
        else:
            for nid in bypass_path[1:-1]:
                n = node_by_id(region, nid)
                if n.kind != "waypoint":
                    failures.append(f"W-GRAPH-05: shortcut {sc.id!r} interior node {nid!r} is not a plain waypoint")
            bypassed_cost = sum(
                l.cost_mp for l in region.legs
                if l.kind == "road" and l.from_id in bypass_path[:-1] and l.to_id in bypass_path[1:]
                and bypass_path.index(l.to_id) == bypass_path.index(l.from_id) + 1
            )
            if sc.cost_mp >= bypassed_cost:
                failures.append(f"W-GRAPH-05: shortcut {sc.id!r} cost {sc.cost_mp} >= bypassed cost {bypassed_cost}")

    # W-GRAPH-06: the reveal guard.
    if not reveal_guard(region, params):
        failures.append("W-GRAPH-06: reveal guard violated")

    return failures


def _check_dens_and_gathers(region: Region, params, kind_counts: dict[str, int]) -> list[str]:
    """What §4.10 adds to W-GRAPH-04 from generator 1.1.0: the boss's campfire
    gap, how many dens and gathers, and that each holds something its own
    band has. A den or gather count under its minimum is no failure: the
    candidates ran out."""
    failures: list[str] = []
    n_legs = max(n.depth for n in region.nodes)
    for kind, most in (("den", params.den_max), ("gather", params.gather_max)):
        if kind_counts.get(kind, 0) > most:
            failures.append(f"W-GRAPH-04: {kind} count {kind_counts[kind]} > {most}")
    for n in region.nodes:
        if n.kind == "campfire" and n.depth > n_legs - params.boss_camp_gap_min:
            failures.append(f"W-GRAPH-04: campfire {n.id!r} is within boss_camp_gap_min of the boss")
        if n.kind not in ("den", "gather"):
            if n.species is not None or n.gather_table is not None:
                failures.append(f"W-GRAPH-04: {n.kind} {n.id!r} holds what only a den or a gather does")
            continue
        band = next((b for b in region.biome_bands if b["from_depth"] <= n.depth < b["to_depth"]), None)
        if n.kind == "den":
            homes = () if band is None else contract.eligible_species(band["biome"], _tier(params), region.generator)
            if n.species not in {s.id for s in homes}:
                failures.append(f"W-GRAPH-04: den {n.id!r} holds {n.species!r}, which does not live there")
        elif band is None or n.gather_table not in contract.gather_tables(band["biome"]):
            failures.append(f"W-GRAPH-04: gather {n.id!r} holds {n.gather_table!r}, which its biome does not")
    return failures


def _road_path_ids(region: Region, a: str, b: str) -> list[str] | None:
    out_by_node: dict[str, list[Leg]] = {}
    for leg in sorted((l for l in region.legs if l.kind == "road"), key=lambda l: l.ordinal):
        out_by_node.setdefault(leg.from_id, []).append(leg)

    def dfs(node: str, acc: list[str]) -> list[str] | None:
        if node == b:
            return list(acc)
        for leg in out_by_node.get(node, []):
            acc.append(leg.to_id)
            found = dfs(leg.to_id, acc)
            if found is not None:
                return found
            acc.pop()
        return None

    return dfs(a, [a])


def _check_bio(region: Region) -> list[str]:
    failures: list[str] = []
    bands = region.biome_bands
    if not bands:
        return ["W-BIO-02: no biome bands"]
    if bands[0]["from_depth"] != 0:
        failures.append("W-BIO-02: first band does not start at depth 0")
    prev_to = bands[0]["from_depth"]
    prev_biome = None
    for band in bands:
        if band["from_depth"] != prev_to:
            failures.append(f"W-BIO-02: band gap/overlap at depth {band['from_depth']}")
        if band["to_depth"] - band["from_depth"] < 2:
            failures.append(f"W-BIO-02: band {band} has fewer than 2 legs")
        if prev_biome is not None and band["biome"] == prev_biome:
            failures.append(f"W-BIO-02: adjacent bands repeat biome {band['biome']!r}")
        prev_to = band["to_depth"]
        prev_biome = band["biome"]
    if region.nodes:
        n_legs = max(n.depth for n in region.nodes)
        if prev_to != n_legs:
            failures.append(f"W-BIO-02: last band ends at {prev_to}, expected {n_legs}")
    return failures
