"""Unit tests for ironroad_character.appearance (§9.1-§9.3, §9.5, §9.6, §2.12).

T-DET-01: level -> channel/axis golden vectors (Appendix A), plus level 1 and
level 99 edge cases. T-DET-02: the appearance-key golden vector, with the
Appendix A byte string frozen to its exact hex digest -- computed, asserted
and printed below. T-DET-04: camp-state thresholds and transitions.
T-DET-05: bake_id's shape (deterministic, sensitive to every input, matches
the concatenate-then-hash definition).
"""

from __future__ import annotations

import hashlib

import pytest

from ironroad_character import appearance, contract, mathutil

# --------------------------------------------------------------------------
# Appendix A worked example: the fifteen levels, in §2.1 skill order.
# --------------------------------------------------------------------------

APPENDIX_A_LEVELS = {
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

# Appendix A's intermediate `u(s)` values, per skill, in §2.1 order.
APPENDIX_A_U = {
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

# The frozen appearance-key byte string from Appendix A, and its SHA-256 hex
# digest -- computed once out-of-band (independently of this suite, by
# hashlib against the literal byte string the contract prints) and pinned
# here as the golden vector. See the module docstring and the note at the
# bottom of this file for the printed value.
APPENDIX_A_KEY_BYTES = (
    b'{"aura":4,"channels":[450,150,525,275,700,1000],"key_schema":1,'
    b'"worn":[null,null,null,null,null,null,null,null,null,null,null]}'
)
APPENDIX_A_KEY_HEX = "75b94b50f889a0afc05f851b0c466cefdbfc2d9d12f8ed306f380ca1cf171095"


def _all_slots_empty() -> dict[str, None]:
    return {slot.id: None for slot in contract.SLOTS}


# --------------------------------------------------------------------------
# u()
# --------------------------------------------------------------------------


def test_u_level_1_is_zero():
    assert appearance.u(1) == 0


def test_u_level_99_is_1000():
    assert appearance.u(99) == 1000


@pytest.mark.parametrize("skill, level", list(APPENDIX_A_LEVELS.items()))
def test_T_DET_01_u_matches_appendix_a_worked_example(skill, level):
    assert appearance.u(level) == APPENDIX_A_U[skill]


# --------------------------------------------------------------------------
# channels_from_levels / axes_from_channels: T-DET-01
# --------------------------------------------------------------------------


def test_T_DET_01_channels_golden_vector():
    got = appearance.channels_from_levels(APPENDIX_A_LEVELS)
    assert got == {
        "mass_upper": 474,
        "mass_lower": 167,
        "lean": 525,
        "bearing": 295,
        "weathering": 704,
        "prayer": 1000,
    }


def test_T_DET_01_axes_golden_vector():
    channels = appearance.channels_from_levels(APPENDIX_A_LEVELS)
    got = appearance.axes_from_channels(channels)
    assert got == {
        "mass": 351,
        "leanness": 525,
        "proportion": 653,
        "bearing": 295,
        "weathering": 704,
    }


def test_T_DET_01_channels_returned_in_contract_order():
    channels = appearance.channels_from_levels(APPENDIX_A_LEVELS)
    assert list(channels.keys()) == [
        "mass_upper", "mass_lower", "lean", "bearing", "weathering", "prayer",
    ]


def test_T_DET_01_display_channels_golden_vector():
    channels = appearance.channels_from_levels(APPENDIX_A_LEVELS)
    displayed = [
        appearance.display(channels["mass_upper"]),
        appearance.display(channels["mass_lower"]),
        appearance.display(channels["lean"]),
        appearance.display(channels["bearing"]),
        appearance.display(channels["weathering"]),
        appearance.display(channels["prayer"]),
    ]
    assert displayed == [450, 150, 525, 275, 700, 1000]


def test_T_DET_01_all_levels_at_1_gives_zero_channels_and_axes():
    levels = {skill.id: 1 for skill in contract.SKILLS}
    channels = appearance.channels_from_levels(levels)
    assert channels == {
        "mass_upper": 0, "mass_lower": 0, "lean": 0,
        "bearing": 0, "weathering": 0, "prayer": 0,
    }
    axes = appearance.axes_from_channels(channels)
    assert axes == {
        "mass": 0, "leanness": 0, "proportion": 500, "bearing": 0, "weathering": 0,
    }


def test_T_DET_01_all_levels_at_99_gives_max_channels_and_axes():
    levels = {skill.id: 99 for skill in contract.SKILLS}
    channels = appearance.channels_from_levels(levels)
    assert channels == {
        "mass_upper": 1000, "mass_lower": 1000, "lean": 1000,
        "bearing": 1000, "weathering": 1000, "prayer": 1000,
    }
    axes = appearance.axes_from_channels(channels)
    assert axes == {
        "mass": 1000, "leanness": 1000, "proportion": 500, "bearing": 1000, "weathering": 1000,
    }


# --------------------------------------------------------------------------
# display()
# --------------------------------------------------------------------------


def test_display_is_25_step_quantisation():
    assert appearance.display(0) == 0
    assert appearance.display(24) == 0
    assert appearance.display(25) == 25
    assert appearance.display(1000) == 1000
    assert appearance.display(999) == 975


def test_display_has_41_distinct_values_over_the_full_range():
    values = {appearance.display(c) for c in range(0, 1001)}
    assert len(values) == 41
    assert min(values) == 0
    assert max(values) == 1000


# --------------------------------------------------------------------------
# aura_tier: §2.12 bands
# --------------------------------------------------------------------------


@pytest.mark.parametrize(
    "level, expected_tier",
    [
        (1, 0), (19, 0),      # pool
        (20, 1), (49, 1),     # rim
        (50, 2), (79, 2),     # motes
        (80, 3), (98, 3),     # cast
        (99, 4),              # halo
    ],
)
def test_aura_tier_bands_cover_1_to_99(level, expected_tier):
    assert appearance.aura_tier(level) == expected_tier


def test_aura_tier_appendix_a_prayer_99_is_tier_4():
    assert appearance.aura_tier(99) == 4


# --------------------------------------------------------------------------
# appearance_key: T-DET-02, Appendix A golden vector
# --------------------------------------------------------------------------


def test_T_DET_02_appendix_a_payload_matches_the_frozen_byte_string():
    # Rebuild the exact key payload from the golden channels/aura and check
    # canonical_json's byte output against the literal string Appendix A
    # prints -- independent of appearance_key() itself, so a bug in how
    # appearance_key assembles its payload cannot cancel out here.
    payload = {
        "key_schema": contract.KEY_SCHEMA,
        "channels": [450, 150, 525, 275, 700, 1000],
        "worn": [None] * len(contract.SLOTS),
        "aura": 4,
    }
    got_bytes = mathutil.canonical_json(payload)
    assert got_bytes == APPENDIX_A_KEY_BYTES


def test_T_DET_02_frozen_hex_matches_independently_computed_sha256():
    # The frozen hex is not just asserted against the module: it is also
    # reproduced here from stdlib hashlib against the literal byte string,
    # so the golden vector cannot silently drift with mathutil.sha256_hex.
    assert hashlib.sha256(APPENDIX_A_KEY_BYTES).hexdigest() == APPENDIX_A_KEY_HEX


def test_T_DET_02_appearance_key_golden_vector(capsys):
    channels = appearance.channels_from_levels(APPENDIX_A_LEVELS)
    key = appearance.appearance_key(channels, _all_slots_empty(), aura=4)
    assert key == APPENDIX_A_KEY_HEX
    assert len(key) == 64
    assert key == key.lower()
    print(f"T-DET-02 Appendix A appearance key: {key}")


def test_T_DET_02_appearance_key_worn_array_is_11_slots_in_slot_order():
    # §9.3 requires the `worn` array in the fixed §2.8 slot order. Populate
    # two asymmetric slots (not a single slot at the palindromic centre of
    # the 11-slot list) so that reversing the iteration order over
    # contract.SLOTS would change the payload: "head" is §2.8 slot 0 and
    # "feet" is slot 9, and 11 - 1 - 0 = 10 != 9, so neither is a fixed
    # point of index reversal.
    assert len(contract.SLOTS) == 11
    worn = _all_slots_empty()
    worn["head"] = "helm_iron"
    worn["feet"] = "boots_leather"
    channels = appearance.channels_from_levels(APPENDIX_A_LEVELS)
    key_with_items = appearance.appearance_key(channels, worn, aura=4)
    key_bare = appearance.appearance_key(channels, _all_slots_empty(), aura=4)
    assert key_with_items != key_bare
    # Only the payload's `worn` array changed; recompute it by hand in the
    # fixed §2.8 slot order and check the key matches that exact rebuild.
    worn_array = [worn.get(slot.id) for slot in contract.SLOTS]
    head_index = next(i for i, slot in enumerate(contract.SLOTS) if slot.id == "head")
    feet_index = next(i for i, slot in enumerate(contract.SLOTS) if slot.id == "feet")
    assert worn_array[head_index] == "helm_iron"
    assert worn_array[feet_index] == "boots_leather"
    payload = {
        "key_schema": contract.KEY_SCHEMA,
        "channels": [450, 150, 525, 275, 700, 1000],
        "worn": worn_array,
        "aura": 4,
    }
    assert mathutil.sha256_hex(mathutil.canonical_json(payload)) == key_with_items


def test_appearance_key_worn_slot_order_is_not_reversible():
    # A direct pin against §2.8 order: putting an item in "head" (slot 0)
    # must produce a different key than putting the same item in "feet"
    # (slot 9) -- if appearance_key iterated contract.SLOTS in reverse (or
    # any other fixed permutation that isn't the true §2.8 order), some pair
    # of distinct single-slot placements could still collide, but head vs.
    # feet are far enough apart (indices 0 and 9 of 11) that no simple
    # reversal or rotation confuses them.
    channels = appearance.channels_from_levels(APPENDIX_A_LEVELS)
    worn_head = _all_slots_empty()
    worn_head["head"] = "helm_iron"
    worn_feet = _all_slots_empty()
    worn_feet["feet"] = "helm_iron"
    key_head = appearance.appearance_key(channels, worn_head, aura=4)
    key_feet = appearance.appearance_key(channels, worn_feet, aura=4)
    assert key_head != key_feet


def test_appearance_key_changes_when_a_channel_changes():
    channels = appearance.channels_from_levels(APPENDIX_A_LEVELS)
    base = appearance.appearance_key(channels, _all_slots_empty(), aura=4)
    bumped = dict(channels)
    bumped["mass_upper"] = min(1000, bumped["mass_upper"] + 25)
    changed = appearance.appearance_key(bumped, _all_slots_empty(), aura=4)
    assert base != changed


def test_appearance_key_changes_when_aura_changes():
    channels = appearance.channels_from_levels(APPENDIX_A_LEVELS)
    a4 = appearance.appearance_key(channels, _all_slots_empty(), aura=4)
    a3 = appearance.appearance_key(channels, _all_slots_empty(), aura=3)
    assert a4 != a3


def test_appearance_key_stable_within_a_display_step():
    # §9.2: appearance is unchanged as long as no channel crosses a step of
    # 25 -- two distinct raw channel dicts that quantise identically produce
    # the same key.
    a = {"mass_upper": 450, "mass_lower": 150, "lean": 525, "bearing": 275, "weathering": 700, "prayer": 1000}
    b = {"mass_upper": 460, "mass_lower": 150, "lean": 525, "bearing": 275, "weathering": 700, "prayer": 1000}
    assert appearance.display(a["mass_upper"]) == appearance.display(b["mass_upper"]) == 450
    key_a = appearance.appearance_key(a, _all_slots_empty(), aura=4)
    key_b = appearance.appearance_key(b, _all_slots_empty(), aura=4)
    assert key_a == key_b


# --------------------------------------------------------------------------
# bake_id: T-DET-05 (shape, sensitivity, and its concatenate-then-hash definition)
# --------------------------------------------------------------------------

_BASE_BAKE_ARGS = dict(
    key="a" * 64,
    profile_sha="b" * 64,
    body_fp="c" * 64,
    clips_fp="d" * 64,
    worn_fps=["e" * 64, "f" * 64],
    camp_fps=["1" * 64, "2" * 64, "3" * 64, "4" * 64],
)


def test_T_DET_05_bake_id_is_64_char_lowercase_hex():
    got = appearance.bake_id(**_BASE_BAKE_ARGS)
    assert len(got) == 64
    assert got == got.lower()
    int(got, 16)  # raises ValueError if not valid hex


def test_T_DET_05_bake_id_is_deterministic():
    a = appearance.bake_id(**_BASE_BAKE_ARGS)
    b = appearance.bake_id(**_BASE_BAKE_ARGS)
    assert a == b


def test_T_DET_05_bake_id_matches_concatenate_then_hash_definition():
    # §9.5: the hex strings concatenated with no separators, then hashed.
    args = _BASE_BAKE_ARGS
    expected_payload = "".join(
        [args["key"], args["profile_sha"], args["body_fp"], args["clips_fp"], *args["worn_fps"], *args["camp_fps"]]
    )
    expected = hashlib.sha256(expected_payload.encode("ascii")).hexdigest()
    assert appearance.bake_id(**args) == expected


def test_T_DET_05_bake_id_with_no_worn_or_camp_fingerprints():
    args = dict(_BASE_BAKE_ARGS, worn_fps=[], camp_fps=[])
    got = appearance.bake_id(**args)
    expected_payload = "".join([args["key"], args["profile_sha"], args["body_fp"], args["clips_fp"]])
    assert got == hashlib.sha256(expected_payload.encode("ascii")).hexdigest()


@pytest.mark.parametrize(
    "field, new_value",
    [
        ("key", "z" * 64),
        ("profile_sha", "z" * 64),
        ("body_fp", "z" * 64),
        ("clips_fp", "z" * 64),
    ],
)
def test_T_DET_05_bake_id_sensitive_to_every_scalar_input(field, new_value):
    base = appearance.bake_id(**_BASE_BAKE_ARGS)
    changed_args = dict(_BASE_BAKE_ARGS)
    changed_args[field] = new_value
    changed = appearance.bake_id(**changed_args)
    assert base != changed


def test_T_DET_05_bake_id_sensitive_to_worn_fps_order():
    # No separators between concatenated hex strings, so the sequence -- not
    # just the set -- of worn fingerprints must matter, and order flips must
    # not accidentally collide (each fingerprint below is the same length).
    a = appearance.bake_id(**dict(_BASE_BAKE_ARGS, worn_fps=["e" * 64, "f" * 64]))
    b = appearance.bake_id(**dict(_BASE_BAKE_ARGS, worn_fps=["f" * 64, "e" * 64]))
    assert a != b


def test_T_DET_05_bake_id_sensitive_to_worn_fps_membership():
    a = appearance.bake_id(**dict(_BASE_BAKE_ARGS, worn_fps=["e" * 64]))
    b = appearance.bake_id(**dict(_BASE_BAKE_ARGS, worn_fps=["e" * 64, "f" * 64]))
    assert a != b


def test_T_DET_05_bake_id_sensitive_to_camp_fps():
    a = appearance.bake_id(**dict(_BASE_BAKE_ARGS, camp_fps=["1" * 64]))
    b = appearance.bake_id(**dict(_BASE_BAKE_ARGS, camp_fps=["1" * 64, "2" * 64]))
    assert a != b


# --------------------------------------------------------------------------
# camp_state: T-DET-04 (thresholds)
# --------------------------------------------------------------------------


@pytest.mark.parametrize(
    "idle_days, expected_state",
    [
        (0, "standing"), (1, "standing"),
        (2, "restless"), (3, "restless"),
        (4, "seated"), (6, "seated"),
        (7, "unpacked"), (13, "unpacked"),
        (14, "fire"), (20, "fire"),
        (21, "camped"), (1000, "camped"),
    ],
)
def test_T_DET_04_camp_state_thresholds(idle_days, expected_state):
    assert appearance.camp_state(idle_days) == expected_state


def test_T_DET_04_camp_state_clamps_negative_idle_days_to_zero():
    assert appearance.camp_state(-5) == "standing"


def test_T_DET_04_camp_state_with_custom_thresholds():
    custom = {"standing": 0, "seated": 10}
    assert appearance.camp_state(5, thresholds=custom) == "standing"
    assert appearance.camp_state(10, thresholds=custom) == "seated"
    assert appearance.camp_state(50, thresholds=custom) == "seated"


# --------------------------------------------------------------------------
# camp_transitions: T-DET-04 (the §9.6 clip sequence)
# --------------------------------------------------------------------------


def test_T_DET_04_transitions_equal_states_is_empty():
    for state in contract.CAMP_STATES:
        assert appearance.camp_transitions(state.id, state.id) == []


def test_T_DET_04_transitions_ascending_standing_to_seated():
    assert appearance.camp_transitions("standing", "seated") == ["crossfade", "sit_down"]


def test_T_DET_04_transitions_ascending_standing_to_fire_chains_every_enter_clip():
    assert appearance.camp_transitions("standing", "fire") == [
        "crossfade", "sit_down", "unpack", "light_fire",
    ]


def test_T_DET_04_transitions_ascending_one_step():
    assert appearance.camp_transitions("seated", "unpacked") == ["unpack"]


def test_T_DET_04_transitions_descending_to_standing_is_just_the_rise_clip():
    assert appearance.camp_transitions("seated", "standing") == ["rise_seated"]
    assert appearance.camp_transitions("camped", "standing") == ["rise_camped"]


def test_T_DET_04_transitions_descending_above_standing_rises_then_reascends():
    # §9.6: descending plays the departing state's rise clip, then -- if the
    # target is still above standing -- re-ascends from standing to the target.
    assert appearance.camp_transitions("fire", "seated") == ["rise_fire", "crossfade", "sit_down"]


def test_T_DET_04_transitions_descending_one_step_above_standing():
    assert appearance.camp_transitions("camped", "fire") == ["rise_camped", "crossfade", "sit_down", "unpack", "light_fire"]


def test_T_DET_04_transitions_restless_uses_crossfade_both_ways():
    assert appearance.camp_transitions("standing", "restless") == ["crossfade"]
    assert appearance.camp_transitions("restless", "standing") == ["crossfade"]


def test_T_DET_04_transition_clip_names_are_registered_clips_or_crossfade():
    clip_names = {c.name for c in contract.CLIPS}
    states = [s.id for s in contract.CAMP_STATES]
    for from_state in states:
        for to_state in states:
            for clip in appearance.camp_transitions(from_state, to_state):
                assert clip == "crossfade" or clip in clip_names, (from_state, to_state, clip)
