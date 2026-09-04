"""Tests for ironroad_bake.atlas: alpha-bbox crop with margin, shelf packing,
and the atlas.json/sheet.png writer.
"""

from __future__ import annotations

import json

import numpy as np

from ironroad_bake import atlas, png


def test_crop_finds_the_alpha_bbox_with_a_1px_margin():
    rgba = np.zeros((10, 10, 4), dtype=np.uint8)
    rgba[3:6, 4:7] = (255, 0, 0, 255)  # tight bbox: rows 3-5, cols 4-6
    cropped, origin = atlas.crop(rgba)
    assert origin == (3, 2)  # cols 4-6 -> margin 3-7 (clamped later); rows 3-5 -> margin 2-6
    assert cropped.shape == (5, 5, 4)  # rows 2-6 (5), cols 3-7 (5)
    np.testing.assert_array_equal(cropped[1:4, 1:4], rgba[3:6, 4:7])
    # The 1px margin ring is transparent.
    assert (cropped[0, :, 3] == 0).all()
    assert (cropped[:, 0, 3] == 0).all()


def test_crop_clamps_the_margin_at_the_canvas_edge():
    rgba = np.zeros((6, 6, 4), dtype=np.uint8)
    rgba[0:2, 0:2] = (1, 2, 3, 255)  # touches the top-left corner
    cropped, origin = atlas.crop(rgba)
    assert origin == (0, 0)  # can't go negative
    assert cropped.shape == (3, 3, 4)  # rows 0-2, cols 0-2 (no margin available on top/left)


def test_crop_of_a_fully_transparent_image_is_a_single_transparent_pixel():
    rgba = np.zeros((8, 8, 4), dtype=np.uint8)
    cropped, origin = atlas.crop(rgba)
    assert cropped.shape == (1, 1, 4)
    assert origin == (0, 0)
    assert cropped[0, 0, 3] == 0


def test_pack_places_sprites_left_to_right_until_a_shelf_wraps():
    sprites = [np.full((10, 100, 4), v, dtype=np.uint8) for v in (10, 20, 30)]
    rects, sheet = atlas.pack(sprites, max_width=250)
    # 100 + 100 = 200 <= 250, third sprite (would make 300 > 250) wraps.
    assert rects[0] == {"x": 0, "y": 0, "w": 100, "h": 10}
    assert rects[1] == {"x": 100, "y": 0, "w": 100, "h": 10}
    assert rects[2] == {"x": 0, "y": 10, "w": 100, "h": 10}
    assert sheet.shape == (20, 200, 4)
    for rect, v in zip(rects, (10, 20, 30)):
        block = sheet[rect["y"] : rect["y"] + rect["h"], rect["x"] : rect["x"] + rect["w"]]
        assert (block == v).all()


def test_pack_sheet_width_never_exceeds_max_width_for_normal_sprites():
    sprites = [np.full((5, 60, 4), i, dtype=np.uint8) for i in range(10)]
    rects, sheet = atlas.pack(sprites, max_width=200)
    assert sheet.shape[1] <= 200
    for rect in rects:
        assert rect["x"] + rect["w"] <= 200


def test_pack_empty_list():
    rects, sheet = atlas.pack([])
    assert rects == []
    assert sheet.shape == (1, 1, 4)


def test_write_atlas_writes_valid_json_and_png(tmp_path):
    sprites = [np.full((4, 4, 4), 200, dtype=np.uint8)]
    rects, sheet = atlas.pack(sprites)
    atlas_dict = {"schema": 1, "sheet": {"file": "sheet.png", "width": int(sheet.shape[1]), "height": int(sheet.shape[0])}}
    out_dir = tmp_path / "abc123"
    atlas.write_atlas(out_dir, atlas_dict, sheet)

    written = json.loads((out_dir / "atlas.json").read_text())
    assert written == atlas_dict
    # indent=2, sorted keys: the file is human-diffable.
    raw = (out_dir / "atlas.json").read_text()
    assert raw.startswith("{\n  ")

    decoded = png.decode((out_dir / "sheet.png").read_bytes())
    np.testing.assert_array_equal(decoded, sheet)
