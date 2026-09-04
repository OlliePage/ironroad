"""Biome selection (world contract §4.3): the affinity-weighted formula of
step 12 (`weights`), the band-cut draw of step 13 (`bands`), and the
per-band weighted draw of step 14 (`biome_of_band`). `u(level)` is the
character contract's normalisation, used again by `weather.py` (§4.6) and
`copy.py`/`generate.py` nowhere else needs it, so it lives here, next to its
first use.
"""

from __future__ import annotations

from . import contract

__all__ = ["u", "weights", "bands", "biome_of_band"]


def u(level: int) -> int:
    """`u(l) = ((l - 1) * 1000) // 98` (§4.3 step 12, "the character
    contract's" normalisation of a 1..99 level to a 0..1000 per-mille scale).
    """
    return ((level - 1) * 1000) // 98


_SKILL_INDEX: dict[str, int] = {skill_id: i for i, skill_id in enumerate(contract.SKILL_IDS)}


def weights(levels, params) -> list[int]:
    """§4.3 step 12: one integer weight per biome of this generator version's
    registry prefix (1.0.0: `contract.BIOMES`, all eight of it), in ordinal
    order.

    `w_b = floor_b + (params.affinity_gain * sum(u(level_s) for s in
    affinity_b)) // (1000 * len(affinity_b))`, or `w_b = floor_b` when
    `affinity_b` is empty. `levels` is the region's 15-int level vector, in
    character contract §2.1 order (`contract.SKILL_IDS` here).
    """
    result = []
    for biome in contract.BIOMES:
        if not biome.affinity:
            result.append(biome.floor_permille)
            continue
        total_u = sum(u(levels[_SKILL_INDEX[skill]]) for skill in biome.affinity)
        w = biome.floor_permille + (params.affinity_gain * total_u) // (1000 * len(biome.affinity))
        result.append(w)
    return result


def bands(streams, n_legs: int) -> list[dict]:
    """§4.3 step 13: the band-cut draw. Returns a list of `{"from_depth",
    "to_depth"}` dicts (exclusive `to_depth`), ascending, partitioning
    `0 .. n_legs`; biomes are assigned separately by `biome_of_band`.

    `n_bands = draw("bands", 2, 4)`. For `j = 0 .. n_bands - 2`: `V` is every
    depth `p` in `2 .. n_legs - 2` at least 2 away from every already-accepted
    cut, ascending; if `V` is empty the band count stops at `j + 1` cuts
    (i.e. `j` accepted cuts, `j + 1` bands) with no further draws; otherwise
    `c_j = V[draw("band_cut", 0, len(V) - 1, j)]`, accepted. The final cuts
    are sorted before building the band list.
    """
    n_bands = streams.draw("bands", 2, 4)
    accepted: list[int] = []
    for j in range(n_bands - 1):
        candidates = [p for p in range(2, n_legs - 1) if all(abs(p - c) >= 2 for c in accepted)]
        if not candidates:
            break
        idx = streams.draw("band_cut", 0, len(candidates) - 1, j)
        accepted.append(candidates[idx])

    cuts = sorted(accepted)
    boundaries = [0, *cuts, n_legs]
    return [{"from_depth": boundaries[m], "to_depth": boundaries[m + 1]} for m in range(len(boundaries) - 1)]


def biome_of_band(streams, weights_list, m: int, previous: int | None) -> int:
    """§4.3 step 14: the biome ordinal for band `m`. `w'` is `weights_list`
    with the previous band's biome ordinal (`previous`) zeroed for `m >= 1`;
    the result is `draw_weighted("biome", w', m)`. `previous` is `None` for
    band 0 (no zeroing).
    """
    w = list(weights_list)
    if m >= 1 and previous is not None:
        w[previous] = 0
    return streams.draw_weighted("biome", w, m)
