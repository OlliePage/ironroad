"""The occlusion resolver (§5): a pure function of the worn set, aura tier
and camp state.
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Mapping, Optional

from . import contract

__all__ = ["WornItem", "resolve"]

# §4.5 coverage grades, ranked so "the maximum grade declared by any worn
# item over a region" (§5.4) has a well-defined order.
_GRADE_RANK = {"none": 0, "partial": 1, "full": 2}


@dataclass(frozen=True)
class WornItem:
    """One equipped item, as the resolver needs it (§5)."""

    id: str
    slot: str
    hidden_vertices: tuple[int, ...]  # body vertex indices this item hides (§4.6)
    occludes: tuple[str, ...]  # §2.9 feature ids this item declares
    coverage: Mapping[str, str]  # §2.7 region id -> §4.5 grade ("none"/"partial"/"full")


def resolve(worn: Mapping[str, Optional[WornItem]], aura_tier: int, camp_state: str) -> dict:
    """Resolve occlusion (§5) from the worn set, the aura tier ordinal and the camp state id.

    `worn` maps §2.8 slot id to the `WornItem` occupying it, or `None`/absent
    for an empty slot. Returns
    `{"hidden_vertices": frozenset[int], "halo_visible": bool,
      "hidden_props": tuple[str, ...], "coverage": dict[str, str]}`.

    The result never depends on `worn`'s iteration order (ground rule: no
    set/dict iteration order affecting output). `items` below is sorted by
    item id before anything is folded over it, so `hidden_vertices` is always
    built by inserting elements in the same (sorted) order regardless of
    which slot order `worn` was passed in, and `coverage` is emitted in the
    fixed §2.7 registry order rather than in items-encounter order.
    `hidden_props` is returned as a tuple sorted by prop id rather than a
    frozenset: string hashing is seeded per process, so a frozenset's
    iteration order is not stable run to run even when it is built the same
    way every time -- a plain set/frozenset here would violate the ground
    rule despite the sorted-insertion discipline used elsewhere in this
    function.
    """
    items = sorted((item for item in worn.values() if item is not None), key=lambda item: item.id)

    # Step 1: body hiding is the union of every worn item's hidden vertices.
    hidden_vertices: set[int] = set()
    for item in items:
        hidden_vertices.update(item.hidden_vertices)
    hidden_vertices = frozenset(sorted(hidden_vertices))

    # Step 2: the halo (§2.9 feature 0) is hidden by any item in the head
    # slot (unconditionally) or by a cape item that declares it.
    head_item = worn.get("head")
    cape_item = worn.get("cape")
    halo_hidden = head_item is not None or (cape_item is not None and "halo" in cape_item.occludes)
    halo_visible = (int(aura_tier) == 4) and not halo_hidden

    # Step 3: camp prop hiding. pack_worn hides when the cape slot is
    # occupied; weapon and shield are not rendered from "seated" onward.
    state_order = {state.id: ordinal for ordinal, state in enumerate(contract.CAMP_STATES)}
    hidden_props: set[str] = set()
    if cape_item is not None:
        hidden_props.add("pack_worn")
    if state_order[camp_state] >= state_order["seated"]:
        hidden_props.add("weapon")
        hidden_props.add("shield")
    hidden_props_tuple = tuple(sorted(hidden_props))

    # Step 4: coverage report -- the maximum grade declared by any worn item
    # over each region; undeclared regions are simply absent (== "none",
    # §4.5). This is a report destined for the app and the compendium
    # (§5.4), so it is emitted in the fixed §2.7 registry order rather than
    # in items-encounter order: the same coverage content must always
    # produce the same key order regardless of `worn`'s insertion order.
    best: dict[str, str] = {}
    for item in items:
        for region, grade in item.coverage.items():
            if region not in best or _GRADE_RANK[grade] > _GRADE_RANK[best[region]]:
                best[region] = grade
    coverage = {region.id: best[region.id] for region in contract.REGIONS if region.id in best}

    return {
        "hidden_vertices": hidden_vertices,
        "halo_visible": halo_visible,
        "hidden_props": hidden_props_tuple,
        "coverage": coverage,
    }
