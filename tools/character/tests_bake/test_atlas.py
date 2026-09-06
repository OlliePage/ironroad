"""Tests for ironroad_bake.atlas: alpha-bbox crop with margin, paged shelf
packing, and the atlas.json/sheet_<page>.png writer.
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
    rects, sheets = atlas.pack(sprites, max_width=250)
    # 100 + 100 = 200 <= 250, third sprite (would make 300 > 250) wraps.
    assert rects[0] == {"x": 0, "y": 0, "w": 100, "h": 10, "page": 0}
    assert rects[1] == {"x": 100, "y": 0, "w": 100, "h": 10, "page": 0}
    assert rects[2] == {"x": 0, "y": 10, "w": 100, "h": 10, "page": 0}
    assert len(sheets) == 1
    assert sheets[0].shape == (20, 200, 4)
    for rect, v in zip(rects, (10, 20, 30)):
        block = sheets[rect["page"]][rect["y"] : rect["y"] + rect["h"], rect["x"] : rect["x"] + rect["w"]]
        assert (block == v).all()


def test_pack_sheet_width_never_exceeds_max_width_for_normal_sprites():
    sprites = [np.full((5, 60, 4), i, dtype=np.uint8) for i in range(10)]
    rects, sheets = atlas.pack(sprites, max_width=200)
    assert all(sheet.shape[1] <= 200 for sheet in sheets)
    for rect in rects:
        assert rect["x"] + rect["w"] <= 200


def test_pack_empty_list():
    rects, sheets = atlas.pack([])
    assert rects == []
    assert len(sheets) == 1
    assert sheets[0].shape == (1, 1, 4)


def test_pack_pages_when_a_shelf_would_exceed_max_height():
    # 5 sprites, each 10x100 (h x w), max_width=100 (one per shelf, no
    # horizontal packing to keep this purely about the height/page split):
    # each sprite is its own shelf. max_height=25 fits two 10px shelves
    # (bottom at y=20 <= 25) but not a third (bottom at y=30 > 25), so a
    # page holds exactly two sprites: [0,1] | [2,3] | [4].
    sprites = [np.full((10, 100, 4), v, dtype=np.uint8) for v in range(5)]
    rects, sheets = atlas.pack(sprites, max_width=100, max_height=25)
    assert len(sheets) == 3
    pages = [r["page"] for r in rects]
    assert pages == [0, 0, 1, 1, 2]
    # Each new page restarts at (0, 0), not carrying over the old page's y.
    assert rects[2]["x"] == 0 and rects[2]["y"] == 0
    assert rects[3]["y"] == 10
    assert rects[4]["x"] == 0 and rects[4]["y"] == 0
    assert sheets[0].shape == (20, 100, 4)
    assert sheets[1].shape == (20, 100, 4)
    assert sheets[2].shape == (10, 100, 4)
    for rect, v in zip(rects, range(5)):
        block = sheets[rect["page"]][rect["y"] : rect["y"] + rect["h"], rect["x"] : rect["x"] + rect["w"]]
        assert (block == v).all()


def test_pack_page_boundaries_are_deterministic():
    sprites = [np.full((7, 90, 4), v, dtype=np.uint8) for v in range(12)]
    rects1, sheets1 = atlas.pack(sprites, max_width=100, max_height=20)
    rects2, sheets2 = atlas.pack(sprites, max_width=100, max_height=20)
    assert rects1 == rects2
    assert len(sheets1) == len(sheets2)
    for a, b in zip(sheets1, sheets2):
        np.testing.assert_array_equal(a, b)


def test_write_atlas_writes_valid_json_and_one_png_per_page(tmp_path):
    sprites = [np.full((4, 4, 4), 200, dtype=np.uint8) for _ in range(3)]
    # max_width=4 forces one sprite per shelf; max_height=5 fits exactly one
    # 4px shelf per page (a second shelf's bottom, y=8, would exceed it) --
    # together, one sprite per page.
    rects, sheets = atlas.pack(sprites, max_width=4, max_height=5)
    assert len(sheets) == 3
    atlas_dict = {
        "schema": 1,
        "sheets": [{"file": f"sheet_{i}.png", "width": int(s.shape[1]), "height": int(s.shape[0])} for i, s in enumerate(sheets)],
    }
    atlas_dict["sheet"] = atlas_dict["sheets"][0]
    out_dir = tmp_path / "abc123"
    atlas.write_atlas(out_dir, atlas_dict, sheets)

    written = json.loads((out_dir / "atlas.json").read_text())
    assert written == atlas_dict
    # indent=2, sorted keys: the file is human-diffable.
    raw = (out_dir / "atlas.json").read_text()
    assert raw.startswith("{\n  ")

    for i, sheet in enumerate(sheets):
        decoded = png.decode((out_dir / f"sheet_{i}.png").read_bytes())
        np.testing.assert_array_equal(decoded, sheet)
