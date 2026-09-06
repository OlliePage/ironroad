"""The Blender rig helper (tools/character/blender/_rig.py) against the character contract.

Runs Blender headless to build the registry armature and export a skinned
fixture through the repository codec, then hands that file to the sculpted
source loader, which enforces §11.3 (joint names, parents, rest pose within
2 mm / 0.5°, weights, targets). Skipped when Blender is not installed.
"""
from __future__ import annotations

import os
import subprocess
import sys
from pathlib import Path

import numpy as np
import pytest

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
sys.path.insert(0, str(REPO / "tools" / "character"))
sys.path.insert(0, str(REPO / "tools" / "character" / "blender"))

from ironroad_character import body, contract, gltf  # noqa: E402
import _rig  # noqa: E402

BLENDER = Path(os.environ.get("IRONROAD_BLENDER", "/Applications/Blender.app/Contents/MacOS/Blender"))
RIG = REPO / "tools" / "character" / "blender" / "_rig.py"


def test_coordinate_map_round_trips_and_is_a_rotation():
    p = (0.2, 1.46, -0.1)
    assert _rig.to_canonical(_rig.to_blender(p)) == p
    assert _rig.to_blender((1.0, 0.0, 0.0)) == (1.0, 0.0, 0.0)  # x stays x
    assert _rig.to_blender((0.0, 1.0, 0.0)) == (0.0, 0.0, 1.0)  # canonical up is Blender z
    assert _rig.to_blender((0.0, 0.0, 1.0)) == (0.0, -1.0, 0.0)  # canonical forward is Blender -y
    assert np.isclose(np.linalg.det(_rig._C2B), 1.0)
    # The array form must agree with the scalar form, both ways.
    pts_b = np.array([_rig.to_blender(p) for p in [(0.2, 1.46, -0.1), (0.0, 0.96, 0.0), (0.0, 1.66, 0.096)]])
    assert np.allclose(_rig.canonical_array(pts_b), [(0.2, 1.46, -0.1), (0.0, 0.96, 0.0), (0.0, 1.66, 0.096)])
    assert np.allclose(np.array([(0.2, 1.46, -0.1)]) @ _rig._C2B, [_rig.to_blender((0.2, 1.46, -0.1))])


def test_registry_skeleton_is_the_registry():
    skel = _rig.registry_skeleton()
    assert skel.names == [j.name for j in contract.JOINTS]
    assert skel.parents == [-1 if j.parent is None else contract.joint_index(j.parent) for j in contract.JOINTS]
    assert np.array_equal(skel.rest_positions, np.array([j.position for j in contract.JOINTS]))
    assert np.allclose(skel.rest_rotations, np.array([[0.0, 0.0, 0.0, 1.0]] * len(contract.JOINTS)))


def test_vertex_normals_unit_and_outward():
    pos = np.array([[0.0, 0.0, 0.0], [1.0, 0.0, 0.0], [0.0, 1.0, 0.0]])
    n = _rig.vertex_normals(pos, np.array([[0, 1, 2]]))
    assert np.allclose(n, [[0.0, 0.0, 1.0]] * 3)


@pytest.mark.skipif(not BLENDER.exists(), reason="Blender not installed")
def test_headless_fixture_passes_the_sculpted_source_loader(tmp_path):
    out = tmp_path / "rig_selftest.source.glb"
    proc = subprocess.run(
        [str(BLENDER), "-b", "--python", str(RIG), "--", "--self-test", "--out", str(out)],
        capture_output=True, text=True, timeout=300, cwd=str(REPO),
    )
    assert "SELFTEST PASS" in proc.stdout, proc.stdout[-2000:] + proc.stderr[-2000:]
    assert out.exists()

    prim, skel, materials = body._load_sculpted_source(str(out))
    assert prim.positions.shape == (8, 3)
    assert prim.indices.shape == (12, 3)
    assert skel.names == [j.name for j in contract.JOINTS]
    assert set(prim.targets) >= set(_rig.SOURCE_TARGETS)
    assert prim.region is not None
    assert list(materials) == []  # the fixture cube has no material

    doc = gltf.read_glb(out)
    meta = doc.extras.get("ironroad", doc.extras)  # the codec keeps document extras under asset.extras.ironroad
    assert meta["kind"] == "body_source" and meta["id"] == "selftest"
