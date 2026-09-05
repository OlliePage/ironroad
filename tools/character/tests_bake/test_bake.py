"""Tests for ironroad_bake.bake: the T-DET-05 bake id golden vector,
determinism, atlas schema validation, sprite sizing, props-layer presence
and a worn-item pixel difference -- all against small, fast profiles so the
suite stays quick; assets/character/scripts/bake_demo_set.py (Task 7)
exercises the real journey/equipment profiles.
"""

from __future__ import annotations

import json
from pathlib import Path

import numpy as np
import pytest

from ironroad_character import contract, render
from ironroad_bake import bake, profile as profile_mod

REPO_ROOT = Path(__file__).resolve().parents[3]
ASSETS_ROOT = REPO_ROOT / "assets" / "character"
BODY_PATH = ASSETS_ROOT / "body" / "base_body.glb"
APPENDIX_A_PATH = ASSETS_ROOT / "appearances" / "appendix_a.json"
JOURNEY_PROFILE_PATH = ASSETS_ROOT / "profiles" / "journey.json"
PREVIEW_PATH = ASSETS_ROOT / "appearances" / "preview.json"
PREVIEW_TUNIC_PATH = ASSETS_ROOT / "appearances" / "preview_tunic.json"

pytestmark = pytest.mark.skipif(not BODY_PATH.exists(), reason="committed character assets not present")


def _write_profile(tmp_path: Path, name: str, **overrides) -> Path:
    data = {
        "contract": "1.0.0",
        "kind": "bake_profile",
        "id": name,
        "yaws_deg": [180],
        "elevation_deg": 20,
        "pixels_per_metre": 48,
        "frames": {"stride": 120},
        "reduce_motion": False,
        "canvas": "derived",
    }
    data.update(overrides)
    path = tmp_path / f"{name}.json"
    path.write_text(json.dumps(data), encoding="utf-8")
    return path


# --------------------------------------------------------------------------
# T-DET-05: a real, pinned bake id vector
# --------------------------------------------------------------------------


@pytest.mark.skipif(not APPENDIX_A_PATH.exists() or not JOURNEY_PROFILE_PATH.exists(), reason="committed appearance/profile not present")
def test_bake_id_golden_vector_for_appendix_a_and_journey():
    from ironroad_character import appearance as appearance_mod

    appearance_input = json.loads(APPENDIX_A_PATH.read_text())
    levels = appearance_input["levels"]
    worn = appearance_input.get("worn", {}) or {}
    channels = appearance_mod.channels_from_levels(levels)
    aura_tier = appearance_mod.aura_tier(int(levels["prayer"]))
    key = appearance_mod.appearance_key(channels, worn, aura_tier)
    # Appendix A's own golden key (tools/character/README.md).
    assert key == "75b94b50f889a0afc05f851b0c466cefdbfc2d9d12f8ed306f380ca1cf171095"

    journey_profile = profile_mod.load_profile(JOURNEY_PROFILE_PATH)
    bake_id = bake._compute_bake_id(REPO_ROOT, key, journey_profile, worn)
    # Computed once (see the implementer's report) against the committed
    # manifests and pinned here: any change to the appearance key, the
    # profile bytes, or any input's manifest fingerprint changes this.
    assert bake_id == "dc0bb0f9e13aae9926adf564e9cdf0daf1d6d249b569bc41e2d4f23736f66f77"


def test_bake_id_changes_when_the_profile_changes(tmp_path):
    from ironroad_character import appearance as appearance_mod

    appearance_input = json.loads(APPENDIX_A_PATH.read_text())
    levels = appearance_input["levels"]
    worn = appearance_input.get("worn", {}) or {}
    channels = appearance_mod.channels_from_levels(levels)
    aura_tier = appearance_mod.aura_tier(int(levels["prayer"]))
    key = appearance_mod.appearance_key(channels, worn, aura_tier)

    journey_profile = profile_mod.load_profile(JOURNEY_PROFILE_PATH)
    original_id = bake._compute_bake_id(REPO_ROOT, key, journey_profile, worn)

    mutated = json.loads(JOURNEY_PROFILE_PATH.read_text())
    mutated["frames"] = {"stride": 3}
    mutated_path = tmp_path / "journey_mutated.json"
    mutated_path.write_text(json.dumps(mutated), encoding="utf-8")
    mutated_profile = profile_mod.load_profile(mutated_path)
    mutated_id = bake._compute_bake_id(REPO_ROOT, key, mutated_profile, worn)

    assert original_id != mutated_id


# --------------------------------------------------------------------------
# Determinism: baking twice is byte-identical
# --------------------------------------------------------------------------


def test_baking_twice_is_byte_identical(tmp_path):
    profile_path = _write_profile(tmp_path, "tiny", yaws_deg=[180], frames={"stride": 30}, clips=["idle_stand"])
    out1 = bake.bake(PREVIEW_PATH, profile_path, out_root=tmp_path / "bakes1", force=True)
    out2 = bake.bake(PREVIEW_PATH, profile_path, out_root=tmp_path / "bakes2", force=True)
    sheet1 = (out1 / "sheet.png").read_bytes()
    sheet2 = (out2 / "sheet.png").read_bytes()
    atlas1 = (out1 / "atlas.json").read_bytes()
    atlas2 = (out2 / "atlas.json").read_bytes()
    assert sheet1 == sheet2
    assert atlas1 == atlas2


def test_parallel_bake_matches_serial_bake_byte_for_byte(tmp_path):
    # Multiple yaws and clips so there is more than one (clip, yaw) work unit
    # to actually distribute across workers -- jobs=3 with a single unit
    # would not exercise the reassembly-order logic at all.
    profile_path = _write_profile(
        tmp_path, "parallel_check", yaws_deg=[0, 90, 180], frames={"stride": 30}, clips=["idle_stand", "idle_camped"]
    )
    out_serial = bake.bake(PREVIEW_PATH, profile_path, out_root=tmp_path / "bakes_serial", force=True, jobs=1)
    out_parallel = bake.bake(PREVIEW_PATH, profile_path, out_root=tmp_path / "bakes_parallel", force=True, jobs=3)
    assert out_serial.name == out_parallel.name  # same bake id: jobs is not part of it
    assert (out_serial / "sheet.png").read_bytes() == (out_parallel / "sheet.png").read_bytes()
    assert (out_serial / "atlas.json").read_bytes() == (out_parallel / "atlas.json").read_bytes()


def test_bake_skips_when_already_baked_unless_forced(tmp_path, capsys):
    profile_path = _write_profile(tmp_path, "tiny2", yaws_deg=[180], frames={"stride": 60}, clips=["idle_stand"])
    out_root = tmp_path / "bakes"
    out_dir = bake.bake(PREVIEW_PATH, profile_path, out_root=out_root, force=True)
    written_at = (out_dir / "atlas.json").read_bytes()
    capsys.readouterr()
    out_dir_2 = bake.bake(PREVIEW_PATH, profile_path, out_root=out_root, force=False)
    captured = capsys.readouterr()
    assert out_dir_2 == out_dir
    assert "already baked" in captured.out
    assert (out_dir / "atlas.json").read_bytes() == written_at


# --------------------------------------------------------------------------
# Atlas schema validation
# --------------------------------------------------------------------------


def test_atlas_validates_against_its_own_schema(tmp_path):
    profile_path = _write_profile(
        tmp_path, "schema_check", yaws_deg=[180, 0], frames={"stride": 60}, clips=["idle_stand", "idle_camped"]
    )
    out_dir = bake.bake(PREVIEW_PATH, profile_path, out_root=tmp_path / "bakes", force=True)
    atlas_dict = json.loads((out_dir / "atlas.json").read_text())

    sheet_w, sheet_h = atlas_dict["sheet"]["width"], atlas_dict["sheet"]["height"]
    canvas_w, canvas_h = atlas_dict["canvas"]["width"], atlas_dict["canvas"]["height"]

    for yaw, ground in atlas_dict["ground_by_yaw"].items():
        assert 0 <= ground[0] <= canvas_w
        assert 0 <= ground[1] <= canvas_h

    for clip_entry in atlas_dict["clips"]:
        for yaw_key, frames in clip_entry["frames_by_yaw"].items():
            assert len(frames) == len(clip_entry["sampled_frames"])
            for frame_entry in frames:
                for layer_key in ("character", "props"):
                    sprite = frame_entry[layer_key]
                    if sprite is None:
                        continue
                    assert sprite["x"] + sprite["w"] <= sheet_w
                    assert sprite["y"] + sprite["h"] <= sheet_h
                    ox, oy = sprite["origin"]
                    assert -1 <= ox <= canvas_w + 1
                    assert -1 <= oy <= canvas_h + 1


# --------------------------------------------------------------------------
# Sprite sizing, props layer presence, worn-item pixel difference
# --------------------------------------------------------------------------


def test_idle_stand_character_sprite_is_roughly_115px_tall(tmp_path):
    profile_path = _write_profile(
        tmp_path, "size_check", yaws_deg=[180], elevation_deg=20, pixels_per_metre=64, frames={"stride": 120}, clips=["idle_stand"]
    )
    out_dir = bake.bake(PREVIEW_PATH, profile_path, out_root=tmp_path / "bakes", force=True)
    atlas_dict = json.loads((out_dir / "atlas.json").read_text())
    frame0 = atlas_dict["clips"][0]["frames_by_yaw"]["180"][0]
    height_px = frame0["character"]["h"]
    assert abs(height_px - 115) <= 10


def test_props_layer_null_on_idle_stand_non_null_on_idle_camped(tmp_path):
    profile_path = _write_profile(
        tmp_path, "props_check", yaws_deg=[180], frames={"stride": 120}, clips=["idle_stand", "idle_camped"]
    )
    out_dir = bake.bake(PREVIEW_PATH, profile_path, out_root=tmp_path / "bakes", force=True)
    atlas_dict = json.loads((out_dir / "atlas.json").read_text())
    by_name = {c["name"]: c for c in atlas_dict["clips"]}
    assert by_name["idle_stand"]["frames_by_yaw"]["180"][0]["props"] is None
    assert by_name["idle_camped"]["frames_by_yaw"]["180"][0]["props"] is not None


@pytest.mark.skipif(not (ASSETS_ROOT / "garments" / "tunic_linen" / "tunic_linen.glb").exists(), reason="committed tunic_linen.glb not present")
def test_preview_tunic_sheet_differs_from_preview(tmp_path):
    profile_path = _write_profile(tmp_path, "tunic_check", yaws_deg=[180], frames={"stride": 120}, clips=["idle_stand"])
    out_bare = bake.bake(PREVIEW_PATH, profile_path, out_root=tmp_path / "bakes_bare", force=True)
    out_tunic = bake.bake(PREVIEW_TUNIC_PATH, profile_path, out_root=tmp_path / "bakes_tunic", force=True)
    assert out_bare != out_tunic  # different worn set -> different bake id
    sheet_bare = (out_bare / "sheet.png").read_bytes()
    sheet_tunic = (out_tunic / "sheet.png").read_bytes()
    assert sheet_bare != sheet_tunic
