"""Tests for ironroad_bake.profile: Appendix E validation, sampled_frames'
stride-plus-markers rule, reduce_motion sampling, and the two shipped
profiles' canvases.
"""

from __future__ import annotations

import json
from pathlib import Path

import pytest

from ironroad_character import contract, render
from ironroad_bake import profile as profile_mod

REPO_ROOT = Path(__file__).resolve().parents[3]
PROFILES_DIR = REPO_ROOT / "design" / "assets" / "character" / "profiles"

_VALID = {
    "contract": "1.0.0",
    "kind": "bake_profile",
    "id": "t",
    "yaws_deg": [0, 90],
    "elevation_deg": 10,
    "pixels_per_metre": 64,
    "frames": {"stride": 2},
    "reduce_motion": False,
    "canvas": "derived",
}


def _write(tmp_path: Path, data: dict, name: str = "p.json") -> Path:
    path = tmp_path / name
    path.write_text(json.dumps(data), encoding="utf-8")
    return path


def test_a_valid_profile_loads(tmp_path):
    path = _write(tmp_path, _VALID)
    p = profile_mod.load_profile(path)
    assert p.id == "t"
    assert p.yaws_deg == (0, 90)
    assert p.elevation_deg == 10.0
    assert p.pixels_per_metre == 64.0
    assert p.frames == {"stride": 2}
    assert p.reduce_motion is False
    assert p.canvas == "derived"
    assert p.clips is None
    assert len(p.sha256) == 64


@pytest.mark.parametrize(
    "mutation",
    [
        {"yaws_deg": []},
        {"yaws_deg": [0.5, 90]},
        {"yaws_deg": "180"},
        {"elevation_deg": "10"},
        {"pixels_per_metre": 0},
        {"pixels_per_metre": -1},
        {"frames": {}},
        {"frames": {"stride": 0}},
        {"frames": {"stride": -2}},
        {"frames": {"stride": 1.5}},
        {"frames": {"all": False}},
        {"frames": {"all": True, "stride": 2}},
        {"reduce_motion": "false"},
        {"canvas": "authored"},
        {"clips": ["not_a_real_clip"]},
        {"clips": "idle_stand"},
        {"kind": "not_bake_profile"},
    ],
)
def test_each_malformed_field_is_rejected(tmp_path, mutation):
    data = dict(_VALID)
    data.update(mutation)
    path = _write(tmp_path, data)
    with pytest.raises(ValueError):
        profile_mod.load_profile(path)


def test_clips_extension_accepts_known_clip_names(tmp_path):
    data = dict(_VALID)
    data["clips"] = ["idle_stand"]
    path = _write(tmp_path, data)
    p = profile_mod.load_profile(path)
    assert p.clips == ("idle_stand",)


# --------------------------------------------------------------------------
# sampled_frames: stride + markers + once-clip last frame
# --------------------------------------------------------------------------


def _profile_with_stride(tmp_path, stride: int) -> profile_mod.Profile:
    data = dict(_VALID)
    data["frames"] = {"stride": stride}
    return profile_mod.load_profile(_write(tmp_path, data, f"stride_{stride}.json"))


def test_stride_2_sampling_keeps_the_unpack_marker(tmp_path):
    p = _profile_with_stride(tmp_path, 2)
    unpack = contract.clip_by_name("unpack")
    assert 40 in profile_mod.sampled_frames(unpack, p)


def test_a_stride_that_does_not_naturally_hit_a_marker_still_keeps_it(tmp_path):
    # Stride 7 does not naturally land on frame 40 (40 % 7 == 5): this is the
    # load-bearing version of the marker-union rule -- a bug that dropped the
    # marker union (only unioning the stride multiples) passes the stride=2
    # check above but fails this one.
    p = _profile_with_stride(tmp_path, 7)
    unpack = contract.clip_by_name("unpack")
    frames = profile_mod.sampled_frames(unpack, p)
    assert 40 in frames
    assert 40 % 7 != 0  # sanity: the marker really isn't a natural stride hit


def test_stride_3_sampling_keeps_every_rise_camped_marker_and_last_frame(tmp_path):
    p = _profile_with_stride(tmp_path, 3)
    rise_camped = contract.clip_by_name("rise_camped")
    frames = profile_mod.sampled_frames(rise_camped, p)
    for marker_frame in (25, 50, 80, 99):
        assert marker_frame in frames
    # None of the three non-99 markers are natural stride-3 hits -- otherwise
    # this wouldn't demonstrate the union rule.
    assert 25 % 3 != 0 and 50 % 3 != 0 and 80 % 3 != 0


def test_stride_sampling_is_sorted_and_unique(tmp_path):
    p = _profile_with_stride(tmp_path, 5)
    walk = contract.clip_by_name("walk")
    frames = profile_mod.sampled_frames(walk, p)
    assert frames == sorted(set(frames))


def test_frames_all_samples_every_frame(tmp_path):
    data = dict(_VALID)
    data["frames"] = {"all": True}
    p = profile_mod.load_profile(_write(tmp_path, data))
    idle = contract.clip_by_name("idle_stand")
    assert profile_mod.sampled_frames(idle, p) == list(range(idle.frames))


# --------------------------------------------------------------------------
# reduce_motion sampling
# --------------------------------------------------------------------------


def test_reduce_motion_samples_only_frame_0_of_idle_clips(tmp_path):
    data = dict(_VALID)
    data["reduce_motion"] = True
    p = profile_mod.load_profile(_write(tmp_path, data))
    for name in ("idle_stand", "idle_restless", "idle_seated", "idle_unpacked", "idle_fire", "idle_camped"):
        assert profile_mod.sampled_frames(contract.clip_by_name(name), p) == [0]


def test_reduce_motion_drops_locomotion_and_transition_clips_entirely(tmp_path):
    data = dict(_VALID)
    data["reduce_motion"] = True
    p = profile_mod.load_profile(_write(tmp_path, data))
    for name in ("walk", "walk_heavy", "walk_light", "sit_down", "unpack", "rise_camped"):
        assert profile_mod.sampled_frames(contract.clip_by_name(name), p) == []


# --------------------------------------------------------------------------
# The two shipped profiles
# --------------------------------------------------------------------------


@pytest.mark.skipif(not PROFILES_DIR.exists(), reason="design/assets/character/profiles not present")
def test_journey_profile_loads_and_matches_the_design():
    p = profile_mod.load_profile(PROFILES_DIR / "journey.json")
    assert p.yaws_deg == (180, 225, 270, 315, 0, 45, 90, 135)
    assert p.elevation_deg == 20.0
    assert p.pixels_per_metre == 64.0
    assert p.frames == {"stride": 2}
    assert p.reduce_motion is False
    assert p.clips is None
    assert profile_mod.canvas_size(p) == render.canvas_for_render_volume(64.0, 20.0)
    # Pinned literally (Opus QA L1): the design's own worked example says
    # 217x210, but render.canvas_for_render_volume(64, 20) actually computes
    # 218x210 -- a real design/code mismatch, reported in the implementer's
    # final report, not silently matched to the wrong number here.
    assert profile_mod.canvas_size(p) == (218, 210)


@pytest.mark.skipif(not PROFILES_DIR.exists(), reason="design/assets/character/profiles not present")
def test_equipment_profile_loads_and_matches_the_design():
    p = profile_mod.load_profile(PROFILES_DIR / "equipment.json")
    assert p.yaws_deg == (0, 45, 90, 135, 180, 225, 270, 315)
    assert p.elevation_deg == 10.0
    assert p.pixels_per_metre == 160.0
    assert p.clips == ("idle_stand",)
    assert profile_mod.canvas_size(p) == render.canvas_for_render_volume(160.0, 10.0)


@pytest.mark.skipif(not PROFILES_DIR.exists(), reason="design/assets/character/profiles not present")
def test_journey_and_equipment_canvases_differ():
    journey = profile_mod.load_profile(PROFILES_DIR / "journey.json")
    equipment = profile_mod.load_profile(PROFILES_DIR / "equipment.json")
    assert profile_mod.canvas_size(journey) != profile_mod.canvas_size(equipment)
