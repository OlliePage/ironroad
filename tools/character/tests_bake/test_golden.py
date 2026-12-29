"""One golden frame per garment, prop and aura (punch card P4): a change to the
renderer, or to an asset, that a player would see fails here.

Compared by eye's measure, never by hash: both pictures over a mid grey, in
blocks of 4 x 4 pixels, so a last-digit difference between two versions of
numpy passes and a part that is missing, moved or the wrong colour does not.

After a change that is meant to be seen, look at the new pictures and keep them:

    PYTHONPATH=tools/character .venv/bin/python tools/character/tests_bake/test_golden.py
"""

from __future__ import annotations

import json
from pathlib import Path

import numpy as np
import pytest

from ironroad_character import appearance, contract, render
from ironroad_bake import bake, png

REPO_ROOT = Path(__file__).resolve().parents[3]
ASSETS = REPO_ROOT / "design" / "assets" / "character"
GOLDEN = Path(__file__).resolve().parent / "golden"

# name: (worn, clip, frame, yaw, the player's Prayer level, layer)
FRAMES = {
    "body": ({}, "idle_stand", 0, 180, 1, "character"),
    "aura": ({}, "idle_stand", 0, 180, 99, "character"),
    "tunic_linen": ({"body": "tunic_linen"}, "walk", 8, 135, 1, "character"),
    "cuirass_iron": ({"body": "cuirass_iron"}, "idle_stand", 0, 45, 1, "character"),
    "brigandine_leather": ({"body": "brigandine_leather"}, "idle_stand", 0, 315, 1, "character"),
    "spear_ash": ({"weapon": "spear_ash"}, "walk", 0, 90, 1, "character"),
    "camp_props": ({}, "idle_camped", 0, 0, 1, "props"),
}

pytestmark = pytest.mark.skipif(not (ASSETS / "body" / "base_body.glb").exists(), reason="committed character assets not present")


def _draw(name: str) -> np.ndarray:
    worn, clip, frame, yaw, prayer, layer = FRAMES[name]
    levels = dict(json.loads((ASSETS / "appearances" / "preview.json").read_text())["levels"], prayer=prayer)
    a = appearance.display(appearance.channels_from_levels(levels)["prayer"]) / 1000.0
    layers = contract.AURA_TIERS[appearance.aura_tier(prayer)].layers
    studio = bake._Studio(REPO_ROOT, worn, levels, ASSETS / "profiles" / "journey.json", a, layers, "deadbeef")
    studio.views = {yaw: studio.views[yaw]}
    _, character, props = studio.shoot(clip, (frame,))[0][yaw]
    return (character if layer == "character" else props)[0]


def _seen(rgba: np.ndarray, size: tuple[int, int]) -> np.ndarray:
    """`rgba` over mid grey on a canvas of `size`, as the mean colour of each 4 x 4 block."""
    alpha = rgba[..., 3:4] / 255.0
    canvas = np.full((*(-(-side // 4) * 4 for side in size), 3), 128.0)
    canvas[: rgba.shape[0], : rgba.shape[1]] = rgba[..., :3] * alpha + 128.0 * (1.0 - alpha)
    return canvas.reshape(canvas.shape[0] // 4, 4, canvas.shape[1] // 4, 4, 3).mean(axis=(1, 3))


def _worst_block(a: np.ndarray, b: np.ndarray) -> float:
    size = (max(a.shape[0], b.shape[0]), max(a.shape[1], b.shape[1]))
    return float(np.abs(_seen(a, size) - _seen(b, size)).max())


@pytest.mark.parametrize("name", FRAMES)
def test_looks_like_its_golden_frame(name):
    golden = png.decode((GOLDEN / f"{name}.png").read_bytes())
    assert _worst_block(_draw(name), golden) <= 6.0


def test_the_measure_sees_what_a_player_would():
    golden = png.decode((GOLDEN / "tunic_linen.png").read_bytes())
    nudged = golden.astype(np.int64)
    nudged[..., :3] += np.where(np.indices(golden.shape[:2]).sum(axis=0) % 2, 3, -3)[..., None]
    assert _worst_block(np.clip(nudged, 0, 255).astype(np.uint8), golden) <= 6.0
    assert _worst_block(np.roll(golden, 2, axis=1), golden) > 6.0
    assert _worst_block(_draw("body"), golden) > 6.0
    paler = golden.copy()
    paler[..., :3] = np.minimum(paler[..., :3].astype(np.int64) + 12, 255)
    assert _worst_block(paler, golden) > 6.0


if __name__ == "__main__":
    GOLDEN.mkdir(exist_ok=True)
    for golden_name in FRAMES:
        render.write_png(str(GOLDEN / f"{golden_name}.png"), _draw(golden_name))
        print(GOLDEN / f"{golden_name}.png")
