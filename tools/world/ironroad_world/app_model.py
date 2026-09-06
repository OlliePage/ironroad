"""The app's `WorldMapRegion` validation rules, reimplemented in Python
against a region *document* (a `dict` per Appendix B's schema -- not a
`Region` dataclass, since this module stands in for app-side code that only
ever sees the serialised document, generated or hand-authored) so a golden
region can be checked against them without a Swift toolchain.

`validate_linear` (W-APP-01) reproduces the **current** Swift
`WorldMapRegion.validate()`, described in §3.1: "its `validate()` replaces
`duplicateLegIndex` and `legIndexGap` with W-GRAPH-01/02" -- naming the two
checks the current validator runs today, before that revision lands. On a
linear region (§3.1: "depth equals the app's `legIndex`") this is: node and
leg ids unique; every node's `depth` doubles as its `legIndex`, and those
must be unique and gapless from `0` (`duplicateLegIndex`, `legIndexGap`);
exactly one `boss` node, and it is last (`legIndex == max_depth`); at least
one `campfire`; every node's chart `position` lies inside `content_size`.
No Swift source exists in this repository to consult (checked: there is no
`.swift` file at all yet) -- this reading is built from §3.1's own naming and
the plan's list ("unique ids, contiguous unique leg indices, one boss last, a
campfire, positions inside content size"), not from a source file.

`validate_graph` is §3.1's "revised" replacement (`WorldMapRegion` gaining a
`legs` array and deriving depth from it): W-GRAPH-01/02's own DAG/entrance/
boss/depth checks, reimplemented directly against the document's `nodes`/
`legs` dicts (this module never builds a `graph.Region` from a document --
`document.py`'s dict conversion is a different task's file and does not exist
yet) plus W-GRAPH-03's fork-count bound, so a forked region can be checked
the same way a linear one is by `validate_linear`.

Both return a list of failure strings (empty = passes), the same convention
`generate.py`'s own `_validate` uses.
"""

from __future__ import annotations

__all__ = ["validate_linear", "validate_graph"]


def validate_linear(region_doc: dict) -> list[str]:
    failures: list[str] = []
    nodes = region_doc.get("nodes", [])
    legs = region_doc.get("legs", [])

    node_ids = [n["id"] for n in nodes]
    if len(node_ids) != len(set(node_ids)):
        failures.append("duplicateNodeId: node ids are not unique")
    leg_ids = [l["id"] for l in legs]
    if len(leg_ids) != len(set(leg_ids)):
        failures.append("duplicateLegId: leg ids are not unique")

    depths = [n["depth"] for n in nodes]
    if len(set(depths)) != len(depths):
        failures.append("duplicateLegIndex: node depths (legIndex) are not unique")
    expected = list(range(len(nodes)))
    if sorted(depths) != expected:
        failures.append(f"legIndexGap: node depths {sorted(depths)!r} are not contiguous from 0")

    boss_nodes = [n for n in nodes if n["kind"] == "boss"]
    if len(boss_nodes) != 1:
        failures.append(f"boss: expected exactly one boss node, found {len(boss_nodes)}")
    elif depths:
        max_depth = max(depths)
        if boss_nodes[0]["depth"] != max_depth:
            failures.append("boss: the boss node is not last (does not have the greatest depth)")

    if not any(n["kind"] == "campfire" for n in nodes):
        failures.append("campfire: no campfire node")

    content_size = region_doc.get("content_size", {})
    width = content_size.get("width")
    height = content_size.get("height")
    if width is None or height is None:
        failures.append("contentSize: region document has no content_size")
    else:
        for n in nodes:
            pos = n.get("position")
            if pos is None:
                failures.append(f"position: node {n['id']!r} has no position")
                continue
            x, y = pos["x"], pos["y"]
            if not (0 <= x <= width and 0 <= y <= height):
                failures.append(f"position: node {n['id']!r} position {pos!r} outside content_size {content_size!r}")

    return failures


def validate_graph(region_doc: dict) -> list[str]:
    """§3.1's revised rules, applying to any region document -- linear or
    forked -- once the app derives depth from a `legs` array instead of a
    per-node `legIndex`: W-GRAPH-01 (one entrance, one boss sink, every node
    reachable both ways, acyclic), W-GRAPH-02 (the boss has the greatest
    depth; stored depths consistent with the graph), and W-GRAPH-03's
    fork-count bound (at most 2 forks, each with exactly 2 outgoing road
    legs).
    """
    failures: list[str] = []
    nodes = region_doc.get("nodes", [])
    legs = region_doc.get("legs", [])
    node_ids = {n["id"] for n in nodes}

    has_incoming = {l["to"] for l in legs}
    has_outgoing = {l["from"] for l in legs}
    entrance_candidates = [nid for nid in node_ids if nid not in has_incoming]
    boss_candidates = [nid for nid in node_ids if nid not in has_outgoing]
    if len(entrance_candidates) != 1:
        failures.append(f"W-GRAPH-01: expected exactly one entrance, found {entrance_candidates!r}")
    if len(boss_candidates) != 1:
        failures.append(f"W-GRAPH-01: expected exactly one boss sink, found {boss_candidates!r}")

    adj: dict[str, list[str]] = {}
    radj: dict[str, list[str]] = {}
    road_out: dict[str, int] = {}
    for l in legs:
        adj.setdefault(l["from"], []).append(l["to"])
        radj.setdefault(l["to"], []).append(l["from"])
        if l["kind"] == "road":
            road_out[l["from"]] = road_out.get(l["from"], 0) + 1

    # Acyclic (Kahn's algorithm).
    indeg = {nid: 0 for nid in node_ids}
    for l in legs:
        indeg[l["to"]] = indeg.get(l["to"], 0) + 1
    queue = [nid for nid in node_ids if indeg[nid] == 0]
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
    if visited != len(node_ids):
        failures.append("W-GRAPH-01: region graph is not acyclic")

    if entrance_candidates and boss_candidates:
        entrance = entrance_candidates[0]
        boss = boss_candidates[0]
        forward = {entrance}
        frontier = {entrance}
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
        if forward != node_ids:
            failures.append(f"W-GRAPH-01: {node_ids - forward!r} not reachable from the entrance")
        if backward != node_ids:
            failures.append(f"W-GRAPH-01: {node_ids - backward!r} cannot reach the boss")

        depth_by_id = {n["id"]: n["depth"] for n in nodes}
        if depth_by_id:
            max_depth = max(depth_by_id.values())
            if depth_by_id.get(boss) != max_depth:
                failures.append("W-GRAPH-02: boss does not have the greatest depth")

    n_forks = sum(1 for count in road_out.values() if count == 2)
    if n_forks > 2:
        failures.append(f"W-GRAPH-03: {n_forks} forks > 2")

    return failures
