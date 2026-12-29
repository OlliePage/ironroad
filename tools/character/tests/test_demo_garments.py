"""Tests for the demo sources' UVs and the linen tunic's texture (P1 task 4):
every demo garment/prop source primitive carries a deterministic planar UV
projection in [0, 1], and only the linen tunic's material carries a 64x64
procedural weave PNG -- exercising the whole TEXCOORD_0/texture path end to
end (T-GAR-14) so the committed assets, their manifests and the conformance
suite exercise it. The proof renderer does not sample textures yet, so this
is not about how anything looks.
"""

from __future__ import annotations

from pathlib import Path

import numpy as np
import pytest

from ironroad_character import contract, demo_garments, garment, gltf, validate

# Matches tests/test_conformance.py's own derivation of the worktree root.
REPO_ROOT = Path(__file__).resolve().parents[3]
_BODY_GLB = REPO_ROOT / "design" / "assets" / "character" / "body" / "base_body.glb"


@pytest.fixture(scope="module")
def body_doc():
    if not _BODY_GLB.exists():
        pytest.skip("base_body.glb not committed")
    return gltf.read_glb(_BODY_GLB)


def _all_sources(body_doc) -> dict[str, gltf.Document]:
    docs: dict[str, gltf.Document] = {}
    for gid, builder in demo_garments._GARMENT_BUILDERS.items():
        docs[gid] = builder(body_doc)
    docs["spear_ash"] = demo_garments.spear_ash_source()
    for cid in demo_garments._CAMP_PROP_IDS:
        docs[cid] = demo_garments.camp_prop_source(cid)
    return docs


def test_every_demo_source_primitive_carries_planar_uvs_in_unit_range(body_doc):
    docs = _all_sources(body_doc)
    checked_any = False
    for source_id, doc in docs.items():
        for prim in doc.primitives:
            n = prim.positions.shape[0]
            if n == 0:
                continue
            checked_any = True
            assert prim.texcoords is not None, f"{source_id}/{prim.name} has no texcoords"
            assert prim.texcoords.shape == (n, 2), f"{source_id}/{prim.name}"
            assert np.all(np.isfinite(prim.texcoords)), f"{source_id}/{prim.name}"
            assert np.all(prim.texcoords >= -1e-9), f"{source_id}/{prim.name}"
            assert np.all(prim.texcoords <= 1.0 + 1e-9), f"{source_id}/{prim.name}"
    assert checked_any


def test_uv_or_none_gives_none_for_an_empty_piece():
    # No demo source produces an empty piece, so this branch is reachable
    # only directly: a zero-vertex mesh has no bounds to project and gets no
    # texcoords rather than a min/max error.
    assert demo_garments._uv_or_none(np.zeros((0, 3))) is None
    assert demo_garments._uv_or_none(np.array([[0.0, 0.0, 0.0]])).shape == (1, 2)


def test_weave_png_is_deterministic_and_64x64():
    a = demo_garments._weave_png()
    b = demo_garments._weave_png()
    assert a == b
    assert gltf._png_dimensions(a) == (64, 64)


def test_only_the_tunic_linen_material_carries_a_texture(body_doc):
    docs = _all_sources(body_doc)
    weave = demo_garments._weave_png()
    assert docs["tunic_linen"].materials["linen"]["baseColorTexture"] == weave

    checked_any = False
    for source_id, doc in docs.items():
        for mat_name, mat in doc.materials.items():
            if source_id == "tunic_linen" and mat_name == "linen":
                continue
            checked_any = True
            assert mat["baseColorTexture"] is None, f"{source_id}/{mat_name}"
            assert mat["metallicRoughnessTexture"] is None, f"{source_id}/{mat_name}"
            assert mat["normalTexture"] is None, f"{source_id}/{mat_name}"
    assert checked_any


def test_tunic_linen_builds_and_its_uvs_survive_and_pass_gar14(body_doc):
    source_doc = demo_garments.tunic_linen_source(body_doc)
    spec = dict(demo_garments._GARMENT_SPECS["tunic_linen"])
    spec.update(
        {
            "contract": contract.CONTRACT_VERSION,
            "kind": "garment",
            "id": "tunic_linen",
            "source": source_doc,
            "body": body_doc,
        }
    )
    garment_doc = garment.build_garment(spec)

    source_prim = source_doc.primitives[0]
    built_prim = garment_doc.primitives[0]
    assert built_prim.texcoords is not None
    np.testing.assert_array_equal(built_prim.texcoords, source_prim.texcoords)

    findings = validate.validate_garment(garment_doc, body_doc=body_doc, spec=spec, source_doc=source_doc, run_anm07=False)
    gar14 = next(f for f in findings if f.id == "T-GAR-14")
    assert gar14.ok is True
