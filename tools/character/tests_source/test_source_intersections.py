"""Exact equivalence, including real posed geometry, for source-only batching."""
from __future__ import annotations

import os
from pathlib import Path
import sys

import numpy as np
import pytest

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tools/character"))
sys.path.insert(0, str(REPO / "tools/character/scripts"))
from ironroad_character import animation, body, geometry, gltf, morph, skinning
from source_intersections import self_intersections


def test_exact_on_intersecting_coplanar_and_shared_edge_triangles():
    random = np.random.default_rng(719)
    triangles = random.uniform(-.1, .1, (72, 3, 3))
    triangles = np.concatenate((triangles, triangles[:2],
                                np.array([[[0., 0., 0.], [.1, 0., 0.], [0., .1, 0.]],
                                          [[0., 0., 0.], [.1, 0., 0.], [0., 0., .1]]])))
    vertices = triangles.reshape(-1, 3)
    faces = np.arange(len(vertices)).reshape(-1, 3)
    expected = geometry.self_intersections(vertices, faces)
    actual = self_intersections(vertices, faces, chunk_size=7)
    assert len(expected[0]) > 100
    for left, right in zip(expected, actual):
        assert np.array_equal(left, right)


def test_narrow_phase_is_bounded_and_visits_exact_query_pairs_in_order(monkeypatch):
    random = np.random.default_rng(917)
    triangles = random.uniform(-.1, .1, (64, 3, 3))
    vertices = triangles.reshape(-1, 3)
    faces = np.arange(len(vertices)).reshape(-1, 3)
    centres = triangles.mean(axis=1)
    radius = np.linalg.norm(triangles - centres[:, None], axis=2).max()
    original_tree, original_kernel = geometry.cKDTree, geometry._tri_tri_segments
    candidates = original_tree(centres).query_pairs(r=2. * radius, output_type="ndarray")
    calls, kernel_rows = [], []

    class ObservedTree:
        def __init__(self, points):
            assert np.array_equal(points, centres)
            self.tree = original_tree(points)

        def query_pairs(self, *, r, output_type):
            calls.append((r, output_type))
            return self.tree.query_pairs(r=r, output_type=output_type)

    def observed_kernel(*rows):
        assert 1 <= len(rows[0]) <= 11
        kernel_rows.append(tuple(row.copy() for row in rows))
        return original_kernel(*rows)

    monkeypatch.setattr(geometry, "cKDTree", ObservedTree)
    monkeypatch.setattr(geometry, "_tri_tri_segments", observed_kernel)
    self_intersections(vertices, faces, chunk_size=11)
    assert calls == [(2. * radius, "ndarray")]
    assert len(kernel_rows) == (len(candidates) + 10) // 11
    # This verifies the complete original broad-phase candidate set and order,
    # not merely equality after any non-intersecting rows have been discarded.
    for argument in range(6):
        actual = np.concatenate([rows[argument] for rows in kernel_rows])
        expected = triangles[candidates[:, argument // 3], argument % 3]
        assert np.array_equal(actual, expected)


@pytest.mark.parametrize("faces", [np.empty((0, 3), dtype=int), np.array([[0, 1, 2]])])
def test_empty_results_have_identical_shapes_and_values(faces):
    vertices = np.array([[0., 0., 0.], [.1, 0., 0.], [0., .1, 0.]])
    for left, right in zip(geometry.self_intersections(vertices, faces), self_intersections(vertices, faces)):
        assert np.array_equal(left, right)


def test_exact_on_posed_full_growth_body_subset():
    body_path = Path(os.environ.get("IRONROAD_BODY_SOURCE", str(REPO / "assets/character/sources/base_body.source.glb")))
    clip_path = Path(os.environ.get("IRONROAD_LOCOMOTION_SOURCE", str(REPO / "assets/character/sources/locomotion.source.glb")))
    if not body_path.is_file() or not clip_path.is_file():
        pytest.skip("Generate the body and locomotion sources, or set their IRONROAD_*_SOURCE paths")
    body_doc = body.sculpted_body({"source": gltf.read_glb(body_path)})
    clips = {clip.name: clip for clip in gltf.read_glb(clip_path).clips}
    p, skel = body_doc.primitives[0], body_doc.skeleton
    rotations, root = animation.compose_pose(clips, "walk", 0, 1., 1., 1., 1.)
    offsets = None
    # At full upper/lower mass the gait is the complete heavy variant.
    if clips["walk_heavy"].hips_translation is not None:
        offsets = np.zeros((len(skel.names), 3))
        offsets[skel.names.index("hips")] = clips["walk_heavy"].hips_translation[0]
    wr, wp = skinning.forward_kinematics(skel, rotations, root_translation=root, joint_offsets=offsets)
    posed = skinning.linear_blend(morph.evaluate(p, 1., 1., 1.), p.joints, p.weights,
                                  wr, wp, skinning.inverse_bind(skel))
    faces = p.indices[np.linspace(0, len(p.indices) - 1, 600, dtype=int)]
    expected = geometry.self_intersections(posed, faces)
    actual = self_intersections(posed, faces, chunk_size=47)
    for left, right in zip(expected, actual):
        assert np.array_equal(left, right)
