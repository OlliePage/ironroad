"""T-DET-01 (levels -> channels golden vectors), T-DET-02 (appearance key
golden vectors, including the Appendix A byte string frozen to its hex),
T-DET-04 (camp state and transitions), T-DET-05 (bake_id shape), plus unit
coverage of every other `appearance.py` function (§9, §2.11, §2.12).
"""

from __future__ import annotations

import hashlib
import json

import pytest

from ironroad_character import appearance, contract


# --------------------------------------------------------------------------
# u()
# --------------------------------------------------------------------------


def test_u_level_1_is_zero():
    assert appearance.u(1) == 0


def test_u_level_99_is_1000():
    assert appearance.u(99) == 1000


def test_u_every_level_1_to_99_stays_in_range():
    for level in range(1, 100):
        value = appearance.u(level)
        assert 0 <= value <= 1000
    # monotone non-decreasing across the whole range.
    values = [appearance.u(level) for level in range(1, 100)]
    assert all(a <= b for a, b in zip(values, values[1:]))


def test_u_matches_appendix_a_worked_values():
    # Appendix A's `u:` line.
    expected = {
        "chest": 602,
        "back": 551,
        "shoulders": 500,
        "biceps": 448,
        "triceps": 448,
        "forearms": 295,
        "quads": 193,
        "hamstrings": 142,
        "glutes": 244,
        "calves": 91,
        "core": 397,
        "endurance": 704,
        "conditioning": 346,
        "flexibility": 193,
        "prayer": 1000,
    }
    levels = {
        "chest": 60,
        "back": 55,
        "shoulders": 50,
        "biceps": 45,
        "triceps": 45,
        "forearms": 30,
        "quads": 20,
        "hamstrings": 15,
        "glutes": 25,
        "calves": 10,
        "core": 40,
        "endurance": 70,
        "conditioning": 35,
        "flexibility": 20,
        "prayer": 99,
    }
    for skill, want in expected.items():
        assert appearance.u(levels[skill]) == want, skill


# --------------------------------------------------------------------------
# T-DET-01: channels_from_levels / axes_from_channels golden vectors
# --------------------------------------------------------------------------

_APPENDIX_A_LEVELS = {
    "chest": 60,
    "back": 55,
    "shoulders": 50,
    "biceps": 45,
    "triceps": 45,
    "forearms": 30,
    "quads": 20,
    "hamstrings": 15,
    "glutes": 25,
    "calves": 10,
    "core": 40,
    "endurance": 70,
    "conditioning": 35,
    "flexibility": 20,
    "prayer": 99,
}


@pytest.fixture(scope="module")
def appendix_a_channels():
    return appearance.channels_from_levels(_APPENDIX_A_LEVELS)


def test_T_DET_01_channels_from_levels_golden_vector(appendix_a_channels):
    # Appendix A / §9.1: "give channels (474, 167, 525, 295, 704, 1000)".
    assert appendix_a_channels == {
        "mass_upper": 474,
        "mass_lower": 167,
        "lean": 525,
        "bearing": 295,
        "weathering": 704,
        "prayer": 1000,
    }


def test_T_DET_01_channels_from_levels_key_order_is_section_2_3_order(appendix_a_channels):
    assert list(appendix_a_channels.keys()) == [
        "mass_upper",
        "mass_lower",
        "lean",
        "bearing",
        "weathering",
        "prayer",
    ]


def test_T_DET_01_axes_from_channels_golden_vector(appendix_a_channels):
    # Appendix A: "axes mass 351, leanness 525, proportion 653, bearing 295,
    # weathering 704".
    axes = appearance.axes_from_channels(appendix_a_channels)
    assert axes == {
        "mass": 351,
        "leanness": 525,
        "proportion": 653,
        "bearing": 295,
        "weathering": 704,
    }


def test_T_DET_01_display_channels_golden_vector(appendix_a_channels):
    # Appendix A: "display channels = (450, 150, 525, 275, 700, 1000)".
    displayed = [
        appearance.display(appendix_a_channels["mass_upper"]),
        appearance.display(appendix_a_channels["mass_lower"]),
        appearance.display(appendix_a_channels["lean"]),
        appearance.display(appendix_a_channels["bearing"]),
        appearance.display(appendix_a_channels["weathering"]),
        appearance.display(appendix_a_channels["prayer"]),
    ]
    assert displayed == [450, 150, 525, 275, 700, 1000]


def test_T_DET_01_every_level_1_and_99_produces_valid_channels():
    # "every level 1 and 99" per the task brief: the two extremes for every
    # one of the fifteen skills, each channel staying in range and the
    # all-1 / all-99 cases hitting the exact endpoints.
    lo = {skill.id: 1 for skill in contract.SKILLS}
    hi = {skill.id: 99 for skill in contract.SKILLS}
    lo_channels = appearance.channels_from_levels(lo)
    hi_channels = appearance.channels_from_levels(hi)
    assert lo_channels == {
        "mass_upper": 0,
        "mass_lower": 0,
        "lean": 0,
        "bearing": 0,
        "weathering": 0,
        "prayer": 0,
    }
    assert hi_channels == {
        "mass_upper": 1000,
        "mass_lower": 1000,
        "lean": 1000,
        "bearing": 1000,
        "weathering": 1000,
        "prayer": 1000,
    }
    for skill in contract.SKILLS:
        one = dict(lo)
        one[skill.id] = 99
        channels = appearance.channels_from_levels(one)
        for value in channels.values():
            assert 0 <= value <= 1000


# --------------------------------------------------------------------------
# display()
# --------------------------------------------------------------------------


def test_display_quantises_to_multiples_of_25():
    for c in (0, 1, 24, 25, 26, 474, 999, 1000):
        assert appearance.display(c) % 25 == 0
        assert appearance.display(c) <= c


def test_display_has_41_distinct_values_over_the_full_range():
    values = {appearance.display(c) for c in range(0, 1001)}
    assert values == set(range(0, 1001, 25))
    assert len(values) == 41


# --------------------------------------------------------------------------
# aura_tier (§2.12)
# --------------------------------------------------------------------------


@pytest.mark.parametrize(
    "level, expected_tier",
    [
        (1, 0),
        (19, 0),
        (20, 1),
        (49, 1),
        (50, 2),
        (79, 2),
        (80, 3),
        (98, 3),
        (99, 4),
    ],
)
def test_aura_tier_bands_match_registry(level, expected_tier):
    assert appearance.aura_tier(level) == expected_tier


def test_aura_tier_matches_appendix_a():
    assert appearance.aura_tier(99) == 4


def test_aura_tier_custom_bands_override_default():
    custom = (
        contract.AuraTier("only", 1, 99, ("pool",)),
    )
    assert appearance.aura_tier(1, bands=custom) == 0
    assert appearance.aura_tier(99, bands=custom) == 0


# --------------------------------------------------------------------------
# T-DET-02: appearance_key golden vectors
# --------------------------------------------------------------------------

_APPENDIX_A_APPEARANCE_KEY_JSON = (
    b'{"aura":4,"channels":[450,150,525,275,700,1000],"key_schema":1,'
    b'"worn":[null,null,null,null,null,null,null,null,null,null,null]}'
)

# Frozen per §9.3/Appendix A: "the suite freezes the hex digest of that exact
# byte string as the T-DET-02 golden vector". Computed independently of
# `mathutil.sha256_hex`/`canonical_json` with the stdlib below, and printed
# for the record.
_APPENDIX_A_APPEARANCE_KEY_HEX = hashlib.sha256(_APPENDIX_A_APPEARANCE_KEY_JSON).hexdigest()


def test_appendix_a_byte_string_is_reproduced_exactly(appendix_a_channels):
    # Nothing worn: an empty dict, so every §2.8 slot resolves to None.
    payload = {
        "key_schema": contract.KEY_SCHEMA,
        "channels": [
            appearance.display(appendix_a_channels["mass_upper"]),
            appearance.display(appendix_a_channels["mass_lower"]),
            appearance.display(appendix_a_channels["lean"]),
            appearance.display(appendix_a_channels["bearing"]),
            appearance.display(appendix_a_channels["weathering"]),
            appearance.display(appendix_a_channels["prayer"]),
        ],
        "worn": [None for _ in contract.SLOTS],
        "aura": appearance.aura_tier(_APPENDIX_A_LEVELS["prayer"]),
    }
    got = json.dumps(payload, sort_keys=True, separators=(",", ":")).encode("ascii")
    assert got == _APPENDIX_A_APPEARANCE_KEY_JSON
    assert len(contract.SLOTS) == 11


def test_T_DET_02_appearance_key_matches_the_frozen_appendix_a_hex(appendix_a_channels):
    aura = appearance.aura_tier(_APPENDIX_A_LEVELS["prayer"])
    got = appearance.appearance_key(appendix_a_channels, worn={}, aura=aura)
    assert got == _APPENDIX_A_APPEARANCE_KEY_HEX
    assert len(got) == 64
    assert got == got.lower()
    print(f"T-DET-02 golden appearance key (Appendix A, nothing worn): {got}")


def test_T_DET_02_appearance_key_is_a_pure_function_of_its_inputs(appendix_a_channels):
    aura = appearance.aura_tier(_APPENDIX_A_LEVELS["prayer"])
    a = appearance.appearance_key(appendix_a_channels, worn={}, aura=aura)
    b = appearance.appearance_key(dict(appendix_a_channels), worn={}, aura=aura)
    assert a == b


def test_T_DET_02_appearance_key_changes_when_worn_changes(appendix_a_channels):
    aura = appearance.aura_tier(_APPENDIX_A_LEVELS["prayer"])
    bare = appearance.appearance_key(appendix_a_channels, worn={}, aura=aura)
    with_cape = appearance.appearance_key(appendix_a_channels, worn={"cape": "cape_skill_prayer"}, aura=aura)
    assert bare != with_cape


def test_T_DET_02_appearance_key_changes_when_a_display_channel_moves(appendix_a_channels):
    aura = appearance.aura_tier(_APPENDIX_A_LEVELS["prayer"])
    bare = appearance.appearance_key(appendix_a_channels, worn={}, aura=aura)
    moved = dict(appendix_a_channels)
    moved["mass_upper"] = min(1000, moved["mass_upper"] + 25)
    changed = appearance.appearance_key(moved, worn={}, aura=aura)
    assert bare != changed


def test_T_DET_02_appearance_key_stable_under_a_channel_move_within_the_display_step(appendix_a_channels):
    # Moving a channel by less than the 25-unit display step must not change
    # the key (§9.2's whole point).
    aura = appearance.aura_tier(_APPENDIX_A_LEVELS["prayer"])
    bare = appearance.appearance_key(appendix_a_channels, worn={}, aura=aura)
    nudged = dict(appendix_a_channels)
    # bearing = 295 -> display 275; 295 + 1 = 296 is still inside [275, 300),
    # unlike mass_upper (474, only 1 unit below its own display boundary).
    nudged["bearing"] = appendix_a_channels["bearing"] + 1
    still = appearance.appearance_key(nudged, worn={}, aura=aura)
    assert bare == still


def test_T_DET_02_appearance_key_changes_when_aura_tier_changes(appendix_a_channels):
    a = appearance.appearance_key(appendix_a_channels, worn={}, aura=3)
    b = appearance.appearance_key(appendix_a_channels, worn={}, aura=4)
    assert a != b


def test_T_DET_02_appearance_key_worn_slot_order_matches_registry_order(appendix_a_channels):
    # Two different players equipping different slots to the same item id
    # must not collide: the slot identity, not just the item id set, matters.
    aura = appearance.aura_tier(_APPENDIX_A_LEVELS["prayer"])
    a = appearance.appearance_key(appendix_a_channels, worn={"head": "iron_helm"}, aura=aura)
    b = appearance.appearance_key(appendix_a_channels, worn={"body": "iron_helm"}, aura=aura)
    assert a != b


# --------------------------------------------------------------------------
# T-DET-05: bake_id
# --------------------------------------------------------------------------


def test_T_DET_05_bake_id_is_64_char_lowercase_hex():
    got = appearance.bake_id("k" * 64, "p" * 64, "b" * 64, "c" * 64, [], [])
    assert isinstance(got, str)
    assert len(got) == 64
    assert got == got.lower()
    int(got, 16)  # every character is valid hex


def test_T_DET_05_bake_id_matches_direct_sha256_of_the_concatenation():
    key = "1" * 64
    profile_sha = "2" * 64
    body_fp = "3" * 64
    clips_fp = "4" * 64
    worn_fps = ["5" * 64, "6" * 64]
    camp_fps = ["7" * 64]
    got = appearance.bake_id(key, profile_sha, body_fp, clips_fp, worn_fps, camp_fps)
    expected = hashlib.sha256(
        (key + profile_sha + body_fp + clips_fp + "".join(worn_fps) + "".join(camp_fps)).encode("ascii")
    ).hexdigest()
    assert got == expected


def test_T_DET_05_bake_id_is_deterministic():
    args = ("k" * 64, "p" * 64, "b" * 64, "c" * 64, ["w1", "w2"], ["cp1"])
    assert appearance.bake_id(*args) == appearance.bake_id(*args)


def test_T_DET_05_bake_id_changes_when_a_worn_fingerprint_changes():
    base = appearance.bake_id("k", "p", "b", "c", ["same"], [])
    changed = appearance.bake_id("k", "p", "b", "c", ["different"], [])
    assert base != changed


def test_T_DET_05_bake_id_is_sensitive_to_worn_fingerprint_order():
    a = appearance.bake_id("k", "p", "b", "c", ["aa", "bb"], [])
    b = appearance.bake_id("k", "p", "b", "c", ["bb", "aa"], [])
    assert a != b


def test_T_DET_05_bake_id_changes_when_key_changes():
    a = appearance.bake_id("key-a", "p", "b", "c", [], [])
    b = appearance.bake_id("key-b", "p", "b", "c", [], [])
    assert a != b


def test_T_DET_05_bake_id_changes_when_profile_changes():
    a = appearance.bake_id("k", "profile-a", "b", "c", [], [])
    b = appearance.bake_id("k", "profile-b", "b", "c", [], [])
    assert a != b


def test_T_DET_05_bake_id_includes_camp_prop_fingerprints_in_order():
    a = appearance.bake_id("k", "p", "b", "c", [], ["pack", "fire", "bedroll"])
    b = appearance.bake_id("k", "p", "b", "c", [], ["fire", "pack", "bedroll"])
    assert a != b


# --------------------------------------------------------------------------
# T-DET-04: camp_state (§9.6)
# --------------------------------------------------------------------------


@pytest.mark.parametrize(
    "idle_days, expected_state",
    [
        (0, "standing"),
        (1, "standing"),
        (2, "restless"),
        (3, "restless"),
        (4, "seated"),
        (6, "seated"),
        (7, "unpacked"),
        (13, "unpacked"),
        (14, "fire"),
        (20, "fire"),
        (21, "camped"),
        (1000, "camped"),
    ],
)
def test_T_DET_04_camp_state_thresholds(idle_days, expected_state):
    assert appearance.camp_state(idle_days) == expected_state


def test_T_DET_04_camp_state_clamps_negative_idle_days_to_zero():
    assert appearance.camp_state(-5) == "standing"


def test_T_DET_04_camp_state_thresholds_strictly_increasing_along_after_chain():
    by_id = {state.id: state for state in contract.CAMP_STATES}
    for state in contract.CAMP_STATES:
        if state.after is not None:
            assert by_id[state.after].threshold_days < state.threshold_days, state.id


def test_T_DET_04_camp_state_custom_thresholds_override_default():
    custom = {"standing": 0, "restless": 1}
    assert appearance.camp_state(1, thresholds=custom) == "restless"
    assert appearance.camp_state(0, thresholds=custom) == "standing"


# --------------------------------------------------------------------------
# T-DET-04: camp_transitions (§9.6)
# --------------------------------------------------------------------------


def test_T_DET_04_camp_transitions_equal_states_is_empty():
    assert appearance.camp_transitions("seated", "seated") == []


def test_T_DET_04_camp_transitions_ascending_one_step():
    assert appearance.camp_transitions("standing", "restless") == ["crossfade"]


def test_T_DET_04_camp_transitions_ascending_chains_enter_clips_in_order():
    assert appearance.camp_transitions("standing", "unpacked") == [
        "crossfade",
        "sit_down",
        "unpack",
    ]


def test_T_DET_04_camp_transitions_ascending_all_the_way_to_camped():
    assert appearance.camp_transitions("standing", "camped") == [
        "crossfade",
        "sit_down",
        "unpack",
        "light_fire",
        "make_camp",
    ]


def test_T_DET_04_camp_transitions_ascending_from_above_standing_skips_the_departing_states_enter_clip():
    # §9.6: "play the enter clip of each state s+1 … s′ in order" -- the
    # departing state's own enter clip is never replayed. Starting above
    # `standing` is the only place this is observable (standing's enter clip
    # is None), so an off-by-one that iterates from `s` would pass every
    # standing-rooted vector and fail here.
    assert appearance.camp_transitions("seated", "fire") == ["unpack", "light_fire"]
    assert appearance.camp_transitions("restless", "camped") == [
        "sit_down", "unpack", "light_fire", "make_camp",
    ]
    assert appearance.camp_transitions("unpacked", "camped") == ["light_fire", "make_camp"]


def test_T_DET_04_camp_transitions_descending_to_standing_plays_only_the_rise_clip():
    assert appearance.camp_transitions("seated", "standing") == ["rise_seated"]
    assert appearance.camp_transitions("camped", "standing") == ["rise_camped"]


def test_T_DET_04_camp_transitions_descending_past_standing_then_re_ascends():
    # §9.6: "play s's rise clip ..., then, if s' > standing, [ascend] from
    # standing as above."
    assert appearance.camp_transitions("camped", "seated") == [
        "rise_camped",
        "crossfade",
        "sit_down",
    ]


def test_T_DET_04_camp_transitions_descending_one_step_uses_the_departing_states_rise_clip():
    assert appearance.camp_transitions("unpacked", "seated") == [
        "rise_unpacked",
        "crossfade",
        "sit_down",
    ]


def test_T_DET_04_camp_transitions_restless_uses_crossfade_both_ways():
    assert appearance.camp_transitions("standing", "restless") == ["crossfade"]
    assert appearance.camp_transitions("restless", "standing") == ["crossfade"]


def test_T_DET_04_camp_transitions_never_returns_none_placeholders():
    ids = [state.id for state in contract.CAMP_STATES]
    for a in ids:
        for b in ids:
            clips = appearance.camp_transitions(a, b)
            assert None not in clips
            assert all(isinstance(c, str) for c in clips)
