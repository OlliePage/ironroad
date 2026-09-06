"""Levels to channels, the appearance key, the bake id and camp state (§9, §2.12).

Everything here is integer arithmetic or a hash of integers; no randomness,
no timestamps, no floats in the hashed payloads (§9).
"""

from __future__ import annotations

from typing import Mapping

from . import contract
from . import mathutil

__all__ = [
    "u",
    "channels_from_levels",
    "axes_from_channels",
    "display",
    "aura_tier",
    "appearance_key",
    "bake_id",
    "camp_state",
    "camp_transitions",
]

# §9.1 skill groupings for the four averaged channels/axes.
_MASS_UPPER_SKILLS = ("chest", "back", "shoulders", "biceps", "triceps", "forearms")
_MASS_LOWER_SKILLS = ("quads", "hamstrings", "glutes", "calves")
_LEAN_SKILLS = ("endurance", "conditioning")
_BEARING_SKILLS = ("core", "flexibility")


def u(level: int) -> int:
    """Skill level [1, 99] to a per-mille channel unit (§9.1): 0 at level 1, 1000 at level 99."""
    return ((int(level) - 1) * 1000) // 98


def _mean_u(levels: Mapping[str, int], skills: tuple[str, ...]) -> int:
    return sum(u(levels[skill]) for skill in skills) // len(skills)


def channels_from_levels(levels: Mapping[str, int]) -> dict[str, int]:
    """The six §2.3 channels (per-mille, undisplayed) from the fifteen current skill levels (§9.1).

    `levels` maps every §2.1 skill id to its current level [1, 99]. Returned
    keys are in §2.3 order: mass_upper, mass_lower, lean, bearing,
    weathering, prayer.
    """
    return {
        "mass_upper": _mean_u(levels, _MASS_UPPER_SKILLS),
        "mass_lower": _mean_u(levels, _MASS_LOWER_SKILLS),
        "lean": _mean_u(levels, _LEAN_SKILLS),
        "bearing": _mean_u(levels, _BEARING_SKILLS),
        "weathering": u(levels["endurance"]),
        "prayer": u(levels["prayer"]),
    }


def axes_from_channels(ch: Mapping[str, int]) -> dict[str, int]:
    """The five reported §2.2 axes from the six §2.3 channels (§9.1).

    Every operand is non-negative (§9.1), so `//` (floor division) agrees
    with truncation here.
    """
    mass_upper = ch["mass_upper"]
    mass_lower = ch["mass_lower"]
    return {
        "mass": (6 * mass_upper + 4 * mass_lower) // 10,
        "leanness": ch["lean"],
        "proportion": (1000 + mass_upper - mass_lower) // 2,
        "bearing": ch["bearing"],
        "weathering": ch["weathering"],
    }


def display(c: int) -> int:
    """Channel `c` (0..1000) quantised to the display step of 25 (§9.2): 41 values, 0, 25, ..., 1000."""
    return (int(c) // contract.DISPLAY_STEP) * contract.DISPLAY_STEP


def aura_tier(prayer_level: int, bands=None) -> int:
    """The §2.12 aura tier ordinal (0-4) whose [level_min, level_max] band contains `prayer_level`.

    `bands` defaults to `contract.AURA_TIERS`; a level below the lowest
    band's minimum maps to tier 0, a level above the highest band's maximum
    maps to the last tier -- the 1.0 bands cover [1, 99] completely, so this
    only matters for a caller-supplied custom `bands`.
    """
    tiers = contract.AURA_TIERS if bands is None else bands
    level = int(prayer_level)
    for ordinal, tier in enumerate(tiers):
        if tier.level_min <= level <= tier.level_max:
            return ordinal
    return 0 if level < tiers[0].level_min else len(tiers) - 1


def appearance_key(channels: Mapping[str, int], worn: Mapping[str, str | None], aura: int) -> str:
    """The lowercase-hex SHA-256 appearance key (§9.3).

    `channels` are the six raw (undisplayed) channels from
    `channels_from_levels`; this function applies `display()` itself, as the
    contract's key formula does inline. `worn` maps §2.8 slot id to worn
    item id or `None`; it is re-ordered here into the fixed §2.8 slot order
    the key requires. `aura` is the tier ordinal (0-4).
    """
    payload = {
        "key_schema": contract.KEY_SCHEMA,
        "channels": [
            display(channels["mass_upper"]),
            display(channels["mass_lower"]),
            display(channels["lean"]),
            display(channels["bearing"]),
            display(channels["weathering"]),
            display(channels["prayer"]),
        ],
        "worn": [worn.get(slot.id) for slot in contract.SLOTS],
        "aura": int(aura),
    }
    return mathutil.sha256_hex(mathutil.canonical_json(payload))


def bake_id(
    key: str,
    profile_sha: str,
    body_fp: str,
    clips_fp: str,
    worn_fps: list[str],
    camp_fps: list[str],
) -> str:
    """The bake id (§9.5): SHA-256 of `key` and every fingerprint hex string, concatenated in order.

    `worn_fps` is the fingerprint of each non-null worn item's manifest, in
    §2.8 slot order; `camp_fps` is the fingerprint of each §2.14 camp prop's
    manifest, in registry order. No separators are inserted between the
    concatenated hex strings, per §9.5.
    """
    payload = "".join([key, profile_sha, body_fp, clips_fp, *worn_fps, *camp_fps])
    return mathutil.sha256_hex(payload.encode("ascii"))


def camp_state(idle_days: int, thresholds: Mapping[str, int] | None = None) -> str:
    """The §2.11 camp state id whose threshold is the greatest one `<= idle_days` (§9.6)."""
    th = contract.CAMP_THRESHOLDS_DEFAULT if thresholds is None else thresholds
    days = max(0, int(idle_days))
    best_id: str | None = None
    best_threshold = -1
    for state_id, threshold in th.items():
        if threshold <= days and threshold > best_threshold:
            best_threshold = threshold
            best_id = state_id
    return best_id


def camp_transitions(from_state: str, to_state: str) -> list[str]:
    """The ordered clip-name sequence played transitioning `from_state` to `to_state` (§9.6).

    Ascending (`to_state` further along the §2.11 `after` chain): each
    state's enter clip, in order, chained directly with no intermediate
    idle. Descending: the departing state's rise clip, then -- if the
    target is still above `standing` -- the same ascending sequence from
    `standing` up to the target. Equal states transition with an empty
    sequence (the caller applies the idle directly, per §9.6).
    """
    states = contract.CAMP_STATES
    order = {state.id: ordinal for ordinal, state in enumerate(states)}
    start = order[from_state]
    end = order[to_state]

    clips: list[str] = []
    if end > start:
        for ordinal in range(start + 1, end + 1):
            enter = states[ordinal].enter_clip
            if enter is not None:
                clips.append(enter)
    elif end < start:
        rise = states[start].rise_clip
        if rise is not None:
            clips.append(rise)
        if end > 0:
            for ordinal in range(1, end + 1):
                enter = states[ordinal].enter_clip
                if enter is not None:
                    clips.append(enter)
    return clips
