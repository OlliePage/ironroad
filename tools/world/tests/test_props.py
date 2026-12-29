"""The Lowlands props keep to the world contract's rules (§11.3) and to what the
phone's loader accepts."""
from __future__ import annotations

import io
import zipfile

import numpy as np
import pytest

from ironroad_props import bake, cards, land, png, props, stretch, usd, view

ALL = props.PROPS + props.GROWTH
SHAPES = {prop.name: prop.build() for prop in ALL}


@pytest.mark.parametrize("prop", ALL, ids=lambda p: p.name)
def test_shape(prop):
    pieces = SHAPES[prop.name]
    assert 0 < sum(len(p.faces) for p in pieces) <= prop.limit
    points = np.concatenate([p.points[p.faces].reshape(-1, 3) for p in pieces])
    assert np.isfinite(points).all()
    # It stands on the ground: something reaches it, and nothing is far under it.
    assert -0.6 < points[:, 1].min() <= 0.03
    for piece in pieces:
        # A bough is lit as part of its whole tree, so a face or two may disagree.
        out = piece.normals if piece.normals is not None else piece.smooth()
        assert view.drawn_faces(piece.points[piece.faces], out[piece.faces]).mean() > (0.9 if piece.paint == "needles" else 0.98), piece.paint


def test_every_id_is_answered_once():
    assets = [asset for prop in ALL for asset in prop.assets] + [f"{kind}_{look}" for kind in cards.KINDS for look in range(3)]
    assert len(assets) == len(set(assets))
    assert {f"{kind}_moor_0{n}" for kind in ("tree", "rock", "ruin", "marker") for n in (1, 2, 3)} <= set(assets)
    assert {f"{kind}_{n}" for kind in ("grass", "flower", "shrub", "pebble") for n in range(3)} <= set(assets)


def test_the_same_twice_and_packed_as_a_phone_wants_it():
    one, two = (bake.bake("milestone", props.milestone(), 64) for _ in range(2))
    assert (one.skin == two.skin).all() and (one.points == two.points).all()
    assert one.skin.std() > 5
    points, normals, uv, corners = usd.welded(one)
    assert np.allclose(points[corners], one.points.reshape(-1, 3), atol=1e-4)
    assert len(points) < len(corners) and uv.min() >= 0 and uv.max() <= 1
    # Every file in a .usdz starts on a 64-byte line, unsqueezed.
    whole = usd.package([("a.usdc", b"x" * 101), ("a.jpg", b"y" * 7)])
    with zipfile.ZipFile(io.BytesIO(whole)) as packed:
        assert packed.testzip() is None and packed.namelist() == ["a.usdc", "a.jpg"]
        for entry in packed.infolist():
            name, extra = (int.from_bytes(whole[entry.header_offset + at:entry.header_offset + at + 2], "little") for at in (26, 28))
            assert (entry.header_offset + 30 + name + extra) % 64 == 0 and entry.compress_type == zipfile.ZIP_STORED


def test_a_picture_comes_back_as_it_went(tmp_path):
    picture = np.random.default_rng(1).integers(0, 256, (9, 7, 3), np.uint8)
    path = tmp_path / "a.png"
    path.write_bytes(png.encode(picture))
    assert (png.read(path) == picture).all()


@pytest.mark.parametrize("kind", cards.KINDS)
def test_a_plant_is_a_few_cards_seen_from_every_side(kind):
    plant = cards.plant(kind, 0)
    assert plant.triangles == 12 and 0.95 < plant.height <= 1.0
    # Every face has its other side, and both are lit from above.
    middles = np.round(plant.points.mean(axis=1), 6)
    ways = np.cross(plant.points[:, 1] - plant.points[:, 0], plant.points[:, 2] - plant.points[:, 0])
    for i in range(12):
        twin = [j for j in range(12) if (middles[j] == middles[i]).all() and ways[j] @ ways[i] < 0]
        assert len(twin) == 1
    assert (plant.normals[..., 1] > 0.8).all()
    # Part of a card is there and most of its edge is not.
    there = plant.mask >= 128
    assert 0.06 < there.mean() < 0.6 and not there[0].any()
    assert "opacityThreshold" in usd.text(plant, "a.jpg", "b.jpg") and "opacity" not in usd.text(plant, "a.jpg")


def test_growth_keeps_to_the_apps_rules():
    at = dict(road=np.zeros(1), beside=np.full(1, 3.0), thing=np.full(1, 9.0), clump=np.ones(1))
    for kind in stretch.PER_TILE:
        assert stretch.thickness(kind, **{**at, "thing": np.zeros(1)}) == 0
        assert stretch.thickness(kind, **at) >= stretch.thickness(kind, **{**at, "beside": np.full(1, 9.0)})
    assert stretch.thickness("grass", **{**at, "road": np.ones(1), "beside": np.zeros(1)}) == 0


def test_the_land_is_neither_one_flat_green_nor_one_flat_brown():
    at = np.random.default_rng(3).uniform(0, 12, (4000, 2))
    green, brown = np.tile((0.15, 0.11, 0.03), (4000, 1)), np.tile((0.43, 0.23, 0.11), (4000, 1))
    grown = land.land(at, green, brown, np.zeros(4000), np.full(4000, 3.0))
    road = land.land(at, green, brown, np.ones(4000), np.zeros(4000))
    assert grown[:, 1].std() / grown[:, 1].mean() > 0.3 and road[:, 1].std() / road[:, 1].mean() > 0.1
    assert road[:, 0].mean() > 1.5 * grown[:, 0].mean()
