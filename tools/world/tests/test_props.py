"""The Lowlands props keep to the world contract's rules (§11.3) and to what the
phone's loader accepts."""
from __future__ import annotations

import io
import zipfile

import numpy as np
import pytest

from ironroad_props import bake, png, props, usd, view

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
        if piece.paint == "blade":     # Lit from above whichever way each side faces.
            continue
        if piece.paint == "leaves":     # The same, and every face has its other side.
            turns = lambda a, b, c: {(a, b, c), (b, c, a), (c, a, b)}
            faces = {tuple(face) for face in piece.faces.tolist()}
            assert all(turns(a, c, b) & faces for a, b, c in faces)
            continue
        # A bough is lit as part of its whole tree, so a face or two may disagree.
        out = piece.normals if piece.normals is not None else piece.smooth()
        assert view.drawn_faces(piece.points[piece.faces], out[piece.faces]).mean() > (0.9 if piece.paint == "needles" else 0.98), piece.paint


def test_every_id_is_answered_once():
    assets = [asset for prop in ALL for asset in prop.assets]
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
