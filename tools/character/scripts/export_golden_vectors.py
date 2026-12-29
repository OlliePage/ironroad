"""Export golden vectors for the Swift determinism port (S3, plan B).

`game/tests/Fixtures/avatar/golden-vectors.json` is a fixture the Swift port tests
against so `game/sources/IronroadCore/Avatar/` never has to be hand-verified
against the contract text; it is checked against the numbers this script gets
straight out of `ironroad_character.appearance` and `.contract`, the same
functions `tests/test_appearance.py` (T-DET-01, T-DET-02, T-DET-04, T-DET-05)
already exercises.

Run from the current checkout root with its venv and `PYTHONPATH` pointing
at `tools/character`:

    PYTHONPATH=tools/character \\
        .venv/bin/python \\
        tools/character/scripts/export_golden_vectors.py

Every number below is produced by calling into `appearance`/`contract`/
`mathutil` directly -- nothing here is a hand-typed expected value except the
input level sets and fingerprint placeholders, so a change to those modules'
behaviour changes this file's output on the next run rather than silently
diverging from it.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

_SCRIPTS_DIR = Path(__file__).resolve().parent
_CHARACTER_DIR = _SCRIPTS_DIR.parent
_REPO_ROOT = _CHARACTER_DIR.parent.parent
sys.path.insert(0, str(_CHARACTER_DIR))

from ironroad_character import appearance, contract, mathutil  # noqa: E402

OUT_PATH = _REPO_ROOT / "game/tests" / "Fixtures" / "avatar" / "golden-vectors.json"

SCHEMA = 1

# --------------------------------------------------------------------------
# Level sets (§2.1 skill order, all fifteen ids present)
# --------------------------------------------------------------------------

APPENDIX_A_LEVELS = {
    "chest": 60, "back": 55, "shoulders": 50, "biceps": 45, "triceps": 45,
    "forearms": 30, "quads": 20, "hamstrings": 15, "glutes": 25, "calves": 10,
    "core": 40, "endurance": 70, "conditioning": 35, "flexibility": 20, "prayer": 99,
}

# app/sources/Shared/PreviewSkillState.swift's sample levels, lifted by hand from that
# file (chest 62 ... prayer 45); kept in sync there is nothing to import here,
# so a change to those samples requires re-running this export.
PREVIEW_SKILL_STATE_LEVELS = {
    "chest": 62, "back": 64, "shoulders": 58, "biceps": 55, "triceps": 57,
    "forearms": 44, "quads": 61, "hamstrings": 52, "glutes": 54, "calves": 38,
    "core": 47, "endurance": 66, "conditioning": 49, "flexibility": 33, "prayer": 45,
}

LEVEL_1_EVERYWHERE = {skill.id: 1 for skill in contract.SKILLS}
LEVEL_99_EVERYWHERE = {skill.id: 99 for skill in contract.SKILLS}

# Three fixed, arbitrary-looking level sets for extra channel-math coverage.
# Not randomly generated (§9 forbids randomness in anything hashed); these are
# literal, fixed numbers chosen to spread across the [1, 99] range unevenly.
RANDOM_LOOKING_A = {
    "chest": 73, "back": 12, "shoulders": 45, "biceps": 88, "triceps": 3,
    "forearms": 67, "quads": 29, "hamstrings": 91, "glutes": 56, "calves": 14,
    "core": 82, "endurance": 37, "conditioning": 95, "flexibility": 8, "prayer": 63,
}
RANDOM_LOOKING_B = {
    "chest": 5, "back": 99, "shoulders": 22, "biceps": 41, "triceps": 77,
    "forearms": 16, "quads": 60, "hamstrings": 34, "glutes": 89, "calves": 50,
    "core": 7, "endurance": 93, "conditioning": 25, "flexibility": 71, "prayer": 48,
}
RANDOM_LOOKING_C = {
    "chest": 31, "back": 58, "shoulders": 9, "biceps": 76, "triceps": 42,
    "forearms": 97, "quads": 18, "hamstrings": 65, "glutes": 3, "calves": 84,
    "core": 52, "endurance": 11, "conditioning": 69, "flexibility": 38, "prayer": 94,
}

CHANNEL_LEVEL_SETS = [
    ("appendix_a", APPENDIX_A_LEVELS),
    ("preview_skill_state", PREVIEW_SKILL_STATE_LEVELS),
    ("level_1_everywhere", LEVEL_1_EVERYWHERE),
    ("level_99_everywhere", LEVEL_99_EVERYWHERE),
    ("random_looking_a", RANDOM_LOOKING_A),
    ("random_looking_b", RANDOM_LOOKING_B),
    ("random_looking_c", RANDOM_LOOKING_C),
]


def build_channels_vectors() -> list[dict]:
    vectors = []
    for label, levels in CHANNEL_LEVEL_SETS:
        assert set(levels) == {s.id for s in contract.SKILLS}, label
        channels = appearance.channels_from_levels(levels)
        vectors.append({"label": label, "levels": dict(levels), "channels": channels})
    return vectors


# --------------------------------------------------------------------------
# display(): boundary values from test_appearance.py's own quantisation cases
# --------------------------------------------------------------------------

DISPLAY_INPUTS = [0, 1, 24, 25, 26, 474, 500, 704, 974, 975, 999, 1000]


def build_display_vectors() -> list[dict]:
    return [{"channel": c, "display": appearance.display(c)} for c in DISPLAY_INPUTS]


# --------------------------------------------------------------------------
# aura_tier(): the exact §2.12 band edges test_appearance.py parametrizes
# --------------------------------------------------------------------------

AURA_TIER_INPUTS = [1, 19, 20, 49, 50, 79, 80, 98, 99]


def build_aura_tier_vectors() -> list[dict]:
    return [
        {"prayer_level": level, "tier": appearance.aura_tier(level)}
        for level in AURA_TIER_INPUTS
    ]


# --------------------------------------------------------------------------
# appearance_key(): channels + worn + aura -> canonical bytes -> sha256 hex
# --------------------------------------------------------------------------


def _all_slots_empty() -> dict[str, None]:
    return {slot.id: None for slot in contract.SLOTS}


def _appearance_key_vector(label: str, channels: dict, worn_sparse: dict, aura: int) -> dict:
    """`worn_sparse` lists only non-empty slots; `appearance_key` treats a
    missing key the same as an explicit `None` (`worn.get(slot.id)`), so this
    mirrors how a real caller builds the `worn` argument.
    """
    worn_full = dict(_all_slots_empty())
    worn_full.update(worn_sparse)
    payload = {
        "key_schema": contract.KEY_SCHEMA,
        "channels": [
            appearance.display(channels["mass_upper"]),
            appearance.display(channels["mass_lower"]),
            appearance.display(channels["lean"]),
            appearance.display(channels["bearing"]),
            appearance.display(channels["weathering"]),
            appearance.display(channels["prayer"]),
        ],
        "worn": [worn_full[slot.id] for slot in contract.SLOTS],
        "aura": int(aura),
    }
    canonical_bytes = mathutil.canonical_json(payload)
    key = mathutil.sha256_hex(canonical_bytes)
    # Cross-check against the module function itself, not just the payload
    # rebuilt by hand above -- a bug in how appearance_key assembles its own
    # payload would otherwise cancel out against this test's rebuild.
    direct_key = appearance.appearance_key(channels, worn_sparse, aura=aura)
    assert direct_key == key, (label, direct_key, key)
    return {
        "label": label,
        "channels": channels,
        "worn": worn_sparse,
        "aura": int(aura),
        "canonical": canonical_bytes.decode("ascii"),
        "key": key,
    }


def build_appearance_key_vectors() -> list[dict]:
    appendix_a_channels = appearance.channels_from_levels(APPENDIX_A_LEVELS)
    preview_channels = appearance.channels_from_levels(PREVIEW_SKILL_STATE_LEVELS)
    level1_channels = appearance.channels_from_levels(LEVEL_1_EVERYWHERE)
    level99_channels = appearance.channels_from_levels(LEVEL_99_EVERYWHERE)

    vectors = [
        _appearance_key_vector("appendix_a_bare", appendix_a_channels, {}, aura=4),
        _appearance_key_vector(
            "appendix_a_head_and_feet",
            appendix_a_channels,
            {"head": "helm_iron", "feet": "boots_leather"},
            aura=4,
        ),
        _appearance_key_vector(
            "preview_skill_state_dressed",
            preview_channels,
            {"body": "tunic_linen", "weapon": "spear_ash"},
            aura=appearance.aura_tier(PREVIEW_SKILL_STATE_LEVELS["prayer"]),
        ),
        _appearance_key_vector("level_1_everywhere_bare", level1_channels, {}, aura=0),
        _appearance_key_vector(
            "level_99_everywhere_dressed",
            level99_channels,
            {"body": "tunic_linen", "weapon": "spear_ash", "head": "helm_iron"},
            aura=4,
        ),
    ]

    # Pin the known Appendix A golden hex from tools/character/README.md so a
    # regression in this script itself (not just in appearance.py) is caught.
    appendix_a_bare = vectors[0]
    assert appendix_a_bare["key"] == (
        "75b94b50f889a0afc05f851b0c466cefdbfc2d9d12f8ed306f380ca1cf171095"[:64]
    ), appendix_a_bare["key"]
    return vectors


# --------------------------------------------------------------------------
# camp_state(): every threshold and threshold - 1, plus the explicit
# boundary cases test_appearance.py's T-DET-04 parametrization uses.
# --------------------------------------------------------------------------


def build_camp_state_vectors() -> list[dict]:
    days_seen: set[int] = set()
    vectors: list[dict] = []

    def add(days: int) -> None:
        if days in days_seen:
            return
        days_seen.add(days)
        vectors.append({"idle_days": days, "state": appearance.camp_state(days)})

    for threshold in sorted(contract.CAMP_THRESHOLDS_DEFAULT.values()):
        add(threshold)
        add(threshold - 1)

    for days in [0, 1, 2, 3, 4, 6, 7, 13, 14, 20, 21, 1000, -5]:
        add(days)

    vectors.sort(key=lambda v: v["idle_days"])
    return vectors


# --------------------------------------------------------------------------
# camp_transitions(): every ordered pair of the six §2.11 camp states
# --------------------------------------------------------------------------


def build_camp_transitions_vectors() -> list[dict]:
    state_ids = [state.id for state in contract.CAMP_STATES]
    vectors = []
    for from_state in state_ids:
        for to_state in state_ids:
            clips = appearance.camp_transitions(from_state, to_state)
            vectors.append({"from": from_state, "to": to_state, "clips": clips})
    return vectors


# --------------------------------------------------------------------------
# bake_id(): placeholder-fingerprint cases (mirroring test_appearance.py's
# T-DET-05 base args) plus one against the real committed manifests.
# --------------------------------------------------------------------------


def _manifest_fingerprint(manifest_path: Path) -> str:
    data = json.loads(manifest_path.read_text(encoding="utf-8"))
    fingerprint = data["fingerprint"]
    assert isinstance(fingerprint, str) and len(fingerprint) == 64, manifest_path
    return fingerprint


def build_bake_id_vectors(notes: dict) -> list[dict]:
    vectors = []

    placeholder_a = dict(
        key="a" * 64,
        profile_sha256="b" * 64,
        body="c" * 64,
        clips="d" * 64,
        worn=["e" * 64, "f" * 64],
        camp=["1" * 64, "2" * 64, "3" * 64, "4" * 64],
    )
    placeholder_b = dict(
        key="9" * 64,
        profile_sha256="8" * 64,
        body="7" * 64,
        clips="6" * 64,
        worn=["f" * 64, "e" * 64],  # order swapped relative to placeholder_a
        camp=["4" * 64, "3" * 64, "2" * 64, "1" * 64],
    )

    for entry in (placeholder_a, placeholder_b):
        bake_id = appearance.bake_id(
            key=entry["key"],
            profile_sha=entry["profile_sha256"],
            body_fp=entry["body"],
            clips_fp=entry["clips"],
            worn_fps=entry["worn"],
            camp_fps=entry["camp"],
        )
        vectors.append({**entry, "bake_id": bake_id})

    # The real case: committed manifests' fingerprints, in §2.8 slot order for
    # worn (weapon is slot 4, body is slot 5, so weapon precedes body) and
    # CAMP_PROPS order for camp.
    assets = _REPO_ROOT / "design" / "assets" / "character"
    body_fp = _manifest_fingerprint(assets / "body" / "base_body.manifest.json")
    clips_fp = _manifest_fingerprint(assets / "body" / "clips.manifest.json")
    spear_ash_fp = _manifest_fingerprint(assets / "props" / "spear_ash" / "spear_ash.manifest.json")
    tunic_linen_fp = _manifest_fingerprint(assets / "garments" / "tunic_linen" / "tunic_linen.manifest.json")
    camp_fps = [
        _manifest_fingerprint(assets / "props" / "pack_worn" / "pack_worn.manifest.json"),
        _manifest_fingerprint(assets / "props" / "pack_ground" / "pack_ground.manifest.json"),
        _manifest_fingerprint(assets / "props" / "fire" / "fire.manifest.json"),
        _manifest_fingerprint(assets / "props" / "bedroll" / "bedroll.manifest.json"),
    ]

    journey_profile_path = assets / "profiles" / "journey.json"
    if journey_profile_path.exists():
        profile_sha256 = mathutil.sha256_file(journey_profile_path)
        notes["journey_profile_sha256"] = "computed from the committed design/assets/character/profiles/journey.json"
    else:
        # Plan A had not written design/assets/character/profiles/journey.json yet
        # when this file was generated; §11.4 makes the profile a product
        # decision, not something this export can invent, so a fixed
        # placeholder stands in and this note records that it is one.
        profile_sha256 = "0" * 64
        notes["journey_profile_sha256"] = (
            "design/assets/character/profiles/journey.json did not exist when this "
            "file was generated (plan A writes it); profile_sha256 below is "
            "the fixed placeholder '0' * 64, not a real digest."
        )

    preview_channels = appearance.channels_from_levels(PREVIEW_SKILL_STATE_LEVELS)
    preview_aura = appearance.aura_tier(PREVIEW_SKILL_STATE_LEVELS["prayer"])
    preview_key = appearance.appearance_key(
        preview_channels, {"body": "tunic_linen", "weapon": "spear_ash"}, aura=preview_aura
    )
    worn_fps = [spear_ash_fp, tunic_linen_fp]  # weapon (slot 4) before body (slot 5)
    real_bake_id = appearance.bake_id(
        key=preview_key,
        profile_sha=profile_sha256,
        body_fp=body_fp,
        clips_fp=clips_fp,
        worn_fps=worn_fps,
        camp_fps=camp_fps,
    )
    vectors.append({
        "label": "preview_skill_state_dressed_real_fingerprints",
        "key": preview_key,
        "profile_sha256": profile_sha256,
        "body": body_fp,
        "clips": clips_fp,
        "worn": worn_fps,
        "camp": camp_fps,
        "bake_id": real_bake_id,
    })
    return vectors


def main() -> None:
    notes: dict = {}
    document = {
        "schema": SCHEMA,
        "channels": build_channels_vectors(),
        "display": build_display_vectors(),
        "aura_tier": build_aura_tier_vectors(),
        "appearance_key": build_appearance_key_vectors(),
        "camp_state": build_camp_state_vectors(),
        "camp_transitions": build_camp_transitions_vectors(),
        "bake_id": build_bake_id_vectors(notes),
        "camp_thresholds": dict(contract.CAMP_THRESHOLDS_DEFAULT),
        "slots_in_order": [slot.id for slot in contract.SLOTS],
        "camp_props_in_order": [prop.id for prop in contract.CAMP_PROPS],
        "notes": notes,
    }

    OUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    OUT_PATH.write_text(
        json.dumps(document, indent=2, sort_keys=True) + "\n", encoding="utf-8"
    )
    print(f"wrote {OUT_PATH} ({OUT_PATH.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
