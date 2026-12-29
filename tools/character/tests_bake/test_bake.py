"""Tests for ironroad_bake.bake: the T-DET-05 bake id golden vector,
determinism, atlas schema validation, sprite sizing, props-layer presence
and a worn-item pixel difference -- all against small, fast profiles so the
suite stays quick; design/assets/character/scripts/bake_demo_set.py (Task 7)
exercises the real journey/equipment profiles.
"""

from __future__ import annotations

import json
from pathlib import Path

import numpy as np
import pytest

from types import SimpleNamespace

from ironroad_character import contract, render
from ironroad_bake import aura, bake, compose, profile as profile_mod, raster

REPO_ROOT = Path(__file__).resolve().parents[3]
ASSETS_ROOT = REPO_ROOT / "design" / "assets" / "character"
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
    # Computed against the committed manifests and pinned here: any change to
    # the appearance key, the profile bytes, or any input's manifest
    # fingerprint changes this -- which is exactly what happened, twice, to
    # this pin during this fix round: a concurrent process has been rebuilding
    # assets under design/assets/character/{body,garments,props} in this SHARED
    # worktree while this implementer worked (uncommitted each time; first
    # just base_body/clips, then every garment and prop manifest too). This
    # implementer never touched, rebuilt, or ran anything under those
    # off-limits paths. Escalated in the final report as a live cross-agent
    # worktree collision, not chased further here beyond this last re-pin
    # against whatever was on disk when this was written -- if it is stale
    # again by the time this runs, that is further evidence of the same
    # collision, not a bug in bake_id's computation (see the sibling test
    # below, which proves the computation itself responds correctly to a
    # deliberate input change).
    assert bake_id == "bf3ab78892caeb70d029fcaae54af1a523a70424d36baeb003057310122955df"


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
    sheet1 = (out1 / "sheet_0.png").read_bytes()
    sheet2 = (out2 / "sheet_0.png").read_bytes()
    atlas1 = (out1 / "atlas.json").read_bytes()
    atlas2 = (out2 / "atlas.json").read_bytes()
    assert sheet1 == sheet2
    assert atlas1 == atlas2


def test_parallel_bake_matches_serial_bake_byte_for_byte(tmp_path):
    # Multiple yaws and clips so there is more than one work unit
    # to actually distribute across workers -- jobs=3 with a single unit
    # would not exercise the reassembly-order logic at all.
    profile_path = _write_profile(
        tmp_path, "parallel_check", yaws_deg=[0, 90, 180], frames={"stride": 30}, clips=["idle_stand", "idle_camped"]
    )
    out_serial = bake.bake(PREVIEW_PATH, profile_path, out_root=tmp_path / "bakes_serial", force=True, jobs=1)
    out_parallel = bake.bake(PREVIEW_PATH, profile_path, out_root=tmp_path / "bakes_parallel", force=True, jobs=3)
    assert out_serial.name == out_parallel.name  # same bake id: jobs is not part of it
    assert (out_serial / "sheet_0.png").read_bytes() == (out_parallel / "sheet_0.png").read_bytes()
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

    sheets = atlas_dict["sheets"]
    assert atlas_dict["sheet"] == sheets[0]  # M5: page 0, kept for pre-paging readers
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
                    assert 0 <= sprite["page"] < len(sheets)
                    page = sheets[sprite["page"]]
                    assert sprite["x"] + sprite["w"] <= page["width"]
                    assert sprite["y"] + sprite["h"] <= page["height"]
                    # origin is the crop's top-left in canvas pixels
                    # (atlas.crop never returns a coordinate outside the
                    # canvas it cropped), so origin + the sprite's own size
                    # -- its bottom-right in canvas pixels -- must fit inside
                    # the canvas too, not just the top-left corner.
                    ox, oy = sprite["origin"]
                    assert 0 <= ox and ox + sprite["w"] <= canvas_w
                    assert 0 <= oy and oy + sprite["h"] <= canvas_h


def test_paging_forces_two_pages_and_every_rect_names_a_real_page(tmp_path, monkeypatch):
    # M5: force a tiny page height so even this small profile's sprites must
    # split across pages, and check every sprite rect's "page" indexes a
    # real entry in "sheets".
    monkeypatch.setattr(bake, "_MAX_SHEET_HEIGHT", 40)
    profile_path = _write_profile(tmp_path, "paging_check", yaws_deg=[0, 90, 180], frames={"stride": 60}, clips=["idle_stand"])
    out_dir = bake.bake(PREVIEW_PATH, profile_path, out_root=tmp_path / "bakes", force=True)
    atlas_dict = json.loads((out_dir / "atlas.json").read_text())

    sheets = atlas_dict["sheets"]
    assert len(sheets) >= 2
    for i, sheet_meta in enumerate(sheets):
        assert (out_dir / sheet_meta["file"]).exists()
        # Not a strict <= 40: a single sprite taller than the page limit still
        # gets its own page rather than being split (same exception pack()'s
        # own docstring already makes for max_width), and these character
        # sprites are themselves well over 40px tall -- the real, load-bearing
        # claim is that paging actually split the sprites onto >1 page.

    seen_pages = set()
    for clip_entry in atlas_dict["clips"]:
        for frames in clip_entry["frames_by_yaw"].values():
            for frame_entry in frames:
                for layer_key in ("character", "props"):
                    sprite = frame_entry[layer_key]
                    if sprite is None:
                        continue
                    assert 0 <= sprite["page"] < len(sheets)
                    seen_pages.add(sprite["page"])
    assert len(seen_pages) >= 2, "the forced small page height never actually produced sprites on more than one page"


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
    sheet_bare = (out_bare / "sheet_0.png").read_bytes()
    sheet_tunic = (out_tunic / "sheet_0.png").read_bytes()
    assert sheet_bare != sheet_tunic


# --------------------------------------------------------------------------
# Rim and motes must be bounded by the character's own geometry, not the
# aura-pool-extended canvas (Opus QA M3+M4: measured 36% of rim pixels over
# 6px from any character pixel, 79% of mote pixels off the character).
# --------------------------------------------------------------------------


def test_rim_and_motes_are_bounded_by_the_characters_own_silhouette(monkeypatch):
    assets = compose.load_assets(REPO_ROOT, {})
    rig = compose.build_rig(assets.body)
    levels = json.loads(PREVIEW_PATH.read_text())["levels"]
    state = compose.appearance_state(levels, {})
    profile = SimpleNamespace(elevation_deg=20.0, pixels_per_metre=64.0, reduce_motion=False)
    geo = compose.frame_geometry(assets, rig, state, "idle_stand", 0, 180.0, profile)

    camera = render.Camera(yaw_deg=180.0, elevation_deg=20.0, pixels_per_metre=64.0)
    canvas_w, canvas_h = render.canvas_for_render_volume(64.0, 20.0)
    origin = bake._render_volume_origin(camera)

    # Ground truth: the character's own alpha, built exactly the way
    # _View.character builds `geom` internally, with no aura at all.
    ss = bake._SUPERSAMPLE
    ss_camera = render.Camera(yaw_deg=180.0, elevation_deg=20.0, pixels_per_metre=64.0 * ss)
    layer = geo["character"]
    V, F, N, UV, MPT = bake._flatten_batches(layer.batches)
    geom_ss = raster.rasterize(
        V, F, ss_camera, canvas_w * ss, canvas_h * ss, origin,
        normals=N, uvs=UV, materials_per_tri=MPT, materials=layer.materials, textures=layer.textures,
    )
    geom_final = render._downsample_premultiplied(geom_ss, ss)
    ref_mask = geom_final[..., 3] > 0
    assert ref_mask.any()

    from scipy import ndimage

    dist_from_ref = ndimage.distance_transform_edt(~ref_mask)

    # Rim is GOLD by default, same as pool -- give it a colour nothing else
    # in the scene uses so a pool-sized ring is unambiguously distinguishable
    # from a body-sized one.
    test_rim_color = (11, 222, 33)
    real_rim_outline = bake.aura.rim_outline

    def spy_rim_outline(rgba, a, **kwargs):
        kwargs.pop("color", None)
        return real_rim_outline(rgba, a, color=test_rim_color, **kwargs)

    monkeypatch.setattr(bake.aura, "rim_outline", spy_rim_outline)

    # a=1.0: the pool is at its largest (radii (0.48, 0.36) x 1.5), so if
    # rim/motes were still bounded by the pool-extended canvas this would
    # show it clearly.
    view = bake._View(camera, origin, canvas_w, canvas_h, a=1.0, tier_layers=("pool", "rim", "motes"))
    result = view.character(geo, key_hex="deadbeef", frame=0, reduce_motion=False)

    rim_pixels = np.all(result[..., :3] == np.array(test_rim_color), axis=-1) & (result[..., 3] > 0)
    assert rim_pixels.any(), "the rim never fired -- test is vacuous"
    assert dist_from_ref[rim_pixels].max() <= 3.0

    mote_pixels = np.all(result[..., :3] == np.array(bake.aura.MOTE_COLOR), axis=-1) & (result[..., 3] == 255)
    if mote_pixels.any():
        ref_rows = np.where(ref_mask.any(axis=1))[0]
        ref_cols = np.where(ref_mask.any(axis=0))[0]
        mote_rows = np.where(mote_pixels.any(axis=1))[0]
        mote_cols = np.where(mote_pixels.any(axis=0))[0]
        assert mote_rows.min() >= ref_rows.min() - 1 and mote_rows.max() <= ref_rows.max() + 1
        assert mote_cols.min() >= ref_cols.min() - 1 and mote_cols.max() <= ref_cols.max() + 1


# --------------------------------------------------------------------------
# The halo's own render path (Opus QA M6: deleting halo_disc/its call site
# entirely still passed 139/139 before these existed).
# --------------------------------------------------------------------------


def _high_prayer_geo(yaw_deg: float):
    levels = dict(json.loads(PREVIEW_PATH.read_text())["levels"])
    levels["prayer"] = 99
    assets = compose.load_assets(REPO_ROOT, {})
    rig = compose.build_rig(assets.body)
    state = compose.appearance_state(levels, {})
    assert state.aura_tier == 4
    profile = SimpleNamespace(elevation_deg=20.0, pixels_per_metre=64.0, reduce_motion=False)
    geo = compose.frame_geometry(assets, rig, state, "idle_stand", 0, yaw_deg, profile)
    assert geo["halo_visible"]
    return geo


def _halo_band_colors(bands: int = 4) -> list[np.ndarray]:
    """The exact flat-shaded colour of each of `aura.halo_disc`'s bands (its own formula: lerp
    white->gold at each band's *midpoint* radius fraction) -- not a continuous gradient, four
    discrete colours. Whichever part of the disc peeks out from behind the head depends on the
    view (the small near-white inner band is the most likely to be fully occluded, since it's
    closest to the head centre), so a real test has to recognise any of the four, not just the
    innermost one."""
    return [np.array([aura.WHITE[k] + (aura.GOLD[k] - aura.WHITE[k]) * ((band - 0.5) / bands) for k in range(3)]) for band in range(1, bands + 1)]


def _near_halo_mask(rgba: np.ndarray, max_dist: float = 10.0) -> np.ndarray:
    """Pixels matching (within roundoff/downsample blur) any of the halo's own four band
    colours -- distinct enough from every skin/material colour in this scene that a small
    tolerance cannot false-positive on them (checked against the actual measured values below)."""
    rgb = rgba[..., :3].astype(np.float64)
    mask = np.zeros(rgba.shape[:2], dtype=bool)
    for color in _halo_band_colors():
        dist = np.linalg.norm(rgb - color[None, None, :], axis=-1)
        mask |= dist <= max_dist
    return mask & (rgba[..., 3] > 0)


def test_halo_present_at_tier4_absent_at_tier3():
    geo = _high_prayer_geo(yaw_deg=180.0)  # back view: the halo is unobstructed here
    camera = render.Camera(yaw_deg=180.0, elevation_deg=20.0, pixels_per_metre=64.0)
    canvas_w, canvas_h = render.canvas_for_render_volume(64.0, 20.0)
    origin = bake._render_volume_origin(camera)

    # pool, rim and cast are all gold-family too (D4): pool and cast cover
    # ground-plane areas that can land in the same screen columns as the
    # head from an elevated camera, and rim's own downsampled, partial-alpha
    # edge pixels blend to RGB values that coincidentally land within this
    # check's tolerance of the halo's outer band (measured directly: rim
    # edge pixels around (245, 207, 93) against band 4's (244, 208, 98)).
    # None of that is what this test is asking ("is halo gated by tier"), so
    # isolate exactly that one variable: tier 4's own layer set includes
    # "halo" and tier 3's doesn't (asserted below); the actual layers used
    # to render are trimmed to just the halo term so the comparison cannot
    # be confounded by a different gold-family effect.
    assert "halo" in contract.AURA_TIERS[4].layers and "halo" not in contract.AURA_TIERS[3].layers
    tier4_layers = ("halo",)
    tier3_layers = ()

    with_halo = bake._View(camera, origin, canvas_w, canvas_h, a=1.0, tier_layers=tier4_layers).character(geo, key_hex="deadbeef", frame=0, reduce_motion=False)
    without_halo = bake._View(camera, origin, canvas_w, canvas_h, a=1.0, tier_layers=tier3_layers).character(geo, key_hex="deadbeef", frame=0, reduce_motion=False)

    with_count = int(_near_halo_mask(with_halo).sum())
    without_count = int(_near_halo_mask(without_halo).sum())
    assert with_count > 0
    assert without_count == 0


def test_halo_is_depth_tested_behind_the_head():
    # render.py's own convention: yaw=0 is the camera looking along -Z "at
    # the character's face" -- socket_halo sits behind the head from that
    # angle (§6), so a pixel at the halo's own projected centre must show
    # skin, not the halo's white/gold, even though tier 4 draws it.
    geo = _high_prayer_geo(yaw_deg=0.0)
    camera = render.Camera(yaw_deg=0.0, elevation_deg=20.0, pixels_per_metre=64.0)
    canvas_w, canvas_h = render.canvas_for_render_volume(64.0, 20.0)
    origin = bake._render_volume_origin(camera)
    tier4_layers = contract.AURA_TIERS[4].layers

    with_halo = bake._View(camera, origin, canvas_w, canvas_h, a=1.0, tier_layers=tier4_layers).character(geo, key_hex="deadbeef", frame=0, reduce_motion=False)

    halo_px = bake._project_px(geo["sockets"]["halo"], camera, origin, 64.0)
    px, py = int(round(halo_px[0])), int(round(halo_px[1]))
    region_mask = _near_halo_mask(with_halo)[max(py - 2, 0) : py + 3, max(px - 2, 0) : px + 3]
    assert region_mask.size > 0
    assert not region_mask.any(), "the halo's own near-white centre shows through the head"


# --------------------------------------------------------------------------
# Speed: what the bake skips and shares must not move one pixel. The slow
# way -- the whole canvas, nothing kept from frame to frame -- is written out
# here as the oracle.
# --------------------------------------------------------------------------


def _reference_composite_over(dst: np.ndarray, src: np.ndarray) -> np.ndarray:
    """The original whole-canvas implementation, kept only as an independent oracle."""
    d = dst.astype(np.float64)
    s = src.astype(np.float64)
    sa = s[..., 3:4] / 255.0
    da = d[..., 3:4] / 255.0
    out_a = sa + da * (1.0 - sa)
    safe_a = np.where(out_a == 0, 1.0, out_a)
    out_rgb = (s[..., :3] * sa + d[..., :3] * da * (1.0 - sa)) / safe_a
    out = np.concatenate([out_rgb, out_a * 255.0], axis=-1)
    return np.clip(np.round(out), 0, 255).astype(np.uint8)


def test_composite_over_matches_the_whole_canvas_reference():
    dst = np.zeros((40, 50, 4), dtype=np.uint8)
    dst[10:30, 10:30] = (80, 40, 20, 200)  # opaque-ish block, will be partially covered
    src = np.zeros((40, 50, 4), dtype=np.uint8)
    src[15:35, 5:25] = (200, 50, 10, 120)  # overlaps dst partially, semi-transparent
    src[0:3, 0:3] = (1, 2, 3, 255)  # a fully separate, fully opaque patch

    expected = _reference_composite_over(dst, src)
    got = bake._composite_over(dst, src)
    np.testing.assert_array_equal(got, expected)


def test_composite_over_is_a_no_op_where_src_alpha_is_zero():
    dst = (np.arange(400, dtype=np.int64) % 256).astype(np.uint8).reshape(10, 10, 4)
    src = np.zeros((10, 10, 4), dtype=np.uint8)  # alpha 0 everywhere
    got = bake._composite_over(dst, src)
    np.testing.assert_array_equal(got, dst)


def test_downsample_matches_the_float_one():
    canvas = np.random.default_rng(7).integers(0, 256, (30, 45, 4), dtype=np.uint8)
    canvas[6:21, 9:30, 3] = 0
    canvas[12:18, 3:12, 3] = 255
    np.testing.assert_array_equal(bake._downsample(canvas, 3), render._downsample_premultiplied(canvas, 3))


def _slow_character(geo, camera, origin, canvas_w, canvas_h, a, tier_layers, key_hex, frame):
    ss = bake._SUPERSAMPLE
    ss_camera = render.Camera(camera.yaw_deg, camera.elevation_deg, camera.pixels_per_metre * ss)
    canvas = np.zeros((canvas_h * ss, canvas_w * ss, 4), dtype=np.uint8)
    where = (canvas, ss_camera, origin, ss_camera.pixels_per_metre, geo["sockets"]["ground"])
    aura.contact_shadow(*where)
    if "pool" in tier_layers:
        aura.pool(*where, a)
    if "cast" in tier_layers:
        aura.cast(*where, a)
    layer = geo["character"]
    batches, materials = list(layer.batches), list(layer.materials)
    if geo["halo_visible"] and "halo" in tier_layers:
        batches += bake._halo_batches(materials, *aura.halo_disc(geo["sockets"]["halo"], camera))
    V, F, N, UV, MPT = bake._flatten_batches(batches)
    geom = raster.rasterize(
        V, F, ss_camera, canvas.shape[1], canvas.shape[0], origin,
        normals=N, uvs=UV, materials_per_tri=MPT, materials=materials, textures=layer.textures,
    )
    if "rim" in tier_layers:
        aura.rim_outline(geom, a, width_px=2.0 * ss)
    canvas = _reference_composite_over(canvas, geom)
    if "motes" in tier_layers:
        rows, cols = np.nonzero(geom[..., 3])
        aura.motes(canvas, key_hex, (cols.min(), rows.min(), cols.max(), rows.max()), a, frame, False)
    return render._downsample_premultiplied(canvas, ss)


def test_every_shot_is_what_the_slow_way_draws(tmp_path):
    # Two frames from two yaws, one after the other, so anything a view keeps
    # and should not have kept shows; tier 4 has every layer of the aura.
    levels = dict(json.loads(PREVIEW_PATH.read_text())["levels"], prayer=99)
    worn = {"body": "tunic_linen"}
    layers = contract.AURA_TIERS[4].layers
    profile_path = _write_profile(tmp_path, "shots", yaws_deg=[45, 180], pixels_per_metre=64)
    studio = bake._Studio(REPO_ROOT, worn, levels, profile_path, 0.9, layers, "deadbeef")
    for clip, frame in (("idle_stand", 0), ("make_camp", 40)):
        by_yaw = studio.shoot(clip, (frame,))[0]
        for yaw, view in studio.views.items():
            geo = compose.frame_geometry(studio.assets, studio.rig, studio.state, clip, frame, float(yaw), studio.profile)
            slow = _slow_character(geo, view.camera, view.origin, view.canvas_w, view.canvas_h, 0.9, layers, "deadbeef", frame)
            sprite, (x, y) = by_yaw[yaw][1]
            np.testing.assert_array_equal(sprite, slow[y : y + sprite.shape[0], x : x + sprite.shape[1]])
            assert (slow[..., 3] > 0).sum() == (sprite[..., 3] > 0).sum()
