"""Node stages (world contract §5): the `STAGES` table (each stage's sockets,
built from `contract.STAGE_SOCKETS`), the stage frame a node's incoming road
geometry defines, and the world-millimetre socket positions the composer
(a later task) places props at.
"""

from __future__ import annotations

from . import contract, road
from .graph import Region, incoming_legs, node_by_id, outgoing_legs
from .rng import mm

__all__ = ["STAGES", "stage_frame", "sockets_world", "sockets_at_frame"]

_STAGE_NAMES: tuple[str, ...] = (
    "stage_waypoint",
    "stage_campfire",
    "stage_merchant",
    "stage_treasure",
    "stage_event",
    "stage_boss",
    "stage_shortcut",
)


def _build_stages() -> dict[str, tuple[contract.StageSocket, ...]]:
    """Build each named stage's socket tuple from the §5 table.

    The table's `all` row applies to every **node** stage (`character_mark`,
    `pet_mark`) -- but `stage_shortcut` is not a node stage: §5 says it "is
    expressed in the shortcut leg's own frame at `s = 0` ... it coexists with
    the node's own stage", and Appendix C's schema shows
    `"shortcut_stages": [{..., "sockets": {"gate": {...}}}]` with `gate`
    alone, no elision, while the node stage's `sockets` row above it is
    written with a trailing `...` for the rest. The node's own stage (which
    does carry `character_mark`/`pet_mark`) is already in the same vista
    (§6.1), so folding `all` into `stage_shortcut` too would double them up
    at ~the same world point. `stage_shortcut` therefore gets only its own
    row (`gate`); every other stage gets `all` plus its own rows.
    """
    all_sockets = tuple(s for s in contract.STAGE_SOCKETS if s.stage == "all")
    stages: dict[str, tuple[contract.StageSocket, ...]] = {}
    for name in _STAGE_NAMES:
        own = tuple(s for s in contract.STAGE_SOCKETS if s.stage == name)
        stages[name] = own if name == "stage_shortcut" else all_sockets + own
    return stages


STAGES: dict[str, tuple[contract.StageSocket, ...]] = _build_stages()


def stage_frame(region: Region, node):
    """§5: "A node's stage frame is the road frame of its incoming road leg
    at `s = arc_mm` (the entrance: its outgoing road leg at `s = 0`; a
    rejoin: its main-path incoming leg)."

    Returns `(origin, X, Y, Z)` exactly as `road.frame` does. The entrance
    (no incoming road leg) uses its one outgoing road leg at `s = 0`; a
    rejoin (two incoming road legs, §3.2) uses whichever of them starts at a
    lane-0 (main-path) node, at that leg's own end (`s = arc_mm`); every
    other node uses its one incoming road leg at `s = arc_mm`.
    """
    incoming_road = incoming_legs(region, node.id, kind="road")
    if not incoming_road:
        outgoing = outgoing_legs(region, node.id, kind="road")
        if not outgoing:
            raise ValueError(f"stage_frame: node {node.id!r} has neither an incoming nor an outgoing road leg")
        leg = outgoing[0]
        return road.frame(leg.samples, leg.arc_table, 0)
    if len(incoming_road) >= 2:
        for leg in incoming_road:
            if node_by_id(region, leg.from_id).lane == 0:
                return road.frame(leg.samples, leg.arc_table, leg.arc_mm)
        # No lane-0 incoming leg found (shouldn't happen at a genuine
        # rejoin, §3.2) -- fall back to the lowest-ordinal incoming leg
        # rather than raising, so a malformed hand-authored region still
        # gets a deterministic frame.
        leg = min(incoming_road, key=lambda l: l.ordinal)
        return road.frame(leg.samples, leg.arc_table, leg.arc_mm)
    leg = incoming_road[0]
    return road.frame(leg.samples, leg.arc_table, leg.arc_mm)


def sockets_at_frame(frame, stage_name: str) -> dict[str, dict[str, int]]:
    """`STAGES[stage_name]`'s sockets placed at `frame` (an `(origin, X, Y,
    Z)` tuple as `road.frame`/`stage_frame` return), in world millimetres:
    `world = origin + x*X + y*Y + z*Z` per socket (the frame's `+X` is the
    character's left, `+Y` up, `+Z` the road direction -- exactly the
    socket's own `(x, y, z)` axes, §5's header). Returns `{socket_name:
    {"x_mm", "y_mm", "z_mm", "yaw_deg"}}`.

    This is the shared placement math `sockets_world` (a node's stage) and
    `stage_shortcut` (a shortcut leg's own frame at `s = 0`, §5) both need;
    the plan names only `sockets_world`, but `stage_shortcut` "coexists with
    the node's own stage" per §5 and a later task (the composer) needs the
    same placement over a leg frame rather than a node's stage frame.
    """
    origin, x_axis, y_axis, z_axis = frame
    result: dict[str, dict[str, int]] = {}
    for socket in STAGES[stage_name]:
        wx = origin[0] + socket.x_mm * x_axis[0] + socket.y_mm * y_axis[0] + socket.z_mm * z_axis[0]
        wy = origin[1] + socket.x_mm * x_axis[1] + socket.y_mm * y_axis[1] + socket.z_mm * z_axis[1]
        wz = origin[2] + socket.x_mm * x_axis[2] + socket.y_mm * y_axis[2] + socket.z_mm * z_axis[2]
        result[socket.socket] = {
            "x_mm": mm(wx),
            "y_mm": mm(wy),
            "z_mm": mm(wz),
            "yaw_deg": socket.yaw_deg,
        }
    return result


def sockets_world(region: Region, node, node_state=None) -> dict[str, dict[str, int]]:
    """The node's stage sockets (§5), placed at its stage frame (see
    `sockets_at_frame`).

    `node_state` (§6's `node_state` input) is accepted for signature parity
    with the plan but unused here: whether e.g. `anvil`/`npc` are actually
    placed for a given `upgrade_offered` is the composer's decision (a later
    task), not a change in where the socket sits.
    """
    stage_name = contract.node_kind_by_id(node.kind).stage
    return sockets_at_frame(stage_frame(region, node), stage_name)
