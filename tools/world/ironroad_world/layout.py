"""The route map (world contract §7): the chart projection of a region graph
(`chart`) and the reveal set a chart shows the player (`reveal`, §7 step 5).

Nothing here draws randomness except `chart`'s own `chart_jitter` stream (§7
step 3); `reveal` is a pure function of the region graph and a spend log.
"""

from __future__ import annotations

from .graph import (
    Region,
    entrance_id,
    forks,
    leg_by_id,
    outgoing_legs,
    reachable_within,
)

__all__ = ["chart", "reveal"]

# §7 step 2: lane -> chart x. Lane 0 is the main path at x = 512; a fork's
# inserted branch is +1 (x = 662, even fork index) or -1 (x = 362, odd).
_LANE_X: dict[int, int] = {0: 512, 1: 662, -1: 362}


def chart(region: Region, streams) -> tuple[dict[str, dict[str, int]], dict[str, int]]:
    """§7 steps 1-3: the route-map projection.

    Returns `(positions, content_size)`: `positions` maps each node id to its
    `{"x", "y"}` chart position in the app's plate convention (origin
    top-left, `y` down); `content_size` is `{"width": 1024, "height": ...}`.

    Step 1: row by depth, `y = 95 + (max_depth - depth) * 130` (entrance at
    the bottom, boss at the top -- "bottom to top" per §7's opening line);
    `content_size.height = 190 + max_depth * 130`.
    Step 2: lane to `x` via `_LANE_X` (three lanes; forks never nest, so no
    node ever needs a fourth).
    Step 3: `x += draw("chart_jitter", -40, 40, node_ordinal)`. The stream's
    key is the ordinal alone, so the order nodes are visited in does not
    affect the result (§4.0); nodes are visited in ascending `ordinal` here
    only for readability and reproducible iteration.
    """
    max_depth = max(node.depth for node in region.nodes)
    content_size = {"width": 1024, "height": 190 + max_depth * 130}

    positions: dict[str, dict[str, int]] = {}
    for node in sorted(region.nodes, key=lambda n: n.ordinal):
        y = 95 + (max_depth - node.depth) * 130
        x_base = _LANE_X[node.lane]
        jitter = streams.draw("chart_jitter", -40, 40, node.ordinal)
        positions[node.id] = {"x": x_base + jitter, "y": y}

    return positions, content_size


def reveal(
    region: Region,
    spend_log,
    reveal_legs: int,
    shown_before=None,
) -> tuple[set[str], str, set[str]]:
    """§7 step 5: what the chart shows.

    `spend_log` is the app's history, in time order, as a simplified fold
    over §8.3's real spend/death events (the plan describes it as "a list of
    leg ids spent, in order"; the literal reading has no way to represent a
    death moving the player *backward* to a respawn node using leg ids alone
    -- every leg is a forward DAG edge, so no sequence of leg traversals can
    end behind an already-traversed fork. This module extends the list, as
    literally as §8.3's own fold allows, to also accept a two-element
    `("respawn", node_id)` tuple wherever the app's real fold would apply a
    death: it moves the player to `node_id` without adding to the reached set
    or changing any foreclosure. This is a resolved ambiguity in the plan's
    interface, reported rather than silently assumed. Every other entry is a
    plain leg id string, meaning that leg was fully traversed (`spent`
    reached `cost_mp`) at that point in time.

    Returns `(shown, player_node, foreclosed_legs)`:

    - `player_node`: the node the fold above ends at (the entrance if
      `spend_log` is empty).
    - `foreclosed_legs`: for every fork, if either of its two outgoing road
      legs was ever spent, the *other* one is foreclosed (§3.2) -- forever,
      independent of the player's current position, which is exactly why a
      respawn behind a taken fork cannot reopen the untaken branch.
    - `shown`: (a) every node ever reached (in the fold above) union every
      node in `shown_before` that is still reachable -- resolved ambiguity:
      §7 step 5 literally says "reachable from the player's node", but a DAG
      has no back edges, so *directed* reachability from the player's current
      position would drop every already-shown node strictly behind the
      player on every call, including a plain forward walk with no
      foreclosure at all -- directly contradicting the same paragraph's own
      invariant, "the shown set is monotone except that foreclosure removes
      the untaken branch beyond its fork" (restated as the W-MAP-01 row).
      Reading "reachable" here as reachable **from the entrance**, avoiding
      foreclosed legs, resolves the contradiction: in this graph (a DAG whose
      only converging paths are a fork's two branches, both entered solely
      from the fork node) a leg's foreclosure is the only thing that can ever
      remove a node from entrance-reachability, since removing any other leg
      leaves every node reachable by some other forward path. Computed here
      as reachability with no hop limit (`reachable_within(...,
      len(region.nodes), ...)`, large enough that the cap never binds), since
      a DAG has no back edges and the only way §7 step 5's "no longer
      reachable" ever fires is a fork's untaken branch losing its only
      approach when its leg forecloses; union (b) every node reachable from
      `player_node` over at most
      `reveal_legs` legs of either kind through non-foreclosed legs
      (`reachable_within` already treats a shortcut as one hop and a locked
      shortcut is still traversable for reveal purposes -- §7 step 5 names no
      gate exception). (c), "every leg whose two ends are shown", is a trivial
      one-line derivation a caller can make from `shown` and is not
      duplicated here as a return value.
    """
    entrance = entrance_id(region)
    player = entrance
    reached = {entrance}
    spent_leg_ids: set[str] = set()

    for entry in spend_log:
        if isinstance(entry, tuple):
            _tag, node_id = entry
            player = node_id
            continue
        leg = leg_by_id(region, entry)
        spent_leg_ids.add(leg.id)
        reached.add(leg.to_id)
        player = leg.to_id

    foreclosed: set[str] = set()
    for fork_node in forks(region):
        outs = outgoing_legs(region, fork_node, kind="road")
        taken = [leg for leg in outs if leg.id in spent_leg_ids]
        if taken:
            taken_id = taken[0].id
            for leg in outs:
                if leg.id != taken_id:
                    foreclosed.add(leg.id)

    unbounded = len(region.nodes)
    still_reachable = reachable_within(region, entrance, unbounded, foreclosed)
    carried = (set(shown_before) & still_reachable) if shown_before else set()
    ahead = reachable_within(region, player, reveal_legs, foreclosed)

    shown = reached | carried | ahead
    return shown, player, foreclosed
