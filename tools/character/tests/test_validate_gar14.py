"""Tests for T-GAR-14's UV rule (P1 task 3): a material that carries a
texture must be used only by pieces that carry TEXCOORD_0. Built through
`garment.build_prop` against an in-memory source (no reference body needed
for a prop); the caps this refactors (material count, texture size) are
re-checked here too, to guard against the refactor losing them.
"""

from __future__ import annotations

from types import SimpleNamespace

import numpy as np

from ironroad_character import contract, garment, gltf, render, validate


def _png(width: int, height: int) -> bytes:
    rgba = np.full((height, width, 4), 200, dtype=np.uint8)
    return render.encode_png(rgba)


def _material(textured: bool, *, width: int = 4, height: int = 4) -> dict:
    return {
        "baseColorFactor": (1.0, 1.0, 1.0, 1.0),
        "metallicFactor": 0.0,
        "roughnessFactor": 0.8,
        "baseColorTexture": _png(width, height) if textured else None,
        "metallicRoughnessTexture": None,
        "normalTexture": None,
    }


def _prop_doc(*, textured: bool, texcoords, width: int = 4, height: int = 4):
    positions = np.array([[0.0, 0.0, 0.0], [0.05, 0.0, 0.0], [0.0, 0.20, 0.0]])
    indices = np.array([[0, 1, 2]], dtype=np.int64)
    source = SimpleNamespace(
        primitives=[
            gltf.Primitive(
                name="prop_piece",
                positions=positions,
                indices=indices,
                targets={},
                material="iron",
                texcoords=None if texcoords is None else np.asarray(texcoords, dtype=np.float64),
            )
        ],
        materials={"iron": _material(textured, width=width, height=height)},
    )
    spec = {"contract": contract.CONTRACT_VERSION, "kind": "prop", "id": "test_prop", "slot": "weapon", "source": source}
    doc = garment.build_prop(spec)
    return doc, spec


def _gar14(findings):
    return next(f for f in findings if f.id == "T-GAR-14")


def test_textured_piece_without_uv_fails():
    doc, spec = _prop_doc(textured=True, texcoords=None)
    f = _gar14(validate.validate_prop(doc, spec=spec))
    assert f.ok is False
    assert f.measured["textured_pieces_without_uv"] == ["prop_piece"]


def test_textured_piece_with_uv_passes_and_reports_range():
    texcoords = np.array([[0.1, 0.2], [0.9, 0.3], [0.5, 0.8]])
    doc, spec = _prop_doc(textured=True, texcoords=texcoords)
    f = _gar14(validate.validate_prop(doc, spec=spec))
    assert f.ok is True
    assert f.measured["textured_pieces_without_uv"] == []
    assert f.measured["uv_range"] is not None
    np.testing.assert_allclose(f.measured["uv_range"], [0.1, 0.2, 0.9, 0.8])


def test_untextured_piece_without_uv_passes():
    # UVs are required only under a texture (§4.2's materials rule); no rule
    # asks every piece to carry them.
    doc, spec = _prop_doc(textured=False, texcoords=None)
    f = _gar14(validate.validate_prop(doc, spec=spec))
    assert f.ok is True


def test_uv_range_outside_the_unit_tile_is_reported_not_gated():
    # §3.1 fixes [0, 1] for the body alone; for a garment or prop the range
    # is measured into `uv_range` and never fails the row. A mutant that
    # gates on [0, 1] fails here and nowhere else, since every other UV in
    # these tests sits inside the tile.
    texcoords = np.array([[-0.25, 0.2], [1.5, 0.3], [0.5, 2.0]])
    doc, spec = _prop_doc(textured=True, texcoords=texcoords)
    f = _gar14(validate.validate_prop(doc, spec=spec))
    assert f.ok is True
    assert f.measured["textured_pieces_without_uv"] == []
    np.testing.assert_allclose(f.measured["uv_range"], [-0.25, 0.2, 1.5, 2.0])


def test_textured_piece_with_nan_texcoord_fails():
    texcoords = np.array([[0.1, 0.2], [np.nan, 0.3], [0.5, 0.8]])
    doc, spec = _prop_doc(textured=True, texcoords=texcoords)
    f = _gar14(validate.validate_prop(doc, spec=spec))
    assert f.ok is False
    assert f.measured["textured_pieces_without_uv"] == ["prop_piece"]


def test_oversized_texture_still_fails_the_cap():
    # Guards the refactor: the pre-existing material-cap/texture-size checks
    # must still bite once both T-GAR-14 blocks go through one helper.
    doc, spec = _prop_doc(textured=True, texcoords=np.zeros((3, 2)), width=2048, height=8)
    f = _gar14(validate.validate_prop(doc, spec=spec))
    assert f.measured["texture_ok"] is False
    assert f.ok is False
