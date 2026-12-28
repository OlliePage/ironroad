"""Names, ids and the display-string walker (world contract §9.2, §9.4):
node/region names, the id-slugging and collision rule shared by node ids and
leg ids, and `scan`, which W-COPY-01 (a later task) runs over every golden
file to check no display string carries a banned word.
"""

from __future__ import annotations

import re
from dataclasses import fields, is_dataclass

from . import contract

__all__ = ["name_for", "id_for", "leg_id", "region_name", "boss_node_id", "scan"]

_SLUG_RE = re.compile(r"[^a-z0-9]+")


def _slug(name: str) -> str:
    return _SLUG_RE.sub("_", name.lower()).strip("_")


def _dedupe(base: str, taken) -> str:
    taken_set = taken if isinstance(taken, (set, frozenset)) else set(taken)
    if base not in taken_set:
        return base
    n = 2
    while f"{base}_{n}" in taken_set:
        n += 1
    return f"{base}_{n}"


def name_for(streams, node_ordinal: int, kind: str, biome: contract.Biome, gather_table: str | None = None) -> str:
    """§9.2: node `node_ordinal` of kind `kind` in band biome `biome` is named
    `biome.heads[draw("name_head", 0, |heads|-1, node_ordinal)] + " " +
    tails[draw("name_tail", 0, |tails|-1, node_ordinal)]`, where `tails` is
    `biome.tails` for a `waypoint`, the one name of its own table for a
    `gather`, and the kind's own list (`contract.KIND_TAILS[kind]`) otherwise.
    """
    heads = biome.heads
    if kind == "waypoint":
        tails = biome.tails
    elif kind == "gather":
        tails = (contract.GATHER_NAMES[gather_table],)
    else:
        tails = contract.KIND_TAILS[kind]
    head_idx = streams.draw("name_head", 0, len(heads) - 1, node_ordinal)
    tail_idx = streams.draw("name_tail", 0, len(tails) - 1, node_ordinal)
    return f"{heads[head_idx]} {tails[tail_idx]}"


def id_for(name: str, taken) -> str:
    """§9.2: `name` lower-cased with every run of characters outside
    `[a-z0-9]` replaced by `_`, trimmed; on collision with an id already in
    `taken` (a container checked for membership, not mutated), append `_2`,
    `_3`, ....
    """
    return _dedupe(_slug(name), taken)


def leg_id(from_id: str, to_id: str, kind: str, taken) -> str:
    """§9.2: road leg ids are `<from>_<to>`, shortcuts `<from>_<to>_short`,
    with the same collision rule as `id_for`.
    """
    base = f"{from_id}_{to_id}" if kind == "road" else f"{from_id}_{to_id}_short"
    return _dedupe(base, taken)


def region_name(streams, biome: contract.Biome) -> str:
    """§9.2: `"The " + B_0.heads[draw("region_name", 0, |heads|-1)]` from
    band 0's biome.
    """
    idx = streams.draw("region_name", 0, len(biome.heads) - 1)
    return f"The {biome.heads[idx]}"


def boss_node_id(boss: contract.Boss) -> str:
    """§9.2: "The boss node's name is exactly the boss's registry name and
    its id the boss id prefixed `the_` only if the registry name starts with
    'The'" (e.g. `anvil` -> `the_anvil`). Every §2.8 boss name in fact starts
    with "The", but the rule is conditional in the text, so this checks it
    rather than assuming it.
    """
    return f"the_{boss.id}" if boss.name.startswith("The") else boss.id


# --------------------------------------------------------------------------
# scan -- W-COPY-01's walker. "Display strings" per §9.4 are named by the
# field they live in wherever they occur: a region document's `name`
# (region and node names both use that key, per Appendix B), a biome's
# `heads`/`tails` (Appendix E), an NPC reaction's `line` (§5.1) and a gate
# verb's `display` (§2.9). `scan` walks any nested structure of dicts,
# lists/tuples or dataclasses (so it runs equally over a parsed region
# document and over `contract.py`'s own registry records) and collects every
# string found under one of those key/field names, at any depth -- never a
# structural identifier such as `kind`, `biome`, `gate.skill` or an asset id,
# because those live under different keys.
# --------------------------------------------------------------------------

_DISPLAY_KEYS = frozenset({"name", "heads", "tails", "line", "display"})


def _collect(value, out: list[str]) -> None:
    if value is None:
        return
    if isinstance(value, str):
        out.append(value)
    elif isinstance(value, (list, tuple)):
        for item in value:
            _collect(item, out)


def _walk(node, out: list[str]) -> None:
    if is_dataclass(node) and not isinstance(node, type):
        for f in fields(node):
            value = getattr(node, f.name)
            if f.name in _DISPLAY_KEYS:
                _collect(value, out)
            _walk(value, out)
        return
    if isinstance(node, dict):
        for key, value in node.items():
            if key in _DISPLAY_KEYS:
                _collect(value, out)
            _walk(value, out)
        return
    if isinstance(node, (list, tuple)):
        for item in node:
            _walk(item, out)
        return


def scan(doc) -> list[str]:
    """Every display string in `doc` (a region document dict, a vista
    document dict, or a `contract.py` registry record/tuple), in traversal
    order. Duplicates are not removed -- a caller checking for banned words
    does not need them removed, and removing them would hide which field an
    offending string came from.
    """
    out: list[str] = []
    _walk(doc, out)
    return out
