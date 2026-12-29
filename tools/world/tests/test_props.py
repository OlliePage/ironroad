"""The Lowlands props keep to the world contract's rules (§11.3) and to what the
phone's loader accepts."""
from __future__ import annotations

import io
import zipfile

import numpy as np
import pytest

from ironroad_props import bake, cards, land, light, png, props, raster, stretch, usd, view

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


@pytest.mark.parametrize("kind", ("grass", "flower"))
def test_what_grows_by_the_thousand_is_solid_blades(kind):
    plant = cards.plant(kind, 0)
    assert plant.triangles <= 20 and 0.9 < plant.height <= 1.05
    # Lit from above, and nothing in it for the phone to look at and throw away.
    assert (plant.normals[..., 1] > 0).all() and plant.mask is None


def test_a_shrub_is_two_cards_seen_from_every_side():
    plant = cards.plant("shrub", 0)
    assert plant.triangles <= 8 and 0.9 < plant.height <= 1.0
    # Lit from above on both sides, which one drawing serves.
    assert (plant.normals[..., 1] > 0.8).all() and "doubleSided = 1" in usd.text(plant, "a.jpg", "b.jpg")
    # A card is cut close: about half of what the phone has to look at is there.
    there = plant.mask >= 128
    face, _, _ = raster.draw(plant.uv * len(there), np.zeros(plant.uv.shape[:2]), *there.shape)
    assert there[face >= 0].mean() > 0.4
    assert not there[face < 0].any() or there[face < 0].mean() < 0.01
    assert "opacityThreshold" in usd.text(plant, "a.jpg", "b.jpg") and "opacity" not in usd.text(plant, "a.jpg")


def test_a_flame_is_three_closed_layers_and_its_heart_never_touches_the_edge():
    layers = cards.flame()
    for depth, faces in enumerate(layers):
        # Closed: every edge has a face on both its sides.
        name = lambda p: tuple(np.round(p, 6) + 0.0)
        edges = [(name(f[i]), name(f[(i + 1) % 3])) for f in faces for i in range(3)]
        assert len(set(edges)) == len(edges) and set(edges) == {(b, a) for a, b in edges}
        # Only the heart is seen from outside; of the others, the far wall.
        volume = np.einsum("ij,ij->i", faces[:, 0], np.cross(faces[:, 1], faces[:, 2])).sum()
        assert (volume > 0) == (depth == 2)

    def reach(faces, way, high):
        """How far a layer goes that way from its middle, at a height."""
        a, b = faces, np.roll(faces, -1, axis=1)
        cut = (a[..., 1] - high) * (b[..., 1] - high) < 0
        t = (high - a[cut][:, 1]) / (b[cut][:, 1] - a[cut][:, 1])
        return ((a[cut] + (b[cut] - a[cut]) * t[:, None]) @ way).max() if cut.any() else None
    red, orange, heart = layers
    for turned in np.linspace(0, 2 * np.pi, 24, endpoint=False):
        way = np.array([np.cos(turned), 0, np.sin(turned)])
        for high in np.arange(0.255, 0.57, 0.01):
            assert reach(heart, way, high) + 0.05 < reach(red, way, high)
        for high in np.arange(0.125, 0.68, 0.01):
            assert reach(orange, way, high) + 0.01 < reach(red, way, high)
    assert heart[..., 1].min() > 0.2 and heart[..., 1].max() + 0.2 < red[..., 1].max()


def test_an_outline_holds_all_that_is_painted():
    y, x = np.mgrid[0:64, 0:64] + 0.5
    there = np.hypot(x - 32, y - 40) < 18
    ring = cards.hull(there)
    assert len(ring) <= 5 and (ring >= 0).all() and (ring <= 64).all()
    for a, b in zip(ring, np.roll(ring, -1, axis=0)):
        side = (b[0] - a[0]) * (y - a[1]) - (b[1] - a[1]) * (x - a[0])
        assert (side[there] > -1e-6).all()


def test_the_light_is_the_apps_own():
    day = light.day()
    # From the left, a little beyond the traveller, and low.
    assert day.to_sun[0] > 0.6 and day.to_sun[2] > 0 and 0.4 < day.to_sun[1] < 0.75
    up = np.array([[0.0, 1.0, 0.0]])
    level = day.fill(up)[0]
    # The sky is cool, the sun is warm, and the sun is several times the stronger.
    assert level[2] > level[0] and day.sun[0] > day.sun[2] and (day.sun * day.to_sun[1]).sum() > 3 * level.sum()
    # The edge of the sky is warm on the sun's side only.
    near, far = day.sky(np.array([[1.0, 0.0, 0.0], [-1.0, 0.0, 0.0]]))
    assert near[0] / near[2] > 1.5 * far[0] / far[2]
    # The curve starts at nothing, never falls, and ends at white.
    seen = day.curve(np.linspace(0, day.curve.white, 200))
    assert abs(seen[0]) < 1e-3 and (np.diff(seen) >= -1e-9).all() and abs(seen[-1] - 1) < 1e-6


def test_growth_keeps_to_the_apps_rules():
    at = dict(road=np.zeros(1), beside=np.full(1, 3.0), thing=np.full(1, 9.0), clump=np.ones(1))
    for kind in stretch.PER_TILE:
        assert stretch.thickness(kind, **{**at, "thing": np.zeros(1)}) == 0
        assert stretch.thickness(kind, **at) >= stretch.thickness(kind, **{**at, "beside": np.full(1, 9.0)})
    assert stretch.thickness("grass", **{**at, "road": np.ones(1), "beside": np.zeros(1)}) == 0


def test_the_land_is_neither_one_flat_green_nor_one_flat_brown():
    at = np.random.default_rng(3).uniform(0, 12, (4000, 2))
    green, brown = np.tile((0.15, 0.11, 0.03), (4000, 1)), np.tile((0.43, 0.23, 0.11), (4000, 1))
    left, sun = np.tile((1.0, 0.0), (4000, 1)), light.day().to_sun
    grown = land.land(at, green, brown, np.zeros(4000), np.full(4000, 3.0), left, sun)
    road = land.land(at, green, brown, np.ones(4000), np.zeros(4000), left, sun)
    assert grown[:, 1].std() / grown[:, 1].mean() > 0.3 and road[:, 1].std() / road[:, 1].mean() > 0.1
    assert road[:, 0].mean() > 1.5 * grown[:, 0].mean()
