"""Boss selection (world contract §4.5 step 21): a pure rotation by
`region_index`, no draw, no history (W-BOSS-02).
"""

from __future__ import annotations

from . import contract

__all__ = ["pick"]


def pick(region_index: int) -> contract.Boss:
    """`lean = LEANS[region_index mod 3]`, `tier = min(3, 1 + region_index //
    3)`; the boss is the lowest-ordinal §2.8 boss of that tier with that
    lean (§4.5 step 21). `contract.BOSSES` is already in ascending ordinal
    order, so the first match is the lowest-ordinal one.
    """
    lean = contract.LEANS[region_index % 3]
    tier = min(3, 1 + region_index // 3)
    for boss in contract.BOSSES:
        if boss.tier == tier and boss.lean == lean:
            return boss
    raise LookupError(f"pick: no boss of tier={tier} lean={lean!r} in the registry")
