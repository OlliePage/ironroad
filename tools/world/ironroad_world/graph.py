"""The region graph (world contract §3, Appendix B): the `Node`, `Leg` and
`Region` dataclasses a hand-authored or generated region is built from, and
the pure graph functions later modules need: depths, entrance→boss paths,
forks/rejoins, acyclicity, bounded reachability (§7 step 5's reveal), the
road-only path between two nodes, and the §4.5 step 20 reveal guard.

Nothing here draws randomness or touches `contract.py`'s registries beyond
looking up a biome by id (for the reveal guard's caller, `generate.py`, which
owns the draws). `Node`/`Leg`/`Region` are plain (mutable) dataclasses because
`generate.py` (Task 3) builds a region incrementally, field by field, exactly
in the order §4 specifies; `document.py`'s region ⇄ dict conversion (a later
task) maps these field names onto Appendix B's JSON schema.
"""

from __future__ import annotations

import heapq
import math
from dataclasses import dataclass, field

__all__ = [
    "Node",
    "Leg",
    "Region",
    "node_by_id",
    "leg_by_id",
    "entrance_id",
    "boss_id",
    "outgoing_legs",
    "incoming_legs",
    "depths",
    "paths",
    "forks",
    "rejoins",
    "is_dag",
    "reachable_within",
    "road_path",
    "reveal_guard",
]


@dataclass
class Node:
    """Appendix B `nodes[]` entry, plus `ordinal` (the `node_ordinal` §4.0
    streams key on; not itself a document field). `position` is the chart
    position (§7); it is `None` until `layout.chart` fills it in.
    """

    ordinal: int
    id: str
    kind: str
    depth: int
    lane: int
    name: str
    road: tuple[int, int, int]
    position: tuple[int, int] | None = None
    # §4.10, from generator 1.1.0: what lives in a den, and what a gather holds.
    species: str | None = None
    gather_table: str | None = None


@dataclass
class Leg:
    """Appendix B `legs[]` entry, plus `ordinal` (the `leg_ordinal` streams key
    on) and the road sampler's output (§1.3) cached here once computed:
    `samples` (the polyline of integer `(x, y, z)` points) and `arc_table`
    (cumulative integer chord length; `arc_table[-1]` is `arc_mm`). Both are
    `()` until `road.samples`/`road.arc_table` populate them -- `Leg` itself
    never calls into `road.py` (no import cycle).
    """

    ordinal: int
    id: str
    from_id: str
    to_id: str
    kind: str  # "road" | "shortcut"
    cost_mp: int
    length_m: int
    control_mm: tuple[tuple[int, int, int], ...]
    gate: tuple[str, int] | None = None
    samples: tuple[tuple[int, int, int], ...] = ()
    arc_table: tuple[int, ...] = ()

    @property
    def arc_mm(self) -> int:
        return int(self.arc_table[-1]) if len(self.arc_table) else 0


@dataclass
class Region:
    """Appendix B's region document, as data. `levels`/`params` are `None`
    for a hand-authored region (`generator == "hand"`). `biome_bands` is a
    list of `{"from_depth": int, "to_depth": int, "biome": str}` dicts;
    `boss` is `{"id": str, "node": str}`; `content_size` is
    `{"width": int, "height": int}`; `music` is the four §4.7 per-mille ints.
    """

    contract: str
    generator: str
    id: str
    name: str
    seed: str
    levels: tuple[int, ...] | None
    params: object | None
    biome_bands: list[dict]
    nodes: list[Node]
    legs: list[Leg]
    boss: dict | None = None
    content_size: dict | None = None
    music: dict | None = None


# --------------------------------------------------------------------------
# Lookups.
# --------------------------------------------------------------------------


def node_by_id(region: Region, node_id: str) -> Node:
    for node in region.nodes:
        if node.id == node_id:
            return node
    raise KeyError(node_id)


def leg_by_id(region: Region, leg_id: str) -> Leg:
    for leg in region.legs:
        if leg.id == leg_id:
            return leg
    raise KeyError(leg_id)


def entrance_id(region: Region) -> str:
    """The unique node with no incoming leg of any kind (§2.1)."""
    has_incoming = {leg.to_id for leg in region.legs}
    candidates = [n.id for n in region.nodes if n.id not in has_incoming]
    if len(candidates) != 1:
        raise ValueError(f"entrance_id: expected exactly one node with no incoming leg, found {candidates!r}")
    return candidates[0]


def boss_id(region: Region) -> str:
    """The unique node with no outgoing leg of any kind (§2.1, §3.1)."""
    has_outgoing = {leg.from_id for leg in region.legs}
    candidates = [n.id for n in region.nodes if n.id not in has_outgoing]
    if len(candidates) != 1:
        raise ValueError(f"boss_id: expected exactly one node with no outgoing leg, found {candidates!r}")
    return candidates[0]


def outgoing_legs(region: Region, node_id: str, kind: str | None = None) -> list[Leg]:
    """Legs leaving `node_id`, ascending `leg_ordinal` (§4.0: "candidate lists
    are always in ascending node_ordinal"; the analogous convention for legs
    is creation order, i.e. `leg_ordinal`).
    """
    legs = [leg for leg in region.legs if leg.from_id == node_id and (kind is None or leg.kind == kind)]
    return sorted(legs, key=lambda leg: leg.ordinal)


def incoming_legs(region: Region, node_id: str, kind: str | None = None) -> list[Leg]:
    legs = [leg for leg in region.legs if leg.to_id == node_id and (kind is None or leg.kind == kind)]
    return sorted(legs, key=lambda leg: leg.ordinal)


# --------------------------------------------------------------------------
# depths -- §3.1: "the number of legs on the longest road path from the
# entrance". Computed independently of `Node.depth` (which the generator
# assigns as it builds the graph) so validation can check the two agree
# (W-GRAPH-02).
# --------------------------------------------------------------------------


def depths(region: Region) -> dict[str, int]:
    node_ids = [n.id for n in region.nodes]
    indeg: dict[str, int] = {nid: 0 for nid in node_ids}
    adj: dict[str, list[str]] = {nid: [] for nid in node_ids}
    for leg in region.legs:
        if leg.kind != "road":
            continue
        adj[leg.from_id].append(leg.to_id)
        indeg[leg.to_id] += 1

    depth: dict[str, int] = {nid: 0 for nid in node_ids}
    queue = [nid for nid in node_ids if indeg[nid] == 0]
    order: list[str] = []
    remaining = dict(indeg)
    qi = 0
    while qi < len(queue):
        u = queue[qi]
        qi += 1
        order.append(u)
        for v in adj[u]:
            remaining[v] -= 1
            if remaining[v] == 0:
                queue.append(v)
    for u in order:
        for v in adj[u]:
            if depth[u] + 1 > depth[v]:
                depth[v] = depth[u] + 1
    return depth


# --------------------------------------------------------------------------
# paths -- every entrance→boss path over road legs, DFS, legs taken in
# creation order at every node (§3.1, §4.2 step 5's "depth-first, taking
# outgoing legs in creation order").
# --------------------------------------------------------------------------


def paths(region: Region) -> list[list[str]]:
    """Every entrance→boss path as a list of node ids, depth-first, taking
    each node's outgoing road legs in ascending `leg_ordinal`.
    """
    entrance = entrance_id(region)
    boss = boss_id(region)
    out_by_node: dict[str, list[str]] = {}
    for leg in sorted((l for l in region.legs if l.kind == "road"), key=lambda l: l.ordinal):
        out_by_node.setdefault(leg.from_id, []).append(leg.to_id)

    result: list[list[str]] = []

    def dfs(node: str, acc: list[str]) -> None:
        if node == boss:
            result.append(list(acc))
            return
        for nxt in out_by_node.get(node, []):
            acc.append(nxt)
            dfs(nxt, acc)
            acc.pop()

    dfs(entrance, [entrance])
    return result


# --------------------------------------------------------------------------
# forks / rejoins -- §3.2: a fork has exactly 2 outgoing road legs; its
# rejoin is where the two branches meet again (2 incoming road legs).
# --------------------------------------------------------------------------


def forks(region: Region) -> list[str]:
    outdeg: dict[str, int] = {}
    for leg in region.legs:
        if leg.kind == "road":
            outdeg[leg.from_id] = outdeg.get(leg.from_id, 0) + 1
    return [n.id for n in region.nodes if outdeg.get(n.id, 0) == 2]


def rejoins(region: Region) -> list[str]:
    indeg: dict[str, int] = {}
    for leg in region.legs:
        if leg.kind == "road":
            indeg[leg.to_id] = indeg.get(leg.to_id, 0) + 1
    return [n.id for n in region.nodes if indeg.get(n.id, 0) == 2]


# --------------------------------------------------------------------------
# is_dag -- Kahn's algorithm over every leg (road and shortcut both connect
# forward, per §3.1's DAG requirement).
# --------------------------------------------------------------------------


def is_dag(region: Region) -> bool:
    node_ids = [n.id for n in region.nodes]
    indeg: dict[str, int] = {nid: 0 for nid in node_ids}
    adj: dict[str, list[str]] = {nid: [] for nid in node_ids}
    for leg in region.legs:
        adj.setdefault(leg.from_id, []).append(leg.to_id)
        indeg[leg.to_id] = indeg.get(leg.to_id, 0) + 1
    queue = [nid for nid in node_ids if indeg.get(nid, 0) == 0]
    visited = 0
    qi = 0
    while qi < len(queue):
        u = queue[qi]
        qi += 1
        visited += 1
        for v in adj.get(u, []):
            indeg[v] -= 1
            if indeg[v] == 0:
                queue.append(v)
    return visited == len(node_ids)


# --------------------------------------------------------------------------
# reachable_within -- §7 step 5(b): nodes reachable from `node` over at most
# `n_legs` legs of either kind, through legs that are not foreclosed
# (`foreclosed` a set/container of leg ids to treat as absent, §3.2).
# --------------------------------------------------------------------------


def reachable_within(
    region: Region,
    node: str,
    n_legs: int,
    foreclosed: object = frozenset(),
) -> set[str]:
    foreclosed_set = foreclosed if isinstance(foreclosed, (set, frozenset)) else set(foreclosed)
    adj: dict[str, list[str]] = {}
    for leg in region.legs:
        if leg.id in foreclosed_set:
            continue
        adj.setdefault(leg.from_id, []).append(leg.to_id)
    seen = {node}
    frontier = {node}
    for _ in range(n_legs):
        nxt: set[str] = set()
        for u in frontier:
            for v in adj.get(u, []):
                if v not in seen:
                    nxt.add(v)
        if not nxt:
            break
        seen |= nxt
        frontier = nxt
    return seen


# --------------------------------------------------------------------------
# road_path -- the road-only leg-id path from `a` to `b`, DFS, legs in
# creation order at every node (the same convention as `paths`). Used to find
# what a shortcut bypasses (W-GRAPH-05) and a node's connecting road route.
# Returns `None` if `b` is not reachable from `a` over road legs alone.
#
# DEVIATION from the plan's literal signature `road_path(a, b)`: this takes
# `region` explicitly (as every other function here does) since there is no
# graph to search without it -- `a`/`b` alone are just node ids.
# --------------------------------------------------------------------------


def road_path(region: Region, a: str, b: str) -> list[str] | None:
    if a == b:
        return []
    out_by_node: dict[str, list[Leg]] = {}
    for leg in sorted((l for l in region.legs if l.kind == "road"), key=lambda l: l.ordinal):
        out_by_node.setdefault(leg.from_id, []).append(leg)

    def dfs(node: str, acc: list[str]) -> list[str] | None:
        for leg in out_by_node.get(node, []):
            acc.append(leg.id)
            if leg.to_id == b:
                return list(acc)
            found = dfs(leg.to_id, acc)
            if found is not None:
                return found
            acc.pop()
        return None

    return dfs(a, [])


# --------------------------------------------------------------------------
# reveal_guard -- §4.5 step 20 / W-GRAPH-06: for every node v, every path
# from v over road legs and shortcuts whose total cost_mp <=
# params.largest_single_spend ends at a node with depth - depth(v) <=
# params.reveal_legs.
#
# Because a path's cost only grows along it (every leg cost_mp >= 1) and
# depth only grows along it (every leg -- road or shortcut -- runs from a
# lower-depth node to a higher-depth one), the set of nodes reachable from v
# "by some path with total cost <= budget" is exactly the set of nodes whose
# *minimum*-cost path from v costs <= budget: a higher-cost route to the same
# node adds no new depth value to check, and a lower-cost route is only
# easier to satisfy the budget with. So this checks, for every v, the
# min-cost distance (Dijkstra; all weights positive) to every node reachable
# within the budget, and rejects if any such node's depth exceeds
# depth(v) + reveal_legs.
# --------------------------------------------------------------------------


def reveal_guard(region: Region, params) -> bool:
    depth_of = {n.id: n.depth for n in region.nodes}
    adj: dict[str, list[tuple[str, int]]] = {}
    for leg in region.legs:
        adj.setdefault(leg.from_id, []).append((leg.to_id, leg.cost_mp))

    budget = params.largest_single_spend
    reveal_legs = params.reveal_legs

    for v in depth_of:
        best: dict[str, int] = {v: 0}
        heap: list[tuple[int, str]] = [(0, v)]
        while heap:
            cost, u = heapq.heappop(heap)
            if cost > best.get(u, math.inf):
                continue
            if cost > budget:
                continue
            if depth_of[u] - depth_of[v] > reveal_legs:
                return False
            for to_id, edge_cost in adj.get(u, []):
                nc = cost + edge_cost
                if nc <= budget and nc < best.get(to_id, math.inf):
                    best[to_id] = nc
                    heapq.heappush(heap, (nc, to_id))
    return True
